// SPDX-License-Identifier: GPL-3.0-only
// Synthetic owners and counted original APIs exercise the actual adapter source.
// No fixture, alternate owner or diagnostic API is compiled into the product.
#import <Foundation/Foundation.h>
#import "UnfinishedBusinessNative.h"
#import "MemoryAccess.h"
#include <math.h>
#include <string.h>
#include <sys/mman.h>

enum { UBFWorld, UBFPlayer, UBFController, UBFHealth, UBFMovement, UBFWeapon,
       UBFProgress, UBFAttributes, UBFAIController, UBFAIPawn, UBFObjectCount };
static uint8_t (*ubObjects)[0x2000];
static int32_t ubSerials[UBFObjectCount], ubThresholds[3];
static void *ubWorld, *ubActors[1];
static int32_t ubOneHit, *ubOneHitAddress;
static BOOL ubOnThread;
static int ubNetworkMode;
static float ubWorldTime;
static NSUInteger ubReads, ubWrites, ubSetters, ubSearches, ubXPCalls, ubPointCalls, ubFillCalls;
static NSUInteger ubLastGrant;
static int ubLastAward;
static const void *ubUnreadableField;

static void UBRequire(BOOL ok, const char *why) {if(!ok){fprintf(stderr,"FAIL: %s\n",why);abort();}}
static int UBIndex(const void *p) {
    for(int i=0;i<UBFObjectCount;i++)if(p==ubObjects[i])return i;
    return -1;
}
static BOOL UBContains(const void *p,size_t n,const void *base,size_t size) {
    uintptr_t address=(uintptr_t)p,start=(uintptr_t)base;
    return address>=start && address-start<=size && n<=size-(address-start);
}
static BOOL UBReadable(const void *p,size_t n) {
    return UBContains(p,n,ubObjects,UBFObjectCount*sizeof(*ubObjects)) || UBContains(p,n,ubThresholds,sizeof(ubThresholds))
        || UBContains(p,n,&ubWorld,sizeof(ubWorld)) || UBContains(p,n,&ubOneHit,sizeof(ubOneHit))
        || UBContains(p,n,&ubOneHitAddress,sizeof(ubOneHitAddress)) || UBContains(p,n,ubActors,sizeof(ubActors));
}
static BOOL UBFixtureReadMemory(const void *p,void *out,size_t n) {
    ubReads++;if(!p || !out || !n || !UBReadable(p,n) || p==ubUnreadableField)return NO;
    return MTReadMemory(p,out,n);
}
static BOOL UBFixtureWriteMemory(void *p,const void *data,size_t n) {
    if(!p || !data || !n || !UBReadable(p,n))return NO;
    ubWrites++;return MTWriteMemory(p,data,n);
}
static BOOL UBFixtureWriteByte(void *p,size_t offset,uint8_t v){return UBFixtureWriteMemory((uint8_t *)p+offset,&v,sizeof(v));}
static BOOL UBFixtureWriteFloat(void *p,size_t offset,float v){return UBFixtureWriteMemory((uint8_t *)p+offset,&v,sizeof(v));}
static BOOL UBFixtureWriteInt(void *p,size_t offset,int32_t v){return UBFixtureWriteMemory((uint8_t *)p+offset,&v,sizeof(v));}
static BOOL UBFixtureWritePointer(void *p,size_t offset,void *v){return UBFixtureWriteMemory((uint8_t *)p+offset,&v,sizeof(v));}

#define UBUnfinishedBusinessAdapter UBFixtureAdapter
#define UBDataLease UBFixtureDataLease
#define RCDataLease UBFixtureDataLease
#define MTReadMemory UBFixtureReadMemory
#define MTWriteMemory UBFixtureWriteMemory
#define MTWriteByte UBFixtureWriteByte
#define MTWriteFloat UBFixtureWriteFloat
#define MTWriteInt UBFixtureWriteInt
#define MTWritePointer UBFixtureWritePointer
#import "../../Modules/robocop-unfinished-business/Sources/UnfinishedBusinessAdapter.m"
#undef MTWritePointer
#undef MTWriteInt
#undef MTWriteFloat
#undef MTWriteByte
#undef MTWriteMemory
#undef MTReadMemory
#undef RCDataLease
#undef UBDataLease
#undef UBUnfinishedBusinessAdapter

