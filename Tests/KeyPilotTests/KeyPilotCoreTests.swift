import ApplicationServices
import CoreGraphics
import Foundation
import Testing
@testable import KeyPilot

@Suite("KeyPilot Core Tests")
struct KeyPilotCoreTests {
    @Test("RadialLayout computes valid geometry for 1 to 16 items")
    func radialLayoutBounds() {
        for count in 1...16 {
            let layout = RadialLayout.compute(count: count, maxOuterRadius: 400)
            #expect(layout.innerRadius >= 32)
            #expect(layout.outerRadius <= 400)
            #expect(layout.outerRadius > layout.innerRadius)
            #expect(layout.iconSize >= 24)
        }
    }

    @Test("RadialLayout shrinks icon size on small screens without overlapping")
    func radialLayoutSmallScreen() {
        let layout = RadialLayout.compute(count: 12, maxOuterRadius: 150)
        #expect(layout.outerRadius <= 150)
        #expect(layout.innerRadius >= 32)
        #expect(layout.iconSize < 82)
    }

    @Test("ShortcutFormatter formats modifier-only and combo shortcuts")
    func shortcutFormatting() {
        #expect(
            ShortcutFormatter.description(
                keyCode: HotKeyConstants.modifierOnlyKeyCode,
                modifiers: 2048 // optionKey
            ) == "⌥"
        )
        #expect(
            ShortcutFormatter.hudText(
                keyCode: 49, // kVK_Space
                modifiers: 2048
            ) == "⌥ space"
        )
    }

    @Test("HotKeyReleaseGate allows once per press until rearmed")
    func releaseGateDebounce() {
        let gate = HotKeyReleaseGate()
        #expect(gate.consume(keyCode: 49) == true)
        #expect(gate.consume(keyCode: 49) == false)
        gate.rearm()
        // Immediate re-consume within minimumInterval (80ms) is still debounced
        #expect(gate.consume(keyCode: 49) == false)
    }

    @Test("RadialModifierHoldState cancels hold when Option+Space is pressed before threshold")
    func radialHoldCancelledByOtherKeyBeforeShow() {
        var state = RadialModifierHoldState()
        #expect(
            state.handleFlagsChanged(onlyTargetDown: true, targetDown: true, mode: .hold, isPanelVisible: false)
                == .startPendingHold
        )
        #expect(state.handleOtherKeyPressed(isPanelVisible: false) == .cancelHold(dismissVisible: false))
        #expect(state.handleHoldTimerFired(onlyTargetStillDown: true, anyOtherKeyDown: false) == false)
        #expect(
            state.handleFlagsChanged(onlyTargetDown: false, targetDown: false, mode: .hold, isPanelVisible: false)
                == .releaseHold(wasTriggered: false, shouldToggle: false)
        )
    }

    @Test("RadialModifierHoldState dismisses visible palette when Option+Space is pressed during hold")
    func radialHoldDismissedByOtherKeyAfterShow() {
        var state = RadialModifierHoldState()
        #expect(
            state.handleFlagsChanged(onlyTargetDown: true, targetDown: true, mode: .hold, isPanelVisible: false)
                == .startPendingHold
        )
        #expect(state.handleHoldTimerFired(onlyTargetStillDown: true, anyOtherKeyDown: false) == true)
        #expect(state.handleOtherKeyPressed(isPanelVisible: true) == .cancelHold(dismissVisible: true))
        // Releasing Option afterwards must not trigger release-to-launch.
        #expect(
            state.handleFlagsChanged(onlyTargetDown: false, targetDown: false, mode: .hold, isPanelVisible: false)
                == .releaseHold(wasTriggered: false, shouldToggle: false)
        )
    }

    @Test("RadialModifierHoldState dismisses open toggle-mode palette on Option+Space without re-opening")
    func radialToggleDismissedByOptionSpace() {
        var state = RadialModifierHoldState()
        #expect(
            state.handleFlagsChanged(onlyTargetDown: true, targetDown: true, mode: .toggle, isPanelVisible: true)
                == .startPendingHold
        )
        #expect(state.handleOtherKeyPressed(isPanelVisible: true) == .cancelHold(dismissVisible: true))
        #expect(
            state.handleFlagsChanged(onlyTargetDown: false, targetDown: false, mode: .toggle, isPanelVisible: false)
                == .releaseHold(wasTriggered: false, shouldToggle: false)
        )
    }

    @Test("RadialModifierHoldState dismisses visible palette on non-modifier key without poisoning next hold")
    func radialDismissWithoutModifierDoesNotPoisonNextHold() {
        var state = RadialModifierHoldState()
        #expect(state.handleOtherKeyPressed(isPanelVisible: true) == .cancelHold(dismissVisible: true))
        #expect(
            state.handleFlagsChanged(onlyTargetDown: true, targetDown: true, mode: .hold, isPanelVisible: false)
                == .startPendingHold
        )
    }

    @Test("RadialModifierHoldState stays cancelled after keyDown+keyUp during hold until modifier is released")
    func radialHoldStaysCancelledAcrossKeyUpAndSubsequentCombos() {
        var state = RadialModifierHoldState()
        #expect(
            state.handleFlagsChanged(onlyTargetDown: true, targetDown: true, mode: .hold, isPanelVisible: false)
                == .startPendingHold
        )
        // Simulate pressing and releasing C while Command stays held (Cmd+C).
        #expect(state.handleOtherKeyPressed(isPanelVisible: false) == .cancelHold(dismissVisible: false))
        #expect(state.handleOtherKeyPressed(isPanelVisible: false) == .none)
        // Hold timer firing afterwards must not open the radial launcher.
        #expect(state.handleHoldTimerFired(onlyTargetStillDown: true, anyOtherKeyDown: false) == false)
        // Continuing to hold Command alone or pressing Cmd+V must not re-arm pending hold.
        #expect(
            state.handleFlagsChanged(onlyTargetDown: true, targetDown: true, mode: .hold, isPanelVisible: false)
                == .none
        )
        #expect(state.handleOtherKeyPressed(isPanelVisible: false) == .none)
        // Releasing Command resets state so the next solo Command hold works again.
        #expect(
            state.handleFlagsChanged(onlyTargetDown: false, targetDown: false, mode: .hold, isPanelVisible: false)
                == .releaseHold(wasTriggered: false, shouldToggle: false)
        )
        #expect(
            state.handleFlagsChanged(onlyTargetDown: true, targetDown: true, mode: .hold, isPanelVisible: false)
                == .startPendingHold
        )
    }

    @Test("RadialRunningAppMatcher matches by bundleID, path fallback, and filters inactive apps")
    func radialRunningAppMatching() {
        let items = [
            RadialAppItem(
                id: "1",
                appName: "Safari",
                appPath: "/Applications/Safari.app",
                bundleIdentifier: "com.apple.Safari"
            ),
            RadialAppItem(
                id: "2",
                appName: "Custom Tool",
                appPath: "/Applications/Utilities/../CustomTool.app",
                bundleIdentifier: nil
            ),
            RadialAppItem(
                id: "3",
                appName: "Terminated App",
                appPath: "/Applications/Terminated.app",
                bundleIdentifier: "com.example.terminated"
            ),
            RadialAppItem(
                id: "4",
                appName: "Background Agent",
                appPath: "/Applications/Agent.app",
                bundleIdentifier: "com.example.agent"
            ),
            RadialAppItem(
                id: "5",
                appName: "Idle App",
                appPath: "/Applications/Idle.app",
                bundleIdentifier: "com.example.idle"
            ),
        ]

        let snapshots = [
            // Cryptex-relocated Safari path differs from /Applications/Safari.app, case differs
            RadialRunningAppSnapshot(
                bundleIdentifier: "COM.APPLE.SAFARI ",
                bundlePath: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
            ),
            // No bundleIdentifier on item, matched by standardized path
            RadialRunningAppSnapshot(
                bundleIdentifier: nil,
                bundlePath: "/Applications/CustomTool.app"
            ),
            // Terminated process must not match
            RadialRunningAppSnapshot(
                bundleIdentifier: "com.example.terminated",
                bundlePath: "/Applications/Terminated.app",
                isTerminated: true
            ),
            // Background-only (.prohibited) process must not match
            RadialRunningAppSnapshot(
                bundleIdentifier: "com.example.agent",
                bundlePath: "/Applications/Agent.app",
                isBackgroundOnly: true
            ),
        ]

        let running = RadialRunningAppMatcher.runningIndices(for: items, runningApps: snapshots)
        #expect(running == Set([0, 1]))
    }

    @Test("RadialLayout.runningDotRect keeps minimalist dot centered below icon and inside ring")
    func radialRunningDotGeometry() {
        let cases: [(count: Int, maxOuterRadius: CGFloat)] =
            (1...16).map { ($0, 400) } + [(12, 150)]

        for (count, maxOuterRadius) in cases {
            let layout = RadialLayout.compute(count: count, maxOuterRadius: maxOuterRadius)
            let ringHalfWidth = (layout.outerRadius - layout.innerRadius) / 2
            let iconMidRadius = (layout.innerRadius + layout.outerRadius) / 2
            let iconCenter = CGPoint(x: 500, y: 500 + iconMidRadius)

            for scale in [1.0, 1.14] {
                let iconSize = layout.iconSize * scale
                let dotRect = RadialLayout.runningDotRect(
                    iconCenter: iconCenter,
                    iconSize: iconSize,
                    baseIconSize: layout.iconSize,
                    innerRadius: layout.innerRadius,
                    outerRadius: layout.outerRadius
                )
                #expect(abs(dotRect.midX - iconCenter.x) < 0.001)
                #expect(dotRect.midY < iconCenter.y)
                #expect(dotRect.width >= 3.5 && dotRect.width <= 5.0)
                #expect(abs(dotRect.width - dotRect.height) < 0.001)
                #expect(dotRect.minY >= iconCenter.y - ringHalfWidth)
            }
        }
    }

    @Test("RadialAppStore.moveItem reorders items cleanly for valid drag drops")
    func radialAppListDragMove() {
        var items = ["A", "B", "C", "D"]
        #expect(RadialAppStore.moveItem(&items, from: 0, toDropRow: 2) == true)
        #expect(items == ["B", "A", "C", "D"])

        #expect(RadialAppStore.moveItem(&items, from: 0, toDropRow: 4) == true)
        #expect(items == ["A", "C", "D", "B"])

        #expect(RadialAppStore.moveItem(&items, from: 3, toDropRow: 1) == true)
        #expect(items == ["A", "B", "C", "D"])

        #expect(RadialAppStore.moveItem(&items, from: 3, toDropRow: 0) == true)
        #expect(items == ["D", "A", "B", "C"])
    }

    @Test("RadialAppStore.moveItem rejects no-op and out-of-bounds drops")
    func radialAppListDragMoveRejectsInvalid() {
        var items = ["A", "B", "C"]
        #expect(RadialAppStore.moveItem(&items, from: 1, toDropRow: 1) == false)
        #expect(RadialAppStore.moveItem(&items, from: 1, toDropRow: 2) == false)
        #expect(RadialAppStore.moveItem(&items, from: -1, toDropRow: 0) == false)
        #expect(RadialAppStore.moveItem(&items, from: 3, toDropRow: 0) == false)
        #expect(RadialAppStore.moveItem(&items, from: 0, toDropRow: -1) == false)
        #expect(RadialAppStore.moveItem(&items, from: 0, toDropRow: 4) == false)
        #expect(items == ["A", "B", "C"])
    }

    @Test("RadialAppStore.normalizedDropRow converts on-row drops to insertion rows")
    func radialAppListNormalizedDropRow() {
        #expect(RadialAppStore.normalizedDropRow(sourceRow: 0, proposedRow: 2, isOnRow: false) == 2)
        #expect(RadialAppStore.normalizedDropRow(sourceRow: 0, proposedRow: 2, isOnRow: true) == 3)
        #expect(RadialAppStore.normalizedDropRow(sourceRow: 3, proposedRow: 1, isOnRow: true) == 1)
    }

    @Test("PermissionService maps Automation OSStatus codes and exposes valid settings URLs")
    func permissionServiceStatusAndURLs() {
        typealias Status = PermissionService.AutomationPermissionStatus

        #expect(Status.from(osStatus: noErr) == .authorized)
        #expect(Status.from(osStatus: noErr).isAuthorized == true)

        #expect(Status.from(osStatus: OSStatus(errAEEventNotPermitted)) == .denied)
        #expect(Status.from(osStatus: OSStatus(errAEEventNotPermitted)).isAuthorized == false)

        #expect(Status.from(osStatus: OSStatus(errAEEventWouldRequireUserConsent)) == .notDetermined)
        #expect(Status.from(osStatus: OSStatus(errAEEventWouldRequireUserConsent)).isAuthorized == false)

        #expect(Status.from(osStatus: OSStatus(-600)) == .unavailable)
        #expect(Status.from(osStatus: OSStatus(-600)).isAuthorized == false)

        #expect(URL(string: PermissionService.accessibilitySettingsURLString)?.scheme == "x-apple.systempreferences")
        #expect(URL(string: PermissionService.automationSettingsURLString)?.scheme == "x-apple.systempreferences")
    }

    @Test("FinderService.parseWindowSnapshots parses valid lines and ignores malformed lines")
    func finderWindowSnapshotParsing() {
        #expect(FinderService.parseWindowSnapshots("") == [])
        let raw = """
        101|false
        102 | TRUE
        invalid
        103|maybe
        
        104|False
        """
        #expect(
            FinderService.parseWindowSnapshots(raw) == [
                FinderWindowSnapshot(id: 101, isCollapsed: false),
                FinderWindowSnapshot(id: 102, isCollapsed: true),
                FinderWindowSnapshot(id: 104, isCollapsed: false),
            ]
        )
    }

    @Test("FinderService.decideAction handles mode, dual-display, spaces, minimized, and hidden states")
    func finderOpenActionDecision() {
        let display0: CGDirectDisplayID = 100
        let display1: CGDirectDisplayID = 200
        let space0: UInt64 = 1
        let space1: UInt64 = 108
        let space1Other: UInt64 = 109

        let windows = [
            FinderWindowSnapshot(id: 10, isCollapsed: false),
            FinderWindowSnapshot(id: 20, isCollapsed: true),
            FinderWindowSnapshot(id: 30, isCollapsed: false),
        ]

        // .newWindow always creates a new window
        #expect(
            FinderService.decideAction(
                mode: .newWindow,
                newWindowWhenOnlyInOtherSpace: true,
                windows: windows,
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [10: display0, 30: display0],
                    allWindowDisplays: [10: display0, 20: display0, 30: display0],
                    windowSpaceIDs: [10: [space0], 20: [space0], 30: [space0]]
                ),
                isFinderHidden: false
            ) == .createNewWindow
        )

        // Empty windows list creates a new window
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: false,
                windows: [],
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [:],
                    windowSpaceIDs: [:]
                ),
                isFinderHidden: false
            ) == .createNewWindow
        )

        // Prefers first visible uncollapsed window on targetDisplay
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: true,
                windows: windows,
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [10: display1, 30: display0],
                    allWindowDisplays: [10: display1, 20: display1, 30: display0],
                    windowSpaceIDs: [10: [space1], 20: [space1], 30: [space0]]
                ),
                isFinderHidden: false
            ) == .reuseWindow(id: 30, needsUncollapse: false)
        )

        // Dual-display on-screen: visible Finder window on display1 while user is on display0
        let onOtherDisplayOnly = [
            FinderWindowSnapshot(id: 40, isCollapsed: false),
            FinderWindowSnapshot(id: 50, isCollapsed: false),
        ]
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: true,
                windows: onOtherDisplayOnly,
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [40: display1, 50: display1],
                    allWindowDisplays: [40: display1, 50: display1],
                    windowSpaceIDs: [40: [space1], 50: [space1]]
                ),
                isFinderHidden: false
            ) == .createNewWindow
        )
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: false,
                windows: onOtherDisplayOnly,
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [40: display1, 50: display1],
                    allWindowDisplays: [40: display1, 50: display1],
                    windowSpaceIDs: [40: [space1], 50: [space1]]
                ),
                isFinderHidden: false
            ) == .reuseWindow(id: 40, needsUncollapse: false)
        )

        // Dual-display minimized: minimized window on display1 while user is on display0 (by Space ID and by display fallback)
        let minimizedOnOtherDisplay = [FinderWindowSnapshot(id: 21, isCollapsed: true)]
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: true,
                windows: minimizedOnOtherDisplay,
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [21: display1],
                    windowSpaceIDs: [21: [space1]]
                ),
                isFinderHidden: false
            ) == .createNewWindow
        )
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: true,
                windows: minimizedOnOtherDisplay,
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [21: display1],
                    windowSpaceIDs: [:]
                ),
                isFinderHidden: false
            ) == .createNewWindow
        )
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: false,
                windows: minimizedOnOtherDisplay,
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [21: display1],
                    windowSpaceIDs: [21: [space1]]
                ),
                isFinderHidden: false
            ) == .reuseWindow(id: 21, needsUncollapse: true)
        )

        // Minimized window in current display and Space is reused and uncollapsed
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: true,
                windows: [FinderWindowSnapshot(id: 22, isCollapsed: true)],
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [22: display0],
                    windowSpaceIDs: [22: [space0]]
                ),
                isFinderHidden: false
            ) == .reuseWindow(id: 22, needsUncollapse: true)
        )

        // Same-display different Space (visible and minimized on space1 while user is on space1Other)
        let otherSpaceSameDisplay = [
            FinderWindowSnapshot(id: 41, isCollapsed: false),
            FinderWindowSnapshot(id: 42, isCollapsed: true),
        ]
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: true,
                windows: otherSpaceSameDisplay,
                context: FinderDisplayContext(
                    targetDisplayID: display1,
                    targetSpaceID: space1Other,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [41: display1, 42: display1],
                    windowSpaceIDs: [41: [space1], 42: [space1]]
                ),
                isFinderHidden: false
            ) == .createNewWindow
        )
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: false,
                windows: otherSpaceSameDisplay,
                context: FinderDisplayContext(
                    targetDisplayID: display1,
                    targetSpaceID: space1Other,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [41: display1, 42: display1],
                    windowSpaceIDs: [41: [space1], 42: [space1]]
                ),
                isFinderHidden: false
            ) == .reuseWindow(id: 41, needsUncollapse: false)
        )

        // Hidden Finder fallback respects newWindowWhenOnlyInOtherSpace and display/Space match
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: true,
                windows: [FinderWindowSnapshot(id: 60, isCollapsed: true), FinderWindowSnapshot(id: 70, isCollapsed: false)],
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [60: display1, 70: display1],
                    windowSpaceIDs: [60: [space1], 70: [space1]]
                ),
                isFinderHidden: true
            ) == .createNewWindow
        )
        #expect(
            FinderService.decideAction(
                mode: .reuseWindowNewTab,
                newWindowWhenOnlyInOtherSpace: false,
                windows: [FinderWindowSnapshot(id: 60, isCollapsed: true), FinderWindowSnapshot(id: 70, isCollapsed: false)],
                context: FinderDisplayContext(
                    targetDisplayID: display0,
                    targetSpaceID: space0,
                    onScreenWindowDisplays: [:],
                    allWindowDisplays: [60: display1, 70: display1],
                    windowSpaceIDs: [60: [space1], 70: [space1]]
                ),
                isFinderHidden: true
            ) == .reuseWindow(id: 70, needsUncollapse: false)
        )
    }

    @Test("FinderService.parseCreatedWindowInfo and centeredBounds handle normal, negative, and oversized rects")
    func finderCreatedWindowGeometry() {
        let normal = FinderService.parseCreatedWindowInfo("3655|177, -914, 1211, -192")
        #expect(normal?.id == 3655)
        #expect(normal?.bounds == CGRect(x: 177, y: -914, width: 1034, height: 722))

        #expect(FinderService.parseCreatedWindowInfo("invalid") == nil)
        #expect(FinderService.parseCreatedWindowInfo("10|100,100,50,200") == nil)

        let visible = CGRect(x: 0, y: 25, width: 1440, height: 813)
        let centered = FinderService.centeredBounds(windowSize: CGSize(width: 1000, height: 600), in: visible)
        #expect(centered == CGRect(x: 220, y: 132, width: 1000, height: 600))

        let clamped = FinderService.centeredBounds(windowSize: CGSize(width: 1800, height: 1000), in: visible)
        #expect(clamped == CGRect(x: 20, y: 45, width: 1400, height: 773))
    }

    @Test("AppSettings exposes expected Finder defaults")
    func finderSettingsDefaults() {
        #expect(AppSettings.defaultFinderOpenMode == .newWindow)
        #expect(AppSettings.defaultFinderNewWindowWhenOnlyInOtherSpace == true)
    }
}
