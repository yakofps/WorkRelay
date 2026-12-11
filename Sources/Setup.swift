import AppKit
import Combine
import SwiftUI

enum RelayTheme: String, CaseIterable, Identifiable {
    static let key = "workrelay.theme"
    case system, black, white
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return relay("Sistem")
        case .black: return relay("Siyah")
        case .white: return relay("Beyaz")
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .black: return .dark
        case .white: return .light
        }
    }
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : .white
    }
    static func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 0.11) : Color(white: 0.96)
    }
}

struct RelayThemePicker: View {
    @Binding var theme: RelayTheme
    @AppStorage(RelayLanguage.key) private var language: RelayLanguage = .system
    var body: some View {
        Picker(relay("Tema", in: RelayLanguage.preview ?? language), selection: $theme) {
            ForEach(RelayTheme.allCases) { mode in Text(mode.title).tag(mode) }
        }.pickerStyle(.menu)
    }
}

func testWorkRelayTheme() throws {
    let name = "dev.workrelay.theme-test." + UUID().uuidString
    guard let prefs = UserDefaults(suiteName: name) else { throw NSError(domain: "WorkRelayThemeTest", code: 1) }
    defer { prefs.removePersistentDomain(forName: name) }
    guard RelayTheme.system.scheme == nil, RelayTheme.black.scheme == .dark, RelayTheme.white.scheme == .light,
          prefs.string(forKey: RelayTheme.key) == nil else { throw NSError(domain: "WorkRelayThemeTest", code: 2) }
    for theme in RelayTheme.allCases {
        prefs.set(theme.rawValue, forKey: RelayTheme.key)
        guard let raw = UserDefaults(suiteName: name)?.string(forKey: RelayTheme.key),
              RelayTheme(rawValue: raw) == theme else { throw NSError(domain: "WorkRelayThemeTest", code: 3) }
    }
    print("PASS: system, black, and white theme mappings and persisted preference.")
}

enum PixelCat {
    static let side = 16
    static let rows: [[UInt8]] = {
        var g = Array(repeating: Array(repeating: UInt8(0), count: side), count: side)
        func paint(_ y: Int, _ ranges: [ClosedRange<Int>]) {
            for span in ranges { for x in span { g[y][x] = 1 } }
        }
        paint(2, [3...4,11...12]); paint(3, [3...5,10...12]); paint(4, [3...6,9...12])
        paint(5,[3...12])
        for y in 6...11 { paint(y, [2...13]) }
        paint(12, [3...12]); paint(13, [4...11]); paint(14, [6...9])
        for (x,y) in [(4,3),(4,4),(5,4),(3,10),(4,10)] {
            g[y][x] = 3; g[y][15-x] = 3
        }
        for (x,y) in [(4,8),(6,8),(5,9),(7,10),(7,11)] {
            g[y][x] = 2; g[y][15-x] = 2
        }
        return g
    }()

