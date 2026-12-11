import AppKit
import SwiftUI
import Foundation
import Combine
import CoreGraphics
import IOKit.pwr_mgt
import Darwin
import IOKit
import IOKit.ps

struct Identity: Codable, Equatable {
    let pid: pid_t
    let seconds: UInt64
    let micros: UInt64
    let path: String
    init?(_ pid: pid_t) {
        guard pid > 1 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == getuid(), getuid() != 0 else { return nil }
        var buf = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 else { return nil }
        self.pid = pid
        seconds = info.pbi_start_tvsec
        micros = info.pbi_start_tvusec
        path = String(cString: buf)
    }
    func signal(_ action: Int32) -> Bool {
        guard let now = Self(pid), now.seconds == seconds, now.micros == micros, now.path == path else { return false }
        return Darwin.kill(pid, action) == 0
    }
}
func appProcesses(_ prefixes: [String:String]) -> [(String,Identity)] {
    // Prefer the most specific bundle path without allocating matches for every running process.
    let ordered = prefixes.sorted {
        if $0.value.count != $1.value.count { return $0.value.count > $1.value.count }
        return $0.key < $1.key
    }
    let uid = getuid()
    guard !ordered.isEmpty, uid != 0 else { return [] }
    let stride = MemoryLayout<pid_t>.stride
    let needed = proc_listpids(UInt32(PROC_UID_ONLY), uid, nil, 0)
    guard needed > 0 else { return [] }
    var ids = [pid_t](repeating: 0, count: Int(needed)/stride + 64)
    let count = ids.withUnsafeMutableBytes {
        proc_listpids(UInt32(PROC_UID_ONLY), uid, $0.baseAddress, Int32($0.count))
    }
    guard count > 0 else { return [] }
    var path = [CChar](repeating: 0, count: 4096)
    return ids.prefix(Int(count)/stride).compactMap { pid in
        guard pid > 1, proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return nil }
        let snapshotPath = String(cString: path)
        guard let target = ordered.first(where: { snapshotPath.hasPrefix($0.value) }),
              let identity = Identity(pid), identity.path == snapshotPath else { return nil }
        return (target.key, identity)
    }
}

struct DiscoveryCadence {
    private var next: TimeInterval = 0
    func due(at now: TimeInterval) -> Bool { now >= next }
    mutating func sampled(at now: TimeInterval, succeeded: Bool) { next = now + (succeeded ? 1.25 : 0.45) }
    mutating func invalidate() { next = 0 }
}

struct ChangedStatus {
    private(set) var last: String?
    mutating func publish(_ value: String, write: (String) throws -> Void) {
        guard value != last else { return }
        do { try write(value); last = value }
        catch { /* failed writes must be retried */ }
    }
}

