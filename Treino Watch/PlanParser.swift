import Foundation

/// Converte as linhas da planilha em treinos.
///
/// Colunas reconhecidas (ordem livre, acentos e maiúsculas tanto faz):
/// Treino | Data | Hora | Atividade | Etapa | Meta | Ritmo rápido | Ritmo lento | Bloco | Repetições
/// Atividade é opcional: vazio ou "Corrida" = corrida; "Musculação" = treino de força (etapas opcionais).
enum PlanParser {
    enum Column: Hashable {
        case name, date, time, activity, kind, goal, fast, slow, block, reps, notes, location
    }

    static let aliases: [Column: [String]] = [
        .name: ["treino", "nome", "nome do treino", "workout"],
        .date: ["data", "dia", "date"],
        .time: ["hora", "horario", "time"],
        .activity: ["atividade", "modalidade", "esporte", "activity"],
        .kind: ["etapa", "tipo", "tipo de etapa", "step"],
        .goal: ["meta", "objetivo", "distancia/tempo", "duracao", "goal", "target"],
        .fast: ["ritmo rapido", "limite rapido", "pace rapido", "ritmo min", "ritmo minimo", "fast pace", "pace fast", "min pace"],
        .slow: ["ritmo lento", "limite lento", "pace lento", "ritmo max", "ritmo maximo", "slow pace", "pace slow", "max pace"],
        .block: ["bloco", "block", "grupo"],
        .reps: ["repeticoes", "repeticao", "reps", "series", "vezes", "repetitions", "repeats"],
        .notes: ["notas", "observacoes", "observacao", "obs", "descricao", "exercicios", "notes", "description"],
        .location: ["local", "ambiente", "onde", "location", "where"],
    ]

