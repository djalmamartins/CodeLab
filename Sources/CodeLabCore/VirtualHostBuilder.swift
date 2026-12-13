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
        try validate(path: project.documentRootPath)
        let names = """
            ServerName \(project.domain)
            ServerAlias \(project.aliases.joined(separator: " "))
        """
        let site = siteBody(for: project)

        guard hasCertificate else {
            return """
            # Gerado pelo CodeLab para \(project.name). Alterações manuais serão sobrescritas.
            <VirtualHost *:80>
            \(names)
            \(site)
            </VirtualHost>

            """
        }

        return """
        # Gerado pelo CodeLab para \(project.name). Alterações manuais serão sobrescritas.
        <VirtualHost *:80>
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
        \(site)
        </VirtualHost>

        """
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
        func service(_ host: String, _ body: String) -> String {
            """
            <VirtualHost *:443>
                ServerName \(host)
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

        \(service("mail.lab", """
            ProxyPass /api/events ws://mailpit:8025/api/events
            ProxyPass / http://mailpit:8025/
            ProxyPassReverse / http://mailpit:8025/
        """))

        """
    }
}
