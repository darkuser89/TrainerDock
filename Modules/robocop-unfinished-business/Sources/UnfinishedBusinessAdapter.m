// SPDX-License-Identifier: GPL-3.0-only
#import "UnfinishedBusinessAdapter.h"
#import "MemoryAccess.h"
#import <AppKit/AppKit.h>
#include <math.h>
#include <limits.h>
#include <string.h>

// Steam 27096891 / 0.0.7 (7), independently read from this original's UHT
// registrations and consumers. These are not Rogue City's field layout.
enum {
    UBActorFlags=0x58, UBActorTime=0x68, UBComponentOwner=0x90,
    UBPawnController=0x2c8, UBControllerPawn=0x2d0, UBPlayerMovement=0x1770,
    UBHealth=0x10c, UBMaximumHealth=0x114, UBIncomingDamage=0x24c,
    UBWeaponOwner=0x4bc, UBMagazine=0x710, UBFireRate=0x8ac,
    UBHitDamage=0x8b8, UBInfiniteReserve=0x90c, UBSpread=0x90e,
    UBRecoil=0x93c, UBShotShake=0x9e8, UBAimingShotShake=0x9f0,
    UBPelletSpread=0xa68, UBMagazineConsumption=0xa98,
    UBWalk=0x248, UBCrouch=0x24c, UBRun=0xfe0, UBSprint=0xfe4,
    UBExperience=0xc0, UBLevel=0xc4, UBSkillPoints=0xc8,
    UBThresholds=0xd0, UBThresholdCount=0xd8,
    // FGameplayAttributeData::GetCurrentValue reads +0xc. Base +0x8 is untouched.
    UBGeneralExperienceBonus=0x1ec, UBDeductionExperienceBonus=0x11c
};
static BOOL UBReadAt(const void *p,size_t offset,void *out,size_t count) {
    return p && count && (uintptr_t)p<=UINTPTR_MAX-offset &&
        count-1<=UINTPTR_MAX-((uintptr_t)p+offset) && MTReadMemory((const uint8_t *)p+offset,out,count);
}
static void *UBPointer(const void *p,size_t offset) {void *v=NULL;UBReadAt(p,offset,&v,sizeof(v));return v;}
static float UBScalar(const void *p,size_t offset) {float v=NAN;UBReadAt(p,offset,&v,4);return v;}
typedef NS_ENUM(uint8_t,UBValueKind) {UBFloat,UBInt,UBByte,UBPointerKind};
typedef NS_ENUM(uint8_t,UBValueMode) {UBConstant,UBMultiply,UBDivide,UBExperienceBonus};
typedef struct {size_t offset;UBValueKind kind;UBValueMode mode;double value;} UBField;
@interface UBDataLease : NSObject
@property(nonatomic) UBWeak owner;
@property(nonatomic) size_t offset;
@property(nonatomic) UBValueKind kind;
@property(nonatomic) uint64_t original,last;
@end
@implementation UBDataLease @end
static size_t UBWidth(UBValueKind kind) {return kind==UBByte ? 1 : kind==UBPointerKind ? 8 : 4;}
static BOOL UBWriteBits(void *p,size_t offset,UBValueKind kind,uint64_t bits) {
    if(kind==UBPointerKind)return MTWritePointer(p,offset,(void *)(uintptr_t)bits);
    if(kind==UBByte)return MTWriteByte(p,offset,(uint8_t)bits);
    if(kind==UBInt)return MTWriteInt(p,offset,(int32_t)bits);
    float value;memcpy(&value,&bits,4);return MTWriteFloat(p,offset,value);
}
static double UBDecode(uint64_t bits,UBValueKind kind) {
    if(kind==UBFloat){float value;memcpy(&value,&bits,4);return value;}
    return kind==UBByte ? (uint8_t)bits : (int32_t)bits;
}
@implementation UBUnfinishedBusinessAdapter {
    UBNativeAPI _api;
    UBWeak _world,_player,_controller,_health,_movement,_weapon,_progression,_attributes;
    NSMutableDictionary<NSNumber *,NSMutableArray<UBDataLease *> *> *_leases;
    NSMutableSet<NSNumber *> *_pendingReleases;
    UBWeak _godOwner;BOOL _godHeld,_godOriginal;
    BOOL _godReleasePending,_oneHitReleasePending,_timeReleasePending;
    int32_t *_oneHitAddress,_oneHitOriginal;BOOL _oneHitHeld;
    UBWeak _timeWorld;float _timeOriginal,_timeLast;BOOL _timeHeld;
    UBInputController *_input;
}
- (instancetype)init {return [self initWithAPI:UBResolveNativeAPI()];}
- (instancetype)initWithAPI:(UBNativeAPI)api {
    if((self=[super init])){_api=api;_leases=[NSMutableDictionary new];_pendingReleases=[NSMutableSet new];_input=[[UBInputController alloc]initWithAPI:api];}return self;
}
- (void)onGameThread:(dispatch_block_t)work {
    if(!work)return;
    if(!_api.valid && NSThread.isMainThread){_api=UBResolveNativeAPI();_input=[[UBInputController alloc]initWithAPI:_api];}
    // An unsupported result may finish its UI request. No gameplay operation can
    // pass gameThread without the exact native API and actual original thread.
    if(!_api.valid){dispatch_async(dispatch_get_main_queue(),work);return;}
    _api.gameThreadCall(work,@[NSDefaultRunLoopMode,NSEventTrackingRunLoopMode,NSModalPanelRunLoopMode],false);
}
- (BOOL)gameThread {return _api.valid && _api.isGameThread && _api.isGameThread();}
- (void *)resolve:(UBWeak)weak {return weak.serial && _api.weakGet ? _api.weakGet(&weak) : NULL;}
- (UBWeak)weak:(void *)owner {UBWeak weak={0};if(owner && _api.weakAssign)_api.weakAssign(&weak,owner);return weak;}
- (BOOL)typed:(void *)owner kind:(void *)kind {return owner && kind && _api.isA && _api.isA(&owner,kind);}
- (MTGameContext *)captureContext {
    MTGameContext *context=[MTGameContext new];
    if(![self gameThread]){context.note=@"Originalbuild oder ursprünglicher Spielthread nicht bestätigt.";return context;}
    // Failed own reversals survive a loading pause and are retried without
    // discovering gameplay objects or applying a new activation request.
    for(NSNumber *feature in _pendingReleases.copy)[self releaseLeases:feature.integerValue];
    if(_godReleasePending)[self releaseGod];
    if(_oneHitReleasePending)[self releaseOneHit];
    if(_timeReleasePending)[self releaseTime];
    _world=_player=_controller=_health=_movement=_weapon=_progression=_attributes=(UBWeak){0};
    context.kind=MTSessionLoading;context.identity=@"loading";context.note=@"Warte auf die lokale Spielfigur …";
    void *world=UBPointer(_api.worldSlot,0);UBWeak ww=[self weak:world];
    if(!world || [self resolve:ww]!=world || !_api.worldIsGame(world))return context;
    _world=ww;
    void *player=_api.getPlayer(world),*controller=_api.getController(world,0);
    UBWeak pw=[self weak:player],cw=[self weak:controller];
    if(controller && [self resolve:cw]==controller)_controller=cw;
    if(!player || !controller || [self resolve:pw]!=player || [self resolve:cw]!=controller ||
        UBPointer(controller,UBControllerPawn)!=player || UBPointer(player,UBPawnController)!=controller ||
        _api.actorWorld(player)!=world || _api.actorWorld(controller)!=world)return context;
    // This game's TSubclassOf argument is passed indirectly, as verified in
    // UGlobalFunctionLibrary::GetComponentByClass (ldr x0,[x1]).
    void *healthKind=_api.healthClass(),*weaponKind=_api.weaponComponentClass();
    void *health=_api.getComponent(player,&healthKind);
    if(![self typed:health kind:healthKind] || UBPointer(health,UBComponentOwner)!=player)return context;
    float hp=UBScalar(health,UBHealth),maximum=UBScalar(health,UBMaximumHealth);
    if(!isfinite(hp) || !isfinite(maximum) || hp<=0 || maximum<=0 || maximum>10000000)return context;
    void *movement=_api.getMovement(player),*component=_api.getComponent(player,&weaponKind),*weapon=NULL;
    if(component && [self typed:component kind:weaponKind] && UBPointer(component,UBComponentOwner)==player){
        weapon=_api.getWeapon(component,false);UBWeak owner={0};
        if(!weapon || !UBReadAt(weapon,UBWeaponOwner,&owner,sizeof(owner)) || [self resolve:owner]!=player ||
            ![self typed:weapon kind:_api.fppRifleClass()])weapon=NULL;
    }
    if(movement && (UBPointer(player,UBPlayerMovement)!=movement || UBPointer(movement,UBComponentOwner)!=player))movement=NULL;
    _player=pw;_controller=cw;_health=[self weak:health];_movement=[self weak:movement];_weapon=[self weak:weapon];
    _progression=[self weak:_api.getProgression(world)];void *attributes=_api.getAttributes(player);
    if([self typed:attributes kind:_api.attributeClass()])_attributes=[self weak:attributes];
    context.kind=_api.getNetMode(world)==0 ? MTSessionSolo : MTSessionNetwork;
    context.identity=[NSString stringWithFormat:@"%d:%d/%d:%d/%d:%d/%d:%d/%d:%d/%d:%d/%d:%d/%d:%d",
        ww.index,ww.serial,pw.index,pw.serial,cw.index,cw.serial,_health.index,_health.serial,
        _movement.index,_movement.serial,_weapon.index,_weapon.serial,_progression.index,_progression.serial,_attributes.index,_attributes.serial];
    context.note=@"Unfinished Business · lokaler Besitzer und Spielthread bestätigt.";return context;
}
- (void)releaseLeases:(MTFeature)feature {
    NSMutableArray *retry=[NSMutableArray new];
    for(UBDataLease *lease in _leases[@(feature)]){
        void *owner=[self resolve:lease.owner];if(!owner)continue;uint64_t current=0;
        if(!UBReadAt(owner,lease.offset,&current,UBWidth(lease.kind))){[retry addObject:lease];continue;}
        if(current==lease.original || current!=lease.last)continue;
        (void)UBWriteBits(owner,lease.offset,lease.kind,lease.original);uint64_t after=0;
        BOOL read=UBReadAt(owner,lease.offset,&after,UBWidth(lease.kind));
        if(!read || after==lease.last)[retry addObject:lease];
        // A different, readable value belongs to the game and is never undone.
    }
    if(retry.count){_leases[@(feature)]=retry;[_pendingReleases addObject:@(feature)];}
    else {[_leases removeObjectForKey:@(feature)];[_pendingReleases removeObject:@(feature)];}
}
- (BOOL)modify:(MTFeature)feature owner:(void *)owner fields:(const UBField *)fields count:(size_t)count {
    if(![self gameThread] || !owner || !fields || !count || count>16)return NO;
    if([_pendingReleases containsObject:@(feature)]){[self releaseLeases:feature];if([_pendingReleases containsObject:@(feature)])return NO;}
    UBWeak weak=[self weak:owner];if(!weak.serial || [self resolve:weak]!=owner)return NO;
    NSMutableArray *leases=_leases[@(feature)];if(!leases){leases=[NSMutableArray new];_leases[@(feature)]=leases;}
    NSMutableArray<UBDataLease *> *selected=[NSMutableArray new];uint64_t targets[16]={0};
    for(size_t i=0;i<count;i++){
        const UBField *field=&fields[i];uint64_t current=0;
        if(!UBReadAt(owner,field->offset,&current,UBWidth(field->kind))){[self releaseLeases:feature];return NO;}
        UBDataLease *lease=nil;for(UBDataLease *candidate in leases)
            if(candidate.owner.index==weak.index && candidate.owner.serial==weak.serial && candidate.offset==field->offset){lease=candidate;break;}
        if(lease && current!=lease.last){[self releaseLeases:feature];return NO;}
        if(!lease){lease=[UBDataLease new];lease.owner=weak;lease.offset=field->offset;lease.kind=field->kind;lease.original=lease.last=current;[leases addObject:lease];}
        if(field->kind==UBPointerKind){
            // Only temporary removal of the two original shake references is
            // supported. Preserve their complete original pointer bytes.
            if(field->mode!=UBConstant || field->value!=0){[self releaseLeases:feature];return NO;}
            targets[i]=0;
        }else{
            double original=UBDecode(lease.original,field->kind),value=field->value;
            if(!isfinite(original) || !isfinite(value)){[self releaseLeases:feature];return NO;}
            if(field->mode==UBMultiply)value*=original;
            else if(field->mode==UBDivide){if(value<=0){[self releaseLeases:feature];return NO;}value=original/value;}
            else if(field->mode==UBExperienceBonus)value=(original+1)*value-1;
            if(!isfinite(value) || fabs(value)>1000000000){[self releaseLeases:feature];return NO;}
            if(field->kind==UBFloat){float encoded=(float)value;uint32_t bits;memcpy(&bits,&encoded,4);targets[i]=bits;}
            else {double rounded=round(value);if(rounded<INT32_MIN || rounded>INT32_MAX || (field->kind==UBByte && (rounded<0 || rounded>255))){[self releaseLeases:feature];return NO;}targets[i]=(uint32_t)(int32_t)rounded;}
        }[selected addObject:lease];
    }
    for(size_t i=0;i<count;i++){
        UBDataLease *lease=selected[i];
        if([self resolve:weak]!=owner || (lease.last!=targets[i] && !UBWriteBits(owner,lease.offset,lease.kind,targets[i]))){[self releaseLeases:feature];return NO;}
        lease.last=targets[i];uint64_t current=0;
        if(!UBReadAt(owner,lease.offset,&current,UBWidth(lease.kind)) || current!=targets[i]){[self releaseLeases:feature];return NO;}
    }return YES;
}
- (void)releaseGod {
    _godReleasePending=NO;void *owner=[self resolve:_godOwner];
    if(_godHeld && owner){uint32_t flags=0;
        if(!UBReadAt(owner,UBActorFlags,&flags,4)){_godReleasePending=YES;return;}
        BOOL current=(flags&0x40000)!=0;
        if(!current && current!=_godOriginal){_api.setCanBeDamaged(owner,_godOriginal);
            if(!UBReadAt(owner,UBActorFlags,&flags,4) || ((flags&0x40000)!=0)!=_godOriginal){_godReleasePending=YES;return;}}
    }_godHeld=NO;_godOwner=(UBWeak){0};
}
- (void)releaseOneHit {
    _oneHitReleasePending=NO;void *currentAddress=NULL;
    if(_oneHitHeld){
        if(!UBReadAt(_api.oneHitSlot,0,&currentAddress,sizeof(currentAddress))){_oneHitReleasePending=YES;return;}
        if(_oneHitAddress==currentAddress){int32_t current=0;
            if(!UBReadAt(_oneHitAddress,0,&current,4)){_oneHitReleasePending=YES;return;}
            if(current==1 && current!=_oneHitOriginal){(void)MTWriteInt(_oneHitAddress,0,_oneHitOriginal);
                if(!UBReadAt(_oneHitAddress,0,&current,4) || current==1){_oneHitReleasePending=YES;return;}}
        }
    }_oneHitHeld=NO;_oneHitAddress=NULL;
}
- (void)releaseTime {
    _timeReleasePending=NO;void *world=[self resolve:_timeWorld];
    if(_timeHeld && world){float current=_api.getTime(world);
        if(!isfinite(current)){_timeReleasePending=YES;return;}
        if(current!=_timeOriginal && current==_timeLast){_api.setTime(world,_timeOriginal);current=_api.getTime(world);
            if(!isfinite(current) || current==_timeLast){_timeReleasePending=YES;return;}}
    }_timeHeld=NO;_timeWorld=(UBWeak){0};
}
- (void)releaseEffects {
    if(![self gameThread])return;[self releaseGod];[self releaseOneHit];[self releaseTime];
    for(NSNumber *feature in _leases.allKeys)[self releaseLeases:feature.integerValue];
}
- (MTFeatureState *)applyFeature:(MTFeature)feature wanted:(BOOL)wanted value:(double)value {
    MTFeatureState *state=[MTFeatureState new];const MTFeatureInfo *info=MTFeatureInfoAt(feature);
    if(!info || ![self gameThread])return state;
    void *player=[self resolve:_player],*health=[self resolve:_health],*world=[self resolve:_world];
    if(!player || !health || !world || UBPointer(health,UBComponentOwner)!=player || _api.actorWorld(player)!=world)return state;
    state.available=YES;state.note=info->detail;
    if(!wanted){
        [self releaseLeases:feature];if(feature==MTFeatureGod)[self releaseGod];if(feature==MTFeatureOneHit)[self releaseOneHit];if(feature==MTFeatureGameSpeed)[self releaseTime];
        if([_pendingReleases containsObject:@(feature)] || (feature==MTFeatureGod && _godReleasePending) ||
            (feature==MTFeatureOneHit && _oneHitReleasePending) || (feature==MTFeatureGameSpeed && _timeReleasePending)){
            state.note=@"Eigene Rücknahme noch nicht bestätigt; wird erneut geprüft.";return state;
        }
    }
    if(wanted && info->numeric && (!isfinite(value) || value<info->minimum || value>info->maximum || (info->integer && floor(value)!=value))){[self releaseLeases:feature];if(feature==MTFeatureGameSpeed)[self releaseTime];state.note=@"Ungültiger Wert; eigene Änderung wird zurückgenommen.";return state;}
    if(feature==MTFeatureGod){if(wanted){if(_godReleasePending || (_godHeld && [self resolve:_godOwner]!=player)){[self releaseGod];if(_godHeld)return state;}
        uint32_t flags=0;if(!UBReadAt(player,UBActorFlags,&flags,4)){state.note=@"Originale Schadensfreigabe nicht lesbar.";return state;}
        if(!_godHeld){_godOwner=_player;_godOriginal=(flags&0x40000)!=0;_godHeld=YES;}
        // A newly enabled original damage flag is a fresh foreign baseline,
        // including when immunity already existed before our first request.
        if(flags&0x40000){_godOriginal=YES;_api.setCanBeDamaged(player,false);}
        state.active=UBReadAt(player,UBActorFlags,&flags,4) && !(flags&0x40000);}
    }else if(feature==MTFeatureHealth){if(wanted){float maximum=UBScalar(health,UBMaximumHealth);if(isfinite(maximum) && maximum>0){if(UBScalar(health,UBHealth)!=maximum)_api.heal(health,-1);state.active=UBScalar(health,UBHealth)==maximum;}}}
    else if(feature==MTFeatureMovement){void *movement=[self resolve:_movement];state.available=movement && UBPointer(player,UBPlayerMovement)==movement && UBPointer(movement,UBComponentOwner)==player;
        if(wanted && state.available){const UBField fields[]={{UBWalk,UBFloat,UBMultiply,value},{UBCrouch,UBFloat,UBMultiply,value},{UBRun,UBFloat,UBMultiply,value},{UBSprint,UBFloat,UBMultiply,value}};state.active=[self modify:feature owner:movement fields:fields count:4];}}
    else if(feature==MTFeatureDefense){if(wanted){const UBField field={UBIncomingDamage,UBFloat,UBDivide,value};state.active=[self modify:feature owner:health fields:&field count:1];}}
    else if(feature==MTFeaturePlayerSpeed){if(wanted){const UBField field={UBActorTime,UBFloat,UBMultiply,value};state.active=[self modify:feature owner:player fields:&field count:1];}}
    else if(feature==MTFeatureGameSpeed){state.available=_api.getWorldSettings(world,false,true)!=NULL;if(wanted && state.available){
        if(_timeReleasePending || (_timeHeld && ([self resolve:_timeWorld]!=world || _api.getTime(world)!=_timeLast))){[self releaseTime];return state;}
        if(!_timeHeld){_timeOriginal=_api.getTime(world);_timeWorld=_world;_timeHeld=isfinite(_timeOriginal) && _timeOriginal>0;}
        if(_timeHeld){float target=_timeOriginal*(float)value;if(_api.getTime(world)!=target)_api.setTime(world,target);_timeLast=_api.getTime(world);state.active=isfinite(_timeLast) && fabsf(_timeLast-target)<0.0001f;if(!state.active)[self releaseTime];}}}
    else if(feature==MTFeatureXPMultiplier){void *attributes=[self resolve:_attributes];state.available=attributes!=NULL;if(wanted && state.available){
        const UBField fields[]={{UBGeneralExperienceBonus,UBFloat,UBExperienceBonus,value},{UBDeductionExperienceBonus,UBFloat,UBMultiply,value}};state.active=[self modify:feature owner:attributes fields:fields count:2];}}
    else if(feature==MTFeatureAISpeed){if(!wanted)return state;UBActorArray actors={0};void *kind=_api.aiControllerClass();_api.getActors(world,&kind,&actors);
        BOOL valid=actors.count>=0 && actors.count<=4096 && actors.capacity>=actors.count && actors.capacity<=65536 && (!actors.count || actors.data);
        NSMutableSet *seen=[NSMutableSet new];NSUInteger count=0;BOOL success=valid;
        if(valid)for(int32_t i=0;i<actors.count;i++){void *controller=UBPointer(actors.data,(size_t)i*8),*pawn=UBPointer(controller,UBControllerPawn);UBWeak cw=[self weak:controller],pw=[self weak:pawn];
            if(!pawn || pawn==player || [self resolve:cw]!=controller || [self resolve:pw]!=pawn || ![self typed:controller kind:kind] || UBPointer(pawn,UBPawnController)!=controller || _api.actorWorld(pawn)!=world || _api.actorWorld(controller)!=world)continue;
            const UBField field={UBActorTime,UBFloat,UBMultiply,value};BOOL p=[self modify:feature owner:pawn fields:&field count:1],c=[self modify:feature owner:controller fields:&field count:1];success&=p && c;count++;
            [seen addObject:[NSString stringWithFormat:@"%d:%d",cw.index,cw.serial]];[seen addObject:[NSString stringWithFormat:@"%d:%d",pw.index,pw.serial]];}
        if(actors.data)_api.freeMemory(actors.data);
        NSMutableArray *leases=_leases[@(feature)];for(UBDataLease *lease in leases.copy)if(![seen containsObject:[NSString stringWithFormat:@"%d:%d",lease.owner.index,lease.owner.serial]]){
            void *owner=[self resolve:lease.owner];uint64_t current=0;BOOL retain=NO;
            if(owner){
                if(!UBReadAt(owner,lease.offset,&current,UBWidth(lease.kind)))retain=YES;
                else if(current==lease.last && current!=lease.original){(void)UBWriteBits(owner,lease.offset,lease.kind,lease.original);
                    retain=!UBReadAt(owner,lease.offset,&current,UBWidth(lease.kind)) || current==lease.last;}
            }
            if(retain){[_pendingReleases addObject:@(feature)];success=NO;}else [leases removeObject:lease];
        }
        state.active=success && count>0;state.note=count ? [NSString stringWithFormat:@"%lu KI-Figuren samt Controller zurückgelesen.",(unsigned long)count] : @"Warte auf KI-Figuren derselben Spielwelt.";
    }else if(info->oneShot){state.available=[self resolve:_progression]!=NULL;}
    else {void *weapon=[self resolve:_weapon];UBWeak owner={0};state.available=weapon && UBReadAt(weapon,UBWeaponOwner,&owner,sizeof(owner)) && [self resolve:owner]==player && [self typed:weapon kind:_api.fppRifleClass()];
        if(!wanted || !state.available)return state;
        if(feature==MTFeatureAmmo){const UBField field={UBInfiniteReserve,UBByte,UBConstant,1};state.active=[self modify:feature owner:weapon fields:&field count:1];}
        else if(feature==MTFeatureNoReload){int32_t magazine=0;if(!UBReadAt(weapon,UBMagazine,&magazine,4))return state;
            if(magazine==0)_api.fillClip(weapon);const UBField field={UBMagazineConsumption,UBByte,UBConstant,0};state.active=UBReadAt(weapon,UBMagazine,&magazine,4) && magazine>0 && [self modify:feature owner:weapon fields:&field count:1];}
        else if(feature==MTFeatureRapidFire){const UBField field={UBFireRate,UBInt,UBMultiply,4};state.active=[self modify:feature owner:weapon fields:&field count:1] && _api.getFireRate(weapon)>0;}
        else if(feature==MTFeatureAccuracy){const UBField fields[]={{UBSpread,UBByte,UBConstant,0},{UBPelletSpread,UBFloat,UBConstant,0}};state.active=[self modify:feature owner:weapon fields:fields count:2];}
        else if(feature==MTFeatureNoRecoil){const UBField fields[]={{UBRecoil,UBByte,UBConstant,0},{UBShotShake,UBPointerKind,UBConstant,0},{UBAimingShotShake,UBPointerKind,UBConstant,0}};state.active=[self modify:feature owner:weapon fields:fields count:3];}
        else if(feature==MTFeatureDamage){const UBField field={UBHitDamage,UBInt,UBMultiply,value};state.active=[self modify:feature owner:weapon fields:&field count:1] && _api.getHitDamage(weapon,true)>0;}
        else if(feature==MTFeatureOneHit){int32_t *address=UBPointer(_api.oneHitSlot,0);if(_oneHitReleasePending || (_oneHitHeld && _oneHitAddress!=address)){[self releaseOneHit];if(_oneHitHeld)return state;}
            if(!_oneHitHeld && address){int32_t current;if(UBReadAt(address,0,&current,4)){_oneHitAddress=address;_oneHitOriginal=current;_oneHitHeld=YES;}}
            if(_oneHitHeld){int32_t current=0;
                if(UBReadAt(address,0,&current,4)){
                    if(current!=1)_oneHitOriginal=current;
                    state.active=(current==1 || MTWriteInt(address,0,1)) && _api.oneHitEnabled(weapon);
                }
            }}
    }
    if(wanted && !info->oneShot)state.note=state.active ? @"Originalwert gesetzt und zurückgelesen." : @"Warte auf bestätigte native Wirkung.";
    return state;
}
- (NSString *)performOneShot:(MTFeature)feature value:(double)value {
    if(![self gameThread])return @"Ursprünglicher Spielthread fehlt; keine Änderung.";
    void *progress=[self resolve:_progression],*world=[self resolve:_world];
    if(!progress || !world || _api.getProgression(world)!=progress)return @"Fortschrittsbesitzer gewechselt; Aktion verworfen.";
    if(feature==MTFeatureSkillPoints && isfinite(value) && value>=0 && value<=999999999 && floor(value)==value){
        _api.setSkillPoints(progress,(int)value);int32_t points=0;return UBReadAt(progress,UBSkillPoints,&points,4) && points==(int)value ? [NSString stringWithFormat:@"Fähigkeitspunkte auf %.0f gesetzt und zurückgelesen.",value] : @"Fähigkeitspunkte nicht bestätigt.";}
    if(feature==MTFeatureInfiniteXP){
        if(_api.atMaxLevel(progress))return @"Maximalstufe bereits nativ bestätigt.";
        int32_t count=0,level=0,xp=0;void *thresholds=UBPointer(progress,UBThresholds);
        if(!UBReadAt(progress,UBThresholdCount,&count,4) || !UBReadAt(progress,UBLevel,&level,4) || !UBReadAt(progress,UBExperience,&xp,4) ||
            !thresholds || count<1 || count>1000 || level<1 || level>count || xp<0)return @"EP-Tabelle nicht bestätigt; keine Änderung.";
        int64_t remaining=-xp;for(int i=level-1;i<count;i++){int threshold=-1;if(!UBReadAt(thresholds,(size_t)i*4,&threshold,4) || threshold<0 || threshold>100000000)return @"Ungültige EP-Tabelle; keine Änderung.";remaining+=threshold;}
        void *attributes=[self resolve:_attributes];float bonus=attributes ? UBScalar(attributes,UBGeneralExperienceBonus) : NAN;
        if(!isfinite(bonus) || bonus<=-1 || remaining<0 || remaining>1000000000)return @"EP-Ziel nicht sicher berechenbar; keine Änderung.";
        double target=ceil((double)remaining/(1+bonus));
        if(!isfinite(target) || target>INT_MAX || target*(1+(double)bonus)>INT_MAX || xp+target*(1+(double)bonus)>INT_MAX)
            return @"EP-Vergabe überschreitet die native Zahlengrenze.";
        if(target<=0)return @"Es fehlen keine EP.";
        _api.addXP(progress,(int)target,0,false);
        return _api.atMaxLevel(progress) ? @"Maximalstufe durch originale EP-Vergabe erreicht und zurückgelesen." : @"Maximalstufe nicht bestätigt; keine automatische Wiederholung.";
    }return @"Diese Funktion ist keine gültige Einmalaktion.";
}
- (BOOL)setOverlayInteraction:(BOOL)wanted {
    return [self gameThread] && [_input setWanted:wanted controller:_controller world:_world];
}
@end
