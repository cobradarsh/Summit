#import "SMTStackOverlay.h"
#import <QuartzCore/QuartzCore.h>
#import "SMTStore.h"
#import "SMTSpringBoard.h"
#import "SMTAppPicker.h"

static SMTStackOverlay *gCurrentOverlay;

// Stops a view's animations right where they are, so the next one starts from what is on screen.
static void SMTFreeze(UIView *view) {
    CALayer *shown = view.layer.presentationLayer;
    if (shown) {
        view.center = shown.position;
        view.alpha = shown.opacity;
        view.transform = CATransform3DGetAffineTransform(shown.transform);
    }
    [view.layer removeAllAnimations];
}

#pragma mark - Slot

// One icon in the overlay: the parent, a child app or, while editing, an empty "+" slot.
// The view is exactly as big as the icon; the name hangs below it.
@interface SMTSlotView : UIControl
@property (nonatomic, copy, readonly) NSString *bundleID; // nil for an empty slot
@property (nonatomic, copy) NSString *direction;
@property (nonatomic) CGPoint openCenter; // where it sits while the stack is open
@end

@implementation SMTSlotView {
    UIView *_face;
    CGFloat _nameHeight;
}

- (instancetype)initWithBundleID:(NSString *)bundleID image:(UIImage *)image size:(CGFloat)size {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, size, size)])) return nil;
    _bundleID = [bundleID copy];

    if (bundleID) {
        UIImageView *icon = [[UIImageView alloc] initWithImage:image ?: [UIImage systemImageNamed:@"app.dashed"]];
        icon.contentMode = UIViewContentModeScaleAspectFit;
        icon.tintColor = [UIColor whiteColor];
        _face = icon;
    } else {
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:size * 0.38 weight:UIImageSymbolWeightSemibold];
        UIImageView *plus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"plus" withConfiguration:config]];
        plus.contentMode = UIViewContentModeCenter;
        plus.tintColor = [UIColor whiteColor];
        plus.backgroundColor = [UIColor colorWithWhite:1 alpha:0.18];
        plus.layer.cornerRadius = size * 0.225;
        plus.layer.cornerCurve = kCACornerCurveContinuous;
        plus.layer.borderWidth = 1.5;
        plus.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.55].CGColor;
        _face = plus;
    }
    _face.frame = self.bounds;
    [self addSubview:_face];
    return self;
}

- (void)showName:(NSString *)name width:(CGFloat)width height:(CGFloat)height {
    _nameHeight = height;
    CGFloat size = self.bounds.size.width;
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake((size - width) / 2, size + 4, width, height - 4)];
    label.text = name;
    label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    label.textColor = [UIColor whiteColor];
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.shadowColor = [UIColor blackColor].CGColor;
    label.layer.shadowOpacity = 0.4;
    label.layer.shadowRadius = 2;
    label.layer.shadowOffset = CGSizeZero;
    [self addSubview:label];
}

// Red notification badge, like the ones on the Home Screen.
- (void)showBadge:(NSString *)text {
    if (!text) return;
    UILabel *badge = [[UILabel alloc] init];
    badge.text = text;
    badge.font = [UIFont systemFontOfSize:15];
    badge.textColor = [UIColor whiteColor];
    badge.textAlignment = NSTextAlignmentCenter;
    badge.backgroundColor = [UIColor systemRedColor];

    CGFloat size = self.bounds.size.width, height = 24;
    CGFloat width = MIN(MAX(ceil(badge.intrinsicContentSize.width) + 14, height), size);
    badge.frame = CGRectMake(size + 9 - width, -9, width, height);
    badge.layer.cornerRadius = height / 2;
    badge.layer.masksToBounds = YES;
    [self addSubview:badge];
}

- (void)showRemoveButton {
    UIImageView *minus = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"minus.circle.fill"]];
    minus.frame = CGRectMake(-7, -7, 24, 24);
    minus.tintColor = [UIColor systemRedColor];
    minus.backgroundColor = [UIColor whiteColor];
    minus.layer.cornerRadius = 12;
    [self addSubview:minus];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    _face.alpha = highlighted ? 0.6 : 1;
}

// The name counts as part of the button, and so does a little space around it.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGRect area = self.bounds;
    area.size.height += _nameHeight;
    return CGRectContainsPoint(CGRectInset(area, -8, -8), point);
}

@end

#pragma mark - Overlay

