import AppKit
import ApplicationServices
import CoreGraphics

struct FinderWindowSnapshot: Equatable {
    let id: Int
    let isCollapsed: Bool
}

struct FinderTargetDisplay: Equatable {
    let id: CGDirectDisplayID
    let visibleCGFrame: CGRect
}

struct FinderDisplayContext: Equatable {
    let targetDisplayID: CGDirectDisplayID
    let targetSpaceID: UInt64?
    let onScreenWindowDisplays: [Int: CGDirectDisplayID]
    let allWindowDisplays: [Int: CGDirectDisplayID]
    let windowSpaceIDs: [Int: Set<UInt64>]
}

enum FinderOpenAction: Equatable {
    case createNewWindow
    case reuseWindow(id: Int, needsUncollapse: Bool)
}

private enum SkyLightSpaces {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias CopyManagedDisplaySpacesFn = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CopySpacesForWindowsFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let mainConnectionID: MainConnectionFn? = symbol("SLSMainConnectionID")
    private static let copyManagedDisplaySpaces: CopyManagedDisplaySpacesFn? = symbol("SLSCopyManagedDisplaySpaces")
    private static let copySpacesForWindows: CopySpacesForWindowsFn? = symbol("SLSCopySpacesForWindows")

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let ptr = dlsym(handle, name) else { return nil }
        return unsafeBitCast(ptr, to: T.self)
    }

    static func currentSpaceID(for displayID: CGDirectDisplayID) -> UInt64? {
        guard let mainConnectionID,
              let copyManagedDisplaySpaces,
              let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let uuidString = CFUUIDCreateString(nil, uuid) as String? else {
            return nil
        }
        let cid = mainConnectionID()
        guard let displays = copyManagedDisplaySpaces(cid)?.takeRetainedValue() as? [[String: Any]] else {
            return nil
        }
        for entry in displays {
            guard let identifier = entry["Display Identifier"] as? String,
                  identifier.caseInsensitiveCompare(uuidString) == .orderedSame,
                  let currentSpace = entry["Current Space"] as? [String: Any],
                  let spaceNumber = currentSpace["id64"] as? NSNumber else {
                continue
            }
            return spaceNumber.uint64Value
        }
        return nil
    }

    static func spaceIDs(for windowID: Int) -> Set<UInt64> {
        guard let mainConnectionID,
              let copySpacesForWindows else {
            return []
        }
        let cid = mainConnectionID()
        let windowList = [NSNumber(value: windowID)] as CFArray
        guard let rawSpaces = copySpacesForWindows(cid, 0x7, windowList)?.takeRetainedValue() as? [Any] else {
            return []
        }
        var result: Set<UInt64> = []
        for item in rawSpaces {
            if let number = item as? NSNumber {
                result.insert(number.uint64Value)
            }
        }
        return result
    }
}

enum FinderService {
    /// AppleScript runs serially off the main thread: the first run may wait for the
    /// Automation permission prompt and must not block the UI.
    private static let scriptQueue = DispatchQueue(label: "local.tgs.keypilot.finder")

