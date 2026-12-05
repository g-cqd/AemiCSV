import Foundation

/// Single source of truth for per-row RFC 4180 structural validation across sync, streaming, and parallel decoders.
enum CSVRowValidation {
    /// Validates `row` against `configuration` and an inferred column count (established from row 1 when
    /// `parsingMode == .strict` and `expectedFieldCount == nil`).
    static func validate(
        _ row: CSVRowView,
        rowIndex: Int,
        configuration: CSVDecoder.Configuration,
        inferredFieldCount: inout Int?
    ) throws {
        if row.hasUnterminatedQuote {
            throw CSVDecodingError.parsingError("Unterminated quoted field", line: rowIndex, column: nil)
        }
        let isStrict = configuration.parsingMode == .strict
        if isStrict, row.hasQuoteInUnquotedField {
            throw CSVDecodingError.parsingError(
                "Quote character in unquoted field (RFC 4180 violation)",
                line: rowIndex,
                column: nil
            )
        }
        // Explicit `expectedFieldCount` expresses caller intent in both strict and lenient modes.
        if let expected = configuration.expectedFieldCount {
            if row.count != expected {
                throw CSVDecodingError.parsingError(
                    "Expected \(expected) fields but found \(row.count)",
                    line: rowIndex,
                    column: nil
                )
            }
        } else if isStrict {
            if let inferred = inferredFieldCount {
                if row.count != inferred {
                    throw CSVDecodingError.parsingError(
                        "Expected \(inferred) fields but found \(row.count)",
                        line: rowIndex,
                        column: nil
                    )
                }
            } else {
                inferredFieldCount = row.count
            }
        }
    }
}
