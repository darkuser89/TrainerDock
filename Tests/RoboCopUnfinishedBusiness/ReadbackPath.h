// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import <Foundation/Foundation.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

// Match the single private output created by Launch.m. The JSON file need not
// exist yet; its existing, private parent must resolve to itself with POSIX
// realpath. Foundation may rewrite the valid /private/tmp prefix to /tmp.
static BOOL UBReadbackOutputIsSafe(NSString *output) {
    if(![output isKindOfClass:NSString.class] || !output.isAbsolutePath ||
        ![output.lastPathComponent isEqual:@"NativeState.json"])return NO;
    NSString *parent=output.stringByDeletingLastPathComponent;
    if(![parent.stringByDeletingLastPathComponent isEqual:@"/private/tmp"] ||
        ![parent.lastPathComponent hasPrefix:@"TrainerDock-UB-"] ||
        ![output isEqual:[parent stringByAppendingPathComponent:@"NativeState.json"]])return NO;
    char resolved[PATH_MAX]={0};
    if(!realpath(parent.fileSystemRepresentation,resolved) || ![parent isEqual:@(resolved)])return NO;
    int directory=open(parent.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW);
    if(directory<0)return NO;
    struct stat status;
    BOOL valid=fstat(directory,&status)==0 && S_ISDIR(status.st_mode) && status.st_uid==getuid() &&
        (status.st_mode&0077)==0;
    close(directory);
    if(!valid)return NO;
    if(lstat(output.fileSystemRepresentation,&status)==0)
        return S_ISREG(status.st_mode) && status.st_uid==getuid() && status.st_nlink==1 && (status.st_mode&0022)==0;
    return errno==ENOENT;
}
