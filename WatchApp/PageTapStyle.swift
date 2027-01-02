import SwiftUI

/// 仅用于可翻页的内容。手指落下时不缩放，松手确认是轻点后才触发按钮。
struct PageTapStyle: PrimitiveButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        // 用屏幕坐标量位移，防止页面跟手移动抵消拖动。越过阈值再滑回来也不算点击。
        let activation = DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .exclusively(before: TapGesture())
            .onEnded { result in
                guard case .second = result, isEnabled else { return }
                configuration.trigger()
            }

        return configuration.label
            .contentShape(Rectangle())
            .simultaneousGesture(activation)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                if isEnabled { configuration.trigger() }
            }
    }
}
