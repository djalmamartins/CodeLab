import Foundation

/// Gera os arquivos .conf do Apache. Os caminhos do Mac são montados nos containers
/// com o mesmo caminho, então o DocumentRoot é o caminho real da pasta.
public enum VirtualHostBuilder {
    /// Caminhos dentro do container httpd.
    public static let containerCertsDirectory = "/usr/local/apache2/conf/certs"
    public static let containerLogsDirectory = "logs/projects"

    public static func validate(path: String) throws {
        if path.contains("\"") || path.contains("\n") || path.contains("\r") {
            throw CodeLabError.invalidPath(path)
        }
    }

    /// Endereços dos vhosts. Projeto liberado na rede também escuta em 8080/8443, que é por onde chegam
    /// os outros computadores (IP do Mac:80/443 → 8080/8443 no container).
    static func addresses(lan: Bool) -> (http: String, https: String) {
        lan ? ("*:80 *:\(LANShare.containerHTTPPort)", "*:443 *:\(LANShare.containerHTTPSPort)") : ("*:80", "*:443")
    }

    public static func configuration(for project: Project, hasCertificate: Bool, httpsPort: Int = 443, lan: Bool = false) throws -> String {
        let address = addresses(lan: lan)
        if let upstream = project.upstream {
            try validate(upstream: upstream)
        } else {
            try validate(path: project.documentRootPath)
        }
        let subdomains = try (project.subdomains ?? []).map {
            try subdomainHosts(for: project, $0, hasCertificate: hasCertificate, httpsPort: httpsPort, lan: lan)
        }.joined()
        func wwwRedirect(_ scheme: String) -> String {
            guard project.preferWWW == true else { return "" }
            let escaped = project.name.replacingOccurrences(of: "-", with: "\\-")
            return """
                RewriteEngine On
                RewriteCond %{HTTP_HOST} ^\(escaped)\\.lab(:[0-9]+)?$ [NC]
                RewriteRule ^ \(scheme)://www.\(project.domain)%1%{REQUEST_URI} [R=302,L]

            """
        }
        let names = """
            ServerName \(project.domain)
            ServerAlias \(project.aliases.joined(separator: " "))
        """
        let site = project.upstream == nil
            ? siteBody(for: project)
            : proxyBody(to: project.upstream ?? "", websocket: project.websocket == true, log: project.name, secure: false, port: httpsPort)
        // Repassa a saída do PHP assim que ela chega, para SSE e respostas em streaming (ex.: /events do Talk).
        let worker = project.upstream == nil ? """
        <Proxy "fcgi://\(project.name):9000">
            ProxySet flushpackets=on
        </Proxy>

        """ : ""

        guard hasCertificate else {
            return """
            # Gerado pelo CodeLab para \(project.name). Alterações manuais serão sobrescritas.
            \(worker)\(subdomains)<VirtualHost \(address.http)>
            \(names)
            \(wwwRedirect("http"))\(site)
            </VirtualHost>

            """
        }

        return """
        # Gerado pelo CodeLab para \(project.name). Alterações manuais serão sobrescritas.
        \(worker)\(subdomains)<VirtualHost \(address.http)>
        \(names)
            RewriteEngine On
            RewriteCond %{HTTP_HOST} ^([^:]+)
            RewriteRule ^ https://%1\(httpsPort == 443 ? "" : ":\(httpsPort)")%{REQUEST_URI} [R=302,L]
        </VirtualHost>

        <VirtualHost \(address.https)>
        \(names)
            SSLEngine on
            SSLCertificateFile "\(containerCertsDirectory)/\(project.name).pem"
            SSLCertificateKeyFile "\(containerCertsDirectory)/\(project.name)-key.pem"
        \(wwwRedirect("https"))\(project.upstream == nil ? site : proxyBody(to: project.upstream ?? "", websocket: project.websocket == true, log: project.name, secure: true, port: httpsPort))
        </VirtualHost>

        """
    }

    public static func validate(upstream: String) throws {
        guard upstream.range(of: #"^https?://[A-Za-z0-9._-]+(:[0-9]{1,5})?$"#, options: .regularExpression) != nil else {
            throw CodeLabError.commandFailed("Endereço do container inválido: \(upstream). Use algo como http://moves-app-1:80")
        }
    }

