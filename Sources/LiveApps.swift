import AppKit
import SwiftUI

enum RelayAppPhase: String, Codable {
    case observed, paused, awake
}

struct RelayAppRow: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let phase: RelayAppPhase
    var wakesUntil: TimeInterval? = nil
}

struct RelayLiveApps: Codable, Equatable {
    let rows: [RelayAppRow]
    static let filename = "app-status.json"

    static func make(names: [String: String], stopped: Set<String>,
                     awake: [String: TimeInterval], confirmed: Set<String>) -> Self {
        let ids = Set(names.keys).union(stopped)
        let rows = ids.sorted().prefix(100).map { id in
            let name = names[id] ?? id
            if stopped.contains(id) { return RelayAppRow(id: id, name: name, phase: .paused) }
            if confirmed.contains(id), let until = awake[id] {
                return RelayAppRow(id: id, name: name, phase: .awake, wakesUntil: until)
            }
            return RelayAppRow(id: id, name: name, phase: .observed)
        }
        return Self(rows: Array(rows))
    }

    static func read(in dir: URL) -> Self? {
        guard healthyDirectory(dir) else { return nil }
        let url = dir.appendingPathComponent(filename)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= 64 * 1024,
              let data = try? Data(contentsOf: url), data.count <= 64 * 1024,
              let snapshot = try? JSONDecoder().decode(Self.self, from: data), snapshot.rows.count <= 100,
              Set(snapshot.rows.map(\.id)).count == snapshot.rows.count,
              snapshot.rows.allSatisfy({ validBundle($0.id) && $0.name.count <= 180 }) else { return nil }
        return snapshot
    }
}

func runningSelectedApps() -> [String] {
    let choices = AgentChoices.current()
    let names = NSWorkspace.shared.runningApplications.compactMap { app -> String? in
        guard let id = app.bundleIdentifier,
              let name = app.bundleURL?.deletingPathExtension().lastPathComponent,
              choices.protects(bundle: id, appName: name) else { return nil }
        return app.localizedName ?? name
    }
    return Array(Set(names)).sorted()
}

struct RelayLiveAppsView: View {
    let snapshot: RelayLiveApps?
    let now: TimeInterval

    var body: some View {
        if let snapshot, !snapshot.rows.isEmpty {
            ForEach(snapshot.rows) { app in
                HStack(spacing: 12) {
                    Text(app.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 12)
                    Text(label(for: app)).foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .font(.callout)
                .padding(.vertical, 7)
                .accessibilityElement(children: .combine)
            }
        } else {
            Text(relay("Henüz canlı uygulama verisi yok."))
                .font(.callout).foregroundStyle(.secondary).padding(.vertical, 8)
        }
    }

    private func label(for app: RelayAppRow) -> String {
        switch app.phase {
        case .paused: return relay("Duraklatıldı")
        case .awake:
            if let until = app.wakesUntil, let seconds = secondsRemaining(deadline: until, now: now), seconds > 0 {
                return relayFormat("Ajan izni: {0}", [sessionCountdown(seconds)])
            }
            return relay("Durum güncelleniyor")
        case .observed: return relay("İzleniyor")
        }
    }
}

func testLiveApps() throws {
    let sample = RelayLiveApps.make(
        names: ["dev.test.a": "Alpha", "dev.test.b": "Beta", "dev.test.c": "Gamma"],
        stopped: ["dev.test.a"], awake: ["dev.test.a": 99, "dev.test.b": 98, "dev.test.c": 97],
        confirmed: ["dev.test.a", "dev.test.b"])
    let decoded = try JSONDecoder().decode(RelayLiveApps.self, from: JSONEncoder().encode(sample))
    guard decoded == sample,
          sample.rows.map(\.phase) == [.paused, .awake, .observed],
          sample.rows.map(\.wakesUntil) == [nil, 98, nil] else {
        throw NSError(domain: "Live app readiness", code: 1)
    }
    print("PASS: live app status is local, ordered, and shows only confirmed wake countdowns.")
}
