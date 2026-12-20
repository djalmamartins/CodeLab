import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Ícone (favicon) do site de um projeto, para mostrar no lugar do globo: no app e no CodeLab Connect.
public enum Favicon {
    public static let maxPageBytes = 512 * 1024
    public static let maxIconBytes = 256 * 1024

    /// Os <link rel="icon"> da página, o melhor primeiro: SVG, apple-touch-icon, depois o maior tamanho.
    public static func iconLinks(html: String, page: URL) -> [URL] {
        var found: [(url: URL, score: Int, order: Int)] = []
        for tag in matches(of: #"<link\b[^>]*>"#, in: html) {
            var attrs: [String: String] = [:]
            for groups in captureGroups(of: #"([A-Za-z-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#, in: tag) {
                let value = groups.dropFirst().first { !$0.isEmpty } ?? ""
                attrs[groups[0].lowercased()] = value.trimmingCharacters(in: .whitespaces)
            }
            let rel = " " + (attrs["rel"] ?? "").lowercased() + " "
            guard rel.contains(" icon ") || rel.contains("apple-touch-icon"),
                  let href = attrs["href"], !href.isEmpty,
                  let url = URL(string: unescape(href), relativeTo: page)?.absoluteURL else { continue }
            let path = url.path.lowercased()
            let type = (attrs["type"] ?? "").lowercased()
            var score = path.hasSuffix(".png") ? 32 : 10
            if type.contains("svg") || path.hasSuffix(".svg") {
                score = 1000
            } else if rel.contains("apple-touch-icon") {
                score = 180
            } else if let size = largestSize(attrs["sizes"]), size > 0 {
                score = size
            }
            found.append((url, score, found.count))
        }
        return found.sorted { ($0.score, -$0.order) > ($1.score, -$1.order) }.map(\.url)
    }

    /// Confere pelo conteúdo que é mesmo uma imagem (página de erro com 200 não vale).
    public static func isImage(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(16))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return true }          // PNG
        if bytes.starts(with: [0, 0, 1, 0]) { return true }                       // ICO
        if bytes.starts(with: [0x47, 0x49, 0x46, 0x38]) { return true }          // GIF
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return true }                // JPEG
        if bytes.count >= 12, bytes[0...3] == [0x52, 0x49, 0x46, 0x46], bytes[8...11] == [0x57, 0x45, 0x42, 0x50] { return true }
        let head = String(decoding: data.prefix(512), as: UTF8.self).lowercased()
        return head.contains("<svg") && !head.contains("<html")
    }

    /// Ícone guardado na pasta pública do projeto (favicon.svg/png/ico), para quando o site não responde.
    public static func fromFolder(_ project: Project) -> Data? {
        for name in ["favicon.svg", "favicon.png", "apple-touch-icon.png", "favicon.ico"] {
            let url = URL(fileURLWithPath: project.documentRootPath).appendingPathComponent(name)
            if let data = try? Data(contentsOf: url), data.count <= maxIconBytes, isImage(data) { return data }
        }
        return nil
    }

    /// Busca pelo site (página → link rel=icon → /favicon.ico); sem resposta, olha a pasta pública.
    public static func load(for project: Project, site: URL, session: URLSession = .shared) async -> Data? {
        let root = URL(string: "/", relativeTo: site)?.absoluteURL ?? site
        var candidates: [URL] = []
        if let (page, final) = await download(root, limit: maxPageBytes, session: session) {
            candidates = iconLinks(html: String(decoding: page, as: UTF8.self), page: final)
        }
        if let ico = URL(string: "/favicon.ico", relativeTo: root)?.absoluteURL { candidates.append(ico) }
        for url in candidates where url.host?.hasSuffix(".lab") == true {
            if let (data, _) = await download(url, limit: maxIconBytes, session: session), isImage(data) { return data }
        }
        return fromFolder(project)
    }

    static func download(_ url: URL, limit: Int, session: URLSession) async -> (Data, URL)? {
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("CodeLab", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              data.count <= limit || limit == maxPageBytes else { return nil }
        return (data.prefix(limit), http.url ?? url)
    }

    static func largestSize(_ sizes: String?) -> Int? {
        guard let sizes else { return nil }
        var best = 0
        for item in sizes.lowercased().split(separator: " ") {
            if item == "any" { return 512 }
            if let width = item.split(separator: "x").first.flatMap({ Int($0) }) { best = max(best, width) }
        }
        return best
    }

    static func unescape(_ value: String) -> String {
        value.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#38;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
    }

    static func matches(of pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    static func captureGroups(of pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            (1..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
        }
    }
}

extension TestLogin {
    /// Senha de teste fácil de digitar: sem 0/O nem 1/l/I.
    public static func generatePassword(length: Int = 10) -> String {
        let letters = Array("abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in letters.randomElement(using: &generator)! })
    }
}
