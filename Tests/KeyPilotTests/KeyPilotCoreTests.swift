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
}
