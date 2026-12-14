import AppKit
import SwitcherCore
import UniformTypeIdentifiers

protocol SwitcherViewDelegate: AnyObject {
    /// An item of the main row: an app icon, or a window tile in the window layout.
    func switcherViewHoverItem(_ index: Int)
    /// A thumbnail of the app layout's window list.
    func switcherViewHoverWindow(_ index: Int)
    func switcherViewClickItem(_ index: Int)
    func switcherViewClickWindow(_ index: Int)
    func switcherViewClickOutside()
    func switcherViewScroll(up: Bool)
}

struct ThumbnailImage {
    let image: CGImage
    let pointSize: CGSize
}

typealias ThumbnailLookup = (UInt32) -> ThumbnailImage?

/// Room around each panel for its drop shadow.
private let shadowMargin: CGFloat = 24

/// The full-screen content of the switcher panel (GNOME's `.switcher-popup` container): either the
/// app list centered on screen with the selected app's thumbnail list below it, or one row of
/// window tiles.
final class SwitcherRootView: NSView {
    weak var delegate: SwitcherViewDelegate?

    let theme = SwitcherTheme.ubuntu
    private(set) var metrics = SwitcherMetrics.gnome
    /// The area to center in, in view coordinates (the screen's visible frame).
    var layoutBounds: CGRect = .zero

