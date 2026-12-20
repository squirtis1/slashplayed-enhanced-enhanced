// The starter set: the addons this repo installs once in each game (spstarteraddons.m says which, and why).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Each: "id", "name", "version", "source" ("curseforge" with "project" and "fileId", "github" with "repo", or
// "link"), "file" ({"name", "url", "sha256"}), "folders" (what it installs), "flavors", and "new" when the older
// manager never offered it. In install order: what one needs comes before it.
NSArray<NSDictionary *> *sp_addons_starter(void);
NS_ASSUME_NONNULL_END
