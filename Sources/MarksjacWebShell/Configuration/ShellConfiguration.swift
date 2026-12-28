import Foundation

/// The contents of an app's bundled `shell.json`.
///
/// Configuration is bundled, never fetched: it decides which hosts the app will
/// load and where credentials go, so it has to be covered by the app's code
/// signature rather than something an attacker on the network could alter.
public struct ShellConfiguration: Equatable {
    public static let supportedSchemaVersion = 1
    public static let defaultFileName = "shell"

    public let branding: Branding
    public let start: StartConfiguration

    public struct StartConfiguration: Codable, Equatable {
        /// The `ShellPlugin.id` that provides the app's first screen.
        public let plugin: String
        /// The plugin's own settings, decoded by the plugin.
        public let settings: JSONValue
    }

    private struct File: Decodable {
        let schemaVersion: Int
        let branding: Branding
        let start: StartConfiguration
    }

    public static func load(named name: String = defaultFileName, bundle: Bundle = .main) throws -> ShellConfiguration {
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            throw ShellConfigurationError.missingFile("\(name).json")
        }
        return try decode(Data(contentsOf: url))
    }

    public static func decode(_ data: Data) throws -> ShellConfiguration {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw ShellConfigurationError.invalid(describe(error))
        }
        guard file.schemaVersion == supportedSchemaVersion else {
            throw ShellConfigurationError.unsupportedSchemaVersion(file.schemaVersion)
        }
        try file.branding.validate()
        return ShellConfiguration(branding: file.branding, start: file.start)
    }

    /// Decodes the start plugin's settings block into the plugin's own type.
    public func startSettings<T: Decodable>(as type: T.Type) throws -> T {
        do {
            return try start.settings.decode(as: type)
        } catch let error as ShellConfigurationError {
            throw error
        } catch {
            throw ShellConfigurationError.invalid("start.settings: \(Self.describe(error))")
        }
    }

    static func describe(_ error: Error) -> String {
        guard let decodingError = error as? DecodingError else { return error.localizedDescription }
        switch decodingError {
        case .keyNotFound(let key, let context):
            return "missing key '\(path(context.codingPath + [key]))'"
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            return "\(path(context.codingPath)): \(context.debugDescription)"
        @unknown default:
            return decodingError.localizedDescription
        }
    }

    private static func path(_ keys: [CodingKey]) -> String {
        keys.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
    }
}

public enum ShellConfigurationError: Error, Equatable, CustomStringConvertible {
    case missingFile(String)
    case invalid(String)
    case unsupportedSchemaVersion(Int)
    case unknownPlugin(String)

    public var description: String {
        switch self {
        case .missingFile(let name): return "The app bundle does not contain \(name)."
        case .invalid(let detail): return "The app configuration is invalid: \(detail)."
        case .unsupportedSchemaVersion(let version): return "Configuration schema version \(version) is not supported."
        case .unknownPlugin(let id): return "No plugin named '\(id)' is registered in this app."
        }
    }
}
