import AppKit
import SwiftUI
import Security
import Foundation
import Darwin

struct RelayAppGrant: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let path: String
    let requirement: String
}

private struct ManagedAppReceipt: Codable {
    let bundle: String
    let process: Identity
}

struct RelayControlError: LocalizedError {
    let errorDescription: String?
    init(_ detail: String) { errorDescription = detail }
}

enum RelayAppPermissions {
    static let key = "workrelay.ownerApprovedAppControl.v1"
    static let bulkKey = "workrelay.openEligibleApps.v1"
    static var bulk: Bool { UserDefaults.standard.bool(forKey: bulkKey) }
    private typealias InstalledApp = (url: URL, id: String, name: String)
    private static func applicationRoots(_ home: URL) -> [String] {
        ["/Applications", "/System/Applications", home.path + "/Applications"]
    }

    private static func installedApp(_ selected: URL) -> InstalledApp? {
        let url = selected.resolvingSymlinksInPath().standardizedFileURL
        guard rooted(url), let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
              bundle.executableURL != nil else { return nil }
        return (url, id, url.deletingPathExtension().lastPathComponent)
    }

    private static func eligible(_ selected: URL) -> InstalledApp? {
        guard let app = installedApp(selected), supported(id: app.id, name: app.name) else { return nil }
        return app
    }
    @MainActor static func installedIDs() -> [String] {
        var ids = Set<String>()
        for root in applicationRoots(FileManager.default.homeDirectoryForCurrentUser) {
            guard let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: root),
                    includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in walker.prefix(3000) {
                if url.pathExtension.lowercased() != "app" { continue }
                walker.skipDescendants()
                if let app = eligible(url), NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id)?
                    .resolvingSymlinksInPath().standardizedFileURL == app.url {
                    ids.insert(app.id)
                }
            }
        }
        return ids.sorted()
    }
    @MainActor static func launchGrant(_ id: String, bulkEnabled: Bool = bulk,
                                       explicitGrants: [RelayAppGrant] = grants()) throws -> RelayAppGrant {
        if let grant = explicitGrants.first(where: { $0.id == id }) { return grant }
        guard bulkEnabled, validBundle(id), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
              eligible(url)?.id == id else { throw RelayControlError("This installed app is not permitted in WorkRelay.") }
        return try enroll(url)
    }

    static func grants() -> [RelayAppGrant] {
        guard let data = UserDefaults.standard.data(forKey: key), data.count < 131072,
              let items = try? JSONDecoder().decode([RelayAppGrant].self, from: data) else { return [] }
        return items
    }
    static func save(_ grants: [RelayAppGrant]) throws {
        guard grants.count <= 32 else { throw RelayControlError("Up to 32 apps can be approved.") }
        UserDefaults.standard.set(try JSONEncoder().encode(grants), forKey: key)
    }
    static func rooted(_ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        return url.pathExtension.lowercased() == "app" &&
            applicationRoots(home).contains { root in
                let prefix = root + "/"
                guard url.path.hasPrefix(prefix) else { return false }
                return !url.path.dropFirst(prefix.count).split(separator: "/").dropLast()
                    .contains { $0.lowercased().hasSuffix(".app") || $0 == "Contents" }
            }
    }
    static func supported(id: String, name: String) -> Bool {
        let protected = ["com.apple.finder", "com.apple.systempreferences", "com.apple.securityagent",
                         "com.apple.keychainaccess", "com.apple.activitymonitor", "com.apple.scripteditor2",
                         "com.apple.automator", "com.apple.shortcuts", "com.apple.installer",
                         "com.apple.diskutility", "com.apple.loginwindow", "com.apple.feedbackassistant"]
        let bundle = id.lowercased()
        let combined = name.lowercased() + " " + bundle
        let unsafe = ["terminal", "iterm", "ghostty", "warp", "wezterm", "password", "bitwarden",
                      "workrelay", "desktop commander", "desktopcommander", "tailscale", "mullvad",
                      "vpn", "anydesk", "teamviewer", "remote desktop", "remotedesktop", "keychain"]
        return validBundle(id) && !protected.contains(bundle) && !unsafe.contains { combined.contains($0) }
    }
    static func code(_ url: URL) throws -> SecStaticCode {
        var value: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(rawValue: 0), &value) == errSecSuccess,
              let value else { throw RelayControlError("The selected app signature could not be read.") }
        return value
    }
    static func enroll(_ selected: URL) throws -> RelayAppGrant {
        guard let app = installedApp(selected) else {
            throw RelayControlError("Choose an installed .app from Applications.")
        }
        guard supported(id: app.id, name: app.name) else {
            throw RelayControlError("This app is not eligible for agent control.")
        }
        let signed = try code(app.url)
        var req: SecRequirement?
        var label: CFString?
        guard SecCodeCopyDesignatedRequirement(signed, SecCSFlags(rawValue: 0), &req) == errSecSuccess,
              let req, SecRequirementCopyString(req, SecCSFlags(rawValue: 0), &label) == errSecSuccess,
              let label, SecStaticCodeCheckValidity(signed, SecCSFlags(rawValue: 0), req) == errSecSuccess else {
            throw RelayControlError("This app does not have a verifiable signature.")
        }
        return .init(id: app.id, name: app.name, path: app.url.path, requirement: label as String)
    }
    static func verified(_ grant: RelayAppGrant) throws -> URL {
        let url = URL(fileURLWithPath: grant.path).resolvingSymlinksInPath().standardizedFileURL
        guard rooted(url), url.path == grant.path, supported(id: grant.id, name: grant.name),
              Bundle(url: url)?.bundleIdentifier == grant.id else {
            throw RelayControlError("The approved app moved or changed. Approve it again in WorkRelay.")
        }
        var req: SecRequirement?
        let signed = try code(url)
        guard SecRequirementCreateWithString(grant.requirement as CFString, SecCSFlags(rawValue: 0), &req) == errSecSuccess,
              let req, SecStaticCodeCheckValidity(signed, SecCSFlags(rawValue: 0), req) == errSecSuccess else {
            throw RelayControlError("The approved app signature changed. Approve it again in WorkRelay.")
        }
        return url
    }
}

