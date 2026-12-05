// SPDX-License-Identifier: GPL-3.0-only
// The actual resolver validates synthetic headers and sparse guarded bytes.
#import <Foundation/Foundation.h>
#import <mach-o/loader.h>
#import "UnfinishedBusinessNative.h"
#import "MemoryAccess.h"
#import "UnfinishedBusinessBindings.h"
#include <string.h>

static NSInteger ubBrokenGuard=-1, ubMissingGuard=-1;
static NSUInteger ubBindingReads;
static intptr_t ubFixtureSlide;
static const void *ubResolverHeaderBytes;
static size_t ubResolverHeaderLength;
static BOOL UBResolverFixtureRead(const void *p,void *out,size_t count){
    uintptr_t at=(uintptr_t)p,start=(uintptr_t)ubResolverHeaderBytes;
    if(at>=start && at-start<=ubResolverHeaderLength && count<=ubResolverHeaderLength-(at-start)){
        memcpy(out,p,count);return YES;
    }
    ubBindingReads++;
    for(size_t i=0;i<sizeof(ubBindings)/sizeof(*ubBindings);i++){
        const UBBinding *binding=&ubBindings[i];
        if((uintptr_t)p!=binding->address+ubFixtureSlide || count!=sizeof(binding->bytes))continue;
        if((NSInteger)i==ubMissingGuard)return NO;
        memcpy(out,binding->bytes,count);if((NSInteger)i==ubBrokenGuard)((uint8_t *)out)[count-1]^=1;
        return YES;
    }
    return NO;
}
// The process resolver is never authorized to read this test process as a game.
static BOOL UBResolverNoProcessRead(const void *p,void *out,size_t count){(void)p;(void)out;(void)count;return NO;}
static BOOL UBResolverNoProcessWrite(void *p,size_t offset,uint8_t value){(void)p;(void)offset;(void)value;return NO;}
#define MTReadMemory UBResolverNoProcessRead
#define MTWriteByte UBResolverNoProcessWrite
#import "../../Modules/robocop-unfinished-business/Sources/UnfinishedBusinessNative.m"
#undef MTWriteByte
#undef MTReadMemory

typedef struct {struct mach_header_64 header;struct uuid_command uuid,duplicate;} UBResolverImage;
static UBResolverImage ubResolverImage;
static void UBResolverRequire(BOOL ok,const char *why){if(!ok){fprintf(stderr,"FAIL: %s\n",why);abort();}}
static void UBResolverPrepare(void){
    memset(&ubResolverImage,0,sizeof(ubResolverImage));
    ubResolverHeaderBytes=&ubResolverImage;ubResolverHeaderLength=sizeof(ubResolverImage);
    ubResolverImage.header=(struct mach_header_64){MH_MAGIC_64,CPU_TYPE_ARM64,CPU_SUBTYPE_ARM64_ALL,MH_EXECUTE,1,sizeof(struct uuid_command),0,0};
    ubResolverImage.uuid.cmd=LC_UUID;ubResolverImage.uuid.cmdsize=sizeof(struct uuid_command);
    [[[NSUUID alloc]initWithUUIDString:UB_EXPECTED_UUID] getUUIDBytes:ubResolverImage.uuid.uuid];
    ubBrokenGuard=ubMissingGuard=-1;ubBindingReads=0;ubFixtureSlide=0x200000000LL;
}
static UBNativeAPI UBResolveFixture(NSString *bundle){
    return UBResolveNativeAPIForImage(&ubResolverImage.header,ubFixtureSlide,bundle,UBResolverFixtureRead);
}
int main(void){@autoreleasepool{
    UBResolverPrepare();UBNativeAPI api=UBResolveFixture(UB_EXPECTED_BUNDLE);
    UBResolverRequire(api.valid && ubBindingReads==sizeof(ubBindings)/sizeof(*ubBindings),"Exact original identity checks every guarded instruction span");
    for(size_t i=0;i<sizeof(ubBindings)/sizeof(*ubBindings);i++){
        if(!strcmp(ubBindings[i].name,"gameThreadCall"))UBResolverRequire((uintptr_t)api.gameThreadCall==ubBindings[i].address+ubFixtureSlide,"Native game-thread entry has the independently bound address");
        UBResolverPrepare();ubBrokenGuard=(NSInteger)i;
        UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid,"Each individually corrupted original guard rejects the complete API");
        UBResolverPrepare();ubMissingGuard=(NSInteger)i;
        UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid,"Each unreadable original guard rejects the complete API");
    }
    UBResolverPrepare();ubResolverImage.uuid.uuid[0]^=1;
    UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid && !ubBindingReads,"Unknown UUID never reaches original addresses or fallback bindings");
    UBResolverPrepare();ubResolverImage.header.cputype=CPU_TYPE_X86_64;
    UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid && !ubBindingReads,"Wrong CPU never resolves original addresses");
    UBResolverPrepare();ubResolverImage.header.magic=MH_CIGAM_64;
    UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid,"Wrong byte order/header is rejected");
    UBResolverPrepare();ubResolverImage.header.filetype=MH_DYLIB;
    UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid,"A library cannot impersonate the original main image");
    UBResolverPrepare();ubResolverImage.header.sizeofcmds=0;
    UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid,"Missing command bytes are rejected");
    UBResolverPrepare();ubResolverImage.uuid.cmdsize=4;
    UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid,"Malformed load-command bounds are rejected");
    UBResolverPrepare();ubResolverImage.header.ncmds=2;ubResolverImage.header.sizeofcmds=2*sizeof(struct uuid_command);
    ubResolverImage.duplicate=ubResolverImage.uuid;
    UBResolverRequire(!UBResolveFixture(UB_EXPECTED_BUNDLE).valid,"Duplicate main-image UUID commands are rejected");
    UBResolverPrepare();
    UBResolverRequire(!UBResolveFixture(@"com.nacon.robocoproguecitysteam").valid && !ubBindingReads,"The original Rogue City bundle cannot use Unfinished Business bindings");
    UBResolverRequire(!UBResolveNativeAPIForImage(NULL,0,UB_EXPECTED_BUNDLE,UBResolverFixtureRead).valid,"Missing image is rejected");
    UBResolverRequire(!UBResolveNativeAPIForImage(&ubResolverImage.header,0,UB_EXPECTED_BUNDLE,NULL).valid,"Missing bounded reader is rejected");
    UBResolverRequire(!UBResolveNativeAPI().valid,"The synthetic test process is never accepted as an original game");
    puts("PASS: exact native resolver, every corrupted/unreadable guard, UUID, CPU, header, bundle and no fallback; synthetic only, no game started.");
    return 0;
}}
