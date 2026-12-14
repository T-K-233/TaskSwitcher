import CoreGraphics
import Foundation

public struct SwitcherMetrics: Equatable, Sendable {
    public var panelPadding: CGFloat = 12
    public var panelRadius: CGFloat = 28
    public var itemSpacing: CGFloat = 12
    public var itemPadding: CGFloat = 6
    public var itemRadius: CGFloat = 16
    public var iconLabelSpacing: CGFloat = 6
    public var labelHeight: CGFloat = 18
    public var popupSpacing: CGFloat = 24
    public var thumbnailSize: CGFloat = 256
    public var thumbnailBoxPadding: CGFloat = 2
    public var thumbnailLabelSpacing: CGFloat = 6
    public var thumbnailRadius: CGFloat = 8
    public var arrowWidth: CGFloat = 8
    public var arrowHeight: CGFloat = 4
    public var iconSizes: [CGFloat] = [96, 64, 48, 32, 22]
    public var screenMargin: CGFloat = 16
    public var windowPreviewMaxWidth: CGFloat = 160
    public var windowPreviewMinWidth: CGFloat = 64
    public var windowPreviewHeightToWidth: CGFloat = 0.75
    public var minimumThumbnailHeight: CGFloat = 32

    public init() {}

    public static let gnome = SwitcherMetrics()

    public func itemSide(icon: CGFloat) -> CGFloat {
        icon + 2 * itemPadding + iconLabelSpacing + labelHeight
    }

    func usableBounds(of screenBounds: CGRect) -> CGRect {
        screenBounds.insetBy(dx: min(screenMargin, screenBounds.width / 4), dy: 0)
    }
}

private let subpixelTolerance: CGFloat = 0.5

private func rowWidth(itemWidth: CGFloat, count: Int, spacing: CGFloat) -> CGFloat {
    itemWidth * CGFloat(count) + spacing * CGFloat(max(count - 1, 0))
}

private func roundedDownToEven(_ value: CGFloat) -> CGFloat {
    2 * floor(value / 2)
}

public protocol StripLayout {
    var panelFrame: CGRect { get }
    var itemFrames: [CGRect] { get }
    var contentWidth: CGFloat { get }
    var viewportWidth: CGFloat { get }
}

extension StripLayout {
    public var isScrollable: Bool { contentWidth > viewportWidth + subpixelTolerance }

    public func scrollOffset(revealing index: Int, current: CGFloat) -> CGFloat {
        guard isScrollable, itemFrames.indices.contains(index) else { return 0 }
        let frame = itemFrames[index]
        var offset = current
        if frame.minX < offset { offset = frame.minX }
        if frame.maxX > offset + viewportWidth { offset = frame.maxX - viewportWidth }
        return min(max(0, offset), contentWidth - viewportWidth)
    }

    public func itemIndex(at point: CGPoint, scroll: CGFloat, padding: CGFloat) -> Int? {
        let viewport = CGRect(x: panelFrame.minX + padding, y: panelFrame.minY,
                              width: viewportWidth, height: panelFrame.height)
        guard viewport.contains(point) else { return nil }
        let origin = CGPoint(x: panelFrame.minX + padding - scroll, y: panelFrame.minY + padding)
        return itemFrames.firstIndex { $0.offsetBy(dx: origin.x, dy: origin.y).contains(point) }
    }
}

public struct AppStripLayout: StripLayout, Equatable, Sendable {
    public var iconSize: CGFloat
    public var itemSide: CGFloat
    public var panelFrame: CGRect
    public var itemFrames: [CGRect]
    public var contentWidth: CGFloat
    public var viewportWidth: CGFloat

    public static func compute(itemCount n: Int, in screenBounds: CGRect, metrics m: SwitcherMetrics = .gnome) -> AppStripLayout {
        let bounds = m.usableBounds(of: screenBounds)
        let available = max(0, bounds.width - 2 * m.panelPadding)
        var icon = m.iconSizes.first ?? 96
        if n > 1 {
            for size in m.iconSizes {
                icon = size
                let width = m.itemSide(icon: size) * CGFloat(n) + m.itemSpacing * CGFloat(n - 1)
                if width <= available { break }
            }
        }
        let side = m.itemSide(icon: icon)
        let count = max(n, 0)
        let content = rowWidth(itemWidth: side, count: count, spacing: m.itemSpacing)
        let viewport = min(content, available)
        let width = viewport + 2 * m.panelPadding
        let height = side + 2 * m.panelPadding
        let x = bounds.minX + max(0, floor((bounds.width - width) / 2))
        let y = bounds.minY + floor((bounds.height - height) / 2)
        let frames = (0..<count).map {
            CGRect(x: CGFloat($0) * (side + m.itemSpacing), y: 0, width: side, height: side)
        }
        return AppStripLayout(
            iconSize: icon,
            itemSide: side,
            panelFrame: CGRect(x: x, y: y, width: width, height: height),
            itemFrames: frames,
            contentWidth: content,
            viewportWidth: viewport
        )
    }
}

