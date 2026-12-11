#import "SMTLongSwipeRecognizer.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "SMTStore.h"

@implementation SMTLongSwipeRecognizer {
    CGPoint _start;
    NSTimeInterval _startTime;
    CGFloat _goal; // how far up the finger has to go
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    if ([event touchesForGestureRecognizer:self].count != 1) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }

    UITouch *touch = touches.anyObject;
    _start = [touch locationInView:nil];
    _startTime = touch.timestamp;
    // Icons near the top of the screen have less room above them.
    _goal = MIN([SMTStore shared].swipeDistance, MAX(70, _start.y * 0.7));
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
    [self follow:touches.anyObject];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    [self follow:touches.anyObject];
    if (self.state == UIGestureRecognizerStatePossible) self.state = UIGestureRecognizerStateFailed;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    if (self.state == UIGestureRecognizerStatePossible) self.state = UIGestureRecognizerStateFailed;
}

- (void)follow:(UITouch *)touch {
    if (self.state != UIGestureRecognizerStatePossible) return;

    CGPoint now = [touch locationInView:nil];
    CGFloat up = _start.y - now.y;
    CGFloat sideways = fabs(now.x - _start.x);
    NSTimeInterval elapsed = touch.timestamp - _startTime;

    // Thumbs swing in an arc, so a long swipe may drift further sideways than a short one.
    BOOL offCourse = up < -15 || sideways > 30 + MAX(up, 0) * 0.6;
    // A finger that takes its time is a long press or is dragging the icon.
    BOOL tooSlow = elapsed > 1.2 || (elapsed > 0.4 && up < 40);

    if (offCourse || tooSlow) self.state = UIGestureRecognizerStateFailed;
    else if (up >= _goal) self.state = UIGestureRecognizerStateRecognized;
}

@end
