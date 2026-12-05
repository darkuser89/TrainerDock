// SPDX-License-Identifier: GPL-3.0-only
#import "GameAdapter.h"
#import "UnfinishedBusinessNative.h"

@interface UBUnfinishedBusinessAdapter : NSObject <MTGameAdapter>
// The injected API is used only by synthetic tests under Tests/.
- (instancetype)initWithAPI:(UBNativeAPI)api;
@end
