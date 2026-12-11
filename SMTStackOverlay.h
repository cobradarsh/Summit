#import <UIKit/UIKit.h>

@class SBIconView;

// Full-screen overlay that fans a parent icon's stack out around it. Tapping the background closes it.
// In editing mode every direction shows a slot: "+" to add an app, tap an app to remove it.
@interface SMTStackOverlay : UIControl
+ (void)presentForIconView:(SBIconView *)iconView bundleID:(NSString *)bundleID editing:(BOOL)editing;
// Returns NO if no stack was open.
+ (BOOL)dismissCurrentAnimated:(BOOL)animated;
@end
