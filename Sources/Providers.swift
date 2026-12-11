import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ProviderPreset: Identifiable {
    let id: String
    let name: String
    let note: String
    let applications: [String]
    static let all: [Self] = [
        .init(id: "t3", name: "T3 Code", note: "Yerel sunucu veya web", applications: ["T3 Code", "T3 Code (Beta)"]),
        .init(id: "codex", name: "OpenAI Codex", note: "Mac uygulaması veya CLI", applications: ["Codex"]),
        .init(id: "chatgpt", name: "ChatGPT", note: "Mac uygulaması veya web", applications: ["ChatGPT"]),
        .init(id: "claude", name: "Claude / Claude Code", note: "Mac uygulaması veya CLI", applications: ["Claude"]),
        .init(id: "gemini", name: "Gemini / Gemini CLI", note: "Web veya CLI", applications: []),
        .init(id: "opencode", name: "OpenCode", note: "Mac uygulaması veya CLI", applications: ["OpenCode"]),
        .init(id: "cursor", name: "Cursor", note: "Mac uygulaması", applications: ["Cursor"]),
        .init(id: "windsurf", name: "Windsurf", note: "Mac uygulaması", applications: ["Windsurf", "Windsurf Next"]),
        .init(id: "copilot", name: "GitHub Copilot", note: "VS Code veya CLI", applications: ["Visual Studio Code", "Visual Studio Code - Insiders"]),
        .init(id: "zed", name: "Zed", note: "Mac uygulaması", applications: ["Zed", "Zed Preview"]),
        .init(id: "perplexity", name: "Perplexity", note: "Mac uygulaması veya web", applications: ["Perplexity"]),
        .init(id: "grok", name: "Grok", note: "Web", applications: []),
        .init(id: "ollama", name: "Ollama", note: "Yerel model", applications: ["Ollama"]),
        .init(id: "lmstudio", name: "LM Studio", note: "Yerel model", applications: ["LM Studio"])
    ]
}

struct CustomAgentApp: Identifiable, Codable, Equatable {
    let id: String
    let name: String
}

struct AgentChoices: Codable, Equatable {
    static let key = "workrelay.agentChoices.v1"
    var presets: Set<String> = []
    var apps: [CustomAgentApp] = []
    var customProviders: [String] = []
    static func decode(_ data: Data?) -> Self? {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data),
              value.apps.count <= 30, value.apps.allSatisfy({ validBundle($0.id) }),
              value.customProviders.count <= 30, value.customProviders.allSatisfy({ cleanName($0) == $0 }) else { return nil }
        return value
    }
    static func current() -> Self {
        decode(UserDefaults(suiteName: "dev.workrelay.agentfocus")?.data(forKey: key)) ?? Self()
    }
    func protects(bundle: String, appName: String) -> Bool {
        apps.contains { $0.id == bundle } || ProviderPreset.all.contains { preset in
            presets.contains(preset.id) && preset.applications.contains { $0.caseInsensitiveCompare(appName) == .orderedSame }
        }
    }
    static func cleanName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 50,
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return name
    }
    mutating func addProvider(_ raw: String) -> Bool {
        guard let name = Self.cleanName(raw), customProviders.count < 30,
              !(customProviders + ProviderPreset.all.map(\.name)).contains(where: {
                  $0.caseInsensitiveCompare(name) == .orderedSame
              }) else { return false }
        customProviders.append(name)
        return true
    }
    var count: Int { presets.count + apps.count + customProviders.count }
}

func testAgentChoices() throws {
    var original = AgentChoices(presets: ["cursor", "gemini"], apps: [.init(id: "test.browser.example", name: "Example")])
    guard original.addProvider("  My Agent  "), !original.addProvider("my agent"),
          !original.addProvider("Cursor"), !original.addProvider(" \n ") else {
        throw NSError(domain: "WorkRelayProviderTest", code: 2)
    }
    let decoded = AgentChoices.decode(try JSONEncoder().encode(original))
    let bad = AgentChoices(presets: [], apps: [.init(id: "bad/id", name: "Invalid")])
    guard decoded == original, original.protects(bundle: "test.cursor", appName: "Cursor"),
          original.protects(bundle: "test.browser.example", appName: "Browser"),
          !original.protects(bundle: "test.cursor", appName: "Cursor Mock"),
          !original.protects(bundle: "test.gemini", appName: "Gemini"),
          !original.protects(bundle: "test.browser.other", appName: "Example"),
          AgentChoices.decode(try JSONEncoder().encode(bad)) == nil,
          Set(ProviderPreset.all.map(\.id)).count == ProviderPreset.all.count else {
        throw NSError(domain: "WorkRelayProviderTest", code: 1)
    }
    print("PASS: provider selection, exact app exclusion, custom validation, and settings round-trip.")
}

