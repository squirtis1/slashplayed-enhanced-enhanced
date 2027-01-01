// The on-screen keyboard (iPhone and iPad): the system keyboard, typing into the game as key presses, the
// way a hardware keyboard's do. #included at the end of the generated libspAppKit.m (gen_stubs.py
// EXTRA_INCLUDES), after spevent.m, whose event queue it posts to and whose input view hosts it, and
// sphover.m, which reads the SPKeyboard addon's strip.
//
// When it comes up: in game, when one of the game's text boxes gains focus (the SPKeyboard addon says
// which and where, addon/SPKeyboard; tapping chat's Say, or Return), and it closes when the box loses
// focus (Return sent the line, Escape), so letters never go to the game's key bindings unasked. The touch
// edit menu's Keyboard (spevent.m) brings it up for the focused box, presses Return to open chat when no
// box has focus, and on the login and character screens, where addons don't run, brings it up for the
// spot the menu was opened at; there only the bar's Done closes it. Done closes it anywhere. Until the game
// is first entered, a Keyboard button in the corner does what the menu's does there (an authenticator's code).
//
// The keyboard belongs to a hidden view of its own (SPKeyboardView), not the input view: a view that takes
// text and is first responder brings the keyboard up whenever there's no hardware keyboard, and the input
// view is first responder for the whole game. The hidden view is first responder only while the keyboard
// is up.
//
// It's a full UITextInput over a hidden buffer, not the bare UIKeyInput a key-per-letter keyboard needs:
// the keyboard's dictation key (the mic) is only offered to a full text input. The app never asks for the
// microphone itself (no NSMicrophoneUsageDescription, no SFSpeechRecognizer), so an audio-input request
// from the game still fails closed. The buffer holds what was typed since the keyboard came up, the last
// Return, or the last touch on the game; after each change the game gets Backspaces back to where the
// buffer and what it was sent first differ, then the new text as key presses. So whatever the keyboard
// does to the buffer (a key, autocorrect replacing a word, dictation revising a phrase, the space bar's
// trackpad moving the caret) ends with the game's box holding the same text, as long as its caret was at
// the end, which a touch keyboard can't move. Composing languages (Japanese, Chinese, Korean) keep their
// marked text in the buffer and reach the game when it's committed; drawing it as it's composed would
// need the game view's own setMarkedText:.
//
// On an iPhone the keyboard covers most of the game, so while it's up the game is magnified onto the box
// (or the menu's spot) and placed above the keyboard. The zoom is the input view's own transform, so UIKit
// maps touches through it: a touch lands where the game under it is drawn. An iPad's keyboard can float or
// split, so it gets no zoom.
//
// Nothing here logs what's typed or dictated, or how much: chat, the authenticator code, and a password
// can all go through it. The key presses go to the queue unlogged (sp_post_quiet), and the log says only
// that the keyboard came up or closed, where the focused box is and the zoom went, and that dictation
// started or ended. The buffer is emptied at every Return, at Done, and when the game is touched.

#if !TARGET_OS_VISION
static void sp_keyboard_say(NSString *s) {
    static int logged;
    if (logged++ >= 200) return;
    os_log(OS_LOG_DEFAULT, "[sp:AppKit] keyboard: %{public}s", s.UTF8String);
    fprintf(stderr, "[sp:AppKit] keyboard: %s\n", s.UTF8String);
}

// ---- typing: characters to key presses
//
// A US key for each ASCII character it types, as the game's bindings know them; the character itself
// rides in the event, so the game's text is what was typed whatever key it names. No Shift goes with a
// capital or a symbol: the game's text comes from the characters, and a capital the keyboard made on its
// own (the start of a sentence) shouldn't turn a binding into its Shift one.
static const char sp_kb_plain[] = "`1234567890-=qwertyuiop[]\\asdfghjkl;'zxcvbnm,./ ";
static const char sp_kb_shifted[] = "~!@#$%^&*()_+QWERTYUIOP{}|ASDFGHJKL:\"ZXCVBNM<>? ";
static const uint8_t sp_kb_codes[] = {
    0x32, 0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19, 0x1D, 0x1B, 0x18,  // ` 1-0 - =
    0x0C, 0x0D, 0x0E, 0x0F, 0x11, 0x10, 0x20, 0x22, 0x1F, 0x23, 0x21, 0x1E, 0x2A,  // q-p [ ] backslash
    0x00, 0x01, 0x02, 0x03, 0x05, 0x04, 0x26, 0x28, 0x25, 0x29, 0x27,              // a-l ; '
    0x06, 0x07, 0x08, 0x09, 0x0B, 0x2D, 0x2E, 0x2B, 0x2F, 0x2C, 0x31,              // z-m , . / space
};
_Static_assert(sizeof sp_kb_plain - 1 == sizeof sp_kb_codes && sizeof sp_kb_shifted - 1 == sizeof sp_kb_codes,
               "one key code per character");

// A character no US key types (é, an emoji, a CJK one) goes on a key code no Mac keyboard has, so it can't
// press a binding: the game takes its text from the characters, as it does a French keyboard's é.
static const unsigned short sp_kb_no_key = 0x6C;

static unsigned short sp_kb_code(NSString *ch) {
    if (ch.length != 1) return sp_kb_no_key;
    unichar c = [ch characterAtIndex:0];
    if (c == 0 || c > 0x7E) return sp_kb_no_key;
    const char *p = strchr(sp_kb_plain, c), *q = strchr(sp_kb_shifted, c);
    return p ? sp_kb_codes[p - sp_kb_plain] : q ? sp_kb_codes[q - sp_kb_shifted] : sp_kb_no_key;
}

// The presses go out one at a time, each key up 30 ms after its down and the next key's down with it, as
// a fast typist's would: a down and its up in the same pump could reach a game that reads key state once
// a frame as nothing (sptouchpad.m), and keys that overlap could read as a key held. A dictated phrase is
// typed at about 33 characters a second.
//
// So the game lags what's typed, and a lot when dictation types a phrase and then revises it. The presses
// the buffer's text made (sp_sync's) can be taken back until they go out: the next sync drops them and
// works from sp_kb_sent, what the game holds once what's already gone out lands, rather than typing
// letters only to delete them. A press of the keyboard's own (Return, a Backspace into the game's text
// before the buffer) can't be: it, and every press before it, will go out.
static NSMutableArray<SPEvent *> *sp_kb_pending;  // key downs waiting
static NSUInteger sp_kb_revocable;                // how many at the end of sp_kb_pending are sp_sync's
static NSString *sp_kb_sent = @"";                // the buffer's text as the game holds it once the rest of
                                                  // sp_kb_pending (not sp_kb_revocable's) goes out
static SPEvent *sp_kb_down;                       // the key down now; its up is the next tick's
static void sp_kb_button_update(void);            // the Keyboard button (below): shown or not

// s after a press of sp_sync's: Backspace takes off the last Unicode scalar, as the game's box deletes.
static NSString *sp_kb_after(NSString *s, SPEvent *e) {
    if (e->keyCode != 0x33) return [s stringByAppendingString:e->characters];
    NSUInteger n = s.length;
    if (!n) return s;
    BOOL pair = n >= 2 && CFStringIsSurrogateLowCharacter([s characterAtIndex:n - 1]) &&
                CFStringIsSurrogateHighCharacter([s characterAtIndex:n - 2]);
    return [s substringToIndex:n - (pair ? 2 : 1)];
}

// The presses still waiting can't be taken back: they'll go out, and sp_kb_sent is what they leave.
static void sp_kb_keep(void) {
    for (NSUInteger i = sp_kb_pending.count - sp_kb_revocable; i < sp_kb_pending.count; i++)
        sp_kb_sent = sp_kb_after(sp_kb_sent, sp_kb_pending[i]);
    sp_kb_revocable = 0;
}

