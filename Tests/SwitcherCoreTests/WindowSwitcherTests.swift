import CoreGraphics
import Testing
@testable import SwitcherCore

/// Apps in MRU order: 0 is the frontmost app. `windows[i]` is how many windows app i has.
/// Window ids are pid * 10 + index, so app 1's first window is 1010.
private func makeApps(_ windows: [Int]) -> [AppItem] {
    windows.enumerated().map { index, count in
        AppItem(pid: Int32(100 + index), name: "App \(index)",
                windows: (0..<count).map { WindowItem(id: UInt32((100 + index) * 10 + $0), title: "W\($0)") })
    }
}

private func makeWindows(_ windows: [Int]) -> WindowSwitcherModel {
    WindowSwitcherModel(apps: makeApps(windows))
}

@Suite("Window layout: tiles")
struct WindowTileTests {
    @Test func everyWindowGetsATileGroupedByApp() {
        let model = makeWindows([2, 3, 1])
        #expect(model.tiles.count == 6)
        #expect(model.tiles.map(\.pid) == [100, 100, 101, 101, 101, 102])
        #expect(model.tiles.map(\.windowID) == [1000, 1001, 1010, 1011, 1012, 1020])
    }

    @Test func anAppWithoutWindowsGetsOneTile() {
        let model = makeWindows([1, 0])
        #expect(model.tiles.count == 2)
        #expect(model.tiles[1].windowID == nil)
        #expect(model.tiles[1].windowIndex == nil)
    }
}

@Suite("Window layout: window history")
struct WindowHistoryTests {
    @Test func tilesFollowWindowRecencyAcrossApps() {
        let model = WindowSwitcherModel(apps: makeApps([2, 2]), windowOrder: [1010, 1000, 1011, 1001])
        #expect(model.tiles.map(\.windowID) == [1010, 1000, 1011, 1001])
        #expect(model.tiles.map(\.pid) == [101, 100, 101, 100])
    }

    @Test func windowsMissingFromTheHistoryFollowGroupedByApp() {
        let model = WindowSwitcherModel(apps: makeApps([2, 2, 0]), windowOrder: [1011, 9999, 1000])
        // 9999 is unknown and skipped; app 2 has no windows and still gets a tile.
        #expect(model.tiles.map(\.windowID) == [1011, 1000, 1001, 1010, nil])
    }

    @Test func aQuickSwitchThenAnotherGoesBack() {
        // After ⌘Tab from A to B the history is B, A, …: the next ⌘Tab returns to A.
        var first = WindowSwitcherModel(apps: makeApps([2]), windowOrder: [1000, 1001])
        first.initialSelection(binding: .switchApplications, backward: false)
        #expect(first.selectedTile?.windowID == 1001)
        var second = WindowSwitcherModel(apps: makeApps([2]), windowOrder: [1001, 1000])
        second.initialSelection(binding: .switchApplications, backward: false)
        #expect(second.selectedTile?.windowID == 1000)
    }

    @Test func commandAboveTabPicksTheCurrentAppsMostRecentOtherWindow() {
        // App 1 is current (its window 1012 is first); its next most recent window is 1010.
        var model = WindowSwitcherModel(apps: makeApps([1, 3]), windowOrder: [1012, 1000, 1010, 1011])
        model.initialSelection(binding: .switchGroup, backward: false)
        #expect(model.selectedTile?.windowID == 1010)
    }

    @Test func aboveTabCyclesTheSelectedAppsWindowsInHistoryOrder() {
        var model = WindowSwitcherModel(apps: makeApps([1, 3]), windowOrder: [1012, 1000, 1010, 1011])
        model.select(0)
        _ = model.handle(.switchGroup(backward: false))
        #expect(model.selectedTile?.windowID == 1010)
        _ = model.handle(.switchGroup(backward: false))
        #expect(model.selectedTile?.windowID == 1011)
        _ = model.handle(.switchGroup(backward: false))
        #expect(model.selectedTile?.windowID == 1012)
    }

    @Test func closingAWindowKeepsTheHistoryOrder() {
        var model = WindowSwitcherModel(apps: makeApps([2, 2]), windowOrder: [1010, 1000, 1011, 1001])
        model.select(3)
        _ = model.removeWindow(pid: 100, windowID: 1000, dropAppWhenEmpty: true)
        #expect(model.tiles.map(\.windowID) == [1010, 1011, 1001])
        #expect(model.selectedTile?.windowID == 1001)
    }
}

