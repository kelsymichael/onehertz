#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Runs `work` and returns the Objective-C exception it raised, or nil.
///
/// Swift cannot catch an Objective-C exception: one raised under Swift code ends the
/// process. AppKit, Core Text and AVFoundation raise them now and then for reasons a caller
/// cannot rule out beforehand, so the few calls that have done it run through here.
NSException *_Nullable OHZCatching(NS_NOESCAPE void (^work)(void));

/// `+[NSFont monospacedSystemFontOfSize:weight:]`, declared as what it is: nullable.
///
/// AppKit's header says it never returns nil, so Swift cannot see a nil from it. It does
/// return nil now and then when nothing is holding the font it made last time, and a nil
/// font in an attribute dictionary makes Core Text raise where nothing can catch it.
NSFont *_Nullable OHZMonospacedSystemFont(CGFloat size, NSFontWeight weight);

NS_ASSUME_NONNULL_END
