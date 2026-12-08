import CryptoKit
import Foundation

@main
struct CompanionCatalogTest {
    static func data(_ object: Any) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }

    static func expectFailure(_ block: () throws -> Void) {
        do { try block() } catch { return }
        preconditionFailure("Invalid catalog was accepted")
    }

    static func expectDownloadFailure(_ block: () async throws -> Void) async {
        do { try await block() } catch { return }
        preconditionFailure("Untrusted catalog download was accepted")
    }

    static func responses(for payload: Data, verified: Bool = true, author: Int = 41898282,
                          corrupt: Bool = false) -> (String, Data, Data) {
        let id = String(repeating: "a", count: 40)
        let history = data([[
            "sha": id, "author": ["id": author], "committer": ["id": 19864447],
            "commit": ["verification": ["verified": verified, "reason": verified ? "valid" : "unsigned"]]
        ]])
        var object = Data("blob \(payload.count)\0".utf8)
        object.append(payload)
        let sha = Insecure.SHA1.hash(data: object).map { String(format: "%02x", Int($0)) }.joined()
        let file = data(["type": "file", "path": MenuAliasCatalog.fileName,
                         "size": payload.count, "encoding": "base64",
                         "content": payload.base64EncodedString(), "sha": corrupt ? id : sha])
        return (id, history, file)
    }

    static func main() async throws {
        let resources = URL(fileURLWithPath: CommandLine.arguments[1])
        let bundled = try MenuRules(directory: resources)
        let staged = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: staged) }
        let cache = MenuCatalogCache(url: staged.appendingPathComponent(MenuAliasCatalog.fileName))
        let revision = bundled.catalogRevision + 1
        let rename = ["group": "View", "command": "Refresh", "label": "Refresh Current Tab"]
        let update = data(["schema": 1, "revision": revision, "aliases": [rename]])
        let (sha, commit, blob) = responses(for: update)
        let origin = "https://api.github.com/repos/AYangZi/dia-zh-patch"
        var urls = [String]()
        let download = try await MenuCatalogFeed.retrieve { url in
            urls.append(url.absoluteString)
            return urls.count == 1 ? commit : blob
        }
        precondition(urls == [
            origin + "/commits?sha=companion-catalog&path=menu-catalog-v1.json&per_page=1",
            origin + "/contents/menu-catalog-v1.json?ref=" + sha
        ])
        precondition(download == update)
        guard let applied = try cache.accept(download, over: bundled) else { preconditionFailure("No refresh") }
        let commandR = MenuShortcut(key: "r", modifiers: 0)
        precondition(bundled.command(group: "View", label: "Refresh Current Tab", shortcut: commandR) == nil)
        precondition(applied.command(group: "View", label: "Refresh Current Tab", shortcut: commandR)?.title == "刷新")
        precondition(cache.load(over: bundled).catalogRevision == revision)
        let downgrade = data(["schema": 1, "revision": revision - 1, "aliases": []])
        let skipped = try cache.accept(downgrade, over: applied)
        precondition(skipped == nil)
        expectFailure {
            _ = try cache.accept(data(["schema": 1, "revision": revision + 1, "aliases": [
                ["group": "History", "command": "Refresh", "label": "Refresh Current Tab"]
            ]]), over: applied)
        }
        expectFailure {
            _ = try cache.accept(data(["schema": 1, "revision": revision + 1, "aliases": [rename, rename]]), over: applied)
        }
        expectFailure {
            _ = try cache.accept(data(["schema": 1, "revision": revision + 1, "aliases": [
                ["group": "File", "command": "Close Tab", "label": "Close this tab"]
            ]]), over: applied)
        }
        expectFailure {
            _ = try cache.accept(data(["schema": 1, "revision": revision + 1, "aliases": [
                ["group": "View", "command": "Refresh", "label": "Zoom Out"]
            ]]), over: applied)
        }
        precondition(cache.load(over: bundled).catalogRevision == revision)
        try Data("truncated".utf8).write(to: cache.url)
        precondition(cache.load(over: bundled).catalogRevision == bundled.catalogRevision)
        await expectDownloadFailure {
            let (_, history, file) = responses(for: update, verified: false)
            _ = try await MenuCatalogFeed.retrieve { $0.path.hasSuffix("/commits") ? history : file }
        }
        await expectDownloadFailure {
            let (_, history, file) = responses(for: update, author: 99)
            _ = try await MenuCatalogFeed.retrieve { $0.path.hasSuffix("/commits") ? history : file }
        }
        await expectDownloadFailure {
            let (_, history, file) = responses(for: update, corrupt: true)
            _ = try await MenuCatalogFeed.retrieve { $0.path.hasSuffix("/commits") ? history : file }
        }
        await expectDownloadFailure {
            _ = try await MenuCatalogFeed.retrieve { _ in Data(count: MenuCatalogFeed.responseLimit + 1) }
        }
        await expectDownloadFailure {
            _ = try await MenuCatalogFeed.retrieve { _ in throw URLError(.notConnectedToInternet) }
        }
        print("PASS: catalog refresh, renamed commands, cache and rollback protections")
    }
}
