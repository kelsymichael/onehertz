#import <AppKit/AppKit.h>
// Which font factories come back nil when nothing holds the font between draws? Writes no files.
int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        long n = argc > 1 ? atol(argv[1]) : 200000;
        int which = argc > 2 ? atoi(argv[2]) : 0;
        static long nils = 0;
        for (long i = 0; i < n; i++) {
            @autoreleasepool {
                NSString *text = [NSString stringWithFormat:@"%ld:%02ld", (i / 60) % 100, i % 60];
                NSImage *image = [NSImage imageWithSize:NSMakeSize(60, 22) flipped:NO drawingHandler:^BOOL(NSRect r) {
                    NSFont *font = which == 0 ? [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightMedium]
                        : which == 1 ? [NSFont systemFontOfSize:12 weight:NSFontWeightMedium]
                        : which == 2 ? [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium]
                        : [NSFont systemFontOfSize:12];
                    if (font == nil) { nils++; return YES; }
                    NSAttributedString *s = [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: font}];
                    [s drawAtPoint:NSMakePoint(2, 3)];
                    return YES;
                }];
                NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:120 pixelsHigh:44 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
                [NSGraphicsContext saveGraphicsState];
                NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
                [image drawInRect:NSMakeRect(0, 0, 60, 22)];
                [NSGraphicsContext restoreGraphicsState];
            }
        }
        printf("factory %d: ran %ld, nil %ld\n", which, n, nils);
    }
    return 0;
}
