import SaneUI

/// Pro features for SaneClick's freemium model.
/// App Store: free-forever basics (ActionCatalog.isAvailableInBasic), Pro unlocks all.
/// Direct: 14-day trial of everything, then buy once (no free tier after expiry).
/// Pro tier: all script categories, custom editor, and import/export.
enum ProFeature: String, ProFeatureDescribing, CaseIterable {
    case codingScripts = "Coding Scripts"
    case imageScripts = "Images & Media Scripts"
    case advancedScripts = "Advanced Scripts"
    case organizationScripts = "Files & Folders Scripts"
    case scriptEditor = "Custom Script Editor"
    case importExport = "Import / Export Scripts"

    var id: String { rawValue }
    var featureName: String { rawValue }

    var featureDescription: String {
        switch self {
        case .codingScripts: "\(ScriptLibrary.availableScripts(for: .developer).count) developer tools for working with source files in Finder."
        case .imageScripts: "\(ScriptLibrary.availableScripts(for: .designer).count) actions to resize images, convert HEIC photos to JPEG and extract text."
        case .advancedScripts: "\(ScriptLibrary.availableScripts(for: .powerUser).count) actions including SHA256 and MD5 checksums to compare files."
        case .organizationScripts: "\(ScriptLibrary.availableScripts(for: .organization).count) actions to number a batch of files, sort by date or group by file type."
        case .scriptEditor: "Create your own custom Finder scripts"
        case .importExport: "Share and back up your script collection"
        }
    }

    var featureIcon: String {
        switch self {
        case .codingScripts: "chevron.left.forwardslash.chevron.right"
        case .imageScripts: "photo.on.rectangle.angled"
        case .advancedScripts: "wrench.and.screwdriver.fill"
        case .organizationScripts: "folder.fill"
        case .scriptEditor: "square.and.pencil"
        case .importExport: "square.and.arrow.up.on.square"
        }
    }
}
