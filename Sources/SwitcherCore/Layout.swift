import CoreGraphics
import Foundation

/// Sizes from GNOME Shell's theme (`_switcher-popup.scss`, `_common.scss`) and `altTab.js`,
/// in points. All layout uses a top-left origin, like GNOME.
public struct SwitcherMetrics: Equatable, Sendable {
    public var panelPadding: CGFloat = 12          // $base_padding * 2
    public var panelRadius: CGFloat = 28           // $modal_radius + $switcher_padding
    public var itemSpacing: CGFloat = 12           // .switcher-list-item-container spacing
    public var itemPadding: CGFloat = 6            // %tile padding
    public var itemRadius: CGFloat = 16            // %tile border-radius
    public var iconLabelSpacing: CGFloat = 6       // %tile spacing
    public var labelHeight: CGFloat = 18           // one line of the label font
    public var popupSpacing: CGFloat = 24          // .switcher-popup spacing (app list → thumbnails)
    public var thumbnailSize: CGFloat = 256        // THUMBNAIL_DEFAULT_SIZE
    public var thumbnailBoxPadding: CGFloat = 2    // .thumbnail-box padding
    public var thumbnailLabelSpacing: CGFloat = 6  // .thumbnail-box spacing
    public var thumbnailRadius: CGFloat = 8        // .thumbnail border-radius
    public var arrowWidth: CGFloat = 8             // 2 × floor(padding / 3)
    public var arrowHeight: CGFloat = 4            // floor(padding / 3)
    public var iconSizes: [CGFloat] = [96, 64, 48, 32, 22]  // baseIconSizes
    /// Gap kept between a panel and the screen's left/right edges (GNOME uses 0; on macOS a
    /// panel touching the bezel looks broken).
    public var screenMargin: CGFloat = 16
    /// Preview box widths for the window-tile layout; boxes are 4:3. GNOME's window switcher uses
    /// 128 px squares (WINDOW_PREVIEW_SIZE); a landscape box suits macOS's mostly wide windows.
    public var windowPreviewMaxWidth: CGFloat = 160
    public var windowPreviewMinWidth: CGFloat = 64

    public init() {}

    public static let gnome = SwitcherMetrics()

    /// Side of the square item box for an icon size.
    public func itemSide(icon: CGFloat) -> CGFloat {
        icon + 2 * itemPadding + iconLabelSpacing + labelHeight
    }
}

/// What the three panels have in common: a row of items in a panel, scrolled sideways when wider
/// than the screen.
public protocol StripLayout {
    /// Panel frame in the container's coordinates.
    var panelFrame: CGRect { get }
    /// Item frames relative to the panel's content origin, before scrolling.
    var itemFrames: [CGRect] { get }
    var contentWidth: CGFloat { get }
    var viewportWidth: CGFloat { get }
}

extension StripLayout {
    public var isScrollable: Bool { contentWidth > viewportWidth + 0.5 }

    /// Scroll offset that keeps item `index` fully visible, starting from `current`.
    public func scrollOffset(revealing index: Int, current: CGFloat) -> CGFloat {
        guard isScrollable, itemFrames.indices.contains(index) else { return 0 }
        let frame = itemFrames[index]
        var offset = current
        if frame.minX < offset { offset = frame.minX }
        if frame.maxX > offset + viewportWidth { offset = frame.maxX - viewportWidth }
        return min(max(0, offset), contentWidth - viewportWidth)
    }

    /// The item under `point` (container coordinates), if it is in the visible part of the row.
    public func itemIndex(at point: CGPoint, scroll: CGFloat, padding: CGFloat) -> Int? {
        let viewport = CGRect(x: panelFrame.minX + padding, y: panelFrame.minY,
                              width: viewportWidth, height: panelFrame.height)
        guard viewport.contains(point) else { return nil }
        let origin = CGPoint(x: panelFrame.minX + padding - scroll, y: panelFrame.minY + padding)
        return itemFrames.firstIndex { $0.offsetBy(dx: origin.x, dy: origin.y).contains(point) }
    }
}

/// Geometry of the app list panel (`AppSwitcher` + `SwitcherPopup.vfunc_allocate`).
public struct AppStripLayout: StripLayout, Equatable, Sendable {
    public var iconSize: CGFloat
    public var itemSide: CGFloat
    /// Panel frame in the container's coordinates.
    public var panelFrame: CGRect
    /// Item frames relative to the panel's content origin, before scrolling.
    public var itemFrames: [CGRect]
    public var contentWidth: CGFloat
    public var viewportWidth: CGFloat

