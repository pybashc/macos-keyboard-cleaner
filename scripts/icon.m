// Resolution-independent KeyRinse artwork. Render each Finder size directly.
#import <Cocoa/Cocoa.h>

static NSColor *color(unsigned rgb) {
    return [NSColor colorWithSRGBRed:(rgb>>16)/255. green:((rgb>>8)&255)/255. blue:(rgb&255)/255. alpha:1];
}
static void tile(NSRect rect, CGFloat radius, unsigned top, unsigned bottom) {
    NSBezierPath *shape=[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
    // Horizontal bands avoid noisy dithering in the largest Finder resources.
    [NSGraphicsContext saveGraphicsState];
    [shape addClip];
    NSColor *a=color(bottom), *b=color(top);
    CGFloat step=1./CGContextGetCTM(NSGraphicsContext.currentContext.CGContext).a;
    for (CGFloat y=floor(NSMinY(rect)/step)*step; y<NSMaxY(rect); y+=step) {
        CGFloat t=MIN(1,MAX(0,(y+step/2-NSMinY(rect))/rect.size.height));
        [[a blendedColorWithFraction:t ofColor:b] setFill];
        NSRectFill(NSMakeRect(0,y,1024,step));
    }
    [NSGraphicsContext restoreGraphicsState];
}
static void shine(CGFloat x, CGFloat y, CGFloat r, unsigned rgb) {
    NSBezierPath *star=[NSBezierPath bezierPath];
    [star moveToPoint:NSMakePoint(x,y+r)];
    for (int i=0;i<4;i++) {
        CGFloat a=M_PI_2*i,b=M_PI_2*(i+1);
        [star curveToPoint:NSMakePoint(x+r*sin(b),y+r*cos(b))
            controlPoint1:NSMakePoint(x+.16*r*sin(a),y+.16*r*cos(a))
            controlPoint2:NSMakePoint(x+.16*r*sin(b),y+.16*r*cos(b))];
    }
    [color(rgb) setFill];
    [star fill];
}
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc!=3) return 1;
        int size=atoi(argv[1]);
        NSBitmapImageRep *rep=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:size
            pixelsHigh:size bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
            colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
        NSAffineTransform *scale=[NSAffineTransform transform];
        [scale scaleBy:size/1024.];
        [scale concat];
        tile(NSMakeRect(100,100,824,824),188,0x267587,0x062639);
        tile(NSMakeRect(108,112,808,808),181,0x124759,0x061c32);
        tile(NSMakeRect(227,222,570,516),124,0x07334a,0x011526);
        tile(NSMakeRect(227,255,570,506),124,0x87ffea,0x05a79f);
        tile(NSMakeRect(264,343,496,424),98,0xffffff,0xb7fff2);
        tile(NSMakeRect(275,352,474,403),90,0xdffffa,0x53ebd6);
        shine(501,550,185,0x063749);
        if (size>=32) shine(642,657,61,0x096073);
        NSData *png=[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        return ![png writeToFile:[NSString stringWithUTF8String:argv[2]] atomically:YES];
    }
}
