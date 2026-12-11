#import <UIKit/UIKit.h>
#import "Headers.h"

NS_ASSUME_NONNULL_BEGIN

// Everything Summit asks of SpringBoard.
// Call these on the main thread, except the row-icon functions, which work on any thread.

#pragma mark Icons on screen

CGRect SMTIconImageFrame(SBIconView *iconView);         // the icon picture, in the icon view's coordinates
SBIconImageInfo SMTIconImageInfo(SBIconView *iconView); // how that picture is drawn

#pragma mark Apps

BOOL SMTAppIsInstalled(NSString *bundleID);
SBIcon *_Nullable SMTIconForBundleID(NSString *bundleID); // nil for apps that have no icon anywhere
NSString *SMTDisplayName(NSString *bundleID);
NSString *_Nullable SMTBadgeText(NSString *bundleID);     // red notification badge; nil if it has none
UIImage *_Nullable SMTHomeIconImage(NSString *bundleID, SBIconImageInfo info);
void SMTLaunchApp(NSString *bundleID);

#pragma mark Small icons for lists

UIImage *_Nullable SMTCachedRowIcon(NSString *bundleID);
UIImage *_Nullable SMTLoadRowIcon(NSString *bundleID); // slow, so keep it off the main thread

#pragma mark Caching

// Names and icons are remembered. Call this when they may have changed.
void SMTClearCaches(void);

NS_ASSUME_NONNULL_END
