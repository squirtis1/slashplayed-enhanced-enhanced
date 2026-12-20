#import "spdefaultaddons.h"
#include <CommonCrypto/CommonDigest.h>
#include <zlib.h>


// Ceilings, sized with headroom over the largest pinned packages (OpenMap's Forever build, a Default until MapWise:
// a 226 MB ZIP, 589 MB unpacked, 3,751 files; QuestieDB's: an 86 MB ZIP whose largest file, the MoP Classic TOC that
// carries its baked database, is 57 MB). The whole archive must match its pinned digest before any of this
// is read, so they bound work, not trust. Memory stays near one file's size: the ZIP is read mapped, and
// each entry is inflated, checked, and dropped on its own (the old installer held every unpacked file at
// once, which a 589 MB package can't afford on a phone).
static const NSUInteger sp_zip_max = 512 * 1024 * 1024, sp_unpacked_max = 1024 * 1024 * 1024,
                        sp_file_max = 96 * 1024 * 1024, sp_entries_max = 16384, sp_folders_max = 64;

static NSString *sha256_hex(NSData *data) {
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    // In slices: CC_LONG is 32-bit, and a mapped file is read page by page as it's hashed.
    for (NSUInteger at = 0; at < data.length; at += 1 << 26)
        CC_SHA256_Update(&ctx, (const uint8_t *)data.bytes + at, (CC_LONG)MIN((NSUInteger)1 << 26, data.length - at));
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &ctx);
    NSMutableString *hex = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof digest; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

static BOOL matches(NSData *data, NSString *sha) {
    return data && data.length <= sp_zip_max && [sha256_hex(data) isEqual:sha];
}

// One file of the archive, from its central directory entry, with where its data starts.
@interface SPDefaultZipEntry : NSObject {
@public
    NSString *file;
    NSUInteger start, packed, plain, method;
    uint32_t crc;
}
@end
@implementation SPDefaultZipEntry
@end

// A folder's TOC: <name>/<name>.toc, or a flavor's own, <name>/<name>_Forever.toc or <name>/<name>-Classic.toc
// (Questie's QuestieTrace ships only those).
static BOOL is_toc(NSString *file, NSString *name) {
    NSString *prefix = [name stringByAppendingString:@"/"];
    if (![file hasPrefix:prefix] || ![file hasSuffix:@".toc"]) return NO;
    NSString *leaf = [file substringFromIndex:prefix.length];
    if ([leaf containsString:@"/"] || ![leaf hasPrefix:name]) return NO;
    NSString *rest = [leaf substringWithRange:NSMakeRange(name.length, leaf.length - name.length - 4)];
    return !rest.length || [rest hasPrefix:@"_"] || [rest hasPrefix:@"-"];
}

// The publisher's ZIP uses deflate and data descriptors, so sizes come from the central directory,
// rather than the local headers. No ZIP64, encryption, links, or paths outside the named addon folders.
// This reads the directory only; inflate_entry reads each file's bytes.
static NSArray<SPDefaultZipEntry *> *zip_entries(NSData *zip, NSArray<NSString *> *names) {
    const uint8_t *p = zip.bytes;
    NSUInteger size = zip.length;
    if (size < 22) return nil;
    uint32_t (^le)(NSUInteger, NSUInteger) = ^uint32_t(NSUInteger off, NSUInteger count) {
        uint32_t n = 0;
        for (NSUInteger i = 0; i < count; i++) n |= (uint32_t)p[off + i] << (8 * i);
        return n;
    };
    NSUInteger end = size - 22;
    while (le(end, 4) != 0x06054b50 || end + 22 + le(end + 20, 2) != size) {
        if (end == 0 || size - end > 65557) return nil;
        end--;
    }
    NSUInteger count = le(end + 10, 2), at = le(end + 16, 4), length = le(end + 12, 4);
    if (le(end + 4, 2) || le(end + 6, 2) || le(end + 8, 2) != count ||
        count == 0 || count > sp_entries_max || at > end || length != end - at) return nil;
    NSMutableArray<SPDefaultZipEntry *> *entries = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSUInteger total = 0;
    for (NSUInteger i = 0; i < count; i++) {
        if (at > end || end - at < 46 || le(at, 4) != 0x02014b50) return nil;
        NSUInteger flags = le(at + 8, 2), method = le(at + 10, 2);
        uint32_t crc = le(at + 16, 4);
        NSUInteger packed = le(at + 20, 4), plain = le(at + 24, 4), n = le(at + 28, 2);
        NSUInteger next = at + 46 + n + le(at + 30, 2) + le(at + 32, 2), local = le(at + 42, 4);
        // Bits 1–2 are deflate compression hints, bit 3 a data descriptor, and bit 11 UTF-8 names.
        if (next > end || flags & ~0x80e || (method != 0 && method != 8) ||
            le(at + 34, 2) || ((le(at + 38, 4) >> 16) & 0170000) == 0120000) return nil;
        NSString *path = [[NSString alloc] initWithBytes:p + at + 46 length:n encoding:NSUTF8StringEncoding];
        at = next;
        if (!path.length || [path containsString:@"\\"] || [path containsString:@"\0"]) return nil;
        BOOL directory = [path hasSuffix:@"/"];
        NSString *file = directory ? [path substringToIndex:path.length - 1] : path;
        NSArray<NSString *> *parts = [file componentsSeparatedByString:@"/"];
        // A loose file beside the folders (a README, a changelog) belongs to no addon: skipped, never written.
        if (!directory && parts.count < 2) continue;
        // `names` nil: any folder, for a package added by link, whose folders aren't known until it's read.
        if (names && ![names containsObject:parts.firstObject]) return nil;
        for (NSString *part in parts) if (!part.length || [part isEqual:@"."] || [part isEqual:@".."]) return nil;
        if (directory) continue;
        total += plain;
        if (total > sp_unpacked_max || plain > sp_file_max || [seen containsObject:file] ||
            local > size || size - local < 30 || le(local, 4) != 0x04034b50) return nil;
        NSUInteger start = local + 30 + le(local + 26, 2) + le(local + 28, 2);
        if (start > size || packed > size - start || (method == 0 && packed != plain)) return nil;
        [seen addObject:file];
        SPDefaultZipEntry *e = [SPDefaultZipEntry new];
        e->file = file; e->start = start; e->packed = packed; e->plain = plain; e->method = method; e->crc = crc;
        [entries addObject:e];
    }
    if (at != end) return nil;
    NSArray<NSString *> *folders = names;
    if (!folders) {
        NSMutableOrderedSet<NSString *> *found = [NSMutableOrderedSet orderedSet];
        for (SPDefaultZipEntry *e in entries) [found addObject:[e->file componentsSeparatedByString:@"/"].firstObject];
        if (!found.count || found.count > sp_folders_max) return nil;
        folders = found.array;
    }
    for (NSString *name in folders) {
        BOOL toc = NO;
        for (SPDefaultZipEntry *e in entries) if (is_toc(e->file, name)) { toc = YES; break; }
        if (!toc) return nil;
    }
    return [entries sortedArrayUsingComparator:^NSComparisonResult(SPDefaultZipEntry *a, SPDefaultZipEntry *b) {
        return [a->file compare:b->file];
    }];
}