func powerFlag(_ key: String) -> Bool? {
    let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard svc != 0 else { return nil }
    defer { IOObjectRelease(svc) }
    return IORegistryEntryCreateCFProperty(svc, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
}
func lidClosed() -> Bool? { powerFlag("AppleClamshellState") }
func canArm(power: Bool, lid: Bool?, sleeps: Bool?) -> Bool {
    guard power, let lid else { return false }
    return !lid || sleeps == false
}
func readinessMessage(ac: Bool, battery: Int?, lid: Bool?, sleeps: Bool?, other: Bool) -> String? {
    if other { return "WorkRelay’in başka bir penceresinde oturum açık." }
    if !ac {
        guard let battery else { return "Pil seviyesi okunamadı. Adaptöre bağla veya yeniden dene." }
        if battery < minimumBattery { return "Pilde en az %25 şarj gerekir. Adaptöre bağla." }
    }
    guard let lid else { return "Kapak durumu okunamadı. Kapağı açıp yeniden dene." }
    if lid && sleeps != false { return "Mac kapak kapalıyken uyuyabilir. Önce kapağı aç." }
    return nil
}

func externalPower() -> Bool {
    guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() else { return false }
    return type as String == "AC Power"
}
func externalDisplay() -> Bool {
    var displays = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    guard CGGetActiveDisplayList(UInt32(displays.count), &displays, &count) == .success else { return false }
    return displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
}

// Use a boot-relative clock; wall-clock edits cannot renew wake leases.
func leaseClock() -> TimeInterval { ProcessInfo.processInfo.systemUptime }

struct Lease: Codable {
    let bundle: String
    let expires: TimeInterval
}
let protectedNames = ["t3 code", "chatgpt", "codex", "claude", "desktop commander", "tailscale", "1password", "bitwarden", "vpn", "mullvad", "workrelay", "amphet", "terminal", "iterm", "ghostty", "warp", "wezterm", "virtualbox", "utm", "parallels", "vmware", "docker", "remote desktop", "anydesk", "teamviewer"]
func validBundle(_ id: String) -> Bool {
    id.count <= 180 && id.contains(".") && id.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 95].contains($0) }
}
func appPrefixes() -> [String:String] {
    let dirs = ["/Applications/", FileManager.default.homeDirectoryForCurrentUser.path + "/Applications/"]
    let agentChoices = AgentChoices.current()
    var result = [String:String]()
    for a in NSWorkspace.shared.runningApplications {
        guard a.activationPolicy == .regular, let id = a.bundleIdentifier, validBundle(id),
              !id.lowercased().hasPrefix("com.apple."), let url = a.bundleURL?.resolvingSymlinksInPath(),
              dirs.contains(where: { url.path.hasPrefix($0) }), url.pathExtension == "app",
              !agentChoices.protects(bundle: id, appName: url.deletingPathExtension().lastPathComponent),
              !protectedNames.contains(where: { url.deletingPathExtension().lastPathComponent.lowercased().contains($0) }) else { continue }
        result[id] = url.path + "/Contents/"
    }
    return result
}
func freshAppPrefixes() -> [String:String]? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath:CommandLine.arguments[0])
    p.arguments = ["--discovery-snapshot"]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { return nil }
    return try? JSONDecoder().decode([String:String].self,from:data)
}
func localRoot() -> URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".workrelay-local", isDirectory: true) }
func writeString(_ value: String, _ path: URL) throws { try Data(value.utf8).write(to: path, options: .atomic) }
func healthyDirectory(_ url: URL) -> Bool {
    var b = stat()
    return lstat(url.path, &b) == 0 && b.st_uid == getuid() && (b.st_mode & S_IFMT) == S_IFDIR && b.st_mode & 0o077 == 0
}
func prepareRoot() throws {
    let root = localRoot()
    if !FileManager.default.fileExists(atPath: root.path) {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }
    guard healthyDirectory(root) else { throw NSError(domain:"WorkRelay private directory is unavailable",code:1) }
}
func sessionDir() -> URL? {
    guard let dir = markedSession() else { return nil }
    if let owner = savedRelayOwner(dir), !exactAlive(owner) { return nil }
    return dir
}
func writeLease(_ lease: Lease, id: String, in dir: URL) throws {
    guard UUID(uuidString:id) != nil, validBundle(lease.bundle) else { throw NSError(domain:"Invalid lease",code:2) }
    try JSONEncoder().encode(lease).write(to:dir.appendingPathComponent("wake-"+id),options:.atomic)
}
func activeLeases(_ d: URL, now: TimeInterval) -> [(String, Lease)] {
    let files = (try? FileManager.default.contentsOfDirectory(at:d, includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])) ?? []
    return files.compactMap { f in
        guard f.lastPathComponent.hasPrefix("wake-") else { return nil }
        let id = String(f.lastPathComponent.dropFirst(5))
        guard UUID(uuidString:id) != nil,
              let rv = try? f.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              rv.isRegularFile == true, rv.isSymbolicLink != true, (rv.fileSize ?? 10000) <= 1024,
              let data = try? Data(contentsOf:f), let grant = try? JSONDecoder().decode(Lease.self,from:data),
              validBundle(grant.bundle), grant.expires > now, grant.expires <= now + 900,
              !FileManager.default.fileExists(atPath: d.appendingPathComponent("done-"+id).path) else { return nil }
        return (id, grant)
    }
}
func reconcile(_ candidates: [(String, Identity)], awake: Set<String>, stopped: inout [pid_t:(String,Identity)], record: (([Identity]) -> Bool)? = nil) {
    for (pid, saved) in stopped where awake.contains(saved.0) {
        if saved.1.signal(SIGCONT) || !exactAlive(saved.1) { stopped.removeValue(forKey:pid) }
    }
    for (bundle,p) in candidates where !awake.contains(bundle) && stopped[p.pid] == nil {
        guard processStopped(p.pid) == false,
              record?(stopped.values.map { $0.1 } + [p]) != false,
              p.signal(SIGSTOP) else { continue }
        stopped[p.pid] = (bundle,p)
    }
}
func wakeCommand(bundle: String, seconds: Int) throws {
    guard validBundle(bundle), (1...900).contains(seconds), let dir = sessionDir() else {
        throw NSError(domain:"Start WorkRelay and use an exact bundle ID; 1–900 seconds",code:3)
    }
    let id = UUID().uuidString
    try writeLease(Lease(bundle:bundle,expires:leaseClock() + Double(seconds)), id:id, in:dir)
    let ack = dir.appendingPathComponent("ack-"+id)
    for _ in 0..<25 {
        if let result = try? String(contentsOf:ack,encoding:.utf8) {
            print("\(result) lease=\(id)"); return
        }
        Thread.sleep(forTimeInterval:0.1)
    }
    print("Lease saved, but no wake confirmed yet (lid might be open or Mac asleep): \(id)")
}


enum LidAction: Equatable {
    case wait, run, finish
}
struct LidGate {
    var closedReadySince: TimeInterval?
    var openedSince: TimeInterval?
    var unstableSince: TimeInterval?
    var ran = false
    mutating func sample(at t: TimeInterval, closed: Bool?, sleeps: Bool?) -> LidAction {
        if closed == false {
            closedReadySince = nil; unstableSince = nil
            if !ran { return .wait }
            let start = openedSince ?? t
            openedSince = start
            return t - start >= 1 ? .finish : .wait
        }
        openedSince = nil
        if closed == true && sleeps == false {
            unstableSince = nil
            let start = closedReadySince ?? t
            closedReadySince = start
            if t - start >= 2 { ran = true; return .run }
            return .wait
        }
        closedReadySince = nil
        let start = unstableSince ?? t
        unstableSince = start
        return t - start >= 15 ? .finish : .wait
    }
}
let minimumBattery = 25
let maxSessionMinutes = 24 * 60
let durationKey = "workrelay.sessionMinutes"

