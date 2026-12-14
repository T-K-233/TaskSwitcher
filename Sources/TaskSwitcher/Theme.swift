import AppKit

struct SwitcherTheme {
    var panelBackground: NSColor
    var panelBorder = NSColor(white: 1, alpha: 0.02)
    var shadow = NSColor(white: 0, alpha: 0.2)
    var foreground = NSColor.white
    var selectedFill = NSColor(white: 1, alpha: 0.2)
    var outlinedFill = NSColor(white: 1, alpha: 0.1)
    var arrowDim = NSColor(white: 1, alpha: 0.8)
    var arrowBright = NSColor.white
    var labelFont: NSFont

    var glassTint: NSColor { panelBackground.withAlphaComponent(0.35) }

    var glassScrim: NSColor { panelBackground.withAlphaComponent(0.45) }

    var labelHeight: CGFloat {
        ceil(labelFont.ascender - labelFont.descender + labelFont.leading)
    }

    static let ubuntu = SwitcherTheme(
        panelBackground: NSColor(srgbRed: 0x2F / 255, green: 0x2F / 255, blue: 0x2F / 255, alpha: 1),
        labelFont: labelFont
    )

    private static let labelFont = font(["Ubuntu Sans", "Ubuntu"], size: 14)

    private static func font(_ families: [String], size: CGFloat) -> NSFont {
        for family in families {
            if let font = NSFont(name: family, size: size) { return font }
        }
        return NSFont.systemFont(ofSize: size)
    }
}