static void sp_kb_tick(void) {
    if (sp_kb_down) {
        SPEvent *up = sp_event(SPKeyUp);
        up->keyCode = sp_kb_down->keyCode;
        up->characters = sp_kb_down->characters;
        up->charactersIgnoringModifiers = sp_kb_down->charactersIgnoringModifiers;
        up->modifierFlags |= sp_kb_down->modifierFlags & SPFunction;
        sp_post_quiet(up);
        sp_kb_down = nil;
    }
    if (!sp_kb_pending.count) return;
    SPEvent *down = sp_kb_pending.firstObject;
    if (sp_kb_revocable == sp_kb_pending.count) {  // one of sp_sync's, going out for good
        sp_kb_sent = sp_kb_after(sp_kb_sent, down);
        sp_kb_revocable--;
    }
    [sp_kb_pending removeObjectAtIndex:0];
    down->timestamp = NSProcessInfo.processInfo.systemUptime;
    down->location = sp_mouse;
    sp_post_quiet(down);
    sp_kb_down = down;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ sp_kb_tick(); });
}

// synced: one of sp_sync's, which the next sync can take back.
static void sp_kb_press(unsigned short mac, NSString *chars, BOOL synced) {
    SPEvent *e = sp_event(SPKeyDown);
    e->modifierFlags &= ~(NSUInteger)(SPShift | SPControl | SPOption | SPCommand);
    e->keyCode = mac;
    e->characters = e->charactersIgnoringModifiers = chars;
    if (sp_function_char(mac) >= 0xF700) e->modifierFlags |= SPFunction;
    if (!sp_kb_pending) sp_kb_pending = [NSMutableArray array];
    if (synced) sp_kb_revocable++;
    else sp_kb_keep();
    [sp_kb_pending addObject:e];
    if (!sp_kb_down) sp_kb_tick();
}

static void sp_kb_backspace(BOOL synced) {
    unichar c = 0x7F;
    sp_kb_press(0x33, [NSString stringWithCharacters:&c length:1], synced);
}

static void sp_kb_return(void) {
    sp_kb_press(0x24, @"\r", NO);
}

// One press per character as the reader sees it (an emoji with its skin tone is one).
static void sp_kb_type(NSString *s) {
    [s enumerateSubstringsInRange:NSMakeRange(0, s.length) options:NSStringEnumerationByComposedCharacterSequences
                       usingBlock:^(NSString *ch, NSRange r, NSRange er, BOOL *stop) {
        sp_kb_press(sp_kb_code(ch), ch, YES);
    }];
}

// sp_sync's presses not yet gone out, dropped: sp_kb_sent is then what the game will hold.
static void sp_kb_take_back(void) {
    [sp_kb_pending removeObjectsInRange:NSMakeRange(sp_kb_pending.count - sp_kb_revocable, sp_kb_revocable)];
    sp_kb_revocable = 0;
}

// Backspaces for the end of what was sent: one per Unicode scalar, as the game's box deletes.
static NSUInteger sp_kb_scalars(NSString *s) {
    return [s lengthOfBytesUsingEncoding:NSUTF32LittleEndianStringEncoding] / 4;
}

// ---- the iPhone's zoom

static SPInputView *sp_kb_host;
static CGRect sp_kb_target;        // what's typed in: the focused box, or (no size) the menu's point;
                                   // UIKit, in the host (untransformed)
static CGRect sp_kb_frame;         // the keyboard's last frame, in the host's window; empty when hidden
static BOOL sp_kb_rotating;
// The focused box is chat's (the SPKeyboard addon says so, or the Chat key opened it with no addon strip to
// say): the bar shows chat's quick buttons, and on an iPhone the game slides up to the box at its own size
// rather than magnified. Chat's box sits at the bottom, so the zoom put it, a line of text, across the
// whole space above the keyboard: players found that worse than reading chat at its usual size.
static BOOL sp_kb_chat;
static BOOL sp_kb_focus_known;            // the SPKeyboard strip is showing: in game, with the UI on
static CGRect sp_kb_focus = {{INFINITY, INFINITY}, {0, 0}};  // the focused box, UIKit; CGRectNull for none

static CGFloat sp_kb_zoom_scale(void) {
    static CGFloat s;
    if (!s) s = getenv("SP_KEYBOARD_ZOOM") ? atof(getenv("SP_KEYBOARD_ZOOM")) : 2;
    return s < 1 ? 1 : s;
}

static BOOL sp_kb_zooms(void) {
    return UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone && sp_kb_zoom_scale() > 1;
}

// Scale s about the target's center P, as much as SP_KEYBOARD_ZOOM (2) but no more than fits the box's
// width across, and 1 for chat's box (sp_kb_chat), which then only moves up. P lands across where it was if it can; down, a box's bottom lands just above the
// keyboard, so the chat lines over the box stay in view, and the menu's point 60% down the space above
// it. Each is clamped so the magnified game still fills the window from the left edge to the right and
// from the top to the keyboard: no edge of it shows (a box at the very bottom sits on the keyboard).
static CGAffineTransform sp_kb_zoom_transform(void) {
    UIView *v = sp_kb_host;
    CGSize b = v.bounds.size;
    CGFloat above = CGRectIsEmpty(sp_kb_frame) ? b.height : MIN(b.height, CGRectGetMinY(sp_kb_frame));
    if (!sp_kb_zooms() || above >= b.height || above <= 0 || b.width <= 0) return CGAffineTransformIdentity;
    CGRect r = sp_kb_target;
    CGFloat s = MAX(1, MIN(sp_kb_chat ? 1 : sp_kb_zoom_scale(), b.width * 0.95 / MAX(r.size.width, 1)));
    CGFloat px = CGRectGetMidX(r), py = CGRectGetMidY(r);
    CGFloat want_y = r.size.height ? above - 6 - s * r.size.height / 2 : above * 0.6;
    CGFloat to_x = MAX(b.width - s * (b.width - px), MIN(s * px, b.width / 2));
    CGFloat to_y = MAX(above - s * (b.height - py), MIN(s * py, want_y));
    // A view's transform is about its center.
    CGFloat cx = b.width / 2, cy = b.height / 2;
    return CGAffineTransformMake(s, 0, 0, s, to_x - cx - s * (px - cx), to_y - cy - s * (py - cy));
}

