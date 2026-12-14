<img src="docs/icon.png" width="128" alt="Task Switcher icon">

# Task Switcher

A macOS **⌘Tab** replacement that looks and behaves like Ubuntu's (GNOME Shell's) switcher. By
default every window gets its own preview tile, most recently used first. Built natively in Swift/AppKit, as a menu-bar app.

![Window layout on Liquid Glass](docs/screenshots/07-liquid-glass.png)

On macOS 26 and later the panels sit on **Liquid Glass**, tinted toward the Ubuntu gray and darkened
just enough that the white labels stay readable over white windows. Like Ubuntu's, the switcher is
dark whatever the system appearance (GNOME's switcher colors don't change with its light style).
Before macOS 26 the panels are solid:

![Window layout, solid](docs/screenshots/01-window-switcher.png)

Prefer one icon per app? Switch the layout in Settings and the selected app's windows appear
underneath it right away:

![App layout](docs/screenshots/08-liquid-glass-apps.png)

## How it behaves

Everything below comes from GNOME Shell's own source (`js/ui/altTab.js`, `js/ui/switcherPopup.js`,
`data/theme/gnome-shell-sass/widgets/_switcher-popup.scss`). Ubuntu's Yaru theme ships that same
stylesheet unchanged and only swaps the base gray.

**Shortcuts.** **⌘Tab** opens the switcher and replaces the macOS one; **⌘`** (the key above Tab)
opens it on the current app's windows. ⌥Tab, as on Ubuntu, is an option in Settings.

**Two layouts** (Settings › Switch between: Windows or Apps):

| | Each window as its own tile (default) | App icons, with windows underneath |
|---|---|---|
| Modeled on | GNOME's window switcher (`WindowSwitcherPopup`) | GNOME's app switcher (`AppSwitcherPopup`) |
| The row shows | one preview per window, the app's icon in its corner; the selected window's title below | one icon per app; a multi-window app's previews drop down as soon as it's selected (GNOME waits 500 ms) |
| Order | windows by last use, across apps and Spaces (GNOME's tab list) | apps by last use |
| ⌘Tab opens on | the previous window, even another window of the same app; a quick ⌘Tab flips between your last two windows | the previous app |
| Tab/⇧Tab, ←/→ | every window in turn | apps; ↓ moves into the windows, ↑ back out |
| ` (above Tab) | the selected app's windows only | the selected app's windows |

**In both layouts:**

| Ubuntu / GNOME | Task Switcher on macOS |
|---|---|
| Popup appears only after 150 ms (`POPUP_DELAY_TIMEOUT`), so a quick Alt+Tab just flips to the previous app | Same, and the delay can be changed in Settings |
| Shift goes backward | Same |
| Apps in MRU order, only apps with windows; windows per app in MRU order | Same (apps without windows are optional) |
| **Q** quits the selected app; **W**/**F4** closes the selected window; **Esc** cancels; **Return**/**Space** confirms | Same, plus **H** hides the app as in the macOS switcher. Letters follow your keyboard layout |
| Releasing the modifier activates the selection | Same (apps with no windows get the Dock-click "reopen") |
| Pointer: hover selects (ignored for 500 ms after a key press), click activates, scroll moves the selection, clicking outside cancels | Same |
| Items shrink to fit the screen, then the list scrolls | Same: icons 96 → 64 → 48 → 32 → 22 px; window previews 160 → 64 pt wide |
| Dark OSD panel: 28 px radius, 12 px padding, selected tile `rgba(255,255,255,.2)` | Same metrics and Yaru's `#2F2F2F`, on Liquid Glass from macOS 26 |
| `current-workspace-only` is off: windows on every workspace are listed | Windows on other Spaces are listed too, in the same order from every Space; choosing one switches to its Space and focuses that window |