// One entry's bytes, inflated and checked against its size and CRC; nil when they don't match.
static NSData *inflate_entry(NSData *zip, SPDefaultZipEntry *e) {
    const uint8_t *p = zip.bytes;
    NSMutableData *out = [NSMutableData dataWithLength:MAX(e->plain, 1)];
    if (e->method == 0) {
        if (e->plain) memcpy(out.mutableBytes, p + e->start, e->plain);
    } else {
        z_stream z = {0};
        if (inflateInit2(&z, -MAX_WBITS) != Z_OK) return nil;
        z.next_in = (Bytef *)p + e->start; z.avail_in = (uInt)e->packed;
        z.next_out = out.mutableBytes; z.avail_out = (uInt)out.length;
        int status = inflate(&z, Z_FINISH);
        BOOL valid = status == Z_STREAM_END && z.total_out == e->plain && z.total_in == e->packed;
        inflateEnd(&z);
        if (!valid) return nil;
    }
    out.length = e->plain;
    if (crc32(0, out.bytes, (uInt)out.length) != e->crc) return nil;
    return out;
}

// What a finished install left: the package's digest and size, then each file's size and path. A launch
// whose cache and files still match it touches nothing else, so a large package's hundreds of MB aren't reread and
// inflated every start; a missing or resized file, or a changed cache, falls back to the full check.
static NSString *install_record(NSString *sha, NSUInteger zipSize, NSArray<SPDefaultZipEntry *> *entries) {
    NSMutableString *s = [NSMutableString stringWithFormat:@"%@\n%lu\n", sha, (unsigned long)zipSize];
    for (SPDefaultZipEntry *e in entries) [s appendFormat:@"%lu\t%@\n", (unsigned long)e->plain, e->file];
    return s;
}

static BOOL still_installed(NSString *record, NSString *cache, NSString *sha, NSString *root) {
    NSString *saved = [NSString stringWithContentsOfFile:record encoding:NSUTF8StringEncoding error:nil];
    NSArray<NSString *> *lines = [saved componentsSeparatedByString:@"\n"];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (lines.count < 3 || ![lines[0] isEqual:sha]) return NO;
    if ([[fm attributesOfItemAtPath:cache error:nil] fileSize] != (unsigned long long)lines[1].longLongValue) return NO;
    for (NSUInteger i = 2; i < lines.count; i++) {
        if (!lines[i].length) continue;
        NSArray<NSString *> *f = [lines[i] componentsSeparatedByString:@"\t"];
        if (f.count != 2) return NO;
        NSDictionary *a = [fm attributesOfItemAtPath:[root stringByAppendingPathComponent:f[1]] error:nil];
        if (![a[NSFileType] isEqual:NSFileTypeRegular] || a.fileSize != (unsigned long long)f[0].longLongValue) return NO;
    }
    return YES;
}

