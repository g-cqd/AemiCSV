import CSV
import Foundation
import Testing

@Suite("AemiCSV RawSpan coding")
struct RawSpanCodingTests {
    private struct Row: Codable, Equatable {
        let id: Int
        let name: String
        let active: Bool
    }

    @Test func `encode and decode CSV rows via RawSpan round-trip`() throws {
        let rows = [
            Row(id: 1, name: "alpha", active: true),
            Row(id: 2, name: "beta, \"quoted\"", active: false),
        ]
        let encoder = CSVEncoder()
        let decoder = CSVDecoder()
        let decoded = try encoder.encode(rows) { (span: RawSpan) throws -> [Row] in
            #expect(span.byteCount > 0)
            return try decoder.decode([Row].self, from: span)
        }
        #expect(decoded == rows)
    }

    @Test func `decode via RawSpan rejects malformed unclosed quote`() {
        let bad = Array("id,name,active\n1,\"unterminated,true\n".utf8)
        _ = bad.withUnsafeBytes { raw in
            #expect(throws: CSVDecodingError.self) {
                _ = try CSVDecoder().decode([Row].self, from: RawSpan(_unsafeBytes: raw))
            }
        }
    }
}
