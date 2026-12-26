import CoreGraphics

/// Pure layout maths for the dock: where every slot goes while the pointer moves along it.
///
/// `cursor` is measured in the resting (unmagnified) bar. The point under the pointer never moves,
/// so the bar grows outwards around it and icons do not slide away while you aim.
struct DockLayout: Equatable {
    struct Slot: Equatable {
        var x: CGFloat
        var width: CGFloat
        var scale: CGFloat
    }

    var slots: [Slot] = []
    var left: CGFloat = 0
    var width: CGFloat = 0

    static func compute(widths: [CGFloat], fixed: [Bool], gap: CGFloat, cursor: CGFloat?,
                        amount: CGFloat, maxScale: CGFloat, range: CGFloat) -> DockLayout {
        let total = widths.reduce(0, +)
        guard total > 0 else { return DockLayout() }
        let point = min(max(cursor ?? total / 2, 0), total)

        var slots: [Slot] = []
        var baseX: CGFloat = 0, x: CGFloat = 0, anchor: CGFloat = 0
        for (i, w) in widths.enumerated() {
            var scale: CGFloat = 1
            if cursor != nil, !fixed[i], range > 0 {
                let distance = abs(point - (baseX + w / 2))
                if distance < range {
                    let c = cos(distance / range * .pi / 2)
                    scale = 1 + (maxScale - 1) * c * c * amount
                }
            }
            let grown = (w - gap) * scale + gap
            if point >= baseX && point <= baseX + w {
                anchor = x + (point - baseX) / w * grown
            }
            slots.append(Slot(x: x, width: grown, scale: scale))
            baseX += w
            x += grown
        }
        let left = point - anchor
        for i in slots.indices { slots[i].x += left }
        return DockLayout(slots: slots, left: left, width: x)
    }

    /// The largest icon size, up to the wanted one, with which the whole bar stays on screen even while magnified.
    static func fit(wanted: CGFloat, spans: [CGFloat], gap: CGFloat, padding: CGFloat, maxScale: CGFloat,
                    reach: CGFloat, screen: CGFloat) -> CGFloat {
        let margin: CGFloat = 8
        let room = screen - 2 * (margin + padding) - CGFloat(spans.count) * gap
        let units = spans.reduce(0, +) + reach * (maxScale - 1)
        guard units > 0 else { return wanted }
        return min(wanted, max(16, (room / units).rounded(.down)))
    }

    /// The slot under a point of the resting bar.
    static func index(at point: CGFloat, widths: [CGFloat]) -> Int? {
        var x: CGFloat = 0
        for (i, w) in widths.enumerated() {
            if point >= x && point < x + w { return i }
            x += w
        }
        return nil
    }
}