@MainActor struct RelayAppControlsView: View {
    @Environment(\.locale) private var locale
    @State private var apps = RelayAppPermissions.grants()
    @State private var selected: RelayAppGrant?
    @State private var warning: String?
    @AppStorage(RelayAppPermissions.bulkKey) private var bulk = false
    @State private var confirmBulk = false
    let preview: Bool
    private var tr: Bool { locale.language.languageCode?.identifier == "tr" }
    private func l(_ turkish: String, _ english: String) -> String { tr ? turkish : english }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(l("Uygun tüm uygulamaları açabilsin", "Allow all eligible apps"), isOn: Binding(
                get: { !preview && bulk }, set: { if $0 { confirmBulk = true } else { bulk = false } }))
                .disabled(preview)
                .confirmationDialog(l("Toplu uygulama izni", "Allow apps in bulk"), isPresented: $confirmBulk, titleVisibility: .visible) {
                    Button(l("İzin ver", "Allow")) { bulk = true }
                    Button(l("Vazgeç", "Cancel"), role: .cancel) {}
                } message: {
                    Text(l("Ajan aktif oturumda imzası doğrulanan kurulu uygulamaları tek tek izin istemeden açabilir. Hassas uygulamalar ve rastgele komutlar kapsam dışı kalır.",
                           "During a session, the agent can open installed apps with verified signatures without asking one by one. Sensitive apps and arbitrary commands remain excluded."))
                }
            Text(l("Ajan yalnızca aynı oturumda kendi açtığı uygulamaları normal şekilde kapatabilir.",
                   "The agent can only quit apps it opened in the same session."))
                .font(.caption).foregroundStyle(.secondary)
            if !preview {
                ForEach(apps) { app in
                    HStack {
                        Label(app.name, systemImage: "app")
                        Spacer()
                        Button(l("İzni kaldır","Revoke")) {
                            do { try RelayAppPermissions.save(apps.filter { $0.id != app.id }); apps = RelayAppPermissions.grants() }
                            catch { warning = error.localizedDescription }
                        }.buttonStyle(.borderless)
                    }
                }
            }
            Button(l("Uygulamaya izin ver…", "Approve an app…")) { choose() }.disabled(preview)
        }.padding(.vertical, 9)
        .alert(l("Ajan bu uygulamayı açabilsin mi?", "Allow the agent to open this app?"),
               isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
               presenting: selected) { grant in
            Button(l("İzin ver", "Approve")) {
                do { try RelayAppPermissions.save((apps.filter { $0.id != grant.id } + [grant]).sorted { $0.name < $1.name }); apps = RelayAppPermissions.grants() }
                catch { warning = error.localizedDescription }
                selected = nil
            }
            Button(l("Vazgeç", "Cancel"), role: .cancel) { selected = nil }
        } message: { grant in
            Text(grant.name + "\n" + l("Ajan başka bir oturumda açık olan kopyayı kapatamaz.", "An agent cannot quit an instance it did not open in the current session."))
        }
        .alert(l("Uygulama onayı", "App approval"),
               isPresented: Binding(get: { warning != nil }, set: { if !$0 { warning = nil } })) {
            Button(l("Tamam", "OK")) { warning = nil }
        } message: { Text(warning ?? "") }
    }
    private func choose() {
        let p = NSOpenPanel()
        p.prompt = l("Seç", "Choose")
        p.title = l("İzin verilecek uygulamayı seç", "Choose an app to approve")
        p.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        p.canChooseDirectories = false
        p.canChooseFiles = true
        p.treatsFilePackagesAsDirectories = false
        p.allowsMultipleSelection = false
        if p.runModal() == .OK, let url = p.url {
            do { selected = try RelayAppPermissions.enroll(url) }
            catch { warning = error.localizedDescription }
        }
    }
}

