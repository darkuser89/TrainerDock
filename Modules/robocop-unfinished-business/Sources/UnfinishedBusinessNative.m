// SPDX-License-Identifier: GPL-3.0-only
#import "UnfinishedBusinessNative.h"
#import "UnfinishedBusinessBindings.h"
#import "MemoryAccess.h"
#import <AppKit/AppKit.h>
#import <mach-o/dyld.h>
#import <objc/message.h>
#include <string.h>

static BOOL realGameThread(void) {
    // The inspected instance method compares against the registered thread slot;
    // unlike +gameThread, it never falls back to AppKit's main thread.
    SEL selector=NSSelectorFromString(@"isGameThread");
    return [NSThread respondsToSelector:selector] && ((BOOL(*)(id,SEL))objc_msgSend)(NSThread.class,selector);
}
static uintptr_t addressWithSlide(uintptr_t address,intptr_t slide) {
    if(slide>=0)return address<=UINTPTR_MAX-(uintptr_t)slide ? address+(uintptr_t)slide : 0;
    uintptr_t magnitude=(uintptr_t)(-(slide+1))+1;
    return address>=magnitude ? address-magnitude : 0;
}
UBNativeAPI UBResolveNativeAPIForImage(const struct mach_header_64 *header,intptr_t slide,NSString *bundle,UBReadMemory readMemory) {
    UBNativeAPI api={0};struct mach_header_64 h={0};
    if(!readMemory || !header || ![bundle isEqual:UB_EXPECTED_BUNDLE] || !readMemory(header,&h,sizeof(h))
       || h.magic!=MH_MAGIC_64 || h.cputype!=CPU_TYPE_ARM64 || h.filetype!=MH_EXECUTE
       || !h.ncmds || h.ncmds>4096 || h.sizeofcmds>1024*1024 || h.sizeofcmds<sizeof(struct uuid_command))return api;
    uintptr_t commands=(uintptr_t)header+sizeof(h);
    if(commands<(uintptr_t)header || commands>UINTPTR_MAX-h.sizeofcmds)return api;
    NSUInteger offset=0;BOOL uuid=NO;
    for(uint32_t i=0;i<h.ncmds;i++){
        struct load_command c={0};
        if(offset>h.sizeofcmds || sizeof(c)>h.sizeofcmds-offset || !readMemory((void *)(commands+offset),&c,sizeof(c))
           || c.cmdsize<sizeof(c) || c.cmdsize>h.sizeofcmds-offset)return api;
        if(c.cmd==LC_UUID){
            struct uuid_command u={0};
            if(uuid || c.cmdsize!=sizeof(u) || !readMemory((void *)(commands+offset),&u,sizeof(u))
               || ![[[NSUUID alloc]initWithUUIDBytes:u.uuid].UUIDString isEqual:UB_EXPECTED_UUID])return api;
            uuid=YES;
        }
        offset+=c.cmdsize;
    }
    if(!uuid || offset!=h.sizeofcmds)return api;
    for(size_t i=0;i<sizeof(ubBindings)/sizeof(*ubBindings);i++){
        uint8_t bytes[16];uintptr_t address=addressWithSlide(ubBindings[i].address,slide);
        if(!address || !readMemory((void *)address,bytes,sizeof(bytes)) || memcmp(bytes,ubBindings[i].bytes,sizeof(bytes)))return api;
    }
#define BIND(field) for(size_t i=0;i<sizeof(ubBindings)/sizeof(*ubBindings);i++)if(!strcmp(ubBindings[i].name,#field))api.field=(__typeof__(api.field))addressWithSlide(ubBindings[i].address,slide)
    BIND(gameThreadCall);BIND(weakAssign);BIND(weakGet);BIND(isA);BIND(getPlayer);BIND(getController);
    BIND(getComponent);BIND(healthClass);BIND(weaponComponentClass);BIND(rifleClass);BIND(getMovement);BIND(getWeapon);BIND(getProgression);
    BIND(setCanBeDamaged);BIND(heal);BIND(getClipCapacity);BIND(setSkillPoints);BIND(addXP);BIND(getViewport);BIND(getGameInstance);
    BIND(worldIsGame);BIND(getNetMode);BIND(setCapture);BIND(setLock);BIND(setHide);BIND(setPrecision);BIND(cursorLock);BIND(cursorShow);
    BIND(cursorType);BIND(ignoreMove);BIND(ignoreLook);BIND(releaseCapture);BIND(focusViewport);BIND(fppRifleClass);BIND(aiControllerClass);
    BIND(attributeClass);BIND(actorWorld);BIND(getAttributes);BIND(getWorldSettings);BIND(getActors);BIND(freeMemory);BIND(oneHitEnabled);
    BIND(infiniteAmmoEnabled);BIND(fillClip);BIND(getFireRate);BIND(getHitDamage);BIND(getTime);BIND(setTime);BIND(getXPRequired);BIND(atMaxLevel);
#undef BIND
#define GLOBAL(field) for(size_t i=0;i<sizeof(ubGlobals)/sizeof(*ubGlobals);i++)if(!strcmp(ubGlobals[i].name,#field)){uintptr_t address=addressWithSlide(ubGlobals[i].address,slide);if(!address)return (UBNativeAPI){0};api.field=(__typeof__(api.field))address;}
    GLOBAL(worldSlot);GLOBAL(macApplicationSlot);GLOBAL(slateSlot);GLOBAL(oneHitSlot);
#undef GLOBAL
    api.isGameThread=realGameThread;api.valid=YES;return api;
}
UBNativeAPI UBResolveNativeAPI(void) {
    for(uint32_t i=0;i<_dyld_image_count();i++){
        const struct mach_header_64 *h=(const void *)_dyld_get_image_header(i);
        if(h && h->magic==MH_MAGIC_64 && h->filetype==MH_EXECUTE)
            return UBResolveNativeAPIForImage(h,_dyld_get_image_vmaddr_slide(i),NSBundle.mainBundle.bundleIdentifier,MTReadMemory);
    }return (UBNativeAPI){0};
}

