import AppKit
import SwiftUI

/// Bottom build panel, the way Xcode and TeX editors put problems and logs: under
/// the document, attached to the status bar, resizable from its top edge.
struct BuildPanel: View {
    var viewModel: WorkspaceViewModel
    @State private var height: CGFloat = 210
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
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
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
                .frame(height: 9)
                .contentShape(Rectangle())
            Capsule()
                .fill(.tertiary)
                .frame(width: 34, height: 3)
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
                    height = min(560, max(120, start - value.translation.height))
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