Small deliberate differences: panels keep 16 pt from the screen edge, the popup appears by default on
the screen with the active window (GNOME always uses the primary monitor; that is one of the
options), window previews are 4:3 rather than GNOME's 128 px squares, and the label font is 14 pt
(GNOME's 11 pt at 96 dpi is 14.67 px).

## Build and run

Requires macOS 14 or later. The Command Line Tools are enough; Xcode isn't needed.

```bash
scripts/create-signing-identity.sh   # once: a local signing certificate, so permissions survive rebuilds
```

```bash
scripts/build-app.sh
```

```bash
open "build/Task Switcher.app"
```

On first launch, macOS asks for two permissions (System Settings › Privacy & Security):

1. **Accessibility**, for the shortcut and for raising windows. Until it's granted, the macOS ⌘Tab
   keeps working.
2. **Screen & System Audio Recording**, for the window snapshots. Task Switcher asks for it once Accessibility is on;
   after you allow it, choose **Quit & Reopen** when macOS offers. Without it, tiles show app icons.
   Snapshots stay in memory, are never saved, and are taken only while the popup is on screen: a quick
   ⌘Tab takes none, and nothing is captured in the background. The popup shows the last snapshots
   until fresh ones arrive.

> macOS remembers both permissions by the app's code signature. `scripts/create-signing-identity.sh`
> adds a self-signed "Task Switcher Local Signing" certificate to your login keychain, and
> `scripts/build-app.sh` signs with it whenever it exists, so the permissions survive rebuilds.
> Without it, builds are ad-hoc signed and you have to allow both again after every rebuild.

Other commands:

```bash
scripts/test.sh                                            # 87 unit tests of the switcher logic and layout
```

Settings (menu-bar icon › Settings…): keyboard shortcut (⌘Tab or ⌥Tab), windows or apps, open at login,
which display, delay, window previews, and what to show (minimized windows, other
Spaces, hidden apps, apps with no open windows). Missing permissions appear at the top with a button to
System Settings. Launching the app again also opens Settings. **Pause** in the menu hands ⌘Tab back to
macOS until you choose **Resume**; the menu-bar icon dims while paused.

**Mouse › Reverse scroll wheel direction** flips a mouse wheel's scrolling without touching the trackpad,
which macOS can't do on its own (its Natural scrolling setting covers both). Trackpad events
carry a gesture phase and a wheel's don't, which is how the two are told apart; the Magic Mouse
scrolls in gestures too, so it counts as a trackpad. The scroll tap runs only while this is on, and
it isn't affected by Pause.

## Architecture

```
Sources/SwitcherCore/            pure logic, no permissions, fully unit-tested
  SwitcherModel.swift            app layout: GNOME's AppSwitcherPopup state machine (_select, _keyPressHandler, …)
  WindowSwitcherModel.swift      window layout: one tile per window, by window recency
  Layout.swift                   GNOME metrics, icon and preview fitting, thumbnail placement
  Keymap.swift                   key codes → commands (Tab, `, arrows, Q, W, H, F4, Esc, Return)
  ScrollEvent.swift              mouse wheel or trackpad, and reversing a scroll event
  MRUList.swift                  most-recently-used ordering
Sources/TaskSwitcher/            the app
  EventTap.swift                 a CGEvent tap on its own thread (keyboard, and mouse scrolling)
  KeyboardInterceptor.swift      the shortcut; modal while the popup is open
  WindowInventory.swift          apps + windows via Accessibility; other-Space windows via SkyLight,
                                 checked through Accessibility so apps' leftover hidden windows stay out
  WindowMRUTracker.swift         window recency across apps and Spaces, from AX focus notifications
  Activator.swift                raise/focus windows, activate/hide/quit apps, close windows
  ThumbnailProvider.swift        ScreenCaptureKit previews, cached
  SwitcherController.swift       one session at a time, either layout: timers, hover rules, live removal
  SwitcherViews.swift            the panels, drawn to GNOME's specs, on Liquid Glass or solid; mouse handling
  PreferencesView.swift          SwiftUI settings window
  PrivateAPI.swift               _AXUIElementGetWindow, Spaces queries, focusing a window by number,
                                 ⌘Tab hot-key toggle (all looked up at runtime)
```

## Limitations

- **Overriding ⌘Tab** uses a private call to switch the Dock's own ⌘Tab, ⇧⌘Tab and ⌘` off while Task
  Switcher is running and catching keys (not while paused or before Accessibility is granted). Quitting,
  pausing, or `kill`/logout turns them back on. Only a crash leaves them off: relaunch Task Switcher and
  quit it, or log out, to get them back.
- **Windows on other Spaces** rely on private calls. They're found through SkyLight. Apps leave them out
  of their Accessibility window lists, so Task Switcher looks each one's Accessibility element up by number,
  as AltTab does. The lookup is cached, and up to 80 ms the first time a window is seen.
- **Window history** starts from the stacking order on the current Space when Task Switcher launches.
  Windows you haven't used since come after the ones you have.
- **Secure input** (password fields) blocks all keyboard event taps, so the shortcut does nothing while
  secure input is on.
- **Screenshots** in `docs/` were made with preview tools that have since been removed to keep the
  code small, so they can't be redrawn from this source.
