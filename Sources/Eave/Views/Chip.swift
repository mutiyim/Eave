import AppKit
import SwiftUI

/// A small capsule button; with a chevron when it opens a menu.
struct Chip: View {
    let symbol: String
    let title: String
    let tint: Color
    let showsChevron: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).symbolSwap(symbol)
                Text(title).lineLimit(1).truncationMode(.middle)
                if showsChevron {
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.6)
                }
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(Capsule().fill(tint.opacity(isHovered ? 0.24 : 0.14)))
            .foregroundStyle(tint)
        }
        .buttonStyle(PressButtonStyle(scale: 0.96))
        .onHover { isHovered = $0 }
    }
}

final class ActionMenuItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(chosen), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func chosen() { run() }
}

extension NSMenu {
    /// Opens under the pointer. It runs outside the button's own event until it is
    /// closed, and the island stays open for as long, with the pointer over the menu.
    @MainActor
    func popUp(from model: NotchViewModel) {
        nonisolated(unsafe) let menu = self
        let location = NSEvent.mouseLocation
        RunLoop.main.perform {
            MainActor.assumeIsolated {
                model.isMenuOpen = true
                menu.popUp(positioning: nil, at: NSPoint(x: location.x - 20, y: location.y - 12), in: nil)
                model.isMenuOpen = false
            }
        }
    }
}
