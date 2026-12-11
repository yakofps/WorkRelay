import Foundation
import SwiftUI
@preconcurrency import UserNotifications

struct RelayUpdate: Comparable {
    let version: String
    let url: URL
    private var parts: [Int] { version.split(separator: ".").compactMap { Int($0) } }
    static func <(a: Self, b: Self) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
    static func ==(a: Self, b: Self) -> Bool { a.version == b.version }

    private static let repo = "https://github.com/yakofps/WorkRelay"
    static let releasesURL = URL(string: "https://api.github.com/repos/yakofps/WorkRelay/releases?per_page=30")!
    static let readmeURL = URL(string: "https://raw.githubusercontent.com/yakofps/WorkRelay/main/README.md")!
    static func valid(_ s: String) -> Bool {
        s.range(of: #"^(?:0|[1-9][0-9]{0,5})\.(?:0|[1-9][0-9]{0,5})\.(?:0|[1-9][0-9]{0,5})$"#, options: .regularExpression) != nil &&
            s.unicodeScalars.allSatisfy { $0.value == 46 || (48...57).contains($0.value) }
    }
    static func local(_ version: String) -> Self? {
        guard valid(version) else { return nil }
        return Self(version: version, url: URL(string: repo)!)
    }
    private struct Release: Decodable {
        struct Asset: Decodable { let name: String; let browser_download_url: String; let state: String }
        let tag_name: String
        let draft: Bool
        let assets: [Asset]
    }
    static func archSuffix() -> String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }
    static func fromReleases(_ data: Data, arch: String = archSuffix()) throws -> [Self] {
        guard data.count <= 2_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
        let releases = try JSONDecoder().decode([Release].self, from: data)
        return releases.compactMap { release in
            guard !release.draft, release.tag_name.count < 48,
                  let re = try? NSRegularExpression(pattern: #"^(?:macos-)?v?([0-9.]+)(?:-beta(?:\.[0-9]+)?)?$"#),
                  let m = re.firstMatch(in: release.tag_name, range: NSRange(release.tag_name.startIndex..., in: release.tag_name)),
                  let v = Range(m.range(at: 1), in: release.tag_name),
                  valid(String(release.tag_name[v])) else { return nil }
            let version = String(release.tag_name[v])
            let base = repo + "/releases/download/" + release.tag_name + "/"
            let assetName = "WorkRelay-\(version)-macOS-\(arch)"
            guard let asset = release.assets.first(where: {
                $0.state == "uploaded" && ($0.name == assetName + "-beta.zip" || $0.name == assetName + ".zip") &&
                $0.browser_download_url == base + $0.name
            }), let url = URL(string: asset.browser_download_url) else { return nil }
            return Self(version: version, url: url)
        }
    }
    static func fromReadme(_ data: Data, arch: String = archSuffix()) -> [Self] {
        guard data.count < 262144, let text = String(data: data, encoding: .utf8) else { return [] }
        let base = NSRegularExpression.escapedPattern(for: repo)
        let suffix = NSRegularExpression.escapedPattern(for: arch)
        let pattern = #"\]\(("# + base + #"/raw/[a-f0-9]{40}/WorkRelay-([0-9.]+)-macOS-"# + suffix + #"(?:-beta)?\.zip)\)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        return re.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            guard let u = Range(m.range(at: 1), in: text), let v = Range(m.range(at: 2), in: text),
                  let url = URL(string: String(text[u])), valid(String(text[v])) else { return nil }
            return Self(version: String(text[v]), url: url)
        }
    }
    static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("WorkRelay-macOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, data.count <= 2_000_000 else { throw URLError(.badServerResponse) }
        return data
    }
}

@MainActor final class RelayUpdateMonitor: ObservableObject {
    static let shared = RelayUpdateMonitor()
    private static let notifyKey = "workrelay.updateNotifications.v1"
    private static let notifiedKey = "workrelay.updateNotifiedVersion.v1"
    @Published private(set) var available: RelayUpdate?
    @Published private(set) var state: CheckState = .idle
    @Published private(set) var canNotify = UserDefaults.standard.bool(forKey: notifyKey)
    @Published private(set) var permissionNeeded = false
    private var periodic: Task<Void, Never>?
    enum CheckState { case idle, checking, current, failed }
    func start() {
        guard periodic == nil else { return }
        periodic = Task {
            while !Task.isCancelled {
                await check()
                do { try await Task.sleep(for: .seconds(21600)) } catch { return }
            }
        }
    }
    func setNotifications(_ enabled: Bool) {
        canNotify = enabled
        UserDefaults.standard.set(enabled, forKey: Self.notifyKey)
        permissionNeeded = false
        if enabled {
            Task {
                let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
                guard canNotify else { return }
                permissionNeeded = !granted
                if granted { await alertIfNeeded() }
            }
        }
    }
    func check() async {
        guard state != .checking else { return }
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let installed = RelayUpdate.local(raw) else { state = .failed; return }
        state = .checking
        async let releases = try? RelayUpdate.fromReleases(RelayUpdate.fetch(RelayUpdate.releasesURL))
        async let fallback = try? RelayUpdate.fromReadme(RelayUpdate.fetch(RelayUpdate.readmeURL))
        let (primary, secondary) = await (releases, fallback)
        let options = (secondary ?? []) + (primary ?? [])
        guard !options.isEmpty else { state = .failed; return }
        available = options.filter { $0 > installed }.max()
        state = .current
        await alertIfNeeded()
    }
    private func alertIfNeeded() async {
        guard canNotify, let update = available else { return }
        let prior = UserDefaults.standard.string(forKey: Self.notifiedKey).flatMap(RelayUpdate.local)
        guard prior.map({ $0 < update }) ?? true else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard canNotify, available?.version == update.version else { return }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            permissionNeeded = true
            return
        }
        permissionNeeded = false
        let content = UNMutableNotificationContent()
        let tr = RelayLanguage.selected.locale.language.languageCode?.identifier == "tr"
        content.title = "WorkRelay \(update.version)"
        content.body = tr ? "Yeni sürüm hazır. WorkRelay’i açıp GitHub’dan indir." : "An update is available. Open WorkRelay to download it from GitHub."
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: "workrelay-update-\(update.version)", content: content, trigger: nil))
            if canNotify { UserDefaults.standard.set(update.version, forKey: Self.notifiedKey) }
        } catch { permissionNeeded = true }
    }
}

