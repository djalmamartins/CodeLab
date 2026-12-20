import Foundation

/// Separa uma mensagem de erro em título curto, explicação e saída técnica (Docker, Apache…),
/// para o aviso do app ficar legível mesmo quando o comando devolve dezenas de linhas.
public struct MessageParts: Equatable, Sendable {
    public let title: String
    public let summary: String?
    public let details: String?

    public init(title: String, summary: String?, details: String?) {
        self.title = title
        self.summary = summary
        self.details = details
    }

    public init(_ message: String) {
        var human: [String] = []
        var technical: [String] = []
        for raw in message.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if technical.isEmpty, human.last?.isEmpty == false { human.append("") }
                continue
            }
            // Depois que a saída técnica começa, o resto é dela.
            if !technical.isEmpty {
                technical.append(raw)
                continue
            }
            // "Não deu para X: <erro do docker>" → a frase fica, o erro vai para os detalhes.
            if let colon = line.range(of: ": "),
               !Self.looksTechnical(String(line[..<colon.lowerBound])),
               Self.looksTechnical(String(line[colon.upperBound...])) {
                human.append(String(line[..<colon.lowerBound]) + ".")
                technical.append(String(line[colon.upperBound...]))
                continue
            }
            if Self.looksTechnical(line) {
                technical.append(raw)
                continue
            }
            human.append(line)
        }
        while human.last?.isEmpty == true { human.removeLast() }

        let details = technical.isEmpty ? nil : technical.joined(separator: "\n")
        guard !human.isEmpty else {
            let key = technical.map { $0.trimmingCharacters(in: .whitespaces) }
                .last { $0.localizedCaseInsensitiveContains("error") || $0.localizedCaseInsensitiveContains("erro") }
                ?? technical.last?.trimmingCharacters(in: .whitespaces)
            self.init(title: "O comando falhou", summary: key.map { Self.shorten($0, to: 220) }, details: details)
            return
        }

        // Primeira frase vira o título; o resto, a explicação.
        let paragraphs = human.split(separator: "", omittingEmptySubsequences: true).map { $0.joined(separator: " ") }
        let first = paragraphs[0]
        var title = first
        var rest = ""
        if let end = first.range(of: ". ") {
            title = String(first[..<end.lowerBound]) + "."
            rest = String(first[end.upperBound...])
        }
        if title.count > 110 {
            rest = first
            title = Self.shorten(first, to: 100)
        }
        let summary = ([rest] + paragraphs.dropFirst()).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
        self.init(title: title, summary: summary.isEmpty ? nil : summary, details: details)
    }

    static func looksTechnical(_ line: String) -> Bool {
        let markers = ["Error response from daemon", "docker:", "Container ", "AH0", "exit status", "[+]",
                       "ports are not available", "level=", "--", "/usr/", "/Users/", "/Volumes/", "  at "]
        if markers.contains(where: { line.contains($0) }) { return true }
        if line.hasPrefix("#") || line.hasPrefix("=>") || line.hasPrefix("ERROR") { return true }
        // Linha longa sem espaços (hash, caminho, JSON) é técnica.
        return line.count > 60 && line.filter({ $0 == " " }).count < line.count / 20
    }

    static func shorten(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        let cut = text.prefix(limit)
        let word = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return word + "…"
    }
}
