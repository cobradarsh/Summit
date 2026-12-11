#import "SMTSpringBoard.h"

// Sizes understood by +_applicationIconImageForBundleIdentifier:format:scale:.
static const int kSMTRowIconFormat = 0;  // 29 pt, as in Settings
static const int kSMTHomeIconFormat = 2; // Home Screen size

#pragma mark - Caching

static NSCache<NSString *, UIImage *> *SMTImageCache(void) {
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; });
    return cache;
}

static NSCache<NSString *, NSString *> *SMTNameCache(void) {
    static NSCache<NSString *, NSString *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; });
    return cache;
}

void SMTClearCaches(void) {
    [SMTImageCache() removeAllObjects];
    [SMTNameCache() removeAllObjects];
}

#pragma mark - Icons on screen

CGRect SMTIconImageFrame(SBIconView *iconView) {
    if ([iconView respondsToSelector:@selector(iconImageFrame)]) return [iconView iconImageFrame];
    return CGRectMake(0, 0, iconView.bounds.size.width, iconView.bounds.size.width);
}

SBIconImageInfo SMTIconImageInfo(SBIconView *iconView) {
    if ([iconView respondsToSelector:@selector(iconImageInfo)]) {
        SBIconImageInfo info = [iconView iconImageInfo];
        if (info.size.width > 0 && info.scale > 0) return info;
    }
    CGSize size = SMTIconImageFrame(iconView).size;
    return (SBIconImageInfo){ size, [UIScreen mainScreen].scale, size.width * 0.225 };
}

#pragma mark - Apps

static SBIconController *SMTIconController(void) {
    Class controllerClass = NSClassFromString(@"SBIconController");
    return [controllerClass respondsToSelector:@selector(sharedInstance)] ? [controllerClass sharedInstance] : nil;
}

BOOL SMTAppIsInstalled(NSString *bundleID) {
    Class controllerClass = NSClassFromString(@"SBApplicationController");
    if (![controllerClass respondsToSelector:@selector(sharedInstance)]) return YES;
    SBApplicationController *controller = [controllerClass sharedInstance];
    if (![controller respondsToSelector:@selector(applicationWithBundleIdentifier:)]) return YES;
    return [controller applicationWithBundleIdentifier:bundleID] != nil;
}

SBIcon *SMTIconForBundleID(NSString *bundleID) {
    SBIconController *controller = SMTIconController();
    if (![controller respondsToSelector:@selector(model)]) return nil;
    SBHIconModel *model = [controller model];
    if (![model respondsToSelector:@selector(applicationIconForBundleIdentifier:)]) return nil;
    return [model applicationIconForBundleIdentifier:bundleID];
}

NSString *SMTDisplayName(NSString *bundleID) {
    NSString *name = [SMTNameCache() objectForKey:bundleID];
    if (name) return name;

    SBIcon *icon = SMTIconForBundleID(bundleID);
    if ([icon respondsToSelector:@selector(displayName)]) name = [icon displayName];
    if (!name.length) {
        LSApplicationProxy *proxy = [NSClassFromString(@"LSApplicationProxy") applicationProxyForIdentifier:bundleID];
        name = proxy.localizedName;
    }
    if (!name.length) return bundleID;

    [SMTNameCache() setObject:name forKey:bundleID];
    return name;
}

NSString *SMTBadgeText(NSString *bundleID) {
    SBIcon *icon = SMTIconForBundleID(bundleID);
    if (![icon respondsToSelector:@selector(badgeNumberOrString)]) return nil;

    // Honour Settings → Notifications → Badges.
    SBIconController *controller = SMTIconController();
    if ([controller respondsToSelector:@selector(iconManager)] &&
        [controller respondsToSelector:@selector(iconManager:allowsBadgingForIcon:)] &&
        ![controller iconManager:[controller iconManager] allowsBadgingForIcon:icon]) return nil;

    id badge = [icon badgeNumberOrString];
    if ([badge isKindOfClass:[NSNumber class]]) {
        NSNumber *count = badge;
        if (count.integerValue <= 0) return nil;
        return [NSNumberFormatter localizedStringFromNumber:count numberStyle:NSNumberFormatterDecimalStyle];
    }
    if ([badge isKindOfClass:[NSString class]]) {
        NSString *text = badge;
        return text.length ? text : nil;
    }
    return nil;
}

UIImage *SMTHomeIconImage(NSString *bundleID, SBIconImageInfo info) {
    NSString *key = [NSString stringWithFormat:@"home %@ %g", bundleID, info.size.width];
    UIImage *image = [SMTImageCache() objectForKey:key];
    if (image) return image;

    // SpringBoard's own picture is exactly what the Home Screen shows, so it is sharp at any icon size.
    SBIcon *icon = SMTIconForBundleID(bundleID);
    if ([icon respondsToSelector:@selector(generateIconImageWithInfo:)]) image = [icon generateIconImageWithInfo:info];
    if (!image) image = [UIImage _applicationIconImageForBundleIdentifier:bundleID format:kSMTHomeIconFormat scale:info.scale];

    if (image) [SMTImageCache() setObject:image forKey:key];
    return image;
}

// Whether SpringBoard has its own way of launching apps. If it only inherits UIKit's, that one must not be used:
// it asks SpringBoard to launch the app and waits for an answer, which SpringBoard can't give while it waits.
static BOOL SMTSpringBoardCanLaunchApps(void) {
    SEL launch = @selector(launchApplicationWithIdentifier:suspended:);
    return [[UIApplication sharedApplication] methodForSelector:launch] != [UIApplication instanceMethodForSelector:launch];
}

void SMTLaunchApp(NSString *bundleID) {
    if (SMTSpringBoardCanLaunchApps() &&
        [[UIApplication sharedApplication] launchApplicationWithIdentifier:bundleID suspended:NO]) return;

    // Otherwise ask LaunchServices, but never from the main thread. It turns around and asks SpringBoard
    // to open the app, so on the main thread everything would freeze until it gives up waiting.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        [[NSClassFromString(@"LSApplicationWorkspace") defaultWorkspace] openApplicationWithBundleID:bundleID];
    });
}

#pragma mark - Small icons for lists

static NSString *SMTRowIconKey(NSString *bundleID) {
    return [@"row " stringByAppendingString:bundleID];
}

UIImage *SMTCachedRowIcon(NSString *bundleID) {
    return [SMTImageCache() objectForKey:SMTRowIconKey(bundleID)];
}

UIImage *SMTLoadRowIcon(NSString *bundleID) {
    UIImage *image = [UIImage _applicationIconImageForBundleIdentifier:bundleID
                                                                format:kSMTRowIconFormat
                                                                 scale:[UIScreen mainScreen].scale];
    if (image) [SMTImageCache() setObject:image forKey:SMTRowIconKey(bundleID)];
    return image;
}