@MainActor struct RelayUpdateView: View {
    @Environment(\.locale) private var locale
    @ObservedObject private var updates = RelayUpdateMonitor.shared
    var preview = false
    private func l(_ tr: String, _ en: String) -> String { locale.language.languageCode?.identifier == "tr" ? tr : en }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let update = updates.available, !preview {
                Label(l("Yeni sürüm: ", "New version: ") + update.version, systemImage: "arrow.down.circle")
                Link(l("GitHub’dan indir", "Download from GitHub"), destination: update.url)
            }
            Toggle(l("Yeni sürüm geldiğinde bildir", "Notify me about new versions"), isOn: Binding(
                get: { !preview && updates.canNotify }, set: { updates.setNotifications($0) }))
                .disabled(preview)
            Button(l("Güncellemeyi denetle", "Check for updates")) { Task { await updates.check() } }
                .disabled(preview || updates.state == .checking)
            if !preview && updates.permissionNeeded {
                Text(l("Sistem Ayarları → Bildirimler’den WorkRelay’e izin ver.", "Allow WorkRelay in System Settings → Notifications."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !preview && updates.state == .failed {
                Text(l("GitHub’dan sürüm doğrulanamadı.", "Could not verify a version on GitHub."))
                    .font(.caption).foregroundStyle(.secondary)
            } else if !preview && updates.state == .current && updates.available == nil {
                Text(l("Daha yeni bir Mac sürümü yok.", "No newer Mac build was found."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
    }
}

func testRelayUpdates() throws {
    let before = RelayUpdate.local("0.9.9")!
    let after = RelayUpdate.local("0.10.0")!
    let pin = String(repeating: "a", count: 40)
    let repo = "https://github.com/yakofps/WorkRelay"
    let readme = """
    [valid](\(repo)/raw/\(pin)/WorkRelay-0.10.0-macOS-arm64-beta.zip)
    [other platform](\(repo)/raw/\(pin)/WorkRelay-900.0.0-Windows-x64-Preview.zip)
    [movable ref](\(repo)/raw/main/WorkRelay-400.0.0-macOS-arm64-beta.zip)
    [wrong repo](https://github.com/someone/WorkRelay/raw/\(pin)/WorkRelay-999.0.0-macOS-arm64-beta.zip)
    [outside](https://example.com/\(repo)/raw/\(pin)/WorkRelay-900.0.0-macOS-arm64-beta.zip)
    """
    func release(_ version: String, draft: Bool = false, incorrect: Bool = false) -> [String: Any] {
        let name = "WorkRelay-\(version)-macOS-arm64-beta.zip"
        let tag = "macos-v\(version)-beta"
        let base = incorrect ? "https://example.com" : repo
        return ["tag_name": tag, "draft": draft, "assets": [
            ["name": name, "state": "uploaded", "browser_download_url": "\(base)/releases/download/\(tag)/\(name)"]
        ]]
    }
    let data = try JSONSerialization.data(withJSONObject: [
        release("0.11.0"), release("7.0.0", draft: true), release("8.0.0", incorrect: true)
    ])
    let published = try RelayUpdate.fromReleases(data, arch: "arm64")
    guard before < after, after > before, after == RelayUpdate.local("0.10.0"),
          RelayUpdate.local("0.09.10") == nil,
          RelayUpdate.fromReadme(Data(readme.utf8), arch: "arm64") == [after],
          RelayUpdate.fromReadme(Data(readme.utf8), arch: "x86_64").isEmpty,
          published.map(\.version) == ["0.11.0"] else {
        throw RelayControlError("GitHub update selector self-test failed.")
    }
    print("PASS: numeric update ordering, Releases and pinned README, draft, platform and origin validation.")
}

