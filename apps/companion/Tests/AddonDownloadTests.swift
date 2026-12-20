import CryptoKit
import XCTest

/// Made-up addons exercise the device's installer without networking or committing third-party bytes.
final class AddonDownloadTests: XCTestCase {
    private var root: URL!
    private let names = ["Bagnon", "BagBrother"]
    private let url = URL(string: "https://example.invalid/addon.zip")!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "sp-addon-download-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: root) }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// `extra` adds loose files from source/ beside the folders. `tocSuffix` names BagBrother's TOC as a flavor's (QuestieTrace ships only QuestieTrace-Forever.toc).
    private func package(stored: Bool = false, tocSuffix: String = "", extra: [String] = []) throws -> Data {
        for name in names {
            let dir = root.appending(path: "source/\(name)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let toc = name == "BagBrother" ? "\(name)\(tocSuffix).toc" : "\(name).toc"
            try Data("## Interface: 16001\n## Title: \(name)\n".utf8).write(to: dir.appending(path: toc))
        }
        try Data(String(repeating: "-- test addon\n", count: 100).utf8)
            .write(to: root.appending(path: "source/Bagnon/safe.lua"))
        try TestShell.check("/usr/bin/zip", ["-q", "-r", stored ? "-0" : "-9", root.appending(path: "test.zip").path] + names + extra,
                            in: root.appending(path: "source"))
        return try Data(contentsOf: root.appending(path: "test.zip"))
    }

    private func install(_ data: Data?, sha: String, requests: inout Int) -> (Bool, String) {
        var calls = 0, line: NSString?
        let ok = sp_addon_download(root.appending(path: "cache/package.zip").path,
                                  root.appending(path: "game").path, url, sha, names, { url, range, problem in
            calls += 1
            XCTAssertEqual(url, self.url)
            XCTAssertEqual(range, NSRange(location: 0, length: 0))
            if data == nil { problem.pointee = "offline" }
            return data
        }, &line)
        requests += calls
        return (ok, (line as String?) ?? "")
    }

    func testDownloadCacheOfflineRepairAndSavedSettings() throws {
        let bytes = try package(), sha = digest(bytes), fm = FileManager.default
        var requests = 0
        XCTAssertTrue(install(bytes, sha: sha, requests: &requests).0)
        XCTAssertEqual(requests, 1)
        let file = root.appending(path: "game/Interface/AddOns/Bagnon/safe.lua")
        let expected = try Data(contentsOf: file)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: file.path)
        let saved = root.appending(path: "game/WTF/Account/Test/SavedVariables/Bagnon.lua")
        try fm.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
        let settings = Data("Bagnon_Sets = { scale = 1.5 }".utf8)
        try settings.write(to: saved)
        XCTAssertTrue(install(nil, sha: sha, requests: &requests).0)
        XCTAssertEqual(requests, 1, "a cached package makes no network requests")
        XCTAssertEqual(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                       Date(timeIntervalSince1970: 1))
        try fm.removeItem(at: file)
        XCTAssertTrue(install(nil, sha: sha, requests: &requests).0)
        XCTAssertEqual(try Data(contentsOf: file), expected)
        XCTAssertEqual(try Data(contentsOf: saved), settings)
        XCTAssertEqual(requests, 1)
        // A corrupt cache is fetched again, rather than trusted because of its filename.
        try Data("broken cache".utf8).write(to: root.appending(path: "cache/package.zip"))
        XCTAssertTrue(install(bytes, sha: sha, requests: &requests).0)
        XCTAssertEqual(requests, 2)
    }

    func testFlavorNamedTocsAreAcceptedButOthersAreNot() throws {
        var requests = 0
        let flavored = try package(tocSuffix: "-Forever")
        XCTAssertTrue(install(flavored, sha: digest(flavored), requests: &requests).0, "a -Forever TOC names its folder")
        try FileManager.default.removeItem(at: root.appending(path: "source"))
        try FileManager.default.removeItem(at: root.appending(path: "test.zip"))
        let other = try package(tocSuffix: "Extra")
        XCTAssertFalse(install(other, sha: digest(other), requests: &requests).0, "BagBrotherExtra.toc is another addon's")
    }

    func testInstalledRecordSkipsTheArchiveUntilAFileChanges() throws {
        let bytes = try package(), sha = digest(bytes)
        var requests = 0
        XCTAssertTrue(install(bytes, sha: sha, requests: &requests).0)
        let again = install(nil, sha: sha, requests: &requests)
        XCTAssertTrue(again.0 && again.1.contains("up to date"), again.1)
        let file = root.appending(path: "game/Interface/AddOns/Bagnon/safe.lua")
        try Data("short".utf8).write(to: file)
        let repaired = install(nil, sha: sha, requests: &requests)
        XCTAssertTrue(repaired.0 && repaired.1.contains("wrote 1 files"), repaired.1)
        XCTAssertEqual(try Data(contentsOf: file), Data(String(repeating: "-- test addon\n", count: 100).utf8))
        XCTAssertEqual(requests, 1)
    }