@Suite("Window layout: opening")
struct WindowInitialSelectionTests {
    @Test func commandTabSelectsThePreviousWindowEvenInTheSameApp() {
        // Two windows of app 0 used last, in that order: ⌘Tab goes back to the other one.
        var model = WindowSwitcherModel(apps: makeApps([2, 1]), windowOrder: [1000, 1001, 1010])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.selectedIndex == 1)
        #expect(model.activationTarget == .window(pid: 100, windowID: 1001))
    }

    @Test func commandTabSelectsThePreviousWindowOfAnotherApp() {
        var model = WindowSwitcherModel(apps: makeApps([2, 1]), windowOrder: [1000, 1010, 1001])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.activationTarget == .window(pid: 101, windowID: 1010))
    }

    @Test func whenTheCurrentAppHasNoListedWindowCommandTabSelectsTheMostRecentWindow() {
        var model = WindowSwitcherModel(apps: makeApps([1, 1]), windowOrder: [1000, 1010])
        model.firstTileIsCurrent = false
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.selectedIndex == 0)
        var backward = WindowSwitcherModel(apps: makeApps([1, 1]), windowOrder: [1000, 1010])
        backward.firstTileIsCurrent = false
        backward.initialSelection(binding: .switchApplications, backward: true)
        #expect(backward.selectedIndex == 1)
    }

    @Test func shiftCommandTabSelectsTheLastTile() {
        var model = makeWindows([3, 2, 1])
        model.initialSelection(binding: .switchApplications, backward: true)
        #expect(model.selectedIndex == 5)
    }

    @Test func oneAppWithSeveralWindowsSelectsItsSecondWindow() {
        var model = makeWindows([3])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.selectedIndex == 1)
    }

    @Test func aSingleTileSelectsItself() {
        var model = makeWindows([1])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.selectedIndex == 0)
    }

    @Test func commandAboveTabSelectsTheCurrentAppsNextWindow() {
        var model = makeWindows([3, 2])
        model.initialSelection(binding: .switchGroup, backward: false)
        #expect(model.selectedIndex == 1)
        var backward = makeWindows([3, 2])
        backward.initialSelection(binding: .switchGroup, backward: true)
        #expect(backward.selectedIndex == 2)
    }

    @Test func commandAboveTabWithOneWindowSelectsIt() {
        var model = makeWindows([1, 2])
        model.initialSelection(binding: .switchGroup, backward: false)
        #expect(model.selectedIndex == 0)
    }

    @Test func aWindowlessAppIsActivatedAsAnApp() {
        var model = makeWindows([1, 0])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.activationTarget == .app(pid: 101, topWindowID: nil))
    }
}

@Suite("Window layout: keyboard")
struct WindowKeyboardTests {
    @Test func tabAndArrowsMoveThroughEveryTileAndWrap() {
        var model = makeWindows([2, 1])
        model.select(2)
        let result1 = model.handle(.switchApplications(backward: false))
        #expect(result1 == .updated)
        #expect(model.selectedIndex == 0)
        let result2 = model.handle(.left)
        #expect(result2 == .updated)
        #expect(model.selectedIndex == 2)
        let result3 = model.handle(.switchApplications(backward: true))
        #expect(result3 == .updated)
        #expect(model.selectedIndex == 1)
        let result4 = model.handle(.right)
        #expect(result4 == .updated)
        #expect(model.selectedIndex == 2)
    }

    @Test func rightToLeftSwapsTheArrows() {
        var model = makeWindows([3])
        model.isRightToLeft = true
        model.select(1)
        let result = model.handle(.right)
        #expect(result == .updated)
        #expect(model.selectedIndex == 0)
    }

    @Test func aboveTabCyclesWithinTheSelectedApp() {
        var model = makeWindows([1, 3, 1])
        model.select(2)  // tiles: 0 = app 0; 1, 2, 3 = app 1's windows; 4 = app 2
        let result1 = model.handle(.switchGroup(backward: false))
        #expect(result1 == .updated)
        #expect(model.selectedIndex == 3)
        let result2 = model.handle(.switchGroup(backward: false))
        #expect(result2 == .updated)
        #expect(model.selectedIndex == 1)  // wrapped to app 1's first window, not on to app 2
        let result3 = model.handle(.switchGroup(backward: true))
        #expect(result3 == .updated)
        #expect(model.selectedIndex == 3)
    }

