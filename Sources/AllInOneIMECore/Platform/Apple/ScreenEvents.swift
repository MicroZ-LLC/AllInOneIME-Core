#if canImport(AppKit)
import AppKit

public final class ScreenEvents {
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    public static let returns: Set<Notification.Name> = [
        NSApplication.didChangeScreenParametersNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification,
    ]

    public init(_ handler: @escaping @MainActor () -> Void, returned: (@MainActor (Notification.Name) -> Void)? = nil) {
        let app = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] = [
            (app, NSApplication.didChangeScreenParametersNotification), (app, NSApplication.didHideNotification),
            (workspace, NSWorkspace.screensDidWakeNotification), (workspace, NSWorkspace.didWakeNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification),
        ]
        observers = events.map { center, name in
            (
                center,
                center.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated {
                        if Self.returns.contains(name) { returned?(name) }
                        handler()
                    }
                }
            )
        }
    }

    deinit {
        for (center, observer) in observers { center.removeObserver(observer) }
    }
}
#endif
