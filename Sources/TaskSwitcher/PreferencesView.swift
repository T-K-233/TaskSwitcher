import Combine
import ServiceManagement
import SwiftUI

final class PreferencesState: ObservableObject {
    let accessibilityGranted: () -> Bool
    let screenRecordingGranted: () -> Bool
    let requestScreenRecording: () -> Void

    @Published var axGranted = false
    @Published var screenGranted = false
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled {
        didSet {
            guard launchAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            do {
                if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                DispatchQueue.main.async { self.launchAtLogin = SMAppService.mainApp.status == .enabled }
            }
        }
    }

    init(accessibilityGranted: @escaping () -> Bool, screenRecordingGranted: @escaping () -> Bool,
         requestScreenRecording: @escaping () -> Void) {
        self.accessibilityGranted = accessibilityGranted
        self.screenRecordingGranted = screenRecordingGranted
        self.requestScreenRecording = requestScreenRecording
    }

    func refresh() {
        let ax = accessibilityGranted()
        let screen = screenRecordingGranted()
        if ax != axGranted { axGranted = ax }
        if screen != screenGranted { screenGranted = screen }
        let opensAtLogin = SMAppService.mainApp.status == .enabled
        if opensAtLogin != launchAtLogin { launchAtLogin = opensAtLogin }
    }
}

struct PreferencesView: View {
    @ObservedObject var state: PreferencesState
    @ObservedObject var updates: UpdateChecker

    @AppStorage(AppSettings.Key.trigger) private var trigger = TriggerKey.command.rawValue
    @AppStorage(AppSettings.Key.layout) private var layout = SwitcherLayoutMode.windows.rawValue
    @AppStorage(AppSettings.Key.placement) private var placement = Placement.activeScreen.rawValue
    @AppStorage(AppSettings.Key.windowPreviews) private var windowPreviews = false
    @AppStorage(AppSettings.Key.includeMinimized) private var includeMinimized = true
    @AppStorage(AppSettings.Key.includeHiddenApps) private var includeHiddenApps = true
    @AppStorage(AppSettings.Key.includeOtherSpaces) private var includeOtherSpaces = true
    @AppStorage(AppSettings.Key.includeAppsWithoutWindows) private var includeAppsWithoutWindows = false
    @AppStorage(AppSettings.Key.popupDelay) private var popupDelay = 150
    @AppStorage(AppSettings.Key.reverseMouseScrolling) private var reverseMouseScrolling = false
    private let returnedFromSystemSettings = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)

    var body: some View {
        Form {
            if isMissingPermission {
                Section("Permissions") {
                    if !state.axGranted {
                        permissionRow("Accessibility", detail: reverseMouseScrolling
                                      ? "Required for the keyboard shortcut and mouse scrolling"
                                      : "Required for the keyboard shortcut") {
                            open("Privacy_Accessibility")
                        }
                    }
                    if windowPreviews && !state.screenGranted {
                        permissionRow("Screen & System Audio Recording", detail: "Required for window previews") {
                            state.requestScreenRecording()
                            open("Privacy_ScreenCapture")
                        }
                    }
                }
            }
            Section {
                Picker(selection: $trigger) {
                    Text("⌘Tab").tag(TriggerKey.command.rawValue)
                    Text("⌥Tab").tag(TriggerKey.option.rawValue)
                } label: {
                    Text("Keyboard shortcut")
                    Text("Press \(modifier)` to switch between windows of the current app.")
                }
                Picker("Switch between", selection: $layout) {
                    Text("Windows").tag(SwitcherLayoutMode.windows.rawValue)
                    Text("Apps").tag(SwitcherLayoutMode.apps.rawValue)
                }
                Toggle("Open at login", isOn: $state.launchAtLogin)
            }

            Section("Appearance") {
                Picker("Show on", selection: $placement) {
                    Text("Display with active window").tag(Placement.activeScreen.rawValue)
                    Text("Display with pointer").tag(Placement.pointerScreen.rawValue)
                    Text("Main display").tag(Placement.primaryScreen.rawValue)
                }
                Slider(value: delay, in: 0...500, step: 50) {
                    Text("Delay before showing")
                } minimumValueLabel: {
                    Text("Short")
                } maximumValueLabel: {
                    Text("Long")
                }
                Toggle(isOn: $windowPreviews) {
                    Text("Show window previews")
                    Text("Needs permission to record the screen. When off, tiles show app icons.")
                }
            }

            Section("Show in Switcher") {
                Toggle("Minimized windows", isOn: $includeMinimized)
                Toggle("Windows on other Spaces", isOn: $includeOtherSpaces)
                Toggle("Hidden apps", isOn: $includeHiddenApps)
                Toggle("Apps with no open windows", isOn: $includeAppsWithoutWindows)
            }

            Section("Mouse") {
                Toggle("Reverse scroll wheel direction", isOn: $reverseMouseScrolling)
            }

            Section("Updates") {
                LabeledContent {
                    if case .available = updates.status {
                        Button("Download…", action: updates.openDownloadPage)
                    } else {
                        Button("Check for Updates", action: updates.check)
                            .disabled(updates.status == .checking)
                    }
                } label: {
                    Text("Version \(updates.installedVersion)")
                    Text(updateStatus)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { state.refresh() }
        .onReceive(returnedFromSystemSettings) { _ in state.refresh() }
        .onChange(of: windowPreviews) { _, isOn in
            state.refresh()
            if isOn && !state.screenGranted { state.requestScreenRecording() }
        }
    }

    private var isMissingPermission: Bool {
        !state.axGranted || (windowPreviews && !state.screenGranted)
    }

    private var updateStatus: String {
        switch updates.status {
        case .notChecked: "Checks GitHub only when you ask."
        case .checking: "Checking…"
        case .upToDate: "You have the latest version."
        case .available(let version): "Version \(version) is available."
        case .failed: "Could not check for updates. Try again later."
        }
    }

    private var modifier: String {
        TriggerKey(rawValue: trigger)?.symbol ?? "⌘"
    }

    private var delay: Binding<Double> {
        Binding(get: { Double(popupDelay) }, set: { popupDelay = Int($0.rounded()) })
    }

    private func permissionRow(_ title: String, detail: String, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            VStack(alignment: .leading) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open System Settings", action: action)
        }
    }

    private func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
