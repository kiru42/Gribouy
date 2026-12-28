import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A pasted picture, decoded once. Its name on disk is the digest of its content.
public final class FigureImage: Sendable, Equatable {
    /// Larger pictures are reduced: they would only cost memory on screen.
    static let maxSide = 4096
    static let maxBytes = 100_000_000

    public let id: String
    public let data: Data
    public let picture: CGImage
    public var size: CGSize { CGSize(width: picture.width, height: picture.height) }

    /// Any format macOS can read. Returns nil for anything else.
    public init?(data original: Data) {
        guard original.count <= Self.maxBytes, let source = CGImageSourceCreateWithData(original as CFData, nil), CGImageSourceGetCount(source) > 0,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return nil }
        let isUpright = (info[kCGImagePropertyOrientation] as? Int ?? 1) == 1
        let type = CGImageSourceGetType(source) as String?
        let isCompact = type == UTType.png.identifier || type == UTType.jpeg.identifier
        let now = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        if isUpright, isCompact, max(width, height) <= Self.maxSide {
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, now) else { return nil }
            (picture, data) = (image, original)
        } else {
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                           kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: min(Self.maxSide, max(width, height))] as CFDictionary
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options), let encoded = Self.encode(image) else { return nil }
            (picture, data) = (image, encoded)
        }
        id = SHA256.hash(data: data).map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
    }

    private static func encode(_ image: CGImage) -> Data? {
        let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, (isOpaque ? UTType.jpeg : .png).identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? result as Data : nil
    }

    static func isID(_ text: String) -> Bool { text.utf8.count == 64 && text.allSatisfy { $0.isASCII && $0.isHexDigit } }

    public static func == (a: FigureImage, b: FigureImage) -> Bool { a.id == b.id }
}
