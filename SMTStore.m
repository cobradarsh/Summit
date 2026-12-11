#import "SMTStore.h"

NSString *const SMTSuiteName = @"com.adarsh.summit";
NSString *const SMTPrefsChangedNotification = @"com.adarsh.summit/prefschanged";
NSNotificationName const SMTStoreDidChangeNotification = @"SMTStoreDidChangeNotification";

static NSString *const kStacksKey = @"Stacks";

typedef NSDictionary<NSString *, NSString *> SMTStack; // direction → child bundle ID

#pragma mark - Directions

NSArray<NSString *> *SMTAllDirections(void) {
    // These names are saved in the user's stacks, so never rename them.
    static NSArray<NSString *> *directions;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        directions = @[@"up", @"upRight", @"right", @"downRight", @"down", @"downLeft", @"left", @"upLeft"];
    });
    return directions;
}

CGPoint SMTStepsForDirection(NSString *direction) {
    NSString *name = direction.lowercaseString;
    CGFloat x = [name hasSuffix:@"right"] ? 1 : [name hasSuffix:@"left"] ? -1 : 0;
    CGFloat y = [name hasPrefix:@"down"] ? 1 : [name hasPrefix:@"up"] ? -1 : 0;
    return CGPointMake(x, y);
}

#pragma mark - Store

// Keeps only well-formed entries, so nothing else has to distrust what was read from disk.
static NSDictionary<NSString *, SMTStack *> *SMTValidStacks(NSDictionary *saved) {
    NSMutableDictionary<NSString *, SMTStack *> *stacks = [NSMutableDictionary dictionary];
    for (id parent in saved) {
        NSDictionary *savedStack = saved[parent];
        if (![parent isKindOfClass:[NSString class]] || ![savedStack isKindOfClass:[NSDictionary class]]) continue;

        NSMutableDictionary<NSString *, NSString *> *stack = [NSMutableDictionary dictionary];
        for (NSString *direction in SMTAllDirections()) {
            id child = savedStack[direction];
            if ([child isKindOfClass:[NSString class]]) stack[direction] = child;
        }
        if (stack.count) stacks[parent] = [stack copy];
    }
    return [stacks copy];
}

@implementation SMTStore {
    NSUserDefaults *_defaults;
    NSDictionary<NSString *, SMTStack *> *_stacks;
}

+ (instancetype)shared {
    static SMTStore *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[SMTStore alloc] init]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) [self load];
    return self;
}

- (void)reload {
    [self load];
    [self postChange];
}

- (void)postChange {
    [[NSNotificationCenter defaultCenter] postNotificationName:SMTStoreDidChangeNotification object:self];
}

- (void)load {
    // Drop SpringBoard's cached copy so changes made in Settings are picked up.
    CFPreferencesAppSynchronize((__bridge CFStringRef)SMTSuiteName);
    _defaults = [[NSUserDefaults alloc] initWithSuiteName:SMTSuiteName];

    _enabled = [self boolForKey:@"enabled" fallback:YES];
    _showLabels = [self boolForKey:@"showLabels" fallback:YES];
    _showBadges = [self boolForKey:@"showBadges" fallback:YES];
    _showIndicator = [self boolForKey:@"showIndicator" fallback:YES];
    _blurBackground = [self boolForKey:@"blurBackground" fallback:YES];
    _staggered = [self boolForKey:@"staggered" fallback:YES];
    _haptics = [self boolForKey:@"haptics" fallback:YES];
    _swipeDistance = [self floatForKey:@"swipeDistance" fallback:160 min:80 max:300];
    _fadeAmount = [self floatForKey:@"fadeAmount" fallback:0.6 min:0 max:1];
    _fadeDuration = [self floatForKey:@"fadeDuration" fallback:0.25 min:0.05 max:1];
    _moveDuration = [self floatForKey:@"moveDuration" fallback:0.5 min:0.1 max:1.5];
    _springDamping = [self floatForKey:@"springDamping" fallback:0.75 min:0.1 max:1];
    _springVelocity = [self floatForKey:@"springVelocity" fallback:0.5 min:0 max:5];
    _stacks = SMTValidStacks([_defaults dictionaryForKey:kStacksKey]);
}

- (BOOL)boolForKey:(NSString *)key fallback:(BOOL)fallback {
    id value = [_defaults objectForKey:key];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : fallback;
}

- (CGFloat)floatForKey:(NSString *)key fallback:(CGFloat)fallback min:(CGFloat)min max:(CGFloat)max {
    id value = [_defaults objectForKey:key];
    if (![value isKindOfClass:[NSNumber class]]) return fallback;
    return MIN(MAX([value doubleValue], min), max);
}

#pragma mark Stacks

- (BOOL)hasStackForBundleID:(NSString *)bundleID {
    return _stacks[bundleID] != nil;
}

- (NSString *)childForParent:(NSString *)parent direction:(NSString *)direction {
    return _stacks[parent][direction];
}

- (NSArray<NSString *> *)childrenForParent:(NSString *)parent {
    return _stacks[parent].allValues ?: @[];
}

- (void)setChild:(NSString *)child forParent:(NSString *)parent direction:(NSString *)direction {
    NSMutableDictionary<NSString *, NSString *> *stack = [_stacks[parent] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (child) stack[direction] = child;
    else [stack removeObjectForKey:direction];

    NSMutableDictionary<NSString *, SMTStack *> *stacks = [_stacks mutableCopy];
    if (stack.count) stacks[parent] = [stack copy];
    else [stacks removeObjectForKey:parent];

    _stacks = [stacks copy];
    [_defaults setObject:_stacks forKey:kStacksKey];
    [self postChange];
}

@end
