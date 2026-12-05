// SPDX-License-Identifier: GPL-3.0-only
// Synthetic owners and memory remain exclusively in this isolated test process.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#define MTReadMemory UBInputTestRead
#define MTWriteByte UBInputTestWrite
#import "../../Modules/robocop-unfinished-business/Sources/UnfinishedBusinessNative.m"
#undef MTReadMemory
#undef MTWriteByte
#include <stdio.h>
#include <stdlib.h>

static uint8_t player[0x600],viewport[0x500],application[0x200],cursor[0x200],world[32],instance[0x400],slate[32];
static void *worldPointer,*appPointer,*slatePointer;
static void *objects[8];static int32_t serials[8];
static BOOL onGameThread=YES,foreground=YES,failCaptureRestore=NO;
static const void *unreadable,*unwritable,*blockAfterShow;
static NSUInteger inputCalls,moveCalls,lookCalls,physicalRestores;
static BOOL contains(const void *start,size_t size,const void *address,size_t count){uintptr_t a=(uintptr_t)address,s=(uintptr_t)start;return a>=s && a-s<=size && count<=size-(a-s);}
BOOL UBInputTestRead(const void *address,void *out,size_t count){
    if(unreadable && (uintptr_t)unreadable>=(uintptr_t)address && (uintptr_t)unreadable-(uintptr_t)address<count)return NO;
    BOOL valid=contains(player,sizeof(player),address,count)||contains(viewport,sizeof(viewport),address,count)||contains(application,sizeof(application),address,count)||contains(cursor,sizeof(cursor),address,count)||contains(world,sizeof(world),address,count)||contains(instance,sizeof(instance),address,count)||contains(slate,sizeof(slate),address,count)
        ||contains(&worldPointer,sizeof(worldPointer),address,count)||contains(&appPointer,sizeof(appPointer),address,count)||contains(&slatePointer,sizeof(slatePointer),address,count);
    if(valid)memcpy(out,address,count);return valid;
}
BOOL UBInputTestWrite(void *object,size_t offset,uint8_t value){uint8_t *target=(uint8_t *)object+offset;if(target==unwritable)return NO;uint8_t old=0;if(!UBInputTestRead(target,&old,1))return NO;*target=value;inputCalls++;return YES;}
static void assign(UBWeak *weak,const void *object){*weak=(UBWeak){0};for(int i=1;i<8;i++)if(objects[i]==object){*weak=(UBWeak){i,serials[i]};return;}}
static void *resolve(const UBWeak *weak){return weak->index>0 && weak->index<8 && weak->serial==serials[weak->index] ? objects[weak->index] : NULL;}
static BOOL gameThread(void){return onGameThread;}
static void *getViewport(void){return viewport;}
static void *getInstance(void *value){return value==world ? instance : NULL;}
static void capture(void *object,uint8_t value){inputCalls++;if(!(failCaptureRestore && value==2))((uint8_t *)object)[0x3a2]=value;}
static void lock(void *object,uint8_t value){inputCalls++;((uint8_t *)object)[0x3a4]=value;}
static void hide(void *object,bool value){inputCalls++;((uint8_t *)object)[0x3a3]=value;}
static void precision(void *object,bool value,const void *window){(void)window;inputCalls++;((uint8_t *)object)[0xa0]=value;cursor[0x111]=value;if(value)physicalRestores++;}
static void show(void *object,bool value){inputCalls++;((uint8_t *)object)[0x110]=value;if(blockAfterShow){unreadable=blockAfterShow;blockAfterShow=NULL;}}
static void type(void *object,int value){inputCalls++;memcpy((uint8_t *)object+8,&value,4);}
static void cursorLock(void *object,const int32_t *rect){inputCalls++;int32_t copy[4]={0};if(rect){memcpy(copy,rect,sizeof(copy));copy[2]--;copy[3]--;physicalRestores++;}memcpy((uint8_t *)object+0x100,copy,sizeof(copy));}
static void ignoreMove(void *object,bool enabled){inputCalls++;moveCalls++;uint8_t *counter=(uint8_t *)object+0x321;if(enabled)(*counter)++;else if(*counter)(*counter)--;}
static void ignoreLook(void *object,bool enabled){inputCalls++;lookCalls++;uint8_t *counter=(uint8_t *)object+0x322;if(enabled)(*counter)++;else if(*counter)(*counter)--;}
static void releaseCapture(void *object,int user){(void)object;(void)user;inputCalls++;}
static void focusViewport(void *object,int cause){(void)object;(void)cause;inputCalls++;}
@interface UBTestRunningApplication : NSRunningApplication @end
@implementation UBTestRunningApplication
- (BOOL)isActive{return foreground;}
@end
static NSRunningApplication *fakeApplication;
static id currentApplication(id cls,SEL selector){(void)cls;(void)selector;return fakeApplication;}
static void check(BOOL condition,const char *message){if(!condition){fprintf(stderr,"FAIL: %s\n",message);exit(1);}}
static UBWeak weak(void *object){UBWeak result;assign(&result,object);return result;}
static UBNativeAPI api(void){return (UBNativeAPI){.valid=YES,.worldSlot=&worldPointer,.macApplicationSlot=&appPointer,.slateSlot=&slatePointer,.isGameThread=gameThread,.weakAssign=assign,.weakGet=resolve,.getViewport=getViewport,.getGameInstance=getInstance,.setCapture=capture,.setLock=lock,.setHide=hide,.setPrecision=precision,.cursorShow=show,.cursorType=type,.cursorLock=cursorLock,.ignoreMove=ignoreMove,.ignoreLook=ignoreLook,.releaseCapture=releaseCapture,.focusViewport=focusViewport};}
static UBInputController *reset(void){
    memset(player,0,sizeof(player));memset(viewport,0,sizeof(viewport));memset(application,0,sizeof(application));memset(cursor,0,sizeof(cursor));memset(instance,0,sizeof(instance));
    objects[1]=player;objects[2]=viewport;objects[3]=world;objects[4]=instance;for(int i=1;i<8;i++)serials[i]=100+i;
    worldPointer=world;appPointer=application;slatePointer=slate;void *p=cursor;memcpy(application+8,&p,sizeof(p));
    application[0xa0]=1;cursor[0x111]=1;int32_t kind=4,rect[]={10,20,99,199};memcpy(cursor+8,&kind,4);memcpy(cursor+0x100,rect,sizeof(rect));
    viewport[0x3a2]=2;viewport[0x3a4]=1;viewport[0x3a3]=1;player[0x544]=0xa0;player[0x321]=2;player[0x322]=3;
    onGameThread=YES;foreground=YES;failCaptureRestore=NO;unreadable=NULL;unwritable=NULL;blockAfterShow=NULL;inputCalls=moveCalls=lookCalls=physicalRestores=0;
    return [[UBInputController alloc]initWithAPI:api()];
}
static BOOL openInput(UBInputController *input){return [input setWanted:YES controller:weak(player) world:weak(world)];}
static void closeInput(UBInputController *input){[input setWanted:NO controller:weak(player) world:weak(world)];}
static void original(void){
    int32_t kind=0,rect[4],expected[]={10,20,99,199};memcpy(&kind,cursor+8,4);memcpy(rect,cursor+0x100,sizeof(rect));
    check(player[0x321]==2 && player[0x322]==3,"only own input reasons released");
    check(player[0x544]==0xa0,"show mask restored without replacing adjacent flags");
    check(viewport[0x3a2]==2 && viewport[0x3a4]==1 && viewport[0x3a3]==1,"viewport baseline restored");
    check(application[0xa0]==1 && !cursor[0x110] && cursor[0x111]==1 && kind==4 && !memcmp(rect,expected,sizeof(rect)),"precision cursor type visibility and original rectangle restored");
}
int main(void){@autoreleasepool{
    fakeApplication=[UBTestRunningApplication new];Method method=class_getClassMethod(NSRunningApplication.class,@selector(currentApplication));IMP originalMethod=method_setImplementation(method,(IMP)currentApplication);
    UBInputController *input=reset();for(int i=0;i<100;i++)closeInput(input);check(!inputCalls,"idle release performs no native input work");
    check(openInput(input),"real input implementation confirms every captured layer");
    for(int i=0;i<100;i++)check(openInput(input),"unchanged input request remains valid");
    check(moveCalls==1 && lookCalls==1 && player[0x321]==3 && player[0x322]==4,"repeated requests never stack input reasons");closeInput(input);original();
    check(openInput(input),"second activation works");closeInput(input);original();

    const void *required[]={application+0xa0,cursor+0x110,cursor+0x111,cursor+8,cursor+0x100,player+0x544,player+0x321,player+0x322,viewport+0x3a2,viewport+0x3a4,viewport+0x3a3,&slatePointer};
    for(size_t i=0;i<sizeof(required)/sizeof(*required);i++){
        input=reset();unreadable=required[i];check(!openInput(input) && !inputCalls,"missing mandatory baseline cannot mutate input or claim success");unreadable=NULL;original();
    }
    input=reset();cursor[0x111]=0;check(!openInput(input) && !inputCalls,"inconsistent precision layers are not stolen");
    input=reset();onGameThread=NO;check(!openInput(input) && !inputCalls,"wrong thread never touches native input");onGameThread=YES;
    input=reset();check(openInput(input),"acquire before foreign changes");viewport[0x3a2]=3;player[0x544]|=4;int32_t foreignType=5;memcpy(cursor+8,&foreignType,4);closeInput(input);
    check(viewport[0x3a2]==3 && player[0x544]==0xa4,"foreign capture and independent show flags survive release");int32_t currentType;memcpy(&currentType,cursor+8,4);check(currentType==5,"foreign cursor type survives release");
    input=reset();check(openInput(input),"acquire before additional menu reasons");player[0x321]++;player[0x322]++;closeInput(input);check(player[0x321]==3 && player[0x322]==4,"additional menu input reasons remain");check(!physicalRestores,"foreign menu state prevents physical recapture");
    input=reset();check(openInput(input),"acquire before focus-mode change");unichar text[]={'x',0};memcpy(instance+0x100,text,sizeof(text));void *data=instance+0x100;int32_t count=2;memcpy(instance+0x3a8,&data,sizeof(data));memcpy(instance+0x3b0,&count,4);closeInput(input);
    check(!physicalRestores && viewport[0x3a2]==0,"unknown or changed focus cannot restore an old capture mode");
    input=reset();check(openInput(input),"acquire before owner expiry");serials[1]++;closeInput(input);check(player[0x321]==3 && player[0x322]==4 && !physicalRestores,"expired weak owner receives no writes");
    input=reset();check(openInput(input),"acquire before a failed own flag restoration");unwritable=player+0x544;closeInput(input);check((player[0x544]&1)!=0,"failed restoration is not reported as finished");unwritable=NULL;closeInput(input);original();check(moveCalls==2 && lookCalls==2,"retry does not remove a second input reason");
    input=reset();check(openInput(input),"acquire before native setter readback failure");failCaptureRestore=YES;closeInput(input);check(viewport[0x3a2]==0,"failed native capture restore remains pending");check(!openInput(input) && moveCalls==2 && lookCalls==2,"pending restoration blocks reacquisition and additional ignore reasons");failCaptureRestore=NO;closeInput(input);original();
    input=reset();blockAfterShow=application+0xa0;check(!openInput(input),"a missing final native readback never claims active input");unreadable=NULL;closeInput(input);original();
    input=reset();check(openInput(input),"acquire before unreadable own state");unreadable=application+0xa0;closeInput(input);unreadable=NULL;closeInput(input);original();
    input=reset();check(openInput(input),"acquire before wrong-thread release");onGameThread=NO;closeInput(input);check(player[0x321]==3,"wrong-thread release waits for confirmed engine thread");onGameThread=YES;closeInput(input);original();
    input=reset();check(openInput(input),"acquire before background transition");foreground=NO;closeInput(input);check(!physicalRestores && player[0x321]==2 && player[0x322]==3,"focus loss releases own reasons without binding the background mouse");
    method_setImplementation(method,originalMethod);
    puts("PASS: original input controller paths, mandatory reads, own reasons, foreign changes, owner expiry, retryable release, reactivation and background focus. No games launched.");
}return 0;}