@implementation SMTStackOverlay {
    __weak SBIconView *_iconView;
    NSString *_bundleID;
    BOOL _editing;
    BOOL _closing;

    SBIconImageInfo _imageInfo;
    CGFloat _iconSize;
    CGFloat _nameHeight;
    UIEdgeInsets _safeInsets;
    CGPoint _home;   // centre of the real icon on the Home Screen
    CGPoint _anchor; // centre of the parent icon while the stack is open

    UIVisualEffectView *_blurView; // nil when blurring is off
    UIView *_dimView;
    SMTSlotView *_parentView;
    NSMutableArray<SMTSlotView *> *_slots;
}

+ (void)presentForIconView:(SBIconView *)iconView bundleID:(NSString *)bundleID editing:(BOOL)editing {
    UIWindow *window = iconView.window;
    if (gCurrentOverlay || !window || !bundleID) return;

    SMTStackOverlay *overlay = [[self alloc] initWithIconView:iconView bundleID:bundleID editing:editing];
    gCurrentOverlay = overlay;
    [window addSubview:overlay];
    [overlay animateIn];
}

+ (BOOL)dismissCurrentAnimated:(BOOL)animated {
    SMTStackOverlay *overlay = gCurrentOverlay;
    if (!overlay) return NO;
    [overlay closeAnimated:animated];
    return YES;
}

- (instancetype)initWithIconView:(SBIconView *)iconView bundleID:(NSString *)bundleID editing:(BOOL)editing {
    UIWindow *window = iconView.window;
    if (!(self = [super initWithFrame:window.bounds])) return nil;

    SMTStore *store = [SMTStore shared];
    _iconView = iconView;
    _bundleID = [bundleID copy];
    _editing = editing;
    _safeInsets = window.safeAreaInsets;
    _nameHeight = store.showLabels ? 20 : 0;
    _slots = [NSMutableArray array];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addTarget:self action:@selector(backgroundTapped) forControlEvents:UIControlEventTouchUpInside];

    CGRect iconFrame = [iconView convertRect:SMTIconImageFrame(iconView) toView:window];
    _home = CGPointMake(CGRectGetMidX(iconFrame), CGRectGetMidY(iconFrame));
    _iconSize = iconFrame.size.width;
    _imageInfo = SMTIconImageInfo(iconView);

    // Nothing to show means every app in the stack was uninstalled. Let the user clear them out.
    if (!_editing && ![self visibleDirections].count) _editing = YES;

    if (store.blurBackground && !UIAccessibilityIsReduceTransparencyEnabled()) {
        _blurView = [[UIVisualEffectView alloc] initWithEffect:nil];
        [self addBackdrop:_blurView];
    }
    _dimView = [[UIView alloc] init];
    _dimView.backgroundColor = [UIColor blackColor];
    _dimView.alpha = 0;
    [self addBackdrop:_dimView];

    _parentView = [self slotForBundleID:bundleID];
    _parentView.center = _home;
    [_parentView addTarget:self action:@selector(parentTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_parentView];

    [self rebuildSlots];
    return self;
}

- (void)addBackdrop:(UIView *)view {
    view.frame = self.bounds;
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    view.userInteractionEnabled = NO; // so that taps reach the overlay itself
    [self addSubview:view];
}

#pragma mark Layout

- (CGFloat)horizontalStep { return _iconSize + MAX(18, _iconSize * 0.4); }
- (CGFloat)verticalStep { return _iconSize + _nameHeight + MAX(14, _iconSize * 0.3); }

- (NSArray<NSString *> *)visibleDirections {
    if (_editing) return SMTAllDirections();
    NSMutableArray<NSString *> *directions = [NSMutableArray array];
    for (NSString *direction in SMTAllDirections()) {
        NSString *child = [[SMTStore shared] childForParent:_bundleID direction:direction];
        if (child && SMTAppIsInstalled(child)) [directions addObject:direction];
    }
    return directions;
}

