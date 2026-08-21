import Foundation

public enum ProjectDiscovery {
    private static let ignoredProjectNames: Set<String> = [
        "dashboard", "img", "webalizer", "xampp", "licenses", "applications",
        "phpmyadmin", "phpmyadmin4", "cgi-bin", "icons", "manual"
    ]

    public static func discover(in basePath: String) -> [LocalProject] {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: basePath, isDirectory: &isDirectory), isDirectory.boolValue else { return [] }

        let keys: [URLResourceKey] = [.isDirectoryKey, .isHiddenKey]
        guard let urls = try? fm.contentsOfDirectory(
            at: URL(fileURLWithPath: basePath),
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isDirectory == true, values.isHidden != true else { return nil }

            let name = url.lastPathComponent
            guard ProjectName.isValid(name) else { return nil }
            guard !ignoredProjectNames.contains(name.lowercased()) else { return nil }

            var project = LocalProject.defaults(name: name, basePath: basePath)
            let metadataURL = url.appendingPathComponent(".codelab.json")

            if let data = try? Data(contentsOf: metadataURL),
               let meta = try? JSONDecoder().decode(CodeLabProjectMetadata.self, from: data) {
                project.domain = meta.domain
                project.databaseName = meta.database
                project.httpsEnabled = meta.https
                project.gitEnabled = meta.git
                project.subdomains = LocalProject.normalizedSubdomains(meta.subdomains ?? [])
                project.networkEnabled = meta.networkEnabled ?? false
                project.networkPort = meta.networkPort
                project.managementStatus = meta.managed ? .managed : .detected

                // Do not blindly trust an old DocumentRoot. If it has no index,
                // repair discovery using the actual project entry point.
                project.documentRoot = resolvedDocumentRoot(
                    projectRoot: url,
                    preferred: meta.documentRoot
                )
            } else {
                project.managementStatus = .detected
                project.documentRoot = resolvedDocumentRoot(projectRoot: url, preferred: nil)
            }

            project.faviconPath = findFavicon(projectRoot: url, documentRoot: project.documentRoot)
            return project
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func resolvedDocumentRoot(projectRoot: URL, preferred: String?) -> String {
        let fm = FileManager.default

        if let preferred {
            let preferredURL = preferred == "." ? projectRoot : projectRoot.appendingPathComponent(preferred)
            if containsIndex(preferredURL) { return preferred }
        }

        // Common public web roots, in preferred order.
        for candidate in ["public", "web", "www", "htdocs"] {
            let url = projectRoot.appendingPathComponent(candidate)
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDirectory),
               isDirectory.boolValue,
               containsIndex(url) {
                return candidate
            }
        }

        if containsIndex(projectRoot) { return "." }

        // If there is no index yet, preserve a real public directory if present;
        // otherwise serve the project root so Apache can report a useful error.
        var publicIsDirectory: ObjCBool = false
        let publicURL = projectRoot.appendingPathComponent("public")
        if fm.fileExists(atPath: publicURL.path, isDirectory: &publicIsDirectory),
           publicIsDirectory.boolValue {
            return "public"
        }
        return "."
    }

    private static func containsIndex(_ directory: URL) -> Bool {
        let fm = FileManager.default
        return ["index.php", "index.html", "index.htm"].contains {
            fm.fileExists(atPath: directory.appendingPathComponent($0).path)
        }
    }

    private static func findFavicon(projectRoot: URL, documentRoot: String) -> String? {
        let fm = FileManager.default
        let doc = documentRoot == "." ? projectRoot : projectRoot.appendingPathComponent(documentRoot)
        let candidates = [
            doc.appendingPathComponent("favicon.svg"),
            doc.appendingPathComponent("favicon.png"),
            doc.appendingPathComponent("favicon.ico"),
            doc.appendingPathComponent("apple-touch-icon.png"),
            projectRoot.appendingPathComponent("favicon.svg"),
            projectRoot.appendingPathComponent("favicon.png"),
            projectRoot.appendingPathComponent("favicon.ico"),
            projectRoot.appendingPathComponent("apple-touch-icon.png")
        ]
        return candidates.first(where: { fm.fileExists(atPath: $0.path) })?.path
    }
}