static void sp_kb_apply_zoom(NSDictionary *info) {
    if (!sp_kb_host || sp_kb_rotating) return;
    CGAffineTransform t = sp_kb_zoom_transform();
    if (CGAffineTransformEqualToTransform(t, sp_kb_host.transform)) return;
    if (!CGAffineTransformIsIdentity(t))
        sp_keyboard_say([NSString stringWithFormat:@"zoomed %.2gx onto %.0f,%.0f %.0fx%.0f, the keyboard's top at %.0f", t.a,
                         sp_kb_target.origin.x, sp_kb_target.origin.y, sp_kb_target.size.width,
                         sp_kb_target.size.height, CGRectGetMinY(sp_kb_frame)]);
    NSTimeInterval duration = [info[UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    UIViewAnimationOptions curve = [info[UIKeyboardAnimationCurveUserInfoKey] unsignedIntegerValue] << 16;
    [UIView animateWithDuration:duration delay:0
                        options:curve | UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ sp_kb_host.transform = t; } completion:nil];
}

// The window sets its root view's frame as it turns, which a transform would throw off: the zoom comes off
// for the turn and goes back on after (SPRootViewController).
static void sp_keyboard_rotation(BOOL starting) {
    if (!sp_kb_host) return;
    sp_kb_rotating = starting;
    if (starting) sp_kb_host.transform = CGAffineTransformIdentity;
    else sp_kb_apply_zoom(nil);
}

// ---- the hidden text input

@interface SPTextPosition : UITextPosition
@property (nonatomic) NSUInteger offset;
@property (nonatomic) BOOL start;  // beginningOfDocument's: see comparePosition:
@end
@implementation SPTextPosition
@end

@interface SPTextRange : UITextRange
@property (nonatomic) NSRange range;
@end
@implementation SPTextRange
- (UITextPosition *)start {
    SPTextPosition *p = [[SPTextPosition alloc] init];
    p.offset = self.range.location;
    return p;
}
- (UITextPosition *)end {
    SPTextPosition *p = [[SPTextPosition alloc] init];
    p.offset = NSMaxRange(self.range);
    return p;
}
- (BOOL)isEmpty {
    return self.range.length == 0;
}
@end

static SPTextRange *sp_kb_range(NSRange r) {
    SPTextRange *t = [[SPTextRange alloc] init];
    t.range = r;
    return t;
}

@interface SPKeyboardView : UIView <UITextInput>
@end

static SPKeyboardView *sp_kb_view;

// Chat's quick buttons flow into rows, never a line that scrolls. A sideways scroll in the bar froze the
// game's touches on an iPhone (a player's report, as the old Chat bar's swiped line did before its chips
// wrapped into rows), while taps never have: a scroll's pan, bounce, and deceleration are frame-paced
// animations, like the Liquid Glass press below, and under the shared main thread (spuikit.m) that path can
// hold every touch after it. Two places use them: the bar over the keys, with the favorites (channels and a
// few picks) in at most two rows and More last, which swaps the letters for every preset (the grid, an
// input view of our own, with ABC to swap back and Send). Plain C, so the test can check the arithmetic.
typedef struct { CGFloat x; int row; } SPChipSpot;
static const CGFloat sp_chip_h = 30, sp_chip_gap = 6, sp_chip_pad = 7;
// Places n chips of widths w (each already at most width) left to right, wrapping at width. With more_w > 0,
// only max_rows rows are used and a More key of that width goes after the last chip shown (dropping chips
// until it fits); *more is where it goes (row -1 with no More). Returns how many of the first chips show;
// *rows, the rows used.
static int sp_chip_flow(const CGFloat *w, int n, CGFloat more_w, CGFloat width, int max_rows, SPChipSpot *spots,
                        SPChipSpot *more, int *rows) {
    CGFloat x = 0; int row = 0;
    for (int i = 0; i < n; i++) {
        if (x > 0 && x + w[i] > width) { x = 0; row++; }
        spots[i] = (SPChipSpot){x, row};
        x += w[i] + sp_chip_gap;
    }
    if (more_w <= 0) { *more = (SPChipSpot){0, -1}; *rows = n ? row + 1 : 0; return n; }
    int k = 0;
    while (k < n && spots[k].row < max_rows) k++;
    for (;; k--) {
        SPChipSpot m = {0, 0};
        if (k > 0) {
            m = (SPChipSpot){spots[k - 1].x + w[k - 1] + sp_chip_gap, spots[k - 1].row};
            if (m.x + more_w > width) m = (SPChipSpot){0, m.row + 1};
        }
        if (k == 0 || m.row < max_rows) { *more = m; *rows = m.row + 1; return k; }
    }
}
static CGFloat sp_chip_bar_height(int rows) {
    return MAX(44, rows ? sp_chip_pad * 2 + rows * sp_chip_h + (rows - 1) * sp_chip_gap : 0);
}

// The channels the favorites row shows: the everyday ones, so the picks after them still fit two rows on a
// phone in landscape. Instance, Yell, Officer, Raid warning, and General are in the grid.
static NSArray<NSArray<NSString *> *> *sp_chat_favorite_channels(void) {
    NSSet *everyday = [NSSet setWithArray:@[@"/s", @"/p", @"/g", @"/raid", @"/w", @"/r", @"/2"]];
    NSMutableArray *list = [NSMutableArray array];
    for (NSArray<NSString *> *c in sp_chat_channels()) if ([everyday containsObject:c[0]]) [list addObject:c];
    return list;
}
// What the favorites row shows, past the channels: the player's own picks, short and quick to reach.
static NSArray<NSString *> *sp_chat_favorites(void) {
    return @[@"/sit", @"/sleep", @"ty", @"gg", @"lol", @"gei", @"peace", @"<3"];
}
// Chat opens on every preset (the grid) rather than the letters (Settings > Controls > Chat).
static NSString *const sp_chat_opens_quick_key = @"sp_chat_opens_quick";

// The bar over the keyboard, as tall as chat's rows need: UIKit sizes an input accessory view with a flexible
// height from its intrinsic size, and moves the keyboard (and its frame notification) when that changes.
@interface SPKeyboardBar : UIView
@property (nonatomic) CGFloat height;
@end
@implementation SPKeyboardBar
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, self.height); }
- (void)setHeight:(CGFloat)height {
    if (height == _height) return;
    _height = height;
    [self invalidateIntrinsicContentSize];
}
@end

// The grid of every preset, in place of the letters: an input view that sizes itself to its rows.
@interface SPChatGrid : UIInputView
@property (nonatomic) CGFloat height;
@property (nonatomic, copy) void (^flow)(SPChatGrid *grid);
@end
@implementation SPChatGrid
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, self.height + self.safeAreaInsets.bottom); }
- (void)setHeight:(CGFloat)height {
    if (height == _height) return;
    _height = height;
    [self invalidateIntrinsicContentSize];
}
- (void)safeAreaInsetsDidChange { [super safeAreaInsetsDidChange]; [self invalidateIntrinsicContentSize]; }
- (void)layoutSubviews { [super layoutSubviews]; if (self.flow) self.flow(self); }
@end

// The chips' own view: it flows them whenever it's laid out, at the width it has then.
@interface SPChipRows : UIView
@property (nonatomic, copy) void (^flow)(SPChipRows *rows);
@end
@implementation SPChipRows
- (void)layoutSubviews { [super layoutSubviews]; if (self.flow) self.flow(self); }
@end

@implementation SPKeyboardView {
    NSMutableString *_text;  // the buffer
    NSRange _sel;
    NSRange _marked;         // location NSNotFound when there's none
    BOOL _syncQueued;        // a sp_sync is coming this run-loop turn
    SPKeyboardBar *_bar;
    SPChipRows *_chips;      // chat's quick buttons, in the bar
    NSMutableArray<UIButton *> *_chipButtons;
    UIButton *_more;         // swaps the letters for the grid
    SPChatGrid *_grid;       // every preset, in place of the letters
    NSMutableArray<UIButton *> *_gridButtons;
    UIButton *_abc, *_send;  // the grid's own keys
    BOOL _gridShown;
    UITextInputStringTokenizer *_tokenizer;
}
@synthesize inputDelegate, markedTextStyle;

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _text = [NSMutableString string];
    _marked = NSMakeRange(NSNotFound, 0);
    [self sp_make_bar];
    [NSNotificationCenter.defaultCenter addObserverForName:UITextInputCurrentInputModeDidChangeNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        if (!self.isFirstResponder) return;
        static BOOL dictating;
        BOOL now = [self.textInputMode.primaryLanguage isEqualToString:@"dictation"];
        if (now != dictating) sp_keyboard_say(now ? @"dictation started" : @"dictation ended");
        dictating = now;
    }];
    return self;
}

// Touches pass through to the game: this view is only a first responder.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return NO;
}

- (BOOL)canBecomeFirstResponder {
    return YES;
}

// No three-finger editing gestures here either: a three-finger press is the middle button.
- (UIEditingInteractionConfiguration)editingInteractionConfiguration {
    return UIEditingInteractionConfigurationNone;
}

- (UIView *)inputAccessoryView {
    return _bar;
}

// The grid in place of the letters while it's shown; nil is the system keyboard.
- (UIView *)inputView {
    return _gridShown ? _grid : nil;
}

