import Foundation
import CoreXLSX

enum SpreadsheetError: LocalizedError {
    case unsupported(String)
    case unreadable(String)
    case empty

    var errorDescription: String? {
        switch self {
        case .unsupported(let ext):
            return String(localized: "Formato .\(ext) não suportado. Use .xlsx ou .csv (no Numbers: Arquivo > Exportar para > Excel).")
        case .unreadable(let detail):
            return String(localized: "Não consegui ler a planilha: \(detail)")
        case .empty:
            return String(localized: "A planilha está vazia.")
        }
    }
}

/// Lê .xlsx ou .csv e devolve as linhas como texto, uma coluna por posição.
enum SpreadsheetReader {
    static func readRows(from url: URL) throws -> [[String]] {
        let ext = url.pathExtension.lowercased()
        let rows: [[String]]
        switch ext {
        case "xlsx":
            rows = try readXLSX(url)
        case "csv", "txt", "tsv":
            rows = try readCSV(url)
        default:
            throw SpreadsheetError.unsupported(ext)
        }
        guard rows.contains(where: { row in row.contains { cell in !cell.trimmingCharacters(in: .whitespaces).isEmpty } }) else {
            throw SpreadsheetError.empty
        }
        return rows
    }

    // MARK: - XLSX

    private static func readXLSX(_ url: URL) throws -> [[String]] {
        guard let file = XLSXFile(filepath: url.path) else {
            throw SpreadsheetError.unreadable(String(localized: "o arquivo .xlsx não abriu."))
        }
        let shared = try file.parseSharedStrings()

        // Usa a aba "Treinos" se existir; senão, a primeira aba.
        var chosenPath: String?
        for workbook in try file.parseWorkbooks() {
            for entry in try file.parseWorksheetPathsAndNames(workbook: workbook) {
                if chosenPath == nil { chosenPath = entry.path }
                if let name = entry.name, TextNorm.key(name) == "treinos" {
                    chosenPath = entry.path
                }
            }
        }
        guard let path = chosenPath else { throw SpreadsheetError.empty }

        let worksheet = try file.parseWorksheet(at: path)
        var rows: [[String]] = []
        var lastRowNumber: UInt = 0

        for row in worksheet.data?.rows ?? [] {
            // Preserva linhas vazias para que o número da linha nos avisos bata com o Excel.
            while lastRowNumber + 1 < row.reference {
                rows.append([])
                lastRowNumber += 1
            }
            lastRowNumber = row.reference

            var values: [String] = []
            for cell in row.cells {
                let column = columnIndex(cell.reference.column.value)
                let text = cellText(cell, shared: shared)
                while values.count <= column { values.append("") }
                values[column] = text
            }
            rows.append(values)
        }
        return rows
    }

    private static func cellText(_ cell: Cell, shared: SharedStrings?) -> String {
        if cell.type == .sharedString,
           let shared,
           let index = cell.value.flatMap(Int.init),
           index >= 0, index < shared.items.count {
            let item = shared.items[index]
            if let text = item.text { return text }
            return item.richText.compactMap { $0.text }.joined()
        }
        if let inline = cell.inlineString?.text { return inline }
        return cell.value ?? ""
    }

    /// "A" -> 0, "B" -> 1, "AA" -> 26
    private static func columnIndex(_ letters: String) -> Int {
        var result = 0
        for scalar in letters.uppercased().unicodeScalars {
            let v = Int(scalar.value) - 64
            guard v >= 1 && v <= 26 else { continue }
            result = result * 26 + v
        }
        return max(0, result - 1)
    }

    // MARK: - CSV

    private static func readCSV(_ url: URL) throws -> [[String]] {
        let data = try Data(contentsOf: url)
        guard let raw = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .windowsCP1252) else {
            throw SpreadsheetError.unreadable(String(localized: "codificação de texto desconhecida."))
        }
        let text = raw.replacingOccurrences(of: "\u{FEFF}", with: "")
        let firstLine = text.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? ""
        let candidates: [Character] = [";", ",", "\t"]
        let counts: [(Character, Int)] = candidates.map { d in (d, firstLine.filter { ch in ch == d }.count) }
        let delimiter = counts.max { $0.1 < $1.1 }?.0 ?? ";"
        return parseCSV(text, delimiter: delimiter)
    }

    static func parseCSV(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else if c == "\"" {
                inQuotes = true
            } else if c == delimiter {
                row.append(field)
                field = ""
            } else if c.isNewline {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}

/// Normalização de texto: minúsculas, sem acento, sem parênteses, espaços simples.
enum TextNorm {
    static func key(_ s: String) -> String {
        var t = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
        // remove trechos entre parênteses, ex.: "Ritmo rápido (min/km)"
        while let open = t.firstIndex(of: "("), let close = t[open...].firstIndex(of: ")") {
            t.removeSubrange(open...close)
        }
        let parts = t.split(whereSeparator: { $0.isWhitespace })
        return parts.joined(separator: " ")
    }
}