    @Test func upAndDownDoNothing() {
        var model = makeWindows([2, 2])
        model.select(1)
        let result1 = model.handle(.down)
        let result2 = model.handle(.up)
        #expect(result1 == .ignored)
        #expect(result2 == .ignored)
        #expect(model.selectedIndex == 1)
    }

    @Test func qHAndWActOnTheSelectedTile() {
        var model = makeWindows([1, 2])
        model.select(2)
        let quit = model.handle(.quitApp)
        let hide = model.handle(.hideApp)
        let close = model.handle(.closeWindow)
        #expect(quit == .quitApp(pid: 101))
        #expect(hide == .hideApp(pid: 101))
        #expect(close == .closeWindow(pid: 101, windowID: 1011))
    }

    @Test func wOnAWindowlessAppIsIgnored() {
        var model = makeWindows([1, 0])
        model.select(1)
        let result = model.handle(.closeWindow)
        #expect(result == .ignored)
    }

    @Test func escapeCancelsAndReturnFinishes() {
        var model = makeWindows([1, 1])
        let cancel = model.handle(.cancel)
        let confirm = model.handle(.confirm)
        #expect(cancel == .cancel)
        #expect(confirm == .finish)
    }

    @Test func eachMoveBumpsTheSelectionSerial() {
        var model = makeWindows([2])
        let before = model.selectionSerial
        _ = model.handle(.right)
        #expect(model.selectionSerial == before + 1)
    }
}

@Suite("Window layout: mouse and scrolling")
struct WindowMouseTests {
    @Test func hoverSelectsAndReportsChanges() {
        var model = makeWindows([2, 1])
        let changed = model.hover(at: 2)
        let again = model.hover(at: 2)
        let outside = model.hover(at: 9)
        #expect(changed)
        #expect(!again)
        #expect(!outside)
        #expect(model.selectedIndex == 2)
    }

    @Test func clickSelectsAndFinishes() {
        var model = makeWindows([2, 1])
        let result = model.click(at: 1)
        #expect(result == .finish)
        #expect(model.activationTarget == .window(pid: 100, windowID: 1001))
        let outside = model.click(at: 7)
        #expect(outside == .ignored)
    }

    @Test func scrollMovesOneTile() {
        var model = makeWindows([3])
        model.scroll(up: false)
        #expect(model.selectedIndex == 1)
        model.scroll(up: true)
        model.scroll(up: true)
        #expect(model.selectedIndex == 2)
    }
}

@Suite("Window layout: live changes")
struct WindowLiveChangeTests {
    @Test func closingAnotherWindowKeepsTheSelectedOne() {
        var model = makeWindows([2, 2])
        model.select(3)  // app 1, window 1
        let keepOpen = model.removeWindow(pid: 100, windowID: 1000, dropAppWhenEmpty: true)
        #expect(keepOpen)
        #expect(model.tiles.count == 3)
        #expect(model.selectedTile?.windowID == 1011)
        #expect(model.selectedIndex == 2)
    }

    @Test func closingTheSelectedWindowSelectsTheNextTile() {
        var model = makeWindows([1, 3])
        model.select(2)  // app 1, window 1
        let keepOpen = model.removeWindow(pid: 101, windowID: 1011, dropAppWhenEmpty: true)
        #expect(keepOpen)
        #expect(model.selectedTile?.windowID == 1012)
    }

    @Test func closingTheLastTileSelectsTheNewLastTile() {
        var model = makeWindows([1, 2])
        model.select(2)
        _ = model.removeWindow(pid: 101, windowID: 1011, dropAppWhenEmpty: true)
        #expect(model.selectedIndex == 1)
        #expect(model.selectedTile?.windowID == 1010)
    }

    @Test func closingAnAppsLastWindowDropsOrKeepsTheApp() {
        var dropped = makeWindows([1, 1])
        _ = dropped.removeWindow(pid: 101, windowID: 1010, dropAppWhenEmpty: true)
        #expect(dropped.apps.count == 1)
        var kept = makeWindows([1, 1])
        _ = kept.removeWindow(pid: 101, windowID: 1010, dropAppWhenEmpty: false)
        #expect(kept.apps.count == 2)
        #expect(kept.tiles[1].windowID == nil)
    }