// The bar over the keyboard: Paste and Clear at the left, Done, the one way to close it, at the right, and
// between them, for chat's box, chat's quick buttons in rows (sp_chip_flow; the entries are spchat.m's). Plain
// buttons on a plain view, not a toolbar's: pressing a Liquid Glass bar button (its flex interaction)
// switches UIKit's touch delivery to the frame-paced update cycle (UpdateCycle's driver, the scheduler's
// "waiting main inputs" step), and under the shared main thread (spuikit.m) that step waits out a backup
// timer, ~20 s on iOS 27.2.1, before it dispatches anything: the press's lift and every touch after it,
// app-wide. A plain UIButton's touches take the ordinary path (iPhone 16 Pro: each Done in under 30 ms).
// The favorites in two rows at most, with More for the rest: in landscape on a phone the keyboard already takes
// over half the screen, and every preset at once would take most of what's left, the chat box included.
static UIButton *sp_kb_bar_button(NSString *title, UIColor *tint, UIFont *font, id target, SEL action) {
    UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
    c.title = title;
    c.baseForegroundColor = tint;
    c.contentInsets = NSDirectionalEdgeInsetsMake(4, 10, 4, 10);
    c.titleLineBreakMode = NSLineBreakByTruncatingTail;
    c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
        NSMutableDictionary *m = [a mutableCopy];
        m[NSFontAttributeName] = font;
        return m;
    };
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:nil];
    [b addTarget:target action:action forControlEvents:UIControlEventPrimaryActionTriggered];
    return b;
}