static BOOL readAt(void *object,size_t offset,void *out,size_t count) {
    return object && (uintptr_t)object<=UINTPTR_MAX-offset && MTReadMemory((uint8_t *)object+offset,out,count);
}
typedef struct {
    uint8_t capture,lock,hide,show,visible,hidden,precision,moveCount,lookCount;
    int32_t type,rect[4];
} UBInputSnapshot;
typedef struct {
    BOOL owned,releasing,moveOwned,lookOwned,moveReleased,lookReleased;UBWeak controller,viewport,instance,world;
    void *application,*cursor;UBInputSnapshot original;
} UBInputLease;
@implementation UBInputController {
    UBNativeAPI _api;UBInputLease _lease;NSString *_focus;
}
- (instancetype)initWithAPI:(UBNativeAPI)api{if((self=[super init]))_api=api;return self;}
- (void *)resolve:(UBWeak)weak{return weak.serial ? _api.weakGet(&weak) : NULL;}
- (UBWeak)weak:(void *)object{UBWeak weak={0};if(object)_api.weakAssign(&weak,object);return weak;}
- (NSString *)focus:(void *)instance {
    if(!instance)return @"";
    void *data=NULL;int32_t count=0;
    if(!readAt(instance,0x3a8,&data,sizeof(data)) || !readAt(instance,0x3b0,&count,sizeof(count)) || count<0 || count>1024)return nil;
    if(!count)return @"";
    unichar text[1024];if(!data || !MTReadMemory(data,text,(size_t)count*sizeof(unichar)))return nil;
    return [[NSString alloc]initWithCharacters:text length:text[count-1] ? count : count-1];
}
- (BOOL)readSnapshot:(UBInputSnapshot *)state controller:(void *)pc viewport:(void *)viewport application:(void *)app cursor:(void *)cursor {
    memset(state,0,sizeof(*state));
    if(!app || !cursor || !readAt(app,0xa0,&state->precision,1) || !readAt(cursor,0x110,&state->visible,1)
       || !readAt(cursor,0x111,&state->hidden,1) || !readAt(cursor,8,&state->type,4) || !readAt(cursor,0x100,state->rect,sizeof(state->rect)))return NO;
    if(pc && (!readAt(pc,0x544,&state->show,1) || !readAt(pc,0x321,&state->moveCount,1) || !readAt(pc,0x322,&state->lookCount,1)))return NO;
    if(viewport && (!readAt(viewport,0x3a2,&state->capture,1) || !readAt(viewport,0x3a4,&state->lock,1) || !readAt(viewport,0x3a3,&state->hide,1)))return NO;
    return state->precision<=1 && state->visible<=1 && state->hidden<=1 && state->hide<=1 && state->capture<=4 && state->lock<=3 && state->type>=-1 && state->type<=32;
}
- (BOOL)restoreByte:(void *)object offset:(size_t)offset own:(uint8_t)own original:(uint8_t)original setter:(dispatch_block_t)setter {
    uint8_t now=0;if(!readAt(object,offset,&now,1))return NO;
    if(now!=own || now==original)return YES;
    setter();return readAt(object,offset,&now,1) && now==original;
}
- (void)releaseInteraction {
    if(!_api.valid || !_api.isGameThread() || !_lease.owned)return;
    _lease.releasing=YES;
    void *pc=[self resolve:_lease.controller],*viewport=[self resolve:_lease.viewport],*instance=[self resolve:_lease.instance];
    void *world=NULL,*application=NULL;
    if(!readAt(_api.worldSlot,0,&world,sizeof(world)) || !readAt(_api.macApplicationSlot,0,&application,sizeof(application)))return;
    void *current=world ? _api.getGameInstance(world) : NULL;uint8_t move=0,look=0;
    if(pc && (!readAt(pc,0x321,&move,1) || !readAt(pc,0x322,&look,1)))return;
    BOOL sameFocus=[self resolve:_lease.world]==world && (_lease.instance.serial ? instance && instance==current && [_focus isEqual:[self focus:instance]] : !current)
        && (!_lease.controller.serial || (pc && move==_lease.original.moveCount+(_lease.moveOwned&&!_lease.moveReleased?1:0) && look==_lease.original.lookCount+(_lease.lookOwned&&!_lease.lookReleased?1:0)));
    BOOL complete=YES;
    if(pc){
        // Each acquired reason is decremented at most once, even when its later
        // readback temporarily fails. Additional native/menu reasons survive.
        if(_lease.moveOwned){
            if(!_lease.moveReleased && move>_lease.original.moveCount){_lease.moveReleased=YES;_api.ignoreMove(pc,false);}
            if(readAt(pc,0x321,&move,1))_lease.moveOwned=NO;else complete=NO;
        }
        if(_lease.lookOwned){
            if(!_lease.lookReleased && look>_lease.original.lookCount){_lease.lookReleased=YES;_api.ignoreLook(pc,false);}
            if(readAt(pc,0x322,&look,1))_lease.lookOwned=NO;else complete=NO;
        }
        if(sameFocus){
            uint8_t flags=0;
            if(!readAt(pc,0x544,&flags,1))complete=NO;
            else if((flags&1) && !( _lease.original.show&1)){
                if(!MTWriteByte(pc,0x544,flags&~1) || !readAt(pc,0x544,&flags,1) || (flags&1))complete=NO;
            }
        }
    }else {_lease.moveOwned=NO;_lease.lookOwned=NO;}
    if(sameFocus && viewport){
        complete&=[self restoreByte:viewport offset:0x3a2 own:0 original:_lease.original.capture setter:^{self->_api.setCapture(viewport,self->_lease.original.capture);}];
        complete&=[self restoreByte:viewport offset:0x3a4 own:0 original:_lease.original.lock setter:^{self->_api.setLock(viewport,self->_lease.original.lock);}];
        complete&=[self restoreByte:viewport offset:0x3a3 own:0 original:_lease.original.hide setter:^{self->_api.setHide(viewport,self->_lease.original.hide);}];
    }
    // Never force physical mouse capture while the game is in the background.
    if(sameFocus && NSRunningApplication.currentApplication.active && application==_lease.application){
        void *cursor=NULL;if(!readAt(application,8,&cursor,sizeof(cursor)))complete=NO;
        else if(cursor==_lease.cursor){
            complete&=[self restoreByte:application offset:0xa0 own:0 original:_lease.original.precision setter:^{self->_api.setPrecision(application,self->_lease.original.precision,NULL);}];
            complete&=[self restoreByte:cursor offset:0x110 own:1 original:_lease.original.visible setter:^{self->_api.cursorShow(cursor,self->_lease.original.visible);}];
            int32_t type=0,rect[4];
            if(!readAt(cursor,8,&type,sizeof(type)))complete=NO;
            else if(type==1 && type!=_lease.original.type){_api.cursorType(cursor,_lease.original.type);if(!readAt(cursor,8,&type,sizeof(type)) || type!=_lease.original.type)complete=NO;}
            if(!readAt(cursor,0x100,rect,sizeof(rect)))complete=NO;
            else if(!rect[0] && !rect[1] && !rect[2] && !rect[3]){
                memcpy(rect,_lease.original.rect,sizeof(rect));
                if(rect[2]<INT32_MAX && rect[3]<INT32_MAX && rect[2]>rect[0] && rect[3]>rect[1]){
                    rect[2]++;rect[3]++;_api.cursorLock(cursor,rect);
                    if(!readAt(cursor,0x100,rect,sizeof(rect)) || memcmp(rect,_lease.original.rect,sizeof(rect)))complete=NO;
                }
            }
        }
    }
    if(complete){memset(&_lease,0,sizeof(_lease));_focus=nil;}
}
- (BOOL)setWanted:(BOOL)wanted controller:(UBWeak)controller world:(UBWeak)world {
    if(!_api.valid || !_api.isGameThread())return NO;
    if(!wanted){[self releaseInteraction];return NO;}
    if(_lease.releasing){[self releaseInteraction];if(_lease.owned)return NO;}
    void *pc=[self resolve:controller],*w=[self resolve:world],*viewport=_api.getViewport();
    void *app=NULL,*cursor=NULL,*slate=NULL;
    if(!readAt(_api.macApplicationSlot,0,&app,sizeof(app)) || !app || !readAt(app,8,&cursor,sizeof(cursor)) || !cursor
       || !readAt(_api.slateSlot,0,&slate,sizeof(slate)) || !slate)return NO;
    if(_lease.owned && ([self resolve:_lease.controller]!=pc || [self resolve:_lease.world]!=w || [self resolve:_lease.viewport]!=viewport || _lease.application!=app || _lease.cursor!=cursor)){
        [self releaseInteraction];if(_lease.owned)return NO;
    }
    if(!_lease.owned){
        UBInputSnapshot initial;if(![self readSnapshot:&initial controller:pc viewport:viewport application:app cursor:cursor] || initial.moveCount==255 || initial.lookCount==255 || initial.precision!=initial.hidden)return NO;
        BOOL hasRect=initial.rect[0] || initial.rect[1] || initial.rect[2] || initial.rect[3];
        if(hasRect && (initial.rect[2]<=initial.rect[0] || initial.rect[3]<=initial.rect[1] || initial.rect[2]==INT32_MAX || initial.rect[3]==INT32_MAX))return NO;
        void *instance=w ? _api.getGameInstance(w) : NULL;_focus=[self focus:instance];if(!_focus)return NO;
        _lease=(UBInputLease){.owned=YES,.controller=controller,.world=world,.viewport=[self weak:viewport],.instance=[self weak:instance],.application=app,.cursor=cursor,.original=initial};
        if(pc){_lease.moveOwned=YES;_api.ignoreMove(pc,true);_lease.lookOwned=YES;_api.ignoreLook(pc,true);}
    }
    if(viewport){_api.setCapture(viewport,0);_api.setLock(viewport,0);_api.setHide(viewport,false);}
    _api.releaseCapture(slate,-1);
    _api.setPrecision(app,false,NULL);_api.cursorLock(cursor,NULL);_api.cursorType(cursor,1);_api.cursorShow(cursor,true);
    uint8_t flags=0;BOOL wroteShow=!pc || (readAt(pc,0x544,&flags,1) && MTWriteByte(pc,0x544,flags|1));
    UBInputSnapshot final;BOOL success=wroteShow && [self readSnapshot:&final controller:pc viewport:viewport application:app cursor:cursor]
        && !final.precision && !final.hidden && final.visible==1 && final.type==1
        && !final.rect[0] && !final.rect[1] && !final.rect[2] && !final.rect[3]
        && (!viewport || (!final.capture && !final.lock && !final.hide))
        && (!pc || ((final.show&1) && final.moveCount==_lease.original.moveCount+1 && final.lookCount==_lease.original.lookCount+1));
    if(!success)[self releaseInteraction];return success;
}
@end
