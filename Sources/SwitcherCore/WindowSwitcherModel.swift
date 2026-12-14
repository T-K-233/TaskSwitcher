import Foundation

public struct WindowTile: Equatable, Hashable, Sendable {
    public var pid: Int32
    public var windowIndex: Int?
    public var windowID: UInt32?
}

public struct WindowSwitcherModel: SwitcherState, Equatable {
    private static let previouslyUsedTile = 1

    public private(set) var apps: [AppItem]
    public private(set) var tiles: [WindowTile] = []
    public private(set) var selectedIndex = 0
    public private(set) var selectionSerial = 0
    public var isRightToLeft = false
    public var firstTileIsCurrent = true
    private var windowOrder: [UInt32]

    public init(apps: [AppItem], windowOrder: [UInt32] = []) {
        self.apps = apps
        self.windowOrder = windowOrder
        rebuildTiles()
    }

    public var isEmpty: Bool { tiles.isEmpty }

    public var selectedTile: WindowTile? {
        tiles.indices.contains(selectedIndex) ? tiles[selectedIndex] : nil
    }

    public func app(of tile: WindowTile) -> AppItem? {
        apps.first { $0.pid == tile.pid }
    }

    public func window(of tile: WindowTile) -> WindowItem? {
        guard let index = tile.windowIndex, let app = app(of: tile), app.windows.indices.contains(index) else { return nil }
        return app.windows[index]
    }

    public var activationTarget: ActivationTarget? {
        guard let tile = selectedTile else { return nil }
        if let id = tile.windowID { return .window(pid: tile.pid, windowID: id) }
        return .app(pid: tile.pid, topWindowID: nil)
    }

    public mutating func select(_ index: Int) {
        guard tiles.indices.contains(index) else { return }
        selectedIndex = index
        selectionSerial &+= 1
    }

    public mutating func initialSelection(binding: SwitcherBinding, backward: Bool) {
        guard !tiles.isEmpty else { return }
        switch binding {
        case .switchApplications:
            if tiles.count == 1 || (!firstTileIsCurrent && !backward) {
                select(0)
            } else if backward {
                select(tiles.count - 1)
            } else {
                select(Self.previouslyUsedTile)
            }
        case .switchGroup:
            let currentAppTiles = tileIndices(ofApp: firstTileIsCurrent ? tiles[0].pid : apps[0].pid)
            if currentAppTiles.count > 1 {
                select(backward ? currentAppTiles[currentAppTiles.count - 1] : currentAppTiles[Self.previouslyUsedTile])
            } else {
                select(currentAppTiles.first ?? 0)
            }
        }
    }

    public mutating func handle(_ command: SwitcherCommand) -> SwitcherAction {
        guard let tile = selectedTile else { return .cancel }
        switch command {
        case .switchApplications(let backward):
            select(backward ? previousIndex : nextIndex)
        case .left:
            select(isRightToLeft ? nextIndex : previousIndex)
        case .right:
            select(isRightToLeft ? previousIndex : nextIndex)
        case .switchGroup(let backward):
            let sameAppTiles = tileIndices(ofApp: tile.pid)
            guard let position = sameAppTiles.firstIndex(of: selectedIndex) else { return .ignored }
            select(sameAppTiles[mod(position + (backward ? -1 : 1), sameAppTiles.count)])
        case .quitApp:
            return .quitApp(pid: tile.pid)
        case .hideApp:
            return .hideApp(pid: tile.pid)
        case .closeWindow:
            guard let id = tile.windowID else { return .ignored }
            return .closeWindow(pid: tile.pid, windowID: id)
        case .cancel:
            return .cancel
        case .confirm:
            return .finish
        case .up, .down, .other:
            return .ignored
        }
        return .updated
    }

    public mutating func scroll(up: Bool) {
        guard !tiles.isEmpty else { return }
        select(up ? previousIndex : nextIndex)
    }

    @discardableResult
    public mutating func hover(at index: Int) -> Bool {
        guard tiles.indices.contains(index), index != selectedIndex else { return false }
        select(index)
        return true
    }

    public mutating func click(at index: Int) -> SwitcherAction {
        guard tiles.indices.contains(index) else { return .ignored }
        select(index)
        return .finish
    }

    public mutating func removeApp(pid: Int32) -> Bool {
        guard let index = apps.firstIndex(where: { $0.pid == pid }) else { return !tiles.isEmpty }
        let firstRemoved = tiles.firstIndex { $0.pid == pid } ?? selectedIndex
        let previous = selectedTile
        apps.remove(at: index)
        rebuildTiles()
        return reselect(previous: previous, fallback: firstRemoved)
    }

    public mutating func removeWindow(pid: Int32, windowID: UInt32, dropAppWhenEmpty: Bool) -> Bool {
        guard let appIndex = apps.firstIndex(where: { $0.pid == pid }),
              let windowIndex = apps[appIndex].windows.firstIndex(where: { $0.id == windowID })
        else { return !tiles.isEmpty }
        if apps[appIndex].windows.count == 1 && dropAppWhenEmpty {
            return removeApp(pid: pid)
        }
        let removedTile = tiles.firstIndex { $0.windowID == windowID && $0.pid == pid } ?? selectedIndex
        let previous = selectedTile
        apps[appIndex].windows.remove(at: windowIndex)
        rebuildTiles()
        return reselect(previous: previous, fallback: removedTile)
    }

    private mutating func reselect(previous: WindowTile?, fallback: Int) -> Bool {
        guard !tiles.isEmpty else { return false }
        if let previous, let same = tiles.firstIndex(where: { $0.pid == previous.pid && $0.windowID == previous.windowID }) {
            selectedIndex = same
        } else {
            selectedIndex = min(max(fallback, 0), tiles.count - 1)
        }
        selectionSerial &+= 1
        return true
    }

    private mutating func rebuildTiles() {
        var placed = Set<UInt32>()
        tiles = recentlyUsedTiles(placed: &placed)
        appendRemainingTilesGroupedByApp(placed: &placed)
    }

    private func recentlyUsedTiles(placed: inout Set<UInt32>) -> [WindowTile] {
        var location: [UInt32: (pid: Int32, index: Int)] = [:]
        for app in apps {
            for (index, window) in app.windows.enumerated() where location[window.id] == nil {
                location[window.id] = (app.pid, index)
            }
        }
        var result: [WindowTile] = []
        for id in windowOrder {
            guard let spot = location[id], placed.insert(id).inserted else { continue }
            result.append(WindowTile(pid: spot.pid, windowIndex: spot.index, windowID: id))
        }
        return result
    }

    private mutating func appendRemainingTilesGroupedByApp(placed: inout Set<UInt32>) {
        for app in apps {
            if app.windows.isEmpty {
                tiles.append(WindowTile(pid: app.pid, windowIndex: nil, windowID: nil))
            }
            for (index, window) in app.windows.enumerated() where placed.insert(window.id).inserted {
                tiles.append(WindowTile(pid: app.pid, windowIndex: index, windowID: window.id))
            }
        }
    }

    private func tileIndices(ofApp pid: Int32) -> [Int] {
        tiles.indices.filter { tiles[$0].pid == pid }
    }

    private var nextIndex: Int { mod(selectedIndex + 1, tiles.count) }
    private var previousIndex: Int { mod(selectedIndex - 1, tiles.count) }
}