// Slide the parent inward when it sits near an edge, so every slot stays on screen.
- (CGPoint)anchorForDirections:(NSArray<NSString *> *)directions {
    CGFloat left = 0, right = 0, up = 0, down = 0; // how many steps the stack reaches each way
    for (NSString *direction in directions) {
        CGPoint steps = SMTStepsForDirection(direction);
        left = MAX(left, -steps.x);
        right = MAX(right, steps.x);
        up = MAX(up, -steps.y);
        down = MAX(down, steps.y);
    }

    CGRect area = UIEdgeInsetsInsetRect(self.bounds, _safeInsets);
    CGFloat inset = 10 + _iconSize / 2;
    CGFloat minX = CGRectGetMinX(area) + inset + left * [self horizontalStep];
    CGFloat maxX = CGRectGetMaxX(area) - inset - right * [self horizontalStep];
    CGFloat minY = CGRectGetMinY(area) + inset + up * [self verticalStep];
    CGFloat maxY = CGRectGetMaxY(area) - inset - down * [self verticalStep] - _nameHeight;
    return CGPointMake(MIN(MAX(_home.x, minX), maxX), MIN(MAX(_home.y, minY), maxY));
}

- (SMTSlotView *)slotForBundleID:(NSString *)bundleID {
    UIImage *image = bundleID ? SMTHomeIconImage(bundleID, _imageInfo) : nil;
    SMTSlotView *slot = [[SMTSlotView alloc] initWithBundleID:bundleID image:image size:_iconSize];
    if (bundleID && !_editing && [SMTStore shared].showBadges) [slot showBadge:SMTBadgeText(bundleID)];
    return slot;
}

- (void)rebuildSlots {
    for (SMTSlotView *slot in _slots) [slot removeFromSuperview];
    [_slots removeAllObjects];

    NSArray<NSString *> *directions = [self visibleDirections];
    _anchor = [self anchorForDirections:directions];

    for (NSString *direction in directions) {
        NSString *child = [[SMTStore shared] childForParent:_bundleID direction:direction];
        SMTSlotView *slot = [self slotForBundleID:child];
        slot.direction = direction;
        if (_editing && child) [slot showRemoveButton];
        if (_nameHeight > 0) {
            [slot showName:child ? SMTDisplayName(child) : @"Add" width:[self horizontalStep] - 4 height:_nameHeight];
        }

        CGPoint steps = SMTStepsForDirection(direction);
        slot.openCenter = CGPointMake(_anchor.x + steps.x * [self horizontalStep], _anchor.y + steps.y * [self verticalStep]);
        [slot addTarget:self action:@selector(slotTapped:) forControlEvents:UIControlEventTouchUpInside];

        // Slots live under the parent so they appear to slide out from beneath it.
        [self insertSubview:slot belowSubview:_parentView];
        [_slots addObject:slot];
    }
}

#pragma mark Animation

- (void)showBackdrop {
    _blurView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    // The blur darkens the Home Screen by itself, so it only needs half the fade on top.
    _dimView.alpha = [SMTStore shared].fadeAmount * (_blurView ? 0.5 : 1);
}

- (void)hideBackdrop {
    _blurView.effect = nil;
    _dimView.alpha = 0;
}

// Hides a slot behind the parent icon's place on the Home Screen.
- (void)tuckAwaySlot:(SMTSlotView *)slot {
    slot.center = _home;
    slot.alpha = 0;
    slot.transform = CGAffineTransformMakeScale(0.3, 0.3);
}

- (void)springAfterDelay:(NSTimeInterval)delay animations:(void (^)(void))animations {
    SMTStore *store = [SMTStore shared];
    [UIView animateWithDuration:store.moveDuration
                          delay:delay
         usingSpringWithDamping:store.springDamping
          initialSpringVelocity:store.springVelocity
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:animations
                     completion:nil];
}

- (void)animateIn {
    SMTStore *store = [SMTStore shared];
    if (store.haptics) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    _iconView.alpha = 0; // _parentView stands in for it

    if (UIAccessibilityIsReduceMotionEnabled()) {
        _parentView.center = _anchor;
        for (SMTSlotView *slot in _slots) {
            slot.center = slot.openCenter;
            slot.alpha = 0;
        }
        [UIView animateWithDuration:store.fadeDuration delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            [self showBackdrop];
            for (SMTSlotView *slot in self->_slots) slot.alpha = 1;
        } completion:nil];
        return;
    }

    for (SMTSlotView *slot in _slots) [self tuckAwaySlot:slot];
    [UIView animateWithDuration:store.fadeDuration animations:^{
        [self showBackdrop];
    }];
    [self springAfterDelay:0 animations:^{
        self->_parentView.center = self->_anchor;
    }];

    NSTimeInterval stagger = store.staggered ? store.moveDuration * 0.08 : 0;
    [_slots enumerateObjectsUsingBlock:^(SMTSlotView *slot, NSUInteger index, BOOL *stop) {
        [self springAfterDelay:index * stagger animations:^{
            slot.center = slot.openCenter;
            slot.alpha = 1;
            slot.transform = CGAffineTransformIdentity;
        }];
    }];
}