    static func parse(rows: [[String]]) -> ParseResult {
        guard let header = findHeader(in: rows) else {
            return ParseResult(workouts: [], issues: [
                ParseIssue(row: nil, message: String(localized: "Não encontrei o cabeçalho. A planilha precisa ter pelo menos as colunas 'Etapa' e 'Meta'."))
            ])
        }
        let headerIndex = header.0
        let columns = header.1

        var issues: [ParseIssue] = []
        var workouts: [WorkoutSpec] = []

        func value(_ row: [String], _ col: Column) -> String {
            guard let idx = columns[col], idx < row.count else { return "" }
            return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for index in (headerIndex + 1)..<rows.count {
            let row = rows[index]
            let line = index + 1
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }

            // Treino: nome novo abre um treino; nome vazio continua o anterior.
            // O mesmo nome com outra data também abre um treino novo (ex.: "Leve 7 km" em dois dias).
            let name = value(row, .name)
            var startsNew = workouts.isEmpty
            if !startsNew && !name.isEmpty {
                let current = workouts[workouts.count - 1]
                if name != current.name {
                    startsNew = true
                } else if let rowDate = ValueParser.date(value(row, .date)), let currentDate = current.date,
                          rowDate.day != currentDate.day || rowDate.month != currentDate.month || rowDate.year != currentDate.year {
                    startsNew = true
                }
            }
            if startsNew {
                workouts.append(WorkoutSpec(name: name.isEmpty ? String(localized: "Treino importado") : name))
            }
            var workout = workouts.removeLast()
            defer { workouts.append(workout) }

            // Data e hora: vale a primeira linha do treino que tiver.
            if workout.date == nil {
                let dateText = value(row, .date)
                if !dateText.isEmpty {
                    if var comps = ValueParser.date(dateText) {
                        if let hm = ValueParser.timeOfDay(value(row, .time)) {
                            comps.hour = hm.0
                            comps.minute = hm.1
                        }
                        workout.date = comps
                    } else {
                        issues.append(ParseIssue(row: line, message: String(localized: "Data '\(dateText)' não reconhecida. Use dd/mm/aaaa.")))
                    }
                }
            }

            // Observações: a primeira preenchida do treino
            let notesText = value(row, .notes)
            if !notesText.isEmpty && workout.notes == nil {
                workout.notes = notesText
            }

            // Atividade (corrida ou musculação)
            let activityText = value(row, .activity)
            if !activityText.isEmpty {
                if let activity = ValueParser.activity(activityText) {
                    workout.activity = activity
                } else {
                    issues.append(ParseIssue(row: line, message: String(localized: "Atividade '\(activityText)' não reconhecida. Use Corrida, Musculação ou Descanso; considerei Corrida.")))
                }
            }

            // Local da corrida: esteira ou ao ar livre (vazio = ao ar livre)
            if ValueParser.indoor(value(row, .location)) == true {
                workout.indoor = true
            }

            // Descanso não tem etapas: o resto da linha (além das observações) não conta.
            if workout.activity == .rest { continue }

            // Etapa (em musculação pode ficar vazia: vira uma etapa livre)
            let kindText = value(row, .kind)
            let parsedKind: StepKind? = (kindText.isEmpty && workout.activity == .strength)
                ? .work : ValueParser.kind(kindText)
            guard let kind = parsedKind else {
                issues.append(ParseIssue(row: line, message: kindText.isEmpty
                    ? String(localized: "Etapa vazia. Use Aquecimento, Esforço, Recuperação ou Desaquecimento.")
                    : String(localized: "Etapa '\(kindText)' não reconhecida. Use Aquecimento, Esforço, Recuperação ou Desaquecimento.")))
                continue
            }

            // Meta
            let goalText = value(row, .goal)
            guard let goal = ValueParser.goal(goalText) else {
                issues.append(ParseIssue(row: line, message: String(localized: "Meta '\(goalText)' não reconhecida. Exemplos: 4 km, 400 m, 10 min, 90 s, aberto.")))
                continue
            }

            // Ritmo
            var pace: PaceRange?
            let fastText = value(row, .fast)
            let slowText = value(row, .slow)
            let fast = ValueParser.pace(fastText)
            let slow = ValueParser.pace(slowText)
            if !fastText.isEmpty && fast == nil {
                issues.append(ParseIssue(row: line, message: String(localized: "Ritmo rápido '\(fastText)' inválido. Use min:seg, ex.: 5:35. Alerta ignorado.")))
            }
            if !slowText.isEmpty && slow == nil {
                issues.append(ParseIssue(row: line, message: String(localized: "Ritmo lento '\(slowText)' inválido. Use min:seg, ex.: 5:45. Alerta ignorado.")))
            }
            if fast != nil || slow != nil {
                var range = PaceRange(fastSecondsPerKm: fast, slowSecondsPerKm: slow)
                if let f = fast, let s = slow, f > s {
                    range = PaceRange(fastSecondsPerKm: s, slowSecondsPerKm: f)
                    issues.append(ParseIssue(row: line, message: String(localized: "Ritmo rápido e lento estavam invertidos; corrigi automaticamente.")))
                }
                pace = range
            }

            // Bloco e repetições
            let blockText = value(row, .block)
            let repsText = value(row, .reps)
            var reps = 1
            if !repsText.isEmpty {
                if let r = ValueParser.integer(repsText), r >= 1 {
                    reps = r
                } else {
                    issues.append(ParseIssue(row: line, message: String(localized: "Repetições '\(repsText)' inválidas; usei 1.")))
                }
            }

            let step = StepSpec(kind: kind, goal: goal, pace: pace,
                                blockKey: blockText.isEmpty ? nil : TextNorm.key(blockText),
                                repetitions: reps, sourceRow: line)

            switch kind {
            case .warmup:
                if workout.warmup != nil || !workout.blocks.isEmpty || workout.cooldown != nil {
                    issues.append(ParseIssue(row: line, message: String(localized: "O aquecimento precisa ser a primeira etapa e aparecer uma vez só. Linha ignorada.")))
                } else {
                    workout.warmup = step
                }
            case .cooldown:
                if workout.cooldown != nil {
                    issues.append(ParseIssue(row: line, message: String(localized: "Já existe um desaquecimento neste treino. Linha ignorada.")))
                } else {
                    workout.cooldown = step
                }
            case .work, .recovery:
                if workout.cooldown != nil {
                    issues.append(ParseIssue(row: line, message: String(localized: "Etapa depois do desaquecimento. O desaquecimento precisa ser a última. Linha ignorada.")))
                    continue
                }
                if let key = step.blockKey,
                   let last = workout.blocks.last,
                   last.key == key {
                    workout.blocks[workout.blocks.count - 1].steps.append(step)
                } else {
                    workout.blocks.append(BlockSpec(key: step.blockKey, steps: [step], iterations: reps))
                }
            }
        }

        // Sem coluna Data preenchida: tenta achar "dd/mm" no nome do treino.
        for i in workouts.indices where workouts[i].date == nil {
            workouts[i].date = ValueParser.dateInName(workouts[i].name)
        }
        // Tira do nome o prefixo de data ("Ter 10/11 · Leve 10 km" → "Leve 10 km"):
        // o calendário já mostra o dia, e o nome não fica errado se o treino for movido.
        for i in workouts.indices {
            workouts[i].name = ValueParser.nameWithoutDatePrefix(workouts[i].name)
        }

        // O app Exercício exige pelo menos uma etapa de esforço ou recuperação.
        var valid: [WorkoutSpec] = []
        for var workout in workouts {
            if workout.activity == .rest {
                // Descanso programado: sem etapas, nem para o relógio.
                workout.indoor = nil
                workout.warmup = nil
                workout.blocks = []
                workout.cooldown = nil
                valid.append(workout)
            } else if workout.blocks.isEmpty && workout.activity == .strength {
                // Musculação sem etapas: uma etapa livre, só para o treino aparecer com nome no relógio.
                let free = StepSpec(kind: .work, goal: .open, pace: nil, blockKey: nil, repetitions: 1, sourceRow: 0)
                workout.blocks = [BlockSpec(key: nil, steps: [free], iterations: 1)]
                valid.append(workout)
            } else if workout.blocks.isEmpty {
                issues.append(ParseIssue(row: nil, message: String(localized: "“\(workout.name)” não tem etapas de Esforço ou Recuperação. O Apple Watch exige ao menos uma; treino descartado.")))
            } else {
                valid.append(workout)
            }
        }
        return ParseResult(workouts: valid, issues: issues)
    }