    /// Os subdomínios vêm antes do site principal: o Apache usa o primeiro vhost que casa com o nome,
    /// e o principal tem o curinga *.<nome>.lab. Com HTTPS, o vhost da porta 80 do principal já
    /// redireciona qualquer subdomínio para https, então aqui só entra o da 443.
    private static func subdomainHosts(for project: Project, _ subdomain: Subdomain, hasCertificate: Bool, httpsPort: Int, lan: Bool) throws -> String {
        let address = addresses(lan: lan)
        try Subdomain.validate(name: subdomain.name)
        let host = project.host(for: subdomain)
        let log = "\(project.name)-\(subdomain.name)"
        func body(secure: Bool) throws -> String {
            switch subdomain.kind {
            case .folder:
                guard !project.isDockerApp else {
                    throw CodeLabError.commandFailed("\(host): \(project.name) tem ambiente Docker próprio, sem PHP do CodeLab. Use Encaminhar para um container.")
                }
                try validate(path: subdomain.target)
                return folderBody(root: subdomain.target, container: project.name, log: log)
            case .redirect:
                try Subdomain.validate(redirect: subdomain.target)
                let target = subdomain.target.hasSuffix("/") ? subdomain.target : subdomain.target + "/"
                return """
                    Redirect 302 / "\(target)"
                    ErrorLog "\(containerLogsDirectory)/\(log)-error.log"
                """
            case .proxy:
                try validate(upstream: subdomain.target)
                return proxyBody(to: subdomain.target, websocket: true, log: log, secure: secure, port: httpsPort)
            }
        }
        let content = try body(secure: hasCertificate)
        guard hasCertificate else {
            return """
            <VirtualHost \(address.http)>
                ServerName \(host)
            \(content)
            </VirtualHost>

            """
        }
        return """
        <VirtualHost \(address.https)>
            ServerName \(host)
            SSLEngine on
            SSLCertificateFile "\(containerCertsDirectory)/\(project.name).pem"
            SSLCertificateKeyFile "\(containerCertsDirectory)/\(project.name)-key.pem"
        \(content)
        </VirtualHost>

        """
    }

    /// Encaminha tudo para um container, como o nginx do lab fazia.
    private static func proxyBody(to upstream: String, websocket: Bool, log: String, secure: Bool, port: Int) -> String {
        let ws = upstream.replacingOccurrences(of: "http://", with: "ws://").replacingOccurrences(of: "https://", with: "wss://")
        var lines = [
            upstream.hasPrefix("https://") ? "    SSLProxyEngine on\n    ProxyPreserveHost Off" : "    ProxyPreserveHost On",
            "    ProxyTimeout 300",
            "    LimitRequestBody 167772160",
            "    RequestHeader set X-Forwarded-Proto \"\(secure ? "https" : "http")\"",
            "    RequestHeader set X-Forwarded-Port \"\(port)\"",
        ]
        if websocket {
            lines += [
                "    RewriteEngine On",
                "    RewriteCond %{HTTP:Upgrade} =websocket [NC]",
                "    RewriteRule ^/(.*) \(ws)/$1 [P,L]",
            ]
        }
        lines += [
            "    ProxyPass / \(upstream)/",
            "    ProxyPassReverse / \(upstream)/",
            "    ErrorLog \"\(containerLogsDirectory)/\(log)-error.log\"",
            "    CustomLog \"\(containerLogsDirectory)/\(log)-access.log\" combined",
        ]
        return lines.joined(separator: "\n")
    }

    private static func siteBody(for project: Project) -> String {
        folderBody(root: project.documentRootPath, container: project.name, log: project.name)
    }

    private static func folderBody(root: String, container: String, log: String) -> String {
        """
            DocumentRoot "\(root)"
            <Directory "\(root)">
                Options FollowSymLinks
                AllowOverride All
                Require all granted
                DirectoryIndex index.php index.html index.htm
            </Directory>
            <FilesMatch "\\.php$">
                SetHandler "proxy:fcgi://\(container):9000"
            </FilesMatch>
            ErrorLog "\(containerLogsDirectory)/\(log)-error.log"
            CustomLog "\(containerLogsDirectory)/\(log)-access.log" combined
        """
    }

    /// Primeiro vhost da porta 8443 (a da rede): quem chega com um nome que não foi liberado
    /// cai aqui e recebe 403. Fica em 000-lan.conf para carregar antes de todos os projetos.
    public static func lanDefaultConfiguration() -> String {
        """
        # Gerado pelo CodeLab. Rede local: nomes não liberados recebem 403.
        <VirtualHost *:\(LANShare.containerHTTPSPort)>
            ServerName codelab-lan.invalid
            SSLEngine on
            SSLCertificateFile "\(containerCertsDirectory)/_services.pem"
            SSLCertificateKeyFile "\(containerCertsDirectory)/_services-key.pem"
            <Location />
                Require all denied
            </Location>
        </VirtualHost>

        """
    }

    /// HTTPS para phpmyadmin.lab e mail.lab (o HTTP deles já vem no codelab.conf da imagem).
    public static func servicesConfiguration() -> String {
        func service(_ host: String, alias: String? = nil, _ body: String) -> String {
            """
            <VirtualHost *:443>
                ServerName \(host)\(alias.map { "\n    ServerAlias \($0)" } ?? "")
                SSLEngine on
                SSLCertificateFile "\(containerCertsDirectory)/_services.pem"
                SSLCertificateKeyFile "\(containerCertsDirectory)/_services-key.pem"
            \(body)
            </VirtualHost>
            """
        }
        return """
        # Gerado pelo CodeLab. HTTPS dos serviços do ambiente.
        \(service("phpmyadmin.lab", """
            RequestHeader set X-Forwarded-Proto "https"
            ProxyPass / http://phpmyadmin:80/
            ProxyPassReverse / http://phpmyadmin:80/
        """))

        \(service("mail.lab", alias: "mailpit.lab", """
            ProxyPass /api/events ws://mailpit:8025/api/events
            ProxyPass / http://mailpit:8025/
            ProxyPassReverse / http://mailpit:8025/
        """))

        """
    }
}