func powerAllowed(ac: Bool, battery: Int?) -> Bool { ac || (battery ?? 0) >= minimumBattery }
func temperatureAllowsSession(_ state: ProcessInfo.ThermalState) -> Bool {
    state == .nominal || state == .fair
}
func validDuration(_ minutes: Int) -> Bool { (0...maxSessionMinutes).contains(minutes) }
func initialSessionMinutes(_ selected: Int, onAC: Bool) -> Int {
    if validDuration(selected), selected > 0 { return selected }
    return onAC ? 30 : 10
}
func selectedSessionMinutes() -> Int {
    let selection = UserDefaults.standard.integer(forKey: durationKey)
    return validDuration(selection) ? selection : 0
}
func batteryPercent() -> Int? {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let entries = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
    for entry in entries {
        guard let source = IOPSGetPowerSourceDescription(info,entry)?.takeUnretainedValue() as? [String:Any],
              source[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              let current = source[kIOPSCurrentCapacityKey] as? Int,
              let maximum = source[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
        return min(100,max(0,Int(Double(current)/Double(maximum)*100)))
    }
    return nil
}

func effectiveSessionDeadline(limit: TimeInterval, batteryLimit: TimeInterval?) -> TimeInterval {
    min(limit, batteryLimit ?? limit)
}

func secondsRemaining(deadline: TimeInterval, now: TimeInterval) -> Int? {
    guard deadline.isFinite, now.isFinite else { return nil }
    let delta = deadline - now
    guard delta <= Double(maxSessionMinutes * 60 + 1) else { return nil }
    return Int(ceil(max(0, delta)))
}

func sessionCountdown(_ seconds: Int) -> String {
    if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}

func watchdog(status: URL, selectedMinutes: Int = 0) {
    let parent = getppid()
    guard parent > 1 else { return }
    let dir = status.deletingLastPathComponent()
    let stop = status.appendingPathExtension("stop")
    var stopped: [pid_t:(String,Identity)] = [:]
    var lastJournal: [Identity] = []
    func saveJournal(_ entries: [Identity]) -> Bool {
        let next = entries.sorted { $0.pid < $1.pid }
        if next == lastJournal { return true }
        do {
            try markPaused(next, in: dir)
            lastJournal = next
            return true
        } catch { return false }
    }
    var ended = "Oturum sona erdi."
    var publishedStatus = ChangedStatus()
    func report(_ s: String) { publishedStatus.publish(s) { try writeString($0, status) } }
    defer {
        let stillPaused = stopped.values.filter { exactAlive($0.1) && !$0.1.signal(SIGCONT) && exactAlive($0.1) }
        if stillPaused.isEmpty {
            report("\(ended) Durdurulan uygulamalar devam ediyor.")
            try? removeMatchingMarker(dir)
            if getppid() != parent { reapedSessionDirectory(dir) }
        } else {
            report("Bazı uygulamalar sürdürülemedi; sonraki başlangıçta yeniden denenecek.")
        }
    }
    do { try setRelayOwner(dir, pid: getpid()) }
    catch { ended = "Oturum sahibi kaydedilemedi."; return }
    guard healthyDirectory(dir), canArm(power:powerAllowed(ac:externalPower(),battery:batteryPercent()),lid:lidClosed(),sleeps:powerFlag("AppleClamshellCausesSleep")) else {
        ended = "Güç veya kapak durumu güvenli değil."
        return
    }
    guard temperatureAllowsSession(ProcessInfo.processInfo.thermalState) else {
        ended = "Mac fazla ısındı. Oturum başlatılmadı."
        return
    }
    var idleAssertion: IOPMAssertionID = 0
    guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn), "WorkRelay: deneysel oturum" as CFString,
        &idleAssertion) == kIOReturnSuccess else { ended = "Uyku zamanlayıcısı ayarlanamadı."; return }
    defer { IOPMAssertionRelease(idleAssertion) }
    report(externalDisplay() ? "Hazır. Kapak kapanması bekleniyor." : "Hazır. Harici ekran yok; kapak davranışı doğrulanmadı.")
    let began = ProcessInfo.processInfo.systemUptime
    let onACAtStart = externalPower()
    let limit = began + Double(initialSessionMinutes(selectedMinutes, onAC: onACAtStart) * 60)
    var batteryLimit: TimeInterval? = selectedMinutes == 0 && !onACAtStart ? began + 10 * 60 : nil
    func publishDeadline() {
        try? writeString(String(effectiveSessionDeadline(limit: limit, batteryLimit: batteryLimit)),
                         dir.appendingPathComponent("deadline-uptime"))
    }
    publishDeadline()
    var gate = LidGate()

    var matches: [(String, Identity)] = []
    var discovery = DiscoveryCadence()
    var discoveryHealthy = false
    var candidateNames: [String: String] = [:]
    var lastApps: RelayLiveApps?
    func publishApps(_ snapshot: RelayLiveApps) {
        guard snapshot != lastApps else { return }
        do {
            try JSONEncoder().encode(snapshot).write(to: dir.appendingPathComponent(RelayLiveApps.filename), options: .atomic)
            lastApps = snapshot
        } catch { /* Retry on next tick. */ }
    }

    while getppid() == parent && ProcessInfo.processInfo.systemUptime < limit &&
          !FileManager.default.fileExists(atPath:stop.path) {
        let tick = ProcessInfo.processInfo.systemUptime
        let onAC = externalPower()
        guard powerAllowed(ac:onAC,battery:batteryPercent()) else {
            ended = "Pil %25’in altına düştü veya pil seviyesi okunamadı."
            return
        }
        guard temperatureAllowsSession(ProcessInfo.processInfo.thermalState) else {
            ended = "Mac fazla ısındı. Oturum güvenlik için durduruldu."
            return
        }
        if selectedMinutes == 0 && !onAC && batteryLimit == nil { batteryLimit = tick + 10 * 60; publishDeadline() }
        if let batteryLimit, tick >= batteryLimit {
            ended = "10 dakikalık pil oturumu bitti."
            return
        }
        let closed = lidClosed()
        let sleeps = powerFlag("AppleClamshellCausesSleep")
        switch gate.sample(at:tick,closed:closed,sleeps:sleeps) {
        case .finish:
            ended = closed == false ? "Kapak açıldı." : "macOS kapak durumunu doğrulamadı."
            return
        case .wait:
            discovery.invalidate()
            discoveryHealthy = false
            matches = []
            candidateNames = [:]
            publishApps(.init(rows: []))
            // Do not leave apps frozen while the power policy is unknown.
            for (pid,item) in stopped {
                if item.1.signal(SIGCONT) || !exactAlive(item.1) { stopped.removeValue(forKey:pid) }
            }
            _ = saveJournal(stopped.values.map { $0.1 })
            if closed != false { report("Kapak geçişi bekleniyor; uygulamalar henüz duraklatılmadı.") }
            Thread.sleep(forTimeInterval:0.25)
            continue
        case .run: break
        }
        if discovery.due(at: tick) {
            if let prefixes = freshAppPrefixes() {
                matches = appProcesses(prefixes)
                candidateNames = prefixes.mapValues {
                    String(URL(fileURLWithPath: $0).deletingLastPathComponent()
                        .deletingPathExtension().lastPathComponent.prefix(180))
                }
                stopped = stopped.filter { exactAlive($0.value.1) }
                discoveryHealthy = true
            } else {
                matches = []
                discoveryHealthy = false
            }
            discovery.sampled(at: tick, succeeded: discoveryHealthy)
        }
        let leases = activeLeases(dir,now:leaseClock())
        let awake = Set(leases.map { $0.1.bundle })
        // Run lease/resume and power checks on every tick, even when discovery is unavailable.
        // Never pause a process based on an outdated discovery map.
        reconcile(matches, awake:awake, stopped:&stopped, record: saveJournal)
        _ = saveJournal(stopped.values.map { $0.1 })
        if !discoveryHealthy {
            publishApps(.init(rows: []))
            report("Uygulama listesi yeniden kontrol ediliyor.")
            Thread.sleep(forTimeInterval:0.45)
            continue
        }
        for (id,grant) in leases {
            let ack = dir.appendingPathComponent("ack-"+id)
            if !FileManager.default.fileExists(atPath:ack.path) {
                let remains = stopped.values.contains { $0.0 == grant.bundle }
                if !remains {
                    let prefix = matches.contains { $0.0 == grant.bundle } ? "Çalışmasına izin verildi:" : "Duraklatılmış süreç bulunmadı:"
                    try? writeString("\(prefix) \(grant.bundle)",ack)
                }
            }
        }
        let pausedBundles = Set(stopped.values.map { $0.0 })
        let seen = Set(matches.map { $0.0 })
        let expiry = Dictionary(leases.map { ($0.1.bundle, $0.1.expires) }, uniquingKeysWith: max)
        publishApps(RelayLiveApps.make(
            names: candidateNames.filter { seen.contains($0.key) || pausedBundles.contains($0.key) },
            stopped: pausedBundles, awake: expiry, confirmed: seen.intersection(awake)))
        report("Duraklatılan süreç: \(stopped.count) · Uyanık uygulama izni: \(awake.count)")
        Thread.sleep(forTimeInterval:0.45)
    }
    if FileManager.default.fileExists(atPath: stop.path) {
        ended = "Oturum elle bitirildi."
    } else if ProcessInfo.processInfo.systemUptime >= limit {
        ended = "Seçilen oturum süresi doldu."
    } else {
        ended = "WorkRelay kapandığı için oturum bitti."
    }
}

