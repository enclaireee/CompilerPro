import AppKit
import ProofCore
import SwiftUI

struct NewProjectSheet: View {
    var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var mode: WorkspaceMode = .latex
    @State private var name = NewProjectSheet.availableName()
    @State private var location = NewProjectSheet.defaultLocation
    @State private var existingNames: Set<String> = []

    private static var defaultLocation: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory())
    }

    /// "Untitled", or the first free "Untitled 2", "Untitled 3"… so Create is never dead on arrival.
    private static func availableName(in directory: URL = defaultLocation) -> String {
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path))?.map { $0.lowercased() } ?? [])
        var candidate = "Untitled"
        var counter = 2
        while existing.contains(candidate.lowercased()) {
            candidate = "Untitled \(counter)"
            counter += 1
        }
        return candidate
    }

    private func reloadExistingNames() {
        let dir = location.path
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
        existingNames = Set(names.map { $0.lowercased() })
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var exists: Bool {
        !trimmedName.isEmpty && existingNames.contains(trimmedName.lowercased())
    }
    private var invalid: Bool { trimmedName.isEmpty || trimmedName.contains("/") || trimmedName.hasPrefix(".") }

    private var problem: String? {
        if trimmedName.isEmpty { return "Enter a name for the project" }
        if trimmedName.contains("/") || trimmedName.hasPrefix(".") { return "Names can't contain \"/\" or start with a period" }
        if exists { return "A folder with this name already exists" }
        return nil
    }

    private static let blurbs: [WorkspaceMode: (String, String)] = [
        .latex: ("LaTeX Document", "Articles, reports and papers. Builds a PDF."),
        .mermaid: ("Mermaid Diagram", "Flowcharts, sequences and more."),
        .markdown: ("Markdown Notes", "Notes and docs with math and diagrams."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Project").font(.title2.bold())

            HStack(alignment: .top, spacing: 12) {
                ForEach(WorkspaceMode.allCases) { m in
                    card(m)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Template")

            Form {
                TextField("Name", text: $name)
                LabeledContent("Location") {
                    HStack {
                        Text((location.path as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Choose…", action: chooseLocation)
                    }
                }
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.columns)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .glassButtonStyle()
                    .keyboardShortcut(.cancelAction)
                Button("Create Folder") {
                    appState.createProject(mode: mode, name: trimmedName, in: location)
                    dismiss()
                }
                .glassProminentButtonStyle()
                .tint(mode.brandTint)
                .keyboardShortcut(.defaultAction)
                .disabled(invalid || exists)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear { reloadExistingNames() }
        .onChange(of: location) { _, _ in reloadExistingNames() }
    }

    private func card(_ m: WorkspaceMode) -> some View {
        let selected = m == mode
        let text = Self.blurbs[m] ?? (m.displayName, m.subtitle)
        return Button { mode = m } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: m.symbolName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(m.brandGradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(.white.opacity(0.2), lineWidth: 0.5)
                        )
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(m.brandTint)
                    }
                }
                Text(text.0).font(.headline)
                Text(text.1).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .background(
                selected ? m.brandTint.opacity(0.08) : Color.primary.opacity(0.03),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(selected ? m.brandTint : Color.secondary.opacity(0.22), lineWidth: selected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text.0)
        .accessibilityHint(text.1)
        .accessibilityValue(selected ? "Selected" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func chooseLocation() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = location
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { location = url }
    }
}
