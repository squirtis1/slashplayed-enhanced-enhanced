// A thumb resting here modifies a finger's or Pencil's click; it never presses a mouse button itself.
// Included by spevent.m on iPhone and iPad only. UIKit owns this touch separately from the game view,
// so moving the square cannot steer the camera or join a two-finger chord. Included first, so the
// helpers every on-screen control shares (the lock, the opacity, and SPMoveHold) live here.
#import <UIKit/UIKit.h>
#include <math.h>

// Settings > Controls > Lock Controls: R, the joystick, and the buttons still work but don't move, so a
// thumb that slides while holding one can't drag it off. Read at each touch, so it needs no relayout.
static NSString *const sp_controls_locked_key = @"sp_controls_locked";
static BOOL sp_controls_locked(void) { return [NSUserDefaults.standardUserDefaults boolForKey:sp_controls_locked_key]; }

// Settings > Controls > Opacity, 0.2 to 2 (1 when unset: the faint look the controls have always had).
// Below 1 the whole control fades (its view's alpha); above 1 its resting fill and outline darken, up to
// twice as strong, so the same slider reaches both "barely there" and "easy to see". A press always
// shows solid, whatever the setting. Each control repaints on its layout, which a defaults change starts.
static NSString *const sp_controls_opacity_key = @"sp_controls_opacity";
static CGFloat sp_controls_opacity(void) {
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:sp_controls_opacity_key];
    double o = [saved isKindOfClass:NSNumber.class] ? [saved doubleValue] : 1;
    return isfinite(o) ? MAX(0.2, MIN(2, o)) : 1;
}
// A resting colour's alpha, strengthened by an opacity above 1.
static CGFloat sp_rest_alpha(CGFloat base) { return MIN(1, base * MAX(1, sp_controls_opacity())); }
// The view's own alpha: faded at rest by an opacity below 1; whole while pressed; lifted while moving.
static CGFloat sp_control_alpha(BOOL pressed, BOOL moving) {
    return moving ? 0.6 : pressed ? 1 : MIN(1, sp_controls_opacity());
}

// A light tap of the Taptic Engine as a button goes down: R, the on-screen keys (spkeys.m), and the SPTouchBars
// addon's buttons in game (its presses reach sphover.m through the SPKeyboard addon's strip). The joystick
// gives none, and the wheel ticks per notch instead (spwheel.m). One generator, kept prepared, so the tap lands
// with the touch; an iPad without a Taptic Engine, or iOS with System Haptics off, makes it do nothing.
static void sp_press_haptic(void) {
    static UIImpactFeedbackGenerator *generator;
    if (!generator) generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [generator impactOccurred];
    [generator prepare];
}

// Every button moves the same way, as the joystick's ↔ handle always has: rest one finger on it, alone
// and still, for sp_move_hold seconds while its outline fills, then drag; lift to drop it there. Alone,
// so a thumb holding R or Shift while the other hand taps the game never unlocks it: any other touch on
// the screen, at the start or landing during the hold, cancels it. SPInputView's hitTest counts each
// touch that lands (sp_touch_landings), which is how a landing elsewhere is seen.
static const NSTimeInterval sp_move_hold = 2;
static NSUInteger sp_touch_landings;

@interface SPMoveHold : NSObject
@property(nonatomic, readonly) BOOL unlocked;
- (instancetype)initWithView:(UIView *)view;
- (void)layoutWithCornerRadius:(CGFloat)radius;
// Starts the countdown for this touch, or doesn't (locked, or another finger down); `fired` runs once
// the hold completes.
- (void)startWithTouch:(UITouch *)touch event:(UIEvent *)event fired:(void (^)(void))fired;
// A drift past 12 points before the unlock is a press that slid, not a hold: it cancels.
- (void)touchMoved;
- (void)cancel;
@end

