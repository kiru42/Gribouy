import AppKit
import ScreenCaptureKit

enum ScreenCapture {
    enum Failure: Error { case notAllowed, noDisplay }

    /// Captures one display at full resolution.
    static func image(of screen: NSScreen, includesDrawings: Bool) async throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { throw Failure.notAllowed }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { throw Failure.noDisplay }
        let own = includesDrawings ? [] : content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = Int(screen.frame.width * screen.backingScaleFactor)
        configuration.height = Int(screen.frame.height * screen.backingScaleFactor)
        configuration.showsCursor = false
        configuration.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    static func save(_ image: CGImage, in folder: URL) throws -> URL {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return try save(png, type: "png", in: folder)
    }

    /// Named after the date, and never over another file.
    static func save(_ data: Data, type: String, in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = "Gribouy \(formatter.string(from: Date()))"
        var url = folder.appending(path: base + "." + type), n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appending(path: "\(base) (\(n)).\(type)")
            n += 1
        }
        try data.write(to: url, options: .atomic)
        return url
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID { deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0 }

    private static var knownUUIDs: [CGDirectDisplayID: String] = [:]

    /// Stays the same after a restart or when the display is plugged in again.
    var uuid: String {
        // macOS can fail to answer while displays change. Another name would hide the drawings of this screen.
        guard let id = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return Self.knownUUIDs[displayID] ?? "\(displayID)" }
        let uuid = CFUUIDCreateString(nil, id) as String
        Self.knownUUIDs[displayID] = uuid
        return uuid
    }
}
