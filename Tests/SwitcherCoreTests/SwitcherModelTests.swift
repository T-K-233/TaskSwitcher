import CoreGraphics
import Testing
@testable import SwitcherCore

/// Apps in MRU order: 0 is the frontmost app. `windows[i]` is how many windows app i has.
private func makeModel(_ windows: [Int]) -> SwitcherModel {
    SwitcherModel(apps: windows.enumerated().map { index, count in
        AppItem(pid: Int32(100 + index), name: "App \(index)",
                windows: (0..<count).map { WindowItem(id: UInt32((100 + index) * 10 + $0), title: "W\($0)") })
    })
}

@Suite("Opening the switcher")
struct InitialSelectionTests {
    @Test func altTabSelectsThePreviousApp() {
        var model = makeModel([1, 1, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.selectedIndex == 1)
        #expect(model.currentWindow == -1)
        #expect(!model.thumbnailsVisible)
        #expect(model.activationTarget == .app(pid: 101, topWindowID: 1010))
    }

    @Test func whenTheCurrentAppIsNotListedAltTabSelectsTheMostRecentApp() {
        var model = makeModel([1, 1, 1])
        model.firstAppIsCurrent = false
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.selectedIndex == 0)
    }

    @Test func shiftAltTabSelectsTheLeastRecentApp() {
        var model = makeModel([1, 1, 1])
        model.initialSelection(binding: .switchApplications, backward: true)
        #expect(model.selectedIndex == 2)
    }

    @Test func singleAppSelectsItself() {
        var model = makeModel([2])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.selectedIndex == 0)
    }

    @Test func altAboveTabOpensTheCurrentAppsSecondWindow() {
        var model = makeModel([3, 1])
        model.initialSelection(binding: .switchGroup, backward: false)
        #expect(model.selectedIndex == 0)
        #expect(model.currentWindow == 1)
        #expect(model.thumbnailsVisible)
        #expect(model.thumbnailsFocused)
        #expect(model.appHighlightStyle == .outlined)
        #expect(model.activationTarget == .window(pid: 100, windowID: 1001))
    }

    @Test func shiftAltAboveTabOpensTheLastWindow() {
        var model = makeModel([3, 1])
        model.initialSelection(binding: .switchGroup, backward: true)
        #expect(model.currentWindow == 2)
    }

    @Test func altAboveTabWithOneWindowSelectsIt() {
        var model = makeModel([1, 1])
        model.initialSelection(binding: .switchGroup, backward: false)
        #expect(model.currentWindow == 0)
        #expect(model.thumbnailsFocused)
    }

    @Test func altAboveTabOnAWindowlessAppDoesNotCrash() {
        var model = makeModel([0, 1])
        model.initialSelection(binding: .switchGroup, backward: false)
        #expect(model.currentWindow == -1)
        #expect(!model.thumbnailsVisible)
    }
}

@Suite("Keyboard")
struct KeyboardTests {
    @Test func tabCyclesAndWraps() {
        var model = makeModel([1, 1, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        let result1 = model.handle(.switchApplications(backward: false))
        #expect(result1 == .updated)
        #expect(model.selectedIndex == 2)
        _ = model.handle(.switchApplications(backward: false))
        #expect(model.selectedIndex == 0)
        _ = model.handle(.switchApplications(backward: true))
        #expect(model.selectedIndex == 2)
    }

    @Test func arrowsMoveBetweenApps() {
        var model = makeModel([1, 1, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.right)
        #expect(model.selectedIndex == 2)
        _ = model.handle(.left)
        _ = model.handle(.left)
        #expect(model.selectedIndex == 0)
    }

    @Test func rightToLeftSwapsArrows() {
        var model = makeModel([1, 1, 1])
        model.isRightToLeft = true
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.right)
        #expect(model.selectedIndex == 0)
    }

    @Test func downOpensThumbnailsAndArrowsWalkWindows() {
        var model = makeModel([1, 3])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.down)
        #expect(model.thumbnailsVisible && model.thumbnailsFocused)
        #expect(model.currentWindow == 0)
        _ = model.handle(.right)
        #expect(model.currentWindow == 1)
        _ = model.handle(.left)
        _ = model.handle(.left)
        #expect(model.currentWindow == 2)  // wraps
        #expect(model.activationTarget == .window(pid: 101, windowID: 1012))
    }

    @Test func upReturnsFocusToTheAppList() {
        var model = makeModel([1, 3])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.down)
        _ = model.handle(.up)
        #expect(!model.thumbnailsVisible)
        #expect(!model.thumbnailsFocused)
        #expect(model.currentWindow == -1)
        #expect(model.activationTarget == .app(pid: 101, topWindowID: 1010))
    }