func processStopped(_ pid: pid_t) -> Bool? {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard pid > 1, getuid() != 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
          info.pbi_uid == getuid(), info.pbi_status != UInt32(SZOMB) else { return nil }
    return info.pbi_status == UInt32(SSTOP)
}

func testRuntimeCadence() throws {
    let domain = "WorkRelay runtime cadence"
    var sample = DiscoveryCadence()
    guard sample.due(at: 100), appProcesses([:]).isEmpty, processStopped(-1) == nil,
          let executable = Identity(getpid())?.path else { throw NSError(domain:domain, code:1) }
    let root = URL(fileURLWithPath: executable).deletingLastPathComponent().path + "/"
    let candidates = appProcesses(["test.broad": root, "test.narrow": executable])
    guard candidates.contains(where: { $0.1.pid == getpid() && $0.0 == "test.narrow" }) else {
        throw NSError(domain:domain, code:2)
    }
    sample.sampled(at:100,succeeded:true)
    guard !sample.due(at:100.45), !sample.due(at:100.90), sample.due(at:101.25)
    else { throw NSError(domain:domain, code:3) }
    sample.sampled(at:110,succeeded:false)
    guard !sample.due(at:110.1), sample.due(at:110.46)
    else { throw NSError(domain:domain, code:4) }
    sample.invalidate()
    guard sample.due(at:110.1) else { throw NSError(domain:domain, code:5) }
    var status = ChangedStatus()
    var disk: [String] = []
    status.publish("waiting") { _ in throw CocoaError(.fileWriteUnknown) }
    status.publish("waiting") { disk.append($0) }
    status.publish("waiting") { disk.append($0) }
    status.publish("running") { disk.append($0) }
    guard disk == ["waiting","running"], status.last == "running"
    else { throw NSError(domain:domain, code:6) }
    print("PASS: same-user sparse process discovery, kernel stop state, and deduplicated retryable status writes.")
}

