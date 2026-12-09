import SwiftUI

/// Progress as a pebble on a track: it rolls in from the left and comes to rest at how much is used.
/// An optional ring on the track marks where spending should be by today.
struct PebbleProgress: View {
    let value: Double
    var tint: Color = Theme.accent
    /// How far through the month we are (0 to 1), or nil to hide the marker.
    var pace: Double? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0

    private let pebble = CGSize(width: 24, height: 19)
    private let trackHeight: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            // Keep the pebble inside the card at 0% and 100%.
            let inset = pebble.width / 2
            let run = max(proxy.size.width - pebble.width, 0)
            let clamped = min(max(shown, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.14))
                    .frame(height: trackHeight)
                Capsule().fill(tint.opacity(0.45))
                    .frame(width: inset + run * clamped, height: trackHeight)
                if let pace {
                    Circle()
                        .fill(Theme.card)
                        .overlay { Circle().strokeBorder(.secondary, lineWidth: 1.5) }
                        .frame(width: 8, height: 8)
                        .offset(x: inset + run * min(max(pace, 0), 1) - 4)
                }
                RiverStone()
                    .fill(tint.gradient)
                    .overlay(alignment: .topLeading) {
                        // A soft highlight so it reads as a smooth stone.
                        Ellipse().fill(.white.opacity(0.35))
                            .frame(width: 8, height: 5)
                            .offset(x: 5, y: 4)
                    }
                    .frame(width: pebble.width, height: pebble.height)
                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                    .rotationEffect(.degrees(reduceMotion ? 0 : clamped * 540))
                    .offset(x: run * clamped)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: pebble.height + 2)
        .onAppear { roll(to: value) }
        .onChange(of: value) { _, new in roll(to: new) }
        .accessibilityElement()
        .accessibilityLabel(Text("Progress"))
        .accessibilityValue(Text(accessibilityText))
    }

    private var accessibilityText: String {
        let used = "\(Int((value * 100).rounded())) percent used"
        guard let pace else { return used }
        return "\(used), \(Int((pace * 100).rounded())) percent of the month gone"
    }

    private func roll(to target: Double) {
        if reduceMotion {
            shown = target
        } else {
            withAnimation(.spring(duration: 1.1, bounce: 0.15)) { shown = target }
        }
    }
}
