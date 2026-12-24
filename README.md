<img src="docs/icon.png" width="128" alt="Task Switcher icon">

# Task Switcher

Task Switcher replaces the macOS **⌘Tab** switcher with the Ubuntu (GNOME Shell) switcher. Each window has a tile, with an optional preview. The most recently used window is first.

![Window layout on Liquid Glass](docs/screenshots/07-liquid-glass.png)

On macOS 26 and later, the panels use Liquid Glass. On earlier versions, they are solid gray. The switcher is always dark, as in Ubuntu:

![Window layout, solid](docs/screenshots/01-window-switcher.png)

## How it works

The behavior and sizes come from the GNOME Shell source (`js/ui/altTab.js`, `js/ui/switcherPopup.js`).

| Key | Action |
|---|---|
| ⌘Tab, ⇧⌘Tab | Open the switcher and move forward or backward. Two quick ⌘Tabs go back to the first window. |
| ⌘` | Show the windows of the current app only |
| ← → ↑ ↓ | Move the selection |
| Q, W, H | Quit the app, close the window, hide the app |
| Esc | Cancel |
| Release ⌘ | Go to the selected window |

The shortcut also works in a remote desktop session, such as RustDesk. The remote computer does not get the Tab key.

There are two layouts. **Windows** shows one tile for each window, across all apps and Spaces. **Apps** shows one icon for each app, with its windows below the selected app:

![App layout](docs/screenshots/08-liquid-glass-apps.png)

The popup shows after 150 ms, so a quick ⌘Tab has no popup. You can also point, click and scroll in the switcher. When you select a window on another Space, macOS goes to that Space.

Differences from GNOME:

- **H** hides the app, as in the macOS switcher.
- The Apps layout shows the windows immediately. GNOME waits 500 ms.
- The popup shows on the display with the active window. GNOME uses the primary display.
- Window previews are 4:3. GNOME uses squares.
- The panels stay 16 pt from the screen edge.

## Install

1. Download the `.dmg` file from the [latest release](https://github.com/T-K-233/TaskSwitcher/releases/latest) and open it.
2. Drag **Task Switcher** to **Applications**.
3. Open the app. It is not notarized by Apple, so macOS blocks it the first time. Go to System Settings › Privacy & Security and click **Open Anyway**.

## Build and run

You need macOS 14 or later and the Command Line Tools.

1. Make a signing certificate. Do this one time only:

   ```bash
   scripts/create-signing-identity.sh
   ```

2. Build the app:

   ```bash
   scripts/build-app.sh
   ```

3. Open the app:

   ```bash
   open "build/Task Switcher.app"
   ```

Task Switcher needs one permission in System Settings › Privacy & Security:

- **Accessibility**, for the shortcut, and to list, focus and close windows

Window previews are optional and need one more permission:

- **Screen & System Audio Recording**. Task Switcher asks for it only when you turn on **Show window previews** in Settings. Without it, the tiles show app icons. macOS has no permission for screen images only. Task Switcher does not record audio.

macOS links the permissions to the code signature. The certificate keeps the signature the same, so the permissions stay on after each build. Without it, you must allow the permissions again after each build.

To use a different certificate:

```bash
SIGN_IDENTITY="My Developer Certificate" scripts/build-app.sh
```

To make the installer (`.dmg`) for Apple silicon and Intel:

```bash
scripts/build-dmg.sh
```

To remove the certificate:

```bash
security delete-identity -c "Task Switcher Local Signing" ~/Library/Keychains/login.keychain-db
```

To run the unit tests:

```bash
scripts/test.sh
```

## Settings

Click the menu-bar icon, then **Settings…**. To open Settings, you can also open Task Switcher again.

- **Keyboard shortcut**: ⌘Tab or ⌥Tab
- **Switch between**: windows or apps
- **Open at login**
- **Show on**: the display with the active window, the display with the pointer, or the main display
- **Delay before showing**
- **Show window previews**: off until you allow screen recording
- **Show in Switcher**: minimized windows, windows on other Spaces, hidden apps, apps with no open windows

If a permission is missing, Settings shows it at the top. While Settings is open, it is in the switcher too.

**Reverse scroll wheel direction** reverses a mouse scroll wheel and does not change the trackpad. The Magic Mouse scrolls like a trackpad, so this setting does not reverse it.

**Check for Updates** in the menu or in Settings asks GitHub for the latest release. If there is a newer version, **Download…** opens its page. Task Switcher does not check by itself and does not install updates.

**Pause** in the menu gives ⌘Tab back to macOS. The menu-bar icon is dim while Task Switcher is paused. Click **Resume** to use Task Switcher again.

Task Switcher captures previews only while the popup is on screen. It keeps them in memory only.

## Source

`Sources/SwitcherCore` has the logic. It needs no permissions and has unit tests.

- `SwitcherModel`, `WindowSwitcherModel`: the Apps and Windows layouts
- `Layout`: sizes and positions
- `Keymap`, `ScrollEvent`: key commands and scroll reversal
- `AppVersion`: the order of release versions
- `MakeKeyWindowRecord`: the click that gives a window keyboard focus

`Sources/TaskSwitcher` is the app.

- `EventTap`, `KeyboardInterceptor`: keyboard and scroll events
- `WindowInventory`, `WindowMRUTracker`: the window list and the order of last use
- `Activator`, `PrivateAPI`: focus, raise, hide, quit and close
- `ThumbnailProvider`, `SwitcherViews`, `SwitcherController`: previews, panels and the switcher session
- `PreferencesView`, `SettingsWindow`: Settings
- `UpdateChecker`: the check for a newer release

The source has no comments. Names and tests explain the code.

## Limitations

- Private macOS calls turn the macOS ⌘Tab off and find windows on other Spaces. After a crash, the macOS ⌘Tab stays off. To get it back, open and quit Task Switcher.
- The first search for a window on another Space can take 80 ms.
- At launch, the window order comes from the window stack on the current Space.
- Password fields block the shortcut.
- The pointer is not tested on a real screen.
- GNOME Alt+Esc is not available.

Similar apps: [AltTab](https://github.com/lwouis/alt-tab-macos), [Contexts](https://contexts.co/), [Witch](https://manytricks.com/witch/), [DockDoor](https://github.com/ejbills/DockDoor).

## License

CC0 1.0 Universal. See [LICENSE](LICENSE).