func selfTest() throws {
    guard finishSummary(status: "Kapak açıldı. Durdurulan uygulamalar devam ediyor.", exitOK: true) == "Kapak açıldı.",
          finishSummary(status: "Seçilen oturum süresi doldu. Durdurulan uygulamalar devam ediyor.", exitOK: true) == "Seçilen oturum süresi doldu.",
          finishSummary(status: "Oturum elle bitirildi. Durdurulan uygulamalar devam ediyor.", exitOK: true) == "Oturum elle bitirildi.",
          finishSummary(status: "Hazır.", exitOK: false).contains("beklenmedik")
    else { throw NSError(domain: "Notification summary", code: 1) }
    print("PASS: notification reasons for reopen, timeout, manual stop and unexpected exit.")

    guard effectiveSessionDeadline(limit: 3_000, batteryLimit: nil) == 3_000,
          effectiveSessionDeadline(limit: 3_000, batteryLimit: 1_800) == 1_800,
          effectiveSessionDeadline(limit: 3_000, batteryLimit: 3_150) == 3_000,
          secondsRemaining(deadline: 1_800, now: 1_200) == 600,
          secondsRemaining(deadline: 1_800, now: 1_799.7) == 1,
          secondsRemaining(deadline: 1_800, now: 1_801) == 0,
          secondsRemaining(deadline: .infinity, now: 1_800) == nil,
          secondsRemaining(deadline: 86_400, now: 0) == 86_400,
          secondsRemaining(deadline: 90_000, now: 0) == nil,
          sessionCountdown(86_400) == "24:00:00",
          validDuration(0), validDuration(1), validDuration(1440), !validDuration(1441), !validDuration(-1),
          initialSessionMinutes(0, onAC: false) == 10,
          initialSessionMinutes(0, onAC: true) == 30,
          initialSessionMinutes(1440, onAC: false) == 1440,
          temperatureAllowsSession(.fair), !temperatureAllowsSession(.serious), !temperatureAllowsSession(.critical),
          sessionCountdown(65) == "1:05"
    else { throw NSError(domain: "WorkRelay deadline", code: 1) }
    print("PASS: countdown, duration bounds, 24h selection, and thermal policy.")

    let policyCases: [(Bool, Int?, Bool?, Bool?, Bool)] = [
        (true, nil, false, nil, true), (false, 24, false, false, false),
        (false, 25, false, nil, true), (false, nil, false, false, false),
        (true, nil, true, false, true), (true, nil, true, nil, false),
        (true, nil, true, true, false), (true, nil, nil, false, false)
    ]
    for (ac, battery, lid, sleeps, expected) in policyCases {
        guard (readinessMessage(ac: ac, battery: battery, lid: lid, sleeps: sleeps, other: false) == nil) == expected,
              canArm(power: powerAllowed(ac: ac, battery: battery), lid: lid, sleeps: sleeps) == expected,
              readinessMessage(ac: ac, battery: battery, lid: lid, sleeps: sleeps, other: true) != nil
        else { throw NSError(domain: "WorkRelay readiness policy", code: 1) }
    }
    print("PASS: eight readiness cases; another session always blocks start.")

    guard canArm(power:true,lid:false,sleeps:nil), canArm(power:true,lid:true,sleeps:false),
          !canArm(power:true,lid:true,sleeps:true), !canArm(power:true,lid:nil,sleeps:false),
          !canArm(power:false,lid:false,sleeps:false) else { throw NSError(domain:"Power gate",code:1) }
    guard powerAllowed(ac:false,battery:25), !powerAllowed(ac:false,battery:24),
          !powerAllowed(ac:false,battery:nil), powerAllowed(ac:true,battery:nil) else {
        throw NSError(domain:"Battery threshold",code:6)
    }
    var g = LidGate()
    guard g.sample(at:0,closed:false,sleeps:nil) == .wait,
          g.sample(at:1,closed:true,sleeps:true) == .wait,
          g.sample(at:2,closed:nil,sleeps:nil) == .wait,
          g.sample(at:3,closed:true,sleeps:false) == .wait,
          g.sample(at:4,closed:true,sleeps:false) == .wait,
          g.sample(at:5,closed:true,sleeps:false) == .run,
          g.sample(at:6,closed:false,sleeps:false) == .wait,
          g.sample(at:7,closed:false,sleeps:false) == .finish else {
        throw NSError(domain:"Lid transition",code:7)
    }
    var timeout = LidGate()
    guard timeout.sample(at:1,closed:true,sleeps:true) == .wait,
          timeout.sample(at:16,closed:true,sleeps:true) == .finish else {
        throw NSError(domain:"Unsafe lid timeout",code:8)
    }
    print("PASS: transient lid signals, stable close and open, unsafe timeout, and battery eligibility.")
    func stub() throws -> Process {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sleep")
        p.arguments = ["45"]; try p.run(); return p
    }
    let app = try stub(), agent = try stub()
    defer {
        _ = Darwin.kill(app.processIdentifier, SIGCONT)
        app.terminate(); agent.terminate()
    }
    let selector = "test.workrelay.app"
    var paused: [pid_t:(String,Identity)] = [:]
    defer { for item in paused.values { _ = item.1.signal(SIGCONT) } }
    guard let p = Identity(app.processIdentifier) else { throw NSError(domain:"WorkRelayTest",code:1) }
    let candidates = [(selector,p)]
    let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    try FileManager.default.createDirectory(at:d,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    let id = UUID().uuidString
    let now = leaseClock()
    func assertState(_ stopped: Bool) throws {
        Thread.sleep(forTimeInterval:0.12)
        guard processStopped(app.processIdentifier) == stopped,
              processStopped(agent.processIdentifier) == false else {
            throw NSError(domain:"WorkRelayTest",code:4)
        }
    }
    reconcile(candidates,awake:[],stopped:&paused)
    try assertState(true)
    try writeLease(Lease(bundle:selector,expires:now+10),id:id,in:d)
    let open = activeLeases(d,now:now)
    guard open.count == 1, activeLeases(d,now:now+11).isEmpty else { throw NSError(domain:"WorkRelayTest",code:5) }
    reconcile(candidates,awake:Set(open.map{$0.1.bundle}),stopped:&paused)
    try assertState(false)
    try writeString("done",d.appendingPathComponent("done-"+id))
    reconcile(candidates,awake:Set(activeLeases(d,now:now).map{$0.1.bundle}),stopped:&paused)
    try assertState(true)
    reconcile(candidates,awake:[selector],stopped:&paused)
    try assertState(false)
    print("PASS: pause → agent lease wakes app → done re-pauses → resumes; independent agent never paused; lease expiry verified.")

    print("Runtime: lid state available=\(lidClosed() != nil); external power=\(externalPower()); external display=\(externalDisplay()); real Zen unchanged.")
}
@MainActor final class Session: ObservableObject {
    static let shared = Session()
    @Published var display = "Kapalı"
    @Published var isArmed = false
    @Published var blocker: String?
    var ready: Bool { blocker == nil }
    @Published var stopping = false
    @Published var remainingSeconds: Int?
    private var helper: Process?
    private var quitAfterStop = false
    private var status: URL?
    func tick() {
        let owned = helper?.isRunning == true
        let reason = readinessMessage(ac: externalPower(), battery: batteryPercent(),
                                      lid: lidClosed(), sleeps: powerFlag("AppleClamshellCausesSleep"),
                                      other: !owned && sessionDir() != nil)
        let combined = reason ?? (temperatureAllowsSession(ProcessInfo.processInfo.thermalState) ? nil : "Mac fazla sıcak. Soğumasını bekle.")
        if blocker != combined { blocker = combined }
        if let status, let value = try? String(contentsOf: status, encoding: .utf8), display != value {
            display = value
        }
        let remaining: Int?
        if owned, let status,
           let raw = try? String(contentsOf: status.deletingLastPathComponent().appendingPathComponent("deadline-uptime"), encoding: .utf8),
           let deadline = Double(raw) {
            remaining = secondsRemaining(deadline: deadline, now: ProcessInfo.processInfo.systemUptime)
        } else {
            remaining = nil
        }
        if remaining != remainingSeconds { remainingSeconds = remaining }
        if owned != isArmed { isArmed = owned }
        if !owned && stopping { stopping = false }
    }
    func arm() {
        tick()
        guard ready, helper?.isRunning != true, let exec = Bundle.main.executableURL else { return }
        let dir = localRoot().appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try prepareRoot()
            try withSessionLock {
            try recoverRelaySession()
            guard sessionDir() == nil else { display = "Başka bir oturum açık."; return }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                     attributes: [.posixPermissions: 0o700])
            let url = dir.appendingPathComponent("status")
            let p = Process(); p.executableURL = exec; p.arguments = ["--watchdog", url.path, String(selectedSessionMinutes())]
            p.terminationHandler = { [weak self] process in
                let exitOK = process.terminationReason == .exit && process.terminationStatus == 0
                let final = try? String(contentsOf: url, encoding: .utf8)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.status == url {
                        if let final { self.display = final }
                        self.status = nil
                    }
                    self.tick()
                    if exitOK { reapedSessionDirectory(dir) }
                    await SessionNotices.shared.deliver(id: "workrelay-end-" + dir.lastPathComponent,
                        title: "WorkRelay oturumu bitti", body: finishSummary(status: final, exitOK: exitOK))
                    if self.quitAfterStop { NSApplication.shared.terminate(nil) }
                }
            }
            try setRelayOwner(dir, pid: getpid())
            try writeString(dir.lastPathComponent, localRoot().appendingPathComponent("active"))
            do { try p.run() } catch { try? removeMatchingMarker(dir); reapedSessionDirectory(dir); throw error }
            helper = p; status = url
            display = "Hazırlanıyor…"; isArmed = true
            }
        } catch { display = "Başlatılamadı: \(error.localizedDescription)" }
    }
    func end() {
        guard isArmed, !stopping, let status else { return }
        do { try Data().write(to: status.appendingPathExtension("stop"), options: .atomic); stopping = true }
        catch { display = "Durdurma isteği yazılamadı." }
    }
    func quit() {
        if helper?.isRunning == true || stopping {
            if !stopping { end() }
            quitAfterStop = stopping
        } else {
            NSApplication.shared.terminate(nil)
        }
    }
}
@MainActor private func retireIdleOlderCopies() async {
    guard let id = Bundle.main.bundleIdentifier,
          let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    else { return }
    let started = NSRunningApplication.current.launchDate ?? Date()
    while !Task.isCancelled {
        let candidates = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { app in
            guard app.processIdentifier != getpid(), !app.isTerminated,
                  let path = app.bundleURL, path.lastPathComponent == "WorkRelay.app",
                  let version = Bundle(url: path)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            else { return false }
            let comparison = version.compare(current, options: .numeric)
            return comparison == .orderedAscending || (comparison == .orderedSame && (app.launchDate ?? .distantFuture) < started)
        }
        guard !candidates.isEmpty else { return }
        if sessionDir() == nil {
            for app in candidates { _ = app.terminate() }
            return
        }
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
    }
}

