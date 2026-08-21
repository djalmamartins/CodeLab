import Foundation
import CodeLabCore

@MainActor
final class AppState: ObservableObject {
    @Published var selectedSection: SidebarSection = .dashboard
    @Published var environmentReport: EnvironmentReport = .empty
    @Published var projects: [LocalProject] = []
    @Published var isScanning = false
    @Published var searchText = ""
    @Published var isCreatingProject = false
    @Published var projectCreationStep: ProjectCreationStep?
    @Published var projectCreationMessage: String?
    @Published var projectCreationIsError = false

    let environmentScanner: EnvironmentScanning
    let projectEngine = ProjectEngine()
    let projectAdoption = ProjectAdoption()
    let runtimeManager = RuntimeManager()
    let doctorService = ProjectDoctorService()
    let certificateInspector = CertificateInspector()
    let runtimeLogReader = RuntimeLogReader()
    let databaseManager = DatabaseManager()
    let gitManager = GitManager()
    @Published var adoptingProjectID: UUID?
    @Published var adoptionMessage: String?
    @Published var serviceActionMessage: String?
    @Published var isRestartingXAMPP = false
    @Published var gitActionProjectID: UUID?
    @Published var runtimeStatuses: [RuntimeServiceStatus] = []
    @Published var runtimeActionService: RuntimeService?
    @Published var doctorReport: ProjectDoctorReport?
    @Published var doctorReports: [String: ProjectDoctorReport] = [:]
    @Published var doctorProjectID: UUID?
    @Published var isRunningAllDoctors = false
    @Published var certificateEnvironment = CertificateEnvironmentStatus(mkcertInstalled: false, caRoot: nil, rootCAExists: false)
    @Published var projectCertificates: [ProjectCertificateStatus] = []
    @Published var runtimeLogs = RuntimeLogSnapshot(apache: "", mariaDB: "")
    @Published var databases: [DatabaseInfo] = []
    @Published var databaseMessage: String?
    @Published var selectedTemplate: ProjectTemplateKind = .php
    @Published var selectedProjectForTools: LocalProject?
    @Published var gitStatuses: [String: GitRepositoryStatus] = [:]
    @Published var gitMessage: String?
    @Published var gitWorkingProjectID: UUID?
    @Published var domainMessage: String?
    @Published var domainWorkingProjectID: UUID?

    init(environmentScanner: EnvironmentScanning = EnvironmentScanner()) {
        self.environmentScanner = environmentScanner
    }

