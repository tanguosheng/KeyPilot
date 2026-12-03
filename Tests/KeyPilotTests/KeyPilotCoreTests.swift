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
}
