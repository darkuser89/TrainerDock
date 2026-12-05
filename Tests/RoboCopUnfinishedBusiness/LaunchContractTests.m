// SPDX-License-Identifier: GPL-3.0-only
// Exercise the real private helper preflight without its explicit start flag.
#define main UBLaunchContractEntry
#import "Launch.m"
#undef main
static void UBLaunchRequire(BOOL ok,const char *why){if(!ok){fprintf(stderr,"FAIL: %s\n",why);abort();}}
int main(int argc,const char *argv[]){@autoreleasepool{
    if(argc!=4)return 2;
    const char *noStart[]={"Launch"};
    UBLaunchRequire(UBLaunchContractEntry(1,noStart)==2,"No start flag returns before reading configuration or opening an app");
    UBLaunchRequire(UBCheckedLibrary(@(argv[1])),"Actual signed arm64 trainer dylib passes the library preflight");
    UBLaunchRequire(UBCheckedLibrary(@(argv[2])),"Actual signed arm64 readback dylib passes the library preflight");
    UBLaunchRequire(!UBCheckedLibrary(@(argv[3])),"An executable cannot replace a trainer library");
    UBLaunchRequire(!UBCheckedLibrary([@(argv[1]) stringByDeletingLastPathComponent]),"A directory cannot replace a trainer library");
    puts("PASS: actual private launch library boundary accepts both signed dylibs, rejects executable/directory and refuses a missing start flag. No game started.");
    return 0;
}}
