import Foundation

/// Simple local-only persistence for the prototype. The production data store will
/// move to a versioned SQLite schema once the raw WHOOP record model is verified.
public actor LocalJSONStore {
    private let directoryURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(directoryURL: URL? = nil) throws {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let base = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            self.directoryURL = base.appendingPathComponent("VITAL", isDirectory: true)
        }
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
    }

    public func save<T: Codable & Sendable>(_ value: T, key: String) throws {
        let url = fileURL(for: key)
        let data = try encoder.encode(value)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    public func load<T: Codable & Sendable>(_ type: T.Type, key: String) throws -> T? {
        let url = fileURL(for: key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decoder.decode(type, from: Data(contentsOf: url))
    }

    private func fileURL(for key: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let safeKey = String(String.UnicodeScalarView(key.unicodeScalars.map { scalar in
            allowed.contains(scalar) ? scalar : "_"
        }))
        let nonEmptyKey = safeKey.isEmpty ? "unnamed" : safeKey
        return directoryURL.appendingPathComponent("\(nonEmptyKey).json")
    }
}