@MainActor private func relayOpen(
    _ grant: RelayAppGrant, _ url: URL, dir: URL, stillActive: () -> Bool
) async throws -> [String: Any] {
    guard stillActive(), healthyDirectory(dir),
          !FileManager.default.fileExists(atPath: dir.appendingPathComponent("status.stop").path) else {
        throw RelayControlError("No owner-started WorkRelay session is available.")
    }
    let fd = open(dir.appendingPathComponent("app-control.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, mode_t(0o600))
    guard fd >= 0 else { throw RelayControlError("App control is unavailable.") }
    defer { close(fd) }
    var lock = stat()
    guard fstat(fd, &lock) == 0, lock.st_uid == getuid(), lock.st_mode & S_IFMT == S_IFREG,
          lock.st_mode & 0o077 == 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        throw RelayControlError("Another app launch is in progress.")
    }
    defer { flock(fd, LOCK_UN) }
    guard NSRunningApplication.runningApplications(withBundleIdentifier: grant.id)
        .allSatisfy(\.isTerminated) else {
        return ["opened": false, "already_running": true]
    }
    let token = UUID().uuidString
    try writeLease(.init(bundle: grant.id, expires: leaseClock()+120), id: token, in: dir)
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    config.addsToRecentItems = false
    // Ask Launch Services for an instance created by this request, not a racing preexisting instance.
    config.createsNewApplicationInstance = true
    var recorded = false
    defer {
        if !recorded { try? writeString("done", dir.appendingPathComponent("done-"+token)) }
    }
    guard stillActive() else { throw RelayControlError("The session just ended.") }
    let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    guard stillActive(), app.bundleIdentifier == grant.id,
          app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path == url.path,
          !app.isTerminated, let exact = Identity(app.processIdentifier) else {
        throw RelayControlError("Launch ownership could not be verified; no quit permission was issued.")
    }
    let receipt = ManagedAppReceipt(bundle: grant.id, process: exact)
    try JSONEncoder().encode(receipt).write(to: dir.appendingPathComponent("managed-"+token), options: .atomic)
    recorded = true
    return ["opened": true, "bundle_id": grant.id, "app_token": token, "awake_seconds": 120]
}

@MainActor private func relayQuit(
    _ token: String, dir: URL, allowed: (String) -> Bool, stillActive: () -> Bool
) async throws -> [String: Any] {
    guard stillActive(), healthyDirectory(dir), UUID(uuidString: token)?.uuidString == token else {
        throw RelayControlError("An active session and an exact app token are required.")
    }
    let f = dir.appendingPathComponent("managed-"+token)
    guard let a = try? f.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
          a.isRegularFile == true, a.isSymbolicLink != true, (a.fileSize ?? 99999) < 8192,
          let data = try? Data(contentsOf: f),
          let receipt = try? JSONDecoder().decode(ManagedAppReceipt.self, from: data),
          allowed(receipt.bundle) else {
        throw RelayControlError("This app was not opened in the session or its approval was revoked.")
    }
    guard exactAlive(receipt.process), let app = NSRunningApplication(processIdentifier: receipt.process.pid),
          !app.isTerminated, app.bundleIdentifier == receipt.bundle else {
        return ["closed": true, "already_closed": true]
    }
    let wake = UUID().uuidString
    try writeLease(.init(bundle: receipt.bundle, expires: leaseClock()+15), id: wake, in: dir)
    defer { try? writeString("done",dir.appendingPathComponent("done-"+wake)) }
    for _ in 0..<35 {
        if processStopped(receipt.process.pid) == false { break }
        try await Task.sleep(for: .milliseconds(90))
    }
    guard stillActive(), allowed(receipt.bundle), exactAlive(receipt.process), processStopped(receipt.process.pid) == false else {
        throw RelayControlError("App is not ready for a normal quit; nothing was forced.")
    }
    guard app.terminate() else { return ["closed": false, "quit_requested": false] }
    for _ in 0..<35 {
        if app.isTerminated || !exactAlive(receipt.process) { return ["closed": true, "quit_requested": true] }
        try await Task.sleep(for: .milliseconds(90))
    }
    return ["closed": false, "quit_requested": true, "note": "The app may need a response to a save dialog. No force quit was used."]
}

func printRelayAppControlJSON(_ result: [String: Any]) throws {
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result))
}

