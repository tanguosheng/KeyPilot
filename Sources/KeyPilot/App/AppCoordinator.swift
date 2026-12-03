import AppKit

final class AppCoordinator {
    static let shared = AppCoordinator()

    private let settingsController = SettingsWindowController()
    private let appDelegate = AppDelegate()
    private lazy var statusBarController = StatusBarController(settingsController: settingsController)

    private init() {}

    func start() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        waitForOtherInstancesOrExit()

        settingsController.statusBarController = statusBarController
        appDelegate.settingsController = settingsController
        app.delegate = appDelegate

        HotKeyManager.shared.installHandler()
        ActivationUnminimizer.shared.start()

        let failures = HotKeyManager.shared.applyHotKeys()
        _ = PermissionService.isAccessibilityTrusted(prompt: true)

        let launchedByAgent = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == AppIdentifiers.bundleID
        if !launchedByAgent {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.settingsController.show()
                self?.settingsController.reportRegistrationFailures(failures)
            }
        }

        app.run()
    }

    private func waitForOtherInstancesOrExit() {
        let bundleID = Bundle.main.bundleIdentifier ?? AppIdentifiers.bundleID
        let otherInstances: () -> [NSRunningApplication] = {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != getpid() }
        }
        var waitAttempts = 0
        while !otherInstances().isEmpty && waitAttempts < 15 {
            usleep(100_000)
            waitAttempts += 1
        }
        if !otherInstances().isEmpty {
            // A successful exit matters: the LaunchAgent only relaunches failures.
            exit(0)
        }
    }
}
