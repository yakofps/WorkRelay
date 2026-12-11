import Foundation
import SwiftUI
@preconcurrency import UserNotifications

@MainActor final class SessionNotices: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = SessionNotices()
    private static let key = "workrelay.endNotifications"
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: key)
    @Published private(set) var note: String?

    func install() { UNUserNotificationCenter.current().delegate = self }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: Self.key)
        note = nil
        if value {
            Task {
                do {
                    let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                    guard enabled else { return }
                    if !granted { note = "Sistem Ayarları → Bildirimler → WorkRelay’den izin ver." }
                } catch {
                    guard enabled else { return }
                    note = "Bildirim izni alınamadı."
                }
            }
        }
    }

    func deliver(id: String, title: String, body: String) async {
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard enabled else { return }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            note = "Sistem Ayarları → Bildirimler → WorkRelay’den izin ver."
            return
        }
        let content = UNMutableNotificationContent()
        content.title = relay(title)
        content.body = localizedRelayStatus(body)
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            note = nil
        } catch {
            note = "Bildirim gönderilemedi."
        }
    }

    func sendTest() {
        Task {
            await deliver(id: "workrelay-test", title: "WorkRelay test bildirimi",
                          body: "Oturum bildirimleri bu Mac’te açık.")
        }
    }
}

func finishSummary(status: String?, exitOK: Bool) -> String {
    let suffix = " Durdurulan uygulamalar devam ediyor."
    if exitOK, let status, status.hasSuffix(suffix) {
        let reason = String(status.dropLast(suffix.count))
        if !reason.isEmpty { return reason }
    }
    return "Oturum beklenmedik şekilde kapandı. Duraklatılan uygulamaların durumunu kontrol et."
}
