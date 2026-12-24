import AppKit
import SwitcherCore

final class UpdateChecker: ObservableObject {
    enum Status: Equatable {
        case notChecked, checking, upToDate, available(AppVersion), failed
    }

    private struct Release: Decodable {
        let tag_name: String
    }

    private static let latestRelease = URL(string: "https://api.github.com/repos/T-K-233/TaskSwitcher/releases/latest")!
    private static let downloadPage = URL(string: "https://github.com/T-K-233/TaskSwitcher/releases/latest")!
    private static let timeout: TimeInterval = 15
    private static let httpOK = 200

    let installedVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    @Published private(set) var status = Status.notChecked

    func check() {
        guard status != .checking else { return }
        status = .checking
        Task { @MainActor in status = await fetchStatus() }
    }

    func openDownloadPage() {
        NSWorkspace.shared.open(Self.downloadPage)
    }

    private func fetchStatus() async -> Status {
        let request = URLRequest(url: Self.latestRelease, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: Self.timeout)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == Self.httpOK,
              let release = try? JSONDecoder().decode(Release.self, from: data),
              let latest = AppVersion(release.tag_name),
              let installed = AppVersion(installedVersion)
        else { return .failed }
        return installed < latest ? .available(latest) : .upToDate
    }
}
