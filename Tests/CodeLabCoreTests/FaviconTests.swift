import XCTest
@testable import CodeLabCore

final class FaviconTests: XCTestCase {
    func testIconLinksOrder() {
        let page = URL(string: "https://cartilha.lab/escola/")!
        let html = """
        <head><link rel="stylesheet" href="/x.css">
        <link rel="icon" href="/fav-16.png" sizes="16x16">
        <LINK REL='shortcut icon' HREF='img/fav.ico'>
        <link rel="icon" type="image/png" sizes="32x32 192x192" href="/fav-192.png?v=2&amp;x=1">
        <link rel="icon" href="/logo.svg" type="image/svg+xml"></head>
        """
        XCTAssertEqual(Favicon.iconLinks(html: html, page: page).map(\.absoluteString), [
            "https://cartilha.lab/logo.svg", "https://cartilha.lab/fav-192.png?v=2&x=1",
            "https://cartilha.lab/fav-16.png", "https://cartilha.lab/escola/img/fav.ico",
        ])
    }

    func testImageCheckAndFolderFallback() throws {
        XCTAssertTrue(Favicon.isImage(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])))
        XCTAssertTrue(Favicon.isImage(Data("<svg xmlns='http://www.w3.org/2000/svg'/>".utf8)))
        XCTAssertFalse(Favicon.isImage(Data("<html><body>404</body></html>".utf8)))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("codelab-fav-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("public"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let project = Project(name: "cartilha", path: root.path, documentRoot: "public")
        XCTAssertNil(Favicon.fromFolder(project))
        try Data([0, 0, 1, 0, 1, 0]).write(to: root.appendingPathComponent("public/favicon.ico"))
        XCTAssertNotNil(Favicon.fromFolder(project))
    }

    func testGeneratedPassword() {
        let password = TestLogin.generatePassword()
        XCTAssertEqual(password.count, 10)
        XCTAssertFalse(password.contains { "0O1lI".contains($0) })
    }
}