- (void)sp_make_bar {
    _bar = [[SPKeyboardBar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    _bar.height = 44;
    _bar.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    _bar.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _bar.backgroundColor = UIColor.secondarySystemBackgroundColor;
    UIFont *bold = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    UIColor *gold = [UIColor colorWithRed:0.78 green:0.73 blue:0.59 alpha:1];
    UIButton *paste = sp_kb_bar_button(@"Paste", gold, bold, self, @selector(sp_paste));
    UIButton *clear = sp_kb_bar_button(@"Clear", gold, bold, self, @selector(sp_clear));
    UIButton *done = sp_kb_bar_button(@"Done", nil, bold, self, @selector(sp_done));
    paste.accessibilityIdentifier = @"sp.kb-paste";
    clear.accessibilityIdentifier = @"sp.kb-clear";
    done.accessibilityIdentifier = @"sp.kb-done";
    _chips = [[SPChipRows alloc] init];
    _chips.hidden = YES;
    _chipButtons = [NSMutableArray array];
    __weak SPKeyboardView *weakSelf = self;
    _chips.flow = ^(SPChipRows *rows) { [weakSelf sp_flow_chips]; };
    _chips.accessibilityIdentifier = @"sp.chat-quick";
    for (UIView *v in @[paste, clear, _chips, done]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [_bar addSubview:v];
    }
    [paste setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [clear setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [done setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UILayoutGuide *m = _bar.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [paste.leadingAnchor constraintEqualToAnchor:m.leadingAnchor constant:-10],
        [clear.leadingAnchor constraintEqualToAnchor:paste.trailingAnchor],
        [_chips.leadingAnchor constraintEqualToAnchor:clear.trailingAnchor constant:4],
        [_chips.trailingAnchor constraintEqualToAnchor:done.leadingAnchor constant:-4],
        [done.trailingAnchor constraintEqualToAnchor:m.trailingAnchor constant:10],
        [_chips.topAnchor constraintEqualToAnchor:_bar.topAnchor],
        [_chips.bottomAnchor constraintEqualToAnchor:_bar.bottomAnchor],
        // On the first row's line, however many rows chat's buttons take.
        [paste.centerYAnchor constraintEqualToAnchor:_bar.topAnchor constant:22],
        [clear.centerYAnchor constraintEqualToAnchor:_bar.topAnchor constant:22],
        [done.centerYAnchor constraintEqualToAnchor:_bar.topAnchor constant:22],
    ]];
}

// A quick button: a chip with its action. Channels are titled short in the bar ("Party") and in full in the
// grid ("/p Party"); the identifier carries the entry itself, which the action sends whatever the title.
- (UIButton *)sp_chip:(NSString *)title identifier:(NSString *)identifier tint:(UIColor *)tint action:(SEL)action
               height:(CGFloat)height in:(UIView *)parent {
    UIFont *font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    UIButton *chip = sp_kb_bar_button(title, tint, font, self, action);
    chip.accessibilityIdentifier = identifier;
    chip.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    chip.layer.cornerRadius = 8;
    // A long saved entry is shown cut short (a tap still sends all of it).
    CGFloat w = MIN(MAX(ceil([title sizeWithAttributes:@{NSFontAttributeName: font}].width) + 22, 44), 240);
    chip.frame = CGRectMake(0, 0, w, height);
    [parent addSubview:chip];
    return chip;
}

// Chat's quick buttons shown, rebuilt each time so a saved entry added in Settings shows: the favorites over
// the letters, or the grid in their place if Settings says chat opens on it; or hidden, the bar one row again.
- (void)sp_show_chat:(BOOL)chat {
    BOOL grid = chat && [NSUserDefaults.standardUserDefaults boolForKey:sp_chat_opens_quick_key];
    if (!chat) {
        _chips.hidden = YES; _bar.height = 44;
        [self sp_set_grid:NO];
        return;
    }
    for (UIView *v in _chips.subviews.copy) [v removeFromSuperview];
    [_chipButtons removeAllObjects];
    UIColor *gold = [UIColor colorWithRed:0.78 green:0.73 blue:0.59 alpha:1];
    UIColor *blue = [UIColor colorWithRed:0.55 green:0.78 blue:1 alpha:1];
    for (NSArray<NSString *> *c in sp_chat_favorite_channels())
        [_chipButtons addObject:[self sp_chip:c[1] identifier:[@"sp.chat-channel-" stringByAppendingString:c[0]] tint:blue
                                       action:@selector(sp_channel:) height:sp_chip_h in:_chips]];
    for (NSString *item in sp_chat_favorites())
        [_chipButtons addObject:[self sp_chip:item identifier:[@"sp.chat-quick-" stringByAppendingString:item]
                                         tint:[item hasPrefix:@"/"] ? gold : UIColor.whiteColor action:@selector(sp_quick:)
                                       height:sp_chip_h in:_chips]];
    _more = [self sp_chip:@"More" identifier:@"sp.chat-more" tint:UIColor.whiteColor action:@selector(sp_more)
                   height:sp_chip_h in:_chips];
    _chips.hidden = NO;
    [_chips setNeedsLayout];
    [_bar setNeedsLayout];
    [self sp_build_grid];
    [self sp_set_grid:grid];
}

// The favorites placed for the width they have (sp_chip_flow), those that don't fit hidden, and the bar as
// tall as the rows. Before the bar has a width, it's given two rows. While the grid shows, the bar is its one
// row (the grid has every preset, favorites included).
- (void)sp_flow_chips {
    if (_chips.hidden || _gridShown) {
        for (UIView *v in _chips.subviews) v.hidden = YES;
        _bar.height = 44;
        return;
    }
    int n = (int)_chipButtons.count;
    CGFloat width = _chips.bounds.size.width;
    if (!n || width <= 0) { _bar.height = sp_chip_bar_height(2); return; }
    CGFloat *w = malloc(sizeof(CGFloat) * n);
    SPChipSpot *spots = malloc(sizeof(SPChipSpot) * n), more;
    for (int i = 0; i < n; i++) w[i] = MIN(_chipButtons[i].frame.size.width, width);
    int rows = 0, shown = sp_chip_flow(w, n, MIN(_more.frame.size.width, width), width, 2, spots, &more, &rows);
    for (int i = 0; i < n; i++) {
        UIButton *chip = _chipButtons[i];
        chip.hidden = i >= shown;
        if (i < shown) chip.frame = CGRectMake(spots[i].x, sp_chip_pad + spots[i].row * (sp_chip_h + sp_chip_gap), w[i], sp_chip_h);
    }
    _more.hidden = NO;
    _more.frame = CGRectMake(more.x, sp_chip_pad + more.row * (sp_chip_h + sp_chip_gap), _more.frame.size.width, sp_chip_h);
    free(w); free(spots);
    _bar.height = sp_chip_bar_height(rows);
}

// The grid: every channel in full, the player's saved entries, and the built-ins (spchat.m's list, favorites
// included), in rows as many as they need, then ABC (back to the letters) and Send (Return) along the bottom.
static const CGFloat sp_grid_chip_h = 36, sp_grid_keys_h = 44;
- (void)sp_build_grid {
    if (!_grid) {
        _grid = [[SPChatGrid alloc] initWithFrame:CGRectMake(0, 0, 320, 216) inputViewStyle:UIInputViewStyleKeyboard];
        _grid.allowsSelfSizing = YES;
        _grid.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        _grid.accessibilityIdentifier = @"sp.chat-grid";
        _gridButtons = [NSMutableArray array];
        __weak SPKeyboardView *weakSelf = self;
        _grid.flow = ^(SPChatGrid *grid) { [weakSelf sp_flow_grid]; };
    }
    for (UIView *v in _grid.subviews.copy) [v removeFromSuperview];
    [_gridButtons removeAllObjects];
    UIColor *gold = [UIColor colorWithRed:0.78 green:0.73 blue:0.59 alpha:1];
    UIColor *blue = [UIColor colorWithRed:0.55 green:0.78 blue:1 alpha:1];
    for (NSArray<NSString *> *c in sp_chat_channels())
        [_gridButtons addObject:[self sp_chip:[NSString stringWithFormat:@"%@ %@", c[0], c[1]]
                                   identifier:[@"sp.chat-channel-" stringByAppendingString:c[0]] tint:blue
                                       action:@selector(sp_channel:) height:sp_grid_chip_h in:_grid]];
    for (NSString *item in sp_chat_quick_items())
        [_gridButtons addObject:[self sp_chip:item identifier:[@"sp.chat-quick-" stringByAppendingString:item]
                                         tint:[item hasPrefix:@"/"] ? gold : UIColor.whiteColor action:@selector(sp_quick:)
                                       height:sp_grid_chip_h in:_grid]];
    _abc = [self sp_chip:@"ABC" identifier:@"sp.chat-abc" tint:UIColor.whiteColor action:@selector(sp_abc)
                  height:sp_grid_chip_h in:_grid];
    _send = [self sp_chip:@"Send" identifier:@"sp.chat-send" tint:UIColor.whiteColor action:@selector(sp_send)
                   height:sp_grid_chip_h in:_grid];
    _abc.frame = CGRectMake(0, 0, 88, sp_grid_chip_h);
    _send.frame = CGRectMake(0, 0, 88, sp_grid_chip_h);
    [_grid setNeedsLayout];
}

- (void)sp_flow_grid {
    UIEdgeInsets insets = _grid.safeAreaInsets;
    CGFloat left = MAX(insets.left, 8), right = MAX(insets.right, 8), width = _grid.bounds.size.width - left - right;
    int n = (int)_gridButtons.count;
    if (width <= 0) return;
    CGFloat *w = malloc(sizeof(CGFloat) * MAX(n, 1));
    SPChipSpot *spots = malloc(sizeof(SPChipSpot) * MAX(n, 1)), none;
    for (int i = 0; i < n; i++) w[i] = MIN(_gridButtons[i].frame.size.width, width);
    int rows = 0;
    sp_chip_flow(w, n, 0, width, INT_MAX, spots, &none, &rows);
    for (int i = 0; i < n; i++)
        _gridButtons[i].frame = CGRectMake(left + spots[i].x, sp_chip_pad + spots[i].row * (sp_grid_chip_h + sp_chip_gap), w[i],
                                           sp_grid_chip_h);
    free(w); free(spots);
    CGFloat keys = sp_chip_pad + rows * (sp_grid_chip_h + sp_chip_gap) + 2;
    _abc.frame = CGRectMake(left, keys + (sp_grid_keys_h - sp_grid_chip_h) / 2, _abc.frame.size.width, sp_grid_chip_h);
    _send.frame = CGRectMake(left + width - _send.frame.size.width, keys + (sp_grid_keys_h - sp_grid_chip_h) / 2,
                             _send.frame.size.width, sp_grid_chip_h);
    _grid.height = keys + sp_grid_keys_h + 4;
}

// The grid in place of the letters, or the letters back. A first responder's input views change only on
// reloadInputViews, which swaps them without closing the keyboard.
- (void)sp_set_grid:(BOOL)grid {
    if (grid == _gridShown) return;
    _gridShown = grid;
    sp_keyboard_say(grid ? @"chat's presets" : @"the letters");
    [_chips setNeedsLayout];
    if (self.isFirstResponder) [self reloadInputViews];
}

- (void)sp_more { [self sp_set_grid:YES]; }
- (void)sp_abc { [self sp_set_grid:NO]; }
- (void)sp_send {
    sp_keyboard_say(@"Send");
    [self insertText:@"\n"];
}

// What the game's box holds of what was typed here, taken out: Backspaces for it, after anything still
// waiting, and the buffer emptied. The game may have taken some of it already (it turns a leading "/p "
// into the channel), so a Backspace or two can land on an empty box, where they do nothing.
- (void)sp_empty_box {
    [self sp_flush];
    sp_kb_keep();
    NSUInteger n = sp_kb_scalars(sp_kb_sent);
    [self sp_forget];
    while (n--) sp_kb_backspace(NO);
}

// A channel: the line typed so far again, with that channel's command at its front (sp_chat_with_channel).
- (void)sp_channel:(UIButton *)chip {
    NSString *channel = [chip.accessibilityIdentifier substringFromIndex:@"sp.chat-channel-".length];
    NSString *line = sp_chat_with_channel([self sp_committed], channel);
    sp_keyboard_say([@"chat channel " stringByAppendingString:channel]);
    [self sp_empty_box];
    [self insertText:line];
}

// A /command goes out at once, in place of anything typed; a phrase is typed after what's there, spaced.
// The full entry, not the button's title, which a long one shows cut short.
- (void)sp_quick:(UIButton *)chip {
    NSString *item = [chip.accessibilityIdentifier substringFromIndex:@"sp.chat-quick-".length];
    if ([item hasPrefix:@"/"]) {
        sp_keyboard_say(@"chat command");  // not which: what was typed isn't logged
        [self sp_empty_box];
        [item enumerateSubstringsInRange:NSMakeRange(0, item.length) options:NSStringEnumerationByComposedCharacterSequences
                              usingBlock:^(NSString *ch, NSRange r, NSRange er, BOOL *stop) { sp_kb_press(sp_kb_code(ch), ch, NO); }];
        sp_kb_return();
        return;
    }
    NSString *text = [self sp_committed];
    [self insertText:text.length && ![text hasSuffix:@" "] ? [@" " stringByAppendingString:item] : item];
}

// Paste and Clear send Cmd chords, which can't wait in the keyboard's queue (spchat.m's sp_chat_tap): they
// go once what's waiting there has gone out, so they land after what was typed. The buffer starts over,
// since the box's text is no longer what it holds.
static void sp_kb_after_queue(void (^then)(void)) {
    NSUInteger waiting = sp_kb_pending.count + (sp_kb_down ? 1 : 0);
    if (!waiting) { then(); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((waiting + 1) * 30 * NSEC_PER_MSEC)), dispatch_get_main_queue(), then);
}

- (void)sp_paste {
    sp_keyboard_say(@"Paste");
    [self sp_forget];
    sp_kb_after_queue(^{ sp_chat_paste(); });
}

- (void)sp_clear {
    sp_keyboard_say(@"Clear");
    [self sp_forget];
    sp_kb_after_queue(^{ sp_chat_clear(); });
}

- (void)sp_done {
    sp_keyboard_say(@"Done");
    [self resignFirstResponder];
}

- (BOOL)resignFirstResponder {
    if (![super resignFirstResponder]) return NO;
    sp_keyboard_say(@"closed");
    [self sp_forget];
    if (!sp_kb_focus_known) sp_kb_chat = NO;  // the Chat key's, with no strip to say when chat's box closes
    // Hardware keys need the input view to be first responder again, unless a launcher screen took over
    // (it hands the input view back itself when it's done).
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!sp_window.rootViewController.presentedViewController && !self.isFirstResponder)
            [sp_kb_host becomeFirstResponder];
        sp_kb_button_update();
    });
    return YES;
}

