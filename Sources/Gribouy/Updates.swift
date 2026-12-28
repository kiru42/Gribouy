import AppKit
import GribouyCore

/// Asks GitHub for the latest version. Nothing is sent about the user or the Mac, and nothing at all
/// unless they ask for it, once or every day.
enum Updates {
    static let downloadPage = URL(string: "https://github.com/kiru42/Gribouy/releases/latest")!
    static let interval: TimeInterval = 24 * 3600
    private static let api = URL(string: "https://api.github.com/repos/kiru42/Gribouy/releases/latest")!

    static var current: Version { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(Version.init) ?? Version("0")! }

    static func latest() async throws -> Version {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(from: api)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let version = Version.latest(fromRelease: data) else { throw URLError(.badServerResponse) }
        return version
    }
}