    private static func findHeader(in rows: [[String]]) -> (Int, [Column: Int])? {
        for (i, row) in rows.prefix(15).enumerated() {
            var map: [Column: Int] = [:]
            for (col, cell) in row.enumerated() {
                let key = TextNorm.key(cell)
                guard !key.isEmpty else { continue }
                for (column, names) in aliases where map[column] == nil && names.contains(key) {
                    map[column] = col
                }
            }
            if map[.kind] != nil && map[.goal] != nil {
                return (i, map)
            }
        }
        return nil
    }
}

/// Interpreta os valores das células, tolerando o jeito que Excel e Numbers gravam.
enum ValueParser {
    static func kind(_ raw: String) -> StepKind? {
        let k = TextNorm.key(raw)
        guard !k.isEmpty else { return nil }
        // "desaquecimento" antes de "aquecimento", porque contém a palavra.
        if k.hasPrefix("desaquec") || k.hasPrefix("cool") || k.hasPrefix("volta a calma") { return .cooldown }
        if k.hasPrefix("aquec") || k.hasPrefix("warm") { return .warmup }
        if ["recup", "descanso", "trote", "recovery", "pausa", "caminhada"].contains(where: { k.hasPrefix($0) }) { return .recovery }
        if ["esforco", "treino", "tiro", "forte", "work", "intervalo", "ritmo", "bloco", "corrida"].contains(where: { k.hasPrefix($0) }) { return .work }
        return nil
    }