struct AgentSetupGate: View {
    @ObservedObject var session: Session
    @Binding var editing: Bool
    var foregroundOnLaunch: Bool
    @AppStorage(AgentChoices.key, store: UserDefaults(suiteName: "dev.workrelay.agentfocus")) private var saved = Data()
    @AppStorage(durationKey) private var duration = 0
    @AppStorage(RelayTheme.key) private var theme: RelayTheme = .system
    @ObservedObject private var notices = SessionNotices.shared
    @State private var completed = false

    var body: some View {
        Group {
            if completed {
                AgentSetupDone(count: AgentChoices.decode(saved)?.count ?? 0) { completed = false }
                    .preferredColorScheme(theme.scheme)
            } else if saved.isEmpty || editing {
                AgentSetupForm(choices: AgentChoices.decode(saved) ?? AgentChoices(), duration: duration, notifications: notices.enabled, theme: theme, canCancel: !saved.isEmpty) { next, time, notify, newTheme in
                    guard let data = try? JSONEncoder().encode(next) else { return }
                    saved = data
                    duration = time
                    theme = newTheme
                    if notices.enabled != notify { notices.setEnabled(notify) }
                    editing = false
                    completed = true
                } cancel: { editing = false }
            } else {
                WorkRelaySetupView(editAgents: { editing = true }, session: session)
                    .preferredColorScheme(theme.scheme)
            }
        }
        .onAppear { if foregroundOnLaunch { NSApp.activate(ignoringOtherApps: true) } }
    }
}

struct AgentSetupDone: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage(RelayLanguage.key) private var language: RelayLanguage = .system
    let count: Int
    let finish: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 66, weight: .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.green)
                .accessibilityHidden(true)
            Text(relay("Kurulum tamamlandı")).font(.largeTitle.weight(.semibold))
            Text(count == 0 ? relay("Ayarlar kaydedildi. Araç seçilmedi.") : relayFormat("Seçilen araç: {0}. Oturum başlamadı.", [relayNumber(count)]))
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(relay("Tamam"), action: finish).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                .padding(.top, 8)
        }.padding(35).frame(width: 520, height: 330)
         .background(RelayTheme.background(scheme))
         .environment(\.locale, language.locale)
    }
}

struct AgentSetupForm: View {
    @State var choices: AgentChoices
    @State var duration: Int
    @State var notifications: Bool
    @State var theme: RelayTheme = .system
    @Environment(\.colorScheme) private var systemScheme
    @State private var info: String?
    @State private var customName = ""
    var canCancel = false
    var finish: (AgentChoices, Int, Bool, RelayTheme) -> Void
    var cancel: () -> Void
    var staticPreview = false
    @State private var section = 0
    @AppStorage(RelayLanguage.key) private var language: RelayLanguage = .system

    private func pickApp() {
        let picker = NSOpenPanel()
        picker.title = relay("WorkRelay’de açık kalacak uygulamayı seç")
        picker.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        picker.allowedContentTypes = [.applicationBundle]
        picker.canChooseDirectories = false
        picker.canChooseFiles = true
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let url = picker.url, url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, validBundle(id) else { return }
        guard !choices.apps.contains(where: { $0.id == id }), choices.apps.count < 30 else {
            info = "Uygulama zaten listede veya 30 uygulama sınırına ulaşıldı."
            return
        }
        choices.apps.append(.init(id: id, name: url.deletingPathExtension().lastPathComponent))
        info = nil
    }
    private func selected(_ id: String) -> Binding<Bool> {
        Binding(get: { choices.presets.contains(id) }, set: { value in
            if value { choices.presets.insert(id) } else { choices.presets.remove(id) }
        })
    }

