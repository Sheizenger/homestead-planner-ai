import Foundation

/// A spreadsheet file, as every spreadsheet program opens it: sheets with a
/// heading, text, numbers that are numbers, and sums that are worked out again
/// when somebody puts their own figure in.
struct Workbook {
    enum Cell: Equatable {
        case text(String)
        case number(Double, digits: Int = 0)
        /// `SUM` of the cells above it in this column, and what it comes to.
        case sum(Double)
        case empty
    }

    struct Sheet {
        var name: String
        var head: [String]
        var widths: [Double]
        var rows: [[Cell]]
        /// Under a rule, in bold.
        var total: [Cell]?
    }

    var sheets: [Sheet]

    func data() -> Data {
        let list = sheets.indices.map { $0 + 1 }
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n", main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let relations = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", package = "http://schemas.openxmlformats.org/package/2006"
        var taken: Set<String> = []
        let names = sheets.map { sheet -> String in
            var name = String(sheet.name.map { "[]:*?/\\".contains($0) ? " " : $0 }.prefix(31))
            while !taken.insert(name.lowercased()).inserted { name = String(name.prefix(29)) + " \(taken.count)" }
            return name
        }
        var files: [(String, String)] = [
            ("[Content_Types].xml", "<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>"
                + list.map { "<Override PartName=\"/xl/worksheets/sheet\($0).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" }.joined() + "</Types>"),
            ("_rels/.rels", "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(relations)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", "<workbook xmlns=\"\(main)\" xmlns:r=\"\(relations)\"><sheets>"
                + list.map { "<sheet name=\"\(Self.escape(names[$0 - 1]))\" sheetId=\"\($0)\" r:id=\"rId\($0)\"/>" }.joined() + "</sheets><calcPr fullCalcOnLoad=\"1\"/></workbook>"),
            ("xl/_rels/workbook.xml.rels", "<Relationships xmlns=\"\(package)/relationships\">"
                + list.map { "<Relationship Id=\"rId\($0)\" Type=\"\(relations)/worksheet\" Target=\"worksheets/sheet\($0).xml\"/>" }.joined()
                + "<Relationship Id=\"rId\(sheets.count + 1)\" Type=\"\(relations)/styles\" Target=\"styles.xml\"/></Relationships>"),
            // Plain, whole, one digit, two digits, and each of them in bold.
            ("xl/styles.xml", "<styleSheet xmlns=\"\(main)\"><fonts count=\"2\"><font><sz val=\"12\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"12\"/><name val=\"Calibri\"/></font></fonts><fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills><borders count=\"2\"><border/><border><top style=\"thin\"/></border></borders><cellStyleXfs count=\"1\"><xf/></cellStyleXfs><cellXfs count=\"8\">"
                + [0, 1].flatMap { bold in [0, 3, 164, 4].map { "<xf numFmtId=\"\($0)\" fontId=\"\(bold)\" borderId=\"\(bold)\" xfId=\"0\" applyNumberFormat=\"1\" applyFont=\"1\" applyBorder=\"1\"/>" } }.joined()
                + "</cellXfs></styleSheet>"),
        ]
        files[4].1 = files[4].1.replacingOccurrences(of: "<fonts count", with: "<numFmts count=\"1\"><numFmt numFmtId=\"164\" formatCode=\"#,##0.0\"/></numFmts><fonts count")
        for (index, sheet) in sheets.enumerated() { files.append(("xl/worksheets/sheet\(index + 1).xml", Self.page(sheet, main))) }
        return Zip.stored(files.map { ($0.0, Array((xml + $0.1).utf8)) })
    }

    private static func page(_ sheet: Sheet, _ main: String) -> String {
        func row(_ number: Int, _ cells: [Cell], bold: Bool) -> String {
            "<row r=\"\(number)\">" + cells.enumerated().map { index, cell in
                let letter = self.letter(index), place = letter + "\(number)", base = bold ? 4 : 0
                switch cell {
                case .empty: return ""
                case let .text(text): return "<c r=\"\(place)\" s=\"\(base)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(text))</t></is></c>"
                case let .number(value, digits): return "<c r=\"\(place)\" s=\"\(base + 1 + min(2, max(0, digits)))\"><v>\(figure(value))</v></c>"
                case let .sum(value): return "<c r=\"\(place)\" s=\"\(base + 1)\"><f>SUM(\(letter)2:\(letter)\(number - 1))</f><v>\(figure(value))</v></c>"
                }
            }.joined() + "</row>"
        }
        var rows = [row(1, sheet.head.map { .text($0) }, bold: true)]
        for (index, cells) in sheet.rows.enumerated() { rows.append(row(index + 2, cells, bold: false)) }
        if let total = sheet.total { rows.append(row(sheet.rows.count + 2, total, bold: true)) }
        return "<worksheet xmlns=\"\(main)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>"
            + sheet.widths.enumerated().map { "<col min=\"\($0 + 1)\" max=\"\($0 + 1)\" width=\"\($1)\" customWidth=\"1\"/>" }.joined()
            + "</cols><sheetData>" + rows.joined() + "</sheetData></worksheet>"
    }

    /// No sheet here has more than twenty-six of them.
    private static func letter(_ i: Int) -> String { String(UnicodeScalar(UInt8(65 + min(25, i)))) }
    private static func figure(_ value: Double) -> String { value.isFinite ? "\((value * 1_000).rounded() / 1_000)" : "0" }

    static func escape(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 32 || $0 == "\n" || $0 == "\t" }))
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// An archive with its files as they are. `Unzip` reads them, this writes.
enum Zip {
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }

    static func checksum(_ bytes: [UInt8]) -> UInt32 { ~bytes.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) } }

    static func stored(_ files: [(name: String, bytes: [UInt8])]) -> Data {
        var out: [UInt8] = [], list: [UInt8] = []
        func put(_ value: Int, _ n: Int, in bytes: inout [UInt8]) { for i in 0..<n { bytes.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        for (name, bytes) in files {
            let start = out.count, title = Array(name.utf8)
            // Version, names in UTF-8, stored, the first of January 1980.
            var head: [UInt8] = []
            for (value, n) in [(20, 2), (0x800, 2), (0, 2), (0, 2), (0x21, 2), (Int(checksum(bytes)), 4), (bytes.count, 4), (bytes.count, 4), (title.count, 2), (0, 2)] { put(value, n, in: &head) }
            put(0x0403_4B50, 4, in: &out); out += head + title + bytes
            put(0x0201_4B50, 4, in: &list); put(20, 2, in: &list); list += head
            for (value, n) in [(0, 2), (0, 2), (0, 2), (0, 4), (start, 4)] { put(value, n, in: &list) }
            list += title
        }
        let start = out.count
        out += list
        for (value, n) in [(0x0605_4B50, 4), (0, 2), (0, 2), (files.count, 2), (files.count, 2), (list.count, 4), (start, 4), (0, 2)] { put(value, n, in: &out) }
        return Data(out)
    }
}
