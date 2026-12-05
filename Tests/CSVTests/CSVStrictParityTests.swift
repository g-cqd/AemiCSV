import CSV
import Foundation
import Testing

@Suite("CSV Strict & Cross-Path Parity")
struct CSVStrictParityTests {
    private struct Pair: Codable, Sendable, Equatable {
        let a: String
        let b: String
    }

    @Test("Strict mode rejects ragged rows even when expectedFieldCount is nil (sync, stream, parallel)")
    func strictRejectsRaggedRowsWithoutExplicitExpectedCount() async throws {
        let csv = "a,b\n1,2\n3,4,5\n"
        let data = Data(csv.utf8)
        let decoder = CSVDecoder(configuration: .init(parsingMode: .strict))

        #expect(throws: CSVDecodingError.self) {
            _ = try decoder.decode([Pair].self, from: data)
        }
        await #expect(throws: CSVDecodingError.self) {
            for try await _ in decoder.decode(Pair.self, from: data) {}
        }
        await #expect(throws: CSVDecodingError.self) {
            _ = try await decoder.decodeParallel([Pair].self, from: data)
        }
    }

    @Test("Parallel decode enforces strict quotes, unterminated quotes, and expectedFieldCount")
    func parallelEnforcesStrictAndUnterminatedQuotes() async throws {
        let badQuote = Data("a,b\n1,bad\"quote\n".utf8)
        let strictDecoder = CSVDecoder(configuration: .init(parsingMode: .strict))
        await #expect(throws: CSVDecodingError.self) {
            _ = try await strictDecoder.decodeParallel([Pair].self, from: badQuote)
        }

        let unterminated = Data("a,b\n1,\"unclosed\n".utf8)
        let lenientDecoder = CSVDecoder(configuration: .init(parsingMode: .lenient))
        await #expect(throws: CSVDecodingError.self) {
            _ = try await lenientDecoder.decodeParallel([Pair].self, from: unterminated)
        }
    }

    @Test("expectedFieldCount is enforced in lenient mode across sync, stream, and parallel")
    func expectedFieldCountAppliesInLenientModeEverywhere() async throws {
        let csv = Data("a,b\n1,2\n3,4,5\n".utf8)
        let decoder = CSVDecoder(configuration: .init(parsingMode: .lenient, expectedFieldCount: 2))

        #expect(throws: CSVDecodingError.self) {
            _ = try decoder.decode([Pair].self, from: csv)
        }
        await #expect(throws: CSVDecodingError.self) {
            for try await _ in decoder.decode(Pair.self, from: csv) {}
        }
        await #expect(throws: CSVDecodingError.self) {
            _ = try await decoder.decodeParallel([Pair].self, from: csv)
        }
    }
}
