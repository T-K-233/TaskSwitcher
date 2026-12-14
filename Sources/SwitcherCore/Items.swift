import Foundation

/// One window shown in the thumbnail strip.
public struct WindowItem: Equatable, Hashable, Sendable, Identifiable {
    /// The CGWindowID, or a synthetic id when the window server id is unknown.
    public var id: UInt32
    public var title: String
    public var isMinimized: Bool
    /// The window lives on another Space (or a full-screen Space) and cannot be raised individually.
    public var isOnOtherSpace: Bool

    public init(id: UInt32, title: String, isMinimized: Bool = false, isOnOtherSpace: Bool = false) {
        self.id = id
        self.title = title
        self.isMinimized = isMinimized
        self.isOnOtherSpace = isOnOtherSpace
    }
}

/// One application icon in the switcher, with its windows in most-recently-used order.
public struct AppItem: Equatable, Sendable, Identifiable {
    public var pid: Int32
    public var name: String
    public var bundleIdentifier: String?
    public var isHidden: Bool
    public var windows: [WindowItem]

    public var id: Int32 { pid }

    public init(pid: Int32, name: String, bundleIdentifier: String? = nil, isHidden: Bool = false, windows: [WindowItem]) {
        self.pid = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.isHidden = isHidden
        self.windows = windows
    }
}