// One package: `label` names it in the launcher's log.
static BOOL install_package(NSString *label, NSString *cache, NSString *game, NSURL *url, NSString *sha256,
                            NSArray<NSString *> *names, SPFetch fetch, NSString **line) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = [game.stringByResolvingSymlinksInPath stringByAppendingPathComponent:@"Interface/AddOns"];
    // One record per game: the caches are shared, and Questie's one ZIP installs into four games.
    NSString *record = [cache stringByAppendingFormat:@".%@.installed", game.lastPathComponent];
    if (still_installed(record, cache, sha256, root)) {
        *line = [NSString stringWithFormat:@"addons: %@ cached, up to date", label];
        return YES;
    }
    NSString *problem = nil;
    NSData *zip = [NSData dataWithContentsOfFile:cache options:NSDataReadingMappedIfSafe error:nil];
    BOOL downloaded = !matches(zip, sha256);
    if (downloaded) zip = fetch(url, NSMakeRange(0, 0), &problem);
    if (!matches(zip, sha256)) {
        *line = [NSString stringWithFormat:@"addons: %@ unavailable (%@); will retry next launch", label, problem ?: @"package checksum mismatch"];
        return NO;
    }
    NSArray<SPDefaultZipEntry *> *entries = zip_entries(zip, names);
    BOOL whole = entries != nil;
    // Every file is checked before any is written, so a bad package leaves the game as it was. One at a
    // time: each is inflated, checked, and dropped.
    for (SPDefaultZipEntry *e in entries) @autoreleasepool { if (!inflate_entry(zip, e)) { whole = NO; break; } }
    if (!whole) { *line = [NSString stringWithFormat:@"addons: %@ package is invalid", label]; return NO; }
    if (downloaded) {
        [fm createDirectoryAtPath:cache.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        if (![zip writeToFile:cache atomically:YES]) { *line = [NSString stringWithFormat:@"addons: couldn't cache %@", label]; return NO; }
        // From here, the mapped cache rather than the download's copy in memory.
        zip = [NSData dataWithContentsOfFile:cache options:NSDataReadingMappedIfSafe error:nil];
        if (!matches(zip, sha256)) { *line = [NSString stringWithFormat:@"addons: couldn't cache %@", label]; return NO; }
    }
    for (SPDefaultZipEntry *e in entries) {
        // Check every component before writing. Resolving a whole path misses links when the leaf
        // doesn't exist yet, precisely the case on a first install or when repairing a missing file.
        NSString *path = game;
        for (NSString *part in [[@"Interface/AddOns" stringByAppendingPathComponent:e->file] componentsSeparatedByString:@"/"]) {
            path = [path stringByAppendingPathComponent:part];
            if ([[fm attributesOfItemAtPath:path error:nil][NSFileType] isEqual:NSFileTypeSymbolicLink]) {
                *line = [NSString stringWithFormat:@"addons: %@ destination contains a symbolic link", label]; return NO;
            }
        }
    }
    NSUInteger written = 0;
    for (SPDefaultZipEntry *e in entries) @autoreleasepool {
        NSString *dest = [root stringByAppendingPathComponent:e->file];
        NSData *bytes = inflate_entry(zip, e);
        if (!bytes) { *line = [NSString stringWithFormat:@"addons: %@ package is invalid", label]; return NO; }
        // Unchanged files keep their dates: a size check first, so most comparisons read nothing.
        if ([[fm attributesOfItemAtPath:dest error:nil] fileSize] == e->plain &&
            [[NSData dataWithContentsOfFile:dest options:NSDataReadingMappedIfSafe error:nil] isEqual:bytes]) continue;
        [fm createDirectoryAtPath:dest.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        if (![bytes writeToFile:dest atomically:YES]) {
            *line = [NSString stringWithFormat:@"addons: couldn't write %@", e->file]; return NO;
        }
        written++;
    }
    [install_record(sha256, zip.length, entries) writeToFile:record atomically:YES encoding:NSUTF8StringEncoding error:nil];
    *line = [NSString stringWithFormat:@"addons: %@ %@, wrote %lu files", label, downloaded ? @"downloaded" : @"cached", (unsigned long)written];
    return YES;
}

BOOL sp_addon_download(NSString *cache, NSString *game, NSURL *url, NSString *sha256,
                       NSArray<NSString *> *names, SPFetch fetch, NSString **line) {
    return install_package(@"Bagnon", cache, game, url, sha256, names, fetch, line);
}

// The default addons, each pinned to one publisher file by URL and SHA-256 (keep the two together when
// updating a pin), for the flavors its own TOCs list. `added` ones aren't Defaults: they're put in the Added
// list once instead (sp_addon_links_seed), already pinned, where they can be switched off or deleted like any
// link. Checked 2026-12-06: every TOC here lists Forever's 16001; the five-flavor ones list Classic Era's 11509, Anniversary's 20506, MoP Classic's 50504, and
// Retail's 120105 too.
// `was` lists an entry's earlier pins. Their caches are deleted (sp_default_addons_place), and an Added link
// still on one moves to the current pin (sp_addon_links_seed): a link keeps its own copy of the pin it was
// seeded with, so without this an update here would never reach a device seeded before it.
static NSArray<NSDictionary *> *sp_default_addons(void) {
    NSArray *five = @[@"classic_era", @"anniversary", @"classic", @"retail", @"forever"];
    return @[
        // CurseForge file 10214741 (Bagnon 12.1.18), published by Jaliborc.
        @{@"label": @"Bagnon", @"file": @"Bagnon-12.1.18.zip",
          @"was": @[@{@"file": @"Bagnon-12.1.9.zip", @"url": @"https://edge.forgecdn.net/files/9546/609/Bagnon-12.1.9.zip"}],
          @"url": @"https://edge.forgecdn.net/files/10214/741/Bagnon-12.1.18.zip",
          @"sha256": @"e0aab009a462dbb80dc1c6503a8a5ada8919de51e04cddbb370ffb5b5b73d2b5",
          @"names": @[@"BagBrother", @"Bagnon", @"Bagnon_Bank", @"Bagnon_Config", @"Bagnon_GuildBank"], @"flavors": five},
        // CurseForge file 10356071 (Auctionator 360, project 6124, by plusmouse).
        @{@"label": @"Auctionator", @"file": @"Auctionator-360.zip",
          @"was": @[@{@"file": @"Auctionator-358.zip", @"url": @"https://edge.forgecdn.net/files/9950/251/Auctionator-358.zip"}],
          @"url": @"https://edge.forgecdn.net/files/10356/71/Auctionator-360.zip",
          @"sha256": @"2a9746f8225db5908cdc5c486ba1b8f929785bbbb0857dbf7e56d05649103ae5",
          @"names": @[@"Auctionator"], @"flavors": five},
        // CurseForge file 10404261 (HealBot Continued 26.12.18).
        @{@"added": @YES, @"label": @"HealBot", @"file": @"HealBot_26.12.18.zip",
          @"was": @[@{@"file": @"HealBot_26.12.01.zip", @"url": @"https://edge.forgecdn.net/files/9945/198/HealBot_26.12.01.zip"}],
          @"url": @"https://edge.forgecdn.net/files/10404/261/HealBot_26.12.18.zip",
          @"sha256": @"058bc38e93793552176ff75b303b4a8401efdf95983ffe66933a8c12791a8a56",
          @"names": @[@"HealBot", @"HealBot_ExtraSkins", @"HealBot_Tips"], @"flavors": five},
        // RestedXP's own GitHub release (RestedXP/RXPGuides v4.11.44): the free addon and its free guides.
        @{@"added": @YES, @"label": @"RestedXP Guides", @"file": @"RXPGuides-v4.11.44.zip",
          @"was": @[@{@"file": @"RXPGuides-v4.11.42.zip", @"url": @"https://github.com/RestedXP/RXPGuides/releases/download/v4.11.42/RXPGuides-v4.11.42.zip"}],
          @"url": @"https://github.com/RestedXP/RXPGuides/releases/download/v4.11.44/RXPGuides-v4.11.44.zip",
          @"sha256": @"ac67f9dfb1ae69134cdcfdd10aa0eefc76f58a215806482246f1ed5f77c445e4",
          @"names": @[@"RXPGuides"], @"flavors": five},
        // gnummers/RXPGuides-SleepingBag v1.0.0's release ZIP: a RestedXP guide for Forever's Cozy Sleeping Bag
        // quest chain (Horde and Alliance). Needs RestedXP Guides (its TOC's Dependencies), seeded above.
        // The repository names no license; it's the author's own release, fetched from GitHub by each device.
        @{@"added": @YES, @"label": @"RXP Cozy Sleeping Bag", @"file": @"RXPGuides_SleepingBag-1.0.0.zip",
          @"url": @"https://github.com/gnummers/RXPGuides-SleepingBag/releases/download/v1.0.0/RXPGuides_SleepingBag-1.0.0.zip",
          @"sha256": @"b427405acf17afbdf2701641e800340af5298a35e1c23a50b9bda22846e6988a",
          @"names": @[@"RXPGuides_SleepingBag"], @"flavors": @[@"forever"]},
        // CurseForge file 10405994 (OneForAll - Forever 6.18.0, project 1714201, by Smoergi): Forever only.
        @{@"label": @"OneForAll", @"file": @"OneForAll-6.18.0.zip",
          @"was": @[@{@"file": @"OneForAll-6.10.0.zip", @"url": @"https://edge.forgecdn.net/files/10080/907/OneForAll-6.10.0.zip"}],
          @"url": @"https://edge.forgecdn.net/files/10405/994/OneForAll-6.18.0.zip",
          @"sha256": @"5f033022b5661737af595032a895f8ce5b62532eb61a41e7ec9377379bb91d24",
          @"names": @[@"OneForAll"], @"flavors": @[@"forever"]},
        // CurseForge file 10451146 (Layer-Swap 1.14.86, project 1710286, by Adam5288): one zip whose TOCs list Forever,
        // Classic Era, and Anniversary. /ls swaps layer; it hosts swaps for others from login until
        // turned off. Its license allows installing, not redistributing, so each device fetches the
        // author's file from CurseForge.
        @{@"label": @"Layer-Swap", @"file": @"LayerSwap-1.14.86.zip",
          @"was": @[@{@"file": @"LayerSwap-1.14.75.zip", @"url": @"https://edge.forgecdn.net/files/10108/681/LayerSwap-1.14.75.zip"}],
          @"url": @"https://edge.forgecdn.net/files/10451/146/LayerSwap-1.14.86.zip",
          @"sha256": @"fa21d2957541b955af6d824a2588a157cda8dae43b121043275349ed6e23af85",
          @"names": @[@"LayerSwap"], @"flavors": @[@"classic_era", @"anniversary", @"forever"]},
        // CurseForge file 10454628 (BetterSwingTimer v0.1.31-forever, by MrGank): Forever only, a
        // visual layer over Forever's native swing timer. All rights reserved, so each device fetches
        // the author's file from CurseForge.
        @{@"added": @YES, @"label": @"BetterSwingTimer", @"file": @"BetterSwingTimer-v0.1.31-forever.zip",
          @"was": @[@{@"file": @"BetterSwingTimer-v0.1.30-forever.zip", @"url": @"https://edge.forgecdn.net/files/10116/96/BetterSwingTimer-v0.1.30-forever.zip"}],
          @"url": @"https://edge.forgecdn.net/files/10454/628/BetterSwingTimer-v0.1.31-forever.zip",
          @"sha256": @"27482bc2f9f433b8dbfe5badc7c8eb363c359e5678fd2db3d137ce3ffc388395",
          @"names": @[@"BetterSwingTimer"], @"flavors": @[@"forever"]},
        // CurseForge file 10015310 (Hide Quest Tracker 1.0.1): Forever only. Hides the default quest
        // objectives tracker; /hqt (a chat shortcut) toggles it. All rights reserved, so each device
        // fetches the author's file from CurseForge.
        @{@"label": @"Hide Quest Tracker", @"file": @"HideQuestTracker1.0.1.zip",
          @"url": @"https://edge.forgecdn.net/files/10015/310/HideQuestTracker1.0.1.zip",
          @"sha256": @"d9f7b13f92353ebebd925701a54be9132ae67aa24b130aa65b1c009770e1d7af",
          @"names": @[@"HideQuestTracker"], @"flavors": @[@"forever"]},
        // CurseForge file 10426593 (SpellActivationOverlay 3.2.3, Forever build, by Ennvina, MIT):
        // proc alerts around the character, like later expansions' spell activation overlays.
        @{@"added": @YES, @"label": @"SpellActivationOverlay", @"file": @"SpellActivationOverlay-3.2.3-forever.zip",
          @"was": @[@{@"file": @"SpellActivationOverlay-3.1.4-forever.zip", @"url": @"https://edge.forgecdn.net/files/10171/712/SpellActivationOverlay-3.1.4-forever.zip"}],
          @"url": @"https://edge.forgecdn.net/files/10426/593/SpellActivationOverlay-3.2.3-forever.zip",
          @"sha256": @"04a6cc57cbc75e3e2371bec6837730ed8456e90abc7f757c67147259f1c95dda",
          @"names": @[@"SpellActivationOverlay"], @"flavors": @[@"forever"]},
        // CurseForge file 10087502 (ShieldBoard 1.6.2, by Billie_Jeanne, MIT): Forever only; /sboard.
        @{@"added": @YES, @"label": @"ShieldBoard", @"file": @"ShieldBoard-1.6.2.zip",
          @"url": @"https://edge.forgecdn.net/files/10087/502/ShieldBoard-1.6.2.zip",
          @"sha256": @"b838870fde9aa79595699c62fec7022f4030a9c9352b77598270d033e7e3f65a",
          @"names": @[@"ShieldBoard"], @"flavors": @[@"forever"]},
        // CurseForge file 9791446 (Arcane Blast Bar 1.1, by Zixlar): Forever only; /abb. All rights
        // reserved, so each device fetches the author's file from CurseForge.
        @{@"added": @YES, @"label": @"Arcane Blast Bar", @"file": @"ArcaneBlastBar-1.1.zip",
          @"url": @"https://edge.forgecdn.net/files/9791/446/ArcaneBlastBar-1.1.zip",
          @"sha256": @"56c50f8c4109633ccc531cd913dd8ab7d0ee4d0dd8c9b8e529de78ed3e762ff2",
          @"names": @[@"ArcaneBlastBar"], @"flavors": @[@"forever"]},
        // CurseForge file 9957885 (Right click mage scrolls 1.0.1, by prokn4h, MIT): Forever only;
        // right-click a mage scroll to comprehend it.
        @{@"added": @YES, @"label": @"Right Click Mage Scrolls", @"file": @"RightClickMageScrolls-1.0.1.zip",
          @"url": @"https://edge.forgecdn.net/files/9957/885/RightClickMageScrolls-1.0.1.zip",
          @"sha256": @"dd915aa69cff80fe8af8f4016c239fce5ef6f770c1ec13fccaa78f33c3ec1559",
          @"names": @[@"RightClickMageScrolls"], @"flavors": @[@"forever"]},
        // CurseForge file 9835212 (Combo Points on Plate 1.10.0, project 1700537, by OldKronux, MIT): Forever only
        // (its one TOC, 16001). The combo points on the target's nameplate, for rogues and cat-form druids; /cpp.
        @{@"added": @YES, @"label": @"Combo Points on Plate", @"file": @"ComboPointsOnPlate-1.10.0.zip",
          @"url": @"https://edge.forgecdn.net/files/9835/212/ComboPointsOnPlate-1.10.0.zip",
          @"sha256": @"36e39fa7213f51276eb4769dc0c3183fa39acef77043ccbf64ed69e093aabbb0",
          @"names": @[@"ComboPointsOnPlate"], @"flavors": @[@"forever"]},
        // CurseForge file 10365101 (Questie v12.21.0, GPLv3): one zip whose TOCs cover Classic Era
        // (11509), TBC Anniversary (20506), MoP Classic (50504), and Forever (16001); none for Retail.
        // QuestieTrace is its companion folder and ships in the same zip.
        @{@"label": @"Questie", @"file": @"Questie-v12.21.0.zip",
          @"was": @[@{@"file": @"Questie-v12.19.1.zip", @"url": @"https://edge.forgecdn.net/files/10189/522/Questie-v12.19.1.zip"}],
          @"url": @"https://edge.forgecdn.net/files/10365/101/Questie-v12.21.0.zip",
          @"sha256": @"d6f5c2d4f3de70a8bff645ac86f31257415fb607ca0c8a9e1068d34e25e9e623",
          @"names": @[@"Questie", @"QuestieTrace"], @"flavors": @[@"classic_era", @"anniversary", @"classic", @"forever"]},
        // QuestieDB v1.1.15 (GPLv3), the release Questie v12.21.0 was bundled with (Questie's tag
        // bundle/v12.21.0+v1.1.15): since Questie 12 its database is this separate addon, which CurseForge's
        // Questie ZIP leaves out (the CurseForge app adds it as a dependency), and without it Questie stops
        // with "QuestieDB not installed". Both answer database contract 6 (Questie's X-QuestieDB-Contract, this
        // TOC's X-Contract-Version), so keep the two pins in step. The -all ZIP holds one QuestieDB folder with
        // a TOC per game, Forever's included; none for Retail. From GitHub, since the CurseForge file isn't
        // pinned here yet.
        @{@"label": @"QuestieDB", @"file": @"QuestieDB-1.1.15-all.zip",
          @"was": @[@{@"file": @"QuestieDB-1.1.13-all.zip", @"url": @"https://github.com/Questie/QuestieDB/releases/download/v1.1.13/QuestieDB-1.1.13-all.zip"}],
          @"url": @"https://github.com/Questie/QuestieDB/releases/download/v1.1.15/QuestieDB-1.1.15-all.zip",
          @"sha256": @"2c2113a592d6764d4514bbc16f280a51a86fc02e2c39c60af32665c481ce754e",
          @"names": @[@"QuestieDB"], @"flavors": @[@"classic_era", @"anniversary", @"classic", @"forever"]},
        // CurseForge file 10232679 (MapWise 3.0.15, project 1727454, by MaeX78 per its TOC): a world map with
        // terrain, quest, and dungeon layers, for Forever only (its one TOC, 16001). It replaced OpenMap as the
        // default map (sp_retired_addons). It reads QuestieDB when present (X-MapWise-QuestieDB-Min-Version
        // 1.0.10; the pin above is 1.1.15). All Rights Reserved, so each device fetches the author's file from
        // CurseForge, as with Layer-Swap. 63 MB, 204 MB unpacked in 1,196 files, the largest just over 16 MB.
        @{@"label": @"MapWise", @"file": @"MapWise-3.0.15.zip",
          @"url": @"https://edge.forgecdn.net/files/10232/679/MapWise-3.0.15.zip",
          @"sha256": @"e566924b5e20d858cbb66563b6f25c10eddc3706dd4cacde651cec7d04c4411c",
          @"names": @[@"MapWise"], @"flavors": @[@"forever"]},
    ];
}

// Packages that were Defaults once and aren't now: what each installed into a game (its record says so) is
// removed at that game's next start, and its cache is deleted, so a dropped addon doesn't linger beside the one
// that replaced it. OpenMap's two (226 MB for Forever) gave way to MapWise. A folder put there some other way,
// with no record, stays, and so does one an added link installs (`taken`).
static NSArray<NSDictionary *> *sp_retired_addons(void) {
    return @[
        @{@"label": @"OpenMap", @"file": @"OpenMap-v0.8.17-forever.zip", @"names": @[@"OpenMap"]},
        @{@"label": @"OpenMap", @"file": @"OpenMap-v0.8.17-retail.zip", @"names": @[@"OpenMap"]},
    ];
}

// The app's own addons (sp_addons_place) are never a link's or the catalog's to write or remove.
static BOOL is_own_addon(NSString *name) {
    return [@[@"SPMovie", @"SPHover", @"SPTouchBars"] containsObject:name];
}

// A folder name a record or a link may name: one path component, nothing hidden or relative.
static BOOL is_folder_name(id name) {
    return [name isKindOfClass:NSString.class] && [name length] && [name length] <= 128 && ![name hasPrefix:@"."] &&
           ![name containsString:@"/"] && ![name containsString:@"\\"] && ![name containsString:@"\0"] && !is_own_addon(name);
}

static NSString *record_path(NSString *cache, NSString *game) {
    return [cache stringByAppendingFormat:@".%@.installed", game.lastPathComponent];
}

NSArray<NSString *> *sp_addon_catalog(NSString *flavor) {
    NSMutableOrderedSet<NSString *> *labels = [NSMutableOrderedSet orderedSet];
    for (NSDictionary *a in sp_default_addons()) if ([a[@"flavors"] containsObject:flavor]) {
        if (![a[@"added"] boolValue]) [labels addObject:a[@"label"]];
    }
    return labels.array;
}

NSString *sp_addon_source(NSString *url) {
    NSString *host = [NSURL URLWithString:[url stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]].host.lowercaseString;
    if ([host hasSuffix:@"forgecdn.net"] || [host hasSuffix:@"curseforge.com"]) return @"CurseForge";
    if ([host isEqual:@"github.com"]) return @"GitHub";
    return host ?: @"";
}

NSString *sp_addon_catalog_source(NSString *label) {
    for (NSDictionary *a in sp_default_addons()) if ([a[@"label"] isEqual:label]) return sp_addon_source(a[@"url"]);
    return @"";
}

void sp_addon_links_seed(NSUserDefaults *defaults, NSString *flavor) {
    // Each pinned Added addon is offered once, by label (sp_addon_links_seeded_labels_<flavor>), so one added to
    // the catalog later still reaches a game seeded before it, and one the person deleted never comes back. A
    // game seeded by the first version, which kept only a flag, had the first seven offered then.
    NSString *seededKey = [@"sp_addon_links_seeded_" stringByAppendingString:flavor];
    NSString *labelsKey = [@"sp_addon_links_seeded_labels_" stringByAppendingString:flavor];
    NSMutableSet<NSString *> *offered = [NSMutableSet setWithArray:[defaults stringArrayForKey:labelsKey] ?: @[]];
    if (![defaults objectForKey:labelsKey] && [defaults boolForKey:seededKey])
        [offered addObjectsFromArray:@[@"HealBot", @"RestedXP Guides", @"BetterSwingTimer", @"SpellActivationOverlay",
                                       @"ShieldBoard", @"Arcane Blast Bar", @"Right Click Mage Scrolls"]];
    NSMutableArray *fresh = [NSMutableArray array];
    for (NSDictionary *a in sp_default_addons())
        if ([a[@"added"] boolValue] && [a[@"flavors"] containsObject:flavor] && ![offered containsObject:a[@"label"]]) [fresh addObject:a];
    NSString *linksKey = [@"sp_addon_links_" stringByAppendingString:flavor];
    NSMutableArray *links = [NSMutableArray arrayWithArray:[defaults arrayForKey:linksKey] ?: @[]];
    // A link on an earlier catalog pin takes the current one, keeping its label and on/off: its next placement
    // fetches the new file under the new cache name and installs it over the old folders.
    BOOL moved = NO;
    for (NSUInteger i = 0; i < links.count; i++) {
        NSDictionary *link = links[i];
        if (![link isKindOfClass:NSDictionary.class] || ![link[@"url"] isKindOfClass:NSString.class]) continue;
        for (NSDictionary *a in sp_default_addons()) {
            if (![a[@"added"] boolValue] || ![[a[@"was"] valueForKey:@"url"] containsObject:link[@"url"]]) continue;
            NSMutableDictionary *now = [link mutableCopy];
            now[@"url"] = a[@"url"]; now[@"sha256"] = a[@"sha256"]; now[@"names"] = a[@"names"]; now[@"file"] = a[@"file"];
            [now removeObjectForKey:@"status"];
            links[i] = now; moved = YES;
            break;
        }
    }
    if (!fresh.count && [defaults objectForKey:labelsKey]) {
        if (moved) [defaults setObject:links forKey:linksKey];
        return;
    }
    NSMutableSet<NSString *> *urls = [NSMutableSet set];
    for (NSDictionary *link in links) if ([link isKindOfClass:NSDictionary.class] && [link[@"url"] isKindOfClass:NSString.class]) [urls addObject:link[@"url"]];
    // What the person chose about these while they were Defaults carries over: off stays off, deleted stays gone.
    NSArray *off = [defaults arrayForKey:[@"sp_addons_off_" stringByAppendingString:flavor]] ?: @[];
    NSArray *deleted = [defaults arrayForKey:[@"sp_addons_deleted_" stringByAppendingString:flavor]] ?: @[];
    for (NSDictionary *a in fresh) {
        [offered addObject:a[@"label"]];
        if ([urls containsObject:a[@"url"]] || [deleted containsObject:a[@"label"]]) continue;
        // Already pinned, under the file name it had as a Default, so its cache and record carry over and
        // nothing downloads again.
        [links addObject:@{@"label": a[@"label"], @"url": a[@"url"], @"sha256": a[@"sha256"], @"names": a[@"names"],
                            @"file": a[@"file"], @"enabled": @(![off containsObject:a[@"label"]])}];
    }
    [defaults setObject:links forKey:linksKey];
    [defaults setObject:[offered.allObjects sortedArrayUsingSelector:@selector(compare:)] forKey:labelsKey];
    [defaults setBool:YES forKey:seededKey];
}

BOOL sp_addon_uninstall(NSString *cache, NSString *game, NSArray<NSString *> *names, NSString **line) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = [game stringByAppendingPathComponent:@"Interface/AddOns"];
    // Interface and AddOns themselves must be real folders, so a removal can't land outside the game.
    for (NSString *dir in @[[game stringByAppendingPathComponent:@"Interface"], root])
        if ([[fm attributesOfItemAtPath:dir error:nil][NSFileType] isEqual:NSFileTypeSymbolicLink]) {
            *line = @"addons: AddOns is a symbolic link; nothing removed"; return NO;
        }
    NSUInteger removed = 0;
    for (NSString *name in names) {
        if (!is_folder_name(name)) continue;
        // removeItemAtPath: on a link removes the link, never what it points to.
        if ([fm removeItemAtPath:[root stringByAppendingPathComponent:name] error:nil]) removed++;
    }
    [fm removeItemAtPath:record_path(cache, game) error:nil];
    *line = [NSString stringWithFormat:@"addons: removed %lu of %@", (unsigned long)removed, [names componentsJoinedByString:@", "]];
    return YES;
}

