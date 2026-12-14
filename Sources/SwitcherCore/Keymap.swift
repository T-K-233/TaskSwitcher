import Foundation

/// macOS virtual key codes (Carbon `kVK_*`) the switcher cares about.
public enum KeyCode {
    public static let tab: Int64 = 48
    public static let grave: Int64 = 50          // ` on ANSI keyboards (the key above Tab)
    public static let isoSection: Int64 = 10     // § on ISO keyboards (the key above Tab)
    public static let escape: Int64 = 53
    public static let returnKey: Int64 = 36
    public static let keypadEnter: Int64 = 76
    public static let space: Int64 = 49
    public static let left: Int64 = 123
    public static let right: Int64 = 124
    public static let down: Int64 = 125
    public static let up: Int64 = 126
    public static let f4: Int64 = 118
    public static let q: Int64 = 12              // physical position of Q on ANSI layouts
    public static let w: Int64 = 13
    public static let h: Int64 = 4
}

public enum Keymap {
    /// GNOME binds window switching to "Above_Tab", whatever character that key produces.
    public static func isAboveTabKey(_ keyCode: Int64) -> Bool {
        keyCode == KeyCode.grave || keyCode == KeyCode.isoSection
    }

    /// Translates a key press made while the switcher is open.
    ///
    /// - Parameter character: the layout-aware character without modifiers, so Q and W follow
    ///   the user's keyboard layout (as GNOME's keysyms do); falls back to ANSI positions when nil.
    public static func command(keyCode: Int64, character: String?, shift: Bool) -> SwitcherCommand {
        switch keyCode {
        case KeyCode.tab: return .switchApplications(backward: shift)
        case _ where isAboveTabKey(keyCode): return .switchGroup(backward: shift)
        case KeyCode.left: return .left
        case KeyCode.right: return .right
        case KeyCode.up: return .up
        case KeyCode.down: return .down
        case KeyCode.escape: return .cancel
        case KeyCode.returnKey, KeyCode.keypadEnter, KeyCode.space: return .confirm
        case KeyCode.f4: return .closeWindow
        default: break
        }
        if let character, !character.isEmpty {
            switch character.lowercased() {
            case "q": return .quitApp
            case "w": return .closeWindow
            case "h": return .hideApp
            default: return .other
            }
        }
        switch keyCode {
        case KeyCode.q: return .quitApp
        case KeyCode.w: return .closeWindow
        case KeyCode.h: return .hideApp
        default: return .other
        }
    }
}
