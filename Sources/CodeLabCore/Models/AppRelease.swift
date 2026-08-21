import Foundation

public enum AppRelease {
    public static let version = "0.9.20"
    public static let build = "920"
    public static let bundleIdentifier = "com.codelab.localdev"
    public static let minimumMacOS = "13.0"

    public static var displayVersion: String {
        "CodeLab \(version) (\(build))"
    }
}
