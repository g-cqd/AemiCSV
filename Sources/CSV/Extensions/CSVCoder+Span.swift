#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension CSVDecoder {
    /// Decodes rows from a borrowed `RawSpan` without forcing the caller to construct `Data`.
    public func decode<T: Decodable>(_ type: [T].Type, from span: RawSpan) throws -> [T] {
        // SAFETY: `raw` is valid for the duration of `withUnsafeBytes` and copied into `Data`.
        let data = span.withUnsafeBytes { raw in unsafe Data(raw) }
        return try decode(type, from: data)
    }

    /// Decodes rows from a borrowed `RawSpan`, inferring the element type from context.
    public func decode<T: Decodable>(from span: RawSpan) throws -> [T] {
        try decode([T].self, from: span)
    }
}

extension CSVEncoder {
    /// Encodes `rows` and hands the UTF-8 CSV bytes to `body` as a borrowed `RawSpan`.
    public func encode<T: Encodable, R>(_ rows: [T], into body: (RawSpan) throws -> R) throws -> R {
        let data = try encode(rows)
        // SAFETY: `raw` is borrowed for the synchronous lifetime of `body`.
        return try unsafe data.withUnsafeBytes { raw in
            try unsafe body(RawSpan(_unsafeBytes: raw))
        }
    }
}
