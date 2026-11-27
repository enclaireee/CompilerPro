import CoreGraphics
import Foundation

public enum PDFZoomMode: String, CaseIterable, Sendable {
    case fitWidth, fitPage, actualSize, custom
}

public enum PDFZoomCommand: Equatable, Sendable {
    case zoomIn, zoomOut, fitWidth, fitPage, actualSize
    /// Absolute scale (1.0 = 100%).
    case set(CGFloat)
}

public enum PDFZoomSteps {
    public static let nice: [CGFloat] = [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5, 8]

    /// Next nice value above/below `scale`; falls back to x1.25 outside the table.
    public static func step(from scale: CGFloat, zoomIn: Bool) -> CGFloat {
        if zoomIn {
            return nice.first { $0 > scale * 1.02 } ?? scale * 1.25
        }
        return nice.last { $0 < scale / 1.02 } ?? scale / 1.25
    }
}

public enum NameValidationError: LocalizedError, Equatable, Sendable {
    case empty
    case invalidCharacters(isFolder: Bool)
    case disallowedExtension(mode: WorkspaceMode, allowed: [String])

    public var errorDescription: String? {
        switch self {
        case .empty:
            return nil
        case .invalidCharacters(let isFolder):
            return "\(isFolder ? "Folder" : "File") names can't contain “/” or “:”."
        case .disallowedExtension(let mode, let allowed):
            return "A \(mode.displayName) project can only create \(allowed.map { ".\($0)" }.joined(separator: ", ")) files."
        }
    }
}

/// Validates file and folder names for New File, New Folder, and Rename.
public enum FileNameValidator {
    public static func validateFolderName(_ raw: String) -> Result<String, NameValidationError> {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.empty) }
        guard !name.contains("/"), !name.contains(":"), name != ".", name != ".." else {
            return .failure(.invalidCharacters(isFolder: true))
        }
        return .success(name)
    }

    /// Validates a newly created file name. Appends the mode's default extension when omitted.
    public static func validateNewFileName(_ raw: String, mode: WorkspaceMode) -> Result<String, NameValidationError> {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.empty) }
        guard !name.contains("/"), !name.contains(":"), name != ".", name != ".." else {
            return .failure(.invalidCharacters(isFolder: false))
        }
        let ext = (name as NSString).pathExtension.lowercased()
        if ext.isEmpty {
            name += "." + (mode.extensions.first ?? "txt")
        } else if !mode.extensions.contains(ext) {
            return .failure(.disallowedExtension(mode: mode, allowed: mode.extensions))
        }
        return .success(name)
    }

    /// Validates a rename target. Supports renaming project documents, browsable support
    /// files (images, data, bibliography styles, scripts), and folders.
    public static func validateRename(
        _ raw: String,
        originalPath: String,
        isDirectory: Bool,
        mode: WorkspaceMode
    ) -> Result<String, NameValidationError> {
        if isDirectory {
            return validateFolderName(raw)
        }
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .failure(.empty) }
        guard !name.contains("/"), !name.contains(":"), name != ".", name != ".." else {
            return .failure(.invalidCharacters(isFolder: false))
        }
        let originalExt = (originalPath as NSString).pathExtension.lowercased()
        let newExt = (name as NSString).pathExtension.lowercased()
        if newExt.isEmpty {
            let fallback = originalExt.isEmpty ? (mode.extensions.first ?? "txt") : originalExt
            name += "." + fallback
        } else {
            let allowed = Set(mode.browsableExtensions.map { $0.lowercased() })
            if !allowed.contains(newExt) && newExt != originalExt {
                return .failure(.disallowedExtension(mode: mode, allowed: mode.extensions))
            }
        }
        return .success(name)
    }
}
