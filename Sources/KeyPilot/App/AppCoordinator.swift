import AppKit

final class AppCoordinator {
    static let shared = AppCoordinator()

    private var settingsControllerStorage: SettingsWindowController?
    private let appDelegate = AppDelegate()
    private lazy var statusBarController = StatusBarController(
        onOpenSettings: { [weak self] in
            self?.openSettings()
        },
        onOpenAbout: { [weak self] in
            self?.openAbout()
        },
        isHotKeysPaused: {
            HotKeyManager.shared.isPaused
        },
        onTogglePauseHotKeys: { [weak self] in
            self?.togglePauseHotKeys()
        },
        availableUpdateVersion: {
            UpdateController.shared.availableVersion
        },
        onOpenUpdate: {
            UpdateController.shared.presentAvailableUpdateFromStatusBar()
        }
    )

    private init() {}

    private func settingsController() -> SettingsWindowController {
        if let existing = settingsControllerStorage {
            return existing
        }
        let created = SettingsWindowController()
        created.statusBarController = statusBarController
        settingsControllerStorage = created
        return created
    }

    private func openSettings() {
        settingsController().show()
    }

    private func openAbout() {
        settingsController().show(tab: .general)
    }

    private func togglePauseHotKeys() {
        let nextPaused = !HotKeyManager.shared.isPaused
        let failures = HotKeyManager.shared.setPaused(nextPaused)
        statusBarController.refreshPausedState()
        if !nextPaused && !failures.isEmpty {
            settingsController().reportRegistrationFailures(failures)
        }
    }

    func start() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        waitForOtherInstancesOrExit()

        _ = statusBarController
        appDelegate.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        app.delegate = appDelegate

        HotKeyManager.shared.installHandler()
        ActivationUnminimizer.shared.start()
        UpdateController.shared.start()

        let failures = HotKeyManager.shared.applyHotKeys()
        _ = PermissionService.isAccessibilityTrusted(prompt: true)

        let launchedByAgent = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == AppIdentifiers.bundleID
        if !launchedByAgent {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self else { return }
                let controller = self.settingsController()
                controller.show()
                controller.reportRegistrationFailures(failures)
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