    var projectsRoot: String {
        if let xampp = environmentReport.xamppRoot ?? XAMPPDetector.detectRoot() {
            return "\(xampp)/htdocs"
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Sites").path
    }

    func createProject(_ project: LocalProject, template: ProjectTemplateKind? = nil) async -> Bool {
        guard !isCreatingProject else { return false }
        isCreatingProject = true
        projectCreationMessage = nil
        projectCreationIsError = false
        defer { isCreatingProject = false }

        do {
            let result = try await projectEngine.create(
                project: project,
                template: template ?? selectedTemplate,
                xamppRoot: environmentReport.xamppRoot
            ) { [weak self] step in
                await MainActor.run {
                    self?.projectCreationStep = step
                    self?.projectCreationMessage = step.rawValue + "…"
                }
            }
            await refreshEnvironment()
            projectCreationStep = .complete
            if result.warnings.isEmpty {
                projectCreationMessage = "Project created: \(project.primaryURL)"
            } else {
                projectCreationMessage = "Project created with warnings: " + result.warnings.joined(separator: " | ")
            }
            return true
        } catch {
            projectCreationIsError = true
            projectCreationMessage = error.localizedDescription
            return false
        }
    }



    func restartXAMPP() async {
        guard !isRestartingXAMPP else { return }
        isRestartingXAMPP = true
        serviceActionMessage = "Restarting Apache and MariaDB…"
        defer { isRestartingXAMPP = false }

        do {
            try await runtimeManager.restart(.apache, xamppRoot: environmentReport.xamppRoot)
            try? await Task.sleep(nanoseconds: 700_000_000)

            try await runtimeManager.restart(.mariaDB, xamppRoot: environmentReport.xamppRoot)
            try? await Task.sleep(nanoseconds: 700_000_000)

            await refreshRuntimeStatuses()

            let apacheRunning = runtimeStatuses.first { $0.service == .apache }?.running == true
            let mariaRunning = runtimeStatuses.first { $0.service == .mariaDB }?.running == true

            serviceActionMessage =
                "Apache: \(apacheRunning ? "running" : "stopped") • MariaDB: \(mariaRunning ? "running" : "stopped")"
        } catch {
            serviceActionMessage = "Could not restart web stack: \(error.localizedDescription)"
            await refreshRuntimeStatuses()
        }
    }

    func initializeGit(_ project: LocalProject) async {
        guard gitActionProjectID == nil else { return }
        gitActionProjectID = project.id
        serviceActionMessage = "Preparing Git for \(project.name)…"
        defer { gitActionProjectID = nil }
        do {
            try await projectEngine.initializeGitAndCommit(project: project)
            serviceActionMessage = "Git repository ready for \(project.name)."
            refreshProjects()
        } catch {
            serviceActionMessage = "Git: \(error.localizedDescription)"
        }
    }






    func updateDomains(_ project: LocalProject, subdomains: [String]) async {
        guard domainWorkingProjectID == nil else { return }
        domainWorkingProjectID = project.id
        domainMessage = "Updating domains for \(project.name)…"
        defer { domainWorkingProjectID = nil }

        do {
            let updated = try await projectEngine.updateDomains(
                project: project,
                subdomains: subdomains,
                xamppRoot: environmentReport.xamppRoot
            )
            domainMessage = "\(updated.primaryDomain) configured with \(updated.subdomains.count) subdomain(s)."
            refreshProjects()
        } catch {
            domainMessage = error.localizedDescription
        }
    }

    func refreshGit(_ project: LocalProject) async {
        do {
            let status = try await gitManager.status(path: project.rootPath)
            gitStatuses[project.rootPath] = status
            gitMessage = nil
        } catch {
            gitMessage = error.localizedDescription
        }
    }

    func refreshAllGit() async {
        for project in projects {
            await refreshGit(project)
        }
    }

    func gitCommit(_ project: LocalProject, message: String) async {
        guard gitWorkingProjectID == nil else { return }
        gitWorkingProjectID = project.id
        defer { gitWorkingProjectID = nil }
        do {
            try await gitManager.commit(path: project.rootPath, message: message)
            gitMessage = "Commit created in \(project.name)."
            await refreshGit(project)
        } catch {
            gitMessage = error.localizedDescription
        }
    }

    func gitSetRemote(_ project: LocalProject, url: String) async {
        guard gitWorkingProjectID == nil else { return }
        gitWorkingProjectID = project.id
        defer { gitWorkingProjectID = nil }
        do {
            try await gitManager.setRemote(path: project.rootPath, url: url)
            gitMessage = "origin configured for \(project.name)."
            await refreshGit(project)
        } catch {
            gitMessage = error.localizedDescription
        }
    }

    func gitPull(_ project: LocalProject) async {
        guard gitWorkingProjectID == nil else { return }
        gitWorkingProjectID = project.id
        defer { gitWorkingProjectID = nil }
        do {
            try await gitManager.pull(path: project.rootPath)
            gitMessage = "Pull completed for \(project.name)."
            await refreshGit(project)
        } catch {
            gitMessage = error.localizedDescription
        }
    }

    func gitPush(_ project: LocalProject) async {
        guard gitWorkingProjectID == nil else { return }
        gitWorkingProjectID = project.id
        defer { gitWorkingProjectID = nil }
        do {
            try await gitManager.push(path: project.rootPath)
            gitMessage = "Push completed for \(project.name)."
            await refreshGit(project)
        } catch {
            gitMessage = error.localizedDescription
        }
    }

    func gitFetch(_ project: LocalProject) async {
        guard gitWorkingProjectID == nil else { return }
        gitWorkingProjectID = project.id
        defer { gitWorkingProjectID = nil }
        do {
            try await gitManager.fetch(path: project.rootPath)
            gitMessage = "Fetch completed for \(project.name)."
            await refreshGit(project)
        } catch {
            gitMessage = error.localizedDescription
        }
    }

    func refreshDatabases() async {
        do {
            databases = try await databaseManager.list(xamppRoot: environmentReport.xamppRoot)
            databaseMessage = nil
        } catch {
            databaseMessage = error.localizedDescription
        }
    }


    func exportDatabase(named name: String, to destination: String) async {
        do {
            try await databaseManager.export(name: name, destination: destination, xamppRoot: environmentReport.xamppRoot)
            databaseMessage = "Database \(name) exported."
        } catch {
            databaseMessage = error.localizedDescription
        }
    }

    func importDatabase(named name: String, from file: String) async {
        do {
            try await databaseManager.importSQL(file: file, database: name, xamppRoot: environmentReport.xamppRoot)
            databaseMessage = "SQL imported into \(name)."
            await refreshDatabases()
        } catch {
            databaseMessage = error.localizedDescription
        }
    }

    func createDatabase(named name: String) async -> Bool {
        do {
            try await databaseManager.create(name: name, xamppRoot: environmentReport.xamppRoot)
            databaseMessage = "Database \(name) created."
            await refreshDatabases()
            return true
        } catch {
            databaseMessage = error.localizedDescription
            return false
        }
    }

    func deleteDatabase(named name: String) async {
        do {
            try await databaseManager.drop(name: name, xamppRoot: environmentReport.xamppRoot)
            databaseMessage = "Database \(name) deleted."
            await refreshDatabases()
        } catch {
            databaseMessage = error.localizedDescription
        }
    }

    func regenerateHTTPS(_ project: LocalProject) async {
        serviceActionMessage = "Regenerating HTTPS for \(project.name)…"
        do {
            try await projectEngine.regenerateHTTPS(project: project, xamppRoot: environmentReport.xamppRoot)
            serviceActionMessage = "HTTPS regenerated for \(project.primaryDomain)."
            await refreshCertificates()
            await runDoctor(project)
        } catch {
            serviceActionMessage = "HTTPS: \(error.localizedDescription)"
        }
    }

    func refreshCertificates() async {
        certificateEnvironment = await certificateInspector.environment()
        var values: [ProjectCertificateStatus] = []
        for project in projects {
            values.append(await certificateInspector.project(project))
        }
        projectCertificates = values
    }

    func refreshLogs() async {
        runtimeLogs = await runtimeLogReader.read(xamppRoot: environmentReport.xamppRoot)
    }

    func refreshRuntimeStatuses() async {
        runtimeStatuses = await runtimeManager.allStatuses(xamppRoot: environmentReport.xamppRoot)
        certificateEnvironment = await certificateInspector.environment()
        var certificateValues: [ProjectCertificateStatus] = []
        for project in projects {
            certificateValues.append(await certificateInspector.project(project))
        }
        projectCertificates = certificateValues
    }

    func controlRuntime(_ service: RuntimeService, action: String) async {
        guard runtimeActionService == nil else { return }
        runtimeActionService = service
        serviceActionMessage = "\(action.capitalized) \(service.rawValue)…"
        defer { runtimeActionService = nil }

        do {
            switch action {
            case "start":
                try await runtimeManager.start(service, xamppRoot: environmentReport.xamppRoot)
            case "stop":
                try await runtimeManager.stop(service, xamppRoot: environmentReport.xamppRoot)
            default:
                try await runtimeManager.restart(service, xamppRoot: environmentReport.xamppRoot)
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            await refreshRuntimeStatuses()
            if let status = runtimeStatuses.first(where: { $0.service == service }) {
                serviceActionMessage = "\(service.rawValue): \(status.running ? "running" : "stopped")."
            }
        } catch {
            serviceActionMessage = "\(service.rawValue): \(error.localizedDescription)"
            await refreshRuntimeStatuses()
        }
    }

    func runDoctor(_ project: LocalProject) async {
        guard doctorProjectID == nil else { return }
        doctorProjectID = project.id
        doctorReport = nil
        defer { doctorProjectID = nil }
        let report = await doctorService.inspect(project: project, xamppRoot: environmentReport.xamppRoot)
        doctorReport = report
        doctorReports[project.rootPath] = report
    }

    func runAllDoctors() async {
        guard !isRunningAllDoctors else { return }
        isRunningAllDoctors = true
        defer { isRunningAllDoctors = false }

        var reports: [String: ProjectDoctorReport] = [:]
        for project in projects {
            let report = await doctorService.inspect(
                project: project,
                xamppRoot: environmentReport.xamppRoot
            )
            reports[project.rootPath] = report
        }
        doctorReports = reports
    }

    func refreshProjects() {
        projects = ProjectDiscovery.discover(in: projectsRoot)
    }

    func adoptProject(_ project: LocalProject) async {
        guard adoptingProjectID == nil else { return }
        adoptingProjectID = project.id
        adoptionMessage = nil
        defer { adoptingProjectID = nil }
        do {
            let result = try await projectEngine.integrate(
                project: project,
                xamppRoot: environmentReport.xamppRoot
            )
            refreshProjects()
            if result.warnings.isEmpty {
                adoptionMessage = "\(project.name) is now managed by CodeLab: .lab, HTTPS, database, Apache and Git were checked/configured."
            } else {
                adoptionMessage = "\(project.name) was integrated with warnings: " + result.warnings.joined(separator: " | ")
            }
        } catch {
            adoptionMessage = "Could not integrate \(project.name): \(error.localizedDescription)"
        }
    }

    func refreshEnvironment() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }
        environmentReport = await environmentScanner.scan()
        projects = ProjectDiscovery.discover(in: projectsRoot)
        runtimeStatuses = await runtimeManager.allStatuses(xamppRoot: environmentReport.xamppRoot)
    }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case projects = "Projects"
    case databases = "Databases"
    case services = "Services"
    case certificates = "Certificates SSL"
    case domains = "Domains"
    case templates = "Templates"
    case git = "Git"
    case diagnostics = "Diagnostics"
    case logs = "Logs"
    case terminal = "Terminal"
    case vscode = "VS Code"
    case settings = "Settings"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .dashboard: "house.fill"
        case .projects: "folder"
        case .databases: "cylinder.split.1x2"
        case .services: "server.rack"
        case .certificates: "checkmark.shield"
        case .domains: "network"
        case .templates: "shippingbox"
        case .git: "point.3.connected.trianglepath.dotted"
        case .diagnostics: "stethoscope"
        case .logs: "doc.text"
        case .terminal: "terminal"
        case .vscode: "chevron.left.forwardslash.chevron.right"
        case .settings: "gearshape"
        }
    }
}
