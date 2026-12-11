// Summit — nest apps in a "stack" under any Home Screen icon.
//
//  • Long swipe up on an icon that has a stack → its child apps fan out around it.
//  • Long swipe up on any icon in jiggle mode  → edit that icon's stack.
//  • Long-press an icon → "Create Stack" / "Edit Stack" → edit that icon's stack.

#import <objc/runtime.h>
#import "Headers.h"
#import "SMTStore.h"
#import "SMTSpringBoard.h"
#import "SMTLongSwipeRecognizer.h"
#import "SMTStackOverlay.h"
#import "SMTAppPicker.h"

static NSString *const kSMTShortcutType = @"com.adarsh.summit.edit-stack";
static char kSMTSwipeKey;
static char kSMTIndicatorKey;

// Every icon view that has been on screen, so their indicators can be refreshed when something changes.
static NSHashTable<SBIconView *> *gIconViews;

#pragma mark - Icons

// The app behind an icon view, or nil if Summit should leave that icon alone.
static NSString *SMTEligibleBundleID(SBIconView *iconView) {
    if (![SMTStore shared].enabled) return nil;

    SBIcon *icon = iconView.icon;
    if (![icon respondsToSelector:@selector(isApplicationIcon)] || ![icon isApplicationIcon]) return nil;

    // Keep out of the App Library and other non-Home-Screen icon lists.
    NSString *location = [iconView respondsToSelector:@selector(location)] ? iconView.location : nil;
    if ([location containsString:@"AppLibrary"]) return nil;

    NSString *bundleID = [icon applicationBundleID];
    return bundleID.length ? bundleID : nil;
}

static BOOL SMTIsEditing(SBIconView *iconView) {
    return [iconView respondsToSelector:@selector(isEditing)] && iconView.isEditing;
}

// The app whose stack a long swipe on this icon opens, or nil if the swipe should do nothing.
static NSString *SMTSwipeBundleID(SBIconView *iconView) {
    NSString *bundleID = SMTEligibleBundleID(iconView);
    if (!bundleID) return nil;
    if (SMTIsEditing(iconView)) return bundleID;
    return [[SMTStore shared] hasStackForBundleID:bundleID] ? bundleID : nil;
}

#pragma mark - Swipe gesture

// Decides which touches Summit's swipe looks at, and which other swipes have to wait for it.
@interface SMTSwipeFilter : NSObject <UIGestureRecognizerDelegate>
@end

@implementation SMTSwipeFilter

// Don't even notice touches on icons where a swipe does nothing.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    return SMTSwipeBundleID((SBIconView *)recognizer.view) != nil;
}

// Other tweaks use a normal swipe up on icons (AppData, for one), and iOS recognizes that while the finger is
// still moving. Make those wait until this swipe turns out to be a short one.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:[UISwipeGestureRecognizer class]]
        && (((UISwipeGestureRecognizer *)other).direction & UISwipeGestureRecognizerDirectionUp) != 0;
}

@end

static SMTSwipeFilter *gSwipeFilter;

#pragma mark - Stack indicator

// The small bar above an icon that has a stack.
static UIView *SMTMakeIndicator(void) {
    UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 18, 4)];
    bar.userInteractionEnabled = NO;
    bar.backgroundColor = [UIColor colorWithWhite:1 alpha:0.9];
    bar.layer.cornerRadius = 2;
    bar.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:bar.bounds cornerRadius:2].CGPath;
    bar.layer.shadowOpacity = 0.35;
    bar.layer.shadowRadius = 2;
    bar.layer.shadowOffset = CGSizeZero;
    return bar;
}

