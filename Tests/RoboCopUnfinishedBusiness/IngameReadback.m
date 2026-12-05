// SPDX-License-Identifier: GPL-3.0-only
// Optional read-only observer for a separately authorized original-game run.
// It contains no gameplay setter, command receiver, launcher or exit action.
#import <AppKit/AppKit.h>
#import "UnfinishedBusinessNative.h"
#import "GameIdentity.h"
#import "MHTProtocol.h"
#import "MemoryAccess.h"
#import "ReadbackPath.h"
#include <math.h>
#include <string.h>
#include <unistd.h>

static id UBProbeRead(void *owner,size_t offset,char kind) {
    size_t size=kind=='b' ? 1 : 4;uint32_t raw=0;
    if(!owner || (uintptr_t)owner>UINTPTR_MAX-offset ||
        !MTReadMemory((uint8_t *)owner+offset,&raw,size))return NSNull.null;
    if(kind=='f'){float value;memcpy(&value,&raw,4);return isfinite(value) ? @(value) : NSNull.null;}
    return kind=='b' ? @((uint8_t)raw) : @((int32_t)raw);
}
static void *UBProbePointer(void *owner,size_t offset) {
    void *result=NULL;
    if(owner && (uintptr_t)owner<=UINTPTR_MAX-offset)
        (void)MTReadMemory((uint8_t *)owner+offset,&result,sizeof(result));
    return result;
}
@interface UBReadbackProbe : NSObject {
    UBNativeAPI _api;
    BOOL _inFlight;
    NSString *_output,*_session;
    NSDictionary *_runtimeState;
    NSTimer *_timer;
    id _observer;
}
- (instancetype)initWithOutput:(NSString *)output session:(NSString *)session;
- (void)poll;
@end
@implementation UBReadbackProbe
- (instancetype)initWithOutput:(NSString *)output session:(NSString *)session {
    if((self=[super init])){
        _output=[output copy];_session=[session copy];
        _observer=[NSDistributedNotificationCenter.defaultCenter addObserverForName:MHTStateNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event){
                NSDictionary *message=MHTDecodeMessage(event.object);
                if(MHTMatchesSession(message,@"robocop-unfinished-business",self->_session,getpid()) &&
                    [message[@"state"] isKindOfClass:NSDictionary.class])self->_runtimeState=[message[@"state"] copy];
            }];
        _timer=[NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer){(void)timer;[self poll];}];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
        [self poll];
    }return self;
}
- (void)write:(NSDictionary *)snapshot {
    NSData *data=[NSJSONSerialization dataWithJSONObject:snapshot options:NSJSONWritingSortedKeys error:NULL];
    if(!data || data.length>65536){_inFlight=NO;return;}
    NSString *path=_output;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        if(UBReadbackOutputIsSafe(path))[data writeToFile:path options:NSDataWritingAtomic error:NULL];
        dispatch_async(dispatch_get_main_queue(),^{self->_inFlight=NO;});
    });
}
- (NSDictionary *)measure {
    if(!_api.valid || !_api.isGameThread())return @{@"nativeThread":@NO};
    void *world=UBProbePointer(_api.worldSlot,0);
    if(!world || !_api.worldIsGame(world))return @{@"nativeThread":@YES,@"ready":@NO};
    void *player=_api.getPlayer(world),*controller=_api.getController(world,0);
    if(!player || !controller || UBProbePointer(controller,0x2d0)!=player || UBProbePointer(player,0x2c8)!=controller ||
        _api.actorWorld(player)!=world || _api.actorWorld(controller)!=world)return @{@"nativeThread":@YES,@"ready":@NO};
    UBWeak owner={0};_api.weakAssign(&owner,player);
    if(!owner.serial || _api.weakGet(&owner)!=player)return @{@"nativeThread":@YES,@"ready":@NO};
    void *healthKind=_api.healthClass(),*weaponKind=_api.weaponComponentClass();
    void *health=_api.getComponent(player,&healthKind),*weaponComponent=_api.getComponent(player,&weaponKind);
    if(!health || UBProbePointer(health,0x90)!=player || !_api.isA(&health,healthKind))return @{@"nativeThread":@YES,@"ready":@NO};
    NSMutableDictionary *values=[@{@"nativeThread":@YES,@"ready":@YES,
        @"owner":@{@"index":@(owner.index),@"serial":@(owner.serial)},@"health":UBProbeRead(health,0x10c,'f'),
        @"maximumHealth":UBProbeRead(health,0x114,'f'),@"actorFlags":UBProbeRead(player,0x58,'i'),
        @"incomingDamageFactor":UBProbeRead(health,0x24c,'f'),@"naturalDamageMitigation":UBProbeRead(health,0x248,'f'),
        @"playerTime":UBProbeRead(player,0x68,'f')} mutableCopy];
    float time=_api.getTime(world);values[@"worldTime"]=isfinite(time) ? @(time) : NSNull.null;
    void *movement=_api.getMovement(player);
    if(movement && UBProbePointer(player,0x1770)==movement && UBProbePointer(movement,0x90)==player)
        values[@"movement"]=@{@"walk":UBProbeRead(movement,0x248,'f'),@"crouch":UBProbeRead(movement,0x24c,'f'),
            @"run":UBProbeRead(movement,0xfe0,'f'),@"sprint":UBProbeRead(movement,0xfe4,'f')};
    void *weapon=weaponComponent && UBProbePointer(weaponComponent,0x90)==player ? _api.getWeapon(weaponComponent,false) : NULL;
    UBWeak weaponOwner={0};
    if(weapon && MTReadMemory((uint8_t *)weapon+0x4bc,&weaponOwner,sizeof(weaponOwner)) &&
        _api.weakGet(&weaponOwner)==player && _api.isA(&weapon,_api.fppRifleClass())){
        float rate=_api.getFireRate(weapon),damage=_api.getHitDamage(weapon,true);
        values[@"weapon"]=@{@"magazine":UBProbeRead(weapon,0x710,'i'),@"capacity":@(_api.getClipCapacity(weapon)),
            @"reserveFlag":UBProbeRead(weapon,0x90c,'b'),@"consumeMagazine":UBProbeRead(weapon,0xa98,'b'),
            @"fireRate":isfinite(rate)?@(rate):NSNull.null,@"hitDamage":isfinite(damage)?@(damage):NSNull.null,
            @"spread":UBProbeRead(weapon,0x90e,'b'),@"pelletSpread":UBProbeRead(weapon,0xa68,'f'),
            @"recoil":UBProbeRead(weapon,0x93c,'b'),@"shotShake":@(UBProbePointer(weapon,0x9e8)!=NULL),
            @"aimingShotShake":@(UBProbePointer(weapon,0x9f0)!=NULL),@"oneHit":@(_api.oneHitEnabled(weapon))};
    }
    void *progress=_api.getProgression(world),*attributes=_api.getAttributes(player);
    if(progress)values[@"progression"]=@{@"experience":UBProbeRead(progress,0xc0,'i'),@"level":UBProbeRead(progress,0xc4,'i'),
        @"skillPoints":UBProbeRead(progress,0xc8,'i'),@"maxLevel":@(_api.atMaxLevel(progress))};
    if(attributes && _api.isA(&attributes,_api.attributeClass()))values[@"experienceBonuses"]=@{
        @"generalCurrent":UBProbeRead(attributes,0x1ec,'f'),@"generalBase":UBProbeRead(attributes,0x1e8,'f'),
        @"deductionCurrent":UBProbeRead(attributes,0x11c,'f'),@"deductionBase":UBProbeRead(attributes,0x118,'f')};
    if(_api.weakGet(&owner)!=player)return @{@"nativeThread":@YES,@"ready":@NO};
    return values;
}
- (void)poll {
    if(_inFlight)return;_inFlight=YES;if(!_api.valid)_api=UBResolveNativeAPI();
    if(!_api.valid){[self write:@{@"pid":@(getpid()),@"module":@"robocop-unfinished-business",@"buildMatched":@NO}];return;}
    NSDictionary *runtime=_runtimeState ?: @{};
    _api.gameThreadCall(^{@autoreleasepool{
        NSDictionary *native=[self measure];
        NSDictionary *snapshot=@{@"pid":@(getpid()),@"module":@"robocop-unfinished-business",@"buildMatched":@YES,
            @"time":@(NSDate.date.timeIntervalSince1970),@"native":native,@"runtime":runtime};
        dispatch_async(dispatch_get_main_queue(),^{[self write:snapshot];});
    }},@[NSDefaultRunLoopMode,NSEventTrackingRunLoopMode,NSModalPanelRunLoopMode],false);
}
@end

__attribute__((constructor)) static void UBStartReadback(void) {
    // Defer configuration and disk reads until after the original loader returns.
    dispatch_async(dispatch_get_main_queue(),^{@autoreleasepool{
        NSDictionary *environment=NSProcessInfo.processInfo.environment;
        NSString *output=environment[@"MT_UB_PROBE_OUTPUT"],*session=environment[@"MHT_SESSION"];
        if(![environment[@"MHT_MODULE"] isEqual:@"robocop-unfinished-business"] ||
            ![[NSUUID alloc]initWithUUIDString:session] || !UBReadbackOutputIsSafe(output))return;
        NSDictionary *configuration=MTLoadConfiguration(environment[@"MHT_CONFIG"],NULL);
        NSDictionary *profile=MTFindProfile(configuration,environment[@"MHT_PROFILE"]);
        if(!MTCurrentProcessMatches(profile,environment[@"MHT_TARGET"]))return;
        static UBReadbackProbe *probe;probe=[[UBReadbackProbe alloc]initWithOutput:output session:session];
        (void)probe;
    }});
}
