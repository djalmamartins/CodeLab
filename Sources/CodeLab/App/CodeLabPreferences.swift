import Foundation
import CodeLabCore

enum CodeLabPreferences {
    enum Key {
        static let localDomainSuffix = "localDomainSuffix"
        static let databaseSuffix = "databaseSuffix"
        static let httpsByDefault = "httpsByDefault"
        static let gitByDefault = "gitByDefault"
        static let forceWWW = "forceWWW"
        static let projectsRootOverride = "projectsRootOverride"
        static let xamppRootOverride = "xamppRootOverride"
        static let defaultTemplate = "defaultTemplate"
        static let preferredEditor = "preferredEditor"
        static let setupCompleted = "setupCompleted"
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.localDomainSuffix: ".lab",
            Key.databaseSuffix: "_db",
            Key.httpsByDefault: true,
            Key.gitByDefault: true,
            Key.forceWWW: true,
            Key.projectsRootOverride: "",
            Key.xamppRootOverride: "",
            Key.defaultTemplate: ProjectTemplateKind.php.rawValue,
            Key.preferredEditor: "Visual Studio Code",
            Key.setupCompleted: false
        ])
    }

    static var setupCompleted: Bool {
        get { UserDefaults.standard.bool(forKey: Key.setupCompleted) }
        set { UserDefaults.standard.set(newValue, forKey: Key.setupCompleted) }
    }

    static var localDomainSuffix: String {
        normalizedSuffix(UserDefaults.standard.string(forKey: Key.localDomainSuffix) ?? ".lab", fallback: ".lab")
    }

    static var databaseSuffix: String {
        normalizedSuffix(UserDefaults.standard.string(forKey: Key.databaseSuffix) ?? "_db", fallback: "_db")
    }

    static var httpsByDefault: Bool {
        UserDefaults.standard.bool(forKey: Key.httpsByDefault)
    }

    static var gitByDefault: Bool {
        UserDefaults.standard.bool(forKey: Key.gitByDefault)
    }

    static var forceWWW: Bool {
        UserDefaults.standard.bool(forKey: Key.forceWWW)
    }

    static var projectsRootOverride: String? {
        cleanPath(UserDefaults.standard.string(forKey: Key.projectsRootOverride))
    }

    static var xamppRootOverride: String? {
        cleanPath(UserDefaults.standard.string(forKey: Key.xamppRootOverride))
    }

    static var defaultTemplate: ProjectTemplateKind {
        guard
            let raw = UserDefaults.standard.string(forKey: Key.defaultTemplate),
            let value = ProjectTemplateKind(rawValue: raw)
        else { return .php }
        return value
    }

    static var preferredEditor: String {
        UserDefaults.standard.string(forKey: Key.preferredEditor) ?? "Visual Studio Code"
    }

    static func projectDefaults(name: String, basePath: String) -> LocalProject {
        let normalized = ProjectName.normalized(name)
        let domainSuffix = localDomainSuffix
        let dbSuffix = databaseSuffix

        return LocalProject(
            name: normalized,
            domain: "\(normalized)\(domainSuffix)",
            rootPath: "\(basePath)/\(normalized)",
            documentRoot: "public",
            databaseName: "\(normalized)\(dbSuffix)",
            httpsEnabled: httpsByDefault,
            gitEnabled: gitByDefault,
            subdomains: []
        )
    }

    private static func normalizedSuffix(_ value: String, fallback: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        if fallback.hasPrefix(".") {
            return trimmed.hasPrefix(".") ? trimmed : ".\(trimmed)"
        }
        if fallback.hasPrefix("_") {
            return trimmed.hasPrefix("_") ? trimmed : "_\(trimmed)"
        }
        return trimmed
    }

    private static func cleanPath(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : NSString(string: trimmed).expandingTildeInPath
    }
}