@implementation SPMoveHold {
    __weak UIView *_view;
    __weak UITouch *_touch;
    CGPoint _start;
    NSUInteger _gen, _landings;
    CAShapeLayer *_progress;
}
- (instancetype)initWithView:(UIView *)view {
    if (!(self = [super init])) return nil;
    _view = view;
    _progress = [NSClassFromString(@"CAShapeLayer") layer];  // QuartzCore isn't linked, as spwindow.m
    _progress.fillColor = UIColor.clearColor.CGColor;
    _progress.strokeColor = [UIColor colorWithRed:0.78 green:0.73 blue:0.59 alpha:1].CGColor;
    _progress.lineWidth = 3;
    _progress.strokeEnd = 0;
    _progress.zPosition = 10;  // over the face and label
    [view.layer addSublayer:_progress];
    return self;
}
- (void)layoutWithCornerRadius:(CGFloat)radius {
    UIView *view = _view;
    Class tx = NSClassFromString(@"CATransaction");
    [tx begin]; [tx setDisableActions:YES];
    _progress.frame = view.bounds;
    _progress.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(view.bounds, 1.5, 1.5)
                                                cornerRadius:MAX(0, radius - 1.5)].CGPath;
    [tx commit];
}
- (void)startWithTouch:(UITouch *)touch event:(UIEvent *)event fired:(void (^)(void))fired {
    [self cancel];
    if (sp_controls_locked()) return;
    for (UITouch *other in event.allTouches)
        if (other != touch && other.phase != UITouchPhaseEnded && other.phase != UITouchPhaseCancelled) return;
    UIView *view = _view;
    _touch = touch;
    _start = [touch locationInView:view.superview];
    _landings = sp_touch_landings;
    NSUInteger gen = ++_gen;
    CABasicAnimation *countdown = [NSClassFromString(@"CABasicAnimation") animationWithKeyPath:@"strokeEnd"];
    countdown.fromValue = @0; countdown.toValue = @1;
    countdown.duration = sp_move_hold;
    Class tx = NSClassFromString(@"CATransaction");
    [tx begin]; [tx setDisableActions:YES];
    _progress.strokeEnd = 1;
    [tx commit];
    [_progress addAnimation:countdown forKey:@"sp.move-hold"];
    __weak SPMoveHold *weakSelf = self;
    void (^done)(void) = [fired copy];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(sp_move_hold * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SPMoveHold *self = weakSelf;
        if (!self || self->_gen != gen) return;
        UITouch *t = self->_touch;
        // A lift, a slide, another finger, a resize, or an app switch since the start: no unlock.
        if (!t || t.phase == UITouchPhaseEnded || t.phase == UITouchPhaseCancelled ||
            self->_landings != sp_touch_landings || sp_controls_locked()) { [self cancel]; return; }
        self->_unlocked = YES;
        done();
    });
}
- (void)touchMoved {
    UITouch *t = _touch;
    if (!t || _unlocked) return;
    CGPoint at = [t locationInView:_view.superview];
    if (hypot(at.x - _start.x, at.y - _start.y) > 12) [self cancel];
}
- (void)cancel {
    _gen++;
    _touch = nil;
    _unlocked = NO;
    [_progress removeAllAnimations];
    Class tx = NSClassFromString(@"CATransaction");
    [tx begin]; [tx setDisableActions:YES];
    _progress.strokeEnd = 0;
    [tx commit];
}
@end

static NSString *const sp_thumb_enabled_key = @"sp_thumb_enabled";
static NSString *const sp_thumb_position_key = @"sp_thumb_position";
// R shares the buttons' one size (Settings > Controls > Button Size) with the keyboard buttons.
static NSString *const sp_thumb_size_key = @"sp_keyboard_size";
// Keep the default and limits in step with spkeys.m and spsettings.swift.
// 44 is the slider's 58% (of 76, the original default), sized for a phone.
static const CGFloat sp_thumb_default_size = 44, sp_thumb_min_size = 22, sp_thumb_max_size = 152;

@interface SPThumbButton : UIControl
- (void)layoutInRect:(CGRect)rect;
- (BOOL)heldInEvent:(UIEvent *)event;
- (void)beginMove;  // the hold's unlock: the square follows the finger from here (tests call it at once)
- (void)cancelHold;
@end

@implementation SPThumbButton {
    UITouch *_thumbTouch;
    UILabel *_label;
    SPMoveHold *_hold;
    CGPoint _position, _fingerStart, _centerStart;
    CGRect _centers;
    BOOL _dragging;  // the hold unlocked it: the square follows the finger and modifies nothing
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.exclusiveTouch = NO;  // the other hand must still reach the game
    self.multipleTouchEnabled = NO;
    self.layer.cornerRadius = 8;
    self.layer.borderWidth = 1.5;
    self.layer.zPosition = 1200;  // above the game and hover targets, below the loading screen
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = @"Right-click modifier";
    self.accessibilityHint = @"Hold while tapping the game to right-click. Hold it alone for two seconds, then drag, to move it.";
    self.accessibilityIdentifier = @"sp.thumb-right-click";
    _label = [[UILabel alloc] initWithFrame:self.bounds];
    _label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _label.text = @"R";
    _label.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    _label.textAlignment = NSTextAlignmentCenter;
    _label.userInteractionEnabled = NO;
    [self addSubview:_label];
    _hold = [[SPMoveHold alloc] initWithView:self];
    [self setHighlighted:NO];
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    UIColor *gold = [UIColor colorWithRed:0.78 green:0.73 blue:0.59 alpha:1];
    self.backgroundColor = highlighted ? [gold colorWithAlphaComponent:0.95]
                                      : [UIColor colorWithWhite:0.06 alpha:sp_rest_alpha(0.16)];  // faint at rest; solid when held
    self.layer.borderColor = [gold colorWithAlphaComponent:highlighted ? 1 : sp_rest_alpha(0.35)].CGColor;
    _label.textColor = highlighted ? [UIColor colorWithWhite:0.06 alpha:1] : gold;
    self.alpha = sp_control_alpha(highlighted, _dragging);
    self.accessibilityValue = highlighted ? @"Held" : @"Released";
}

- (CGPoint)clampedCenter:(CGPoint)point {
    return CGPointMake(MAX(CGRectGetMinX(_centers), MIN(CGRectGetMaxX(_centers), point.x)),
                       MAX(CGRectGetMinY(_centers), MIN(CGRectGetMaxY(_centers), point.y)));
}

