// SPDX-License-Identifier: GPL-3.0-only
// Exercise the actual cursor controller against the same sibling-layer topology
// as the trainer. No game, input event, pointer warp or visible window is used.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import "../../Modules/robocop-unfinished-business/Sources/OverlayCursor.m"
#import "../../ModuleSDK/MHTOverlayHost.m"
#include <stdio.h>
#include <stdlib.h>
#include <dlfcn.h>
#include <string.h>

@interface UBOffscreenCursorPanel : NSPanel
@property(nonatomic) BOOL fixtureVisible;
@end
@implementation UBOffscreenCursorPanel
- (BOOL)isVisible{return self.fixtureVisible;}
@end
@interface UBCursorLayerHost : MHTOverlayHost
@property(nonatomic) UBOffscreenCursorPanel *fixturePanel;
@property(nonatomic) NSView *fixtureOverlay;
@property(nonatomic) BOOL fixtureInteraction;
@end
@implementation UBCursorLayerHost
- (instancetype)init {
    if((self=[super init])){
        _fixturePanel=[[UBOffscreenCursorPanel alloc]initWithContentRect:NSMakeRect(100,100,240,160)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        _fixturePanel.fixtureVisible=YES;_fixturePanel.releasedWhenClosed=NO;
        _fixturePanel.contentView.wantsLayer=YES;
        _fixtureOverlay=[[NSView alloc]initWithFrame:_fixturePanel.contentView.bounds];
        _fixtureOverlay.wantsLayer=YES;
        // The real MTOverlayRoot has this explicit z position. An opaque layer
        // makes covering its sibling cursor measurable, independent of glass.
        _fixtureOverlay.layer.zPosition=100000;
        _fixtureOverlay.layer.backgroundColor=NSColor.redColor.CGColor;
        [_fixturePanel.contentView addSubview:_fixtureOverlay];_fixtureInteraction=YES;
    }return self;
}
- (NSPanel *)panel{return self.fixturePanel;}
- (NSView *)overlay{return self.fixtureOverlay;}
- (BOOL)mouseInteractionEnabled{return self.fixtureInteraction;}
- (void)setMouseInteractionEnabled:(BOOL)enabled{self.fixtureInteraction=enabled;}
@end
typedef struct {NSUInteger width,height,ink,opaque,nonzero,red,blue;} UBPixelStats;
static UBPixelStats lastPixels;
static void printPixels(const char *label,UBPixelStats stats){
    fprintf(stderr,"%s %lux%lu: nonzero=%lu opaque=%lu ink=%lu red=%lu blue=%lu\n",label,
        (unsigned long)stats.width,(unsigned long)stats.height,(unsigned long)stats.nonzero,(unsigned long)stats.opaque,
        (unsigned long)stats.ink,(unsigned long)stats.red,(unsigned long)stats.blue);
}
static void require(BOOL condition,const char *message){if(!condition){printPixels("Last GPU readback",lastPixels);fprintf(stderr,"FAIL: %s\n",message);exit(1);}}
static void unavailable(const char *message){
    const char *allowed=getenv("TRAINERDOCK_ALLOW_MISSING_TEST_GPU");
    if(allowed && !strcmp(allowed,"1")){fprintf(stderr,"NOT RUN: %s; no cursor pixel result claimed.\n",message);exit(77);}
    require(NO,message);
}
static UBCursorView *cursorFor(UBCursorLayerHost *host){
    UBCursorView *cursor=nil;NSUInteger count=0;
    for(NSView *view in host.panel.contentView.subviews)if([view isKindOfClass:UBCursorView.class]){cursor=(UBCursorView *)view;count++;}
    require(count==1,"exactly one cursor view belongs to the existing panel content tree");return cursor;
}
static NSBitmapImageRep *paintArrow(UBCursorView *view,NSInteger scale){
    NSSize size=view.pointerSize;
    NSBitmapImageRep *rep=[[NSBitmapImageRep alloc]initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)size.width*scale pixelsHigh:(NSInteger)size.height*scale
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    require(rep!=nil,"allocate a fresh transparent cursor surface");rep.size=size;
    [NSGraphicsContext saveGraphicsState];NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    CGContextRef context=NSGraphicsContext.currentContext.CGContext;
    CGContextClearRect(context,CGRectMake(0,0,rep.pixelsWide,rep.pixelsHigh));CGContextScaleCTM(context,scale,scale);
    [view drawRect:NSMakeRect(0,0,size.width,size.height)];[NSGraphicsContext restoreGraphicsState];
    return rep;
}
static UBPixelStats renderLayerTree(CALayer *target,NSUInteger width,NSUInteger height){
    // Only this test loads the system Metal framework. The trainer product gains
    // neither a Metal link dependency nor a fallback software rendering result.
    static void *metal;static dispatch_once_t once;
    dispatch_once(&once,^{metal=dlopen("/System/Library/Frameworks/Metal.framework/Metal",RTLD_LAZY|RTLD_LOCAL);});
    id<MTLDevice> (*createDevice)(void)=metal ? dlsym(metal,"MTLCreateSystemDefaultDevice") : NULL;
    id<MTLDevice> device=createDevice ? createDevice() : nil;
    if(!device)unavailable("actual cursor-layer compositor needs a Metal GPU");
    id<MTLCommandQueue> queue=[device newCommandQueue];require(queue!=nil,"create the isolated compositor queue");
    Class textureType=NSClassFromString(@"MTLTextureDescriptor");require(textureType!=Nil,"resolve the system Metal texture descriptor");
    MTLTextureDescriptor *descriptor=[textureType texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:width height:height mipmapped:NO];
    descriptor.storageMode=MTLStorageModePrivate;descriptor.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;
    id<MTLTexture> texture=[device newTextureWithDescriptor:descriptor];require(texture!=nil,"allocate a fresh offscreen compositor texture");
    NSUInteger stride=(width*4+255)&~(NSUInteger)255,length=stride*height;
    id<MTLBuffer> pixels=[device newBufferWithLength:length options:MTLResourceStorageModeShared];require(pixels!=nil,"allocate an explicit synchronized GPU readback buffer");memset(pixels.contents,0,length);
    CARenderer *renderer=[CARenderer rendererWithMTLTexture:texture options:@{kCARendererMetalCommandQueue:queue}];
    renderer.layer=target;renderer.bounds=target.bounds;[CATransaction flush];
    for(int frame=0;frame<3;frame++){
        [renderer beginFrameAtTime:CACurrentMediaTime() timeStamp:NULL];[renderer addUpdateRect:renderer.bounds];[renderer render];[renderer endFrame];
        // CARenderer committed onto this queue. A subsequent command buffer fences
        // its GPU work before CPU pixels are inspected; no screenshots are involved.
        id<MTLCommandBuffer> fence=[queue commandBuffer];id<MTLBlitCommandEncoder> blit=[fence blitCommandEncoder];
        [blit copyFromTexture:texture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0,0,0) sourceSize:MTLSizeMake(width,height,1)
            toBuffer:pixels destinationOffset:0 destinationBytesPerRow:stride destinationBytesPerImage:length];
        [blit endEncoding];[fence commit];[fence waitUntilCompleted];
        require(fence.status==MTLCommandBufferStatusCompleted,"the real compositor finished its frame");
    }
    const uint8_t *bytes=pixels.contents;UBPixelStats stats={.width=width,.height=height};
    for(NSUInteger y=0;y<height;y++)for(NSUInteger x=0;x<width;x++){
        const uint8_t *pixel=bytes+y*stride+x*4;int red=pixel[2],green=pixel[1],blue=pixel[0];
        if(red || green || blue || pixel[3])stats.nonzero++;
        if(pixel[3]>230){
            stats.opaque++;
            if(abs(red-green)<25 && abs(green-blue)<25)stats.ink++;
            if(red>200 && green<100 && blue<100)stats.red++;
            if(blue>200 && red<100 && green<100)stats.blue++;
        }
    }
    renderer.layer=nil;lastPixels=stats;return stats;
}
static void checkRendererBaseline(NSUInteger width,NSUInteger height){
    // Independent capability control: no NSView backing layers, cursor code,
    // subject geometry or trainer z positions take part in this known image.
    CALayer *canvas=[CALayer layer];canvas.frame=CGRectMake(0,0,width,height);canvas.backgroundColor=NSColor.redColor.CGColor;
    CALayer *patch=[CALayer layer];patch.frame=CGRectMake(width/4.0,height/4.0,width/2.0,height/2.0);
    patch.backgroundColor=NSColor.blueColor.CGColor;[canvas addSublayer:patch];
    UBPixelStats stats=renderLayerTree(canvas,width,height);printPixels("Independent CALayer control",stats);
    if(!stats.nonzero)unavailable("CARenderer returned an entirely empty independent opaque CALayer control");
    NSUInteger area=width*height;
    require(stats.opaque>area*9/10 && stats.red>area*6/10 && stats.blue>area/5,
        "independent CALayer control contains the expected opaque red canvas and blue patch");
}
static CGFloat largestDepth(CALayer *layer){
    CGFloat depth=fabs(layer.zPosition);
    for(CALayer *child in layer.sublayers)depth=fmax(depth,largestDepth(child));
    return depth;
}
static CALayer *renderableSnapshot(CALayer *source,CGFloat depthScale){
    // Hidden AppKit backing layers need not be renderable by CARenderer on every
    // macOS version. Copy their public state, never their private class/delegate.
    // The fixture is planar. A common positive depth scale preserves its actual
    // sibling ordering while keeping the offscreen camera's depth range bounded.
    CALayer *copy=[CALayer layer];copy.bounds=source.bounds;copy.position=source.position;
    copy.anchorPoint=source.anchorPoint;copy.zPosition=source.zPosition*depthScale;
    copy.transform=source.transform;copy.sublayerTransform=source.sublayerTransform;
    copy.hidden=source.hidden;copy.opacity=source.opacity;copy.masksToBounds=source.masksToBounds;
    copy.geometryFlipped=source.geometryFlipped;copy.backgroundColor=source.backgroundColor;
    copy.contents=source.contents;copy.contentsScale=source.contentsScale;
    copy.contentsRect=source.contentsRect;copy.contentsGravity=source.contentsGravity;
    for(CALayer *child in source.sublayers)[copy addSublayer:renderableSnapshot(child,depthScale)];
    return copy;
}
static NSUInteger compositeInk(UBCursorLayerHost *host,NSInteger scale){
    NSView *parent=host.panel.contentView;[parent layoutSubtreeIfNeeded];NSSize size=parent.bounds.size;
    // An ordered-out NSView may discard its backing contents after hide/show.
    // Materialize the product's actual drawRect on a fresh clear surface instead
    // of relying on the hidden window's display scheduling to refill that cache.
    UBCursorView *cursor=cursorFor(host);
    if(!cursor.hidden)cursor.layer.contents=(__bridge id)paintArrow(cursor,scale).CGImage;
    // An ordered-out fixture has no AppKit render-server attachment. Materialize
    // its actual backing siblings in native subview order without a visible window.
    for(NSView *view in parent.subviews)if(view.layer.superlayer!=parent.layer)[parent.layer addSublayer:view.layer];
    NSUInteger width=(NSUInteger)size.width*(NSUInteger)scale,height=(NSUInteger)size.height*(NSUInteger)scale;
    CALayer *target=[CALayer layer];target.frame=CGRectMake(0,0,width,height);
    CALayer *content=renderableSnapshot(parent.layer,0.25/fmax(1,largestDepth(parent.layer)));
    content.anchorPoint=CGPointZero;content.position=CGPointZero;
    content.affineTransform=CGAffineTransformMakeScale(scale,scale);[target addSublayer:content];
    UBPixelStats stats=renderLayerTree(target,width,height);
    if(stats.opaque<=width*height*9/10){
        for(NSView *view in @[parent,host.overlay,cursorFor(host)]){
            CALayer *layer=view.layer;
            fprintf(stderr,"Subject %s: viewBounds=%s layerBounds=%s position=%s hidden=%d z=%.0f\n",
                NSStringFromClass(view.class).UTF8String,NSStringFromRect(view.bounds).UTF8String,
                NSStringFromRect(layer.bounds).UTF8String,NSStringFromPoint(layer.position).UTF8String,layer.hidden,(double)layer.zPosition);
        }
    }
    // A passing capability control never turns a broken subject into a skip.
    require(stats.opaque>width*height*9/10,"the opaque trainer layer really covers the composite canvas");
    return stats.ink;
}
static void place(UBCursorLayerHost *host,UBCursorView *cursor,NSPoint point){
    [cursor updateAtScreenPoint:[host.panel convertPointToScreen:point] enabled:YES];
    require(!cursor.hidden,"known in-window coordinates show the actual cursor view");
    NSPoint hot=cursor.pointerHotspot;
    require(fabs(NSMinX(cursor.frame)+hot.x-point.x)<1 && fabs(NSMaxY(cursor.frame)-hot.y-point.y)<1,"layer ordering preserves the original pointer hotspot");
}
int main(void){@autoreleasepool{
    [NSApplication sharedApplication];[NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    checkRendererBaseline(240,160);checkRendererBaseline(480,320);
    UBCursorLayerHost *host=[UBCursorLayerHost new];UBUpdateCursor(host,YES);UBCursorView *cursor=cursorFor(host);
    require(cursor.superview==host.panel.contentView && ![cursor hitTest:NSZeroPoint],"cursor remains a click-through sibling of the trainer");
    NSPoint point=NSMakePoint(120,100);
    for(NSNumber *density in @[@1,@2]){
        host.fixturePanel.fixtureVisible=YES;NSInteger scale=density.integerValue;NSBitmapImageRep *arrow=paintArrow(cursor,scale);cursor.layer.contents=(__bridge id)arrow.CGImage;
        place(host,cursor,point);
        // Negative control reproduces the previous ordering using real painted
        // cursor pixels. View.hidden == NO alone must never pass this test.
        cursor.layer.zPosition=host.overlay.layer.zPosition-1;
        NSUInteger behind=compositeInk(host,scale);
        require(behind==0,"an otherwise visible cursor behind the opaque trainer is actually covered");
        UBUpdateCursor(host,YES);place(host,cursor,point);
        NSUInteger ink=compositeInk(host,scale);
        printf("Composite %ldx: %lu visible arrow pixels\n",(long)scale,(unsigned long)ink);
        require(ink>50*(NSUInteger)scale*(NSUInteger)scale,"opening places real cursor pixels above the opaque trainer material");
        // Repeat the covered control after a successful frame: zero pixels must
        // follow z ordering, not a cold texture or an undrawn initial layer.
        cursor.layer.zPosition=host.overlay.layer.zPosition-1;
        require(compositeInk(host,scale)==0,"lowering a previously painted visible cursor really covers its pixels");
        UBUpdateCursor(host,YES);place(host,cursor,point);
        require(compositeInk(host,scale)>50*(NSUInteger)scale*(NSUInteger)scale,"opening recovers an already painted cursor above the trainer");
        host.overlay.layer.zPosition+=100000;UBUpdateCursor(host,YES);place(host,cursor,point);
        require(compositeInk(host,scale)>50*(NSUInteger)scale*(NSUInteger)scale,"cursor follows a changed overlay layer position");
        for(int i=0;i<20;i++){
            UBUpdateCursor(host,NO);require(cursor.hidden && compositeInk(host,scale)==0,"closing removes every cursor pixel");
            UBUpdateCursor(host,YES);require(cursorFor(host)==cursor,"opening reuses the same cursor and native parent");place(host,cursor,point);
            require(compositeInk(host,scale)>50*(NSUInteger)scale*(NSUInteger)scale,"repeated opening keeps the cursor above the trainer");
        }
        host.fixturePanel.fixtureVisible=NO;[cursor updateAtScreenPoint:[host.panel convertPointToScreen:point] enabled:YES];
        require(cursor.hidden && compositeInk(host,scale)==0,"hidden panels cannot retain visible cursor pixels");
    }
    UBUpdateCursor(host,NO);[host.fixturePanel close];
    puts("PASS: actual 1x/2x sibling-layer cursor compositing, covered negative control, changing overlay z order, repeated open/close, click-through and hotspot. No games or visible windows.");
}return 0;}