    private let appStrip = AppStripView()
    private let thumbStrip = ThumbStripView()
    private let windowStrip = WindowStripView()
    private lazy var appPanel = makePanel(appStrip)
    private lazy var thumbPanel = makePanel(thumbStrip)
    private lazy var windowPanel = makePanel(windowStrip)
    private var windowLayout: WindowStripLayout?
    private var appLayout: AppStripLayout?
    private var thumbLayout: ThumbStripLayout?
    private var thumbsVisible = false
    private var thumbsFadeSerial = 0
    private var scrollAccumulator: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        metrics.labelHeight = theme.labelHeight
        addSubview(appPanel)
        addSubview(thumbPanel)
        addSubview(windowPanel)
        windowPanel.isHidden = true
        thumbPanel.isHidden = true
        thumbPanel.alphaValue = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func makePanel(_ strip: PanelStripView) -> PanelContainer {
        PanelContainer(strip: strip, cornerRadius: metrics.panelRadius, tint: theme.glassTint)
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Rendering

    func present(model: SwitcherModel, icons: [Int32: NSImage], thumbnails: @escaping ThumbnailLookup) {
        windowPanel.isHidden = true
        windowLayout = nil
        appPanel.isHidden = false
        let layout = AppStripLayout.compute(itemCount: model.apps.count, in: layoutBounds, metrics: metrics)
        let previousScroll = appLayout == layout ? appStrip.scroll : 0
        appLayout = layout
        appStrip.metrics = metrics
        appStrip.layout = layout
        appStrip.model = model
        appStrip.icons = icons
        appStrip.scroll = layout.scrollOffset(revealing: model.selectedIndex, current: previousScroll)
        appPanel.frame = layout.panelFrame.insetBy(dx: -shadowMargin, dy: -shadowMargin)
        appStrip.needsDisplay = true

        if model.thumbnailsVisible, let app = model.selectedApp, layout.itemFrames.indices.contains(model.selectedIndex) {
            let item = layout.itemFrames[model.selectedIndex]
            let anchorX = layout.panelFrame.minX + metrics.panelPadding + item.midX - appStrip.scroll
            let top = layout.panelFrame.maxY + metrics.popupSpacing
            let thumbs = ThumbStripLayout.compute(itemCount: app.windows.count, anchorX: anchorX, top: top,
                                                  in: layoutBounds, metrics: metrics)
            let sameApp = thumbsVisible && thumbStrip.app?.pid == app.pid
            thumbLayout = thumbs
            thumbStrip.metrics = metrics
            thumbStrip.layout = thumbs
            thumbStrip.app = app
            thumbStrip.icon = icons[app.pid]
            thumbStrip.highlight = model.thumbnailHighlight
            thumbStrip.thumbnails = thumbnails
            thumbStrip.scroll = thumbs.scrollOffset(revealing: model.thumbnailHighlight ?? 0,
                                                    current: sameApp ? thumbStrip.scroll : 0)
            thumbPanel.frame = thumbs.panelFrame.insetBy(dx: -shadowMargin, dy: -shadowMargin)
            thumbStrip.needsDisplay = true
            setThumbnailsVisible(true)
        } else {
            setThumbnailsVisible(false)
        }
    }

    func present(windows model: WindowSwitcherModel, icons: [Int32: NSImage], thumbnails: @escaping ThumbnailLookup) {
        appPanel.isHidden = true
        appLayout = nil
        setThumbnailsVisible(false)
        let layout = WindowStripLayout.compute(itemCount: model.tiles.count, in: layoutBounds, metrics: metrics)
        let previousScroll = windowLayout == layout ? windowStrip.scroll : 0
        windowLayout = layout
        windowPanel.isHidden = false
        windowStrip.metrics = metrics
        windowStrip.layout = layout
        windowStrip.model = model
        windowStrip.icons = icons
        windowStrip.thumbnails = thumbnails
        windowStrip.scroll = layout.scrollOffset(revealing: model.selectedIndex, current: previousScroll)
        windowPanel.frame = layout.panelFrame.insetBy(dx: -shadowMargin, dy: -shadowMargin)
        windowStrip.needsDisplay = true
    }

    /// A new thumbnail image arrived.
    func refreshThumbnails() {
        thumbStrip.needsDisplay = true
        windowStrip.needsDisplay = true
    }

    /// GNOME fades the thumbnail list in and out over 100 ms (THUMBNAIL_FADE_TIME).
    private func setThumbnailsVisible(_ visible: Bool) {
        guard visible != thumbsVisible else { return }
        thumbsVisible = visible
        thumbsFadeSerial += 1
        let serial = thumbsFadeSerial
        if visible { thumbPanel.isHidden = false }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.1
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            thumbPanel.animator().alphaValue = visible ? 1 : 0
        }, completionHandler: { [weak self] in
            guard let self, serial == self.thumbsFadeSerial, !visible else { return }
            self.thumbPanel.isHidden = true
            self.thumbLayout = nil
        })
    }

    /// Nearly invisible, but makes the whole screen catch clicks (click outside = cancel).
    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: 0.01).setFill()
        dirtyRect.fill()
    }

    // MARK: Hit testing

    /// The main-row item under `point`: an app icon or, in the window layout, a window tile.
    func itemIndex(at point: CGPoint) -> Int? {
        if let layout = windowLayout { return layout.itemIndex(at: point, scroll: windowStrip.scroll, padding: metrics.panelPadding) }
        return appLayout?.itemIndex(at: point, scroll: appStrip.scroll, padding: metrics.panelPadding)
    }

    func thumbnailIndex(at point: CGPoint) -> Int? {
        guard thumbsVisible else { return nil }
        return thumbLayout?.itemIndex(at: point, scroll: thumbStrip.scroll, padding: metrics.panelPadding)
    }

    private func isInsidePanels(_ point: CGPoint) -> Bool {
        if appLayout?.panelFrame.contains(point) == true { return true }
        if windowLayout?.panelFrame.contains(point) == true { return true }
        return thumbsVisible && thumbLayout?.panelFrame.contains(point) == true
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = itemIndex(at: point) {
            delegate?.switcherViewHoverItem(index)
        } else if let index = thumbnailIndex(at: point) {
            delegate?.switcherViewHoverWindow(index)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = itemIndex(at: point) {
            delegate?.switcherViewClickItem(index)
        } else if let index = thumbnailIndex(at: point) {
            delegate?.switcherViewClickWindow(index)
        } else if !isInsidePanels(point) {
            delegate?.switcherViewClickOutside()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if !isInsidePanels(convert(event.locationInWindow, from: nil)) { delegate?.switcherViewClickOutside() }
    }

    override func scrollWheel(with event: NSEvent) {
        var dy = event.scrollingDeltaY
        if event.isDirectionInvertedFromDevice { dy = -dy }
        guard event.hasPreciseScrollingDeltas else {
            if dy != 0 { delegate?.switcherViewScroll(up: dy > 0) }
            return
        }
        if event.phase == .began { scrollAccumulator = 0 }
        scrollAccumulator += dy
        let step: CGFloat = 30
        while abs(scrollAccumulator) >= step {
            let up = scrollAccumulator > 0
            delegate?.switcherViewScroll(up: up)
            scrollAccumulator -= up ? step : -step
        }
    }
}

// MARK: - Panels

/// Base of the three panel views. On the solid background a panel draws its own rounded rectangle
/// and shadow inside a margin; on Liquid Glass it fills a glass view edge to edge and draws only
/// its content. Subclasses draw their items; the panel, clipping and scroll arrows are drawn here.
class PanelStripView: NSView {
    /// Distance from the view's edge to the panel's edge.
    var inset: CGFloat = shadowMargin
    var drawsBackground = true
    var metrics = SwitcherMetrics.gnome
    var scroll: CGFloat = 0
    let theme = SwitcherTheme.ubuntu

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }  // the root view handles the mouse

    /// The layout to draw; nothing is drawn without one.
    var stripLayout: StripLayout? { nil }

    /// Draws the items. `origin` is where item frames start (scrolled); `viewport` is the visible
    /// part of the row, which drawing is clipped to.
    func drawItems(origin: CGPoint, viewport: CGRect) {}

    override func draw(_ dirtyRect: NSRect) {
        guard let layout = stripLayout else { return }
        let panel = bounds.insetBy(dx: inset, dy: inset)
        if drawsBackground {
            drawPanel(panel, theme: theme, metrics: metrics)
        } else {
            // On glass, a translucent layer that keeps the white labels readable.
            theme.glassScrim.setFill()
            NSBezierPath(roundedRect: panel, xRadius: metrics.panelRadius, yRadius: metrics.panelRadius).fill()
        }
        let viewport = CGRect(x: panel.minX + metrics.panelPadding, y: panel.minY,
                              width: layout.viewportWidth, height: panel.height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: viewport).addClip()
        drawItems(origin: CGPoint(x: viewport.minX - scroll, y: panel.minY + metrics.panelPadding), viewport: viewport)
        NSGraphicsContext.restoreGraphicsState()
        drawScrollArrows(panel: panel, layout: layout)
    }

    func fillSelection(_ frame: CGRect, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: frame, xRadius: metrics.itemRadius, yRadius: metrics.itemRadius).fill()
    }

    /// A window preview fitted into `box`, with rounded corners. Returns where it was drawn.
    @discardableResult
    func drawPreview(_ thumbnail: ThumbnailImage, in box: CGRect, fraction: CGFloat) -> CGRect {
        let rect = aspectFit(thumbnail.pointSize, in: box)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: rect, xRadius: metrics.thumbnailRadius, yRadius: metrics.thumbnailRadius).addClip()
        NSImage(cgImage: thumbnail.image, size: thumbnail.pointSize)
            .draw(in: rect, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: highQuality)
        NSGraphicsContext.restoreGraphicsState()
        return rect
    }

    func drawLabel(_ text: String, in rect: CGRect) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: text, attributes: [
            .font: theme.labelFont, .foregroundColor: theme.foreground, .paragraphStyle: paragraph,
        ]).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// Left/right arrows GNOME shows when a list is wider than the screen and can scroll.
    private func drawScrollArrows(panel: CGRect, layout: StripLayout) {
        guard layout.isScrollable else { return }
        let width = floor(metrics.panelPadding / 3)
        let rect = CGRect(x: 0, y: panel.midY - width, width: width, height: width * 2)
        if scroll > 0.5 {
            drawArrow(in: rect.offsetBy(dx: panel.minX + metrics.panelPadding / 2 - width / 2, dy: 0),
                      pointing: .minX, color: theme.arrowBright)
        }
        if scroll < layout.contentWidth - layout.viewportWidth - 0.5 {
            drawArrow(in: rect.offsetBy(dx: panel.maxX - metrics.panelPadding / 2 - width / 2, dy: 0),
                      pointing: .maxX, color: theme.arrowBright)
        }
    }
}

