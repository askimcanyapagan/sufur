import Foundation

/// Asks GitHub for the newest published version. Sends nothing about the user or the computer.
public enum UpdateCheck {
    public static let releasesPage = URL(string: "https://github.com/askimcanyapagan/sufur/releases")!
    static let feed = URL(string: "https://api.github.com/repos/askimcanyapagan/sufur/releases?per_page=20")!

    struct Release: Decodable {
        let tag_name: String
        let draft: Bool
    }

    /// The newest version if it is newer than `current`, else nil.
    public static func newerVersion(than current: String) async throws -> String? {
        try await newerVersion(than: current, feed: feed)
    }

    static func newerVersion(than current: String, feed: URL) async throws -> String? {
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
        return try newerVersion(than: current, in: data)
    }

    static func newerVersion(than current: String, in data: Data) throws -> String? {
        let versions = try JSONDecoder().decode([Release].self, from: data)
            .filter { !$0.draft }.compactMap { numbers($0.tag_name) }
        // Without a single readable version there is no basis for saying "up to date".
        guard let newest = versions.max(by: isOlder), let current = numbers(current) else {
            throw URLError(.cannotParseResponse)
        }
        return isOlder(current, newest) ? newest.map(String.init).joined(separator: ".") : nil
    }

    /// False when either text is not a plain version.
    public static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        guard let candidate = numbers(candidate), let current = numbers(current) else { return false }
        return isOlder(current, candidate)
    }

    /// At most one automatic check a day; a clock that was set back does not block it.
    public static func isDue(last: Date?, now: Date = Date()) -> Bool {
        guard let last else { return true }
        return last > now || now.timeIntervalSince(last) >= 24 * 60 * 60
    }

    /// "v1.2.0" → [1, 2, 0]; nil for anything that is not a plain version.
    static func numbers(_ version: String) -> [Int]? {
        let text = version.hasPrefix("v") ? String(version.dropFirst()) : version
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let values = parts.compactMap { UInt16($0).map(Int.init) }
        return values.count == parts.count ? values : nil
    }

    static func isOlder(_ a: [Int], _ b: [Int]) -> Bool {
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }
}
