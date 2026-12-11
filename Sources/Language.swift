import AppKit
import SwiftUI

enum RelayLanguage: String, CaseIterable, Identifiable {
    static let key = "workrelay.language"
    case system, tr, en, de, fr, es, bg
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: relay("Sistem")
        case .tr: "Türkçe"
        case .en: "English"
        case .de: "Deutsch"
        case .fr: "Français"
        case .es: "Español"
        case .bg: "Български"
        }
    }
    static let preview: RelayLanguage? = {
        guard CommandLine.arguments.dropFirst().first?.hasPrefix("--render-") == true,
              let override = ProcessInfo.processInfo.environment["WORKRELAY_PREVIEW_LANGUAGE"] else { return nil }
        return Self(rawValue: override)
    }()
    static var selected: RelayLanguage {
        preview ?? UserDefaults.standard.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
    }
    func resolved(preferred: [String] = Locale.preferredLanguages) -> RelayLanguage {
        guard self == .system else { return self }
        for identifier in preferred {
            let primary = identifier.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init)
            if let primary, let match = Self(rawValue: primary), match != .system { return match }
        }
        return .en
    }
    var locale: Locale { Locale(identifier: resolved().rawValue) }
}

private enum RelayCatalog {
    static let placeholders = try! NSRegularExpression(pattern: #"\{(\d+)\}"#)
    static let languages: [RelayLanguage] = [.tr, .en, .de, .fr, .es, .bg]
    static let entries: [String: [String]] = {
        guard let url = Bundle.main.url(forResource: "RelayCatalog", withExtension: "tsv"),
              let data = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var map: [String: [String]] = [:]
        for line in data.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if fields.count == languages.count { map[fields[0]] = fields }
        }
        return map
    }()
}

func relay(_ key: String, in language: RelayLanguage = .selected) -> String {
    let choice = language.resolved()
    guard choice != .tr, let index = RelayCatalog.languages.firstIndex(of: choice),
          let value = RelayCatalog.entries[key]?[index], !value.isEmpty else { return key }
    return value
}

func relayFormat(_ key: String, _ values: [String], in language: RelayLanguage = .selected) -> String {
    let template = relay(key, in: language)
    let ns = template as NSString
    let result = NSMutableString(string: template)
    for match in RelayCatalog.placeholders.matches(in: template, range: NSRange(location: 0, length: ns.length)).reversed() {
        guard let index = Int(ns.substring(with: match.range(at: 1))), values.indices.contains(index) else { continue }
        result.replaceCharacters(in: match.range, with: values[index])
    }
    return result as String
}

func relayNumber(_ value: Int) -> String { value.formatted(.number.locale(RelayLanguage.selected.locale)) }
func relayMinutes(_ minutes: Int) -> String {
    if minutes < 60 { return relayFormat("{0} dk", [relayNumber(minutes)]) }
    return relayFormat("{0} sa.", [relayNumber(minutes / 60)])
}

func localizedRelayStatus(_ canonical: String, in language: RelayLanguage = .selected) -> String {
    let pausedPrefix = "Duraklatılan süreç: "
    let awakeDelimiter = " · Uyanık uygulama izni: "
    let completion = " Durdurulan uygulamalar devam ediyor."
    if canonical.hasSuffix(completion) {
        return relay(String(canonical.dropLast(completion.count)), in: language) + " " + relay("Durdurulan uygulamalar devam ediyor.", in: language)
    }
    if canonical.hasPrefix(pausedPrefix) {
        let parts = canonical.dropFirst(pausedPrefix.count).components(separatedBy: awakeDelimiter)
        if parts.count == 2, let paused = Int(parts[0]), let awake = Int(parts[1]) {
            return relayFormat("Duraklatılan süreç: {0} · Uyanık uygulama izni: {1}", [String(paused), String(awake)], in: language)
        }
    }
    for prefix in ["Başlatılamadı: ", "Çalışmasına izin verildi: ", "Duraklatılmış süreç bulunmadı: "] {
        if canonical.hasPrefix(prefix) {
            let detail = String(canonical.dropFirst(prefix.count))
            return relay(String(prefix.dropLast()), in: language) + " " + relay(detail, in: language)
        }
    }
    return relay(canonical, in: language)
}

