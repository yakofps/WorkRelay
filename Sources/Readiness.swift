import SwiftUI

/// Separates "you can start a session" from evidence that macOS stays awake.
enum RelayLidReadiness: Equatable {
    case wouldSleep, behaviorUnknown, awakeNow, unverified

    init(lidClosed: Bool?, clamshellCausesSleep: Bool?, onAC: Bool) {
        if clamshellCausesSleep == true { self = .wouldSleep }
        else if lidClosed == nil || clamshellCausesSleep == nil { self = .behaviorUnknown }
        else if lidClosed == true && onAC { self = .awakeNow }
        else { self = .unverified }
    }

    var copy: String {
        switch self {
        case .wouldSleep: "Kapak kapanınca macOS uyuyabilir. Ajan durur."
        case .behaviorUnknown: "Kapalı kapakta çalışma durumu okunamadı."
        case .awakeNow: "Mac şu anda kapak kapalı ve adaptörde uyanık. Pille çalışma doğrulanmadı."
        case .unverified: "Kapalı kapakta bu oturumun devam edeceği doğrulanmadı."
        }
    }
}

struct RelayReadinessCard: View {
    var agentNames: [String]
    var onAC: Bool
    var batteryPercent: Int?
    var lidClosed: Bool?
    var clamshellCausesSleep: Bool?
    var canStartSession: Bool
    var sessionActive = false

    @AppStorage(RelayLanguage.key) private var choice: RelayLanguage = .system
    private var language: RelayLanguage { RelayLanguage.preview ?? choice }
    private var readiness: RelayLidReadiness {
        .init(lidClosed: lidClosed, clamshellCausesSleep: clamshellCausesSleep, onAC: onAC)
    }

    private var sessionCopy: String {
        if sessionActive { return "WorkRelay oturumu açık." }
        return canStartSession ? "WorkRelay oturumu başlatılabilir." : "WorkRelay oturumu şu anda başlatılamaz."
    }

    private var powerCopy: String {
        if onAC { return relay("Adaptör", in: language) }
        if let batteryPercent {
            return relayFormat("Pil: {0}%", [batteryPercent.formatted(.number.locale(language.locale))], in: language)
        }
        return relay("Güç kaynağı bilinmiyor.", in: language)
    }

    private var lidCopy: String {
        guard let lidClosed else { return relay("Bilinmiyor", in: language) }
        return relay(lidClosed ? "Kapalı" : "Açık", in: language)
    }

    private func fact(_ label: String, _ value: String, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(relay(label, in: language), systemImage: icon)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(relay("Yola çıkmaya hazır mı?", in: language), systemImage: "laptopcomputer.and.arrow.down")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Text(relay(sessionCopy, in: language)).fontWeight(.medium)
            fact("Korunan araçlar", agentNames.isEmpty ? relay("Seçili korunan uygulama çalışmıyor.", in: language) : agentNames.joined(separator: " · "), icon: "bolt.shield")
            fact("Güç", powerCopy, icon: "battery.75percent")
            fact("Kapak", lidCopy, icon: "laptopcomputer")
            Divider()
            Label {
                Text(relay(readiness.copy, in: language)).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: readiness == .wouldSleep ? "exclamationmark.triangle" : "info.circle")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }
}

func testRelayReadiness() throws {
    guard RelayLidReadiness(lidClosed: true, clamshellCausesSleep: true, onAC: true) == .wouldSleep,
          RelayLidReadiness(lidClosed: nil, clamshellCausesSleep: false, onAC: false) == .behaviorUnknown,
          RelayLidReadiness(lidClosed: false, clamshellCausesSleep: nil, onAC: true) == .behaviorUnknown,
          RelayLidReadiness(lidClosed: true, clamshellCausesSleep: false, onAC: true) == .awakeNow,
          RelayLidReadiness(lidClosed: true, clamshellCausesSleep: false, onAC: false) == .unverified,
          RelayLidReadiness(lidClosed: false, clamshellCausesSleep: false, onAC: true) == .unverified else {
        throw NSError(domain: "Lid readiness", code: 1)
    }
    print("PASS: readiness distinguishes startability, observed AC state, and unverified battery operation.")
}
