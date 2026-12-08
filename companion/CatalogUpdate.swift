import CryptoKit
import Foundation

// Trust the public repository over GitHub HTTPS and only catalog commits that
// GitHub verifies as authored by Actions. Never fetch or run executable updates.
enum MenuCatalogFeed {
    private static let origin = "https://api.github.com/repos/AYangZi/dia-zh-patch"
    private static let branch = "companion-catalog"
    private static let path = MenuAliasCatalog.fileName
    private static let githubActions = 41898282
    private static let githubWebFlow = 19864447
    static let responseLimit = 32_768

    private struct Commit: Decodable {
        struct Account: Decodable { let id: Int }
        struct Body: Decodable {
            struct Verification: Decodable { let verified: Bool; let reason: String }
            let verification: Verification
        }
        let sha: String
        let author: Account?
        let committer: Account?
        let commit: Body
    }

    private struct File: Decodable {
        let type: String
        let path: String
        let sha: String
        let size: Int
        let encoding: String
        let content: String
    }

    static func retrieve(using fetch: (URL) async throws -> Data) async throws -> Data {
        func invalid() -> CocoaError { CocoaError(.fileReadCorruptFile) }
        let commits = URL(string: origin + "/commits?sha=\(branch)&path=\(path)&per_page=1")!
        let decoder = JSONDecoder()
        let history = try await fetch(commits)
        guard history.count <= responseLimit,
              let latest = try decoder.decode([Commit].self, from: history).first,
              latest.author?.id == githubActions,
              latest.committer.map({ [githubActions, githubWebFlow].contains($0.id) }) == true,
              latest.commit.verification.verified, latest.commit.verification.reason == "valid",
              latest.sha.utf8.count == 40,
              latest.sha.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw invalid() }
        let url = URL(string: origin + "/contents/\(path)?ref=\(latest.sha)")!
        let response = try await fetch(url)
        guard response.count <= responseLimit else { throw invalid() }
        let file = try decoder.decode(File.self, from: response)
        guard file.type == "file", file.path == path, file.encoding == "base64",
              (1...MenuAliasCatalog.byteLimit).contains(file.size),
              let data = Data(base64Encoded: file.content.replacingOccurrences(of: "\n", with: "")),
              data.count == file.size else { throw invalid() }
        // GitHub REST identifies the payload with the Git blob hash.
        var object = Data("blob \(data.count)\0".utf8)
        object.append(data)
        let objectID = Insecure.SHA1.hash(data: object).map { String(format: "%02x", Int($0)) }.joined()
        guard objectID == file.sha else { throw invalid() }
        return data
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func download() async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        return try await retrieve { url in
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("DiaZhCompanion", forHTTPHeaderField: "User-Agent")
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url,
                  http.expectedContentLength <= Int64(responseLimit)
            else { throw URLError(.badServerResponse) }
            var data = Data()
            for try await byte in bytes {
                guard data.count < responseLimit else { throw URLError(.dataLengthExceedsMaximum) }
                data.append(byte)
            }
            return data
        }
    }
}

struct MenuCatalogCache {
    let url: URL

    static var user: MenuCatalogCache {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return MenuCatalogCache(url: directory
            .appendingPathComponent("DiaZhPatch/menu-companion", isDirectory: true)
            .appendingPathComponent(MenuAliasCatalog.fileName))
    }

    func load(over bundled: MenuRules) -> MenuRules {
        guard let data = try? MenuRules.catalogData(at: url), let cached = try? bundled.withCatalog(data),
              cached.catalogRevision > bundled.catalogRevision else { return bundled }
        return cached
    }

    func accept(_ data: Data, over current: MenuRules) throws -> MenuRules? {
        let updated = try current.withCatalog(data)
        guard updated.catalogRevision > current.catalogRevision else { return nil }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
        return updated
    }
}
