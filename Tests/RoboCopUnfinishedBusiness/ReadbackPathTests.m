// SPDX-License-Identifier: GPL-3.0-only
// The same path gate used by the future probe; no protocol or gameplay linkage.
#import "ReadbackPath.h"
static void UBPathRequire(BOOL ok,const char *why){if(!ok){fprintf(stderr,"FAIL: %s\n",why);abort();}}
int main(void){@autoreleasepool{
    char temporary[]="/private/tmp/TrainerDock-UB-ReadbackPath-XXXXXX";
    UBPathRequire(mkdtemp(temporary)!=NULL,"Create the synthetic private parent");
    NSString *parent=@(temporary),*output=[parent stringByAppendingPathComponent:@"NativeState.json"];
    UBPathRequire(UBReadbackOutputIsSafe(output),"Accept the exact private path before the JSON file exists, independently of Foundation /tmp normalization");
    UBPathRequire(!UBReadbackOutputIsSafe([@"/tmp" stringByAppendingPathComponent:[parent.lastPathComponent stringByAppendingPathComponent:@"NativeState.json"]]),"Reject the unbound /tmp spelling");
    UBPathRequire(!UBReadbackOutputIsSafe([parent stringByAppendingPathComponent:@"Other.json"]),"Reject a different filename");
    UBPathRequire(!UBReadbackOutputIsSafe([parent stringByAppendingPathComponent:@"../NativeState.json"]),"Reject traversal");
    UBPathRequire(!UBReadbackOutputIsSafe([parent stringByAppendingPathComponent:@"missing/NativeState.json"]),"Require the real existing direct parent");
    UBPathRequire(!UBReadbackOutputIsSafe(@"/private/tmp/NativeState.json"),"Reject the shared temporary directory itself");
    UBPathRequire(!UBReadbackOutputIsSafe(nil),"Reject a missing path");
    UBPathRequire(chmod(temporary,0777)==0,"Expose only the synthetic parent permissions");
    UBPathRequire(!UBReadbackOutputIsSafe(output),"Reject an output parent accessible to other users");
    UBPathRequire(chmod(temporary,0700)==0,"Restore private parent permissions");
    NSString *alias=[parent stringByAppendingString:@"-Alias"];
    UBPathRequire(symlink(temporary,alias.fileSystemRepresentation)==0,"Create a synthetic parent alias");
    UBPathRequire(!UBReadbackOutputIsSafe([alias stringByAppendingPathComponent:@"NativeState.json"]),"Reject a symlink parent");
    UBPathRequire(unlink(alias.fileSystemRepresentation)==0,"Remove the synthetic parent alias");
    UBPathRequire(symlink("/private/tmp/TrainerDock-UB-absent",output.fileSystemRepresentation)==0,"Create a synthetic output symlink");
    UBPathRequire(!UBReadbackOutputIsSafe(output),"Reject a dangling or existing output symlink");
    UBPathRequire(unlink(output.fileSystemRepresentation)==0,"Remove the synthetic output symlink");
    UBPathRequire(mkdir(output.fileSystemRepresentation,0700)==0,"Create a directory at the JSON target");
    UBPathRequire(!UBReadbackOutputIsSafe(output),"Reject a directory target");
    UBPathRequire(rmdir(output.fileSystemRepresentation)==0,"Remove the synthetic target directory");
    UBPathRequire([[@"{}" dataUsingEncoding:NSUTF8StringEncoding]writeToFile:output options:NSDataWritingAtomic error:NULL],"Create an ordinary synthetic JSON file");
    UBPathRequire(UBReadbackOutputIsSafe(output),"Accept the existing owned regular JSON file");
    NSString *hardlink=[parent stringByAppendingPathComponent:@"Hardlink.json"];
    UBPathRequire(link(output.fileSystemRepresentation,hardlink.fileSystemRepresentation)==0,"Create a synthetic hardlink");
    UBPathRequire(!UBReadbackOutputIsSafe(output),"Reject a multiply linked output file");
    UBPathRequire(unlink(hardlink.fileSystemRepresentation)==0,"Remove the synthetic hardlink");
    UBPathRequire(chmod(output.fileSystemRepresentation,0666)==0,"Change only synthetic target permissions");
    UBPathRequire(!UBReadbackOutputIsSafe(output),"Reject an output writable by other users");
    UBPathRequire(unlink(output.fileSystemRepresentation)==0 && rmdir(temporary)==0,"Remove the synthetic fixture");
    puts("PASS: actual future readback path gate, existing private parent and missing/regular target; aliases, traversal, links, directories and unsafe permissions rejected. No game or protocol action.");
    return 0;
}}