    @Test func quittingAnAppRemovesAllItsTiles() {
        var model = makeWindows([1, 3, 1])
        model.select(4)  // app 2's window
        let keepOpen = model.removeApp(pid: 101)
        #expect(keepOpen)
        #expect(model.tiles.count == 2)
        #expect(model.selectedTile?.pid == 102)
    }

    @Test func quittingTheSelectedAppSelectsTheTileThatTakesItsPlace() {
        var model = makeWindows([1, 3, 1])
        model.select(2)
        _ = model.removeApp(pid: 101)
        #expect(model.selectedTile?.pid == 102)
    }

    @Test func removingEverythingClosesTheSwitcher() {
        var model = makeWindows([1])
        let keepOpen = model.removeApp(pid: 100)
        #expect(!keepOpen)
        #expect(model.isEmpty)
    }
}

@Suite("App layout: windows shown at once")
struct AutoShowThumbnailTests {
    @Test func selectingAMultiWindowAppShowsItsWindowsRightAway() {
        var model = SwitcherModel(apps: makeApps([1, 3, 1]))
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.thumbnailsVisible)
        #expect(!model.thumbnailsFocused)
        #expect(model.thumbnailHighlight == nil)
        #expect(model.appHighlightStyle == .selected)
        #expect(model.activationTarget == .app(pid: 101, topWindowID: 1010))
    }

    @Test func singleWindowAppsShowNoThumbnails() {
        var model = SwitcherModel(apps: makeApps([1, 3, 1]))
        model.select(2)
        #expect(!model.thumbnailsVisible)
    }

    @Test func hIsHideInTheAppLayoutToo() {
        var model = SwitcherModel(apps: makeApps([1, 1]))
        model.select(1)
        let result = model.handle(.hideApp)
        #expect(result == .hideApp(pid: 101))
    }
}

@Suite("Window layout: geometry")
struct WindowLayoutTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test func fewWindowsGetTheLargestPreviews() {
        let layout = WindowStripLayout.compute(itemCount: 3, in: screen)
        let expected = CGSize(width: 160, height: 120)
        #expect(layout.previewSize == expected)
        #expect(!layout.isScrollable)
    }

    @Test func previewsShrinkToFitTheScreen() {
        let layout = WindowStripLayout.compute(itemCount: 12, in: screen)
        #expect(layout.previewSize.width < 160)
        #expect(layout.previewSize.width >= 64)
        #expect(!layout.isScrollable)
        #expect(layout.panelFrame.minX >= 16)
        #expect(layout.panelFrame.maxX <= 1424)
    }

    @Test func tooManyWindowsScroll() {
        let layout = WindowStripLayout.compute(itemCount: 40, in: screen)
        let minimum: CGFloat = 64
        #expect(layout.previewSize.width == minimum)
        #expect(layout.isScrollable)
        let offset = layout.scrollOffset(revealing: 39, current: 0)
        #expect(offset == layout.contentWidth - layout.viewportWidth)
    }

    @Test func aShortRowIsCenteredInAPanelWideEnoughForTitles() {
        let layout = WindowStripLayout.compute(itemCount: 1, in: screen)
        #expect(layout.viewportWidth == WindowStripLayout.minimumContentWidth)
        let tile = layout.itemFrames[0]
        #expect(abs(tile.midX - layout.viewportWidth / 2) <= 1)
        #expect(layout.titleBox.width == layout.viewportWidth)
        #expect(abs(layout.panelFrame.midX - screen.midX) <= 1)
    }

    @Test func thePreviewIsFourByThree() {
        let layout = WindowStripLayout.compute(itemCount: 9, in: screen)
        #expect(layout.previewSize.height == (layout.previewSize.width * 0.75).rounded())
    }
}

@Suite("Key mapping: H")
struct HideKeyTests {
    @Test func hHides() {
        #expect(Keymap.command(keyCode: KeyCode.h, character: "h", shift: false) == .hideApp)
        #expect(Keymap.command(keyCode: KeyCode.h, character: nil, shift: false) == .hideApp)
    }
}
