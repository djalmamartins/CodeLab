import Foundation

/// Um login de teste de um ambiente do projeto (ex.: "Administrador" em erp.cartilha.lab).
/// Serve para quem testa pelo CodeLab Connect saber com que usuário entrar. Fica no projects.json
/// e vai para os computadores pareados, então é só para usuários de teste, nunca senha de produção.
public struct TestLogin: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Para que serve: Administrador, Aluno, Professor…
    public var label: String
    /// Endereço onde ele vale, sem https:// (cartilha.lab, aluno.cartilha.lab). Vazio = site principal.
    public var host: String?
    public var user: String
    public var password: String
    public var note: String?

    public init(id: UUID = UUID(), label: String, host: String? = nil, user: String, password: String, note: String? = nil) {
        self.id = id
        self.label = label
        self.host = host
        self.user = user
        self.password = password
        self.note = note
    }

    /// Tira espaços, https:// e barras do endereço; vazios viram nil.
    public func cleaned() -> TestLogin {
        var login = self
        login.label = label.trimmingCharacters(in: .whitespaces)
        login.user = user.trimmingCharacters(in: .whitespaces)
        var host = (self.host ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        for prefix in ["https://", "http://"] where host.hasPrefix(prefix) { host.removeFirst(prefix.count) }
        while host.hasSuffix("/") { host.removeLast() }
        login.host = host.isEmpty ? nil : host
        let note = (self.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        login.note = note.isEmpty ? nil : note
        return login
    }

    public func validate() throws {
        if user.isEmpty && password.isEmpty {
            throw CodeLabError.invalidProjectName("Preencha o usuário ou a senha de \(label.isEmpty ? "cada login" : label).")
        }
        if let host, host.contains(where: { $0.isWhitespace || $0 == "/" }) {
            throw CodeLabError.invalidProjectName("O endereço \(host) não é válido. Use algo como aluno.cartilha.lab.")
        }
    }
}
