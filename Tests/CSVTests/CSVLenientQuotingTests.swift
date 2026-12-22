import CSV
import Foundation
import Testing

@Suite("CSV Lenient Quoting & Preamble")
struct CSVLenientQuotingTests {
    private struct StationRow: Decodable, Equatable {
        let idImpianto: String
        let gestore: String
        let bandiera: String
        let comune: String
    }

    @Test("lenientLineScoped recovers from unclosed leading quotes without swallowing rows")
    func lenientLineScopedRecovers() throws {
        // Real-world Italy MIMIT Osservaprezzi structure with 1 preamble line and an unclosed leading quote.
        let sample = """
            Estrazione del 2026-12-21
            idImpianto|gestore|bandiera|comune
            46593|"MEGA SERVICE S.A.S. DI TERMINI MICHELE &C .|Q8|CAMPOBELLO DI LICATA
            5511|"IP SERVICES S.R.L."|Api-Ip|CASALE MONFERRATO
            59183|ENIMOOV S.P.A.|Agip Eni|AGRIGENTO
            """

        var config = CSVDecoder.Configuration(
            delimiter: "|",
            hasHeaders: true,
            parsingMode: .lenient,
            quotingStrategy: .lenientLineScoped,
            skipLeadingLines: 1,
        )
        config.trimWhitespace = true

        let rows = try CSVDecoder(configuration: config).decode([StationRow].self, from: Data(sample.utf8))
        #expect(rows.count == 3)
        #expect(rows[0].idImpianto == "46593")
        #expect(rows[0].bandiera == "Q8")
        #expect(
            rows[1]
                == StationRow(
                    idImpianto: "5511", gestore: "IP SERVICES S.R.L.", bandiera: "Api-Ip", comune: "CASALE MONFERRATO"))
        #expect(
            rows[2]
                == StationRow(idImpianto: "59183", gestore: "ENIMOOV S.P.A.", bandiera: "Agip Eni", comune: "AGRIGENTO")
        )
    }

    @Test("disabled quoting treats every double quote as a literal byte")
    func disabledQuoting() throws {
        let sample = """
            id|name|brand
            1|"UNCLOSED|Q8
            2|"QUOTED"|Eni
            """
        let rows = CSVParser.parse(data: Data(sample.utf8), delimiter: UInt8(ascii: "|"), quotingStrategy: .disabled) {
            parser in
            parser.map { row in (0..<row.count).compactMap { row.string(at: $0) } }
        }
        #expect(rows.count == 3)
        #expect(rows[1] == ["1", "\"UNCLOSED", "Q8"])
        #expect(rows[2] == ["2", "\"QUOTED\"", "Eni"])
    }
}
