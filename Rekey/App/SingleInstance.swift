import AppKit

/// Only one Rekey may run: two instances would fight over the global hotkeys. Spec 02 §1.2.
@MainActor
enum SingleInstance {
    /// Posted by a second instance before it quits; the running one opens Settings.
    private static var notificationName: Notification.Name {
        Notification.Name((Bundle.main.bundleIdentifier ?? "com.andreymorkovin.rekey.swift") + ".showSettings")
    }

    /// If another instance with the same bundle id runs, asks it to show itself, activates it and
    /// returns true (the caller then exits).
    static func handOffToRunningInstance() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let current = NSRunningApplication.current
        guard let other = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { $0.processIdentifier != current.processIdentifier && !$0.isTerminated })
        else { return false }

        DistributedNotificationCenter.default().postNotificationName(
            notificationName, object: nil, userInfo: nil, deliverImmediately: true)
        other.activate(options: [])
        return true
    }

    /// Runs `handler` when a second instance hands off to this one.
    static func observeHandOffs(_ handler: @escaping @MainActor () -> Void) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(
            forName: notificationName, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { handler() }
        }
    }
}
