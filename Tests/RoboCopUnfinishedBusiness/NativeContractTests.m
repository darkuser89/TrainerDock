// SPDX-License-Identifier: GPL-3.0-only
// Fixtures and the real runtime window attachment run only in this test process.
#import <AppKit/AppKit.h>
#import "OverlayCursor.h"
#import "EffectsContractTests.m"
#define MHT_OVERLAY_WINDOW_CHECKS_ONLY 1
#import "../OverlayRuntimeWindowTests.m"
static void UBCheckCursor(void){
    [NSApplication sharedApplication];[NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    NSWindow *window=[[NSWindow alloc]initWithContentRect:NSMakeRect(100,100,800,600)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed=NO;[window orderFront:nil];
    UBCursorView *cursor=[[UBCursorView alloc]initWithFrame:NSZeroRect];[window.contentView addSubview:cursor];
    NSPoint point=NSMakePoint(200,300),screen=[window convertPointToScreen:point];
    [cursor updateAtScreenPoint:screen enabled:YES];
    UBRequire(!cursor.hidden && ![cursor hitTest:NSZeroPoint],"Visible vector cursor cannot intercept overlay clicks");
    NSPoint hot=cursor.pointerHotspot;
    UBRequire(fabs(NSMinX(cursor.frame)+hot.x-point.x)<1 && fabs(NSMaxY(cursor.frame)-hot.y-point.y)<1,
              "Cursor hotspot follows native panel coordinates");
    for(NSNumber *density in @[@1,@2]){
        NSInteger scale=density.integerValue;NSSize size=cursor.pointerSize;
        NSBitmapImageRep *rep=[[NSBitmapImageRep alloc]initWithBitmapDataPlanes:NULL
            pixelsWide:(NSInteger)size.width*scale pixelsHigh:(NSInteger)size.height*scale
            bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
            colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        UBRequire(rep!=nil,"Allocate the cleared synthetic cursor surface");
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        CGContextRef context=NSGraphicsContext.currentContext.CGContext;
        CGContextClearRect(context,CGRectMake(0,0,rep.pixelsWide,rep.pixelsHigh));
        CGContextScaleCTM(context,scale,scale);[cursor drawRect:NSMakeRect(0,0,size.width,size.height)];
        [NSGraphicsContext restoreGraphicsState];
        NSUInteger visible=0;
        for(NSInteger y=0;y<rep.pixelsHigh;y++)for(NSInteger x=0;x<rep.pixelsWide;x++)
            if([rep colorAtX:x y:y].alphaComponent>0.5)visible++;
        UBRequire(visible>50*(NSUInteger)scale*(NSUInteger)scale,"Actual vector cursor paints nonempty alpha pixels at both 1x and 2x");
    }
    [cursor updateAtScreenPoint:screen enabled:NO];UBRequire(cursor.hidden,"Closing mouse interaction hides the cursor");
    [cursor updateAtScreenPoint:NSMakePoint(-10000,-10000) enabled:YES];UBRequire(cursor.hidden,"Outside-window cursor remains hidden");
    [cursor updateAtScreenPoint:screen enabled:YES];[window orderOut:nil];
    [cursor updateAtScreenPoint:screen enabled:YES];UBRequire(cursor.hidden,"A hidden window never retains a visible cursor");
    [cursor removeFromSuperview];[window close];
    puts("PASS: visible cleared-surface 1x/2x cursor pixels, native hotspot, click-through and closing/window visibility.");
}
int main(void) {@autoreleasepool {
    UBCheckEffects();
    UBCheckCursor();
    MHTCheckRuntimeWindows();
    puts("PASS: native Unfinished-Business effect, owner, idle and runtime-window contracts; synthetic only, no game started.");
    return 0;
}}