private let highQuality: [NSImageRep.HintKey: Any] = [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)]

/// Holds one panel: on macOS 26 and later an `NSGlassEffectView` with the panel view as its
/// content, otherwise the panel view itself drawing the solid background. Its frame always includes
/// the shadow margin, so the root view lays out both looks the same way.
final class PanelContainer: NSView {
    let strip: PanelStripView
    private let glassView: NSView?

    init(strip: PanelStripView, cornerRadius: CGFloat, tint: NSColor) {
        self.strip = strip
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            glass.tintColor = tint
            glass.contentView = strip
            strip.inset = 0
            strip.drawsBackground = false
            glassView = glass
        } else {
            glassView = nil
        }
        super.init(frame: .zero)
        addSubview(glassView ?? strip)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if let glassView {
            glassView.frame = bounds.insetBy(dx: shadowMargin, dy: shadowMargin)
            strip.frame = glassView.bounds
        } else {
            strip.frame = bounds
        }
    }
}

/// Draws an OSD panel: rounded rectangle, 1 px faint border, soft drop shadow (`%osd_panel`).
private func drawPanel(_ rect: CGRect, theme: SwitcherTheme, metrics: SwitcherMetrics) {
    let path = NSBezierPath(roundedRect: rect, xRadius: metrics.panelRadius, yRadius: metrics.panelRadius)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = theme.shadow
    shadow.shadowOffset = NSSize(width: 0, height: -8)  // box-shadow: 0 8px 8px
    shadow.shadowBlurRadius = 8
    shadow.set()
    theme.panelBackground.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5),
                              xRadius: metrics.panelRadius - 0.5, yRadius: metrics.panelRadius - 0.5)
    border.lineWidth = 1
    theme.panelBorder.setStroke()
    border.stroke()
}

