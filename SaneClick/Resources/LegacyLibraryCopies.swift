import CryptoKit
import Foundation

/// Fingerprints of every text a built-in action has shipped with, up to and including 1.3.8,
/// plus texts replaced since.
///
/// Customers keep a saved copy of each built-in action they turn on. When we fix an
/// action's text, its saved copies must still be recognised so they get the fix too.
/// The whole text has to match: a customer's own action that only resembles a built-in
/// one is theirs and is never touched.
///
/// When you change a built-in action's `content`, add the fingerprint of the text you
/// replace: the first 16 hex digits of its SHA-256.
enum LegacyLibraryCopies {
    /// Built-in actions that were renamed: current name to earlier names.
    static let formerNames: [String: [String]] = [
        "Delete Immediately": ["Secure Delete"]
    ]

    static func matches(_ script: Script, _ libraryScript: ScriptLibrary.LibraryScript) -> Bool {
        let names = [libraryScript.name] + (formerNames[libraryScript.name] ?? [])
        guard script.type == libraryScript.type, names.contains(script.name),
              let known = fingerprints[script.name]
        else { return false }
        return known.contains(fingerprint(of: script.content))
    }

    static func fingerprint(of content: String) -> String {
        String(SHA256.hash(data: Data(content.utf8)).map { String(format: "%02x", $0) }.joined().prefix(16))
    }

    static let fingerprints: [String: Set<String>] = [
        "Base64 Encode": ["507b1c890b62644c", "e3d6fd5082da3ba4"],
        "Combine Images into PDF": ["956f81c05f04441f"],
        "Compress to ZIP": ["067875aa3233c9bc", "25c21458e5dea46f", "32a2801109357a8d", "e1b02c680dface14"],
        "Convert to JPEG": ["44e4752877042959", "49cdeafeb5db09ca", "644cc8f618792791"],
        "Convert to PNG": ["b8c438f4e0e25364", "c9fcbe43551bafea", "d34a83b8258b83c4"],
        "Copy Filename": ["becaa05a8f769455"],
        "Copy Filename without Extension": ["e92a1c7ceac4d643"],
        "Copy Parent Folder Path": ["2c7b1cb0134c8c51"],
        "Copy Path": ["529fe08b44289a36", "c13266722627a76d"],
        "Copy Text from Image": ["005bc0f117fbc75f"],
        "Copy as File URL": ["58792383b5dfabb1"],
        "Copy as Markdown Link": ["fc20587cbf26dab8"],
        "Count Lines of Code": ["a987c64234c648ad"],
        "Create .gitignore": ["e2a5781591ceb4b2", "f06c203ea649da5b"],
        "Create @2x Copy": ["416fb7604ffe01ca", "7bacc2b7ae764640", "9fda3e09ad8a2d07"],
        "Create Folder from Selection": ["50cb10fc06f86bd7", "da290684c5c7ceae"],
        "Create SHA256 File": ["eaaac14f96b8d507"],
        "Create TAR.GZ": ["058244008fb4a5c8", "0a13449ad8e9d10b", "5ef9cfb70bbda866", "bc437e2fab91a880"],
        "Create Thumbnail (256px)": ["3bea0b342abbca0a", "5e3496089414eb84", "9ee9d22790590872"],
        "Delete .DS_Store Files": ["54a19a639d95e6b9", "b73b4cee3482a8ba"],
        "Duplicate with Timestamp": ["9e0f8e8573b67c9c"],
        "Extract TAR.GZ Here": ["18ebd24cff014d76", "c63bef50e7dd6cda"],
        "Extract ZIP Here": ["69b4d5c4b0f9f52c", "a46991c0f67cbce7"],
        "Flatten Folder": ["1d2231536d802c8d", "5efae15b2c2190cb"],
        "Force Close Apps Using File": ["3537516bd45baafc", "488afb49b50a9f52"],
        "Format JSON": ["30715427990080d5", "951b6d1a6c72cb4b"],
        "Generate UUID": ["f8c0e98a60476244"],
        "Get File Info": ["1a1f4551a923df34"],
        "Get Image Dimensions": ["172cdc8a90c3c6af", "5c8b6ea64159a089"],
        "Git Init": ["3e5fcbfbcccab776", "57114c928b6593f3"],
        "HEIC to JPEG": ["2e9d8e1889249251", "636bbc0e7dfaafda", "ecdf4cd3eeca1c33"],
        "Lock File": ["6ba3dfbfa0c9fb7e", "c50b4ae57d8b38c8", "f3845a9e57943572"],
        "Lowercase Filenames": ["433fcabe1d999b77", "71904d0b81e93a84"],
        "MD5 Hash": ["c3fce58063e7ad5f"],
        "Make Executable": ["2049ce5d1b8f871b", "cf8bcb1b233c3dde", "f625bc5a132c290e"],
        "Minify JSON": ["4db23207e4700bb8", "bdd17a804e67b385", "f5b1b5d55ccfb41f"],
        "Move to Folder...": ["870a6a9598a709d9"],
        "New Text File": ["ff9debf82302a2dc"],
        "Open in Cursor": ["b8125c99c312c0be"],
        "Open in Terminal": ["4f8f3d0a35afc167", "f38ffe4cfb78f806"],
        "Open in VS Code": ["e7a14dd833fc6ddf"],
        "Open in Xcode": ["acd5ba3f1199641a"],
        "Organize by Date": ["3850c1ae5cb10381", "71c0d9d6a279c6cc"],
        "Organize by Extension": ["c2f235803838270e", "c6c7f12439af3d18"],
        "PDF to Images": ["bd9fa10f7f25a550"],
        "Remove Empty Folders": ["afd4932722a7ca50"],
        "Remove Photo Info": ["774d5b3cc12055c6", "a00f12ab7c3d2d63", "befe804cdb1dee9e"],
        "Rename with Sequence": ["4d91981b99fbb3d6", "833f539b49a90f58"],
        "Replace Spaces with Underscores": ["25a1456f0af98622", "b08e711a92a2ebf6"],
        "Resize 50%": ["26fb49c11cdc51bb", "a249bdf92286f8a9", "a7a38b8fca9ff7c9"],
        "Resize to 1920px": ["4720102381aeee52", "c896728931c1aa49", "ee07ce9c00806283"],
        "Reveal in Finder": ["7c87f1abebb19238"],
        "Rotate 90° Clockwise": ["37539e00610bcb15", "b0a74704002453da", "c79c5a0e1e7e2057"],
        "Run npm install": ["bf50c896d063ba48", "cfea5d001be6158a"],
        "SHA256 Hash": ["594954fa7904db37"],
        "Save Text from Image": ["b7e2e30568dd4d75"],
        "Secure Delete": ["5af951ace5353bb9", "859a6005d92df224"],
        "Show Hidden Files": ["e2302f150c48fc67"],
        "Split PDF into Pages": ["604a337b3f956e5e"],
        "Start Python Server": ["206daf53730ef4ce", "34a7cd9a2179dc50", "72e3b8aa5ec0d016"],
        "Unlock File": ["39181864fca82da3", "cb4b4022ae0d7641", "f53c62a8186ca955"],
        "View Raw Data": ["b6511403aa02b2ef"]
    ]
}