    static func activity(_ raw: String) -> ActivityKind? {
        let k = TextNorm.key(raw)
        if ["muscul", "forca", "academia", "strength", "peso", "funcional", "gym", "weights"].contains(where: { k.hasPrefix($0) }) { return .strength }
        if ["corrida", "correr", "run", "corr"].contains(where: { k.hasPrefix($0) }) { return .running }
        if ["descanso", "folga", "rest", "off", "repouso"].contains(where: { k.hasPrefix($0) }) { return .rest }
        return nil
    }

    /// Esteira (true), ao ar livre (false) ou não informado (nil).
    static func indoor(_ raw: String) -> Bool? {
        let k = TextNorm.key(raw)
        guard !k.isEmpty else { return nil }
        if ["esteira", "indoor", "treadmill", "interno", "coberto"].contains(where: { k.hasPrefix($0) }) { return true }
        return false
    }

    static func goal(_ raw: String) -> GoalSpec? {
        let s = TextNorm.key(raw).replacingOccurrences(of: ",", with: ".")
        if s.isEmpty || ["aberto", "livre", "open", "-"].contains(s) { return .open }

        // "1:30" ou "1:30:00" = tempo
        if s.contains(":") {
            let clock = s.filter { "0123456789:".contains($0) }
            if let seconds = clockSeconds(clock), seconds > 0 { return .time(seconds: seconds) }
            return nil
        }

        let numberPart = String(s.prefix(while: { "0123456789.".contains($0) }))
        guard let value = Double(numberPart), value > 0 else { return nil }
        let unit = s.dropFirst(numberPart.count).trimmingCharacters(in: .whitespaces)

        switch unit {
        case "":
            // Número sozinho: até 50 = km; acima disso = metros (ex.: 400).
            return .distance(meters: value <= 50 ? value * 1000 : value)
        case "km", "k", "quilometro", "quilometros":
            return .distance(meters: value * 1000)
        case "m", "metro", "metros", "mts":
            return .distance(meters: value)
        case "mi", "milha", "milhas":
            return .distance(meters: value * 1609.344)
        case "min", "mins", "minuto", "minutos", "'":
            return .time(seconds: value * 60)
        case "s", "seg", "segundo", "segundos", "sec", "\"":
            return .time(seconds: value)
        case "h", "hora", "horas":
            return .time(seconds: value * 3600)
        default:
            return nil
        }
    }

    /// Ritmo em segundos por km. Aceita "5:35", "5'35", "5:35/km" e o número que o Excel grava.
    static func pace(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        var seconds: Double?

        if !s.contains(":"), !s.contains("'"), let v = Double(s.replacingOccurrences(of: ",", with: ".")) {
            if v < 1 {
                // Excel guarda horários como fração do dia.
                seconds = (v * 86400).rounded()
            } else if v < 30 {
                // "5.5" = 5,5 min/km
                seconds = (v * 60).rounded()
            }
        } else {
            let unified = s.replacingOccurrences(of: "'", with: ":")
                .replacingOccurrences(of: "’", with: ":")
                .replacingOccurrences(of: "´", with: ":")
                .replacingOccurrences(of: "/km", with: "")
            let clock = String(unified.filter { "0123456789:".contains($0) })
                .trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            seconds = clockSeconds(clock)
        }

        guard var sec = seconds else { return nil }
        // Excel entende "5:35" como 5h35; nenhum ritmo passa de 1 h/km, então converte.
        if sec >= 3600 { sec /= 60 }
        guard sec >= 120, sec <= 1800 else { return nil }
        return sec
    }