// Empties the buffer, telling the keyboard (its autocorrect and capitals read the text before the caret):
// the game's box has changed under it, or what was typed is done with.
- (void)sp_forget {
    [self sp_flush];  // what was typed before reaches the game first
    sp_kb_keep();
    sp_kb_sent = @"";
    if (!_text.length && _marked.location == NSNotFound) return;
    [self.inputDelegate selectionWillChange:self];
    [self.inputDelegate textWillChange:self];
    [_text setString:@""];
    _sel = NSMakeRange(0, 0);
    _marked = NSMakeRange(NSNotFound, 0);
    [self.inputDelegate textDidChange:self];
    [self.inputDelegate selectionDidChange:self];
}

// The buffer less the text still being composed.
- (NSString *)sp_committed {
    if (_marked.location == NSNotFound) return [_text copy];
    NSMutableString *s = [_text mutableCopy];
    [s deleteCharactersInRange:_marked];
    return s;
}

// Brings the game's box to the buffer: the last sync's presses still waiting taken back, then Backspaces
// back to where the buffer and what the game holds first differ (at a character's start in both), then the
// rest typed. A line break is a Return: what's before it is sent, then Return, and the buffer starts again
// with what's after it.
- (void)sp_sync {
    _syncQueued = NO;
    sp_kb_take_back();
    NSString *sent = sp_kb_sent;
    NSString *now = [self sp_committed];
    NSRange nl = [now rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet];
    NSString *line = nl.location == NSNotFound ? now : [now substringToIndex:nl.location];
    NSUInteger p = 0, n = MIN(line.length, sent.length);
    while (p < n && [line characterAtIndex:p] == [sent characterAtIndex:p]) p++;
    if (p < sent.length) p = MIN(p, [sent rangeOfComposedCharacterSequenceAtIndex:p].location);
    if (p < line.length) p = MIN(p, [line rangeOfComposedCharacterSequenceAtIndex:p].location);
    for (NSUInteger i = sp_kb_scalars([sent substringFromIndex:p]); i > 0; i--) sp_kb_backspace(YES);
    sp_kb_type([line substringFromIndex:p]);
    if (nl.location == NSNotFound) return;
    sp_kb_return();
    NSString *rest = [now substringFromIndex:NSMaxRange(nl)];
    [self sp_forget];
    if (!rest.length) return;
    [self.inputDelegate textWillChange:self];
    [_text setString:rest];
    _sel = NSMakeRange(rest.length, 0);
    [self.inputDelegate textDidChange:self];
    [self sp_sync];
}

// One sync for every edit in this run-loop turn: UIKit makes a revision as several calls (a delete, then
// the insert), and each synced alone would send Backspaces for text the next one puts back.
- (void)sp_sync_soon {
    if (_syncQueued) return;
    _syncQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_syncQueued) [self sp_sync];
    });
}

// The sync now, if one is coming: before a press that has to follow what was typed.
- (void)sp_flush {
    if (_syncQueued) [self sp_sync];
}

static NSRange sp_kb_clamp(NSRange r, NSUInteger len) {
    NSUInteger loc = MIN(r.location, len);
    return NSMakeRange(loc, MIN(r.length, len - loc));
}

// Every edit is this: r replaced by s, the caret after it, the composition dropped if it's touched or
// moved along if it's after.
- (void)sp_replace:(NSRange)r with:(NSString *)s {
    r = sp_kb_clamp(r, _text.length);
    [_text replaceCharactersInRange:r withString:s];
    if (_marked.location != NSNotFound) {
        if (NSMaxRange(r) < _marked.location) _marked.location = _marked.location + s.length - r.length;
        else if (r.location <= NSMaxRange(_marked)) _marked = NSMakeRange(NSNotFound, 0);
    }
    _sel = NSMakeRange(r.location + s.length, 0);
}

// ---- UIKeyInput

// Yes even when the buffer is empty: the game's box may hold text from before it (a paste, the box's
// last line), and Backspace should reach it.
- (BOOL)hasText {
    return YES;
}

- (void)insertText:(NSString *)text {
    NSRange r = _marked.location != NSNotFound ? _marked : _sel;
    _marked = NSMakeRange(NSNotFound, 0);
    [self sp_replace:r with:text];
    [self sp_sync_soon];
}

- (void)deleteBackward {
    NSRange r = _sel;
    if (!r.length) {
        if (!r.location) {
            [self sp_flush];
            sp_kb_backspace(NO);  // past the buffer's start: the game's own text
            return;
        }
        r = [_text rangeOfComposedCharacterSequenceAtIndex:r.location - 1];
    }
    if (_marked.location != NSNotFound && NSLocationInRange(r.location, _marked)) {
        // Inside the composition: only it shrinks, and nothing goes to the game.
        [_text deleteCharactersInRange:r];
        _marked.length -= MIN(_marked.length, r.length);
        if (!_marked.length) _marked = NSMakeRange(NSNotFound, 0);
        _sel = NSMakeRange(r.location, 0);
        return;
    }
    [self sp_replace:r with:@""];
    [self sp_sync_soon];
}

// ---- UITextInput

- (NSString *)textInRange:(UITextRange *)range {
    if (![range isKindOfClass:SPTextRange.class]) return nil;
    return [_text substringWithRange:sp_kb_clamp(((SPTextRange *)range).range, _text.length)];
}

- (void)replaceRange:(UITextRange *)range withText:(NSString *)text {
    if (![range isKindOfClass:SPTextRange.class]) return;
    [self sp_replace:((SPTextRange *)range).range with:text];
    [self sp_sync_soon];
}

- (UITextRange *)selectedTextRange {
    return sp_kb_range(_sel);
}

- (void)setSelectedTextRange:(UITextRange *)range {
    if ([range isKindOfClass:SPTextRange.class]) _sel = sp_kb_clamp(((SPTextRange *)range).range, _text.length);
}

- (UITextRange *)markedTextRange {
    return _marked.location == NSNotFound ? nil : sp_kb_range(_marked);
}

- (void)setMarkedText:(NSString *)text selectedRange:(NSRange)selected {
    NSRange r = _marked.location != NSNotFound ? _marked : _sel;
    r = sp_kb_clamp(r, _text.length);
    text = text ?: @"";
    [_text replaceCharactersInRange:r withString:text];
    _marked = text.length ? NSMakeRange(r.location, text.length) : NSMakeRange(NSNotFound, 0);
    selected = sp_kb_clamp(selected, text.length);
    _sel = NSMakeRange(r.location + selected.location, selected.length);
    [self sp_sync_soon];  // the committed text didn't change unless the composition replaced some of it
}

- (void)unmarkText {
    if (_marked.location == NSNotFound) return;
    _sel = NSMakeRange(NSMaxRange(_marked), 0);
    _marked = NSMakeRange(NSNotFound, 0);
    [self sp_sync_soon];
}

- (UITextPosition *)beginningOfDocument {
    SPTextPosition *p = [[SPTextPosition alloc] init];
    p.offset = 0;
    p.start = YES;
    return p;
}

- (UITextPosition *)endOfDocument {
    SPTextPosition *p = [[SPTextPosition alloc] init];
    p.offset = _text.length;
    return p;
}