    // Hand-shaped silver tabby portrait. Smaller icons use the 16px silhouette.
    static let silver: [Double] = [0, 0.15, 0.29, 0.43, 0.56, 0.69, 0.82, 0.93, 0.08, 0.98]
    static let portrait: [[UInt8]] = {
        var g = Array(repeating: Array(repeating: UInt8(0), count: 32), count: 32)
        func ellipse(_ dx: Double, _ dy: Double, _ rx: Double, _ ry: Double) -> Bool {
            let u = dx / rx, v = dy / ry
            return u*u + v*v <= 1
        }
        func plot(_ x: Int, _ y: Int, _ color: UInt8) { g[y][x] = color }
        for y in 0..<32 {
            for x in 0..<32 {
                let a = min(x,31-x)
                let dx = Double(x)-15.5, dy = Double(y)-17.5
                let head = ellipse(dx,dy,11.4,10.8)
                let cheeks = ellipse(dx,Double(y)-21.1,12.4,6.6)
                let ear = (3...14).contains(y) && a >= 5 - (y-3)/5 && a <= min(13,5+(y-2)*2/3)
                guard head || cheeks || ear else { continue }
                var value: UInt8
                if ear && !head && !cheeks {
                    let rim = 5 - (y-3)/5
                    let tip = min(13,5+(y-2)*2/3)
                    if y <= 3 || a == rim || a == tip { value = 1 }
                    else if a == rim+1 { value = x < 16 ? 5 : 4 }
                    else { value = a >= tip-1 ? 3 : 2 }
                } else {
                    let inner = ellipse(dx,dy,10.45,9.9) || ellipse(dx,Double(y)-21.1,11.4,5.7)
                    if !inner { value = 1 }
                    else if abs(dx) > 9.3 || y >= 26 { value = 3 }
                    else if y <= 13 { value = x < 16 ? 6 : 5 }
                    else if y >= 21 { value = x < 16 ? 5 : 4 }
                    else { value = x < 16 ? 5 : 4 }
                    let brow = ellipse(Double(a)-10,Double(y)-14.7,3.7,1.35)
                    if inner && brow { value = x < 16 ? 7 : 6 }
                    let chin = ellipse(dx,Double(y)-25.8,4.25,1.6)
                    if inner && chin { value = x < 16 ? 7 : 6 }
                    let muzzle = ellipse(Double(a)-12.5,Double(y)-22.6,3.8,2.6)
                    if inner && muzzle { value = x < 16 ? 7 : 6 }
                }
                plot(x,y,value)
            }
        }
        for x in 0..<32 {
            for y in 8...24 where g[y][x] >= 3 {
                let a = min(x,31-x)
                let browStripe = (a == 15 && y <= 13) || (a == 13 && (9...11).contains(y)) ||
                                  (a == 12 && (8...9).contains(y)) || (a == 14 && y == 12)
                let sideStripe = ((6...8).contains(a) && y == 10 + a/2) ||
                                 ((5...7).contains(a) && y == 22 - a/2) ||
                                 ((4...6).contains(a) && y == 27 - a/2)
                if browStripe || sideStripe { plot(x,y,x < 16 ? 3 : 2) }
            }
        }
        // Almond eyes: lower silver lid, dark lash line, iris and one reflected pixel.
        for cx in [10,21] {
            for y in 15...19 {
                for x in (cx-4)...(cx+4) {
                    let dx = Double(x-cx), dy = Double(y-17)
                    if ellipse(dx,dy,3.45,1.85) { plot(x,y,8) }
                    if ellipse(dx,dy-1.25,2.75,0.62) && g[y][x] != 8 { plot(x,y,6) }
                }
            }
            for (dx,dy,c): (Int,Int,UInt8) in [(-1,0,6),(0,-1,4),(1,0,5),(-1,1,5),(1,1,4),(0,0,8),(0,1,8)] {
                plot(cx+dx,17+dy,c)
            }
            plot(cx-1,16,9)
        }
        for (x,y,c): (Int,Int,UInt8) in [
            (15,19,6),(16,19,5),(14,20,2),(15,20,4),(16,20,4),(17,20,2),
            (15,21,1),(16,21,1),(15,22,2),(16,22,2),
            (13,23,3),(14,23,2),(15,23,2),(16,23,2),(17,23,2),(18,23,3),
            (14,24,6),(15,24,5),(16,24,5),(17,24,6)
        ] { plot(x,y,c) }
        for (x,y) in [(10,22),(11,21),(11,23)] {
            plot(x,y,4); plot(31-x,y,3)
        }
        for (x,y) in [(2,21),(3,21),(4,21),(5,21),(6,22),(7,22),(8,22),
                      (2,25),(3,25),(4,24),(5,24),(6,24),(7,23),(8,23)] {
            plot(x,y,5); plot(31-x,y,4)
        }
        return g
    }()

