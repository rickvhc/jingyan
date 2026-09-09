import SwiftUI

struct JingyanSettingsTrailingControlLayout: Layout {
    let spacing: CGFloat

    init(spacing: CGFloat = 12) {
        self.spacing = spacing
    }

    static func controlOrigin(
        in bounds: CGRect,
        controlSize: CGSize
    ) -> CGPoint {
        CGPoint(
            x: bounds.maxX - controlSize.width,
            y: bounds.midY - controlSize.height / 2
        )
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let intrinsicWidth = sizes.reduce(0) { $0 + $1.width }
            + spacing * CGFloat(max(subviews.count - 1, 0))
        return CGSize(
            width: proposal.width ?? intrinsicWidth,
            height: sizes.map(\.height).max() ?? 0
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard subviews.count == 2 else { return }
        let controlSize = subviews[1].sizeThatFits(.unspecified)
        let controlOrigin = Self.controlOrigin(
            in: bounds,
            controlSize: controlSize
        )
        let labelWidth = max(controlOrigin.x - bounds.minX - spacing, 0)

        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: labelWidth, height: bounds.height)
        )
        subviews[1].place(
            at: controlOrigin,
            anchor: .topLeading,
            proposal: ProposedViewSize(controlSize)
        )
    }
}