    /// Picks the largest icon size whose row fits the screen, then centers the panel.
    public static func compute(itemCount n: Int, in screenBounds: CGRect, metrics m: SwitcherMetrics = .gnome) -> AppStripLayout {
        let bounds = screenBounds.insetBy(dx: min(m.screenMargin, screenBounds.width / 4), dy: 0)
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
        let content = side * CGFloat(count) + m.itemSpacing * CGFloat(max(count - 1, 0))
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

/// Geometry of the window thumbnail panel under the app list (`ThumbnailSwitcher`).
public struct ThumbStripLayout: StripLayout, Equatable, Sendable {
    public var panelFrame: CGRect
    /// Item frames relative to the panel's content origin, before scrolling.
    public var itemFrames: [CGRect]
    /// The box each thumbnail is fitted into, relative to its item frame.
    public var thumbnailBox: CGRect
    /// The title line, relative to its item frame.
    public var labelBox: CGRect
    public var contentWidth: CGFloat
    public var viewportWidth: CGFloat

    /// Centers the panel under `anchorX` (the selected icon's center), keeps it on screen, and
    /// shrinks thumbnails when there is not enough room below `top`.
    public static func compute(itemCount n: Int, anchorX: CGFloat, top: CGFloat, in screenBounds: CGRect,
                               metrics m: SwitcherMetrics = .gnome) -> ThumbStripLayout {
        let bounds = screenBounds.insetBy(dx: min(m.screenMargin, screenBounds.width / 4), dy: 0)
        let inset = m.itemPadding + m.thumbnailBoxPadding
        let chrome = 2 * m.panelPadding + 2 * inset + m.thumbnailLabelSpacing + m.labelHeight
        let binHeight = floor(max(32, min(m.thumbnailSize, bounds.maxY - top - chrome)))
        let itemWidth = m.thumbnailSize + 2 * inset
        let itemHeight = binHeight + m.thumbnailLabelSpacing + m.labelHeight + 2 * inset
        let count = max(n, 0)
        let content = itemWidth * CGFloat(count) + m.itemSpacing * CGFloat(max(count - 1, 0))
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

/// Fits a `size` into `box` keeping its aspect ratio, never scaling up (GNOME's `_createWindowClone`).
public func aspectFit(_ size: CGSize, in box: CGRect) -> CGRect {
    guard size.width > 0, size.height > 0 else { return box }
    let scale = min(1, box.width / size.width, box.height / size.height)
    let w = size.width * scale
    let h = size.height * scale
    return CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
}

/// Geometry of the window-tile layout (GNOME's `WindowSwitcher`): one tile per window, each a
/// preview with the app's icon in its corner, and a single line under the row with the title of
/// the selected window.
public struct WindowStripLayout: StripLayout, Equatable, Sendable {
    public var previewSize: CGSize
    public var panelFrame: CGRect
    /// Tile frames relative to the panel's content origin, before scrolling.
    public var itemFrames: [CGRect]
    /// The preview box, relative to a tile.
    public var previewBox: CGRect
    /// The title line, relative to the panel's content origin (not scrolled).
    public var titleBox: CGRect
    public var contentWidth: CGFloat
    public var viewportWidth: CGFloat

    /// Space between the row and the title line.
    public static let titleSpacing: CGFloat = 8
    /// The panel never gets narrower than this, so a short row still has room for a title.
    public static let minimumContentWidth: CGFloat = 360

    /// Makes the previews as large as fits the screen (within the metrics' bounds), then centers
    /// the panel. Below the minimum size the row scrolls.
    public static func compute(itemCount n: Int, in screenBounds: CGRect, metrics m: SwitcherMetrics = .gnome) -> WindowStripLayout {
        let bounds = screenBounds.insetBy(dx: min(m.screenMargin, screenBounds.width / 4), dy: 0)
        let available = max(0, bounds.width - 2 * m.panelPadding)
        let count = max(n, 0)
        func rowWidth(_ preview: CGSize) -> CGFloat {
            (preview.width + 2 * m.itemPadding) * CGFloat(count) + m.itemSpacing * CGFloat(max(count - 1, 0))
        }
        let fitting = count == 0 ? m.windowPreviewMaxWidth
            : floor((available - m.itemSpacing * CGFloat(count - 1)) / CGFloat(count) - 2 * m.itemPadding)
        // Even widths keep the 4:3 height whole.
        let previewWidth = 2 * floor(min(m.windowPreviewMaxWidth, max(m.windowPreviewMinWidth, fitting)) / 2)
        let preview = CGSize(width: previewWidth, height: round(previewWidth * 0.75))

        let itemWidth = preview.width + 2 * m.itemPadding
        let itemHeight = preview.height + 2 * m.itemPadding
        let content = rowWidth(preview)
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
