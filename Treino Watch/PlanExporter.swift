import Foundation

/// Gera um .csv no mesmo formato que o app importa, para compartilhar treinos
/// (WhatsApp, e-mail, AirDrop). Quem tem o SportOS Training abre o arquivo e importa direto.
enum PlanExporter {
    static func csv(for specs: [WorkoutSpec]) -> String {
        let rows = TreinoDTO.rows(specs.map { TreinoDTO(spec: $0) }, brazilianDates: true)
        return rows.map { row in row.map { escape($0) }.joined(separator: ";") }
            .joined(separator: "\r\n") + "\r\n"
    }

    /// Grava o .csv numa pasta temporária e devolve o endereço para o ShareLink.
    static func fileURL(for specs: [WorkoutSpec], name: String) throws -> URL {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let safeName = name.components(separatedBy: forbidden).joined(separator: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).csv")
        // O BOM faz o Excel abrir os acentos corretamente; o app ignora.
        try ("\u{FEFF}" + csv(for: specs)).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Calendário inteiro, para exportar em Você → Ajustes. Nil se não der para gravar.
    static func calendarFileURL(_ specs: [WorkoutSpec]) -> URL? {
        try? fileURL(for: specs, name: "Calendario SportOS Training")
    }

    private static func escape(_ value: String) -> String {
        guard value.contains(";") || value.contains("\"") || value.contains("\n") else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
