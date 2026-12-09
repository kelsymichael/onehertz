#import <AppKit/AppKit.h>
// Measures and draws menu-bar-like text under @try, as OHZCatching does. Writes no files.
int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        static long inner = 0; long n = argc > 1 ? atol(argv[1]) : 200000, caught = 0;
        for (long i = 0; i < n; i++) {
            @autoreleasepool {
                NSString *text = [NSString stringWithFormat:@"%ld:%02ld", (i / 60) % 100, i % 60];
                NSImage *image = [NSImage imageWithSize:NSMakeSize(60, 22) flipped:NO drawingHandler:^BOOL(NSRect r) {
                    @try {
                        NSFont *font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightMedium];
                        NSAttributedString *s = [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: NSColor.labelColor}];
                        NSSize size = [s size];
                        [s drawAtPoint:NSMakePoint(2, (22 - size.height) / 2)];
                    } @catch (NSException *e) { if (inner++ < 2) { fprintf(stderr, "i=%ld text=%s\n%s\n%s\n", i, text.UTF8String, e.reason.UTF8String, [[e.callStackSymbols subarrayWithRange:NSMakeRange(0, MIN(9, e.callStackSymbols.count))] componentsJoinedByString:@"\n"].UTF8String); } return NO; }
                    return YES;
                }];
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:120 pixelsHigh:44 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                NSGraphicsContext *c = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
                [NSGraphicsContext saveGraphicsState]; NSGraphicsContext.currentContext = c;
                __block BOOL ok = YES; @try { [image drawInRect:NSMakeRect(0, 0, 60, 22)]; } @catch (id e) { ok = NO; } if (!ok) caught++;
                [NSGraphicsContext restoreGraphicsState];
            }
        }
        printf("ran %ld, caught inner %ld outer %ld\n", n, inner, caught);
    }
    return 0;
}