@MainActor func relayAppControlCommand(_ args: [String]) async throws {
    if args == ["--app-control-list"] {
        var ids = Set(RelayAppPermissions.grants().map(\.id))
        if RelayAppPermissions.bulk { ids.formUnion(RelayAppPermissions.installedIDs()) }
        return try printRelayAppControlJSON(["bundle_ids": ids.sorted()])
    }
    guard args.count == 2, let dir = sessionDir(),
          let owner = savedRelayOwner(dir), exactAlive(owner) else {
        throw RelayControlError("Start a local WorkRelay session first.")
    }
    let current = { sessionDir()?.path == dir.path &&
        !FileManager.default.fileExists(atPath: dir.appendingPathComponent("status.stop").path) }
    if args[0] == "--app-control-open" {
        let grant = try RelayAppPermissions.launchGrant(args[1])
        let url = try RelayAppPermissions.verified(grant)
        try printRelayAppControlJSON(await relayOpen(grant, url, dir: dir, stillActive: current))
    } else if args[0] == "--app-control-close" {
        try printRelayAppControlJSON(await relayQuit(args[1], dir: dir, allowed: { id in
            (try? RelayAppPermissions.launchGrant(id)) != nil
        }, stillActive: current))
    } else {
        throw RelayControlError("Unknown app control.")
    }
}