    private func sectionButton(_ title: String, index: Int) -> some View {
        Button { section = index } label: {
            Text(title).fontWeight(section == index ? .semibold : .regular)
                .padding(.vertical, 6).frame(maxWidth: .infinity)
                .background(section == index ? RelayTheme.background(scheme) : .clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(section == index ? [.isSelected] : [])
    }

    private func card(_ provider: ProviderPreset) -> some View {
        Toggle(isOn: selected(provider.id)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(provider.name).fontWeight(.medium)
                Text(relay(provider.note)).font(.caption).foregroundStyle(.secondary)
            }
        }.toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(RelayTheme.card(scheme), in: RoundedRectangle(cornerRadius: 9))
    }

    private var scheme: ColorScheme { theme.scheme ?? systemScheme }

    private var catalog: some View {
        VStack(alignment: .leading, spacing: 8) {
            if section == 0 {
                ForEach(Array(stride(from: 0, to: ProviderPreset.all.count, by: 2)), id: \.self) { i in
                    HStack(spacing: 8) {
                        card(ProviderPreset.all[i])
                        if i + 1 < ProviderPreset.all.count { card(ProviderPreset.all[i + 1]) }
                    }
                }
            } else {
                HStack {
                    TextField(relay("Özel sağlayıcı adı"), text: $customName)
                    Button(relay("Sağlayıcı ekle")) {
                        if choices.addProvider(customName) { customName = ""; info = nil }
                        else { info = "Farklı ve 1–50 karakterlik bir ad gir." }
                    }.disabled(AgentChoices.cleanName(customName) == nil)
                }
                ForEach(choices.customProviders, id: \.self) { name in
                    HStack {
                        Label(name, systemImage: "sparkles")
                        Spacer()
                        Button(role: .destructive) { choices.customProviders.removeAll { $0 == name } } label: {
                            Image(systemName: "minus.circle").accessibilityLabel(relay("Kaldır:") + " " + name)
                        }.buttonStyle(.borderless)
                    }
                }
                ForEach(choices.apps) { app in
                    HStack {
                        Label(app.name, systemImage: "app")
                        Spacer()
                        Button(role: .destructive) { choices.apps.removeAll { $0.id == app.id } } label: {
                            Image(systemName: "minus.circle").accessibilityLabel(relay("Kaldır:") + " " + app.name)
                        }.buttonStyle(.borderless)
                    }
                }
                Button { pickApp() } label: { Label(relay("Uygulama veya tarayıcı ekle…"), systemImage: "plus") }
                if let info { Text(relay(info)).font(.caption).foregroundStyle(.secondary) }
                Text(relay("Web aracı için tarayıcını, diğerleri için uygulamayı ekle. Bunlar duraklatılmaz."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 13) {
                RelayMark().frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text(relay("AI araçlarını seç")).font(.title.weight(.semibold))
                    Text(relay("Birden çok araç seçebilirsin.")).foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 8) {
                sectionButton(relay("Popüler araçlar"), index: 0)
                sectionButton(relay("Kendi aracın"), index: 1)
            }.padding(4)
                .background(RelayTheme.card(scheme), in: RoundedRectangle(cornerRadius: 9))
            Group {
                if staticPreview { catalog }
                else { ScrollView { catalog.padding(.trailing, 6) } }
            }.frame(maxHeight: .infinity, alignment: .top)
            Divider()
            HStack {
                SessionDurationPicker(selection: $duration)
                Spacer()
                Toggle(relay("Mac bildirimi"), isOn: $notifications).toggleStyle(.checkbox)
            }
            HStack { RelayThemePicker(theme: $theme); Spacer(); RelayLanguagePicker() }
            Text(relay("Mac uyursa ajan durur. Adaptör yoksa en az %25 pil gerekir."))
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text(relayFormat("Seçilen: {0}", [relayNumber(choices.count)])).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if canCancel { Button(relay("Vazgeç"), action: cancel) }
                Button(relay("Bitir")) { finish(choices, duration, notifications, theme) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }.padding(25).frame(width: 560, height: staticPreview ? 730 : 655)
         .background(RelayTheme.background(scheme))
         .environment(\.locale, language.locale)
         .preferredColorScheme(theme.scheme)
    }
}

@MainActor func exportAgentSetup(_ url: URL, done: Bool, dark: Bool = false) throws {
    let view = Group {
        if done { AgentSetupDone(count: 2, finish: {}) }
        else { AgentSetupForm(choices: AgentChoices(presets: ["t3"]), duration: 0, notifications: false, theme: dark ? .black : .white, finish: { _, _, _, _ in }, cancel: {}, staticPreview: true) }
    }.environment(\.colorScheme, dark ? .dark : .light)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    guard let image = renderer.cgImage,
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw NSError(domain: "WorkRelayProviderRender", code: 1)
    }
    try data.write(to: url, options: .atomic)
}