- **Not yet verified on a real screen:** mouse interaction. Verified: keyboard flow, popup timing, quick
  switch, Esc and ⌘`, and switching between two windows of one app and to a window on another Space,
  all using synthetic key events against the running app.
- Not implemented: GNOME's Alt+Esc (cycle windows without a popup).

## Research

### Contexts (contexts.co)

Contexts 3.9 costs $9.99. Its last release (3.9.0, Aug 2022) added Apple Silicon support, and the site
lists Ventura, Sonoma and Sequoia. It is **window**-oriented rather than app-oriented:

- An auto-hiding **sidebar** lists windows grouped by Space.
- A **⌘Tab/⌥Tab panel** lists windows in last-active order. It shows after a short delay, starts on the
  second item, and acts on release. **⌘`** limits it to the frontmost app.
- **Search** (⌃Space) does fuzzy matching. **Fast Search** lets you hold Fn and type 1–2 letters.
- **Actions** in the panel: ⌘W, ⌘Q, ⌘M, ⌘H.
- Other features: per-switcher settings, filtering by Space, a trackpad gesture switcher, and
  numbered shortcuts.
- It needs Accessibility only.

Task Switcher borrows its menu-bar form, the window-per-tile list, the delay-then-release flow, the
in-switcher Q/W/H actions and "relaunch opens settings". Its visuals and keys follow Ubuntu instead.

### Existing tools

No macOS app reproduces GNOME's grouped app switcher with drop-down window previews; the projects
that mention GNOME target Linux or Windows. What exists:

| Tool | Type | Model | Notes |
|---|---|---|---|
| macOS ⌘Tab + ⌘` | built-in | apps; windows of the front app | No previews in the switcher itself |
| [AltTab](https://github.com/lwouis/alt-tab-macos) | open source (GPL-3) | windows (Windows-style) | The most popular free option, ⌥Tab by default; version 11 added paid Pro features ([ifun.de](https://www.ifun.de/alttab-fuer-macos-version-11-fuehrt-kostenpflichtige-pro-funktionen-ein-280849/)). The natural base for a GNOME-style mode upstream |
| [Contexts](https://contexts.co/) | paid, $9.99 | windows, sidebar, search | No release since 2022 |
| [Witch](https://manytricks.com/witch/) | paid, $14 | apps/windows/tabs, configurable | Several switchers with their own sort order, plus search |
| [DockDoor](https://github.com/ejbills/DockDoor) | open source (GPL-3) | Dock hover previews + alt-tab-style switcher | Swift/SwiftUI |
| [HyperSwitch](https://alternativeto.net/software/hyperswitch/) | free | windows | Status unclear (dev builds) |
| [Cyclist](https://github.com/pszypowicz/cyclist) | open source | apps, vertical text list, MRU | Replaces ⌘Tab; macOS 26+ |
| [Switch](https://github.com/Sanyam-G/switch) | open source | windows; ⌥` for the same app | macOS 14+ |
| [alttab-macos](https://dev.to/sergio_farfn_b071cafc7ed/i-built-a-windows-style-alttab-window-switcher-for-macos-in-pure-swift-4pp7) | open source (MIT) | windows | Small pure-Swift/AppKit rewrite with a non-activating panel |
| [tab](https://github.com/zeus-12/tab) | open source | windows | Swift alt-tab alternative |
| [Hammerspoon AppWindowSwitcher](https://hammerspoon.org/Spoons/AppWindowSwitcher.html) | Lua spoon | app-aware, keyboard-driven | Scriptable, no GUI |
| [Raycast Switch Windows](https://www.raycast.com/changelog/macos-v1/1-19-0.md) | launcher command | searchable window list | Plus extensions such as [App Hopper](https://www.raycast.com/chenghsj/app-hopper-window-and-tab-switcher) |
| [Classic App Switcher](https://extensions.gnome.org/extension/8849/classic-app-switcher/), [gala-alt-tab-plus](https://github.com/markstory/gala-alt-tab-plus), [MacAppSwitcher](https://github.com/hdlx/MacAppSwitcher) | GNOME / elementary / Windows | the reverse direction | Mac-style switching on other desktops, or GNOME-style on Windows |

Sources: [contexts.co](https://contexts.co/), [Contexts changelog](https://contexts.co/whats-new/),
[GNOME Shell source](https://github.com/GNOME/gnome-shell) (`js/ui/altTab.js`, `js/ui/switcherPopup.js`,
`data/theme/gnome-shell-sass/`), [Yaru theme](https://github.com/ubuntu/yaru),
[AlternativeTo](https://alternativeto.net/software/alttab/), [MakeUseOf](https://www.makeuseof.com/tag/mac-app-switchers/).