public struct ThumbStripLayout: StripLayout, Equatable, Sendable {
    public var panelFrame: CGRect
    public var itemFrames: [CGRect]
    public var thumbnailBox: CGRect
    public var labelBox: CGRect
    public var contentWidth: CGFloat
    public var viewportWidth: CGFloat

    public static func compute(itemCount n: Int, anchorX: CGFloat, top: CGFloat, in screenBounds: CGRect,
                               metrics m: SwitcherMetrics = .gnome) -> ThumbStripLayout {
        let bounds = m.usableBounds(of: screenBounds)
        let inset = m.itemPadding + m.thumbnailBoxPadding
        let chrome = 2 * m.panelPadding + 2 * inset + m.thumbnailLabelSpacing + m.labelHeight
        let binHeight = floor(max(m.minimumThumbnailHeight, min(m.thumbnailSize, bounds.maxY - top - chrome)))
        let itemWidth = m.thumbnailSize + 2 * inset
        let itemHeight = binHeight + m.thumbnailLabelSpacing + m.labelHeight + 2 * inset
        let count = max(n, 0)
        let content = rowWidth(itemWidth: itemWidth, count: count, spacing: m.itemSpacing)
        let natural = content + 2 * m.panelPadding
        var x = max(bounds.minX, floor(anchorX - natural / 2))
        if x + natural > bounds.maxX { x = max(bounds.minX, bounds.maxX - natural) }
        let width = min(natural, bounds.width)
        let frames = (0..<count).map {
            CGRect(x: CGFloat($0) * (itemWidth + m.itemSpacing), y: 0, width: itemWidth, height: itemHeight)
        }
        return ThumbStripLayout(
            panelFrame: CGRect(x: x, y: top, width: width, height: itemHeight + 2 * m.panelPadding),
            itemFrames: frames,
            thumbnailBox: CGRect(x: inset, y: inset, width: m.thumbnailSize, height: binHeight),
            labelBox: CGRect(x: inset, y: inset + binHeight + m.thumbnailLabelSpacing,
                             width: m.thumbnailSize, height: m.labelHeight),
            contentWidth: content,
            viewportWidth: width - 2 * m.panelPadding
        )
    }
}

public func aspectFit(_ size: CGSize, in box: CGRect) -> CGRect {
    guard size.width > 0, size.height > 0 else { return box }
    let scale = min(1, box.width / size.width, box.height / size.height)
    let w = size.width * scale
    let h = size.height * scale
    return CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
}

public struct WindowStripLayout: StripLayout, Equatable, Sendable {
    public var previewSize: CGSize
    public var panelFrame: CGRect
    public var itemFrames: [CGRect]
    public var previewBox: CGRect
    public var titleBox: CGRect
    public var contentWidth: CGFloat
    public var viewportWidth: CGFloat
    public static let titleSpacing: CGFloat = 8
    public static let minimumContentWidth: CGFloat = 360

    public static func compute(itemCount n: Int, in screenBounds: CGRect, metrics m: SwitcherMetrics = .gnome) -> WindowStripLayout {
        let bounds = m.usableBounds(of: screenBounds)
        let available = max(0, bounds.width - 2 * m.panelPadding)
        let count = max(n, 0)
        let fitting = count == 0 ? m.windowPreviewMaxWidth
            : floor((available - m.itemSpacing * CGFloat(count - 1)) / CGFloat(count) - 2 * m.itemPadding)
        let previewWidth = roundedDownToEven(min(m.windowPreviewMaxWidth, max(m.windowPreviewMinWidth, fitting)))
        let preview = CGSize(width: previewWidth, height: round(previewWidth * m.windowPreviewHeightToWidth))
        let itemWidth = preview.width + 2 * m.itemPadding
        let itemHeight = preview.height + 2 * m.itemPadding
        let content = rowWidth(itemWidth: itemWidth, count: count, spacing: m.itemSpacing)
        let viewport = min(max(content, minimumContentWidth), available)
        let rowInset = max(0, floor((viewport - content) / 2))
        let width = viewport + 2 * m.panelPadding
        let height = itemHeight + titleSpacing + m.labelHeight + 2 * m.panelPadding
        let x = bounds.minX + max(0, floor((bounds.width - width) / 2))
        let y = bounds.minY + floor((bounds.height - height) / 2)
        return WindowStripLayout(
            previewSize: preview,
            panelFrame: CGRect(x: x, y: y, width: width, height: height),
            itemFrames: (0..<count).map {
                CGRect(x: rowInset + CGFloat($0) * (itemWidth + m.itemSpacing), y: 0, width: itemWidth, height: itemHeight)
            },
            previewBox: CGRect(x: m.itemPadding, y: m.itemPadding, width: preview.width, height: preview.height),
            titleBox: CGRect(x: 0, y: itemHeight + titleSpacing, width: viewport, height: m.labelHeight),
            contentWidth: content,
            viewportWidth: viewport
        )
    }
}
