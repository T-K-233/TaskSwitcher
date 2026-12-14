import Foundation

public enum KeyCode {
    public static let tab: Int64 = 48
    public static let ansiGrave: Int64 = 50
    public static let isoSection: Int64 = 10
    public static let escape: Int64 = 53
    public static let returnKey: Int64 = 36
    public static let keypadEnter: Int64 = 76
    public static let space: Int64 = 49
    public static let left: Int64 = 123
    public static let right: Int64 = 124
    public static let down: Int64 = 125
    public static let up: Int64 = 126
    public static let f4: Int64 = 118
    public static let ansiQ: Int64 = 12
    public static let ansiW: Int64 = 13
    public static let ansiH: Int64 = 4
}

public enum Keymap {
    public static func isAboveTabKey(_ keyCode: Int64) -> Bool {
        keyCode == KeyCode.ansiGrave || keyCode == KeyCode.isoSection
    }

    public static func command(keyCode: Int64, character: String?, shift: Bool) -> SwitcherCommand {
        if let command = layoutIndependentCommand(keyCode: keyCode, shift: shift) {
            return command
        }
        if let character, !character.isEmpty {
            return letterCommand(character.lowercased())
        }
        return ansiLetterCommand(keyCode: keyCode)
    }

    private static func layoutIndependentCommand(keyCode: Int64, shift: Bool) -> SwitcherCommand? {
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
        default: return nil
        }
    }

    private static func letterCommand(_ letter: String) -> SwitcherCommand {
        switch letter {
        case "q": return .quitApp
        case "w": return .closeWindow
        case "h": return .hideApp
        default: return .other
        }
    }

    private static func ansiLetterCommand(keyCode: Int64) -> SwitcherCommand {
        switch keyCode {
        case KeyCode.ansiQ: return .quitApp
        case KeyCode.ansiW: return .closeWindow
        case KeyCode.ansiH: return .hideApp
        default: return .other
        }
    }
}
