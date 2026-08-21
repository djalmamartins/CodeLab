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
    let networkManager = NetworkManager()
    let backupManager = BackupManager()
    @Published var adoptingProjectID: UUID?
    @Published var adoptionMessage: String?
    @Published var serviceActionMessage: String?
    @Published var isRestartingXAMPP = false
    @Published var gitActionProjectID: UUID?
    @Published var runtimeStatuses: [RuntimeServiceStatus] = []
    @Published var runtimeLastUpdatedAt = Date()
    @Published var isLiveMonitoring = false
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
    @Published var isSetupWizardPresented = false
    @Published var networkStatus = NetworkStatus(
        interfaceName: nil,
        localIPv4: nil,
        firewallEnabled: nil,
        wifiLikeNetwork: false
    )
    @Published var networkMessage: String?
    @Published var networkWorkingProjectID: UUID?
    @Published var networkListeningPorts: Set<Int> = []
    @Published var networkReachablePorts: Set<Int> = []
    @Published var backupSnapshots: [BackupSnapshot] = []
    @Published var backupMessage: String?
    @Published var backupWorking = false
    @Published var repairWorkingProjectID: UUID?
    @Published var repairResults: [String: ProjectRepairResult] = [:]
    @Published var repairMessage: String?

    init(environmentScanner: EnvironmentScanning = EnvironmentScanner()) {
        CodeLabPreferences.registerDefaults()
        self.environmentScanner = environmentScanner
        self.selectedTemplate = CodeLabPreferences.defaultTemplate
        self.isSetupWizardPresented = !CodeLabPreferences.setupCompleted
    }

    var effectiveXAMPPRoot: String? {
        CodeLabPreferences.xamppRootOverride
            ?? environmentReport.xamppRoot
            ?? XAMPPDetector.detectRoot()
    }

    var projectsRoot: String {
        if let custom = CodeLabPreferences.projectsRootOverride {
            return custom
        }
        if let xampp = effectiveXAMPPRoot {
            return "\(xampp)/htdocs"
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Sites").path
    }

    func completeSetupWizard() {
        CodeLabPreferences.setupCompleted = true
        isSetupWizardPresented = false
    }

    func openSetupWizard() {
        isSetupWizardPresented = true
    }

    func toolStatus(named name: String) -> ToolStatus? {
        environmentReport.tools.first {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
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
                xamppRoot: effectiveXAMPPRoot
            ) { step in
                self.projectCreationStep = step
                self.projectCreationMessage = step.rawValue + "…"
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
            try await runtimeManager.restart(.apache, xamppRoot: effectiveXAMPPRoot)
            try? await Task.sleep(nanoseconds: 700_000_000)

            try await runtimeManager.restart(.mariaDB, xamppRoot: effectiveXAMPPRoot)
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
                xamppRoot: effectiveXAMPPRoot
            )
            domainMessage = updated.subdomains.isEmpty
                ? "\(updated.primaryDomain) configured."
                : "\(updated.primaryDomain) + \(updated.subdomains.count) subdomain(s) validated and ready."
            refreshProjects()
            await refreshRuntimeStatuses()
        } catch {
            domainMessage = error.localizedDescription
        }
    }



    func refreshBackups() async {
        do {
            backupSnapshots = try backupManager.snapshots()
        } catch {
            backupMessage = "Backups: \(error.localizedDescription)"
        }
    }

    func createBackup(reason: String = "Manual backup", project: LocalProject? = nil) async {
        guard !backupWorking else { return }
        backupWorking = true
        defer { backupWorking = false }

        do {
            let snapshot = try backupManager.createSnapshot(
                reason: reason,
                project: project,
                xamppRoot: effectiveXAMPPRoot
            )
            try? backupManager.prune()
            backupMessage = "Backup created: \(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened))."
            await refreshBackups()
        } catch {
            backupMessage = "Backup: \(error.localizedDescription)"
        }
    }

    func restoreBackup(_ snapshot: BackupSnapshot) async {
        guard !backupWorking else { return }
        backupWorking = true
        defer { backupWorking = false }

        let project = snapshot.projectName.flatMap { name in
            projects.first { $0.name == name }
        }

        do {
            try backupManager.restore(
                snapshot,
                project: project,
                xamppRoot: effectiveXAMPPRoot
            )
            backupMessage = "Backup restored. Apache configuration should be reloaded before testing projects."
            await refreshBackups()
            await refreshEnvironment()
        } catch {
            backupMessage = "Restore: \(error.localizedDescription)"
        }
    }

    func deleteBackup(_ snapshot: BackupSnapshot) async {
        guard !backupWorking else { return }
        backupWorking = true
        defer { backupWorking = false }

        do {
            try backupManager.delete(snapshot)
            backupMessage = "Backup deleted."
            await refreshBackups()
        } catch {
            backupMessage = "Delete backup: \(error.localizedDescription)"
        }
    }

    func refreshNetworkStatus() async {
        networkStatus = await networkManager.inspect()

        var listening: Set<Int> = []
        var reachable: Set<Int> = []

        for project in projects where project.networkEnabled {
            guard let port = project.networkPort else { continue }

            if await networkManager.portIsListening(port) {
                listening.insert(port)

                if await networkManager.httpResponds(port) {
                    reachable.insert(port)
                }
            }
        }

        networkListeningPorts = listening
        networkReachablePorts = reachable
    }

    func setNetworkAccess(_ project: LocalProject, enabled: Bool) async {
        guard networkWorkingProjectID == nil else { return }
        networkWorkingProjectID = project.id
        defer { networkWorkingProjectID = nil }

        do {
            var port = project.networkPort

            if enabled && port == nil {
                port = await networkManager.suggestedPort(projects: projects)
            }

            if enabled && port == nil {
                networkMessage = "No free CodeLab LAN port was found between 8081 and 8999."
                return
            }

            let updated = try await projectEngine.updateNetwork(
                project: project,
                enabled: enabled,
                port: port,
                xamppRoot: effectiveXAMPPRoot
            )

            try? await Task.sleep(nanoseconds: 500_000_000)
            await refreshNetworkStatus()
            refreshProjects()

            if enabled, let ip = networkStatus.localIPv4, let port = updated.networkPort {
                let listening = networkListeningPorts.contains(port)
                let reachable = networkReachablePorts.contains(port)

                if reachable {
                    networkMessage = "LAN access ready: http://\(ip):\(port)"
                } else if listening {
                    networkMessage = "Apache is listening on port \(port), but the project did not return a successful HTTP response. Check the project log or .htaccess."
                } else {
                    networkMessage = "LAN VirtualHost was configured, but port \(port) is not listening yet. Check Apache and Firewall."
                }
            } else if enabled {
                networkMessage = "LAN access enabled, but no active LAN IPv4 address was detected."
            } else {
                networkMessage = "LAN access disabled for \(project.name)."
            }
        } catch {
            networkMessage = "Network: \(error.localizedDescription)"
        }
    }

    func lanURL(for project: LocalProject) -> String? {
        guard project.networkEnabled,
              let port = project.networkPort,
              let ip = networkStatus.localIPv4 else {
            return nil
        }
        return "http://\(ip):\(port)"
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
            databases = try await databaseManager.list(xamppRoot: effectiveXAMPPRoot)
            databaseMessage = nil
        } catch {
            databaseMessage = error.localizedDescription
        }
    }


    func exportDatabase(named name: String, to destination: String) async {
        do {
            try await databaseManager.export(name: name, destination: destination, xamppRoot: effectiveXAMPPRoot)
            databaseMessage = "Database \(name) exported."
        } catch {
            databaseMessage = error.localizedDescription
        }
    }

    func importDatabase(named name: String, from file: String) async {
        do {
            try await databaseManager.importSQL(file: file, database: name, xamppRoot: effectiveXAMPPRoot)
            databaseMessage = "SQL imported into \(name)."
            await refreshDatabases()
        } catch {
            databaseMessage = error.localizedDescription
        }
    }

    func createDatabase(named name: String) async -> Bool {
        do {
            try await databaseManager.create(name: name, xamppRoot: effectiveXAMPPRoot)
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
            try await databaseManager.drop(name: name, xamppRoot: effectiveXAMPPRoot)
            databaseMessage = "Database \(name) deleted."
            await refreshDatabases()
        } catch {
            databaseMessage = error.localizedDescription
        }
    }

    func regenerateHTTPS(_ project: LocalProject) async {
        serviceActionMessage = "Regenerating HTTPS for \(project.name)…"
        do {
            try await projectEngine.regenerateHTTPS(project: project, xamppRoot: effectiveXAMPPRoot)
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
        runtimeLogs = await runtimeLogReader.read(xamppRoot: effectiveXAMPPRoot)
    }

    func refreshRuntimeStatuses() async {
        await refreshRuntimeServiceStatusOnly()

        certificateEnvironment = await certificateInspector.environment()
        var certificateValues: [ProjectCertificateStatus] = []
        for project in projects {
            certificateValues.append(
                await certificateInspector.project(project)
            )
        }
        projectCertificates = certificateValues
    }

    private func refreshRuntimeServiceStatusOnly() async {
        runtimeStatuses = await runtimeManager.allStatuses(
            xamppRoot: effectiveXAMPPRoot
        )
        runtimeLastUpdatedAt = Date()
    }

    func runLiveEnvironmentMonitor() async {
        guard !isLiveMonitoring else { return }
        isLiveMonitoring = true
        defer { isLiveMonitoring = false }

        while !Task.isCancelled {
            await refreshRuntimeServiceStatusOnly()

            do {
                try await Task.sleep(
                    nanoseconds: 2_000_000_000
                )
            } catch {
                return
            }
        }
    }

    func controlRuntime(_ service: RuntimeService, action: String) async {
        guard runtimeActionService == nil else { return }
        runtimeActionService = service
        serviceActionMessage = "\(action.capitalized) \(service.rawValue)…"
        defer { runtimeActionService = nil }

        do {
            switch action {
            case "start":
                try await runtimeManager.start(service, xamppRoot: effectiveXAMPPRoot)
            case "stop":
                try await runtimeManager.stop(service, xamppRoot: effectiveXAMPPRoot)
            default:
                try await runtimeManager.restart(service, xamppRoot: effectiveXAMPPRoot)
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            await refreshRuntimeStatuses()
            if let status = runtimeStatuses.first(where: { $0.service == service }) {
                let expectedRunning = action != "stop"
                let reachedExpectedState = status.running == expectedRunning

                if status.hasConflict {
                    let ports = status.conflictingPorts
                        .map { ":\($0.port) \($0.processName ?? "occupied")" }
                        .joined(separator: " • ")

                    serviceActionMessage =
                        "\(service.rawValue) XAMPP: \(status.running ? "running" : "stopped"). "
                        + "Port conflict: \(ports)."
                } else if reachedExpectedState {
                    serviceActionMessage =
                        "\(service.rawValue) XAMPP is now \(status.running ? "running" : "stopped")."
                } else {
                    serviceActionMessage =
                        "\(service.rawValue) did not reach the requested state. Refresh Services and check the XAMPP log."
                }
            }
        } catch {
            serviceActionMessage = "\(service.rawValue): \(error.localizedDescription)"
            await refreshRuntimeStatuses()
        }
    }


    func repairProject(_ project: LocalProject) async {
        guard repairWorkingProjectID == nil else { return }
        repairWorkingProjectID = project.id
        repairMessage = "Repairing \(project.name)…"
        defer { repairWorkingProjectID = nil }

        do {
            let result = try await projectEngine.repair(
                project: project,
                xamppRoot: effectiveXAMPPRoot
            )
            repairResults[project.rootPath] = result
            refreshProjects()
            await refreshBackups()
            await refreshNetworkStatus()

            let refreshed = projects.first(where: { $0.name == result.project.name }) ?? result.project
            await runDoctor(refreshed)

            if result.failedCount == 0 {
                repairMessage = "Repair completed: \(result.succeededCount) actions applied."
            } else {
                repairMessage = "Repair completed with \(result.failedCount) unresolved action(s)."
            }
        } catch {
            repairMessage = "Repair: \(error.localizedDescription)"
        }
    }

    func runDoctor(_ project: LocalProject) async {
        guard doctorProjectID == nil else { return }
        doctorProjectID = project.id
        doctorReport = nil
        defer { doctorProjectID = nil }
        let report = await doctorService.inspect(project: project, xamppRoot: effectiveXAMPPRoot)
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
                xamppRoot: effectiveXAMPPRoot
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
                xamppRoot: effectiveXAMPPRoot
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
        runtimeStatuses = await runtimeManager.allStatuses(xamppRoot: effectiveXAMPPRoot)
        await refreshNetworkStatus()
    }
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case projects = "Projects"
    case databases = "Databases"
    case services = "Services"
    case certificates = "Certificates SSL"
    case domains = "Domains"
    case network = "Network"
    case backups = "Backups"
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
        case .network: "wifi"
        case .backups: "externaldrive.badge.timemachine"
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
