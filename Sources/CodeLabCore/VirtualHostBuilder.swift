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

    public static func configuration(for project: Project, hasCertificate: Bool, httpsPort: Int = 443) throws -> String {
        if let upstream = project.upstream {
            try validate(upstream: upstream)
        } else {
            try validate(path: project.documentRootPath)
        }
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
            : proxyBody(for: project, secure: false, port: httpsPort)
        // Repassa a saída do PHP assim que ela chega, para SSE e respostas em streaming (ex.: /events do Talk).
        let worker = project.upstream == nil ? """
        <Proxy "fcgi://\(project.name):9000">
            ProxySet flushpackets=on
        </Proxy>

        """ : ""

        guard hasCertificate else {
            return """
            # Gerado pelo CodeLab para \(project.name). Alterações manuais serão sobrescritas.
            \(worker)<VirtualHost *:80>
            \(names)
            \(wwwRedirect("http"))\(site)
            </VirtualHost>

            """
        }

        return """
        # Gerado pelo CodeLab para \(project.name). Alterações manuais serão sobrescritas.
        \(worker)<VirtualHost *:80>
        \(names)
            RewriteEngine On
            RewriteCond %{HTTP_HOST} ^([^:]+)
            RewriteRule ^ https://%1\(httpsPort == 443 ? "" : ":\(httpsPort)")%{REQUEST_URI} [R=302,L]
        </VirtualHost>

        <VirtualHost *:443>
        \(names)
            SSLEngine on
            SSLCertificateFile "\(containerCertsDirectory)/\(project.name).pem"
            SSLCertificateKeyFile "\(containerCertsDirectory)/\(project.name)-key.pem"
        \(wwwRedirect("https"))\(project.upstream == nil ? site : proxyBody(for: project, secure: true, port: httpsPort))
        </VirtualHost>

        """
    }

    public static func validate(upstream: String) throws {
        guard upstream.range(of: #"^https?://[A-Za-z0-9._-]+(:[0-9]{1,5})?$"#, options: .regularExpression) != nil else {
            throw CodeLabError.commandFailed("Endereço do container inválido: \(upstream). Use algo como http://moves-app-1:80")
        }
    }

    /// Encaminha tudo para o container do projeto, como o nginx do lab fazia.
    private static func proxyBody(for project: Project, secure: Bool, port: Int) -> String {
        let upstream = project.upstream ?? ""
        let ws = upstream.replacingOccurrences(of: "http://", with: "ws://").replacingOccurrences(of: "https://", with: "wss://")
        var lines = [
            "    ProxyPreserveHost On",
            "    ProxyTimeout 300",
            "    LimitRequestBody 167772160",
            "    RequestHeader set X-Forwarded-Proto \"\(secure ? "https" : "http")\"",
            "    RequestHeader set X-Forwarded-Port \"\(port)\"",
        ]
        if project.websocket == true {
            lines += [
                "    RewriteEngine On",
                "    RewriteCond %{HTTP:Upgrade} =websocket [NC]",
                "    RewriteRule ^/(.*) \(ws)/$1 [P,L]",
            ]
        }
        lines += [
            "    ProxyPass / \(upstream)/",
            "    ProxyPassReverse / \(upstream)/",
            "    ErrorLog \"\(containerLogsDirectory)/\(project.name)-error.log\"",
            "    CustomLog \"\(containerLogsDirectory)/\(project.name)-access.log\" combined",
        ]
        return lines.joined(separator: "\n")
    }

    private static func siteBody(for project: Project) -> String {
        let root = project.documentRootPath
        return """
            DocumentRoot "\(root)"
            <Directory "\(root)">
                Options FollowSymLinks
                AllowOverride All
                Require all granted
                DirectoryIndex index.php index.html index.htm
            </Directory>
            <FilesMatch "\\.php$">
                SetHandler "proxy:fcgi://\(project.name):9000"
            </FilesMatch>
            ErrorLog "\(containerLogsDirectory)/\(project.name)-error.log"
            CustomLog "\(containerLogsDirectory)/\(project.name)-access.log" combined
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