    @MainActor static let menuImage: NSImage = {
        let icon = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            NSColor.black.setFill()
            for y in 0..<side {
                for x in 0..<side where rows[y][x] == 1 || rows[y][x] == 3 {
                    NSBezierPath(rect: NSRect(x:x, y:y, width:1, height:1)).fill()
                }
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }()
}

enum TuxedoLogo {
    static let image: NSImage? = Bundle.main.url(forResource: "WorkRelayTuxedo", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }
}

struct RelayMark: View {
    @Environment(\.colorScheme) private var scheme
    var inset: CGFloat = 0
    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width, size.height) * (1 - 2 * inset)
            let plate = CGRect(x:(size.width-side)/2, y:(size.height-side)/2, width:side, height:side)
            let ink: Color = scheme == .dark ? .white : .black
            let fur: Color = scheme == .dark ? .black : .white
            if min(size.width,size.height) >= 32, let sprite = TuxedoLogo.image {
                let background = Color(white: scheme == .dark ? 0.9 : 0.95)
                ctx.fill(Path(roundedRect: plate, cornerRadius: side * 0.223), with: .color(background))
                let width = floor(side * 0.83)
                let rect = CGRect(x:floor(plate.midX-width/2),y:floor(plate.midY-width/2),width:width,height:width)
                ctx.draw(Image(nsImage: sprite).interpolation(.none), in: rect)
                return
            }
            ctx.fill(Path(roundedRect: plate, cornerRadius: side * 0.223), with: .color(ink))
            let detailed = min(size.width,size.height) >= 40
            let rows = detailed ? PixelCat.portrait : PixelCat.rows
            let n = CGFloat(rows.count)
            let cell = max(1, (side / n).rounded())
            let x0 = floor((size.width - cell * n) / 2)
            let y0 = floor((size.height - cell * n) / 2)
            for (y,row) in rows.enumerated() {
                for (x,pixel) in row.enumerated() where pixel != 0 {
                    let color = detailed ? Color(white: PixelCat.silver[Int(pixel)])
                        : pixel == 1 ? fur : pixel == 2 ? ink : Color(white: scheme == .dark ? 0.36 : 0.68)
                    let rect = CGRect(x:x0+CGFloat(x)*cell, y:y0+CGFloat(y)*cell, width:cell, height:cell)
                    ctx.fill(Path(rect), with: .color(color))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

@MainActor func exportRelayIcon(_ url: URL, size: Int) throws {
    let edge = CGFloat(size)
    let renderer = ImageRenderer(content: RelayMark(inset: 0.05).frame(width: edge, height: edge)
        .environment(\.colorScheme, .light))
    renderer.scale = 1
    guard let image = renderer.cgImage, image.width == size, image.height == size,
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw NSError(domain: "WorkRelayIcon", code: 1)
    }
    try data.write(to: url, options: .atomic)
}

func testPixelCat() throws {
    let grid = PixelCat.rows
    guard grid.count == 16, grid.allSatisfy({ $0.count == 16 && $0 == Array($0.reversed()) }),
          grid.flatMap({ $0 }).contains(2), grid.flatMap({ $0 }).contains(3) else {
        throw NSError(domain: "WorkRelayIcon", code: 2)
    }
    let portrait = PixelCat.portrait
    guard portrait.count == 32, portrait.allSatisfy({ $0.count == 32 }),
          Set(portrait.flatMap({ $0 })).count >= 9,
          portrait[16][9] == 9, portrait[16][20] == 9, portrait[21][15] == 1 else {
        throw NSError(domain: "WorkRelayPortrait", code: 3)
    }
    print("PASS: 32×32 detailed tabby, 16×16 compact cat, palette and eye highlights.")
}
struct Connection: Identifiable {
    let name: String
    let role: String
    let configured: Bool
    let verified: Bool
    let local: Bool
    var id: String { name }
}
struct SetupSnapshot {
    var ac:Bool
    var lid:Bool?
    var battery:Int?
    var session:Bool
    var statuses:[Connection]
    static let preview = Self(ac: true, lid: false, battery: 100, session: false, statuses: [
        Connection(name: "T3 Code", role: "Mac ortamı · tüm projeler", configured: true, verified: true, local: true),
        Connection(name: "Codex", role: "Yerel araç", configured: true, verified: true, local: true),
        Connection(name: "OpenCode", role: "Yerel araç", configured: true, verified: true, local: true),
        Connection(name: "Claude Desktop", role: "Canlı çağrı henüz denenmedi", configured: false, verified: false, local: true),
        Connection(name: "ChatGPT web", role: "Yerel araca doğrudan bağlı değil", configured: false, verified: false, local: false)
    ])
    static func load() -> Self {
        let home=FileManager.default.homeDirectoryForCurrentUser
        func config(_ relative:String,_ key:String)->Bool {
            let url=home.appendingPathComponent(relative)
            guard let raw=try? Data(contentsOf:url), let map=try? JSONSerialization.jsonObject(with:raw) as? [String:Any],
                  let entries=map[key] as? [String:Any] else { return false }
            return entries["workrelay"] != nil
        }
        let codex = (try? String(contentsOf:home.appendingPathComponent(".codex/config.toml"),encoding:.utf8))?.contains("[mcp_servers.workrelay]") == true
        return Self(ac:externalPower(),lid:lidClosed(),battery:batteryPercent(),session:sessionDir() != nil,statuses:[
            Connection(name:"T3 Code",role:"Mac ortamı · tüm projeler",configured:config(".t3/userdata/settings.json","mcpServers"),verified:true,local:true),
            Connection(name:"Codex",role:"Yerel araç",configured:codex,verified:true,local:true),
            Connection(name:"OpenCode",role:"Yerel araç",configured:config(".config/opencode/opencode.json","mcp"),verified:true,local:true),
            Connection(name:"Claude Desktop",role:"Canlı çağrı henüz denenmedi",configured:config("Library/Application Support/Claude/claude_desktop_config.json","mcpServers"),verified:false,local:true),
            Connection(name:"ChatGPT web",role:"Yerel araca doğrudan bağlı değil",configured:false,verified:false,local:false)
        ])
    }
    var powerLabel:String { ac ? relay("Adaptör") : (battery.map{relayFormat("Pil: {0}%", [relayNumber($0)])} ?? relay("Pil bilinmiyor")) }
    var lidLabel:String { lid.map{$0 ? relay("Kapalı") : relay("Açık")} ?? relay("Bilinmiyor") }
}
struct WorkRelaySetupView: View {
    var staticPreview = false
    var editAgents: (() -> Void)? = nil
    @State private var snapshot = SetupSnapshot.preview
    @State private var copied = false
    @State private var selectedRunningApps: [String] = []
    @State private var liveApps: RelayLiveApps?
    @State private var clamshellCausesSleep: Bool?
    @State private var liveClock: TimeInterval = 0
    @AppStorage(durationKey) private var duration = 0
    @AppStorage(RelayTheme.key) private var theme: RelayTheme = .system
    @Environment(\.colorScheme) private var scheme
    @AppStorage(RelayLanguage.key) private var language: RelayLanguage = .system
    @ObservedObject var session: Session
    @ObservedObject private var notices = SessionNotices.shared
    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var bridge: String {
        Bundle.main.url(forResource: "workrelay_mcp", withExtension: "py")?.path ?? ""
    }

    private func updateStatus() {
        session.tick()
        snapshot.ac = externalPower()
        snapshot.lid = lidClosed()
        snapshot.battery = batteryPercent()
        let activeDirectory = sessionDir()
        snapshot.session = activeDirectory != nil
        liveApps = activeDirectory.flatMap { RelayLiveApps.read(in: $0) }
        selectedRunningApps = runningSelectedApps()
        clamshellCausesSleep = powerFlag("AppleClamshellCausesSleep")
        liveClock = leaseClock()
    }

    private var sessionLabel: String {
        if session.stopping { return relay("Bitiriliyor…") }
        if session.isArmed {
            return session.display.hasPrefix("Duraklatılan süreç:") ? relay("Etkin") : relay("Hazır")
        }
        return snapshot.session ? relay("Başka oturum açık") : relay("Oturum kapalı")
    }

    private var detail: String? {
        if session.isArmed { return session.stopping ? nil : localizedRelayStatus(session.display) }
        if let reason = session.blocker { return localizedRelayStatus(reason) }
        return session.display == "Kapalı" ? nil : localizedRelayStatus(session.display)
    }

    private func row(_ title: String, _ detail: String? = nil, value: String, icon: String? = nil) -> some View {
        HStack(spacing: 10) {
            if let icon {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                    .frame(width: 19)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 20)
            Text(value).font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func status(_ connection: Connection) -> String {
        if connection.configured { return relay("Yerel ayar bulundu") }
        return connection.local ? relay("Kurulu değil") : relay("Bağlı değil")
    }

    private func settingsSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 13)
                .padding(.vertical, 3)
                .background(RelayTheme.card(scheme), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor).opacity(0.55)))
        }
    }

    var body: some View {
        Group {
            if staticPreview { content }
            else {
                ScrollView { content }
                    .frame(width: 540, height: min(750, max(420, (NSScreen.main?.visibleFrame.height ?? 820) - 60)))
                    .background(RelayTheme.background(scheme))
            }
        }.environment(\.locale, language.locale)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 13) {
                RelayMark().frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("WorkRelay").font(.system(size: 25, weight: .semibold))
                    Text(relay("Ajan çalışsın, diğer uygulamalar duraklasın."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text("Beta").font(.caption).foregroundStyle(.secondary)
            }

            RelayReadinessCard(
                agentNames: staticPreview ? ["T3 Code", "Zen"] : selectedRunningApps,
                onAC: snapshot.ac, batteryPercent: snapshot.battery, lidClosed: snapshot.lid,
                clamshellCausesSleep: clamshellCausesSleep,
                canStartSession: !snapshot.session && session.ready,
                sessionActive: session.isArmed)
            settingsSection("MacBook") {
                    row(relay("Odak oturumu"), detail, value: sessionLabel, icon: "moon")
                    if !session.stopping, let seconds = session.remainingSeconds {
                        Divider()
                        row(relay("Kalan süre"), value: sessionCountdown(seconds), icon: "timer")
                            .monospacedDigit()
                    }

            }

            settingsSection(relay("Canlı uygulamalar")) {
                RelayLiveAppsView(snapshot: staticPreview ? .init(rows: [
                    .init(id: "example.paused", name: "Example Editor", phase: .paused),
                    .init(id: "example.awake", name: "Example Viewer", phase: .awake, wakesUntil: 1090),
                    .init(id: "example.observed", name: "Example Notes", phase: .observed)
                ]) : liveApps, now: staticPreview ? 1000 : liveClock)
            }

            settingsSection(relay("Görünüm")) {
                RelayThemePicker(theme: $theme).padding(.vertical, 7)
            }

            settingsSection(relay("Dil")) {
                RelayLanguagePicker().padding(.vertical, 7)
            }

            settingsSection(relay("Oturum ayarları")) {
                HStack {
                    Label(relay("Oturum süresi"), systemImage: "timer")
                    Spacer()
                    SessionDurationPicker(selection: staticPreview ? .constant(0) : $duration)
                    .labelsHidden()
                    .frame(width: 125)
                    .disabled(session.isArmed || snapshot.session)
                }.padding(.vertical, 7)
                Text(relay("Otomatik: Adaptörde 30 dk, pilde 10 dk."))
                    .frame(maxWidth:.infinity, alignment:.leading)
                    .font(.caption).foregroundStyle(.secondary).padding(.bottom, 7)
            }

            settingsSection(relay("Bildirimler")) {
                HStack(spacing: 12) {
                    Toggle(relay("Oturum bittiğinde bildir"), isOn: Binding(
                        get: { !staticPreview && notices.enabled }, set: { notices.setEnabled($0) }
                    ))
                    Spacer()
                    Button(relay("Test bildirimi")) { notices.sendTest() }
                        .disabled(!notices.enabled)
                }.padding(.vertical, 7)
                Text(relay(notices.note ?? "Bitiş nedeni bu Mac’te görünür."))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 7)
            }

            if let editAgents {
                Button(relay("AI araçlarını değiştir…"), action: editAgents)
                    .disabled(session.isArmed || snapshot.session)
            }

            settingsSection(language.locale.language.languageCode?.identifier == "tr" ? "Güncellemeler" : "Updates") {
                RelayUpdateView(preview: staticPreview)
            }

            settingsSection(relay("Uygulamaları aç ve kapat")) {
                RelayAppControlsView(preview: staticPreview)
            }

            settingsSection(relay("Yerel bağlantı ayarları")) {
                    ForEach(snapshot.statuses) { connection in
                        if connection.id != snapshot.statuses.first?.id { Divider() }
                        row(connection.name, connection.verified ? nil : relay(connection.role), value: status(connection))
                    }

            }

            Text(relay("Düşük pil (%25 altı) veya yüksek ısı oturumu bitirir. Mac uyursa ajan durur."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            Divider()
            HStack(spacing: 10) {
                Button {
                    snapshot = SetupSnapshot.load()
                    updateStatus()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help(relay("Durumu yenile"))
                .accessibilityLabel(relay("Durumu yenile"))
                Spacer()
                Button(copied ? relay("Kopyalandı") : relay("MCP komutunu kopyala")) {
                    let board = NSPasteboard.general
                    let command = "/usr/bin/python3 '" + bridge.replacingOccurrences(of: "'", with: "'\\''") + "'"
                    board.clearContents()
                    copied = board.setString(command, forType: .string)
                }.disabled(bridge.isEmpty)
                if session.isArmed {
                    Button(session.stopping ? relay("Bitiriliyor…") : relay("Oturumu bitir")) { session.end() }
                        .disabled(session.stopping)
                } else {
                    Button(relay("Oturumu hazırla")) { session.arm(); updateStatus() }
                        .buttonStyle(.borderedProminent)
                        .disabled(snapshot.session || !session.ready)
                }
            }
        }
        .padding(24)
        .frame(width: 520)
        .environment(\.locale, language.locale)
        .background(RelayTheme.background(scheme))
        .onAppear {
            guard !staticPreview else { return }
            snapshot = SetupSnapshot.load()
            updateStatus()
        }
        .onReceive(refresh) { _ in if !staticPreview { updateStatus() } }
    }
}

@MainActor func exportSetup(_ url: URL, icon: Bool, dark: Bool = false) throws {
    if icon { return try exportRelayIcon(url, size: 1024) }
    let image: CGImage?
    do {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        var rendered: CGImage?
        appearance?.performAsCurrentDrawingAppearance {
            let r = ImageRenderer(content: WorkRelaySetupView(staticPreview: true, session: Session.shared)
                .environment(\.colorScheme, dark ? .dark : .light))
            r.scale = 2
            rendered = r.cgImage
        }
        image = rendered
    }
    guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw NSError(domain: "WorkRelay setup render", code: 1) }
    try data.write(to: url, options: .atomic)
}