struct SessionDurationPicker: View {
    @Binding var selection: Int

    private static let choices = [1, 5, 10, 15, 30, 45]
        + Array(stride(from: 60, through: maxSessionMinutes, by: 60))

    var body: some View {
        Picker(relay("Oturum süresi"), selection: $selection) {
            Text(relay("Otomatik")).tag(0)
            ForEach(Self.choices, id: \.self) { minutes in
                Text(relayMinutes(minutes)).tag(minutes)
            }
        }
    }
}

struct RelayLanguagePicker: View {
    @AppStorage(RelayLanguage.key) private var language: RelayLanguage = .system
    var body: some View {
        let selected = RelayLanguage.preview ?? language
        Picker(relay("Dil", in: selected), selection: RelayLanguage.preview.map { Binding.constant($0) } ?? $language) {
            ForEach(RelayLanguage.allCases) { choice in
                Text(choice == .system ? relay("Sistem", in: selected) : choice.label).tag(choice)
            }
        }.pickerStyle(.menu)
    }
}

struct RelayLanguageScreen: View {
    @AppStorage(RelayLanguage.key) private var language: RelayLanguage = .system
    @AppStorage(RelayTheme.key) private var theme: RelayTheme = .system
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(relay("Dil", in: language), systemImage: "globe").font(.title2.bold())
            RelayLanguagePicker()
            Text(relay("Sistem seçeneği Mac’in tercih edilen dillerini izler.", in: language))
                .foregroundStyle(.secondary)
        }.padding(24).frame(width: 370, alignment: .leading)
         .environment(\.locale, language.locale)
         .preferredColorScheme(theme.scheme)
    }
}

func testRelayLanguage() throws {
    func assert(_ condition: @autoclosure () -> Bool, _ code: Int) throws {
        guard condition() else { throw NSError(domain: "RelayLanguage", code: code) }
    }
    try assert(RelayLanguage.system.resolved(preferred: ["xx", "bg-BG"]) == .bg, 1)
    try assert(RelayLanguage.system.resolved(preferred: ["xx"]) == .en, 2)
    try assert(RelayLanguage.tr.resolved(preferred: ["en-US"]) == .tr, 3)
    try assert(RelayCatalog.entries.count >= 95, 4)
    let placeholders = try NSRegularExpression(pattern: #"\{\d+\}"#)
    func tokens(_ value: String) -> [String] {
        let ns = value as NSString
        return placeholders.matches(in: value, range: NSRange(location: 0, length: ns.length))
                           .map { ns.substring(with: $0.range) }.sorted()
    }
    for (key, values) in RelayCatalog.entries {
        try assert(values.count == RelayCatalog.languages.count, 5)
        try assert(values.dropFirst().allSatisfy { !$0.isEmpty && tokens($0) == tokens(key) }, 6)
    }
    let intended = RelayCatalog.languages.map { relay("Dil", in: $0) }
    try assert(Set(intended).count == RelayCatalog.languages.count, 7)
    try assert(relay("Name intentionally not found", in: .fr) == "Name intentionally not found", 8)
    try assert(localizedRelayStatus("Duraklatılan süreç: 17 · Uyanık uygulama izni: 2", in: .en) == "Paused processes: 17 · App wake leases: 2", 9)
    try assert(relayFormat("Example {0} {1}", ["{1}", "{0}"], in: .en) == "Example {1} {0}", 13)
    try assert(localizedRelayStatus("Kapak açıldı. Durdurulan uygulamalar devam ediyor.", in: .en) == "Lid opened. Paused apps are resuming.", 10)
    let name = "dev.workrelay.language-test." + UUID().uuidString
    guard let prefs = UserDefaults(suiteName: name) else { throw NSError(domain: "RelayLanguage", code: 11) }
    defer { prefs.removePersistentDomain(forName: name) }
    for language in RelayLanguage.allCases {
        prefs.set(language.rawValue, forKey: RelayLanguage.key)
        try assert(prefs.string(forKey: RelayLanguage.key).flatMap(RelayLanguage.init(rawValue:)) == language, 12)
    }
    print("PASS: \(RelayCatalog.languages.count) languages, \(RelayCatalog.entries.count) strings each, system fallback, dynamic status, and isolated selection persistence.")
}
