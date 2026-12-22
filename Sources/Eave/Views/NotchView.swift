import SwiftUI

/// Root view: the black island pinned to the top edge of the panel.
struct NotchView: View {
    @ObservedObject var model: NotchViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = model.shapeSize
        let shape = NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)

        ZStack(alignment: .top) {
            content
                .frame(width: size.width, height: size.height + model.swipeHint.height, alignment: .top)
                .background(Color.black)
                .clipShape(shape)
                .compositingGroup()
                .shadow(color: .black.opacity(model.isExpanded ? 0.45 : 0), radius: 14, y: 6)
                // Reduce Motion: a new size is a new view, so it fades in instead of morphing.
                .id(reduceMotion ? "\(model.isExpanded) \(size)" : "")
                .transition(.opacity)
                .offset(x: model.swipeHint.width)
        }
        .retract(model.isHiddenForFullScreen, distance: size.height + 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .animation(model.isExpanded ? .notchOpen : .notchClose, value: model.isExpanded)
        .animation(.notchActivity, value: model.compactActivity?.id)
    }

    @ViewBuilder
    private var content: some View {
        if model.isExpanded {
            ExpandedView(model: model)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
        } else if let activity = model.compactActivity {
            CompactView(model: model, activity: activity)
                .transition(.opacity)
        }
    }
}