@MainActor func testRelayAppControls() throws {
    let h = URL(fileURLWithPath: "/Users/example")
    func app(_ p: String) -> URL { URL(fileURLWithPath: p) }
    guard RelayAppPermissions.rooted(app("/Applications/Zen.app"), home: h),
          RelayAppPermissions.rooted(app("/Users/example/Applications/Editor.app"), home: h),
          RelayAppPermissions.rooted(app("/System/Applications/TextEdit.app"), home: h),
          !RelayAppPermissions.rooted(app("/Applications2/Forged.app"), home: h),
          !RelayAppPermissions.rooted(app("/Applications/Launcher.app/Contents/Helper.app"), home: h),
          !RelayAppPermissions.rooted(app("/Users/example/Downloads/Untrusted.app"), home: h),
          !RelayAppPermissions.supported(id: "com.apple.Terminal", name: "Terminal"),
          !RelayAppPermissions.supported(id: "com.example.Bitwarden", name: "Other"),
          !RelayAppPermissions.supported(id: "com.apple.finder", name: "Finder"),
          RelayAppPermissions.supported(id: "com.apple.TextEdit", name: "TextEdit") else {
        throw RelayControlError("App control policy self-test failed.")
    }
    let bundleID = "com.apple.TextEdit"
    guard (try? RelayAppPermissions.launchGrant(bundleID, bulkEnabled: false, explicitGrants: [])) == nil,
          (try? RelayAppPermissions.launchGrant("com.apple.Terminal", bulkEnabled: true, explicitGrants: [])) == nil,
          (try? RelayAppPermissions.launchGrant("https://example.com", bulkEnabled: true, explicitGrants: [])) == nil else {
        throw RelayControlError("Bulk permission accepted an out-of-scope launch.")
    }
    if NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil {
        let verified = try RelayAppPermissions.launchGrant(bundleID, bulkEnabled: true, explicitGrants: [])
        _ = try RelayAppPermissions.verified(verified)
        guard RelayAppPermissions.installedIDs().contains(bundleID) else {
            throw RelayControlError("Bulk discovery did not list the verified installed app.")
        }
        print("PASS: bulk mode resolves and validates installed TextEdit without launching it.")
    }
    print("PASS: app control roots, default-off bulk permission and protected-app exclusions.")
}

#if WORKRELAY_APP_CONTROL_TEST
@MainActor func testRelayAppControlLive(fixture: URL, directory: URL) async throws {
    guard Bundle(url: fixture)?.bundleIdentifier == "dev.workrelay.fixture.appcontrol",
          fixture.lastPathComponent == "WorkRelay-Control-Fixture.app",
          directory.deletingLastPathComponent().lastPathComponent == "WorkRelay-0.9.2-MacBeta",
          healthyDirectory(directory) else { throw RelayControlError("Unexpected test fixture.") }
    let grant = RelayAppGrant(id: "dev.workrelay.fixture.appcontrol", name: "Disposable fixture", path: fixture.path, requirement: "")
    let first = try await relayOpen(grant, fixture, dir: directory) { true }
    guard first["opened"] as? Bool == true, let token = first["app_token"] as? String else { throw RelayControlError("Fixture launch not confirmed.") }
    let second = try await relayOpen(grant, fixture, dir: directory) { true }
    guard second["already_running"] as? Bool == true, second["app_token"] == nil else { throw RelayControlError("Preexisting launch ownership not blocked.") }
    var blocked = false
    do { _ = try await relayQuit(token, dir: directory, allowed: { _ in false }, stillActive: { true }) }
    catch { blocked = true }
    guard blocked else { throw RelayControlError("Revocation did not block quit.") }
    let out = try await relayQuit(token, dir: directory, allowed: { $0 == grant.id }, stillActive: { true })
    guard out["closed"] as? Bool == true, out["quit_requested"] as? Bool == true else { throw RelayControlError("Graceful quit not confirmed.") }
    print("PASS: real macOS fixture launch, preexisting refusal, revocation refusal, graceful quit.")
}
#endif

