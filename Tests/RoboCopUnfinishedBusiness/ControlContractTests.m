// SPDX-License-Identifier: GPL-3.0-only
// Import the real private sender, replacing its send endpoint with an abort.
#define main UBControlContractEntry
#define MHTPost UBForbiddenControlPost
#import "Control.m"
#undef MHTPost
#undef main
void UBForbiddenControlPost(NSString *name,NSDictionary *message){(void)name;(void)message;abort();}
static void UBControlRequire(BOOL ok,const char *why){if(!ok){fprintf(stderr,"FAIL: %s\n",why);abort();}}
int main(void){@autoreleasepool{
    char temporary[]="/private/tmp/TrainerDock-UB-Contract-XXXXXX";
    UBControlRequire(mkdtemp(temporary)!=NULL,"Create a private synthetic output directory");
    NSString *root=@(temporary),*sessionPath=[root stringByAppendingPathComponent:@"Session.json"];
    NSString *nativePath=[root stringByAppendingPathComponent:@"NativeState.json"];
    NSDictionary *session=@{@"pid":@(getpid()),@"session":NSUUID.UUID.UUIDString,@"output":root};
    UBControlRequire(UBControlSessionValid(session,sessionPath,nativePath),"Accept the exact canonical /private/tmp path despite Foundation alias normalization");
    UBControlRequire(!UBControlSessionValid(session,sessionPath,@"/private/tmp/Other.json"),"Reject a different readback path");
    NSMutableDictionary *invalid=[session mutableCopy];invalid[@"session"]=@"invalid";
    UBControlRequire(!UBControlSessionValid(invalid,sessionPath,nativePath),"Require a session UUID");
    invalid=[session mutableCopy];invalid[@"pid"]=@0;
    UBControlRequire(!UBControlSessionValid(invalid,sessionPath,nativePath),"Reject a zero PID");
    const char *run[]={"Control","missing","missing","run","10"};
    const char *xp[]={"Control","missing","missing","set","10","1"};
    const char *points[]={"Control","missing","missing","value","12","99"};
    const char *factor[]={"Control","missing","missing","value","13","4.1"};
    UBControlRequire(UBControlContractEntry(5,run)==2,"Never allow run");
    UBControlRequire(UBControlContractEntry(6,xp)==2,"Never allow the XP one-shot");
    UBControlRequire(UBControlContractEntry(6,points)==2,"Never allow the skill-point one-shot");
    UBControlRequire(UBControlContractEntry(6,factor)==2,"Use actual catalog factor bounds");
    NSDictionary *pending=@{@"features":@[@{@"id":@0,@"wanted":@YES,@"active":@NO}]};
    UBControlRequire(!UBControlSettled(pending,@"set",0,@YES,nil),"Acceptance or wanted alone cannot confirm native activation");
    NSDictionary *active=@{@"features":@[@{@"id":@0,@"wanted":@YES,@"active":@YES}]};
    UBControlRequire(UBControlSettled(active,@"set",0,@YES,nil),"Require the real active state when enabling");
    UBControlRequire(rmdir(temporary)==0,"Remove the private synthetic output directory");
    puts("PASS: actual control sender boundaries, private-path alias, one-shot/catalog exclusions and native activation confirmation. No message sent.");
    return 0;
}}