    static func open() {
        var isDirectory: ObjCBool = false
        let configuredPath = AppSettings.finderPath ?? NSHomeDirectory()
        // A previously chosen folder may have been moved or deleted.
        let path = FileManager.default.fileExists(atPath: configuredPath, isDirectory: &isDirectory) && isDirectory.boolValue
            ? configuredPath
            : NSHomeDirectory()

        let literalPath = appleScriptStringLiteral(path)
        let mode = AppSettings.finderOpenMode
        let newWindowWhenOnlyInOtherSpace = AppSettings.finderNewWindowWhenOnlyInOtherSpace
        let targetDisplay = currentTargetDisplay()

        scriptQueue.async {
            if mode == .newWindow {
                createNewWindow(literalPath: literalPath, path: path, targetDisplay: nil)
                return
            }

            guard PermissionService.isAccessibilityTrusted() else {
                PermissionService.showAccessibilityAlertIfNeeded()
                createNewWindow(literalPath: literalPath, path: path, targetDisplay: targetDisplay)
                return
            }

            let listSource = """
            tell application "Finder"
                set out to ""
                repeat with i from 1 to count of Finder windows
                    set w to Finder window i
                    set out to out & (id of w as text) & "|" & (collapsed of w as text) & linefeed
                end repeat
                return out
            end tell
            """
            let (descriptor, error) = runAppleScript(listSource)
            if let error {
                if (error[NSAppleScript.errorNumber] as? Int) == -1743 {
                    PermissionService.showAutomationAlertIfNeeded()
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                    return
                }
                createNewWindow(literalPath: literalPath, path: path, targetDisplay: targetDisplay)
                return
            }

            let snapshots = parseWindowSnapshots(descriptor?.stringValue ?? "")
            guard !snapshots.isEmpty else {
                createNewWindow(literalPath: literalPath, path: path, targetDisplay: targetDisplay)
                return
            }

            let finderApp = NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentifiers.finderBundleID).first
            if let finderApp, finderApp.isHidden {
                finderApp.unhide()
                for _ in 0..<6 {
                    if !finderApp.isHidden { break }
                    usleep(25_000)
                }
            }

            let finderPID = finderApp?.processIdentifier
            let isFinderHidden = finderApp?.isHidden ?? false
            let resolvedTargetDisplay = targetDisplay ?? FinderTargetDisplay(
                id: CGMainDisplayID(),
                visibleCGFrame: CGDisplayBounds(CGMainDisplayID())
            )
            let context = buildDisplayContext(
                targetDisplayID: resolvedTargetDisplay.id,
                finderPID: finderPID,
                snapshots: snapshots
            )

            let action = decideAction(
                mode: mode,
                newWindowWhenOnlyInOtherSpace: newWindowWhenOnlyInOtherSpace,
                windows: snapshots,
                context: context,
                isFinderHidden: isFinderHidden
            )

            switch action {
            case .createNewWindow:
                createNewWindow(literalPath: literalPath, path: path, targetDisplay: targetDisplay)
            case let .reuseWindow(windowID, needsUncollapse):
                guard let finderPID else {
                    createNewWindow(literalPath: literalPath, path: path, targetDisplay: targetDisplay)
                    return
                }
                restoreWindowAndOpenTab(
                    windowID: windowID,
                    needsUncollapse: needsUncollapse,
                    literalPath: literalPath,
                    path: path,
                    finderPID: finderPID,
                    targetDisplay: targetDisplay
                )
            }
        }
    }

    static func parseWindowSnapshots(_ raw: String) -> [FinderWindowSnapshot] {
        var result: [FinderWindowSnapshot] = []
        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let id = Int(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)) else {
                continue
            }
            let collapsedToken = parts[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard collapsedToken == "true" || collapsedToken == "false" else { continue }
            result.append(FinderWindowSnapshot(id: id, isCollapsed: collapsedToken == "true"))
        }
        return result
    }

    static func parseCreatedWindowInfo(_ raw: String) -> (id: Int, bounds: CGRect)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              let id = Int(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        let coords = parts[1].split(separator: ",").compactMap {
            Double($0.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard coords.count == 4 else { return nil }
        let left = coords[0]
        let top = coords[1]
        let right = coords[2]
        let bottom = coords[3]
        guard right > left, bottom > top else { return nil }
        return (id: id, bounds: CGRect(x: left, y: top, width: right - left, height: bottom - top))
    }

    static func centeredBounds(windowSize: CGSize, in visibleRect: CGRect) -> CGRect {
        let maxWidth = max(400, visibleRect.width - 40)
        let maxHeight = max(300, visibleRect.height - 40)
        let clampedWidth = min(max(400, windowSize.width), maxWidth)
        let clampedHeight = min(max(300, windowSize.height), maxHeight)
        let x = (visibleRect.midX - clampedWidth / 2).rounded()
        let y = (visibleRect.midY - clampedHeight / 2).rounded()
        return CGRect(
            x: x,
            y: y,
            width: clampedWidth.rounded(),
            height: clampedHeight.rounded()
        )
    }

    static func decideAction(mode: FinderOpenMode,
                             newWindowWhenOnlyInOtherSpace: Bool,
                             windows: [FinderWindowSnapshot],
                             context: FinderDisplayContext,
                             isFinderHidden: Bool) -> FinderOpenAction {
        guard mode == .reuseWindowNewTab, !windows.isEmpty else {
            return .createNewWindow
        }

        if let currentSpaceWindow = windows.first(where: {
            !$0.isCollapsed && isWindowInCurrentDesktop($0, context: context)
        }) {
            return .reuseWindow(id: currentSpaceWindow.id, needsUncollapse: false)
        }

        if isFinderHidden {
            if newWindowWhenOnlyInOtherSpace {
                if let matching = windows.first(where: { matchesTargetDisplayOrSpace($0, context: context) }) {
                    return .reuseWindow(id: matching.id, needsUncollapse: matching.isCollapsed)
                }
                return .createNewWindow
            }
            if let uncollapsed = windows.first(where: { !$0.isCollapsed }) {
                return .reuseWindow(id: uncollapsed.id, needsUncollapse: false)
            }
            return .reuseWindow(id: windows[0].id, needsUncollapse: windows[0].isCollapsed)
        }

        if newWindowWhenOnlyInOtherSpace {
            if let minimized = windows.first(where: {
                $0.isCollapsed && isWindowInCurrentDesktop($0, context: context)
            }) {
                return .reuseWindow(id: minimized.id, needsUncollapse: true)
            }
            return .createNewWindow
        }

        if let otherSpaceUncollapsed = windows.first(where: { !$0.isCollapsed }) {
            return .reuseWindow(id: otherSpaceUncollapsed.id, needsUncollapse: false)
        }
        return .reuseWindow(id: windows[0].id, needsUncollapse: windows[0].isCollapsed)
    }

    private static func isWindowInCurrentDesktop(_ window: FinderWindowSnapshot,
                                                 context: FinderDisplayContext) -> Bool {
        if !window.isCollapsed {
            return context.onScreenWindowDisplays[window.id] == context.targetDisplayID
        }
        if let targetSpace = context.targetSpaceID,
           let spaces = context.windowSpaceIDs[window.id],
           !spaces.isEmpty {
            return spaces.contains(targetSpace)
        }
        if let display = context.allWindowDisplays[window.id] {
            return display == context.targetDisplayID
        }
        return true
    }

    private static func matchesTargetDisplayOrSpace(_ window: FinderWindowSnapshot,
                                                    context: FinderDisplayContext) -> Bool {
        if let targetSpace = context.targetSpaceID,
           let spaces = context.windowSpaceIDs[window.id],
           !spaces.isEmpty {
            return spaces.contains(targetSpace)
        }
        if let display = context.allWindowDisplays[window.id] {
            return display == context.targetDisplayID
        }
        return false
    }

    private static func currentTargetDisplay() -> FinderTargetDisplay? {
        let resolve = { () -> FinderTargetDisplay? in
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
                ?? NSScreen.main
                ?? NSScreen.screens.first
            guard let screen,
                  let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let displayID = CGDirectDisplayID(number.uint32Value)
            let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
            let visible = screen.visibleFrame
            let visibleCGFrame = CGRect(
                x: visible.origin.x,
                y: primaryHeight - visible.maxY,
                width: visible.width,
                height: visible.height
            )
            return FinderTargetDisplay(id: displayID, visibleCGFrame: visibleCGFrame)
        }

        if Thread.isMainThread {
            return resolve()
        }
        return DispatchQueue.main.sync(execute: resolve)
    }

    private static func buildDisplayContext(targetDisplayID: CGDirectDisplayID,
                                            finderPID: pid_t?,
                                            snapshots: [FinderWindowSnapshot]) -> FinderDisplayContext {
        let targetSpaceID = SkyLightSpaces.currentSpaceID(for: targetDisplayID)
        guard let finderPID else {
            return FinderDisplayContext(
                targetDisplayID: targetDisplayID,
                targetSpaceID: targetSpaceID,
                onScreenWindowDisplays: [:],
                allWindowDisplays: [:],
                windowSpaceIDs: [:]
            )
        }

        let displays = AXHelper.activeDisplays()
        let onScreenBounds = windowBoundsMap(pid: finderPID, option: [.optionOnScreenOnly, .excludeDesktopElements])
        let allBounds = windowBoundsMap(pid: finderPID, option: [.optionAll, .excludeDesktopElements])

        var onScreenWindowDisplays: [Int: CGDirectDisplayID] = [:]
        for (windowID, bounds) in onScreenBounds {
            if let displayID = AXHelper.displayID(for: bounds, in: displays) {
                onScreenWindowDisplays[windowID] = displayID
            }
        }

        var allWindowDisplays: [Int: CGDirectDisplayID] = [:]
        for (windowID, bounds) in allBounds {
            if let displayID = AXHelper.displayID(for: bounds, in: displays) {
                allWindowDisplays[windowID] = displayID
            }
        }

        var windowSpaceIDs: [Int: Set<UInt64>] = [:]
        for snapshot in snapshots {
            windowSpaceIDs[snapshot.id] = SkyLightSpaces.spaceIDs(for: snapshot.id)
        }

        // In a minimized multi-tab Finder window, some tab IDs can report an empty Space list
        // while a sibling tab with matching bounds reports the real Space ID.
        for snapshot in snapshots where (windowSpaceIDs[snapshot.id]?.isEmpty ?? true) {
            guard let bounds = allBounds[snapshot.id] else { continue }
            for other in snapshots where other.id != snapshot.id {
                guard let otherSpaces = windowSpaceIDs[other.id],
                      !otherSpaces.isEmpty,
                      let otherBounds = allBounds[other.id],
                      AXHelper.framesMatch(bounds, otherBounds) else {
                    continue
                }
                windowSpaceIDs[snapshot.id] = otherSpaces
                break
            }
        }

        return FinderDisplayContext(
            targetDisplayID: targetDisplayID,
            targetSpaceID: targetSpaceID,
            onScreenWindowDisplays: onScreenWindowDisplays,
            allWindowDisplays: allWindowDisplays,
            windowSpaceIDs: windowSpaceIDs
        )
    }

    private static func createNewWindow(literalPath: String,
                                        path: String,
                                        targetDisplay: FinderTargetDisplay?) {
        guard let targetDisplay else {
            // Create the window before activating Finder so Mission Control does not
            // switch Spaces when an existing Finder window lives on another Space.
            let source = """
            tell application "Finder"
                make new Finder window to (POSIX file "\(literalPath)" as alias)
                activate
            end tell
            """
            let (_, error) = runAppleScript(source)
            handleCreateError(error, path: path)
            return
        }

        let createSource = """
        tell application "Finder"
            set newWin to make new Finder window to (POSIX file "\(literalPath)" as alias)
            set b to bounds of newWin
            return (id of newWin as text) & "|" & (item 1 of b as text) & "," & (item 2 of b as text) & "," & (item 3 of b as text) & "," & (item 4 of b as text)
        end tell
        """
        let (descriptor, error) = runAppleScript(createSource)
        if let error {
            handleCreateError(error, path: path)
            return
        }

        guard let created = parseCreatedWindowInfo(descriptor?.stringValue ?? "") else {
            _ = runAppleScript("tell application \"Finder\" to activate")
            return
        }

        let displays = AXHelper.activeDisplays()
        var expectedBounds = created.bounds
        if AXHelper.displayID(for: created.bounds, in: displays) != targetDisplay.id {
            let movedBounds = centeredBounds(windowSize: created.bounds.size, in: targetDisplay.visibleCGFrame)
            let moveSource = """
            tell application "Finder"
                set bounds of (first Finder window whose id is \(created.id)) to {\(Int(movedBounds.minX)), \(Int(movedBounds.minY)), \(Int(movedBounds.maxX)), \(Int(movedBounds.maxY))}
            end tell
            """
            let (_, moveError) = runAppleScript(moveSource)
            if moveError == nil {
                expectedBounds = movedBounds
            }
        }

        focusCreatedWindow(
            windowID: created.id,
            expectedBounds: expectedBounds,
            targetDisplayID: targetDisplay.id,
            displays: displays
        )
    }

    private static func focusCreatedWindow(windowID: Int,
                                           expectedBounds: CGRect,
                                           targetDisplayID: CGDirectDisplayID,
                                           displays: [DisplayBounds]) {
        guard let finderApp = NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentifiers.finderBundleID).first else {
            _ = runAppleScript("tell application \"Finder\" to activate")
            return
        }
        let finderPID = finderApp.processIdentifier

        var observedFrame = expectedBounds
        for attempt in 0..<12 {
            let boundsMap = windowBoundsMap(pid: finderPID, option: [.optionOnScreenOnly, .excludeDesktopElements])
            if let frame = boundsMap[windowID],
               AXHelper.displayID(for: frame, in: displays) == targetDisplayID {
                observedFrame = frame
                break
            }
            if attempt < 11 {
                usleep(25_000)
            }
        }

        if let match = AXHelper.resolveWindow(pid: finderPID, frame: observedFrame) {
            AXUIElementPerformAction(match.window, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(match.window, kAXMainAttribute as CFString, kCFBooleanTrue)
        }

        // Activate without `.activateAllWindows` so existing windows on other
        // displays or Spaces are not pulled forward or switched to.
        finderApp.activate(options: [.activateIgnoringOtherApps])
        for attempt in 0..<8 {
            if AXHelper.isFrontmost(finderPID) { break }
            if attempt < 7 { usleep(20_000) }
        }

        if let match = AXHelper.resolveWindow(pid: finderPID, frame: observedFrame) {
            let appElement = AXUIElementCreateApplication(finderPID)
            AXUIElementSetMessagingTimeout(appElement, 1.0)
            if let focused = AXHelper.focusedFrame(of: appElement),
               !AXHelper.framesMatch(focused, match.frame) {
                AXUIElementPerformAction(match.window, kAXRaiseAction as CFString)
                AXUIElementSetAttributeValue(match.window, kAXMainAttribute as CFString, kCFBooleanTrue)
            }
        }
    }

    private static func handleCreateError(_ error: NSDictionary?, path: String) {
        guard let error else { return }
        // Only a permission denial (-1743) is guaranteed to happen before any
        // window is created. Other failures may have already opened a window,
        // and falling back there would open the folder a second time.
        guard (error[NSAppleScript.errorNumber] as? Int) == -1743 else { return }
        PermissionService.showAutomationAlertIfNeeded()
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    private static func restoreWindowAndOpenTab(windowID: Int,
                                                needsUncollapse: Bool,
                                                literalPath: String,
                                                path: String,
                                                finderPID: pid_t,
                                                targetDisplay: FinderTargetDisplay?) {
        let activateSource = """
        tell application "Finder"
            set targetWin to first Finder window whose id is \(windowID)
            if collapsed of targetWin is true then
                set collapsed of targetWin to false
            end if
            set index of targetWin to 1
            activate
            return id of front Finder window
        end tell
        """
        let (activateDescriptor, activateError) = runAppleScript(activateSource)
        guard activateError == nil else {
            createNewWindow(literalPath: literalPath, path: path, targetDisplay: targetDisplay)
            return
        }
        let previousFrontID = Int(activateDescriptor?.int32Value ?? Int32(windowID))

        let maxAttempts = needsUncollapse ? 40 : 32
        var newTabMenuItem: AXUIElement?
        for attempt in 0..<maxAttempts {
            if AXHelper.isFrontmost(finderPID),
               hasReadyFocusedWindow(pid: finderPID),
               let menuItem = findNewTabMenuItem(pid: finderPID) {
                newTabMenuItem = menuItem
                break
            }
            if attempt < maxAttempts - 1 {
                usleep(25_000)
            }
        }

        guard let menuItem = newTabMenuItem,
              AXUIElementPerformAction(menuItem, kAXPressAction as CFString) == .success else {
            createNewWindow(literalPath: literalPath, path: path, targetDisplay: targetDisplay)
            return
        }

        var createdWindowID: Int?
        let frontIDSource = """
        tell application "Finder"
            return id of front Finder window
        end tell
        """
        for attempt in 0..<27 {
            let (idDescriptor, idError) = runAppleScript(frontIDSource)
            if idError == nil,
               let currentID = idDescriptor.map({ Int($0.int32Value) }),
               currentID != 0,
               currentID != previousFrontID {
                createdWindowID = currentID
                break
            }
            if attempt < 26 {
                usleep(30_000)
            }
        }

        guard let newID = createdWindowID else {
            createNewWindow(literalPath: literalPath, path: path, targetDisplay: targetDisplay)
            return
        }

        let setTargetSource = """
        tell application "Finder"
            set target of (first Finder window whose id is \(newID)) to (POSIX file "\(literalPath)" as alias)
        end tell
        """
        _ = runAppleScript(setTargetSource)
    }

    private static func windowBoundsMap(pid: pid_t, option: CGWindowListOption) -> [Int: CGRect] {
        guard let infos = CGWindowListCopyWindowInfo(option, kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }
        var result: [Int: CGRect] = [:]
        for info in infos {
            guard let owner = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  owner == pid,
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer == 0,
                  let number = (info[kCGWindowNumber as String] as? NSNumber)?.intValue,
                  let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary) else {
                continue
            }
            result[number] = bounds
        }
        return result
    }

    private static func hasReadyFocusedWindow(pid: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 1.0)
        guard let value = AXHelper.copyAttribute(appElement, kAXFocusedWindowAttribute as String),
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return false
        }
        let focused = unsafeBitCast(value, to: AXUIElement.self)
        return !AXHelper.isMinimized(focused)
    }

    private static func findNewTabMenuItem(pid: pid_t) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 1.0)

        guard let menuBarValue = AXHelper.copyAttribute(appElement, kAXMenuBarAttribute as String),
              CFGetTypeID(menuBarValue) == AXUIElementGetTypeID() else {
            return nil
        }
        let menuBar = unsafeBitCast(menuBarValue, to: AXUIElement.self)
        guard let topItems = AXHelper.copyAttribute(menuBar, kAXChildrenAttribute as String) as? [AXUIElement],
              !topItems.isEmpty else {
            return nil
        }

        // Search File menu (index 2) first, then other menus (skipping Apple menu at index 0).
        var orderedTopItems: [AXUIElement] = []
        if topItems.indices.contains(2) {
            orderedTopItems.append(topItems[2])
        }
        for (index, item) in topItems.enumerated() where index != 0 && index != 2 {
            orderedTopItems.append(item)
        }

        for topItem in orderedTopItems {
            if let match = findMenuItem(inBarItem: topItem, matchShortcutOnly: true) {
                return match
            }
        }

        if topItems.indices.contains(2),
           let fallback = findMenuItem(inBarItem: topItems[2], matchShortcutOnly: false) {
            return fallback
        }
        return nil
    }

    private static func findMenuItem(inBarItem barItem: AXUIElement, matchShortcutOnly: Bool) -> AXUIElement? {
        guard let submenus = AXHelper.copyAttribute(barItem, kAXChildrenAttribute as String) as? [AXUIElement] else {
            return nil
        }
        for submenu in submenus {
            guard let items = AXHelper.copyAttribute(submenu, kAXChildrenAttribute as String) as? [AXUIElement] else {
                continue
            }
            for item in items {
                guard isMenuItemEnabled(item) else { continue }
                if matchShortcutOnly {
                    if let cmdChar = AXHelper.copyAttribute(item, kAXMenuItemCmdCharAttribute as String) as? String,
                       cmdChar.caseInsensitiveCompare("T") == .orderedSame,
                       let modifiers = (AXHelper.copyAttribute(item, kAXMenuItemCmdModifiersAttribute as String) as? NSNumber)?.uint32Value,
                       modifiers == 0 /* kAXMenuItemModifierNone: Command only */ {
                        return item
                    }
                } else if let title = AXHelper.copyAttribute(item, kAXTitleAttribute as String) as? String,
                          ["New Tab", "新建标签页", "新增標籤頁"].contains(title) {
                    return item
                }
            }
        }
        return nil
    }

    private static func isMenuItemEnabled(_ item: AXUIElement) -> Bool {
        (AXHelper.copyAttribute(item, kAXEnabledAttribute as String) as? Bool) ?? false
    }

    private static func runAppleScript(_ source: String) -> (NSAppleEventDescriptor?, NSDictionary?) {
        var error: NSDictionary?
        let descriptor = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return (descriptor, error)
    }

    private static func appleScriptStringLiteral(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
