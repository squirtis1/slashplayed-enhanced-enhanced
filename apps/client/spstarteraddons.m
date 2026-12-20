// The starter set (spstarteraddons.h): what this repo puts in each new game's AddOns, once, through the addon
// manager (spaddons.m's sp_addons_starter_place), so a fresh install is playable on a touch screen. Each one's
// file is its author's, fetched by each device from where the author publishes it (never redistributed), and
// pinned by URL and SHA-256 here; once installed it's an ordinary addon, updated from its source ("curseforge":
// the project's newest file for the game; "github": the repository's releases; "link": a newer link pasted)
// and deleted like any other, never to come back. `folders` match it to what the older manager installed
// (sp_addons_adopt); `new` marks one the older manager never offered, so a device that had it still gets it.
// Checked 2026-12-20: each zip downloaded and hashed, and its folders and TOCs read: every TOC lists the games
// its `flavors` name (Forever's 16001 in all of them).
#import "spstarteraddons.h"

NSArray<NSDictionary *> *sp_addons_starter(void) {
    NSArray *five = @[@"classic_era", @"anniversary", @"classic", @"retail", @"forever"];
    return @[
        // Bagnon: one bag window (BagBrother is its data, the rest its modules). CurseForge project 1592, file 10214741.
        @{@"id": @"curseforge:1592", @"source": @"curseforge", @"project": @"1592", @"fileId": @10214741, @"version": @"Bagnon-12.1.18", @"name": @"Bagnon",
          @"folders": @[@"BagBrother", @"Bagnon", @"Bagnon_Bank", @"Bagnon_Config", @"Bagnon_GuildBank"], @"flavors": five,
          @"file": @{@"name": @"Bagnon-12.1.18.zip", @"url": @"https://edge.forgecdn.net/files/10214/741/Bagnon-12.1.18.zip",
                     @"sha256": @"e0aab009a462dbb80dc1c6503a8a5ada8919de51e04cddbb370ffb5b5b73d2b5"}},
        // Auctionator: the auction house. CurseForge project 6124, file 10356071.
        @{@"id": @"curseforge:6124", @"source": @"curseforge", @"project": @"6124", @"fileId": @10356071, @"version": @"Auctionator-360", @"name": @"Auctionator",
          @"folders": @[@"Auctionator"], @"flavors": five,
          @"file": @{@"name": @"Auctionator-360.zip", @"url": @"https://edge.forgecdn.net/files/10356/71/Auctionator-360.zip",
                     @"sha256": @"2a9746f8225db5908cdc5c486ba1b8f929785bbbb0857dbf7e56d05649103ae5"}},
        // HealBot: click-to-heal party and raid frames. CurseForge file 10404261, project unknown here, so it's pinned to this file.
        @{@"id": @"link:healbot", @"source": @"link", @"fileId": @10404261, @"version": @"HealBot_26.12.18", @"name": @"HealBot",
          @"folders": @[@"HealBot", @"HealBot_ExtraSkins", @"HealBot_Tips"], @"flavors": five,
          @"file": @{@"name": @"HealBot_26.12.18.zip", @"url": @"https://edge.forgecdn.net/files/10404/261/HealBot_26.12.18.zip",
                     @"sha256": @"058bc38e93793552176ff75b303b4a8401efdf95983ffe66933a8c12791a8a56"}},
        // RestedXP Guides: the free addon and its free leveling guides. RestedXP/RXPGuides v4.11.44 on GitHub.
        @{@"id": @"github:restedxp/rxpguides", @"source": @"github", @"repo": @"RestedXP/RXPGuides", @"version": @"v4.11.44", @"name": @"RestedXP Guides",
          @"folders": @[@"RXPGuides"], @"flavors": five,
          @"file": @{@"name": @"RXPGuides-v4.11.44.zip", @"url": @"https://github.com/RestedXP/RXPGuides/releases/download/v4.11.44/RXPGuides-v4.11.44.zip",
                     @"sha256": @"ac67f9dfb1ae69134cdcfdd10aa0eefc76f58a215806482246f1ed5f77c445e4"}},
        // RXP Cozy Sleeping Bag: a RestedXP guide for Forever's Cozy Sleeping Bag quest chain; needs RestedXP Guides, above. The repository names no license; it's the author's own release. gnummers/RXPGuides-SleepingBag v1.0.0 on GitHub.
        @{@"id": @"github:gnummers/rxpguides-sleepingbag", @"source": @"github", @"repo": @"gnummers/RXPGuides-SleepingBag", @"version": @"v1.0.0", @"name": @"RXP Cozy Sleeping Bag",
          @"folders": @[@"RXPGuides_SleepingBag"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"RXPGuides_SleepingBag-1.0.0.zip", @"url": @"https://github.com/gnummers/RXPGuides-SleepingBag/releases/download/v1.0.0/RXPGuides_SleepingBag-1.0.0.zip",
                     @"sha256": @"b427405acf17afbdf2701641e800340af5298a35e1c23a50b9bda22846e6988a"}},
        // OneForAll: Forever's all-in-one interface. CurseForge project 1714201, file 10405994.
        @{@"id": @"curseforge:1714201", @"source": @"curseforge", @"project": @"1714201", @"fileId": @10405994, @"version": @"OneForAll-6.18.0", @"name": @"OneForAll",
          @"folders": @[@"OneForAll"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"OneForAll-6.18.0.zip", @"url": @"https://edge.forgecdn.net/files/10405/994/OneForAll-6.18.0.zip",
                     @"sha256": @"5f033022b5661737af595032a895f8ce5b62532eb61a41e7ec9377379bb91d24"}},
        // Layer-Swap: /ls swaps layer; its license allows installing, not redistributing. CurseForge project 1710286, file 10451146.
        @{@"id": @"curseforge:1710286", @"source": @"curseforge", @"project": @"1710286", @"fileId": @10451146, @"version": @"LayerSwap-1.14.86", @"name": @"Layer-Swap",
          @"folders": @[@"LayerSwap"], @"flavors": @[@"classic_era", @"anniversary", @"forever"],
          @"file": @{@"name": @"LayerSwap-1.14.86.zip", @"url": @"https://edge.forgecdn.net/files/10451/146/LayerSwap-1.14.86.zip",
                     @"sha256": @"fa21d2957541b955af6d824a2588a157cda8dae43b121043275349ed6e23af85"}},
        // BetterSwingTimer: a visual layer over Forever's native swing timer; all rights reserved. CurseForge file 10454628, project unknown here, so it's pinned to this file.
        @{@"id": @"link:betterswingtimer", @"source": @"link", @"fileId": @10454628, @"version": @"BetterSwingTimer-v0.1.31-forever", @"name": @"BetterSwingTimer",
          @"folders": @[@"BetterSwingTimer"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"BetterSwingTimer-v0.1.31-forever.zip", @"url": @"https://edge.forgecdn.net/files/10454/628/BetterSwingTimer-v0.1.31-forever.zip",
                     @"sha256": @"27482bc2f9f433b8dbfe5badc7c8eb363c359e5678fd2db3d137ce3ffc388395"}},
        // Hide Quest Tracker: /hqt toggles the default quest tracker; all rights reserved. CurseForge file 10015310, project unknown here, so it's pinned to this file.
        @{@"id": @"link:hide-quest-tracker", @"source": @"link", @"fileId": @10015310, @"version": @"HideQuestTracker1.0.1", @"name": @"Hide Quest Tracker",
          @"folders": @[@"HideQuestTracker"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"HideQuestTracker1.0.1.zip", @"url": @"https://edge.forgecdn.net/files/10015/310/HideQuestTracker1.0.1.zip",
                     @"sha256": @"d9f7b13f92353ebebd925701a54be9132ae67aa24b130aa65b1c009770e1d7af"}},
        // SpellActivationOverlay: proc alerts around the character (MIT). CurseForge project 649417, file 10426593.
        @{@"id": @"curseforge:649417", @"source": @"curseforge", @"project": @"649417", @"fileId": @10426593, @"version": @"SpellActivationOverlay-3.2.3-forever", @"name": @"SpellActivationOverlay",
          @"folders": @[@"SpellActivationOverlay"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"SpellActivationOverlay-3.2.3-forever.zip", @"url": @"https://edge.forgecdn.net/files/10426/593/SpellActivationOverlay-3.2.3-forever.zip",
                     @"sha256": @"04a6cc57cbc75e3e2371bec6837730ed8456e90abc7f757c67147259f1c95dda"}},
        // ShieldBoard: absorb shields; /sboard (MIT). CurseForge project 1824004, file 10087502.
        @{@"id": @"curseforge:1824004", @"source": @"curseforge", @"project": @"1824004", @"fileId": @10087502, @"version": @"ShieldBoard-1.6.2", @"name": @"ShieldBoard",
          @"folders": @[@"ShieldBoard"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"ShieldBoard-1.6.2.zip", @"url": @"https://edge.forgecdn.net/files/10087/502/ShieldBoard-1.6.2.zip",
                     @"sha256": @"b838870fde9aa79595699c62fec7022f4030a9c9352b77598270d033e7e3f65a"}},
        // Arcane Blast Bar: Arcane Blast stacks. CurseForge file 9791446, project unknown here, so it's pinned to this file.
        @{@"id": @"link:arcane-blast-bar", @"source": @"link", @"fileId": @9791446, @"version": @"ArcaneBlastBar-1.1", @"name": @"Arcane Blast Bar",
          @"folders": @[@"ArcaneBlastBar"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"ArcaneBlastBar-1.1.zip", @"url": @"https://edge.forgecdn.net/files/9791/446/ArcaneBlastBar-1.1.zip",
                     @"sha256": @"56c50f8c4109633ccc531cd913dd8ab7d0ee4d0dd8c9b8e529de78ed3e762ff2"}},
        // Right Click Mage Scrolls: mage scrolls on a right click. CurseForge file 9957885, project unknown here, so it's pinned to this file.
        @{@"id": @"link:right-click-mage-scrolls", @"source": @"link", @"fileId": @9957885, @"version": @"RightClickMageScrolls-1.0.1", @"name": @"Right Click Mage Scrolls",
          @"folders": @[@"RightClickMageScrolls"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"RightClickMageScrolls-1.0.1.zip", @"url": @"https://edge.forgecdn.net/files/9957/885/RightClickMageScrolls-1.0.1.zip",
                     @"sha256": @"dd915aa69cff80fe8af8f4016c239fce5ef6f770c1ec13fccaa78f33c3ec1559"}},
        // Combo Points on Plate: combo points on the target's nameplate; /cpp (MIT). CurseForge project 1700537, file 9835212.
        @{@"id": @"curseforge:1700537", @"source": @"curseforge", @"project": @"1700537", @"fileId": @9835212, @"version": @"ComboPointsOnPlate-1.10.0", @"name": @"Combo Points on Plate", @"new": @YES,
          @"folders": @[@"ComboPointsOnPlate"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"ComboPointsOnPlate-1.10.0.zip", @"url": @"https://edge.forgecdn.net/files/9835/212/ComboPointsOnPlate-1.10.0.zip",
                     @"sha256": @"36e39fa7213f51276eb4769dc0c3183fa39acef77043ccbf64ed69e093aabbb0"}},
        // QuestieDB: Questie's database since Questie 12, which CurseForge's Questie zip leaves out; it and Questie answer database contract 6, so keep them in step (Questie's bundle tag bundle/v12.21.0+v1.1.15). Questie/QuestieDB v1.1.15 on GitHub.
        @{@"id": @"github:questie/questiedb", @"source": @"github", @"repo": @"Questie/QuestieDB", @"version": @"v1.1.15", @"name": @"QuestieDB",
          @"folders": @[@"QuestieDB"], @"flavors": @[@"classic_era", @"anniversary", @"classic", @"forever"],
          @"file": @{@"name": @"QuestieDB-1.1.15-all.zip", @"url": @"https://github.com/Questie/QuestieDB/releases/download/v1.1.15/QuestieDB-1.1.15-all.zip",
                     @"sha256": @"2c2113a592d6764d4514bbc16f280a51a86fc02e2c39c60af32665c481ce754e"}},
        // Questie: quests on the map; its database is QuestieDB, above (GPLv3). CurseForge project 334372, file 10365101.
        @{@"id": @"curseforge:334372", @"source": @"curseforge", @"project": @"334372", @"fileId": @10365101, @"version": @"Questie-v12.21.0", @"name": @"Questie",
          @"folders": @[@"Questie", @"QuestieTrace"], @"flavors": @[@"classic_era", @"anniversary", @"classic", @"forever"],
          @"file": @{@"name": @"Questie-v12.21.0.zip", @"url": @"https://edge.forgecdn.net/files/10365/101/Questie-v12.21.0.zip",
                     @"sha256": @"d6f5c2d4f3de70a8bff645ac86f31257415fb607ca0c8a9e1068d34e25e9e623"}},
        // MapWise: a world map with terrain, quest, and dungeon layers; it reads QuestieDB when present. All rights reserved. CurseForge project 1727454, file 10232679.
        @{@"id": @"curseforge:1727454", @"source": @"curseforge", @"project": @"1727454", @"fileId": @10232679, @"version": @"MapWise-3.0.15", @"name": @"MapWise",
          @"folders": @[@"MapWise"], @"flavors": @[@"forever"],
          @"file": @{@"name": @"MapWise-3.0.15.zip", @"url": @"https://edge.forgecdn.net/files/10232/679/MapWise-3.0.15.zip",
                     @"sha256": @"e566924b5e20d858cbb66563b6f25c10eddc3706dd4cacde651cec7d04c4411c"}},
    ];
}
