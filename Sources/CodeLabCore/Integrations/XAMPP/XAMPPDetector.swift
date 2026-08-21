import Foundation

public enum XAMPPDetector {
    public static let knownRoots = [
        "/Applications/XAMPP/xamppfiles",
        "/Applications/XAMPP.app/Contents/Resources/xampp"
    ]

    public static func detectRoot() -> String? {
        knownRoots.first { FileManager.default.fileExists(atPath: $0) }
    }
}
