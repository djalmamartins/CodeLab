import Foundation

public enum CodeLabError: LocalizedError, Equatable {
    case invalidProjectName(String)
    case projectAlreadyExists(String)
    case folderNotEmpty(String)
    case folderMissing(String)
    case outsideProjectsRoot(folder: String, root: String)
    case invalidPath(String)
    case toolMissing(String)
    case dockerUnavailable
    case apacheConfigInvalid(String)
    case commandFailed(String)
    case containerNameTaken(name: String, owner: String)

    public var errorDescription: String? {
        switch self {
        case .invalidProjectName(let reason):
            return reason
        case .projectAlreadyExists(let name):
            return "Já existe um projeto chamado \(name)."
        case .folderNotEmpty(let path):
            return "A pasta \(path) já existe e não está vazia. Use \"Adotar pasta existente\" para registrar um projeto que já existe."
        case .folderMissing(let path):
            return "A pasta \(path) não existe."
        case .outsideProjectsRoot(let folder, let root):
            return "A pasta \(folder) está fora de \(root), que é a pasta que o Docker enxerga. Escolha um local dentro dela ou mude essa pasta nos Ajustes."
        case .invalidPath(let path):
            return "O caminho \(path) tem caracteres que o Apache não aceita (aspas ou quebra de linha)."
        case .toolMissing(let tool):
            return "\(tool) não foi encontrado neste Mac."
        case .dockerUnavailable:
            return "O Docker não está rodando. Abra o Docker Desktop e tente de novo."
        case .apacheConfigInvalid(let output):
            return "O Apache recusou a configuração gerada, então nada foi alterado.\n\(output)"
        case .commandFailed(let output):
            return output
        case .containerNameTaken(let name, let owner):
            return "Já existe um container chamado \(name) no Docker (ambiente \(owner)). Escolha outro nome para o projeto."
        }
    }
}
