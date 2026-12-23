import Foundation

/// The names everything else derives from. Changing the product name or its identifiers starts here.
public enum AppIdentity {
    public static let productName = "Right Here"
    /// The released version: `rh --version`, the MCP server, the app. `project.yml` (MARKETING_VERSION) and the top entry of CHANGELOG.md say the
    /// same; `script/verify_version.py` checks it.
    public static let version = "1.5.0"
    public static let cliName = "rh"
    public static let configDirectoryName = "right-here"

    public static let bundleIDPrefix = "com.boyugou.righthere"
    public static let hostBundleID = bundleIDPrefix
    public static let extensionBundleID = bundleIDPrefix + ".FinderExtension"

    public static let extensionBundleName = "FinderExtension.appex"
    /// The action panel, an app of its own in the app's `Contents/Helpers`.
    public static let panelBundleID = bundleIDPrefix + ".Panel"
    public static let panelBundleName = "RightHerePanel.app"
    /// What the Services menu calls it (`NSMenuItem` in project.yml).
    public static let panelServiceTitle = "Right Here…"
    /// The key of the panel's service as a person reads it (`NSKeyEquivalent` in project.yml: a capital letter is the key with Shift).
    public static let panelKey = "⇧⌘L"
    /// The script the Finder extension runs outside its sandbox; it hands over to `rh run`.
    public static let runnerScriptName = "rh-run"

    /// The guide on the website, in a language of the app (`docs.html?lang=de`).
    public static func guideURL(language: String, section: String? = nil) -> URL {
        var parts = URLComponents(string: "https://boyugou.github.io/right-here/docs.html")
        parts?.queryItems = [URLQueryItem(name: "lang", value: language)]
        parts?.fragment = section
        return parts?.url ?? URL(fileURLWithPath: "/")
    }
}
