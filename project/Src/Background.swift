import UIKit
import BackgroundTasks
import UserNotifications

// Keeps a reply running after you leave the app and tells you when it is done.
// iOS 26 shows its progress and allows long work. Older versions only get a short extension.
// Closing the app from the app switcher always stops it.
@MainActor final class Background {
    static let shared = Background()
    private var running = false
    private var short = UIBackgroundTaskIdentifier.invalid
    private var long: BGTask?
    private var ticker: Task<Void, Never>?

    func begin(stop: @escaping @MainActor () -> Void) {
        running = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        endShort()
        short = UIApplication.shared.beginBackgroundTask(withName: "reply") { [weak self] in
            MainActor.assumeIsolated { self?.endShort() }
        }
        guard #available(iOS 26, *), let bundle = Bundle.main.bundleIdentifier else { return }
        // Some sideloading tools rename the app, which would make this identifier invalid.
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        guard allowed.contains(bundle + ".reply.*") else { return }
        let id = bundle + ".reply." + UUID().uuidString
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated { self?.run(task, stop: stop) }
        }
        guard registered else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Kivren is working", subtitle: "Writing your reply")
        try? BGTaskScheduler.shared.submit(request)
    }

    private func run(_ task: BGTask, stop: @escaping @MainActor () -> Void) {
        guard #available(iOS 26, *), let task = task as? BGContinuedProcessingTask, running else {
            task.setTaskCompleted(success: true)
            return
        }
        long = task
        task.expirationHandler = { Task { @MainActor in stop() } }
        task.progress.totalUnitCount = 100_000
        ticker?.cancel()
        // A reply has no known length, so the bar moves toward the end without reaching it.
        ticker = Task {
            while !Task.isCancelled {
                let left = task.progress.totalUnitCount - task.progress.completedUnitCount
                if left > 1 { task.progress.completedUnitCount += max(1, left / 200) }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func end(title: String, success: Bool) {
        guard running else { return }
        running = false
        if UIApplication.shared.applicationState != .active {
            let note = UNMutableNotificationContent()
            note.title = title
            note.body = success ? "Your reply is ready." : "The reply stopped. Open Kivren to see why."
            note.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: note, trigger: nil))
        }
        ticker?.cancel()
        long?.setTaskCompleted(success: success)
        long = nil
        endShort()
    }

    private func endShort() {
        if short != .invalid { UIApplication.shared.endBackgroundTask(short); short = .invalid }
    }
}
