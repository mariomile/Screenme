//
//  RecordingExportFeedback.swift
//  Screendrop
//
//  Surfaces Studio export progress and completion outside the editor window:
//  a Dock icon progress bar while exporting, and a system notification once
//  the file is saved.
//

import AppKit
import UserNotifications

/// Mirrors every in-flight Studio export onto the single shared Dock icon.
/// Multiple Studio windows can export at once, so progress is averaged
/// across them rather than one export's updates fighting another's.
@MainActor
final class DockExportProgressCoordinator {
    static let shared = DockExportProgressCoordinator()

    private var progressByTask: [UUID: Double] = [:]

    private init() {}

    func start() -> UUID {
        let id = UUID()
        progressByTask[id] = 0
        updateDockIcon()
        return id
    }

    func update(_ id: UUID, progress: Double) {
        guard progressByTask[id] != nil else { return }
        progressByTask[id] = min(max(progress, 0), 1)
        updateDockIcon()
    }

    func finish(_ id: UUID) {
        guard progressByTask.removeValue(forKey: id) != nil else { return }
        updateDockIcon()
    }

    private func updateDockIcon() {
        guard !progressByTask.isEmpty else {
            NSApp.dockTile.contentView = nil
            NSApp.dockTile.display()
            return
        }
        let average = progressByTask.values.reduce(0, +) / Double(progressByTask.count)
        StudioDockProgress.show(average)
    }
}

/// Delivers the "export finished" notification and reveals the file in
/// Finder when the user clicks it.
enum RecordingExportNotifier {
    private static let fileURLKey = "fileURL"
    private static let categoryIdentifier = "RECORDING_EXPORT"
    private static let showInFinderActionIdentifier = "SHOW_IN_FINDER"

    /// Gives export notifications a "Show in Finder" button. Registered at
    /// launch so the category exists before the first notification lands.
    static func registerCategories() {
        let showInFinder = UNNotificationAction(
            identifier: showInFinderActionIdentifier,
            title: "Show in Finder",
            options: []
        )
        let category = UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [showInFinder],
            intentIdentifiers: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    static func notifySuccess(fileURL: URL) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                deliver(fileURL: fileURL)
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    guard granted else { return }
                    deliver(fileURL: fileURL)
                }
            case .denied, .ephemeral:
                break
            @unknown default:
                break
            }
        }
    }

    private static func deliver(fileURL: URL) {
        let content = UNMutableNotificationContent()
        content.title = "Export Complete"
        content.body = "\(fileURL.lastPathComponent) has been saved."
        content.sound = .default
        content.userInfo = [fileURLKey: fileURL.path]
        content.categoryIdentifier = categoryIdentifier

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    /// Pulled out of the payload before hopping to the main actor, since
    /// the userInfo dictionary itself can't cross isolation boundaries.
    nonisolated static func filePath(in userInfo: [AnyHashable: Any]) -> String? {
        userInfo[fileURLKey] as? String
    }

    /// Lands the user on the file they just exported. On by default: an
    /// export is a deliberate "give me the file" action, and a notification
    /// alone leaves them hunting for the export folder.
    @MainActor
    static func revealIfPreferred(fileURL: URL) {
        guard StudioPreferences.revealExportInFinder else { return }
        reveal(path: fileURL.path)
    }

    @MainActor
    static func reveal(path: String) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            // Exported files get renamed or moved between the notification
            // and the click; the folder they were written to is still the
            // right place to land.
            NSWorkspace.shared.open(url.deletingLastPathComponent())
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
