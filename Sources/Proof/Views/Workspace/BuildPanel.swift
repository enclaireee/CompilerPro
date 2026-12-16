import AppKit
import SwiftUI

/// Floating Liquid Glass build & diagnostics drawer hovering above the bottom status pill.
struct BuildPanel: View {
    var viewModel: WorkspaceViewModel
    @State private var height: CGFloat = 220
    @State private var dragStartHeight: CGFloat?
    @State private var isHoveringHandle = false
    @State private var isCursorPushed = false

    var body: some View {
        VStack(spacing: 0) {
            dragHandle
            ProblemsInspector(viewModel: viewModel, onClose: {
                viewModel.isProblemsVisible = false
            })
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: LiquidGlass.panelRadius, style: .continuous))
        .liquidGlassPanel(cornerRadius: LiquidGlass.panelRadius, shadowRadius: 18)
        .accessibilityElement(children: .contain)
        .onDisappear { updateResizeCursor(active: false) }
    }

    private func updateResizeCursor(active: Bool) {
        if active && !isCursorPushed {
            NSCursor.resizeUpDown.push()
            isCursorPushed = true
        } else if !active && isCursorPushed {
            NSCursor.pop()
            isCursorPushed = false
        }
    }

    private var dragHandle: some View {
        ZStack {
            Color.clear
                .frame(height: 11)
                .contentShape(Rectangle())
            Capsule()
                .fill(.tertiary)
                .frame(width: 38, height: 3.5)
                .allowsHitTesting(false)
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let start = dragStartHeight ?? height
                    if dragStartHeight == nil {
                        dragStartHeight = start
                        updateResizeCursor(active: true)
                    }
                    height = min(560, max(130, start - value.translation.height))
                }
                .onEnded { _ in
                    dragStartHeight = nil
                    updateResizeCursor(active: isHoveringHandle)
                }
        )
        .onHover { inside in
            isHoveringHandle = inside
            updateResizeCursor(active: inside || dragStartHeight != nil)
        }
        .accessibilityLabel("Resize build panel")
        .help("Drag to resize")
    }
}