static void SMTUpdateIndicator(SBIconView *iconView) {
    if (!iconView.window) return; // not set up yet, or on its way out

    UIView *indicator = objc_getAssociatedObject(iconView, &kSMTIndicatorKey);
    SMTStore *store = [SMTStore shared];
    NSString *bundleID = store.showIndicator ? SMTEligibleBundleID(iconView) : nil;
    if (!bundleID || ![store hasStackForBundleID:bundleID]) {
        indicator.hidden = YES;
        return;
    }

    if (!indicator) {
        indicator = SMTMakeIndicator();
        objc_setAssociatedObject(iconView, &kSMTIndicatorKey, indicator, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (indicator.superview != iconView) [iconView addSubview:indicator];
    CGRect image = SMTIconImageFrame(iconView);
    indicator.center = CGPointMake(CGRectGetMidX(image), CGRectGetMinY(image) - 6);
    indicator.hidden = NO;
}

static void SMTUpdateAllIndicators(void) {
    for (SBIconView *iconView in gIconViews.allObjects) SMTUpdateIndicator(iconView);
}

#pragma mark - Hooks

%hook SBIconView

- (void)didMoveToWindow {
    %orig;
    if (!self.window) return;

    [gIconViews addObject:self];
    SMTUpdateIndicator(self);

    if (objc_getAssociatedObject(self, &kSMTSwipeKey)) return;
    SMTLongSwipeRecognizer *swipe = [[SMTLongSwipeRecognizer alloc] initWithTarget:self action:@selector(smt_handleLongSwipe:)];
    swipe.delegate = gSwipeFilter;
    [self addGestureRecognizer:swipe];
    objc_setAssociatedObject(self, &kSMTSwipeKey, swipe, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Icon views are recycled, so the indicator has to follow the icon, not the view.
- (void)setIcon:(SBIcon *)icon {
    %orig;
    SMTUpdateIndicator(self);
}

- (void)layoutSubviews {
    %orig;
    SMTUpdateIndicator(self);
}

%new
- (void)smt_handleLongSwipe:(SMTLongSwipeRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateRecognized) return;

    NSString *bundleID = SMTSwipeBundleID(self);
    if (bundleID) [SMTStackOverlay presentForIconView:self bundleID:bundleID editing:SMTIsEditing(self)];
}

- (NSArray *)applicationShortcutItems {
    NSArray *items = %orig;
    NSString *bundleID = SMTEligibleBundleID(self);
    if (!bundleID) return items;

    SBSApplicationShortcutItem *item = [[%c(SBSApplicationShortcutItem) alloc] init];
    item.type = kSMTShortcutType;
    item.localizedTitle = [[SMTStore shared] hasStackForBundleID:bundleID] ? @"Edit Stack" : @"Create Stack";
    item.icon = [[%c(SBSApplicationShortcutSystemPrivateIcon) alloc] initWithSystemImageName:@"square.stack.3d.up"];
    item.bundleIdentifierToLaunch = bundleID;

    NSMutableArray *result = items ? [items mutableCopy] : [NSMutableArray array];
    [result addObject:item];
    return result;
}

+ (void)activateShortcut:(SBSApplicationShortcutItem *)item withBundleIdentifier:(NSString *)bundleID forIconView:(SBIconView *)iconView {
    if (![item.type isEqualToString:kSMTShortcutType]) {
        %orig;
        return;
    }
    // Let the context menu finish dismissing before the overlay appears.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [SMTStackOverlay presentForIconView:iconView bundleID:bundleID editing:YES];
    });
}

%end

%hook SBIconController

// Going Home while something of Summit's is open just closes that.
- (void)handleHomeButtonTap {
    if ([SMTAppPicker dismissCurrentAnimated:YES] || [SMTStackOverlay dismissCurrentAnimated:YES]) return;
    %orig;
}

%end

static void SMTCloseEverything(void) {
    [SMTAppPicker dismissCurrentAnimated:NO];
    [SMTStackOverlay dismissCurrentAnimated:NO];
}

%hook SpringBoard

// An app (or the Lock Screen) came to the front, for example because a notification was tapped.
- (void)frontDisplayDidChange:(id)display {
    %orig;
    if (display) SMTCloseEverything();
}

%end

#pragma mark - Notifications

static void SMTPrefsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    [[SMTStore shared] reload];
}

static void SMTScreenLocked(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    SMTCloseEverything();
    // Some icons change by themselves (Calendar's date, apps with alternate icons), so start fresh now and then.
    SMTClearCaches();
}

%ctor {
    gIconViews = [NSHashTable weakObjectsHashTable];
    gSwipeFilter = [[SMTSwipeFilter alloc] init];
    [SMTStore shared];

    CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
    CFNotificationCenterAddObserver(darwin, NULL, SMTPrefsChanged, (__bridge CFStringRef)SMTPrefsChangedNotification, NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterAddObserver(darwin, NULL, SMTScreenLocked, CFSTR("com.apple.springboard.lockcomplete"), NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    NSOperationQueue *mainQueue = [NSOperationQueue mainQueue];
    [center addObserverForName:SMTStoreDidChangeNotification object:nil queue:mainQueue usingBlock:^(NSNotification *notification) {
        SMTUpdateAllIndicators();
    }];
    [center addObserverForName:@"SBInstalledApplicationsDidChangeNotification" object:nil queue:mainQueue usingBlock:^(NSNotification *notification) {
        SMTClearCaches();
    }];
}
