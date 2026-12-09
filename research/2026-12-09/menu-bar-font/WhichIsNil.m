#import <AppKit/AppKit.h>
// Which value comes back nil, and where? Writes no files.
int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        long n = argc > 1 ? atol(argv[1]) : 200000;
        static long fontNilIn = 0, colorNilIn = 0, fontNilOut = 0, colorNilOut = 0, sharedRaise = 0;
        NSFont *shared = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightMedium];
        for (long i = 0; i < n; i++) {
            @autoreleasepool {
                if ([NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightMedium] == nil) fontNilOut++;
                if (NSColor.labelColor == nil) colorNilOut++;
                NSString *text = [NSString stringWithFormat:@"%ld:%02ld", (i / 60) % 100, i % 60];
                NSImage *image = [NSImage imageWithSize:NSMakeSize(60, 22) flipped:NO drawingHandler:^BOOL(NSRect r) {
                    NSFont *font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightMedium];
                    NSColor *color = NSColor.labelColor;
                    if (font == nil) fontNilIn++;
                    if (color == nil) colorNilIn++;
                    @try {
                        NSAttributedString *s = [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: shared, NSForegroundColorAttributeName: NSColor.blackColor}];
                        NSSize size = [s size];
                        [s drawAtPoint:NSMakePoint(2, (22 - size.height) / 2)];
                    } @catch (NSException *e) { if (sharedRaise++ < 1) fprintf(stderr, "%s\n%s\n", e.reason.UTF8String, [[e.callStackSymbols subarrayWithRange:NSMakeRange(0, MIN(8, e.callStackSymbols.count))] componentsJoinedByString:@"\n"].UTF8String); }
                    return YES;
                }];
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:120 pixelsHigh:44 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                [NSGraphicsContext saveGraphicsState];
                NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
                [image drawInRect:NSMakeRect(0, 0, 60, 22)];
                [NSGraphicsContext restoreGraphicsState];
            }
        }
        printf("ran %ld: font nil outside %ld inside %ld; labelColor nil outside %ld inside %ld; layout with a shared font raised %ld\n", n, fontNilOut, fontNilIn, colorNilOut, colorNilIn, sharedRaise);
    }
    return 0;
}
