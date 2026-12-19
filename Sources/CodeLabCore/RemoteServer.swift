import Foundation
#if canImport(Security)
import Security
#endif

/// Um servidor de verdade (produção, homologação…) onde o projeto roda, acessado por SSH.
/// Só os dados de conexão ficam no projects.json. Senha, quando houver, vai para o Keychain do Mac.
public struct RemoteServer: Codable, Hashable, Identifiable, Sendable {
    public enum Authentication: String, Codable, CaseIterable, Identifiable, Sendable {
        /// Chave SSH (um arquivo como ~/.ssh/id_ed25519). Sem arquivo escolhido, usa as chaves padrão e o ssh-agent.
        case key
        /// Senha, guardada no Keychain.
        case password

        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .key: return "Chave SSH"
            case .password: return "Senha"
            }
        }
    }

    public var id: UUID
    /// Nome para reconhecer: Produção, Homologação…
    public var name: String
    public var host: String
    public var port: Int
    public var user: String
    public var authentication: Authentication
    /// Arquivo da chave privada (kind key). Vazio = chaves padrão do ~/.ssh e ssh-agent.
    public var keyPath: String?
    /// Pasta do projeto no servidor. O terminal já abre nela.
    public var remotePath: String?

    public init(
        id: UUID = UUID(),
        name: String,
        host: String,
        port: Int = 22,
        user: String,
        authentication: Authentication = .key,
        keyPath: String? = nil,
        remotePath: String? = nil
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.user = user
        self.authentication = authentication
        self.keyPath = keyPath
        self.remotePath = remotePath
    }

    /// user@host, e a porta quando não é a 22.
    public var summary: String { "\(user)@\(host)\(port == 22 ? "" : ":\(port)")" }

    /// Confere tudo antes de salvar. Nada aqui pode virar opção do ssh (nada começando com "-").
    public func validate() throws {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw CodeLabError.invalidProjectName("Dê um nome ao servidor, como Produção.")
        }
        let hostPattern = #"^([A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$"#
        let ipv6Pattern = #"^[0-9A-Fa-f:.]+$"#
        guard host.count <= 253,
              host.range(of: hostPattern, options: .regularExpression) != nil
                || (host.contains(":") && host.range(of: ipv6Pattern, options: .regularExpression) != nil) else {
            throw CodeLabError.invalidProjectName("\(host.isEmpty ? "O endereço" : host) não é um endereço de servidor. Use algo como meusite.com.br ou 203.0.113.10.")
        }
        guard (1...65535).contains(port) else {
            throw CodeLabError.invalidProjectName("A porta \(port) não existe. A do SSH costuma ser 22.")
        }
        guard user.count <= 64, user.range(of: #"^[A-Za-z0-9_][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil else {
            throw CodeLabError.invalidProjectName("\(user.isEmpty ? "O usuário" : user) não serve como usuário SSH. Use algo como root, deploy ou ubuntu.")
        }
        if let keyPath, !keyPath.isEmpty, authentication == .key {
            guard keyPath.hasPrefix("/") || keyPath.hasPrefix("~/") else {
                throw CodeLabError.invalidProjectName("Escolha o arquivo da chave, como ~/.ssh/id_ed25519.")
            }
        }
        if let remotePath, remotePath.contains(where: \.isNewline) {
            throw CodeLabError.invalidProjectName("A pasta no servidor não pode ter quebra de linha.")
        }
    }
}

/// Abre um terminal SSH num servidor cadastrado.
public enum RemoteShell {
    /// Serviço do Keychain onde ficam as senhas (conta = id do servidor).
    public static let keychainService = "CodeLab SSH"

    /// Caminho da chave com ~ expandido.
    public static func expandedKeyPath(_ path: String, home: String = NSHomeDirectory()) -> String {
        path.hasPrefix("~/") ? (home as NSString).appendingPathComponent(String(path.dropFirst(2))) : path
    }

    /// Argumentos do ssh. Com `command`, roda o comando e sai; sem, abre um shell interativo na pasta do servidor.
    public static func sshArguments(for server: RemoteServer, command: String? = nil, interactive: Bool = true, home: String = NSHomeDirectory()) -> [String] {
        var args = [
            "-p", String(server.port),
            // Primeira conexão aceita a chave do servidor e guarda em ~/.ssh/known_hosts; se ela mudar depois, o ssh recusa.
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "ServerAliveInterval=30",
        ]
        switch server.authentication {
        case .key:
            if let keyPath = server.keyPath, !keyPath.isEmpty {
                args += ["-i", expandedKeyPath(keyPath, home: home), "-o", "IdentitiesOnly=yes"]
            }
        case .password:
            args += ["-o", "PreferredAuthentications=password,keyboard-interactive", "-o", "NumberOfPasswordPrompts=1"]
        }
        if interactive { args.append("-t") }
        args += ["-l", server.user, "--", server.host]
        if let command {
            args.append(command)
        } else if let folder = remoteFolderCommand(server.remotePath) {
            args.append("\(folder); exec \"$SHELL\" -l")
        }
        return args
    }

    /// `cd` para a pasta do servidor, aceitando ~/ no começo. Nil quando não há pasta (fica na home).
    static func remoteChangeDirectory(_ path: String?) -> String? {
        guard let path = path?.trimmingCharacters(in: .whitespaces), !path.isEmpty, path != "~" else { return nil }
        if path.hasPrefix("~/") {
            return "cd ~/" + ProjectShell.shellQuoted(String(path.dropFirst(2)))
        }
        return "cd " + ProjectShell.shellQuoted(path)
    }