NSString *sp_default_addons_place(NSString *cache, NSString *game, NSString *flavor, NSSet<NSString *> *off,
                                  NSSet<NSString *> *taken, SPFetch fetch, NSMutableDictionary<NSString *, NSString *> *status) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (NSDictionary *a in sp_retired_addons()) {
        // A link that installs the same folders may be the same file under the same cache name: leave both alone.
        if ([taken intersectsSet:[NSSet setWithArray:a[@"names"]]]) continue;
        NSString *line = nil, *zip = [cache stringByAppendingPathComponent:a[@"file"]];
        if ([NSFileManager.defaultManager fileExistsAtPath:record_path(zip, game)] && sp_addon_uninstall(zip, game, a[@"names"], &line))
            [lines addObject:[NSString stringWithFormat:@"%@ (%@ is no longer a default)", line, a[@"label"]]];
        // Uninstalling needs only the record, so the cache can go even while another game still has the files.
        [NSFileManager.defaultManager removeItemAtPath:zip error:nil];
    }
    // Earlier pins' caches go (QuestieDB's alone is 86 MB), with this game's records of them; the current pin
    // installs over the same folders. Every entry's, Added ones too: their links moved on before this runs.
    for (NSDictionary *a in sp_default_addons())
        for (NSDictionary *w in a[@"was"]) {
            NSString *zip = [cache stringByAppendingPathComponent:w[@"file"]];
            [NSFileManager.defaultManager removeItemAtPath:record_path(zip, game) error:nil];
            [NSFileManager.defaultManager removeItemAtPath:zip error:nil];
        }
    for (NSDictionary *a in sp_default_addons()) {
        if (![a[@"flavors"] containsObject:flavor] || [a[@"added"] boolValue]) continue;
        NSString *line = nil, *zip = [cache stringByAppendingPathComponent:a[@"file"]];
        // A link that installs the same folders wins: otherwise each launch would rewrite the other's files. First,
        // so switching this one off can't delete the folders the link just wrote.
        if ([taken intersectsSet:[NSSet setWithArray:a[@"names"]]]) {
            [lines addObject:[NSString stringWithFormat:@"addons: %@ skipped, a link installs it", a[@"label"]]];
            status[a[@"label"]] = @"Replaced by an added link";
            continue;
        }
        // Off in Settings: what this package installed (its record says so) is removed once, then nothing.
        // A folder never installed by it, say one copied in by hand, has no record and stays.
        if ([off containsObject:a[@"label"]]) {
            if ([NSFileManager.defaultManager fileExistsAtPath:record_path(zip, game)]) sp_addon_uninstall(zip, game, a[@"names"], &line);
            else line = [NSString stringWithFormat:@"addons: %@ off", a[@"label"]];
            status[a[@"label"]] = @"Off";
            [lines addObject:line];
            continue;
        }
        BOOL ok = install_package(a[@"label"], zip, game, [NSURL URLWithString:a[@"url"]], a[@"sha256"], a[@"names"], fetch, &line);
        // A label with a package per game (one zip per flavor) still gets one status each.
        status[a[@"label"]] = ok ? @"Installed" : @"Couldn't install; trying again next start";
        if (line) [lines addObject:line];
    }
    return lines.count ? [lines componentsJoinedByString:@"\n"] : @"addons: no default addons for this game";
}

