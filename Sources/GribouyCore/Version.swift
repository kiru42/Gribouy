import Foundation

/// 1.10.2, with or without a leading "v".
public struct Version: Comparable, CustomStringConvertible, Sendable {
    public let numbers: [Int]

    public init?(_ text: String) {
        let parts = (text.hasPrefix("v") ? text.dropFirst() : Substring(text)).split(separator: ".", omittingEmptySubsequences: false)
        let values = parts.compactMap { $0.count < 9 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        guard (1...4).contains(parts.count), values.count == parts.count else { return nil }
        numbers = values
    }

    public var description: String { numbers.map(String.init).joined(separator: ".") }

    private var padded: [Int] { numbers + Array(repeating: 0, count: 4 - numbers.count) }
    public static func == (a: Version, b: Version) -> Bool { a.padded == b.padded }
    public static func < (a: Version, b: Version) -> Bool { a.padded.lexicographicallyPrecedes(b.padded) }

    /// The version in GitHub's description of the latest release.
    public static func latest(fromRelease json: Data) -> Version? {
        struct Release: Decodable { let tag_name: String }
        return (try? JSONDecoder().decode(Release.self, from: json)).flatMap { Version($0.tag_name) }
    }
}
