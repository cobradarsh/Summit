#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const SMTSuiteName;
// Darwin notification: Settings changed something.
extern NSString *const SMTPrefsChangedNotification;
// Posted inside SpringBoard, on the main thread, after a setting or a stack changed.
extern NSNotificationName const SMTStoreDidChangeNotification;

// The eight places a child app can sit around its parent icon, clockwise from the top.
NSArray<NSString *> *SMTAllDirections(void);
// That place counted in steps from the parent, e.g. "upRight" is (1, -1).
CGPoint SMTStepsForDirection(NSString *direction);

// Settings + stack storage, backed by the com.adarsh.summit preferences domain.
// Stacks are stored as { parentBundleID: { direction: childBundleID } }.
// Everything is kept in memory, so reading is cheap enough to do for every icon.
@interface SMTStore : NSObject
+ (instancetype)shared;
- (void)reload;

@property (nonatomic, readonly) BOOL enabled;
@property (nonatomic, readonly) BOOL showLabels;
@property (nonatomic, readonly) BOOL showBadges;
@property (nonatomic, readonly) BOOL showIndicator;
@property (nonatomic, readonly) BOOL blurBackground;
@property (nonatomic, readonly) BOOL staggered;
@property (nonatomic, readonly) BOOL haptics;
@property (nonatomic, readonly) CGFloat swipeDistance; // how far a long swipe has to go, in points
@property (nonatomic, readonly) CGFloat fadeAmount;
@property (nonatomic, readonly) CGFloat fadeDuration;
@property (nonatomic, readonly) CGFloat moveDuration;
@property (nonatomic, readonly) CGFloat springDamping;
@property (nonatomic, readonly) CGFloat springVelocity;

- (BOOL)hasStackForBundleID:(NSString *)bundleID;
- (nullable NSString *)childForParent:(NSString *)parent direction:(NSString *)direction;
- (NSArray<NSString *> *)childrenForParent:(NSString *)parent;
// Pass nil as child to clear that slot.
- (void)setChild:(nullable NSString *)child forParent:(NSString *)parent direction:(NSString *)direction;
@end

NS_ASSUME_NONNULL_END