- (UITextRange *)textRangeFromPosition:(UITextPosition *)from toPosition:(UITextPosition *)to {
    if (![from isKindOfClass:SPTextPosition.class] || ![to isKindOfClass:SPTextPosition.class]) return nil;
    NSUInteger a = ((SPTextPosition *)from).offset, b = ((SPTextPosition *)to).offset;
    return sp_kb_range(NSMakeRange(MIN(a, b), (a > b ? a - b : b - a)));
}

- (UITextPosition *)positionFromPosition:(UITextPosition *)position offset:(NSInteger)offset {
    if (![position isKindOfClass:SPTextPosition.class]) return nil;
    NSInteger o = (NSInteger)((SPTextPosition *)position).offset + offset;
    if (o < 0 || o > (NSInteger)_text.length) return nil;
    SPTextPosition *p = [[SPTextPosition alloc] init];
    p.offset = o;
    return p;
}

// One line: up and down go nowhere.
- (UITextPosition *)positionFromPosition:(UITextPosition *)position inDirection:(UITextLayoutDirection)direction
                                  offset:(NSInteger)offset {
    if (direction == UITextLayoutDirectionLeft) return [self positionFromPosition:position offset:-offset];
    if (direction == UITextLayoutDirectionRight) return [self positionFromPosition:position offset:offset];
    return position;
}

// The document's beginning comes before the buffer's offset 0: the game's box may hold text before the
// buffer (the buffer starts empty at every Return and touch), so the caret is never at the start. A held
// Delete's repeat stops once the caret compares the same as beginningOfDocument (UIKit's
// _selectionAtDocumentStart, iOS 26.5's), which at offset 0 left a held Delete one Backspace.
- (NSComparisonResult)comparePosition:(UITextPosition *)position toPosition:(UITextPosition *)other {
    BOOL s = ((SPTextPosition *)position).start, t = ((SPTextPosition *)other).start;
    if (s != t) return s ? NSOrderedAscending : NSOrderedDescending;
    NSUInteger a = ((SPTextPosition *)position).offset, b = ((SPTextPosition *)other).offset;
    return a < b ? NSOrderedAscending : a > b ? NSOrderedDescending : NSOrderedSame;
}

- (NSInteger)offsetFromPosition:(UITextPosition *)from toPosition:(UITextPosition *)to {
    return (NSInteger)((SPTextPosition *)to).offset - (NSInteger)((SPTextPosition *)from).offset;
}

- (id<UITextInputTokenizer>)tokenizer {
    if (!_tokenizer) _tokenizer = [[UITextInputStringTokenizer alloc] initWithTextInput:self];
    return _tokenizer;
}

- (UITextPosition *)positionWithinRange:(UITextRange *)range farthestInDirection:(UITextLayoutDirection)direction {
    return direction == UITextLayoutDirectionLeft || direction == UITextLayoutDirectionUp ? range.start : range.end;
}

- (UITextRange *)characterRangeByExtendingPosition:(UITextPosition *)position
                                       inDirection:(UITextLayoutDirection)direction {
    NSUInteger o = MIN(((SPTextPosition *)position).offset, _text.length);
    return direction == UITextLayoutDirectionLeft || direction == UITextLayoutDirectionUp
               ? sp_kb_range(NSMakeRange(0, o)) : sp_kb_range(NSMakeRange(o, _text.length - o));
}

- (NSWritingDirection)baseWritingDirectionForPosition:(UITextPosition *)position
                                          inDirection:(UITextStorageDirection)direction {
    return NSWritingDirectionNatural;
}

- (void)setBaseWritingDirection:(NSWritingDirection)writingDirection forRange:(UITextRange *)range {
}

// The text isn't drawn here: every rect is this view's, at the menu's point, so what the system draws by
// the caret (dictation's indicator, a composing candidate list) shows by the box being typed in.
- (CGRect)firstRectForRange:(UITextRange *)range {
    return self.bounds;
}

- (CGRect)caretRectForPosition:(UITextPosition *)position {
    return self.bounds;
}

- (NSArray<UITextSelectionRect *> *)selectionRectsForRange:(UITextRange *)range {
    return @[];
}

- (UITextPosition *)closestPositionToPoint:(CGPoint)point {
    return self.endOfDocument;
}

- (UITextPosition *)closestPositionToPoint:(CGPoint)point withinRange:(UITextRange *)range {
    return range.end;
}

- (UITextRange *)characterRangeAtPoint:(CGPoint)point {
    return sp_kb_range(NSMakeRange(_text.length, 0));
}

- (UIView *)textInputView {
    return self;
}

- (void)dictationRecordingDidEnd {
    sp_keyboard_say(@"dictation recording ended");
}

- (void)dictationRecognitionFailed {
    sp_keyboard_say(@"dictation recognition failed");
}

// ---- UITextInputTraits
//
// The game's dark, with the keyboard's own help (autocorrect, capitals, predictions) as in any text field,
// but no curly quotes or long dashes, which game chat doesn't use and which no US key types. No inline
// predictions or Writing Tools: they draw over text this view doesn't draw.
- (UIKeyboardAppearance)keyboardAppearance {
    return UIKeyboardAppearanceDark;
}
- (UITextSmartQuotesType)smartQuotesType {
    return UITextSmartQuotesTypeNo;
}
- (UITextSmartDashesType)smartDashesType {
    return UITextSmartDashesTypeNo;
}
- (UITextInlinePredictionType)inlinePredictionType {
    return UITextInlinePredictionTypeNo;
}
- (UIWritingToolsBehavior)writingToolsBehavior {
    return UIWritingToolsBehaviorNone;
}
@end

// ---- for spevent.m

static BOOL sp_keyboard_up(void) {
    return sp_kb_view.isFirstResponder;
}

// A touch on the game, or the edit menu's Paste: the box being typed in may have changed, or another one
// have focus, so autocorrect mustn't reach back into it.
static void sp_keyboard_forget(void) {
    if (sp_keyboard_up()) [sp_kb_view sp_forget];
}

// target: the focused box, or (no size) the menu's point; UIKit, in the game's view. Again while it's up,
// for another box: the zoom moves to it, and the buffer starts over.
static void sp_keyboard_open(CGRect target) {
    SPInputView *host = (SPInputView *)sp_window.rootViewController.view;
    if (![host isKindOfClass:SPInputView.class]) return;
    if (!sp_kb_view) {
        sp_kb_view = [[SPKeyboardView alloc] initWithFrame:CGRectZero];
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UIKeyboardWillChangeFrameNotification object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *n) {
            if (!sp_keyboard_up() || !sp_kb_host.window) return;
            UIWindow *w = sp_kb_host.window;
            CGRect kb = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
            sp_kb_frame = [w convertRect:kb fromCoordinateSpace:w.windowScene.screen.coordinateSpace];
            sp_kb_apply_zoom(n.userInfo);
        }];
        [nc addObserverForName:UIKeyboardWillHideNotification object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *n) {
            sp_kb_frame = CGRectZero;
            sp_kb_apply_zoom(n.userInfo);
        }];
        // A hardware keyboard types for itself, through the input view, so it closes this one.
        [nc addObserverForName:GCKeyboardDidConnectNotification object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *n) {
            if (sp_keyboard_up()) [sp_kb_view resignFirstResponder];
        }];
    }
    sp_kb_host = host;
    sp_kb_target = target;
    // Where the system draws by the caret (dictation's indicator, a composing candidate list).
    sp_kb_view.frame = target.size.width ? target : CGRectInset(target, -1, -10);
    if (sp_kb_view.superview != host) [host addSubview:sp_kb_view];
    if (sp_keyboard_up()) {
        [sp_kb_view sp_forget];
        sp_kb_apply_zoom(nil);
        return;
    }
    sp_keyboard_say(target.size.width ? (sp_kb_chat ? @"shown for chat's box" : @"shown for the focused box")
                                      : @"shown at the edit menu's point");
    [sp_kb_view sp_show_chat:sp_kb_chat];
    [sp_kb_view becomeFirstResponder];
    sp_kb_button_update();
}

