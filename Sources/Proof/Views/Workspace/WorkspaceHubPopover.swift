import AppKit
import ProofCore
import SwiftUI

/// Lightweight Liquid Glass popover replacing the blocking Welcome window.
/// Gives one-click access to new scratchpads, opening files/folders, recents, and TeX status.
struct WorkspaceHubPopover: View {
    var viewModel: WorkspaceViewModel
    var appState: AppState
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(Brand.name)
                        .font(.headline)
                    Text(viewModel.isScratchpad ? "Scratchpad · \(viewModel.mode.shortLabel)" : viewModel.windowTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text("v\(AppVersion.current)")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(.quaternary.opacity(0.6), in: Capsule())
            }

            // Primary Actions
            VStack(spacing: 4) {
                if viewModel.isScratchpad {
                    HubActionRow(
                        title: "Save Scratchpad…",
                        symbol: "square.and.arrow.down",
                        shortcut: "⌘S",
                        tint: viewModel.mode.brandTint
                    ) {
                        dismiss()
                        DispatchQueue.main.async { viewModel.save() }
                    }
                }

                HubActionRow(
                    title: "New Scratchpad",
                    symbol: "square.and.pencil",
                    shortcut: "⌘N"
                ) {
                    dismiss()
                    appState.newScratchpad()
                }

                HubActionRow(
                    title: "Open File or Folder…",
                    symbol: "folder",
                    shortcut: "⌘O"
                ) {
                    dismiss()
                    DispatchQueue.main.async { appState.openPanel() }
                }

                HubActionRow(
                    title: "New Project Folder…",
                    symbol: "folder.badge.plus",
                    shortcut: "⇧⌥⌘N"
                ) {
                    dismiss()
                    appState.newProject()
                }
            }

            Divider()

            // Recents
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Recent")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !appState.recents.isEmpty {
                        Button("Clear") {
                            appState.clearRecents()
                        }
                        .buttonStyle(.plain)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }

                if appState.recents.isEmpty {
                    Text("Files and folders you open will appear here.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(appState.recents) { recent in
                                HubRecentRow(recent: recent) {
                                    dismiss()
                                    appState.openRecent(recent)
                                }
                                .contextMenu {
                                    Button("Open") {
                                        dismiss()
                                        appState.openRecent(recent)
                                    }
                                    Button("Show in Finder") {
                                        let target = recent.file ?? recent.folder
                                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: target)])
                                    }
                                    Divider()
                                    Button("Remove from Recents") {
                                        appState.removeRecent(recent)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }

            Divider()

            // Compact TeX status footer
            HStack(spacing: 6) {
                Circle()
                    .fill(appState.texFound ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(appState.texFound ? "LaTeX ready" : "MacTeX not installed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !appState.texFound, let url = URL(string: "https://www.tug.org/mactex/") {
                    Link("Get MacTeX", destination: url)
                        .font(.caption.weight(.medium))
                }
            }
        }
        .padding(16)
        .frame(width: 340)
    }
}

private struct HubActionRow: View {
    let title: String
    let symbol: String
    let shortcut: String
    var tint: Color = .primary
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 20)
                Text(title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(shortcut)
                    .font(.caption2.monospaced().weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovering ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
    }
}

private struct HubRecentRow: View {
    let recent: RecentProject
    let action: () -> Void
    @State private var isHovering = false

    private var title: String {
        if let file = recent.file, !file.isEmpty {
            return (file as NSString).lastPathComponent
        }
        return (recent.folder as NSString).lastPathComponent
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: recent.mode.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(recent.mode.brandGradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(recent.abbreviatedFolder)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                Text(Date(timeIntervalSince1970: recent.timestamp), format: .relative(presentation: .named))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovering ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .help(recent.abbreviatedFolder)
    }
}