    func testStoredEntriesAndEmptyFiles() throws {
        let dir = root.appending(path: "source/Bagnon")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appending(path: "empty.lua"))
        let bytes = try package(stored: true)
        var requests = 0
        XCTAssertTrue(install(bytes, sha: digest(bytes), requests: &requests).0)
        XCTAssertEqual(try Data(contentsOf: root.appending(path: "game/Interface/AddOns/Bagnon/empty.lua")), Data())
    }

    func testOfflineAndChecksumFailuresLeaveTheGameAlone() throws {
        let bytes = try package()
        var requests = 0
        let offline = install(nil, sha: digest(bytes), requests: &requests)
        XCTAssertFalse(offline.0)
        XCTAssertTrue(offline.1.contains("offline"))
        XCTAssertFalse(install(Data("wrong package".utf8), sha: digest(bytes), requests: &requests).0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "game").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "cache/package.zip").path))
    }

    func testUnsafeAndIncompleteArchivesAreRejectedBeforeWriting() throws {
        let bytes = try package()
        // Same-length names in both ZIP headers: the checksum is correct for the unsafe test ZIP.
        var unsafe = bytes
        let from = Data("Bagnon/safe.lua".utf8), to = Data("Bagnon/../x.lua".utf8)
        while let range = unsafe.range(of: from) { unsafe.replaceSubrange(range, with: to) }
        var requests = 0
        XCTAssertFalse(install(unsafe, sha: digest(unsafe), requests: &requests).0)
        let truncated = Data(bytes.dropLast(10))
        XCTAssertFalse(install(truncated, sha: digest(truncated), requests: &requests).0)
        var missing = bytes
        let toc = Data("BagBrother/BagBrother.toc".utf8), txt = Data("BagBrother/BagBrother.txt".utf8)
        while let range = missing.range(of: toc) { missing.replaceSubrange(range, with: txt) }
        XCTAssertFalse(install(missing, sha: digest(missing), requests: &requests).0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "game").path))
    }

    func testDestinationSymlinksAreRejected() throws {
        let bytes = try package(), fm = FileManager.default
        let addons = root.appending(path: "game/Interface/AddOns")
        try fm.createDirectory(at: addons, withIntermediateDirectories: true)
        let outside = root.appending(path: "outside")
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: addons.appending(path: "BagBrother"), withDestinationURL: outside)
        var requests = 0
        XCTAssertFalse(install(bytes, sha: digest(bytes), requests: &requests).0)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: outside.path), [])
    }

    // ---- links added in Settings, and the catalog's switches

    private let link = "https://edge.forgecdn.net/files/1/2/Test.zip"

    private func placeLink(_ saved: [String: Any], data: Data?, requests: inout Int) -> ([String: Any], String) {
        var line: NSString?, calls = 0
        let out = sp_addon_link_place(root.appending(path: "cache").path, root.appending(path: "game").path, saved, { _, _, problem in
            calls += 1
            if data == nil { problem.pointee = "offline" }
            return data
        }, &line)
        requests += calls
        return ((out as? [String: Any]) ?? [:], (line as String?) ?? "")
    }

    func testLinkFindsItsFoldersPinsAndInstalls() throws {
        // A loose README beside the folders is skipped, not a reason to refuse the package.
        try FileManager.default.createDirectory(at: root.appending(path: "source"), withIntermediateDirectories: true)
        try Data("readme".utf8).write(to: root.appending(path: "source/README.md"))
        let bytes = try package(extra: ["README.md"])
        var requests = 0
        let (saved, line) = placeLink(["url": link], data: bytes, requests: &requests)
        XCTAssertEqual(saved["names"] as? [String], ["BagBrother", "Bagnon"], line)
        XCTAssertEqual(saved["sha256"] as? String, digest(bytes))
        XCTAssertTrue((saved["status"] as? String ?? "").hasPrefix("Installed"), line)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: "game/Interface/AddOns/Bagnon/safe.lua").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "game/Interface/AddOns/README.md").path))
        XCTAssertEqual(requests, 1)
        // Pinned: a different file at the same link later isn't fetched while the cache holds the first.
        let again = placeLink(saved, data: Data("something else".utf8), requests: &requests)
        XCTAssertTrue((again.0["status"] as? String ?? "").hasPrefix("Installed"), again.1)
        XCTAssertEqual(requests, 1)
        // Switched off: its folders go and nothing is fetched; back on, the cache puts them back.
        var switched = again.0
        switched["enabled"] = false
        let offed = placeLink(switched, data: nil, requests: &requests)
        XCTAssertEqual(offed.0["status"] as? String, "Off", offed.1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "game/Interface/AddOns/Bagnon").path))
        switched["enabled"] = true
        let back = placeLink(switched, data: nil, requests: &requests)
        XCTAssertTrue((back.0["status"] as? String ?? "").hasPrefix("Installed"), back.1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: "game/Interface/AddOns/Bagnon/safe.lua").path))
        XCTAssertEqual(requests, 1)
        // Removed: its folders go, saved settings stay.
        let wtf = root.appending(path: "game/WTF/Account/Test/SavedVariables/Bagnon.lua")
        try FileManager.default.createDirectory(at: wtf.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("Bagnon_Sets = {}".utf8).write(to: wtf)
        var gone: NSString?
        XCTAssertTrue(sp_addon_uninstall(root.appending(path: "cache/\(saved["file"] as! String)").path,
                                         root.appending(path: "game").path, saved["names"] as! [String], &gone))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "game/Interface/AddOns/Bagnon").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "game/Interface/AddOns/BagBrother").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: wtf.path))
    }

    func testLinkFailuresKeepTheLinkToRetry() throws {
        var requests = 0
        let offline = placeLink(["url": link], data: nil, requests: &requests)
        XCTAssertNil(offline.0["sha256"])
        XCTAssertTrue((offline.0["status"] as? String ?? "").contains("offline"))
        let notAddon = placeLink(["url": link], data: Data("not a zip".utf8), requests: &requests)
        XCTAssertNil(notAddon.0["names"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "game").path))
    }

    func testOnlyDownloadLinksAreAccepted() {
        var why: NSString?
        for good in ["https://www.curseforge.com/api/v1/mods/12345/files/9546609/download",
                     "https://edge.forgecdn.net/files/9546/609/Bagnon-12.1.9.zip",
                     "https://mediafilez.forgecdn.net/files/9546/609/Bagnon-12.1.9.zip",
                     "https://github.com/RestedXP/RXPGuides/releases/download/v4.11.42/RXPGuides-v4.11.42.zip",
                     "  https://edge.forgecdn.net/files/1/2/A.zip\n"] {
            XCTAssertNotNil(sp_addon_link_url(good, &why), good)
        }
        for bad in ["http://edge.forgecdn.net/files/1/2/A.zip", "https://www.curseforge.com/wow/addons/bagnon",
                    "https://example.com/files/A.zip", "https://github.com/RestedXP/RXPGuides/archive/main.zip",
                    "https://edge.forgecdn.net/files/1/2/A.exe", "not a link"] {
            XCTAssertNil(sp_addon_link_url(bad, &why), bad)
            XCTAssertNotNil(why)
        }
    }

    func testUninstallNeverRemovesTheAppsOwnAddons() throws {
        let own = root.appending(path: "game/Interface/AddOns/SPTouchBars")
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        var line: NSString?
        XCTAssertTrue(sp_addon_uninstall(root.appending(path: "cache/x.zip").path, root.appending(path: "game").path,
                                         ["SPTouchBars", "..", ""], &line))
        XCTAssertTrue(FileManager.default.fileExists(atPath: own.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: "game/Interface").path))
    }

    func testCatalogSwitchedOffDownloadsNothing() {
        let catalog = sp_addon_catalog("forever")
        XCTAssertTrue(catalog.contains("Bagnon") && catalog.contains("Questie"))
        XCTAssertFalse(sp_addon_catalog("retail").contains("Questie"), "Questie ships no Retail TOC")
        XCTAssertTrue(catalog.contains("QuestieDB"), "Questie stops without its database addon")
        XCTAssertEqual(sp_addon_catalog("classic_era").firstIndex(of: "QuestieDB"),
                       sp_addon_catalog("classic_era").firstIndex(of: "Questie").map { $0 + 1 }, "listed right after Questie")
        XCTAssertFalse(sp_addon_catalog("retail").contains("QuestieDB"))
        XCTAssertEqual(sp_addon_catalog_source("QuestieDB"), "GitHub")
        let status = NSMutableDictionary()
        let lines = sp_default_addons_place(root.appending(path: "cache").path, root.appending(path: "game").path, "forever",
                                            Set(catalog), [], { _, _, _ in XCTFail("nothing downloads"); return nil }, status)
        XCTAssertTrue(lines.contains("Bagnon off"), lines)
        XCTAssertEqual(status["Bagnon"] as? String, "Off")
        XCTAssertEqual(sp_addon_catalog_source("Bagnon"), "CurseForge")
        XCTAssertEqual(sp_addon_source("https://github.com/RestedXP/RXPGuides/releases/download/v1/a.zip"), "GitHub")
        XCTAssertFalse(catalog.contains("HealBot") || catalog.contains("RestedXP Guides"), "those live in Added now")
        // A link's folders skip the catalog's package of the same addon, switched on or not.
        let skipped = sp_default_addons_place(root.appending(path: "cache").path, root.appending(path: "game").path, "forever",
                                              Set(catalog.filter { $0 != "Bagnon" }), ["Bagnon"],
                                              { _, _, _ in XCTFail("nothing downloads"); return nil }, status)
        XCTAssertTrue(skipped.contains("Bagnon skipped, a link installs it"), skipped)
        XCTAssertEqual(status["Bagnon"] as? String, "Replaced by an added link")
    }

    func testMovedAddonsAreSeededIntoAddedOnce() throws {
        let suite = "sp-addon-seed-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Choices made while they were Defaults carry over: HealBot was off, ShieldBoard deleted.
        defaults.set(["HealBot"], forKey: "sp_addons_off_forever")
        defaults.set(["ShieldBoard"], forKey: "sp_addons_deleted_forever")
        sp_addon_links_seed(defaults, "forever")
        let links = try XCTUnwrap(defaults.array(forKey: "sp_addon_links_forever") as? [[String: Any]])
        let labels = links.compactMap { $0["label"] as? String }
        XCTAssertEqual(Set(labels), ["HealBot", "RestedXP Guides", "BetterSwingTimer", "SpellActivationOverlay",
                                     "Arcane Blast Bar", "Right Click Mage Scrolls", "RXP Cozy Sleeping Bag",
                                     "Combo Points on Plate"])
        let healbot = try XCTUnwrap(links.first { $0["label"] as? String == "HealBot" })
        XCTAssertEqual(healbot["enabled"] as? Bool, false)
        XCTAssertEqual((healbot["sha256"] as? String)?.count, 64, "seeded already pinned")
        var why: NSString?
        for link in links { XCTAssertNotNil(sp_addon_link_url(link["url"] as! String, &why), "\(link)") }
        // Once: a seeded link the person deletes doesn't come back.
        defaults.set(Array(links.dropFirst()), forKey: "sp_addon_links_forever")
        sp_addon_links_seed(defaults, "forever")
        XCTAssertEqual(defaults.array(forKey: "sp_addon_links_forever")?.count, links.count - 1)
        // Retail gets only the ones whose TOCs list it.
        sp_addon_links_seed(defaults, "retail")
        let retail = (defaults.array(forKey: "sp_addon_links_retail") as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }
        XCTAssertEqual(Set(retail), ["HealBot", "RestedXP Guides"])
    }

    func testRetiredDefaultIsRemovedOnce() throws {
        XCTAssertFalse(sp_addon_catalog("forever").contains("OpenMap") || sp_addon_catalog("retail").contains("OpenMap"))
        XCTAssertTrue(sp_addon_catalog("forever").contains("MapWise"), "MapWise took OpenMap's place")
        XCTAssertFalse(sp_addon_catalog("retail").contains("MapWise") || sp_addon_catalog("classic_era").contains("MapWise"))
        XCTAssertEqual(sp_addon_catalog_source("MapWise"), "CurseForge")
        let fm = FileManager.default
        let cache = root.appending(path: "cache"), game = root.appending(path: "game")
        let zip = cache.appending(path: "OpenMap-v0.8.17-forever.zip")
        let folder = game.appending(path: "Interface/AddOns/OpenMap")
        func plant() throws {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("map".utf8).write(to: folder.appending(path: "OpenMap.toc"))
            try fm.createDirectory(at: cache, withIntermediateDirectories: true)
            try Data("zip".utf8).write(to: zip)
            try Data("record".utf8).write(to: cache.appending(path: "OpenMap-v0.8.17-forever.zip.game.installed"))
        }
        let everything = Set(sp_addon_catalog("forever"))  // all off, so nothing downloads
        let none: SPFetch = { _, _, _ in XCTFail("nothing downloads"); return nil }
        // A link installing OpenMap keeps it, cache and all.
        try plant()
        _ = sp_default_addons_place(cache.path, game.path, "forever", everything, ["OpenMap"], none, NSMutableDictionary())
        XCTAssertTrue(fm.fileExists(atPath: folder.path) && fm.fileExists(atPath: zip.path))
        // Otherwise what its package installed goes, with its record and cache.
        let lines = sp_default_addons_place(cache.path, game.path, "forever", everything, [], none, NSMutableDictionary())
        XCTAssertTrue(lines.contains("OpenMap is no longer a default"), lines)
        XCTAssertFalse(fm.fileExists(atPath: folder.path) || fm.fileExists(atPath: zip.path))
        // A folder put there by hand, with no record, stays.
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = sp_default_addons_place(cache.path, game.path, "forever", everything, [], none, NSMutableDictionary())
        XCTAssertTrue(fm.fileExists(atPath: folder.path))
    }

    func testAddonAddedLaterReachesAGameSeededBefore() throws {
        let suite = "sp-addon-seed-later-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // As the first seeding left a game: the flag, and of its seven, HealBot kept and ShieldBoard deleted.
        defaults.set(true, forKey: "sp_addon_links_seeded_forever")
        let healbot: [String: Any] = ["label": "HealBot", "url": "https://example.invalid/h.zip", "enabled": true]
        defaults.set([healbot], forKey: "sp_addon_links_forever")
        sp_addon_links_seed(defaults, "forever")
        var labels = (defaults.array(forKey: "sp_addon_links_forever") as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }
        XCTAssertEqual(labels, ["HealBot", "RXP Cozy Sleeping Bag", "Combo Points on Plate"],
                       "only the new ones, the deleted ones stay gone")
        // Deleted, it stays gone too.
        defaults.set([healbot], forKey: "sp_addon_links_forever")
        sp_addon_links_seed(defaults, "forever")
        labels = (defaults.array(forKey: "sp_addon_links_forever") as? [[String: Any]] ?? []).compactMap { $0["label"] as? String }
        XCTAssertEqual(labels, ["HealBot"])
    }

    func testLinkOnAnEarlierPinMovesToTheCurrentOne() throws {
        let suite = "sp-addon-seed-moved-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // Seeded at HealBot 26.12.01 and switched off; every label already offered, so nothing new is added.
        let old: [String: Any] = ["label": "HealBot", "file": "HealBot_26.12.01.zip", "enabled": false, "status": "Off",
                                  "url": "https://edge.forgecdn.net/files/9945/198/HealBot_26.12.01.zip",
                                  "sha256": String(repeating: "0", count: 64), "names": ["HealBot"]]
        let mine: [String: Any] = ["label": "Mine", "url": "https://edge.forgecdn.net/files/1/2/Mine.zip", "enabled": true]
        defaults.set([old, mine], forKey: "sp_addon_links_forever")
        sp_addon_links_seed(defaults, "forever")
        let offered = try XCTUnwrap(defaults.stringArray(forKey: "sp_addon_links_seeded_labels_forever"))
        defaults.set([old, mine], forKey: "sp_addon_links_forever")
        sp_addon_links_seed(defaults, "forever")
        XCTAssertEqual(defaults.stringArray(forKey: "sp_addon_links_seeded_labels_forever"), offered)
        let links = try XCTUnwrap(defaults.array(forKey: "sp_addon_links_forever") as? [[String: Any]])
        XCTAssertEqual(links.count, 2)
        XCTAssertEqual(links[0]["url"] as? String, "https://edge.forgecdn.net/files/10404/261/HealBot_26.12.18.zip")
        XCTAssertEqual(links[0]["file"] as? String, "HealBot_26.12.18.zip")
        XCTAssertEqual(links[0]["names"] as? [String], ["HealBot", "HealBot_ExtraSkins", "HealBot_Tips"])
        XCTAssertEqual(links[0]["enabled"] as? Bool, false, "off stays off")
        XCTAssertNil(links[0]["status"])
        XCTAssertEqual(links[1]["url"] as? String, mine["url"] as? String, "a link of the person's own is left alone")
    }

    func testEarlierPinsCachesAreDeleted() throws {
        let fm = FileManager.default
        let cache = root.appending(path: "cache"), game = root.appending(path: "game")
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        let zip = cache.appending(path: "QuestieDB-1.1.13-all.zip")
        let record = cache.appending(path: "QuestieDB-1.1.13-all.zip.game.installed")
        try Data("zip".utf8).write(to: zip)
        try Data("record".utf8).write(to: record)
        let everything = Set(sp_addon_catalog("forever"))
        let none: SPFetch = { _, _, _ in nil }
        _ = sp_default_addons_place(cache.path, game.path, "forever", everything, [], none, NSMutableDictionary())
        XCTAssertFalse(fm.fileExists(atPath: zip.path) || fm.fileExists(atPath: record.path))
    }
}
