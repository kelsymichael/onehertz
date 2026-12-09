#import "OneHertzGuard.h"

NSException *_Nullable OHZCatching(NS_NOESCAPE void (^work)(void)) {
    @try {
        work();
        return nil;
    } @catch (NSException *exception) {
        return exception;
    } @catch (id thrown) {
        return [NSException exceptionWithName:@"OneHertzUnknownException"
                                       reason:[thrown description]
                                     userInfo:nil];
    }
}

NSFont *_Nullable OHZMonospacedSystemFont(CGFloat size, NSFontWeight weight) {
    return [NSFont monospacedSystemFontOfSize:size weight:weight];
}
