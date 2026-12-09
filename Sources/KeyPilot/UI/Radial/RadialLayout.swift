import CoreGraphics
import Foundation

struct RadialLayout {
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    let iconSize: CGFloat

    static func compute(count: Int, maxOuterRadius: CGFloat) -> RadialLayout {
        let minInner: CGFloat = 84
        let preferredIcon: CGFloat
        if count <= 4 {
            preferredIcon = 112
        } else if count <= 6 {
            preferredIcon = 102
        } else if count <= 8 {
            preferredIcon = 92
        } else if count <= 12 {
            preferredIcon = 82
        } else {
            preferredIcon = 74
        }

        let preferredRingWidth: CGFloat = max(102, preferredIcon + 28)
        guard count > 1 else {
            let outer = min(maxOuterRadius, minInner + preferredRingWidth)
            return RadialLayout(
                innerRadius: max(32, outer - preferredRingWidth),
                outerRadius: outer,
                iconSize: preferredIcon
            )
        }

        let minGap: CGFloat = 10
        let halfSector = CGFloat.pi / CGFloat(count)
        let sinHalf = max(sin(halfSector), 0.001)

        // Required center-circle radius so adjacent icons never overlap.
        let requiredMid = (preferredIcon + minGap) / (2 * sinHalf)
        let desiredMid = max(minInner + preferredRingWidth / 2, ceil(requiredMid))
        let desiredOuter = desiredMid + preferredRingWidth / 2

        if desiredOuter <= maxOuterRadius {
            let inner = max(minInner, desiredOuter - preferredRingWidth)
            return RadialLayout(
                innerRadius: inner,
                outerRadius: desiredOuter,
                iconSize: preferredIcon
            )
        }

        // Screen-bounded fallback: cap outer radius to screen and scale icon so
        // icons still never overlap.
        let clampedOuter = max(120, maxOuterRadius)
        let fittedIcon = floor((2 * clampedOuter * sinHalf - 26 * sinHalf - 8) / (1 + sinHalf))
        let finalIcon = min(preferredIcon, max(24, fittedIcon))
        let finalRingWidth = max(56, finalIcon + 26)
        let finalInner = max(32, clampedOuter - finalRingWidth)
        return RadialLayout(
            innerRadius: finalInner,
            outerRadius: clampedOuter,
            iconSize: finalIcon
        )
    }

    static func runningDotRect(
        iconCenter: CGPoint,
        iconSize: CGFloat,
        baseIconSize: CGFloat,
        innerRadius: CGFloat,
        outerRadius: CGFloat
    ) -> CGRect {
        let dotDiameter = min(5.0, max(3.5, (baseIconSize * 0.05 * 2).rounded() / 2))
        let ringHalfWidth = (outerRadius - innerRadius) / 2
        let maxOffset = max(0, ringHalfWidth - dotDiameter / 2 - 4)
        let desiredOffset = iconSize * 0.47 + dotDiameter * 0.5
        let dotOffset = min(desiredOffset, maxOffset)

        return CGRect(
            x: iconCenter.x - dotDiameter / 2,
            y: iconCenter.y - dotOffset - dotDiameter / 2,
            width: dotDiameter,
            height: dotDiameter
        )
    }
}
