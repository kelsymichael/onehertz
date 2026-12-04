#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs `work` and returns the Objective-C exception it raised, or nil.
///
/// Swift cannot catch an Objective-C exception: one raised under Swift code ends the
/// process. AppKit, Core Text and AVFoundation raise them now and then for reasons a caller
/// cannot rule out beforehand, so the few calls that have done it run through here.
NSException *_Nullable OHZCatching(NS_NOESCAPE void (^work)(void));

NS_ASSUME_NONNULL_END
