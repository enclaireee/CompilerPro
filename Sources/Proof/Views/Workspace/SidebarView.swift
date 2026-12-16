import ProofCore
import SwiftUI

extension FileEntry {
    /// `OutlineGroup` needs optional children (nil = leaf).
    var outlineChildren: [FileEntry]? { isDirectory ? children : nil }
}

struct SidebarView: View {
    var viewModel: WorkspaceViewModel
    var appState: AppState
    @State private var filter = ""

    private var selection: Binding<String?> {
        Binding(
            get: { viewModel.currentFile },
            set: { path in
                guard let path, !viewModel.isDirectory(path) else { return }
                viewModel.openFile(path)
            }
        )
    }

    private var filteredFiles: [String] {
        FileService.fuzzyFilter(query: filter, files: viewModel.flatFiles, rootFolder: viewModel.folder)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.isScratchpad {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("Filter Files", text: $filter)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !filter.isEmpty {
                        Button { filter = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.primary.opacity(0.06), in: Capsule())
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)
            }

            Group {
                if viewModel.isScratchpad {
                    scratchpadSidebar
                } else if viewModel.treeEntries.isEmpty {
                    ContentUnavailableView {
                        Label("No Files", systemImage: "doc")
                    } description: {
                        Text("Create a file to get started.")
                    } actions: {
                        Button("New File…") { viewModel.createNewFile() }
                        Button("New Folder…") { viewModel.createNewFolder() }
                    }
                } else {
                    list
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !viewModel.isScratchpad {
                HStack(spacing: 6) {
                    Menu {
                        Button("New File…") { viewModel.createNewFile() }
                        Button("New Folder…") { viewModel.createNewFolder() }
                        Divider()
                        Button("Open Folder…") { appState.openPanel() }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 26, height: 24)
                            .contentShape(Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("New File or Folder")
                    .accessibilityLabel("New")

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
        }
    }

    private var scratchpadSidebar: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Scratchpad Mode", systemImage: "square.and.pencil")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(viewModel.mode.brandTint)
                    Text("Unsaved scratchpad. Press ⌘S anytime to save.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Button("Save…") { viewModel.save() }
                            .glassProminentButtonStyle()
                            .controlSize(.small)
                        Button("Open…") { appState.openPanel() }
                            .glassButtonStyle()
                            .controlSize(.small)
                    }
                }
                .padding(.vertical, 4)
            }

            if viewModel.mode != .mermaid {
                Section("Outline") {
                    if viewModel.outlineHeadings.isEmpty {
                        Text("No Headings")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.outlineHeadings) { heading in
                            outlineRow(heading)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    private var list: some View {
        let files = filteredFiles
        return List(selection: selection) {
            Section("Files") {
                if filter.trimmingCharacters(in: .whitespaces).isEmpty {
                    OutlineGroup(viewModel.treeEntries, children: \.outlineChildren) { entry in
                        row(for: entry)
                    }
                } else if files.isEmpty {
                    Text("No files match “\(filter)”")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(files, id: \.self) { path in
                        Label((path as NSString).lastPathComponent, systemImage: Self.icon(forPath: path))
                            .lineLimit(1)
                            .help(viewModel.relativePath(path))
                            .tag(path)
                    }
                }
            }

            if viewModel.mode != .mermaid {
                Section("Outline") {
                    if viewModel.outlineHeadings.isEmpty {
                        Text("No Headings")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.outlineHeadings) { heading in
                            outlineRow(heading)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .contextMenu(forSelectionType: String.self) { paths in
            contextMenu(for: paths)
        } primaryAction: { paths in
            if let path = paths.first, !viewModel.isDirectory(path) { viewModel.openFile(path) }
        }
    }

    private func row(for entry: FileEntry) -> some View {
        Label(entry.name, systemImage: entry.isDirectory ? "folder" : Self.icon(forPath: entry.path))
            .lineLimit(1)
            .tag(entry.path)
    }

    private func outlineRow(_ heading: OutlineHeading) -> some View {
        let isActive = viewModel.activeOutlineLine == heading.line
        return Button {
            viewModel.revealLineInEditor(heading.line)
        } label: {
            Text(heading.title)
                .fontWeight(isActive ? .semibold : .regular)
                .foregroundStyle(isActive ? Color.primary : Color.secondary)
                .lineLimit(1)
                .padding(.leading, CGFloat(heading.depth) * 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            isActive
                ? RoundedRectangle(cornerRadius: 6, style: .continuous).fill(viewModel.mode.brandTint.opacity(0.16))
                : nil
        )
        .help("Go to line \(heading.line)")
        .accessibilityLabel("\(heading.title), line \(heading.line)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    @ViewBuilder
    private func contextMenu(for paths: Set<String>) -> some View {
        if let path = paths.first {
            if viewModel.isDirectory(path) {
                Button("New File…") { viewModel.createNewFile(in: path) }
                Button("New Folder…") { viewModel.createNewFolder(in: path) }
                Divider()
                Button("Rename…") { viewModel.requestRename(path) }
                Button("Show in Finder") { viewModel.revealInFinder(path) }
                Divider()
                Button("Move to Trash…", role: .destructive) { viewModel.requestTrash(path) }
            } else {
                Button("Open") { viewModel.openFile(path) }
                if viewModel.mode == .latex, ["tex", "ltx"].contains((path as NSString).pathExtension.lowercased()) {
                    Button("Set as Main File") { viewModel.setAsMainFile(path) }
                }
                Button("Rename…") { viewModel.requestRename(path) }
                Button("Duplicate") { viewModel.duplicateFile(path) }
                Button("Show in Finder") { viewModel.revealInFinder(path) }
                Divider()
                Button("Move to Trash…", role: .destructive) { viewModel.requestTrash(path) }
            }
        } else {
            Button("New File…") { viewModel.createNewFile() }
            Button("New Folder…") { viewModel.createNewFolder() }
        }
    }

    static func icon(forPath path: String) -> String {
        switch (path as NSString).pathExtension.lowercased() {
        case "tex", "ltx": return "doc.text"
        case "bib": return "books.vertical"
        case "sty", "cls": return "gearshape"
        case "mmd", "mermaid": return "point.3.connected.trianglepath.dotted"
        case "md", "markdown": return "doc.richtext"
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "tif", "tiff", "svg": return "photo"
        case "pdf": return "doc.richtext"
        case "json": return "curlybraces"
        case "csv", "tsv", "xls", "xlsx": return "tablecells"
        case "yml", "yaml", "toml": return "list.bullet.indent"
        case "sh", "py", "lua", "js", "css", "html": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }
}