// ---- addons added by link

// Where a pasted link may point: CurseForge's file servers, the download link behind Try Again (or "click here") on a
// curseforge.com file's download page (it redirects to those servers: the website, not CurseForge's
// keyed developer API), or a GitHub release's asset. HTTPS only.
NSURL *sp_addon_link_url(NSString *text, NSString **problem) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSURLComponents *c = [NSURLComponents componentsWithString:trimmed];
    NSString *host = c.host.lowercaseString, *path = c.path ?: @"";
    if (!c || ![c.scheme.lowercaseString isEqual:@"https"] || !host.length || c.user || c.password || c.port) {
        *problem = @"Paste an https:// link."; return nil;
    }
    NSRegularExpression *curseforge = [NSRegularExpression regularExpressionWithPattern:@"^/api/v1/mods/[0-9]+/files/[0-9]+/download/?$" options:0 error:nil];
    NSRegularExpression *github = [NSRegularExpression regularExpressionWithPattern:@"^/[^/]+/[^/]+/releases/download/[^/]+/[^/]+\\.zip$"
                                                                            options:NSRegularExpressionCaseInsensitive error:nil];
    NSRange all = NSMakeRange(0, path.length);
    BOOL ok = (([host isEqual:@"edge.forgecdn.net"] || [host isEqual:@"mediafilez.forgecdn.net"]) &&
               [path hasPrefix:@"/files/"] && [path.lowercaseString hasSuffix:@".zip"]) ||
              ([host isEqual:@"www.curseforge.com"] && [curseforge numberOfMatchesInString:path options:0 range:all]) ||
              ([host isEqual:@"github.com"] && [github numberOfMatchesInString:path options:0 range:all]);
    if (!ok) {
        *problem = [host hasSuffix:@"curseforge.com"]
            ? @"That's a CurseForge page, not its download. Tap Download, then the down-arrow button; close Safari's download popup, and press and hold Try Again to copy its link."
            : @"Use a CurseForge download link (www.curseforge.com/api/v1/mods/…/download or edge.forgecdn.net/files/…) or a GitHub release's .zip.";
        return nil;
    }
    c.fragment = nil;
    return c.URL;
}

