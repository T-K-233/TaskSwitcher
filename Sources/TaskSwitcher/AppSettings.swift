import AppKit

enum TriggerKey: String, CaseIterable, Identifiable {
    case option, command
    var id: String { rawValue }

    var flag: CGEventFlags { self == .option ? .maskAlternate : .maskCommand }
    /// Modifiers that must not be held, so ⌃⌥Tab etc. stay available to other apps.
    var conflictingFlags: CGEventFlags {
        self == .option ? [.maskCommand, .maskControl] : [.maskAlternate, .maskControl]
    }
    var symbol: String { self == .option ? "⌥" : "⌘" }
}

/// How the switcher lays out apps that have several windows.
enum SwitcherLayoutMode: String, CaseIterable, Identifiable {
    /// Every window is its own tile (GNOME's window switcher), grouped by app.
    case windows
    /// One icon per app; the selected app's windows appear underneath right away.
    case apps
    var id: String { rawValue }
}

enum Placement: String, CaseIterable, Identifiable {
    case activeScreen, pointerScreen, primaryScreen
    var id: String { rawValue }
}

/// UserDefaults-backed preferences; the SwiftUI preferences view binds the same keys with @AppStorage.
final class AppSettings {
    static let shared = AppSettings()

    enum Key {
        static let trigger = "trigger"
        static let layout = "layout"
        static let placement = "placement"
        static let windowPreviews = "windowPreviews"
        static let includeMinimized = "includeMinimized"
        static let includeHiddenApps = "includeHiddenApps"
        static let includeOtherSpaces = "includeOtherSpaces"
        static let includeAppsWithoutWindows = "includeAppsWithoutWindows"
        static let popupDelay = "popupDelayMilliseconds"
        static let paused = "paused"
        static let reverseMouseScrolling = "reverseMouseScrolling"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.trigger: TriggerKey.command.rawValue,
            Key.layout: SwitcherLayoutMode.windows.rawValue,
            Key.placement: Placement.activeScreen.rawValue,
            Key.windowPreviews: true,
            Key.includeMinimized: true,
            Key.includeHiddenApps: true,
            Key.includeOtherSpaces: true,  // GNOME's app-switcher current-workspace-only defaults to false
            Key.includeAppsWithoutWindows: false,
            Key.popupDelay: 150,  // POPUP_DELAY_TIMEOUT
            Key.paused: false,
            Key.reverseMouseScrolling: false,
        ])
    }

    var trigger: TriggerKey {
        get { TriggerKey(rawValue: defaults.string(forKey: Key.trigger) ?? "") ?? .command }
        set { defaults.set(newValue.rawValue, forKey: Key.trigger) }
    }
    var layout: SwitcherLayoutMode { SwitcherLayoutMode(rawValue: defaults.string(forKey: Key.layout) ?? "") ?? .windows }
    var placement: Placement { Placement(rawValue: defaults.string(forKey: Key.placement) ?? "") ?? .activeScreen }
    var windowPreviews: Bool { defaults.bool(forKey: Key.windowPreviews) }
    var popupDelay: TimeInterval { Double(max(0, defaults.integer(forKey: Key.popupDelay))) / 1000 }
    var paused: Bool {
        get { defaults.bool(forKey: Key.paused) }
        set { defaults.set(newValue, forKey: Key.paused) }
    }

    var reverseMouseScrolling: Bool { defaults.bool(forKey: Key.reverseMouseScrolling) }

    var inventoryOptions: InventoryOptions {
        InventoryOptions(
            includeMinimized: defaults.bool(forKey: Key.includeMinimized),
            includeHiddenApps: defaults.bool(forKey: Key.includeHiddenApps),
            includeOtherSpaces: defaults.bool(forKey: Key.includeOtherSpaces),
            includeAppsWithoutWindows: defaults.bool(forKey: Key.includeAppsWithoutWindows)
        )
    }
}