// Returns NO if the overlay is closing already.
- (BOOL)beginClosing {
    if (_closing) return NO;
    _closing = YES;
    self.userInteractionEnabled = NO;
    if (gCurrentOverlay == self) gCurrentOverlay = nil;
    return YES;
}

- (void)finishClosing {
    _iconView.alpha = 1;
    [self removeFromSuperview];
}

- (void)closeAnimated:(BOOL)animated {
    if (![self beginClosing]) return;
    if (!animated) {
        [self finishClosing];
        return;
    }

    SMTStore *store = [SMTStore shared];
    BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
    SMTFreeze(_parentView);
    for (SMTSlotView *slot in _slots) SMTFreeze(slot);

    [UIView animateWithDuration:store.fadeDuration animations:^{
        [self hideBackdrop];
    }];
    [UIView animateWithDuration:reduceMotion ? store.fadeDuration : store.moveDuration * 0.7
                          delay:0
         usingSpringWithDamping:1
          initialSpringVelocity:0
                        options:0
                     animations:^{
        if (reduceMotion) {
            self->_iconView.alpha = 1;
            self->_parentView.alpha = 0;
            for (SMTSlotView *slot in self->_slots) slot.alpha = 0;
        } else {
            self->_parentView.center = self->_home;
            for (SMTSlotView *slot in self->_slots) [self tuckAwaySlot:slot];
        }
    } completion:^(BOOL finished) {
        [self finishClosing];
    }];
}

- (void)closeAndLaunch:(NSString *)bundleID {
    if (![self beginClosing]) return;

    // Bring the real icon back right away, because the app may zoom out of it.
    _iconView.alpha = 1;
    [UIView animateWithDuration:0.2 animations:^{
        [self hideBackdrop];
        self->_parentView.alpha = 0;
        for (SMTSlotView *slot in self->_slots) slot.alpha = 0;
    } completion:^(BOOL finished) {
        [self removeFromSuperview];
    }];

    // Get the fade on screen before launching, so that even a slow launch can't leave the stack stuck open.
    [CATransaction flush];
    SMTLaunchApp(bundleID);
}

// After an edit, swap the slots in place with a small pop on the changed one.
- (void)refreshSlotsHighlightingDirection:(NSString *)direction {
    if (_closing) return;
    [self rebuildSlots];
    _parentView.center = _anchor;

    for (SMTSlotView *slot in _slots) {
        slot.center = slot.openCenter;
        if (![slot.direction isEqualToString:direction] || UIAccessibilityIsReduceMotionEnabled()) continue;
        slot.transform = CGAffineTransformMakeScale(0.7, 0.7);
        [self springAfterDelay:0 animations:^{
            slot.transform = CGAffineTransformIdentity;
        }];
    }
}

#pragma mark Actions

- (void)backgroundTapped {
    [self closeAnimated:YES];
}

- (void)parentTapped {
    if (_editing) [self closeAnimated:YES];
    else [self closeAndLaunch:_bundleID];
}

- (void)slotTapped:(SMTSlotView *)slot {
    if (!_editing) {
        [self closeAndLaunch:slot.bundleID];
        return;
    }

    SMTStore *store = [SMTStore shared];
    NSString *direction = slot.direction;
    if (slot.bundleID) {
        [store setChild:nil forParent:_bundleID direction:direction];
        if (store.haptics) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
        [self refreshSlotsHighlightingDirection:direction];
        return;
    }

    NSMutableSet<NSString *> *excluded = [NSMutableSet setWithObject:_bundleID];
    [excluded addObjectsFromArray:[store childrenForParent:_bundleID]];

    NSString *parent = _bundleID;
    __weak SMTStackOverlay *weakSelf = self;
    [SMTAppPicker presentFromView:self excluding:excluded completion:^(NSString *picked) {
        if (!picked) return;
        [[SMTStore shared] setChild:picked forParent:parent direction:direction];
        [weakSelf refreshSlotsHighlightingDirection:direction];
    }];
}

@end