    /// No terminal: entra na pasta; se ela não existir, avisa e fica na home.
    static func remoteFolderCommand(_ path: String?) -> String? {
        guard let cd = remoteChangeDirectory(path), let path else { return nil }
        return "\(cd) 2>/dev/null || echo \(ProjectShell.shellQuoted("Pasta \(path) não encontrada no servidor."))"
    }

    /// Programa que o ssh chama para pedir a senha (SSH_ASKPASS). Lê do Keychain só quando o pedido é de senha;
    /// qualquer outra pergunta (frase-senha da chave, por exemplo) vai para o próprio Terminal.
    public static func askpassScript(for server: RemoteServer) -> String {
        """
        #!/bin/sh
        case "$1" in
          *assword*) exec /usr/bin/security find-generic-password -s \(ProjectShell.shellQuoted(keychainService)) -a \(ProjectShell.shellQuoted(server.id.uuidString)) -w ;;
        esac
        printf '%s ' "$1" > /dev/tty
        IFS= read -r answer < /dev/tty
        printf '%s\\n' "$answer"

        """
    }

    /// Script .command que o Terminal do macOS executa.
    public static func commandScript(for server: RemoteServer, project: Project, askpassPath: String?) -> String {
        let command = (["/usr/bin/ssh"] + sshArguments(for: server)).map(ProjectShell.shellQuoted).joined(separator: " ")
        var lines = [
            "#!/bin/zsh",
            "clear",
            "echo \(ProjectShell.shellQuoted("CodeLab · \(project.name) · \(server.name) · \(server.summary)"))",
        ]
        if let askpassPath {
            lines += [
                "export SSH_ASKPASS=\(ProjectShell.shellQuoted(askpassPath))",
                "export SSH_ASKPASS_REQUIRE=force",
            ]
        }
        lines += [command, ""]
        return lines.joined(separator: "\n")
    }

    /// Grava o .command (e o askpass, quando a conexão é por senha) numa pasta só do usuário.
    public static func writeCommandFile(for server: RemoteServer, project: Project) throws -> URL {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("codelab-ssh", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)

        var askpass: URL?
        if server.authentication == .password {
            let url = folder.appendingPathComponent("askpass-\(server.id.uuidString)")
            try askpassScript(for: server).write(to: url, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            askpass = url
        }
        let safeName = server.name.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }.joined()
        let url = folder.appendingPathComponent("\(project.name)-\(safeName).command")
        try commandScript(for: server, project: project, askpassPath: askpass?.path).write(to: url, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    /// Testa a conexão: entra, confere a pasta e sai. Devolve o que o servidor respondeu.
    public static func test(_ server: RemoteServer, runner: CommandRunning = ProcessRunner()) async throws -> String {
        let check = remoteChangeDirectory(server.remotePath).map { "\($0) && pwd" } ?? "pwd"
        var ssh = ["-o", "ConnectTimeout=10"] + sshArguments(for: server, command: "echo CodeLab-ok; \(check)", interactive: false)
        let result: CommandResult
        if server.authentication == .password {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-ssh", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let askpass = folder.appendingPathComponent("askpass-\(server.id.uuidString)")
            try askpassScript(for: server).write(to: askpass, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askpass.path)
            result = try await runner.run("/usr/bin/env", ["SSH_ASKPASS=\(askpass.path)", "SSH_ASKPASS_REQUIRE=force", "/usr/bin/ssh"] + ssh)
        } else {
            ssh.insert(contentsOf: ["-o", "BatchMode=yes"], at: 0)
            result = try await runner.run("/usr/bin/ssh", ssh)
        }
        guard result.stdout.contains("CodeLab-ok") else {
            let output = result.combinedOutput
            throw CodeLabError.commandFailed(output.isEmpty ? "Não foi possível conectar em \(server.summary)." : output)
        }
        guard result.succeeded else {
            throw CodeLabError.commandFailed("Conectou, mas a pasta \(server.remotePath ?? "") não existe no servidor.")
        }
        return result.stdout
            .split(separator: "\n")
            .filter { $0 != "CodeLab-ok" }
            .joined(separator: "\n")
    }
}

#if canImport(Security)
/// Senhas dos servidores no Keychain do Mac (nunca no projects.json).
public enum ServerKeychain {
    private static func query(for server: RemoteServer) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: RemoteShell.keychainService,
            kSecAttrAccount as String: server.id.uuidString,
        ]
    }

    public static func hasPassword(for server: RemoteServer) -> Bool {
        var q = query(for: server)
        q[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    public static func setPassword(_ password: String, for server: RemoteServer) throws {
        let data = Data(password.utf8)
        let status = SecItemUpdate(query(for: server) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(for: server)
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = "CodeLab SSH · \(server.name) · \(server.summary)"
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw keychainError(added) }
        } else if status != errSecSuccess {
            throw keychainError(status)
        }
    }

    public static func removePassword(for server: RemoteServer) {
        SecItemDelete(query(for: server) as CFDictionary)
    }

    private static func keychainError(_ status: OSStatus) -> CodeLabError {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "código \(status)"
        return .commandFailed("Não foi possível guardar a senha no Keychain: \(message)")
    }
}
#endif
