// SPDX-License-Identifier: GPL-3.0-only
#import <AppKit/AppKit.h>
@class MHTOverlayHost;
// A vector arrow keeps overlay interaction visible even when the system cursor
// image is empty. Drawing and click-through are independent of engine capture;
// no global cursor hide counters or game addresses are used here.
@interface UBCursorView : NSView
@property(nonatomic,readonly) NSPoint pointerHotspot;
@property(nonatomic,readonly) NSSize pointerSize;
- (void)updateAtScreenPoint:(NSPoint)point enabled:(BOOL)enabled;
@end
void UBUpdateCursor(MHTOverlayHost *host,BOOL enabled);