    @Test func aboveTabInsideTheAppListPicksFirstThenCyclesWindows() {
        var model = makeModel([1, 3])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.switchGroup(backward: false))
        #expect(model.currentWindow == 0)
        _ = model.handle(.switchGroup(backward: false))
        #expect(model.currentWindow == 1)
        _ = model.handle(.switchGroup(backward: true))
        #expect(model.currentWindow == 0)
    }

    @Test func tabFromThumbnailsMovesToTheNextAppAndClosesThem() {
        var model = makeModel([1, 3, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.down)
        _ = model.handle(.switchApplications(backward: false))
        #expect(model.selectedIndex == 2)
        #expect(!model.thumbnailsVisible)
    }

    @Test func qQuitsTheSelectedApp() {
        var model = makeModel([1, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        let result2 = model.handle(.quitApp)
        #expect(result2 == .quitApp(pid: 101))
    }

    @Test func wClosesOnlyAFocusedThumbnail() {
        var model = makeModel([1, 2])
        model.initialSelection(binding: .switchApplications, backward: false)
        let result3 = model.handle(.closeWindow)
        #expect(result3 == .ignored)
        _ = model.handle(.down)
        _ = model.handle(.right)
        let result4 = model.handle(.closeWindow)
        #expect(result4 == .closeWindow(pid: 101, windowID: 1011))
    }

    @Test func unusedKeys() {
        var model = makeModel([1, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        let result5 = model.handle(.cancel)
        #expect(result5 == .cancel)
        let result6 = model.handle(.confirm)
        #expect(result6 == .finish)
        let result7 = model.handle(.other)
        #expect(result7 == .ignored)
        let result8 = model.handle(.up)
        #expect(result8 == .ignored)  // up does nothing while the app list has focus
    }
}

@Suite("Mouse")
struct MouseTests {
    @Test func scrollingDownWalksIntoWindowsThenOn() {
        var model = makeModel([1, 2, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        model.scroll(up: false)
        #expect(model.currentWindow == 0 && model.thumbnailsFocused)
        model.scroll(up: false)
        #expect(model.currentWindow == 1)
        model.scroll(up: false)
        #expect(model.selectedIndex == 2)
        #expect(!model.thumbnailsVisible)
    }

    @Test func scrollingUpOnAMultiWindowAppStartsAtItsLastWindow() {
        var model = makeModel([1, 3])
        model.initialSelection(binding: .switchApplications, backward: false)
        model.scroll(up: true)
        #expect(model.currentWindow == 2)
        model.scroll(up: true)
        #expect(model.currentWindow == 1)
    }

    @Test func hoverSelectsOnlyNewItems() {
        var model = makeModel([1, 2, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        let result9 = model.hoverApp(at: 1)
        #expect(!result9)
        let result10 = model.hoverApp(at: 2)
        #expect(result10)
        #expect(model.selectedIndex == 2)
        let result11 = model.hoverApp(at: 9)
        #expect(!result11)
    }

    @Test func hoveringAThumbnailFocusesIt() {
        var model = makeModel([1, 3])
        model.initialSelection(binding: .switchApplications, backward: false)
        let result12 = model.hoverWindow(at: 2)
        #expect(result12)
        #expect(model.thumbnailsFocused && model.currentWindow == 2)
        let result13 = model.hoverWindow(at: 2)
        #expect(!result13)
        model.select(0)  // one window: no thumbnail list to hover
        let result14 = model.hoverWindow(at: 0)
        #expect(!result14)
    }

    @Test func clickingTheCurrentAppKeepsTheChosenWindow() {
        var model = makeModel([1, 3])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.down)
        _ = model.handle(.right)
        let result15 = model.clickApp(at: 1)
        #expect(result15 == .finish)
        #expect(model.activationTarget == .window(pid: 101, windowID: 1011))
    }

    @Test func clickingAnotherAppActivatesIt() {
        var model = makeModel([1, 3, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.down)
        let result16 = model.clickApp(at: 2)
        #expect(result16 == .finish)
        #expect(model.activationTarget == .app(pid: 102, topWindowID: 1020))
    }

    @Test func clickingAThumbnailTargetsThatWindow() {
        var model = makeModel([1, 3])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.windowTarget(at: 2) == .window(pid: 101, windowID: 1012))
        #expect(model.windowTarget(at: 7) == nil)
    }
}

@Suite("Live changes")
struct LiveChangeTests {
    @Test func removingAnEarlierAppKeepsTheSelection() {
        var model = makeModel([1, 1, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.right)  // App 2
        let result17 = model.removeApp(pid: 100)
        #expect(result17)
        #expect(model.selectedApp?.pid == 102)
    }

    @Test func removingTheSelectedLastAppSelectsTheNewLast() {
        var model = makeModel([1, 1, 1])
        model.initialSelection(binding: .switchApplications, backward: true)
        let result18 = model.removeApp(pid: 102)
        #expect(result18)
        #expect(model.selectedIndex == 1)
    }

    @Test func removingTheLastAppClosesTheSwitcher() {
        var model = makeModel([1])
        model.initialSelection(binding: .switchApplications, backward: false)
        let result19 = model.removeApp(pid: 100)
        #expect(!result19)
    }

    @Test func closingAWindowMovesToTheNeighbour() {
        var model = makeModel([1, 3])
        model.initialSelection(binding: .switchApplications, backward: false)
        _ = model.handle(.down)
        _ = model.handle(.left)  // window 2 (last)
        let result20 = model.removeWindow(pid: 101, windowID: 1012, dropAppWhenEmpty: true)
        #expect(result20)
        #expect(model.currentWindow == 1)
        #expect(model.apps[1].windows.count == 2)
    }

    @Test func closingTheOnlyWindowDropsTheApp() {
        var model = makeModel([1, 1, 1])
        model.initialSelection(binding: .switchApplications, backward: false)
        let result21 = model.removeWindow(pid: 101, windowID: 1010, dropAppWhenEmpty: true)
        #expect(result21)
        #expect(model.apps.count == 2)
    }
}

@Suite("Arrows under icons")
struct ArrowTests {
    @Test func states() {
        var model = makeModel([1, 3, 2])
        model.initialSelection(binding: .switchApplications, backward: false)
        #expect(model.arrowState(for: 0) == .hidden)
        #expect(model.arrowState(for: 1) == .bright)
        #expect(model.arrowState(for: 2) == .dim)
        model.select(0, window: 0)
        #expect(model.arrowState(for: 0) == .dim)  // single window, thumbnails focused
    }
}

@Suite("Layout")
struct LayoutTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    @Test func fewAppsUseFullSizeIcons() {
        let layout = AppStripLayout.compute(itemCount: 5, in: screen)
        #expect(layout.iconSize == 96)
        let expectedSide: CGFloat = 96 + 2 * 6 + 6 + 18  // icon + padding + spacing + label
        #expect(layout.itemSide == expectedSide)
        #expect(abs(layout.panelFrame.midX - screen.midX) <= 1)
        #expect(abs(layout.panelFrame.midY - screen.midY) <= 1)
        #expect(!layout.isScrollable)
    }

    @Test func manyAppsShrinkIcons() {
        #expect(AppStripLayout.compute(itemCount: 12, in: screen).iconSize == 64)
        #expect(AppStripLayout.compute(itemCount: 16, in: screen).iconSize == 32)
        let crowded = AppStripLayout.compute(itemCount: 40, in: screen)
        #expect(crowded.iconSize == 22)
        #expect(crowded.isScrollable)
        #expect(crowded.panelFrame.minX >= screen.minX)
        #expect(crowded.panelFrame.maxX <= screen.maxX)
    }

    @Test func scrollingRevealsTheSelection() {
        let layout = AppStripLayout.compute(itemCount: 40, in: screen)
        let offset = layout.scrollOffset(revealing: 39, current: 0)
        #expect(offset == layout.contentWidth - layout.viewportWidth)
        #expect(layout.scrollOffset(revealing: 0, current: offset) == 0)
    }

    @Test func thumbnailsAreCenteredUnderTheIconAndClamped() {
        let centered = ThumbStripLayout.compute(itemCount: 1, anchorX: 720, top: 520, in: screen)
        #expect(abs(centered.panelFrame.midX - 720) <= 1)
        #expect(centered.thumbnailBox.width == 256)

        let nearEdge = ThumbStripLayout.compute(itemCount: 3, anchorX: 40, top: 520, in: screen)
        #expect(nearEdge.panelFrame.minX >= screen.minX)
        let farEdge = ThumbStripLayout.compute(itemCount: 3, anchorX: 1430, top: 520, in: screen)
        #expect(farEdge.panelFrame.maxX <= screen.maxX)
    }

    @Test func thumbnailsShrinkWhenSpaceRunsOut() {
        let roomy = ThumbStripLayout.compute(itemCount: 2, anchorX: 720, top: 300, in: screen)
        #expect(roomy.thumbnailBox.height == 256)
        let tight = ThumbStripLayout.compute(itemCount: 2, anchorX: 720, top: 760, in: screen)
        #expect(tight.thumbnailBox.height < 256)
        #expect(tight.panelFrame.maxY <= screen.maxY + 32)
    }

    @Test func aspectFitNeverUpscales() {
        let box = CGRect(x: 0, y: 0, width: 256, height: 256)
        #expect(aspectFit(CGSize(width: 100, height: 50), in: box).size == CGSize(width: 100, height: 50))
        #expect(aspectFit(CGSize(width: 1024, height: 512), in: box).size == CGSize(width: 256, height: 128))
    }
}

@Suite("Key mapping")
struct KeymapTests {
    @Test func specialKeys() {
        #expect(Keymap.command(keyCode: KeyCode.tab, character: "\t", shift: false) == .switchApplications(backward: false))
        #expect(Keymap.command(keyCode: KeyCode.tab, character: "\t", shift: true) == .switchApplications(backward: true))
        #expect(Keymap.command(keyCode: KeyCode.grave, character: "`", shift: false) == .switchGroup(backward: false))
        #expect(Keymap.command(keyCode: KeyCode.isoSection, character: "§", shift: true) == .switchGroup(backward: true))
        #expect(Keymap.command(keyCode: KeyCode.escape, character: nil, shift: false) == .cancel)
        #expect(Keymap.command(keyCode: KeyCode.space, character: " ", shift: false) == .confirm)
        #expect(Keymap.command(keyCode: KeyCode.f4, character: nil, shift: false) == .closeWindow)
        #expect(Keymap.command(keyCode: KeyCode.down, character: nil, shift: false) == .down)
    }

    @Test func lettersFollowTheLayout() {
        // AZERTY: the key at the ANSI "A" position (code 0) types "q".
        #expect(Keymap.command(keyCode: 0, character: "q", shift: false) == .quitApp)
        #expect(Keymap.command(keyCode: KeyCode.q, character: "a", shift: false) == .other)
        #expect(Keymap.command(keyCode: KeyCode.w, character: nil, shift: false) == .closeWindow)
        #expect(Keymap.command(keyCode: KeyCode.q, character: "Q", shift: true) == .quitApp)
    }
}

@Suite("MRU")
struct MRUTests {
    @Test func touchAndSort() {
        var mru = MRUList([3, 1, 2, 3])
        #expect(mru.items == [3, 1, 2])
        mru.touch(2)
        #expect(mru.items == [2, 3, 1])
        mru.remove(3)
        #expect(mru.sorted([1, 9, 2, 8], by: { $0 }) == [2, 1, 9, 8])
    }
}