// ---- the Keyboard button (the login and character screens)
//
// Before the game's first strip (the login screen, an authenticator's code, the character screens) nothing
// says a box has focus, so a tap on one brings nothing up, and the edit menu's Keyboard is out of sight: a
// tap on the box only left the person stuck at the authenticator prompt (issue #158). So until the strip
// first shows, a Keyboard button sits in the game's top right whenever the keyboard's down (no hardware
// keyboard). It opens the keyboard as the menu's does, at the last spot the game was touched (tap the box,
// then the button), or the game's middle, where the authenticator's box is. Once the strip has shown it's
// gone for good: in game a box's focus brings the keyboard up itself, and a button over cinematics and
// loading screens would only be in the way.

static UIButton *sp_kb_button;
static BOOL sp_kb_strip_seen;
static CGPoint sp_kb_touched = {NAN, NAN};  // UIKit, in the game's view

static void sp_kb_button_update(void) {
    UIView *host = sp_window.rootViewController.view;
    BOOL show = !sp_kb_strip_seen && !sp_keyboard_up() && !GCKeyboard.coalescedKeyboard &&
                [host isKindOfClass:SPInputView.class];
    if (show && !sp_kb_button) {
        UIButtonConfiguration *c = [UIButtonConfiguration grayButtonConfiguration];
        c.image = [UIImage systemImageNamed:@"keyboard"];
        c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        // Not a glass button: the keyboard bar's Done (above) says why.
        sp_kb_button = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
            UIView *v = sp_window.rootViewController.view;
            CGPoint at = isnan(sp_kb_touched.x) ? CGPointMake(CGRectGetMidX(v.bounds), CGRectGetMidY(v.bounds))
                                                : sp_kb_touched;
            sp_keyboard_say(@"the Keyboard button");
            sp_keyboard_open(CGRectMake(at.x, at.y, 0, 0));
        }]];
        sp_kb_button.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        sp_kb_button.accessibilityLabel = @"Keyboard";
        sp_kb_button.translatesAutoresizingMaskIntoConstraints = NO;
        // The game's CAMetalLayer is a bare sublayer of the host's layer (spwindow.m's sp_layer_show), added
        // after this button, and bringSubviewToFront only orders subviews: without this the game covers it.
        // Still under the hover layer (1000) and the loading screen (1500).
        sp_kb_button.layer.zPosition = 1;
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        for (NSNotificationName name in @[GCKeyboardDidConnectNotification, GCKeyboardDidDisconnectNotification])
            [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *n) { sp_kb_button_update(); }];
    }
    if (show && sp_kb_button.superview != host) {
        // Inside the safe area, which is inside the game's rect (the island's strip takes no touches).
        [host addSubview:sp_kb_button];
        [NSLayoutConstraint activateConstraints:@[
            [sp_kb_button.topAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.topAnchor constant:12],
            [sp_kb_button.trailingAnchor constraintEqualToAnchor:host.safeAreaLayoutGuide.trailingAnchor constant:-12],
        ]];
    }
    if (show) [host bringSubviewToFront:sp_kb_button];  // over views the game's window added since
    if (sp_kb_button) sp_kb_button.hidden = !show;
    if (sp_kb_strip_seen && sp_kb_button) {
        [sp_kb_button removeFromSuperview];
        sp_kb_button = nil;
    }
}

// A touch on the game: where the button's keyboard goes, and the box typed in may have lost focus.
static void sp_keyboard_touched(CGPoint at) {
    sp_kb_touched = at;
    sp_keyboard_forget();
}

// ---- the focused box (the SPKeyboard addon's strip, sphover.m)

// sp_kb_focus_known and sp_kb_focus: at the top of the iPhone's zoom, which the keyboard's close reads.

// The edit menu's Keyboard: the focused box's keyboard; with none focused in game, Return, which opens
// the chat box, and the keyboard follows its focus; outside the game (the login and character screens,
// where addons don't run), the keyboard at the menu's point. at: UIKit, in the game's view.
static void sp_keyboard_menu(CGPoint at) {
    if (!CGRectIsNull(sp_kb_focus)) {
        sp_keyboard_open(sp_kb_focus);
    } else if (sp_kb_focus_known) {
        sp_keyboard_say(@"Keyboard with no box focused: Return");
        sp_kb_return();
    } else {
        sp_keyboard_open(CGRectMake(at.x, at.y, 0, 0));
    }
}

// The Chat key: the keyboard for chat's box if it already has focus (a keyboard closed with Done comes
// back); otherwise Return, which opens it, and the keyboard follows its focus with chat's quick buttons.
// Another box focused (an addon's) gets Escape first, which takes its focus, so the Return doesn't go to
// it. With no SPKeyboard strip to say where chat's box is (its addon off, or the UI hidden), the keyboard
// comes up at once, with the quick buttons, and stays until Done.
static void sp_keyboard_chat(void) {
    if (!CGRectIsNull(sp_kb_focus) && sp_kb_chat) {
        sp_keyboard_open(sp_kb_focus);
        return;
    }
    sp_keyboard_say(@"Chat: Return");
    if (!CGRectIsNull(sp_kb_focus)) sp_kb_press(0x35, @"\x1b", NO);
    sp_kb_return();
    if (sp_kb_focus_known) return;
    sp_kb_chat = YES;
    CGRect g = sp_game_rect();
    sp_keyboard_open(CGRectMake(g.origin.x + g.size.width * 0.2, CGRectGetMaxY(g) - g.size.height * 0.08, 0, 0));
}

// From the strip, when it changes: known, whether the strip is showing; box, the focused box in fractions
// of the client's window (origin bottom left), or CGRectNull. A box gaining focus brings the keyboard up
// (not with a hardware keyboard, which types for itself, or under a launcher screen), another box moves
// it there, and the box losing focus (Return sent a chat line, Escape) closes it, so letters don't go to
// the game's key bindings. A keyboard closed with Done stays closed while the box keeps focus, until the
// UI focuses it again (Say chosen with chat open: the addon's message changes, the rect the same).
static void sp_keyboard_focus(BOOL known, CGRect box, BOOL chat) {
    CGRect r = CGRectNull;
    if (!CGRectIsNull(box)) {
        CGRect g = sp_game_rect();
        r = CGRectMake(g.origin.x + box.origin.x * g.size.width, g.origin.y + (1 - box.origin.y - box.size.height) * g.size.height,
                       box.size.width * g.size.width, box.size.height * g.size.height);
    }
    BOOL had = !CGRectIsNull(sp_kb_focus);
    if (known != sp_kb_focus_known) sp_keyboard_say(known ? @"the SPKeyboard addon's strip is showing" : @"no SPKeyboard strip");
    sp_kb_focus_known = known;
    sp_kb_strip_seen |= known;
    sp_kb_button_update();
    sp_kb_focus = r;
    BOOL was_chat = sp_kb_chat;
    sp_kb_chat = !CGRectIsNull(r) && chat;
    if (was_chat != sp_kb_chat && sp_keyboard_up()) [sp_kb_view sp_show_chat:sp_kb_chat];
    if (CGRectIsNull(r)) {
        if (!had) return;
        sp_keyboard_say(@"no box has focus");
        if (sp_keyboard_up()) [sp_kb_view resignFirstResponder];
        return;
    }
    // A box's rect, never anything of its text.
    sp_keyboard_say([NSString stringWithFormat:@"a box has focus at %.0f,%.0f %.0fx%.0f", r.origin.x, r.origin.y,
                     r.size.width, r.size.height]);
    if (GCKeyboard.coalescedKeyboard || sp_window.rootViewController.presentedViewController) return;
    sp_keyboard_open(r);
}
#endif
