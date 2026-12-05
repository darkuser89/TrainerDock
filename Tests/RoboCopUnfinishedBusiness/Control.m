// SPDX-License-Identifier: GPL-3.0-only
// One scoped, acknowledged product-protocol command; no game launch or native API.
#import <Foundation/Foundation.h>
#import "../../ModuleSDK/MHTProtocol.h"
#import "../../Modules/robocop-unfinished-business/Sources/TrainerFeatures.h"
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <libproc.h>
#include <math.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static int UBControlError(NSString *text,int status) {fprintf(stderr,"%s\n",text.UTF8String);return status;}
static NSDictionary *UBControlJSON(NSString *path) {
    int file=open(path.fileSystemRepresentation,O_RDONLY|O_CLOEXEC|O_NOFOLLOW);
    if(file<0)return nil;
    struct stat status;
    BOOL valid=fstat(file,&status)==0 && S_ISREG(status.st_mode) && status.st_uid==getuid() && status.st_size>0 && status.st_size<=65536;
    NSMutableData *data=valid ? [NSMutableData dataWithLength:(NSUInteger)status.st_size] : nil;
    if(valid)valid=pread(file,data.mutableBytes,data.length,0)==(ssize_t)data.length;
    close(file);
    id result=valid ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    return [result isKindOfClass:NSDictionary.class] ? result : nil;
}
static BOOL UBControlNumber(id value) {return [value isKindOfClass:NSNumber.class] && isfinite([value doubleValue]);}
static BOOL UBControlParse(const char *text,double *value) {
    if(!text || !*text)return NO;errno=0;char *end=NULL;double number=strtod(text,&end);
    if(errno || !end || *end || !isfinite(number))return NO;*value=number;return YES;
}
static BOOL UBControlSessionValid(NSDictionary *session,NSString *sessionPath,NSString *nativePath) {
    NSString *token=[session[@"session"] isKindOfClass:NSString.class] ? session[@"session"] : nil;
    id process=session[@"pid"];double pid=UBControlNumber(process) ? [process doubleValue] : 0;
    NSString *output=[session[@"output"] isKindOfClass:NSString.class] ? session[@"output"] : nil;
    // Foundation standardizes /private/tmp to /tmp on some processes. Resolve
    // the filesystem alias again rather than reject the helper's exact path.
    char resolved[PATH_MAX]={0};
    BOOL canonical=output.isAbsolutePath && realpath(output.fileSystemRepresentation,resolved) &&
        strcmp(output.fileSystemRepresentation,resolved)==0;
    return [[NSUUID alloc]initWithUUIDString:token] && pid>0 && pid<=INT_MAX && floor(pid)==pid &&
        [output hasPrefix:@"/private/tmp/TrainerDock-UB-"] && canonical &&
        [sessionPath isEqual:[output stringByAppendingPathComponent:@"Session.json"]] &&
        [nativePath isEqual:[output stringByAppendingPathComponent:@"NativeState.json"]];
}
static NSDictionary *UBControlFeature(NSDictionary *state,NSInteger feature) {
    if(![state[@"features"] isKindOfClass:NSArray.class])return nil;
    for(id entry in state[@"features"])if([entry isKindOfClass:NSDictionary.class] &&
        UBControlNumber(entry[@"id"]) && [entry[@"id"] doubleValue]==feature)return entry;
    return nil;
}
static BOOL UBControlSettled(NSDictionary *state,NSString *action,NSInteger feature,NSNumber *value,NSDictionary *options) {
    if([action isEqual:@"overlay"]){
        NSDictionary *actual=state[@"overlay"];
        if(![actual isKindOfClass:NSDictionary.class])return NO;
        for(NSString *key in options)if(![actual[key] isEqual:options[key]])return NO;
        return YES;
    }
    if([action isEqual:@"disableAll"]){
        NSArray *features=state[@"features"];if(![features isKindOfClass:NSArray.class] || features.count!=MTFeatureCount)return NO;
        for(NSInteger i=0;i<MTFeatureCount;i++){NSDictionary *row=UBControlFeature(state,i);
            if(!UBControlNumber(row[@"wanted"]) || [row[@"wanted"] boolValue])return NO;}
        return YES;
    }
    NSDictionary *row=UBControlFeature(state,feature);
    return [action isEqual:@"set"] ? UBControlNumber(row[@"wanted"]) && [row[@"wanted"] doubleValue]==value.doubleValue &&
            UBControlNumber(row[@"active"]) && [row[@"active"] doubleValue]==value.doubleValue
        : UBControlNumber(row[@"value"]) && [row[@"value"] doubleValue]==value.doubleValue &&
            (![row[@"wanted"] boolValue] || [row[@"active"] isEqual:@YES]);
}
int main(int argc,const char *argv[]){@autoreleasepool{
    if(argc<4)return UBControlError(@"Sitzungsdatei, frischer Rücklesepfad und erlaubte Aktion erforderlich.",2);
    NSString *sessionPath=@(argv[1]),*nativePath=@(argv[2]),*action=@(argv[3]);
    BOOL overlay=[action isEqual:@"overlay"],set=[action isEqual:@"set"],numeric=[action isEqual:@"value"],disable=[action isEqual:@"disableAll"];
    if((!overlay && !set && !numeric && !disable) || argc!=(disable ? 4 : overlay ? 5 : 6))
        return UBControlError(@"Nur overlay, set, value oder disableAll sind erlaubt; keine Einmalaktionen.",2);
    NSInteger feature=-1;NSNumber *value=nil;NSDictionary *requestedOptions=nil;
    if(set || numeric){
        double raw=0,number=0;if(!UBControlParse(argv[4],&raw) || floor(raw)!=raw || raw<0 || raw>=MTFeatureCount || !UBControlParse(argv[5],&number))
            return UBControlError(@"Funktionsnummer oder Wert ungültig.",2);
        feature=(NSInteger)raw;const MTFeatureInfo *info=MTFeatureInfoAt(feature);
        if(!info || !info->implemented || info->oneShot || (set && number!=0 && number!=1) ||
            (numeric && (!info->numeric || number<info->minimum || number>info->maximum || (info->integer && floor(number)!=number))))
            return UBControlError(@"Kataloggrenze verletzt oder Einmalaktion gesperrt.",2);
        value=@(number);
    }else if(overlay){
        NSData *data=[@(argv[4]) dataUsingEncoding:NSUTF8StringEncoding];
        id parsed=data.length<=4096 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if(![parsed isKindOfClass:NSDictionary.class] || ![parsed count])return UBControlError(@"Overlayoptionen müssen ein kleines JSON-Objekt sein.",2);
        // The authorized inspection changes visibility/glass only. Mouse capture
        // remains the genuine overlay's focus and pointer interaction path.
        for(NSString *key in parsed){id item=parsed[key];
            if(!UBControlNumber(item) || (![@[@"visible",@"glassIntensity"] containsObject:key]) ||
                ([key isEqual:@"visible"] && [item doubleValue]!=0 && [item doubleValue]!=1) ||
                ([key isEqual:@"glassIntensity"] && ([item doubleValue]<0 || [item doubleValue]>1)))
                return UBControlError(@"Nur sichtbarer Zustand und Glasstärke 0 bis 1 sind erlaubt.",2);
        }requestedOptions=parsed;
    }
    NSDictionary *session=UBControlJSON(sessionPath),*snapshot=UBControlJSON(nativePath);
    NSString *token=[session[@"session"] isKindOfClass:NSString.class] ? session[@"session"] : nil;
    NSNumber *pidNumber=session[@"pid"];double rawPID=UBControlNumber(pidNumber) ? pidNumber.doubleValue : 0;
    if(!UBControlSessionValid(session,sessionPath,nativePath))
        return UBControlError(@"Sitzungskennung, Prozess oder zugehörige private Ausgabepfade ungültig.",1);
    int pid=(int)rawPID;double now=NSDate.date.timeIntervalSince1970;
    char executable[PROC_PIDPATHINFO_MAXSIZE]={0};
    BOOL originalProcess=proc_pidpath(pid,executable,sizeof(executable))>0 &&
        [@(executable).lastPathComponent isEqual:@"RoboCopUnfinishedBusiness"] &&
        [[@(executable) stringByDeletingLastPathComponent].lastPathComponent isEqual:@"MacOS"];
    NSDictionary *state=[snapshot[@"runtime"] isKindOfClass:NSDictionary.class] ? snapshot[@"runtime"] : nil;
    NSDictionary *native=[snapshot[@"native"] isKindOfClass:NSDictionary.class] ? snapshot[@"native"] : nil;
    id context=state[@"context"];double age=UBControlNumber(snapshot[@"time"]) ? now-[snapshot[@"time"] doubleValue] : INFINITY;
    if(kill(pid,0)!=0 || !originalProcess || ![snapshot[@"module"] isEqual:@"robocop-unfinished-business"] ||
        !UBControlNumber(snapshot[@"pid"]) || [snapshot[@"pid"] doubleValue]!=pid || ![snapshot[@"buildMatched"] isEqual:@YES] ||
        (snapshot[@"session"] && ![snapshot[@"session"] isEqual:token]) || age<-.25 || age>2.5 ||
        ![native[@"nativeThread"] isEqual:@YES] || ![native[@"ready"] isEqual:@YES] || ![state[@"ready"] isEqual:@YES] ||
        !UBControlNumber(context) || [context doubleValue]<=0 || floor([context doubleValue])!=[context doubleValue])
        return UBControlError(@"Keine frische bestätigte Spielwelt derselben laufenden Sitzung; kein Befehl gesendet.",1);
    if(set || numeric){NSDictionary *row=UBControlFeature(state,feature);
        if(![row[@"available"] isEqual:@YES])return UBControlError(@"Funktion im frischen Originalkontext nicht verfügbar.",1);}
    NSMutableDictionary *options=nil;
    if(overlay){
        if(![state[@"overlay"] isKindOfClass:NSDictionary.class])return UBControlError(@"Aktueller Overlayzustand fehlt.",1);
        options=[state[@"overlay"] mutableCopy];[options addEntriesFromDictionary:requestedOptions];
    }
    NSString *request=NSUUID.UUID.UUIDString;
    NSMutableDictionary *message=[@{@"version":@1,@"module":@"robocop-unfinished-business",@"session":token,@"pid":@(pid),
        @"request":request,@"deadline":@(now+2),@"context":context,@"action":action} mutableCopy];
    if(set || numeric){message[@"feature"]=@(feature);message[set ? @"wanted" : @"value"]=value;}
    if(overlay)message[@"options"]=options;
    if(!MHTAcceptCommand(message,@"robocop-unfinished-business",token,pid,[NSMutableOrderedSet new],now))
        return UBControlError(@"Nachricht verletzt den gemeinsamen Protokollvertrag.",1);
    __block BOOL acknowledged=NO,finished=NO;__block NSDictionary *latest=nil;__block NSString *failure=nil;
    id observer=[NSDistributedNotificationCenter.defaultCenter addObserverForName:MHTStateNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event){
            NSDictionary *reply=MHTDecodeMessage(event.object);
            if(!MHTMatchesSession(reply,@"robocop-unfinished-business",token,pid))return;
            if([reply[@"request"] isEqual:request]){
                acknowledged=YES;
                if([reply[@"error"] isKindOfClass:NSString.class] && [reply[@"error"] length]){failure=reply[@"error"];finished=YES;return;}
            }
            NSDictionary *current=reply[@"state"];
            if(![current isKindOfClass:NSDictionary.class])return;
            if(![current[@"context"] isEqual:context] || ![current[@"ready"] isEqual:@YES]){
                failure=@"Spielkontext während des Befehls gewechselt; keine Wiederholung.";finished=YES;return;
            }
            latest=current;
            // A request acknowledgement precedes the asynchronous gameplay work.
            // Wait for the scoped product state to confirm the requested choice.
            if(acknowledged && UBControlSettled(current,action,feature,value,requestedOptions))finished=YES;
        }];
    MHTPost(MHTCommandNotification,message); // Exactly one send; never retry.
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:3];
    while(!finished && deadline.timeIntervalSinceNow>0)
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:MIN(.05,deadline.timeIntervalSinceNow)]];
    [NSDistributedNotificationCenter.defaultCenter removeObserver:observer];
    if(failure)return UBControlError(failure,1);
    if(!finished || !acknowledged)return UBControlError(@"Keine passende Quittung samt bestätigtem Produktzustand innerhalb von drei Sekunden. Keine Wiederholung.",1);
    NSDictionary *result=@{@"request":request,@"action":action,@"state":latest ?: @{}};
    NSData *data=[NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:NULL];
    if(!data)return UBControlError(@"Quittung konnte nicht ausgegeben werden.",1);
    puts([[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding].UTF8String);return 0;
}}
