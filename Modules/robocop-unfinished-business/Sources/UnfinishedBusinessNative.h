// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import <Foundation/Foundation.h>
#include <mach-o/loader.h>
#include <stdbool.h>
#include <stdint.h>
typedef struct {int32_t index,serial;} UBWeak;
typedef struct {void **data;int32_t count,capacity;} UBActorArray;
typedef struct {
    BOOL valid;
    void **worldSlot,**macApplicationSlot,**slateSlot;
    int32_t **oneHitSlot;
    BOOL (*isGameThread)(void);
    void (*gameThreadCall)(dispatch_block_t,NSArray *,bool);
    void (*weakAssign)(UBWeak *,const void *);
    void *(*weakGet)(const UBWeak *);
    bool (*isA)(void *const *,void *);
    void *(*getPlayer)(void *),*(*getController)(void *,int);
    // This build passes nontrivial TSubclassOf values indirectly in x1.
    void *(*getComponent)(void *,void *const *);
    void *(*healthClass)(void),*(*weaponComponentClass)(void),*(*rifleClass)(void);
    void *(*getMovement)(void *),*(*getWeapon)(void *,bool),*(*getProgression)(void *);
    void (*setCanBeDamaged)(void *,bool),(*heal)(void *,float);
    int (*getClipCapacity)(void *);
    void *(*fppRifleClass)(void),*(*aiControllerClass)(void),*(*attributeClass)(void);
    void *(*actorWorld)(void *),*(*getAttributes)(void *),*(*getWorldSettings)(void *,bool,bool);
    void (*getActors)(void *,void *const *,UBActorArray *),(*freeMemory)(void *);
    bool (*oneHitEnabled)(void *),(*infiniteAmmoEnabled)(void *,bool);
    void (*fillClip)(void *);
    float (*getFireRate)(void *),(*getHitDamage)(void *,bool),(*getTime)(void *);
    void (*setTime)(void *,float);
    int (*getXPRequired)(void *);
    bool (*atMaxLevel)(void *);
    void (*setSkillPoints)(void *,int),(*addXP)(void *,int,uint8_t,bool);
    void *(*getViewport)(void),*(*getGameInstance)(void *);
    bool (*worldIsGame)(void *);
    int (*getNetMode)(void *);
    void (*setCapture)(void *,uint8_t),(*setLock)(void *,uint8_t),(*setHide)(void *,bool);
    void (*setPrecision)(void *,bool,const void *);
    void (*cursorLock)(void *,const int32_t *),(*cursorShow)(void *,bool),(*cursorType)(void *,int);
    void (*ignoreMove)(void *,bool),(*ignoreLook)(void *,bool);
    void (*releaseCapture)(void *,int),(*focusViewport)(void *,int);
} UBNativeAPI;
typedef BOOL (*UBReadMemory)(const void *,void *,size_t);
UBNativeAPI UBResolveNativeAPI(void);
// Same strict resolver used by the runtime; callers can supply bounded image reads.
UBNativeAPI UBResolveNativeAPIForImage(const struct mach_header_64 *,intptr_t,NSString *,UBReadMemory);
@interface UBInputController : NSObject
- (instancetype)initWithAPI:(UBNativeAPI)api;
// All methods execute only on the confirmed original GameThread.
- (BOOL)setWanted:(BOOL)wanted controller:(UBWeak)controller world:(UBWeak)world;
- (void)releaseInteraction;
@end
