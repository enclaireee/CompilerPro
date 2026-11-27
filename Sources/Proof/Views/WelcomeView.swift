import AppKit
import ProofCore
import SwiftUI

/// Xcode-style welcome: Proof hero and actions on the left, recent projects on the right.
public struct WelcomeView: View {
    var appState: AppState
    @State private var selection: RecentProject.ID?
    @Environment(\.colorScheme) private var colorScheme

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        HStack(spacing: 0) {
            hero
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            recents
                .frame(width: 340)
                .frame(maxHeight: .infinity)
                .background(.background.secondary)
        }
        .ignoresSafeArea(edges: .top)
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 120, height: 120)
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.14),
                    radius: 16,
                    y: 8
                )
                .accessibilityHidden(true)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Brand.name)
                    .font(.system(size: 36, weight: .semibold, design: .default))
                    .tracking(-1.0)
                Text("v\(AppVersion.current)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                    .offset(y: -4)
            }
            .padding(.top, 12)

            Text(Brand.tagline)
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary.opacity(0.78))
                .padding(.top, 3)

            Text(Brand.subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 3)

            VStack(spacing: 6) {
                ActionRow(
                    title: "Create New Project…",
                    subtitle: "Start from a LaTeX, Mermaid or Markdown template",
                    symbol: "plus.square",
                    shortcut: "⌘N"
                ) { appState.showNewProjectSheet = true }
                    .keyboardShortcut(.defaultAction)

                ActionRow(
                    title: "Open Existing…",
                    subtitle: "A project folder, or a .tex, .mmd or .md file",
                    symbol: "folder",
                    shortcut: "⌘O"
                ) { appState.openPanel() }
            }
            .frame(maxWidth: 400)
            .padding(.top, 26)

            Spacer(minLength: 20)

            TexStatusRow(appState: appState)
                .frame(maxWidth: 400, alignment: .leading)
                .padding(.bottom, 22)
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Recents

    @ViewBuilder private var recents: some View {
        if appState.recents.isEmpty {
            ContentUnavailableView(
                "No Recent Projects",
                systemImage: "clock",
                description: Text("Projects you open will appear here.")
            )
        } else {
            List(appState.recents, selection: $selection) { recent in
                RecentRow(recent: recent)
                    .listRowSeparator(.hidden)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top, spacing: 0) {
                Text("Recent Projects")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .padding(.bottom, 4)
            }
            .contextMenu(forSelectionType: RecentProject.ID.self) { ids in
                if let recent = recent(for: ids) {
                    Button("Open") { appState.openRecent(recent) }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: recent.folder)])
                    }
                    Divider()
                    Button("Remove from Recents") { appState.removeRecent(recent) }
                }
            } primaryAction: { ids in
                if let recent = recent(for: ids) { appState.openRecent(recent) }
            }
        }
    }

    private func recent(for ids: Set<RecentProject.ID>) -> RecentProject? {
        guard let id = ids.first else { return nil }
        return appState.recents.first { $0.id == id }
    }
}

// MARK: - Rows

private struct ActionRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    let shortcut: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 34, height: 34)
                    .background(
                        Color.primary.opacity(hovering ? 0.11 : 0.06),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(shortcut)
                    .font(.caption.monospaced().weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.quaternary.opacity(0.7), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.primary.opacity(hovering ? 0.065 : 0.02))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.primary.opacity(hovering ? 0.12 : 0.05), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

private struct RecentRow: View {
    let recent: RecentProject

    private var folderName: String { (recent.folder as NSString).lastPathComponent }
    private var detail: String {
        if let file = recent.file, !file.isEmpty {
            return (file as NSString).lastPathComponent
        }
        return recent.abbreviatedFolder
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: recent.mode.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(recent.mode.brandGradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                )
                .accessibilityLabel(recent.mode.displayName)
            VStack(alignment: .leading, spacing: 1) {
                Text(folderName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(detail)
                    .font(.caption)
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
        .padding(.vertical, 4)
        .help(recent.abbreviatedFolder)
    }
}
