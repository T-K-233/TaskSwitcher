import AppKit

/// Colors of GNOME Shell's OSD panel as Ubuntu ships it: Yaru vendors GNOME's `_switcher-popup.scss`
/// and only changes the base gray and font. It is dark in both of GNOME's styles (the OSD colors
/// don't depend on the light/dark variant), so there is no light version.
struct SwitcherTheme {
    var panelBackground: NSColor
    var panelBorder = NSColor(white: 1, alpha: 0.02)     // $osd_outer_borders_color
    var shadow = NSColor(white: 0, alpha: 0.2)           // $shadow_color (dark variant)
    var foreground = NSColor.white                       // $osd_fg_color
    var selectedFill = NSColor(white: 1, alpha: 0.2)     // transparentize($osd_fg_color, 0.8)
    var outlinedFill = NSColor(white: 1, alpha: 0.1)     // :highlighted (thumbnails have focus)
    var arrowDim = NSColor(white: 1, alpha: 0.8)         // .switcher-arrow
    var arrowBright = NSColor.white                      // .switcher-arrow:highlighted
    var labelFont: NSFont

    /// Tints Liquid Glass toward the theme's panel color.
    var glassTint: NSColor { panelBackground.withAlphaComponent(0.35) }
    /// Drawn inside the glass under the content. Over a white window, regular glass alone ends up
    /// mid-gray and white labels fail contrast; 45% of the panel gray brings it to about 5:1 while
    /// the edges still refract what's behind.
    var glassScrim: NSColor { panelBackground.withAlphaComponent(0.45) }

    /// One line of the label font, rounded up.
    var labelHeight: CGFloat {
        ceil(labelFont.ascender - labelFont.descender + labelFont.leading)
    }

    /// Ubuntu's switcher (Yaru): GNOME's OSD panel with Yaru's base gray.
    /// $_base_color_dark = lighten(#181818, 4%) = #222222; $osd_bg_color = lighten(that, 5%) = #2F2F2F.
    static let ubuntu = SwitcherTheme(
        panelBackground: NSColor(srgbRed: 0x2F / 255, green: 0x2F / 255, blue: 0x2F / 255, alpha: 1),
        labelFont: labelFont
    )

    /// GNOME's 11pt label at 96 dpi is 14.67 px; macOS points map 1:1 to GNOME logical pixels.
    private static let labelFont = font(["Ubuntu Sans", "Ubuntu"], size: 14)

    private static func font(_ families: [String], size: CGFloat) -> NSFont {
        for family in families {
            if let font = NSFont(name: family, size: size) { return font }
        }
        return NSFont.systemFont(ofSize: size)
    }
}
