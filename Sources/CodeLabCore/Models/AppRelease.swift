import Foundation

public enum AppRelease {
    public static let version = "1.0.0"
    public static let build = "1000"
    public static let releaseChannel = "Release Candidate"
    public static let bundleIdentifier = "com.codelab.localdev"
    public static let minimumMacOS = "13.0"

    public static var displayVersion: String {
        "CodeLab \(version) (\(build)) — \(releaseChannel)"
    }
}