- (void)layoutInRect:(CGRect)rect {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    BOOL enabled = ![defaults objectForKey:sp_thumb_enabled_key] || [defaults boolForKey:sp_thumb_enabled_key];
    id savedSize = [defaults objectForKey:sp_thumb_size_key];
    double size = [savedSize isKindOfClass:NSNumber.class] ? [savedSize doubleValue] : sp_thumb_default_size;
    if (!isfinite(size)) size = sp_thumb_default_size;
    size = MAX(sp_thumb_min_size, MIN(sp_thumb_max_size, size));
    BOOL room = !CGRectIsNull(rect) && rect.size.width >= sp_thumb_min_size + 16 && rect.size.height >= sp_thumb_min_size + 16;
    // A narrow resized window may need a smaller target temporarily; retain the preferred size.
    if (room) size = MIN(size, MIN(rect.size.width, rect.size.height) - 16);
    CGRect centers = room ? CGRectInset(rect, size / 2 + 8, size / 2 + 8) : CGRectZero;
    if (!enabled || !room || !CGRectEqualToRect(centers, _centers)) [self cancelHold];
    self.hidden = !enabled || !room;
    if (self.hidden) return;
    _centers = centers;
    if (!_thumbTouch) {
        _position = CGPointMake(0, 0.82);
        id saved = [defaults objectForKey:sp_thumb_position_key];
        if ([saved isKindOfClass:NSArray.class] && [saved count] == 2 &&
            [saved[0] isKindOfClass:NSNumber.class] && [saved[1] isKindOfClass:NSNumber.class]) {
            double x = [saved[0] doubleValue], y = [saved[1] doubleValue];
            if (isfinite(x) && isfinite(y)) _position = CGPointMake(MAX(0, MIN(1, x)), MAX(0, MIN(1, y)));
        }
    }
    self.bounds = CGRectMake(0, 0, size, size);
    _label.font = [UIFont systemFontOfSize:round(size * 18 / 52) weight:UIFontWeightSemibold];
    self.layer.cornerRadius = MIN(16, size * 8 / 52);
    [_hold layoutWithCornerRadius:self.layer.cornerRadius];
    self.center = CGPointMake(centers.origin.x + centers.size.width * _position.x,
                             centers.origin.y + centers.size.height * _position.y);
    [self setHighlighted:self.highlighted];  // the opacity may have changed
}

static BOOL sp_thumb_touch_active(UITouch *touch) {
    return touch && touch.phase != UITouchPhaseEnded && touch.phase != UITouchPhaseCancelled;
}

- (BOOL)heldInEvent:(UIEvent *)event {
    // Unlocked for moving, it's being carried, not held: taps elsewhere click normally.
    if (self.hidden || !self.enabled || _dragging) return NO;
    // UIKit may deliver the game finger before the square's touchesBegan (or touchesEnded) in the
    // same event. Inspect the event too, so callback order cannot change which button the tap gets.
    if (sp_thumb_touch_active(_thumbTouch)) return YES;
    for (UITouch *touch in event.allTouches)
        if (touch.view == self && touch.type == UITouchTypeDirect && touch.phase == UITouchPhaseBegan) return YES;
    return NO;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_thumbTouch) return;
    for (UITouch *touch in touches) {
        if (touch.type != UITouchTypeDirect) continue;
        _thumbTouch = touch;
        _dragging = NO;
        [self setHighlighted:YES];
        sp_press_haptic();
        __weak SPThumbButton *weakSelf = self;
        [_hold startWithTouch:touch event:event fired:^{ [weakSelf beginMove]; }];
        break;
    }
}

- (void)beginMove {
    if (!_thumbTouch) return;
    _dragging = YES;
    _fingerStart = [_thumbTouch locationInView:self.superview];
    _centerStart = self.center;
    [self setHighlighted:self.highlighted];  // lifted
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_thumbTouch || ![touches containsObject:_thumbTouch]) return;
    if (!_dragging) { [_hold touchMoved]; return; }  // held in place: a resting thumb never relocates it
    CGPoint at = [_thumbTouch locationInView:self.superview];
    self.center = [self clampedCenter:CGPointMake(_centerStart.x + at.x - _fingerStart.x, _centerStart.y + at.y - _fingerStart.y)];
    _position = CGPointMake(_centers.size.width ? (self.center.x - _centers.origin.x) / _centers.size.width : 0,
                            _centers.size.height ? (self.center.y - _centers.origin.y) / _centers.size.height : 0);
}

- (void)cancelHold {
    if (_dragging) {
        // Fractions of the usable center range keep the square reachable after rotation or resizing.
        [NSUserDefaults.standardUserDefaults setObject:@[@(_position.x), @(_position.y)] forKey:sp_thumb_position_key];
    }
    [_hold cancel];
    _thumbTouch = nil;
    _dragging = NO;
    [self setHighlighted:NO];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if ([touches containsObject:_thumbTouch]) {
        [self touchesMoved:touches withEvent:event];
        [self cancelHold];
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if ([touches containsObject:_thumbTouch]) [self cancelHold];
}
@end
