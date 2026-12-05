// SPDX-License-Identifier: GPL-3.0-only
// Prepared single-start helper. Compile/checking this file grants no start permission.
// Invoke its explicit start flag only after authorization for this exact session.
#import <AppKit/AppKit.h>
#import <Security/Security.h>
#import "../../Core/GameIdentity.h"
#include <fcntl.h>
#include <mach-o/loader.h>
#include <mach/machine.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

static int UBLaunchError(NSString *message,int status) {
    fprintf(stderr,"%s\n",message.UTF8String);return status;
}
static NSString *UBCanonical(NSString *path) {
    return path.isAbsolutePath ? path.stringByStandardizingPath.stringByResolvingSymlinksInPath : nil;
}
static BOOL UBRunning(NSDictionary *game,NSDictionary *profile) {
    return MTExecutableIsRunning(game[@"executable"]) ||
        [NSRunningApplication runningApplicationsWithBundleIdentifier:profile[@"bundleIdentifier"]].count!=0;
}
static BOOL UBArm64Dylib(NSString *path) {
    // The product executable verifier deliberately rejects MH_DYLIB. Inspect
    // this narrow private candidate contract separately; never weaken it.
    int file=open(path.fileSystemRepresentation,O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
    if(file<0)return NO;
    struct stat status;struct mach_header_64 header;
    BOOL valid=fstat(file,&status)==0 && S_ISREG(status.st_mode) &&
        pread(file,&header,sizeof(header),0)==sizeof(header) && header.magic==MH_MAGIC_64 &&
        header.cputype==CPU_TYPE_ARM64 && header.filetype==MH_DYLIB && header.ncmds>0 &&
        header.ncmds<=4096 && header.sizeofcmds<=1024*1024 &&
        (uint64_t)sizeof(header)+header.sizeofcmds<=(uint64_t)status.st_size;
    NSMutableData *commands=valid ? [NSMutableData dataWithLength:header.sizeofcmds] : nil;
    if(valid)valid=pread(file,commands.mutableBytes,commands.length,sizeof(header))==(ssize_t)commands.length;
    close(file);
    if(!valid)return NO;
    const uint8_t *bytes=commands.bytes;size_t cursor=0;BOOL uuid=NO,build=NO;
    for(uint32_t i=0;i<header.ncmds;i++){
        if(cursor>commands.length || commands.length-cursor<sizeof(struct load_command))return NO;
        struct load_command command;memcpy(&command,bytes+cursor,sizeof(command));
        if(command.cmdsize<sizeof(command) || command.cmdsize%8 || command.cmdsize>commands.length-cursor)return NO;
        if(command.cmd==LC_UUID){
            if(command.cmdsize<sizeof(struct uuid_command))return NO;
            struct uuid_command value;memcpy(&value,bytes+cursor,sizeof(value));
            for(size_t j=0;j<sizeof(value.uuid);j++)uuid|=value.uuid[j]!=0;
        }else if(command.cmd==LC_BUILD_VERSION){
            if(command.cmdsize<sizeof(struct build_version_command))return NO;
            struct build_version_command value;memcpy(&value,bytes+cursor,sizeof(value));
            build=value.platform==PLATFORM_MACOS && value.minos==(27U<<16);
        }
        cursor+=command.cmdsize;
    }
    return cursor==commands.length && uuid && build;
}
static BOOL UBCheckedLibrary(NSString *path) {
    BOOL directory=NO;
    if(![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&directory] || directory ||
        [path containsString:@":"] || !UBArm64Dylib(path))return NO;
    SecStaticCodeRef code=NULL;
    OSStatus status=SecStaticCodeCreateWithPath((__bridge CFURLRef)[NSURL fileURLWithPath:path],kSecCSDefaultFlags,&code);
    if(status==errSecSuccess)status=SecStaticCodeCheckValidity(code,kSecCSStrictValidate|kSecCSCheckAllArchitectures,NULL);
    if(code)CFRelease(code);
    return status==errSecSuccess;
}
int main(int argc,const char *argv[]){@autoreleasepool{
    // No implicit default, dry-run-to-start transition, fallback or repeated open.
    if(argc!=4 || strcmp(argv[1],"--start-authorized-session")!=0)
        return UBLaunchError(@"Kein Start: ausdrückliches Sitzungsflag und zwei absolute Pfade erforderlich.",2);
    NSString *bundle=UBCanonical(@(argv[2])),*candidate=UBCanonical(@(argv[3]));
    NSString *buildRoot=UBCanonical([NSHomeDirectory() stringByAppendingPathComponent:@"Library/Developer/TrainerDock/Tests/RoboCopUnfinishedBusiness"]);
    if(!bundle || !candidate || (![candidate isEqual:buildRoot] && ![candidate hasPrefix:[buildRoot stringByAppendingString:@"/"]]))
        return UBLaunchError(@"Kein Start: geprüften externen Kandidaten und absoluten Spielpfad angeben.",2);
    // Serialize this helper's preflight and its single registration callback.
    int lock=open("/private/tmp/TrainerDock-UB-Launch.lock",O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
    struct stat lockStat;
    if(lock<0 || fstat(lock,&lockStat)!=0 || !S_ISREG(lockStat.st_mode) || lockStat.st_uid!=getuid() ||
        (lockStat.st_mode&0022)!=0 || flock(lock,LOCK_EX|LOCK_NB)!=0){
        if(lock>=0)close(lock);
        return UBLaunchError(@"Kein Start: eine Startprüfung läuft bereits oder die Sperrdatei ist ungültig.",2);
    }
    NSString *configuration=[candidate stringByAppendingPathComponent:@"TrainerConfig.json"];
    NSString *runtime=[candidate stringByAppendingPathComponent:@"Trainer.dylib"];
    NSString *probe=[candidate stringByAppendingPathComponent:@"IngameReadback.dylib"];
    NSDictionary *config=MTLoadConfiguration(configuration,NULL);
    NSDictionary *profile=MTFindProfile(config,@"steam-arm64-27096891");
    if(![profile[@"enabled"] boolValue] || ![profile[@"bundleIdentifier"] isEqual:@"com.nacon.robocopunfinishedbusinesssteam"] ||
        ![profile[@"executable"] isEqual:@"RoboCopUnfinishedBusiness"] || ![profile[@"version"] isEqual:@"0.0.7"] ||
        ![profile[@"steamAppId"] isEqual:@"3527760"] || ![profile[@"steamBuildId"] isEqual:@"27096891"] ||
        ![profile[@"signatureScope"] isEqual:@"sha256-original"] ||
        ![profile[@"uuids"] isEqual:@[@"3F56FBEA-0177-3DA9-B2B8-9EF775C297BC"]] ||
        !UBCheckedLibrary(runtime) || !UBCheckedLibrary(probe)){
        close(lock);return UBLaunchError(@"Kein Start: privates Originalprofil oder versiegelte Prüfbibliotheken fehlen.",1);
    }
    // The real product verifier rereads every approved original byte, UUID,
    // version and original Info.plist here, immediately before this launch.
    NSDictionary *game=MTInspectGame(bundle,profile,NULL);
    if(!game || ![game[@"uuid"] isEqual:@"3F56FBEA-0177-3DA9-B2B8-9EF775C297BC"] ||
        ![game[@"integrityMode"] isEqual:@"sha256-original"]){
        close(lock);return UBLaunchError(@"Kein Start: vollständige Originalprüfung fehlgeschlagen.",1);
    }
    if(UBRunning(game,profile)){
        close(lock);return UBLaunchError(@"Spiel läuft bereits; kein zweiter Start.",2);
    }
    if(![NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.valvesoftware.steam"].count){
        close(lock);return UBLaunchError(@"Kein Start: Steam muss bereits regulär laufen.",2);
    }
    char temporary[]="/private/tmp/TrainerDock-UB-XXXXXX";
    char *created=mkdtemp(temporary);
    if(!created){close(lock);return UBLaunchError(@"Kein Start: privater Ausgabeordner konnte nicht angelegt werden.",1);}
    NSString *output=@(created),*session=NSUUID.UUID.UUIDString;
    NSString *readback=[output stringByAppendingPathComponent:@"NativeState.json"];
    NSWorkspaceOpenConfiguration *openConfiguration=NSWorkspaceOpenConfiguration.configuration;
    openConfiguration.activates=YES;openConfiguration.createsNewApplicationInstance=NO;
    openConfiguration.environment=@{
        @"DYLD_INSERT_LIBRARIES":[NSString stringWithFormat:@"%@:%@",runtime,probe],
        @"MHT_MODULE":@"robocop-unfinished-business",@"MHT_SESSION":session,
        @"MHT_CONFIG":configuration,@"MHT_PROFILE":@"steam-arm64-27096891",@"MHT_TARGET":game[@"executable"],
        @"MHT_OPTIONS":@"{\"restore\":false,\"visible\":false,\"glassIntensity\":0.5}",@"MHT_SELECTION":@"{}",
        @"MT_UB_PROBE_OUTPUT":readback,@"SteamAppId":@"3527760",@"SteamGameId":@"3527760"};
    // Repeat both duplicate guards after preparing the environment. This is the
    // only call that opens anything, and has no retry or replacement path.
    if(UBRunning(game,profile)){
        close(lock);return UBLaunchError(@"Spiel wurde inzwischen gestartet; kein zweiter Start.",2);
    }
    [NSWorkspace.sharedWorkspace openApplicationAtURL:[NSURL fileURLWithPath:game[@"path"]]
        configuration:openConfiguration completionHandler:^(NSRunningApplication *app,NSError *error){
            (void)error;
            if(!app || app.processIdentifier<=0 ||
                ![UBCanonical(app.executableURL.path) isEqual:UBCanonical(game[@"executable"])]){
                close(lock);UBLaunchError(@"Einziger Startaufruf nicht mit dem geprüften Prozess bestätigt; keine Wiederholung.",1);exit(1);
            }
            NSDictionary *result=@{@"pid":@(app.processIdentifier),@"session":session,@"output":output};
            NSData *data=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:NULL];
            if(![data writeToFile:[output stringByAppendingPathComponent:@"Session.json"] options:NSDataWritingAtomic error:NULL]){
                close(lock);UBLaunchError(@"Spielstart erfolgt; Sitzungsdatei konnte nicht geschrieben werden. Keine Wiederholung.",1);exit(1);
            }
            puts([[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
            fflush(stdout);close(lock);exit(0);
        }];
    [NSRunLoop.mainRunLoop run];
    close(lock);return 1;
}}