@MainActor final class BootDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        SessionNotices.shared.install()
        RelayUpdateMonitor.shared.start()
        Task { await retireIdleOlderCopies() }
        guard CommandLine.arguments.dropFirst().elementsEqual(["--arm"]) else { return }
        Session.shared.tick()
        Session.shared.arm()
    }
}
private var argsOpenSetup: Bool { CommandLine.arguments.count == 1 || CommandLine.arguments.dropFirst().elementsEqual(["--setup"]) }
struct WorkRelayApp: App {
    @NSApplicationDelegateAdaptor(BootDelegate.self) var delegate
    @StateObject private var session = Session.shared
    @ObservedObject private var updates = RelayUpdateMonitor.shared
    @State private var editAgents = false
    @AppStorage(RelayTheme.key) private var theme: RelayTheme = .system
    @AppStorage(RelayLanguage.key) private var language: RelayLanguage = .system
    @Environment(\.openWindow) private var openWindow
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()
    var body: some Scene {
        MenuBarExtra {
            VStack(alignment: .leading, spacing: 10) {
                Text("WorkRelay").font(.headline)
                Text(session.stopping ? relay("Oturum bitiriliyor…") : localizedRelayStatus(session.display == "Kapalı" ? "Oturum kapalı" : session.display))
                if !session.stopping, let seconds = session.remainingSeconds {
                    Label(relay("Kalan süre") + ": " + sessionCountdown(seconds), systemImage: "timer")
                        .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                if !session.isArmed, let reason = session.blocker {
                    Text(localizedRelayStatus(reason)).font(.caption).foregroundStyle(.secondary)
                }
                Text(relay("Normal kullanıcı uygulamaları duraklatılır. Tanınan ajanlar ve temel araçlar hariçtir."))
                    .font(.caption)
                Text(relay("Pilde en az %25 gerekir. Mac uyursa WorkRelay de durur."))
                    .font(.caption).foregroundStyle(.secondary)
                if session.isArmed {
                    Button(relay("Oturumu bitir ve uygulamaları uyandır")) { session.end() }.disabled(session.stopping)
                } else {
                    Button(relay("Oturumu hazırla")) { session.arm() }.disabled(!session.ready)
                }
                if let update = updates.available {
                    Link((language.locale.language.languageCode?.identifier == "tr" ? "Güncellemeyi indir: " : "Download update: ") + update.version,
                         destination: update.url)
                }
                Button(relay("Bağlantılar")) { NSApp.activate(ignoringOtherApps:true); openWindow(id:"setup") }
                Button(relay("Dil")) { NSApp.activate(ignoringOtherApps: true); openWindow(id: "language") }
                Button(relay("Çık")) { session.quit() }
            }.padding(14).frame(width: 325)
              .preferredColorScheme(theme.scheme)
              .environment(\.locale, language.locale)
              .onAppear { session.tick() }
              .onReceive(timer) { _ in session.tick() }
        } label: {
            Image(nsImage: PixelCat.menuImage).accessibilityLabel("WorkRelay")
        }.menuBarExtraStyle(.window)
        Window(relay("WorkRelay Kurulum"),id:"setup") {
            AgentSetupGate(session: session, editing: $editAgents, foregroundOnLaunch: argsOpenSetup)
            .environment(\.locale, language.locale)
        }.windowResizability(.contentSize)
          .defaultLaunchBehavior(argsOpenSetup ? .presented : .suppressed)
        Window(relay("Dil", in: language), id: "language") {
            RelayLanguageScreen()
        }.windowResizability(.contentSize).defaultLaunchBehavior(.suppressed)
    }
}
@main struct Entry {
    @MainActor static func main() async {
        let args = CommandLine.arguments
        #if WORKRELAY_APP_CONTROL_TEST
        if args.count == 4 && args[1] == "--test-app-control-fixture" {
            do { try await testRelayAppControlLive(fixture: URL(fileURLWithPath: args[2]), directory: URL(fileURLWithPath: args[3])) }
            catch { fputs("\(error)\n", stderr); exit(2) }
            return
        }
        #endif
        if args.count > 1 && ["--app-control-list", "--app-control-open", "--app-control-close"].contains(args[1]) {
            do { try await relayAppControlCommand(Array(args.dropFirst())) }
            catch { fputs("\(error.localizedDescription)\n", stderr); exit(2) }
            return
        }
        if args.count == 2 && args[1] == "--check-github-build-feed" {
            do {
                let data = try await RelayUpdate.fetch(RelayUpdate.readmeURL)
                let builds = RelayUpdate.fromReadme(data)
                guard let latest = builds.max() else { exit(2) }
                print("Latest Mac package in the public README: \(latest.version)")
            } catch { fputs("\(error.localizedDescription)\n", stderr); exit(2) }
            return
        }
        if args.count == 2 && args[1] == "--self-test" {
            do { try selfTest(); try testRuntimeCadence(); try testAgentChoices(); try testWorkRelayTheme(); try testPixelCat(); try testRelayLanguage(); try testLiveApps(); try testRelayReadiness(); try testRelayAppControls(); try testRelayUpdates() } catch { fputs("Self-test failed: \(error)\n",stderr); exit(1) }
        } else if (3...4).contains(args.count) && args[1] == "--watchdog" {
            let minutes = args.count == 4 ? (Int(args[3]) ?? -1) : 0
            guard validDuration(minutes) else { exit(2) }
            watchdog(status: URL(fileURLWithPath:args[2]), selectedMinutes: minutes)
        } else if args.count == 4 && args[1] == "--wake" {
            do { try wakeCommand(bundle: args[2], seconds:Int(args[3]) ?? 0) }
            catch { fputs("\(error)\n",stderr); exit(2) }
        } else if args.count == 3 && args[1] == "--done" {
            guard let d = sessionDir(), UUID(uuidString:args[2]) != nil else { exit(2) }
            do { try writeString("done",d.appendingPathComponent("done-"+args[2])); print("Lease ended.") }
            catch { fputs("\(error)\n",stderr); exit(2) }
        } else if args.count == 2 && args[1] == "--discovery-snapshot" {
            do { FileHandle.standardOutput.write(try JSONEncoder().encode(appPrefixes())) }
            catch { exit(2) }
        } else if args.count == 2 && args[1] == "--session-state" {
            if let dir = sessionDir() {
                let status = (try? String(contentsOf: dir.appendingPathComponent("status"), encoding: .utf8)) ?? "Hazırlanıyor…"
                let result: [String: Any] = ["active": true, "status": String(status.prefix(512))]
                if let data = try? JSONSerialization.data(withJSONObject: result) { FileHandle.standardOutput.write(data) }
                else { exit(2) }
            } else { print("{\"active\":false}") }
        } else if args.count == 2 && args[1] == "--apps" {
            for id in appPrefixes().keys.sorted() { print(id) }
        } else if args.count == 3 && ["--render-onboarding","--render-complete","--render-onboarding-dark","--render-complete-dark"].contains(args[1]) {
            do { try exportAgentSetup(URL(fileURLWithPath: args[2]), done: args[1].hasPrefix("--render-complete"), dark: args[1].hasSuffix("-dark")) }
            catch { print(error); exit(2) }
        } else if args.count == 4 && args[1] == "--render-icon",
                  let size = Int(args[2]), [16,32,64,128,256,512,1024].contains(size) {
            do { try exportRelayIcon(URL(fileURLWithPath: args[3]), size: size) }
            catch { print(error); exit(2) }
        } else if args.count == 3 && ["--render-setup","--render-setup-dark","--render-logo"].contains(args[1]) {
            do { try exportSetup(URL(fileURLWithPath:args[2]),icon:args[1]=="--render-logo",dark:args[1]=="--render-setup-dark") }
            catch { print(error); exit(2) }
        } else if args.count == 1 || args.dropFirst().elementsEqual(["--arm"]) || argsOpenSetup {
            WorkRelayApp.main()
        }
    }
}
