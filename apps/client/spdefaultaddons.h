// Optional addons fetched directly from their publisher, before the game loads: the pinned catalog, each with
// a switch in Settings, and the links a person adds there (Settings > Games > a game > Addons). Nothing is fetched
// after a valid package is cached; a failure is logged and never prevents playing the game. This repo's own
// addon manager, beside the original project's catalog manager (spaddons.m), which never touches a folder its
// record doesn't own, so the two leave each other's addons alone.
#import "spcdn.h"

NS_ASSUME_NONNULL_BEGIN
// The catalog: the pinned addons the flavor supports (Bagnon, Auctionator, Questie, ...), cached in `cache`: one
// log line each, joined by newlines. Labels in `off` (Settings' switches) aren't installed, and what one's package
// installed earlier is removed; one whose folders a link installs (`taken`) is skipped. `status` gets a line for
// Settings per label (Installed, Off, ...).
NSString *sp_default_addons_place(NSString *cache, NSString *game, NSString *flavor, NSSet<NSString *> *off,
                                  NSSet<NSString *> *taken, SPFetch fetch,
                                  NSMutableDictionary<NSString *, NSString *> *_Nullable status);
// The catalog's labels for a flavor, in order: Settings' switches.
NSArray<NSString *> *sp_addon_catalog(NSString *flavor);
// Where an addon comes from, for Settings: "CurseForge", "GitHub", or the link's host; by URL, or by catalog label.
NSString *sp_addon_source(NSString *url);
NSString *sp_addon_catalog_source(NSString *label);
// Once per game and addon (sp_addon_links_seeded_labels_<flavor>): the pinned addons that live in the Added list
// rather than Default (HealBot, RestedXP Guides, ...), put there already pinned, off if they'd been switched off as Defaults and
// left out if deleted. Settings and the launcher both call it, whichever comes first.
void sp_addon_links_seed(NSUserDefaults *defaults, NSString *flavor);

// A pasted link, checked: a CurseForge download (the curseforge.com download page's link, or forgecdn.net's file)
// or a GitHub release's .zip, https only. nil, with what to tell the person, for anything else.
NSURL *_Nullable sp_addon_link_url(NSString *text, NSString *_Nullable *_Nonnull problem);
// One added link (url, maybe a label, and once installed sha256, names, file); enabled @NO when switched off, which removes
// what it installed and fetches nothing): the first time, fetched, its addon folders read
// from the ZIP, and pinned to those bytes; then installed like the catalog's. Returns the link to save, with
// `status` for Settings.
NSDictionary *sp_addon_link_place(NSString *cache, NSString *game, NSDictionary *link, SPFetch fetch,
                                  NSString *_Nullable *_Nonnull line);
// Removes the named folders from the game's AddOns (never the app's own SPMovie, SPHover, or SPTouchBars) and
// the record for the package cached at `cache`. Saved settings (WTF) are kept.
BOOL sp_addon_uninstall(NSString *cache, NSString *game, NSArray<NSString *> *names, NSString *_Nullable *_Nonnull line);

// Shared package installer, also exercised with made-up ZIPs in the companion tests. SHA-256 is pinned
// by the caller. Only files under `names` are accepted, each folder with a TOC of its own name
// (<name>.toc, or a flavor's <name>_Forever.toc or <name>-Classic.toc). All bytes are checked before
// writing anything, one file at a time, and identical installed files keep their modification dates. A
// record next to the cache lets a later launch with every file in place skip the archive entirely.
BOOL sp_addon_download(NSString *cache, NSString *game, NSURL *url, NSString *sha256,
                       NSArray<NSString *> *names, SPFetch fetch, NSString *_Nullable *_Nonnull line);
NS_ASSUME_NONNULL_END
