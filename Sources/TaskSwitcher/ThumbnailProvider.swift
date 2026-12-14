import AppKit
import os
import ScreenCaptureKit

final class ThumbnailProvider {
    private static let freshCaptureAge: TimeInterval = 2
    private static let windowListReuseAge: TimeInterval = 1

    private let log = Logger(subsystem: "app.taskswitcher.TaskSwitcher", category: "previews")

    struct Thumbnail {
        let image: CGImage
        let pointSize: CGSize
        let captured: Date
    }

    private var cache: [CGWindowID: Thumbnail] = [:]
    private var inFlight = Set<CGWindowID>()
    private var content: SCShareableContent?
    private var contentDate = Date.distantPast

    var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    @discardableResult
    func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    func thumbnail(for id: CGWindowID) -> Thumbnail? { cache[id] }

    func request(_ ids: [CGWindowID], maxSize: CGFloat, scale: CGFloat, onUpdate: @escaping () -> Void) {
        guard hasPermission else { return }
        let now = Date()
        let wanted = ids.filter { id in
            id != kCGNullWindowID && !inFlight.contains(id)
                && (cache[id].map { now.timeIntervalSince($0.captured) > Self.freshCaptureAge } ?? true)
        }
        guard !wanted.isEmpty else { return }
        inFlight.formUnion(wanted)
        Task { @MainActor in
            defer { self.inFlight.subtract(wanted) }
            guard let content = await self.shareableContent() else { return }
            let windows = content.windows.filter { wanted.contains($0.windowID) }
            await withTaskGroup(of: (CGWindowID, Thumbnail?).self) { group in
                for window in windows {
                    group.addTask { (window.windowID, await Self.capture(window, maxSize: maxSize, scale: scale)) }
                }
                for await (id, thumbnail) in group {
                    if let thumbnail { self.cache[id] = thumbnail }
                }
            }
            onUpdate()
        }
    }

    func retainOnly(_ ids: Set<CGWindowID>) {
        cache = cache.filter { ids.contains($0.key) }
    }

    @MainActor
    private func shareableContent() async -> SCShareableContent? {
        if let content, Date().timeIntervalSince(contentDate) < Self.windowListReuseAge { return content }
        do {
            let fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            content = fresh
            contentDate = Date()
            return fresh
        } catch {
            log.error("ScreenCaptureKit window list failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func capture(_ window: SCWindow, maxSize: CGFloat, scale: CGFloat) async -> Thumbnail? {
        let frame = window.frame
        guard frame.width >= 1, frame.height >= 1 else { return nil }
        let fit = min(1, maxSize / frame.width, maxSize / frame.height)
        let pointSize = CGSize(width: frame.width * fit, height: frame.height * fit)
        let configuration = SCStreamConfiguration()
        configuration.width = max(1, Int(pointSize.width * scale))
        configuration.height = max(1, Int(pointSize.height * scale))
        configuration.showsCursor = false
        configuration.scalesToFit = true
        configuration.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) else {
            return nil
        }
        return Thumbnail(image: image, pointSize: pointSize, captured: Date())
    }
}
