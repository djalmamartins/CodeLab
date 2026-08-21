import Foundation

public enum ProjectTemplateKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case empty = "Empty Project"
    case php = "Basic PHP"
    case organic = "Organic UI"
    case movesOS = "MovesOS"
    case api = "PHP API"

    public var id: String { rawValue }

    public var slug: String {
        switch self {
        case .empty: "empty"
        case .php: "php"
        case .organic: "organic"
        case .movesOS: "movesos"
        case .api: "api"
        }
    }

    public var detail: String {
        switch self {
        case .empty: "Minimal PHP entry point and public assets."
        case .php: "PHP starter with source, public and storage."
        case .organic: "Organic-ready frontend structure with CSS/JS assets."
        case .movesOS: "MovesOS-oriented source/public/storage structure."
        case .api: "PHP REST API starter with JSON response."
        }
    }
}