    static func clockSeconds(_ s: String) -> Double? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        let n = parts.map { $0! }
        switch n.count {
        case 2: return Double(n[0] * 60 + n[1])
        case 3: return Double(n[0] * 3600 + n[1] * 60 + n[2])
        default: return nil
        }
    }

    static func integer(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if let i = Int(s) { return i }
        if let d = Double(s), d == d.rounded() { return Int(d) }
        let digits = s.filter(\.isNumber)
        return Int(digits)
    }

    /// Aceita dd/mm/aaaa, dd/mm/aa, dd/mm, aaaa-mm-dd e o número de série do Excel.
    static func date(_ raw: String) -> DateComponents? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!

        if let serial = Double(s.replacingOccurrences(of: ",", with: ".")), serial > 30000 {
            let date = Date(timeIntervalSince1970: (serial.rounded(.down) - 25569) * 86400)
            return utc.dateComponents([.year, .month, .day], from: date)
        }

        // Ignora uma hora colada na data ("08/11/2026 06:30").
        let datePart = String(s.split(separator: " ").first ?? "")
        let numbers = datePart.split(whereSeparator: { "/-.".contains($0) }).compactMap { Int($0) }

        var comps = DateComponents()
        if datePart.contains("-"), numbers.count == 3, numbers[0] > 31 {
            comps.year = numbers[0]; comps.month = numbers[1]; comps.day = numbers[2]
        } else if numbers.count == 3 {
            comps.day = numbers[0]; comps.month = numbers[1]
            comps.year = numbers[2] < 100 ? 2000 + numbers[2] : numbers[2]
        } else if numbers.count == 2 {
            comps.day = numbers[0]; comps.month = numbers[1]
            comps.year = Calendar.current.component(.year, from: Date())
        } else {
            return nil
        }
        guard let m = comps.month, (1...12).contains(m), let d = comps.day, (1...31).contains(d) else { return nil }
        return comps
    }

    /// Procura "dd/mm" (ou dd/mm/aaaa) no nome do treino, ex.: "Ter 10/11 · Limiar".
    /// Sem ano escrito, usa o ano atual; se a data ficar mais de 60 dias no passado,
    /// passa para o ano seguinte (planilha de dezembro com treinos de janeiro).
    static func dateInName(_ name: String) -> DateComponents? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?"#),
              let match = regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)),
              let range = Range(match.range, in: name),
              var comps = date(String(name[range])) else { return nil }
        if match.range(at: 3).location == NSNotFound {
            let cal = Calendar.current
            if let d = cal.date(from: comps),
               let limit = cal.date(byAdding: .day, value: -60, to: Date()),
               d < limit {
                comps.year = (comps.year ?? cal.component(.year, from: Date())) + 1
            }
        }
        return comps
    }

    /// "Ter 10/11 · Leve 10 km" → "Leve 10 km". Se sobrar vazio, mantém o original.
    static func nameWithoutDatePrefix(_ name: String) -> String {
        let pattern = #"^\s*(?:(?:seg|ter|qua|qui|sex|s[aá]b|dom)[a-zçá\-]*\.?\s*)?\d{1,2}/\d{1,2}(?:/\d{2,4})?\s*[·\-–:|]?\s*"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return name }
        let range = NSRange(name.startIndex..., in: name)
        let cleaned = regex.stringByReplacingMatches(in: name, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? name : cleaned
    }

    /// Hora do dia: "6:30", "06h30", "6h", ou fração do dia do Excel.
    static func timeOfDay(_ raw: String) -> (Int, Int)? {
        let s = TextNorm.key(raw)
        guard !s.isEmpty else { return nil }
        if !s.contains(":"), !s.contains("h"), let v = Double(s.replacingOccurrences(of: ",", with: ".")), v < 1 {
            let minutes = Int((v * 1440).rounded())
            return (minutes / 60 % 24, minutes % 60)
        }
        let parts = s.replacingOccurrences(of: "h", with: ":")
            .split(separator: ":")
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard let h = parts.first, (0...23).contains(h) else { return nil }
        let m = parts.count > 1 ? parts[1] : 0
        guard (0...59).contains(m) else { return nil }
        return (h, m)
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