static void UBPut(int object,size_t offset,const void *data,size_t n){memcpy(ubObjects[object]+offset,data,n);}
static void UBSetInt(int object,size_t offset,int32_t n){UBPut(object,offset,&n,sizeof(n));}
static void UBSetFloat(int object,size_t offset,float n){UBPut(object,offset,&n,sizeof(n));}
static void UBSetPointer(int object,size_t offset,void *p){UBPut(object,offset,&p,sizeof(p));}
static float UBFixtureFloat(int object,size_t offset){float n;memcpy(&n,ubObjects[object]+offset,sizeof(n));return n;}
static int32_t UBFixtureInt(int object,size_t offset){int32_t n;memcpy(&n,ubObjects[object]+offset,sizeof(n));return n;}
static void *UBFixturePointer(int object,size_t offset){void *p;memcpy(&p,ubObjects[object]+offset,sizeof(p));return p;}
static BOOL UBThread(void){return ubOnThread;}
static void UBGameCall(dispatch_block_t block,NSArray *modes,bool wait){(void)modes;(void)wait;if(ubOnThread)block();}
static void UBAssign(UBWeak *weak,const void *p){int index=UBIndex(p);*weak=index<0?(UBWeak){0}:(UBWeak){index+1,ubSerials[index]};}
static void *UBGetWeak(const UBWeak *weak){int index=weak->index-1;return index>=0 && index<UBFObjectCount && weak->serial==ubSerials[index]?ubObjects[index]:NULL;}
enum { UBFHealthClass=0x10001, UBFWeaponComponentClass, UBFRifleClass, UBFFPPRifleClass, UBFAIClass, UBFAttributeClass };
static bool UBIsA(void *const *object,void *kind){
    int index=object?UBIndex(*object):-1;
    return ((uintptr_t)kind==UBFHealthClass && index==UBFHealth)
        || ((uintptr_t)kind==UBFWeaponComponentClass && index==UBFWeapon)
        || (((uintptr_t)kind==UBFRifleClass || (uintptr_t)kind==UBFFPPRifleClass) && index==UBFWeapon)
        || ((uintptr_t)kind==UBFAIClass && index==UBFAIController)
        || ((uintptr_t)kind==UBFAttributeClass && index==UBFAttributes);
}
static void *UBHealthClass(void){return (void *)UBFHealthClass;}
static void *UBWeaponClass(void){return (void *)UBFWeaponComponentClass;}
static void *UBRifleClass(void){return (void *)UBFRifleClass;}
static void *UBFPPRifleClass(void){return (void *)UBFFPPRifleClass;}
static void *UBAIClass(void){return (void *)UBFAIClass;}
static void *UBAttributesClass(void){return (void *)UBFAttributeClass;}
static void *UBGetPlayer(void *world){return world==ubWorld?ubObjects[UBFPlayer]:NULL;}
static void *UBGetController(void *world,int player){return world==ubWorld && player==0?ubObjects[UBFController]:NULL;}
static void *UBGetComponent(void *player,void *const *kind){
    if(player!=ubObjects[UBFPlayer] || !kind)return NULL;
    return *kind==UBHealthClass()?ubObjects[UBFHealth]:*kind==UBWeaponClass()?ubObjects[UBFWeapon]:NULL;
}
static void *UBGetMovement(void *player){return player==ubObjects[UBFPlayer]?ubObjects[UBFMovement]:NULL;}
static void *UBGetWeapon(void *component,bool ignored){(void)ignored;return component==ubObjects[UBFWeapon]?ubObjects[UBFWeapon]:NULL;}
static void *UBGetProgress(void *world){return world==ubWorld?ubObjects[UBFProgress]:NULL;}
static void *UBGetAttributes(void *player){return player==ubObjects[UBFPlayer]?ubObjects[UBFAttributes]:NULL;}
static void UBSetDamage(void *player,bool yes){UBRequire(player==ubObjects[UBFPlayer],"Damage setter uses the local player");uint32_t flags=(uint32_t)UBFixtureInt(UBFPlayer,0x58);flags=yes?flags|0x40000:flags&~0x40000;UBPut(UBFPlayer,0x58,&flags,4);ubSetters++;}
static void UBHeal(void *health,float amount){(void)amount;UBRequire(health==ubObjects[UBFHealth],"Health setter owns the current component");UBSetFloat(UBFHealth,0x10c,UBFixtureFloat(UBFHealth,0x114));ubSetters++;}
static int UBClipCapacity(void *weapon){UBRequire(weapon==ubObjects[UBFWeapon],"Clip capacity uses the local weapon");return 12;}
static void *UBActorWorld(void *object){return UBIndex(object)>=0?ubWorld:NULL;}
static void *UBWorldSettings(void *world,bool a,bool b){(void)a;(void)b;return world==ubWorld?ubWorld:NULL;}
static void UBActors(void *world,void *const *kind,UBActorArray *out){UBRequire(world==ubWorld && kind && *kind==UBAIClass(),"AI search is world/class bound");ubSearches++;*out=(UBActorArray){ubActors,1,1};}
static void UBFree(void *p){UBRequire(p==ubActors,"Only the synthetic actor array is returned");}
static bool UBOneHitEnabled(void *weapon){(void)weapon;return ubOneHit==1;}
static bool UBAmmoEnabled(void *weapon,bool ignored){(void)ignored;return weapon==ubObjects[UBFWeapon] && ubObjects[UBFWeapon][0x90c]!=0;}
static void UBFillClip(void *weapon){UBRequire(weapon==ubObjects[UBFWeapon],"Fill clip uses the local weapon");UBSetInt(UBFWeapon,0x710,12);ubFillCalls++;ubSetters++;}
static float UBFixtureFireRate(void *weapon){return weapon==ubObjects[UBFWeapon]?(float)UBFixtureInt(UBFWeapon,0x8ac):NAN;}
static float UBFixtureHitDamage(void *weapon,bool ignored){(void)ignored;return weapon==ubObjects[UBFWeapon]?(float)UBFixtureInt(UBFWeapon,0x8b8):NAN;}
static float UBGetTime(void *world){return world==ubWorld?ubWorldTime:NAN;}
static void UBSetTime(void *world,float value){UBRequire(world==ubWorld,"Time setter owns the world");ubWorldTime=value;ubSetters++;}
static int UBXPRequired(void *p){
    int level=UBFixtureInt(UBFProgress,0xc4),count=UBFixtureInt(UBFProgress,0xd8);
    return p==ubObjects[UBFProgress] && level>=1 && level<=count?ubThresholds[level-1]:0;
}
static bool UBAtMax(void *p){return p==ubObjects[UBFProgress] && UBFixtureInt(UBFProgress,0xc4)==UBFixtureInt(UBFProgress,0xd8)+1;}
static void UBPoints(void *p,int value){UBRequire(p==ubObjects[UBFProgress],"Skill setter owns progression");UBSetInt(UBFProgress,0xc8,value);ubPointCalls++;ubSetters++;}
static void UBAddXP(void *p,int value,uint8_t type,bool a){
    (void)a;UBRequire(p==ubObjects[UBFProgress] && (type==0 || type==2),"XP setter owns progression and a tested original XP category");
    // The independently read original adds GeneralExpBoost to category-2's
    // DeductionExpBoost, multiplies in float, then truncates toward zero.
    float general=UBFixtureFloat(UBFAttributes,0x1ec),deduction=type==2?UBFixtureFloat(UBFAttributes,0x11c):0;
    float gain=(float)value+(general+deduction)*(float)value;
    UBRequire(isfinite(gain) && (double)gain>=INT32_MIN && (double)gain<=INT32_MAX,"Synthetic original XP conversion stays in its native integer range");
    ubLastAward=(int)gain;ubLastGrant=(NSUInteger)value;ubXPCalls++;ubSetters++;
    if(UBAtMax(p))return;
    int level=UBFixtureInt(UBFProgress,0xc4),count=UBFixtureInt(UBFProgress,0xd8);
    UBRequire(count>=1 && count<=3 && level>=1 && level<=count,"Synthetic original XP table is bounded");
    int xp=UBFixtureInt(UBFProgress,0xc0)+ubLastAward,points=UBFixtureInt(UBFProgress,0xc8);
    while(level<=count && xp>=ubThresholds[level-1]){xp-=ubThresholds[level-1];level++;points++;}
    UBSetInt(UBFProgress,0xc0,xp);UBSetInt(UBFProgress,0xc4,level);UBSetInt(UBFProgress,0xc8,points);
}
static void *UBNoViewport(void){return NULL;}
static void *UBNoInstance(void *world){(void)world;return NULL;}
static bool UBIsWorld(void *world){return world==ubWorld;}
static int UBNetMode(void *world){return world==ubWorld?ubNetworkMode:0;}
static UBNativeAPI UBAPI(void){
    return (UBNativeAPI){.valid=YES,.worldSlot=&ubWorld,.oneHitSlot=&ubOneHitAddress,.isGameThread=UBThread,
        .gameThreadCall=UBGameCall,.weakAssign=UBAssign,.weakGet=UBGetWeak,.isA=UBIsA,
        .getPlayer=UBGetPlayer,.getController=UBGetController,.getComponent=UBGetComponent,
        .healthClass=UBHealthClass,.weaponComponentClass=UBWeaponClass,.rifleClass=UBRifleClass,
        .getMovement=UBGetMovement,.getWeapon=UBGetWeapon,.getProgression=UBGetProgress,
        .setCanBeDamaged=UBSetDamage,.heal=UBHeal,.getClipCapacity=UBClipCapacity,
        .fppRifleClass=UBFPPRifleClass,.aiControllerClass=UBAIClass,.attributeClass=UBAttributesClass,
        .actorWorld=UBActorWorld,.getAttributes=UBGetAttributes,.getWorldSettings=UBWorldSettings,
        .getActors=UBActors,.freeMemory=UBFree,.oneHitEnabled=UBOneHitEnabled,
        .infiniteAmmoEnabled=UBAmmoEnabled,.fillClip=UBFillClip,.getFireRate=UBFixtureFireRate,
        .getHitDamage=UBFixtureHitDamage,.getTime=UBGetTime,.setTime=UBSetTime,.getXPRequired=UBXPRequired,
        .atMaxLevel=UBAtMax,.setSkillPoints=UBPoints,.addXP=UBAddXP,.getViewport=UBNoViewport,
        .getGameInstance=UBNoInstance,.worldIsGame=UBIsWorld,.getNetMode=UBNetMode};
}
static UBFixtureAdapter *UBReset(void){
    size_t bytes=UBFObjectCount*sizeof(*ubObjects);
    if(!ubObjects){void *mapping=mmap(NULL,bytes,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
        UBRequire(mapping!=MAP_FAILED,"Allocate only anonymous synthetic owner pages");ubObjects=mapping;}
    UBRequire(!mprotect(ubObjects,bytes,PROT_READ|PROT_WRITE),"Restore synthetic owner page permissions");
    memset(ubObjects,0,bytes);for(int i=0;i<UBFObjectCount;i++)ubSerials[i]++;
    ubUnreadableField=NULL;
    ubWorld=ubObjects[UBFWorld];ubOneHit=0;ubOneHitAddress=&ubOneHit;ubOnThread=YES;ubWorldTime=1;ubNetworkMode=0;
    ubActors[0]=ubObjects[UBFAIController];ubThresholds[0]=100;ubThresholds[1]=200;ubThresholds[2]=300;
    UBSetPointer(UBFController,0x2d0,ubObjects[UBFPlayer]);UBSetPointer(UBFPlayer,0x2c8,ubObjects[UBFController]);
    UBSetPointer(UBFPlayer,0x1770,ubObjects[UBFMovement]);UBSetPointer(UBFMovement,0x90,ubObjects[UBFPlayer]);
    UBSetPointer(UBFHealth,0x90,ubObjects[UBFPlayer]);UBSetPointer(UBFWeapon,0x90,ubObjects[UBFPlayer]);
    UBWeak owner;UBAssign(&owner,ubObjects[UBFPlayer]);UBPut(UBFWeapon,0x4bc,&owner,sizeof(owner));
    UBSetInt(UBFPlayer,0x58,0x40000);UBSetFloat(UBFHealth,0x10c,60);UBSetFloat(UBFHealth,0x114,100);
    UBSetFloat(UBFHealth,0x248,0.2);UBSetFloat(UBFHealth,0x24c,0.8);
    UBSetFloat(UBFMovement,0xfe4,600);UBSetFloat(UBFMovement,0xfe0,400);
    UBSetFloat(UBFMovement,0x248,300);UBSetFloat(UBFMovement,0x24c,150);
    UBSetFloat(UBFPlayer,0x68,1);UBSetInt(UBFWeapon,0x710,6);ubObjects[UBFWeapon][0xa98]=1;
    UBSetInt(UBFWeapon,0x8ac,10);UBSetInt(UBFWeapon,0x8b8,15);
    ubObjects[UBFWeapon][0x90e]=1;UBSetFloat(UBFWeapon,0xa68,2);ubObjects[UBFWeapon][0x93c]=1;
    UBSetPointer(UBFWeapon,0x9e8,ubObjects[UBFWorld]);UBSetPointer(UBFWeapon,0x9f0,ubObjects[UBFHealth]);
    UBSetFloat(UBFAttributes,0x1ec,0.25);UBSetFloat(UBFAttributes,0x11c,1);
    UBSetInt(UBFProgress,0xc0,10);UBSetInt(UBFProgress,0xc4,1);UBSetInt(UBFProgress,0xc8,3);
    UBSetPointer(UBFProgress,0xd0,ubThresholds);UBSetInt(UBFProgress,0xd8,3);
    UBSetPointer(UBFAIController,0x2d0,ubObjects[UBFAIPawn]);UBSetPointer(UBFAIPawn,0x2c8,ubObjects[UBFAIController]);
    UBSetFloat(UBFAIController,0x68,1);UBSetFloat(UBFAIPawn,0x68,1);
    ubReads=ubWrites=ubSetters=ubSearches=ubXPCalls=ubPointCalls=ubFillCalls=ubLastGrant=0;
    ubLastAward=0;
    UBFixtureAdapter *adapter=[[UBFixtureAdapter alloc]initWithAPI:UBAPI()];
    UBRequire([adapter captureContext].kind==MTSessionSolo,"Actual adapter captures the synthetic local owner chain");
    return adapter;
}
static NSUInteger UBMutations(void){return ubWrites+ubSetters;}

static void UBCheckEffects(void){@autoreleasepool{
    UBRequire(MTFeatureCount==17,"Stable native catalog contains seventeen features");
    UBFixtureAdapter *adapter=UBReset();
    for(int frame=0;frame<1000;frame++)for(NSInteger feature=0;feature<MTFeatureCount;feature++)
        (void)[adapter applyFeature:feature wanted:NO value:MTFeatureInfoAt(feature)->initial];
    UBRequire(!UBMutations() && !ubSearches && !ubXPCalls && !ubPointCalls,"Idle effects do not write, scan AI or run one-shot actions");
    for(NSInteger feature=0;feature<MTFeatureCount;feature++){
        const MTFeatureInfo *info=MTFeatureInfoAt(feature);if(info->oneShot)continue;
        adapter=UBReset();MTFeatureState *state=[adapter applyFeature:feature wanted:YES value:info->initial];
        UBRequire(state.available && state.active,"Each continuous native branch confirms its real fixture readback");
        NSUInteger mutations=UBMutations();
        for(int frame=0;frame<1000;frame++){
            state=[adapter applyFeature:feature wanted:YES value:info->initial];
            UBRequire(state.active,"Stable active readback stays confirmed");
        }
        UBRequire(UBMutations()==mutations,"One thousand unchanged effect polls produce no redundant native writes/setters");
        if(feature==MTFeatureDefense)UBRequire(fabsf(UBFixtureFloat(UBFHealth,0x248)-0.2f)<0.0001f,"Defense never overwrites the separate natural mitigation field");
        if(feature==MTFeatureNoRecoil)UBRequire(!UBFixturePointer(UBFWeapon,0x9e8) && !UBFixturePointer(UBFWeapon,0x9f0),"Recoil controls actual shake references");
        (void)[adapter applyFeature:feature wanted:NO value:info->initial];
        if(feature==MTFeatureMovement)UBRequire(UBFixtureFloat(UBFMovement,0x248)==300 && UBFixtureFloat(UBFMovement,0xfe0)==400 && UBFixtureFloat(UBFMovement,0xfe4)==600,"Movement restores walk/run/sprint baselines");
        if(feature==MTFeatureDefense)UBRequire(fabsf(UBFixtureFloat(UBFHealth,0x24c)-0.8f)<0.0001f,"Defense restores its own factor");
        if(feature==MTFeaturePlayerSpeed)UBRequire(UBFixtureFloat(UBFPlayer,0x68)==1,"Player time restores its own baseline");
        if(feature==MTFeatureAISpeed)UBRequire(UBFixtureFloat(UBFAIPawn,0x68)==1 && UBFixtureFloat(UBFAIController,0x68)==1,"AI owner/controller time restores together");
        if(feature==MTFeatureGameSpeed)UBRequire(ubWorldTime==1,"World time restores its own baseline");
        state=[adapter applyFeature:feature wanted:YES value:info->initial];
        UBRequire(state.active,"A released continuous feature can be activated again");[adapter releaseEffects];
    }
    adapter=UBReset();(void)[adapter applyFeature:MTFeatureMovement wanted:YES value:2];
    UBSetFloat(UBFMovement,0x248,777);(void)[adapter applyFeature:MTFeatureMovement wanted:NO value:2];
    UBRequire(UBFixtureFloat(UBFMovement,0x248)==777,"Foreign movement changes survive off/restoration");
    adapter=UBReset();(void)[adapter applyFeature:MTFeatureDamage wanted:YES value:2];
    ubSerials[UBFWeapon]++;[adapter releaseEffects];
    UBRequire(UBFixtureInt(UBFWeapon,0x8b8)==30,"A reused weak owner never receives stale restoration");
    adapter=UBReset();(void)[adapter applyFeature:MTFeatureMovement wanted:YES value:2];
    UBRequire(!mprotect(ubObjects[UBFMovement],sizeof(*ubObjects),PROT_READ),"Protect only the synthetic movement data page");
    (void)[adapter applyFeature:MTFeatureMovement wanted:NO value:2];
    UBRequire(UBFixtureFloat(UBFMovement,0x248)==600,"Failed real memory writes leave the pending own restoration intact");
    UBRequire(!mprotect(ubObjects[UBFMovement],sizeof(*ubObjects),PROT_READ|PROT_WRITE),"Make the synthetic page writable for the retry");
    UBSetPointer(UBFController,0x2d0,NULL);(void)[adapter captureContext];
    UBRequire(UBFixtureFloat(UBFMovement,0x248)==300 && UBFixtureFloat(UBFMovement,0xfe4)==600,"Pending restoration retries while the player context is loading");
    adapter=UBReset();(void)[adapter applyFeature:MTFeatureMovement wanted:YES value:2];
    UBRequire(![adapter applyFeature:MTFeatureMovement wanted:YES value:NAN].active && UBFixtureFloat(UBFMovement,0x248)==300,"An invalid changed factor releases the previous own effect");
    adapter=UBReset();ubUnreadableField=ubObjects[UBFPlayer]+0x58;
    UBRequire(![adapter applyFeature:MTFeatureGod wanted:YES value:0].active && !ubSetters,"Unreadable actor flags can never falsely confirm invulnerability");
    adapter=UBReset();UBSetInt(UBFPlayer,0x58,0); // Protection originally belongs to the game.
    UBRequire([adapter applyFeature:MTFeatureGod wanted:YES value:0].active,"Pre-existing invulnerability is confirmed without taking damage ownership");
    UBSetInt(UBFPlayer,0x58,0x40000); // The game changes its damage choice while our wish is on.
    UBRequire([adapter applyFeature:MTFeatureGod wanted:YES value:0].active,"Active protection can reapply after a new original damage choice");
    (void)[adapter applyFeature:MTFeatureGod wanted:NO value:0];
    UBRequire(UBFixtureInt(UBFPlayer,0x58)&0x40000,"Off restores the latest original damage choice after rebasing");
    adapter=UBReset();ubOneHit=1;
    UBRequire([adapter applyFeature:MTFeatureOneHit wanted:YES value:0].active,"Pre-existing one-hit state is read back");
    ubOneHit=0;UBRequire([adapter applyFeature:MTFeatureOneHit wanted:YES value:0].active,"Active one-hit reapplication observes the changed original baseline");
    (void)[adapter applyFeature:MTFeatureOneHit wanted:NO value:0];
    UBRequire(ubOneHit==0,"Off preserves the latest original one-hit choice");
    adapter=UBReset();ubOnThread=NO;NSUInteger before=UBMutations();
    for(NSInteger i=0;i<MTFeatureCount;i++)(void)[adapter applyFeature:i wanted:YES value:MTFeatureInfoAt(i)->initial];
    (void)[adapter performOneShot:MTFeatureSkillPoints value:42];
    UBRequire(UBMutations()==before && !ubPointCalls && !ubSearches,"No gameplay mutations or scans occur outside the original game thread");
    adapter=UBReset();for(NSNumber *bad in @[@(NAN),@(INFINITY),@(-1),@1000])
        UBRequire(![adapter applyFeature:MTFeatureMovement wanted:YES value:bad.doubleValue].active,"Invalid factors cannot become active");
    UBRequire(!UBMutations(),"Invalid factors do not write");
    adapter=UBReset();UBSetInt(UBFWeapon,0x710,0);
    UBRequire([adapter applyFeature:MTFeatureNoReload wanted:YES value:0].active && ubFillCalls==1,"Empty local magazine fills through its native setter exactly once");
    (void)[adapter applyFeature:MTFeatureNoReload wanted:YES value:0];UBRequire(ubFillCalls==1,"Unchanged magazine poll does not refill again");
    adapter=UBReset();ubUnreadableField=ubObjects[UBFWeapon]+0x710;
    UBRequire(![adapter applyFeature:MTFeatureNoReload wanted:YES value:0].active && !ubFillCalls,
              "An unreadable magazine is never treated as empty and never triggers fill");
    adapter=UBReset();NSString *note=[adapter performOneShot:MTFeatureSkillPoints value:42];
    UBRequire(ubPointCalls==1 && UBFixtureInt(UBFProgress,0xc8)==42 && [note containsString:@"zurückgelesen"],"Explicit skill action invokes and confirms the real branch once");
    for(int i=0;i<1000;i++)(void)[adapter applyFeature:MTFeatureSkillPoints wanted:YES value:42];
    UBRequire(ubPointCalls==1,"Feature queries never repeat skill actions");
    for(NSNumber *bad in @[@(NAN),@(-1),@0.5,@1000000000])
        (void)[adapter performOneShot:MTFeatureSkillPoints value:bad.doubleValue];
    UBRequire(ubPointCalls==1,"Invalid skill values cannot reach the original setter");
    adapter=UBReset();ubUnreadableField=ubObjects[UBFProgress]+0xc8;
    note=[adapter performOneShot:MTFeatureSkillPoints value:0];
    UBRequire(ubPointCalls==1 && ![note containsString:@"zurückgelesen"],"Unreadable zero-point confirmation can never be fabricated from a default integer zero");
    adapter=UBReset();note=[adapter performOneShot:MTFeatureInfiniteXP value:0];
    UBRequire(ubXPCalls==1 && ubLastGrant==472 && UBFixtureInt(UBFProgress,0xc4)==4 && UBFixtureInt(UBFProgress,0xc0)==0
              && UBFixtureInt(UBFProgress,0xc8)==6 && [note containsString:@"zurückgelesen"],"The exact 472-point grant naturally crosses all three thresholds to original maximum level count+1");
    for(int i=0;i<1000;i++)(void)[adapter applyFeature:MTFeatureInfiniteXP wanted:YES value:0];
    (void)[adapter performOneShot:MTFeatureInfiniteXP value:0];
    UBRequire(ubXPCalls==1,"Polls and already-maximal owners never repeat XP grants");
    adapter=UBReset();UBSetInt(UBFProgress,0xd8,1001);(void)[adapter performOneShot:MTFeatureInfiniteXP value:0];
    UBRequire(!ubXPCalls,"Invalid XP table bounds cannot reach the original grant API");
    adapter=UBReset();ubUnreadableField=ubObjects[UBFProgress]+0xc0;
    (void)[adapter performOneShot:MTFeatureInfiniteXP value:0];
    UBRequire(!ubXPCalls,"Missing current XP cannot be replaced with zero when calculating a grant");
    adapter=UBReset();UBAddXP(ubObjects[UBFProgress],471,0,false);
    UBRequire(!UBAtMax(ubObjects[UBFProgress]) && UBFixtureInt(UBFProgress,0xc4)==3 && UBFixtureInt(UBFProgress,0xc0)==298,
              "One point less than the required grant cannot fake maximum-level success");
    adapter=UBReset();UBSetFloat(UBFAttributes,0x11c,0.5);
    UBAddXP(ubObjects[UBFProgress],8,0,false);int ordinary=ubLastAward;
    UBAddXP(ubObjects[UBFProgress],8,2,false);int deduction=ubLastAward;
    UBRequire(ordinary==10 && deduction==14,"Unequal general/category-2 bonuses use the original additive formula");
    UBRequire([adapter applyFeature:MTFeatureXPMultiplier wanted:YES value:2].active,"Native XP factor leases both actual bonus fields");
    UBAddXP(ubObjects[UBFProgress],8,0,false);UBRequire(ubLastAward==ordinary*2,"Ordinary native XP gain scales exactly once");
    UBAddXP(ubObjects[UBFProgress],8,2,false);UBRequire(ubLastAward==deduction*2,"Category-2 native XP gain scales exactly once with its separate bonus");
    (void)[adapter applyFeature:MTFeatureXPMultiplier wanted:NO value:2];
    UBRequire(UBFixtureFloat(UBFAttributes,0x1ec)==0.25 && UBFixtureFloat(UBFAttributes,0x11c)==0.5,"Both unequal original bonus baselines restore");
    for(NSNumber *bad in @[@(NAN),@(-1)]){adapter=UBReset();UBSetFloat(UBFAttributes,0x1ec,bad.floatValue);
        (void)[adapter performOneShot:MTFeatureInfiniteXP value:0];UBRequire(!ubXPCalls,"Invalid native bonus cannot reach the XP setter");}
    adapter=UBReset();UBSetInt(UBFProgress,0xc4,5);(void)[adapter performOneShot:MTFeatureInfiniteXP value:0];
    UBRequire(!ubXPCalls,"A level beyond the original table is not mistaken for valid maximum level");
    adapter=UBReset();(void)[adapter performOneShot:MTFeatureSkillPoints value:0];
    UBRequire(UBFixtureInt(UBFProgress,0xc8)==0 && ubPointCalls==1,"Minimum skill value is an explicit native action");
    (void)[adapter performOneShot:MTFeatureSkillPoints value:999999999];
    UBRequire(UBFixtureInt(UBFProgress,0xc8)==999999999 && ubPointCalls==2,"Maximum skill value keeps its original integer range");
    adapter=UBReset();UBSetPointer(UBFController,0x2d0,NULL);
    UBRequire([adapter captureContext].kind==MTSessionLoading,"Detached controller/player chains are rejected");
    adapter=UBReset();ubNetworkMode=1;
    UBRequire([adapter captureContext].kind==MTSessionNetwork && [adapter applyFeature:MTFeatureMovement wanted:YES value:2].active,"Network status preserves the valid local owner contract");
    [adapter releaseEffects];
    UBRequire(!munmap(ubObjects,UBFObjectCount*sizeof(*ubObjects)),"Remove synthetic anonymous pages");ubObjects=NULL;
    puts("PASS: 17 native effect branches, counted idle/active writes, weak owners, foreign changes, game thread, factor bounds and explicit actions; synthetic only.");
}}
