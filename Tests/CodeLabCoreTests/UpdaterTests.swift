@testable import CodeLabCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest

final class AppVersionTests: XCTestCase {
    func testParsing() {
        XCTAssertEqual(AppVersion("v2.0.0")?.description, "2.0.0")
        XCTAssertEqual(AppVersion("2.1")?.description, "2.1.0")
        XCTAssertEqual(AppVersion("2.1.3-beta.1")?.description, "2.1.3")
        XCTAssertNil(AppVersion(""))
        XCTAssertNil(AppVersion("v2.x"))
        XCTAssertNil(AppVersion("latest"))
    }

    func testComparison() throws {
        let v = { (s: String) in AppVersion(s)! }
        XCTAssertLessThan(v("2.0.0"), v("2.0.1"))
        XCTAssertLessThan(v("2.0.9"), v("2.1"))
        XCTAssertLessThan(v("2.9.0"), v("2.10.0"))
        XCTAssertEqual(v("2.1"), v("v2.1.0"))
        XCTAssertFalse(v("2.1.0") < v("2.1"))
    }
}

final class UpdateCheckerTests: XCTestCase {
    static func releaseJSON(tag: String, assets: String) -> Data {
        Data("""
        {"tag_name":"\(tag)","name":"CodeLab \(tag.dropFirst())","body":"- Atualização automática\\n","html_url":"https://github.com/djalmamartins/CodeLab/releases/tag/\(tag)",
         "assets":[\(assets)]}
        """.utf8)
    }

    static let dmgAsset = """
    {"name":"CodeLab-2.1.0.dmg","size":1234,"browser_download_url":"https://github.com/djalmamartins/CodeLab/releases/download/v2.1.0/CodeLab-2.1.0.dmg","digest":"sha256:ABCDEF"}
    """

    func testParsesRelease() throws {
        let release = try UpdateChecker.parse(Self.releaseJSON(tag: "v2.1.0", assets: Self.dmgAsset))
        XCTAssertEqual(release.version, AppVersion("2.1.0"))
        XCTAssertEqual(release.tag, "v2.1.0")
        XCTAssertEqual(release.title, "CodeLab 2.1.0")
        XCTAssertEqual(release.notes, "- Atualização automática")
        XCTAssertEqual(release.dmgURL.lastPathComponent, "CodeLab-2.1.0.dmg")
        XCTAssertEqual(release.sha256, "abcdef")
    }

    func testReleaseWithoutDMG() {
        let zip = #"{"name":"src.zip","size":1,"browser_download_url":"https://example.com/src.zip"}"#
        XCTAssertThrowsError(try UpdateChecker.parse(Self.releaseJSON(tag: "v2.1.0", assets: zip))) {
            XCTAssertEqual($0 as? UpdateError, .noInstaller("v2.1.0"))
        }
    }

    func testAvailableUpdate() async throws {
        let body = Self.releaseJSON(tag: "v2.1.0", assets: Self.dmgAsset)
        let checker = UpdateChecker(repository: "djalmamartins/CodeLab") { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.github.com/repos/djalmamartins/CodeLab/releases/latest")
            return (body, 200)
        }
        let newer = try await checker.availableUpdate(current: AppVersion("2.0.0")!)
        XCTAssertEqual(newer?.tag, "v2.1.0")
        let none = try await checker.availableUpdate(current: AppVersion("2.1.0")!)
        XCTAssertNil(none)
    }

    func testNoReleaseYet() async {
        let checker = UpdateChecker(repository: "x/y") { _ in (Data(), 404) }
        do {
            _ = try await checker.latestRelease()
            XCTFail("esperava erro")
        } catch {
            XCTAssertEqual(error as? UpdateError, .network("nenhuma versão publicada"))
        }
    }
}

final class UpdateInstallerTests: XCTestCase {
    func testDesignatedRequirement() {
        let output = """
        Executable=/Applications/CodeLab.app/Contents/MacOS/CodeLab
        designated => identifier "com.djalmamartins.codelab" and certificate leaf = H"0123abcd"
        """
        XCTAssertEqual(
            UpdateInstaller.designatedRequirement(in: output),
            #"=identifier "com.djalmamartins.codelab" and certificate leaf = H"0123abcd""#
        )
        XCTAssertNil(UpdateInstaller.designatedRequirement(in: "code object is not signed at all"))
    }

    func testSwapScriptWaitsReplacesAndReopens() {
        let script = UpdateInstaller.swapScript(
            staged: URL(fileURLWithPath: "/Applications/.CodeLab-update-2.1.0.app"),
            target: URL(fileURLWithPath: "/Applications/CodeLab.app"),
            pid: 4242,
            work: URL(fileURLWithPath: "/tmp/CodeLab-update-x")
        )
        XCTAssertTrue(script.contains("kill -0 4242"))
        XCTAssertTrue(script.contains("TARGET='/Applications/CodeLab.app'"))
        XCTAssertTrue(script.contains(#"mv "$TARGET" "$OLD" && mv "$NEW" "$TARGET""#))
        XCTAssertTrue(script.contains(#"open "$TARGET""#))
        // App que não fechou sozinho é encerrado antes da troca.
        XCTAssertTrue(script.contains("kill -KILL 4242"))
        XCTAssertLessThan(script.range(of: "kill -KILL 4242")!.lowerBound, script.range(of: #"mv "$TARGET""#)!.lowerBound)
    }

    func testRefusesOutsideAppBundle() async {
        let installer = UpdateInstaller(installedApp: URL(fileURLWithPath: "/tmp/codelab-cli"))
        let release = try! UpdateChecker.parse(UpdateCheckerTests.releaseJSON(tag: "v2.1.0", assets: UpdateCheckerTests.dmgAsset))
        do {
            _ = try await installer.prepare(release)
            XCTFail("esperava erro")
        } catch {
            XCTAssertEqual(error as? UpdateError, .notInstalledApp)
        }
    }
}

final class EnvironmentChangeTests: XCTestCase {
    func testReportsChangedEnvironmentFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("codelab-env-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let template = root.appendingPathComponent("template")
        try fm.createDirectory(at: template, withIntermediateDirectories: true)
        try "services: {}\n".write(to: template.appendingPathComponent("compose.yaml"), atomically: true, encoding: .utf8)

        let paths = CodeLabPaths(supportDirectory: root.appendingPathComponent("support"))
        let installer = EnvironmentInstaller(template: template, paths: paths)
        let settings = CodeLabSettings()
        XCTAssertFalse(try installer.install(settings: settings), "primeira instalação não é mudança")
        XCTAssertFalse(try installer.install(settings: settings), "nada mudou")

        try "services: {httpd: {}}\n".write(to: template.appendingPathComponent("compose.yaml"), atomically: true, encoding: .utf8)
        XCTAssertTrue(try installer.install(settings: settings))
    }
}