/// A filled triangle with a 1 px outline (`SwitcherPopup.drawArrow`).
private func drawArrow(in rect: CGRect, pointing side: NSRectEdge, color: NSColor) {
    let path = NSBezierPath()
    switch side {
    case .maxY:  // down, in a flipped view
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.line(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.line(to: CGPoint(x: rect.minX, y: rect.minY))
    case .minX:
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.line(to: CGPoint(x: rect.minX, y: rect.midY))
        path.line(to: CGPoint(x: rect.maxX, y: rect.minY))
    default:
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.line(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.line(to: CGPoint(x: rect.minX, y: rect.maxY))
    }
    path.close()
    path.lineWidth = 1
    color.setStroke()
    color.setFill()
    path.stroke()
    path.fill()
}

/// The row of app icons with their names.
final class AppStripView: PanelStripView {
    var layout: AppStripLayout?
    var model: SwitcherModel?
    var icons: [Int32: NSImage] = [:]

    override var stripLayout: StripLayout? { model == nil ? nil : layout }

    override func drawItems(origin: CGPoint, viewport: CGRect) {
        guard let layout, let model else { return }
        let iconSize = layout.iconSize
        for (index, app) in model.apps.enumerated() where layout.itemFrames.indices.contains(index) {
            let frame = layout.itemFrames[index].offsetBy(dx: origin.x, dy: origin.y)
            if index == model.selectedIndex {
                fillSelection(frame, model.appHighlightStyle == .selected ? theme.selectedFill : theme.outlinedFill)
            }
            let iconRect = CGRect(x: frame.midX - iconSize / 2, y: frame.minY + metrics.itemPadding,
                                  width: iconSize, height: iconSize)
            (icons[app.pid] ?? NSWorkspace.shared.icon(for: .application))
                .draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: highQuality)
            drawLabel(app.name, in: CGRect(x: frame.minX + metrics.itemPadding, y: iconRect.maxY + metrics.iconLabelSpacing,
                                           width: frame.width - 2 * metrics.itemPadding, height: metrics.labelHeight))
            let arrow = model.arrowState(for: index)
            if arrow != .hidden {
                let rect = CGRect(x: floor(frame.midX - metrics.arrowWidth / 2), y: frame.maxY + metrics.arrowHeight,
                                  width: metrics.arrowWidth, height: metrics.arrowHeight)
                drawArrow(in: rect, pointing: .maxY, color: arrow == .bright ? theme.arrowBright : theme.arrowDim)
            }
        }
    }
}

/// The window previews of the selected app, with their titles.
final class ThumbStripView: PanelStripView {
    var layout: ThumbStripLayout?
    var app: AppItem?
    var icon: NSImage?
    var highlight: Int?
    var thumbnails: ThumbnailLookup = { _ in nil }

    override var stripLayout: StripLayout? { app == nil ? nil : layout }

    override func drawItems(origin: CGPoint, viewport: CGRect) {
        guard let layout, let app else { return }
        for (index, window) in app.windows.enumerated() where layout.itemFrames.indices.contains(index) {
            let frame = layout.itemFrames[index].offsetBy(dx: origin.x, dy: origin.y)
            if index == highlight { fillSelection(frame, theme.selectedFill) }
            let box = layout.thumbnailBox.offsetBy(dx: frame.minX, dy: frame.minY)
            let fraction: CGFloat = window.isMinimized ? 0.6 : 1
            if let thumbnail = thumbnails(window.id) {
                drawPreview(thumbnail, in: box, fraction: fraction)
            } else {
                // No preview (no Screen Recording permission, minimized, or another Space).
                let side = min(96, box.height * 0.6)
                let rect = CGRect(x: box.midX - side / 2, y: box.midY - side / 2, width: side, height: side)
                (icon ?? NSWorkspace.shared.icon(for: .application))
                    .draw(in: rect, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: nil)
            }
            drawLabel(window.title.isEmpty ? app.name : window.title,
                      in: layout.labelBox.offsetBy(dx: frame.minX, dy: frame.minY))
        }
    }
}

/// One tile per window (GNOME's `WindowSwitcher` in its default "both" mode): the window preview
/// with the app's icon in its bottom-right corner, and the selected window's title under the row.
final class WindowStripView: PanelStripView {
    var layout: WindowStripLayout?
    var model: WindowSwitcherModel?
    var icons: [Int32: NSImage] = [:]
    var thumbnails: ThumbnailLookup = { _ in nil }

    override var stripLayout: StripLayout? { model == nil ? nil : layout }

    override func drawItems(origin: CGPoint, viewport: CGRect) {
        guard let layout, let model else { return }
        // GNOME puts a 48 px icon over a 128 px preview; keep that proportion at every preview size.
        let badgeSide = min(48, round(layout.previewSize.height * 0.4))
        for (index, tile) in model.tiles.enumerated() where layout.itemFrames.indices.contains(index) {
            let frame = layout.itemFrames[index].offsetBy(dx: origin.x, dy: origin.y)
            guard frame.maxX >= viewport.minX - 1, frame.minX <= viewport.maxX + 1 else { continue }
            if index == model.selectedIndex { fillSelection(frame, theme.selectedFill) }
            let box = layout.previewBox.offsetBy(dx: frame.minX, dy: frame.minY)
            let icon = icons[tile.pid] ?? NSWorkspace.shared.icon(for: .application)
            let fraction: CGFloat = model.window(of: tile)?.isMinimized == true ? 0.6 : 1
            if let id = tile.windowID, let thumbnail = thumbnails(id) {
                drawPreview(thumbnail, in: box, fraction: fraction)
                let badge = CGRect(x: box.maxX - badgeSide, y: box.maxY - badgeSide, width: badgeSide, height: badgeSide)
                icon.draw(in: badge, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: highQuality)
            } else {
                // No preview (no Screen Recording permission, minimized, another Space, or no window):
                // the app icon alone, like GNOME's icon-only mode (96 px in a 128 px box).
                let side = floor(box.height * 0.75)
                let rect = CGRect(x: box.midX - side / 2, y: box.midY - side / 2, width: side, height: side)
                icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: highQuality)
            }
        }
        if let tile = model.selectedTile, let app = model.app(of: tile) {
            let title = model.window(of: tile)?.title ?? ""
            drawLabel(title.isEmpty ? app.name : title,
                      in: layout.titleBox.offsetBy(dx: viewport.minX, dy: origin.y))
        }
    }
}