NSDictionary *sp_addon_link_place(NSString *cache, NSString *game, NSDictionary *link, SPFetch fetch, NSString **line) {
    NSMutableDictionary *out = [link mutableCopy];
    NSString *problem = nil;
    NSURL *url = [link[@"url"] isKindOfClass:NSString.class] ? sp_addon_link_url(link[@"url"], &problem) : nil;
    if (!url) {
        out[@"status"] = problem ?: @"Not a link";
        *line = [NSString stringWithFormat:@"addons: link refused (%@)", out[@"status"]];
        return out;
    }
    NSString *sha = link[@"sha256"];
    NSArray *names = link[@"names"];
    BOOL pinned = [sha isKindOfClass:NSString.class] && sha.length == 64 && [names isKindOfClass:NSArray.class] && [names count];
    for (id name in pinned ? names : @[]) if (!is_folder_name(name)) pinned = NO;
    // Switched off in Settings: what it installed goes (once: the record says it's there), and nothing's fetched.
    if ([link[@"enabled"] isEqual:@NO]) {
        NSString *zip = pinned && is_folder_name(link[@"file"]) ? [cache stringByAppendingPathComponent:link[@"file"]] : nil;
        if (zip && [NSFileManager.defaultManager fileExistsAtPath:record_path(zip, game)]) sp_addon_uninstall(zip, game, names, line);
        else *line = [NSString stringWithFormat:@"addons: link off (%@)", url.host];
        out[@"status"] = @"Off";
        return out;
    }
    if (!pinned) {
        // First launch since it was added: fetch it, read which addon folders it holds, and pin it from then on
        // to these bytes, as the catalog's are pinned; a later different file at the same link is refused
        // rather than installed unseen. Remove and add the link again to take a new file.
        NSData *zip = fetch(url, NSMakeRange(0, 0), &problem);
        if (!zip || zip.length > sp_zip_max) {
            out[@"status"] = [NSString stringWithFormat:@"Couldn't download (%@); trying again next start", problem ?: @"too large"];
            *line = [NSString stringWithFormat:@"addons: link unavailable (%@)", problem ?: @"too large"];
            return out;
        }
        NSArray<SPDefaultZipEntry *> *entries = zip_entries(zip, nil);
        NSMutableOrderedSet<NSString *> *found = [NSMutableOrderedSet orderedSet];
        for (SPDefaultZipEntry *e in entries) [found addObject:[e->file componentsSeparatedByString:@"/"].firstObject];
        for (NSString *name in found) if (!is_folder_name(name)) entries = nil;
        if (!entries) {
            out[@"status"] = @"Not an addon ZIP: each top folder needs its own .toc";
            *line = @"addons: link isn't an addon package";
            return out;
        }
        sha = sha256_hex(zip);
        names = found.array;
        NSString *file = [NSString stringWithFormat:@"link-%@.zip", [sha substringToIndex:16]];
        [NSFileManager.defaultManager createDirectoryAtPath:cache withIntermediateDirectories:YES attributes:nil error:nil];
        if (![zip writeToFile:[cache stringByAppendingPathComponent:file] atomically:YES]) {
            out[@"status"] = @"Couldn't save the download; trying again next start";
            *line = @"addons: couldn't cache a link's package";
            return out;
        }
        out[@"sha256"] = sha; out[@"names"] = names; out[@"file"] = file;
    }
    NSString *file = [out[@"file"] isKindOfClass:NSString.class] && is_folder_name(out[@"file"])
        ? out[@"file"] : [NSString stringWithFormat:@"link-%@.zip", [sha substringToIndex:16]];
    NSString *label = [link[@"label"] isKindOfClass:NSString.class] ? link[@"label"] : [names componentsJoinedByString:@", "];
    BOOL ok = install_package(label, [cache stringByAppendingPathComponent:file], game, url, sha, names, fetch, line);
    out[@"status"] = ok ? @"Installed" : @"Not installed this start; trying again next start";
    return out;
}
