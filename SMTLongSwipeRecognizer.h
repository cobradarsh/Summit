#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Recognizes one finger swiping a long way up, as soon as it has moved far enough.
// A shorter swipe fails when the finger lifts, so another tweak's swipe can wait for that and take it.
@interface SMTLongSwipeRecognizer : UIGestureRecognizer
@end

NS_ASSUME_NONNULL_END
