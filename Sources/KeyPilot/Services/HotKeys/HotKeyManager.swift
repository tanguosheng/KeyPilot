import Carbon
import Foundation

/// Owns Carbon global hot key registration, event dispatching, and repeat gating.
final class HotKeyManager {
    static let shared = HotKeyManager()

    private let customHotKeyBaseID: UInt32 = 1000
    private var hotKeyRefs: [EventHotKeyRef] = []
    private var repeatGates: [HotKeyID: HotKeyReleaseGate] = Dictionary(
        uniqueKeysWithValues: HotKeyID.allCases.map { ($0, HotKeyReleaseGate()) }
    )
    private var registeredCustomHotKeys: [UInt32: CustomAppHotKey] = [:]
    private var customRepeatGates: [UInt32: HotKeyReleaseGate] = [:]
    private var isHandlerInstalled = false
    private(set) var isPaused = false

    private init() {}

    func installHandler() {
        guard !isHandlerInstalled else { return }
        isHandlerInstalled = true
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                          eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                          eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in HotKeyManager.shared.handleEvent(event) },
            eventTypes.count,
            &eventTypes,
            nil,
            nil
        )
    }

    func unregisterAll() {
        RadialModifierHoldMonitor.shared.stop()
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        registeredCustomHotKeys.removeAll()
        customRepeatGates.removeAll()
    }

    @discardableResult
    func setPaused(_ paused: Bool) -> [String] {
        guard isPaused != paused else { return [] }
        isPaused = paused
        if paused {
            unregisterAll()
            DispatchQueue.main.async {
                if RadialLauncherController.shared.isVisible {
                    RadialLauncherController.shared.dismiss(animated: false)
                }
            }
            return []
        }
        return applyHotKeys()
    }

    /// Registers only the enabled features with their configured combinations.
    /// Returns the titles of features the system refused, normally because another
    /// app owns the same combination.
    @discardableResult
    func applyHotKeys() -> [String] {
        unregisterAll()
        guard !isPaused else { return [] }
        var failures: [String] = []

        for id in HotKeyID.allCases where HotKeySettings.isEnabled(id) {
            let keyCode = HotKeySettings.keyCode(id)
            let modifiers = HotKeySettings.modifiers(id)
            if id == .radialLauncher && keyCode == HotKeyConstants.modifierOnlyKeyCode {
                RadialModifierHoldMonitor.shared.configure(enabled: true, modifier: modifiers)
                continue
            }
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: HotKeyConstants.signature, id: id.rawValue)
            let status = RegisterEventHotKey(
                keyCode,
                modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
            } else {
                failures.append(id.title)
            }
        }

        let customApps = CustomAppHotKeyStore.load()
        for (index, item) in customApps.enumerated() where item.isEnabled {
            guard let keyCode = item.keyCode, let modifiers = item.modifiers else { continue }
            let carbonID = customHotKeyBaseID + UInt32(index)
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: HotKeyConstants.signature, id: carbonID)
            let status = RegisterEventHotKey(
                keyCode,
                modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
                registeredCustomHotKeys[carbonID] = item
                customRepeatGates[carbonID] = HotKeyReleaseGate()
            } else {
                failures.append("打开 \(item.appName)")
            }
        }
        return failures
    }

    private func gate(for id: HotKeyID) -> HotKeyReleaseGate {
        if let existing = repeatGates[id] {
            return existing
        }
        let created = HotKeyReleaseGate()
        repeatGates[id] = created
        return created
    }

    private func handleEvent(_ event: EventRef?) -> OSStatus {
        guard !isPaused, let event else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr else {
            return OSStatus(eventNotHandledErr)
        }

        if let id = HotKeyID(rawValue: hotKeyID.id) {
            return handleBuiltInEvent(event, id: id)
        }

        if let custom = registeredCustomHotKeys[hotKeyID.id],
           let keyCode = custom.keyCode,
           let modifiers = custom.modifiers {
            return handleCustomEvent(event, carbonID: hotKeyID.id, item: custom, keyCode: keyCode, modifiers: modifiers)
        }

        return OSStatus(eventNotHandledErr)
    }

    private func handleBuiltInEvent(_ event: EventRef, id: HotKeyID) -> OSStatus {
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
            gate(for: id).rearm()
            if id == .radialLauncher && AppSettings.radialTriggerMode == .hold {
                DispatchQueue.main.async {
                    RadialLauncherController.shared.handleHotKeyReleased()
                }
            }
            return noErr
        }

        if id != .radialLauncher {
            RadialModifierHoldMonitor.shared.cancelForExternalHotKey()
        }

        guard gate(for: id).consume(keyCode: HotKeySettings.keyCode(id)) else {
            return noErr
        }

        if id != .radialLauncher {
            showToast(keyCode: HotKeySettings.keyCode(id), modifiers: HotKeySettings.modifiers(id))
        }

        switch id {
        case .openFinder:
            FinderService.openNewWindow()
        case .minimizeFrontWindow:
            MinimizeCascade.shared.request()
        case .toggleDesktop:
            DesktopToggle.shared.toggle()
        case .musicPlayPause:
            MediaKeyService.send(.playPause)
        case .musicPreviousTrack:
            MediaKeyService.send(.previousTrack)
        case .musicNextTrack:
            MediaKeyService.send(.nextTrack)
        case .openSystemSettings:
            AppLauncher.openSystemSettings()
        case .musicVolumeUp:
            MediaKeyService.send(.volumeUp)
        case .musicVolumeDown:
            MediaKeyService.send(.volumeDown)
        case .musicMute:
            MediaKeyService.send(.mute)
        case .radialLauncher:
            let mode = AppSettings.radialTriggerMode
            let keyCode = HotKeySettings.keyCode(.radialLauncher)
            let modifiers = HotKeySettings.modifiers(.radialLauncher)
            DispatchQueue.main.async {
                if mode == .hold {
                    RadialLauncherController.shared.showAtMouseLocation(
                        holdMode: true,
                        keyCode: keyCode,
                        modifiers: modifiers
                    )
                } else {
                    RadialLauncherController.shared.toggleAtMouseLocation()
                }
            }
        }
        return noErr
    }

    private func handleCustomEvent(_ event: EventRef,
                                   carbonID: UInt32,
                                   item: CustomAppHotKey,
                                   keyCode: UInt32,
                                   modifiers: UInt32) -> OSStatus {
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
            customRepeatGates[carbonID]?.rearm()
            return noErr
        }
        RadialModifierHoldMonitor.shared.cancelForExternalHotKey()
        guard customRepeatGates[carbonID]?.consume(keyCode: keyCode) == true else {
            return noErr
        }
        showToast(keyCode: keyCode, modifiers: modifiers)
        AppLauncher.openCustomApp(item)
        return noErr
    }

    private func showToast(keyCode: UInt32, modifiers: UInt32) {
        guard AppSettings.showsToast else { return }
        DispatchQueue.main.async {
            ToastController.shared.show(keyCode: keyCode, modifiers: modifiers)
        }
    }
}
