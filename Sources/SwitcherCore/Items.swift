import Foundation

public struct WindowItem: Equatable, Hashable, Sendable, Identifiable {
    public var id: UInt32
    public var title: String
    public var isMinimized: Bool
    public var isOnOtherSpace: Bool

    public init(id: UInt32, title: String, isMinimized: Bool = false, isOnOtherSpace: Bool = false) {
        self.id = id
        self.title = title
        self.isMinimized = isMinimized
        self.isOnOtherSpace = isOnOtherSpace
    }
}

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
