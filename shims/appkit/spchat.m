// Chat's quick buttons, and the on-screen keyboard's Paste and Clear (spkeyboard.m, #included after this
// file, puts them in the bar over its keys). The Chat key opens the game's own chat box, and the keyboard
// comes up for it as for any box, typing straight into it; with chat's box focused, the bar adds the
// channels, commands, and phrases below. Included by spevent.m on iPhone and iPad only.
//
// This replaced a bar of our own at the top of the screen with its own text field, which sent a line by
// pressing Enter, typing it, and pressing Enter: the Enter that opened the game's box brought the keyboard
// up for it too, and on an iPhone zoomed the game onto it, for the moment until the line went out.

// A key's down and up at once, past the keyboard's paced queue: for Cmd chords, which that queue (its
// presses carry no modifiers) can't send.
static void sp_chat_tap(unsigned usage) { sp_touch_key(usage, YES); sp_touch_key(usage, NO); }

// Cmd+V: the game pastes from the device clipboard into its focused box.
static void sp_chat_paste(void) {
    sp_touch_key(0xE3, YES); sp_chat_tap(0x19); sp_touch_key(0xE3, NO);
}

// Clear: Cmd+A and Delete, the way a Mac empties a text box. Then Delete and Forward Delete, enough
// times for a long import code, in case a box has no select-all: either way it ends empty, and once it
// is, the rest press nothing (keys with no binding, in a box with no text).
static void sp_chat_clear(void) {
    sp_touch_key(0xE3, YES); sp_chat_tap(0x04); sp_touch_key(0xE3, NO);
    sp_chat_tap(0x2A);
    for (int i = 0; i < 512; i++) { sp_chat_tap(0x2A); sp_chat_tap(0x4C); }
}

// The quick buttons. A /command runs at once (emotes, /roll, /afk); a phrase is typed after anything
// already typed, so it can follow /p, /g, or /w Name, rather than landing in whichever channel the game
// last used.
// The person's own entries come first (Settings > Controls > Chat, sp_chat_custom, read each time chat's box takes the keyboard):
// trimmed, one line, at most a chat line's 255 characters and 50 entries, and a built-in they repeat isn't shown twice.
static NSArray<NSString *> *sp_chat_quick_items(void) {
    NSMutableOrderedSet<NSString *> *items = [NSMutableOrderedSet orderedSet];
    for (id saved in [NSUserDefaults.standardUserDefaults arrayForKey:@"sp_chat_custom"]) {
        if (![saved isKindOfClass:NSString.class]) continue;
        NSString *item = [saved stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!item.length || item.length > 255 || [item rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) continue;
        [items addObject:item];
        if (items.count == 50) break;
    }
    [items addObjectsFromArray:@[@"/sit", @"/sleep", @"/dance", @"/wave", @"/bow", @"/cheer", @"/lol", @"/thank", @"/roll", @"/afk", @"/hqt",
             @"lol", @"gg", @"ty", @"np", @"gl", @"gei", @"peace", @"<3", @"brb", @"omw", @"inv", @"inv pls", @"lfg", @"dps", @"tank",
             @"heals"]];
    return items.array;
}
// The buttons start with the channels: a tap puts that channel's command at the front of the line, in
// place of any channel already there, so the line goes where it's pointed rather than to the last channel
// used.
static NSArray<NSArray<NSString *> *> *sp_chat_channels(void) {
    return @[@[@"/s", @"Say"], @[@"/p", @"Party"], @[@"/g", @"Guild"], @[@"/raid", @"Raid"], @[@"/i", @"Instance"],
             @[@"/w", @"Whisper"], @[@"/r", @"Reply"], @[@"/y", @"Yell"], @[@"/o", @"Officer"], @[@"/rw", @"Raid warning"],
             @[@"/1", @"General"], @[@"/2", @"Trade"]];
}
// The line with its leading channel command swapped for this one (a whisper's name goes with its /w).
static NSString *sp_chat_with_channel(NSString *text, NSString *channel) {
    NSMutableArray<NSString *> *words = [[text componentsSeparatedByString:@" "] mutableCopy];
    NSString *first = words.firstObject.lowercaseString;
    BOOL known = NO;
    for (NSArray<NSString *> *c in sp_chat_channels()) known = known || [c[0] isEqualToString:first];
    if (known && [first isEqualToString:channel]) return text;  // already there: keep a whisper's name
    if (known) {
        [words removeObjectAtIndex:0];
        if (([first isEqualToString:@"/w"]) && words.count) [words removeObjectAtIndex:0];
    }
    NSString *rest = [words componentsJoinedByString:@" "];
    while ([rest hasPrefix:@" "]) rest = [rest substringFromIndex:1];
    return [NSString stringWithFormat:@"%@ %@", channel, rest];
}
