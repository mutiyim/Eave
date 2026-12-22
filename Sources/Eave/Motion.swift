import AppKit
import SwiftUI

/// Every animation choice, and the one place that handles Reduce Motion: short
/// fades with no bounce, scale, slide or retract. Views read the SwiftUI
/// environment (it updates live); other code asks NSWorkspace when it animates.
enum Motion {
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let fade = Animation.easeInOut(duration: 0.18)
    static let retractDuration: TimeInterval = 0.25

    /// How far the compact island gives while a swipe is under way: sideways for
    /// left and right, taller for down. Eases into the limit; still when reduced.
    static func swipeHint(_ direction: SwipeDirection, progress: CGFloat, reduced: Bool) -> CGSize {
        guard !reduced else { return .zero }
        let pull = 4 * sin(min(max(progress, 0), 1) * .pi / 2)
        switch direction {
        case .left: return CGSize(width: -pull, height: 0)
        case .right: return CGSize(width: pull, height: 0)
        case .down: return CGSize(width: 0, height: pull)
        case .up: return .zero
        }
    }
}

extension Animation {
    private static func motion(_ full: Animation) -> Animation { Motion.isReduced ? Motion.fade : full }
    static var notchOpen: Animation { motion(.spring(duration: 0.42, bounce: 0.2)) }
    static var notchClose: Animation { motion(.spring(duration: 0.32, bounce: 0)) }
    static var notchActivity: Animation { motion(.smooth(duration: 0.38)) }
    static var notchTab: Animation { motion(.snappy(duration: 0.25)) }
    static var notchDrop: Animation { motion(.snappy(duration: 0.2)) }
    static var notchSwipeHint: Animation { motion(.spring(duration: 0.3, bounce: 0.45)) }
}

/// A quick shrink while pressed (a dim with Reduce Motion).
struct PressButtonStyle: ButtonStyle {
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
            .animation(.spring(duration: 0.2, bounce: 0.3), value: configuration.isPressed)
    }
}

/// Morphs one SF Symbol into the next.
private struct SymbolSwap: ViewModifier {
    let symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            .animation(.default, value: symbol)
    }
}

/// Rolls countdown digits when the shown text changes.
private struct CountdownDigits: ViewModifier {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .opacity : .numericText(countsDown: true))
            .animation(reduceMotion ? Motion.fade : .snappy(duration: 0.25), value: text)
    }
}

/// Lets a level bar glide between key repeats (jumps with Reduce Motion).
private struct LevelGlide: ViewModifier {
    let value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .smooth(duration: 0.15), value: value)
    }
}

/// Pulls the island up into the top edge (or fades it) before the panel is ordered out.
private struct Retract: ViewModifier {
    let isHidden: Bool
    /// Far enough to take the island and its shadow off screen.
    let distance: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: isHidden && !reduceMotion ? -distance : 0)
            .opacity(isHidden && reduceMotion ? 0 : 1)
            .animation(reduceMotion ? Motion.fade
                       : isHidden ? .easeIn(duration: Motion.retractDuration) : .notchOpen,
                       value: isHidden)
    }
}

extension View {
    func symbolSwap(_ symbol: String) -> some View { modifier(SymbolSwap(symbol: symbol)) }
    func countdownDigits(_ text: String) -> some View { modifier(CountdownDigits(text: text)) }
    func levelGlide(_ value: Double) -> some View { modifier(LevelGlide(value: value)) }
    func retract(_ isHidden: Bool, distance: CGFloat) -> some View {
        modifier(Retract(isHidden: isHidden, distance: distance))
    }
}
