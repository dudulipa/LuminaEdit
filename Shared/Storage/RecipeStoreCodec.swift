import Foundation

/// Versioned envelope for durable JSON persistence across weekly sideload updates.
public struct StoreEnvelope<Payload: Codable & Sendable>: Codable, Sendable {
    public static var currentSchemaVersion: Int { 1 }

    public var schemaVersion: Int
    public var savedAt: Date
    public var payload: Payload

    public init(schemaVersion: Int = 1, savedAt: Date = Date(), payload: Payload) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.payload = payload
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, savedAt, payload
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.savedAt = try c.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()
        self.payload = try c.decode(Payload.self, forKey: .payload)
    }
}

/// Array element that decodes to `nil` instead of failing the whole array: one damaged project must not hide the others.
public struct LossyElement<Value: Codable & Sendable>: Codable, Sendable {
    public let value: Value?

    public init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }

    public func encode(to encoder: Encoder) throws {
        try value?.encode(to: encoder)
    }
}

/// Centralized versioned & backward-compatible JSON codec for recipes and projects.
public struct RecipeStoreCodec: Sendable {
    public init() {}

    public func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public func encodeRecipe(_ recipe: EditRecipe) throws -> Data {
        try makeEncoder().encode(recipe)
    }

    public func decodeRecipe(from data: Data) throws -> EditRecipe {
        try makeDecoder().decode(EditRecipe.self, from: data).clamped()
    }

    public func encodeEnvelope<T: Codable & Sendable>(_ payload: T) throws -> Data {
        let envelope = StoreEnvelope(payload: payload)
        return try makeEncoder().encode(envelope)
    }

    /// Decodes either a versioned `StoreEnvelope<T>` or falls back cleanly to raw `T` JSON.
    public func decodeEnvelope<T: Codable & Sendable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = makeDecoder()
        if let wrapped = try? decoder.decode(StoreEnvelope<T>.self, from: data) {
            return wrapped.payload
        }
        return try decoder.decode(T.self, from: data)
    }
}
