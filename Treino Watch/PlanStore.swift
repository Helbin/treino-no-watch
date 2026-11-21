import Foundation
import Observation
@preconcurrency import WorkoutKit

/// Situação de um treino do calendário em relação ao relógio.
enum SyncStatus: Equatable {
    case done              // feito (app Saúde ou marcado como concluído no relógio)
    case onWatch           // agendado no relógio, atualizado
    case pending           // dentro da janela, ainda não enviado
    case later(Date)       // entra no relógio a partir desta data
    case missed            // ficou para trás sem registro
    case notSynced         // sincronização desligada ou sem permissão
    case noDate
    case skipped           // a pessoa pulou o treino (com motivo)
    case rest              // descanso programado (não vai ao relógio)

    var label: String {
        switch self {
        case .done: return String(localized: "Feito")
        case .onWatch: return String(localized: "No relógio")
        case .pending: return String(localized: "Enviando…")
        case .later(let d): return String(localized: "Vai para o relógio em \(Fmt.format(d, "d/M"))")
        case .missed: return String(localized: "Não registrado")
        case .notSynced: return String(localized: "Fora do relógio")
        case .noDate: return String(localized: "Sem data")
        case .skipped: return String(localized: "Pulado")
        case .rest: return String(localized: "Descanso")
        }
    }

    /// Situação como vai para o servidor: texto fixo em português (é dado; não muda com o idioma do app).
    var code: String {
        switch self {
        case .done: return "Feito"
        case .onWatch: return "No relógio"
        case .pending: return "Enviando…"
        case .later(let d): return Self.laterPrefix + Fmt.fixed(d, "d/M")
        case .missed: return "Não registrado"
        case .notSynced: return "Fora do relógio"
        case .noDate: return "Sem data"
        case .skipped: return "Pulado"
        case .rest: return "Descanso"
        }
    }

    private static let laterPrefix = "Vai para o relógio em "

    /// Texto de tela para uma situação que veio do servidor (calendário de um aluno): DONE, ON_WATCH…
    static func label(forWire status: String) -> String {
        if status == "SCHEDULED" { return String(localized: "Agendado para o relógio") }
        return WireCodes.localStatus(wire: status).map { label(forCode: $0) } ?? status
    }

    /// Texto de tela para uma situação no vocabulário do aparelho.
    static func label(forCode code: String) -> String {
        switch code {
        case "Feito": return SyncStatus.done.label
        case "No relógio": return SyncStatus.onWatch.label
        case "Enviando…": return SyncStatus.pending.label
        case "Não registrado": return SyncStatus.missed.label
        case "Fora do relógio": return SyncStatus.notSynced.label
        case "Sem data": return SyncStatus.noDate.label
        case "Pulado", "Não vou fazer": return SyncStatus.skipped.label   // o segundo é o nome antigo
        default:
            guard code.hasPrefix(laterPrefix) else { return code }
            return String(localized: "Vai para o relógio em \(String(code.dropFirst(laterPrefix.count)))")
        }
    }

    var icon: String {
        switch self {
        case .done: return "checkmark.circle.fill"
        case .onWatch: return "applewatch"
        case .pending: return "arrow.triangle.2.circlepath"
        case .later: return "calendar.badge.clock"
        case .missed: return "xmark.circle"
        case .notSynced: return "applewatch.slash"
        case .noDate: return "questionmark.circle"
        case .skipped: return "minus.circle.fill"
        case .rest: return "bed.double.fill"
        }
    }
}

/// Importação aguardando confirmação (quando substitui treinos do calendário).
/// O que mudou no calendário vindo da nuvem (professor, Claude, painel web, outro aparelho).
struct CloudChanges {
    var added = 0
    var updated = 0
    var removed = 0
    var dates: [Date] = []

    var total: Int { added + updated + removed }

    mutating func merge(_ other: CloudChanges) {
        added += other.added
        updated += other.updated
        removed += other.removed
        dates += other.dates
    }

    /// "Seus treinos da semana foram atualizados: 1 novo, 2 alterados."
    var summary: String {
        let cal = Calendar.mondayFirst
        let now = Date()
        let scope: String
        if !dates.isEmpty, let week = cal.dateInterval(of: .weekOfYear, for: now),
           dates.allSatisfy({ week.contains($0) }) {
            scope = String(localized: "Seus treinos da semana foram atualizados")
        } else if !dates.isEmpty, let limit = cal.date(byAdding: .day, value: 31, to: cal.startOfDay(for: now)),
                  dates.allSatisfy({ $0 < limit }) {
            scope = String(localized: "Seus treinos do mês foram atualizados")
        } else {
            scope = String(localized: "Seus treinos foram atualizados")
        }
        var parts: [String] = []
        if added > 0 { parts.append(added == 1 ? String(localized: "1 novo") : String(localized: "\(added) novos")) }
        if updated > 0 { parts.append(updated == 1 ? String(localized: "1 alterado") : String(localized: "\(updated) alterados")) }
        if removed > 0 { parts.append(removed == 1 ? String(localized: "1 removido") : String(localized: "\(removed) removidos")) }
        let head = scope
        return parts.isEmpty ? head + "." : head + ": " + parts.joined(separator: ", ") + "."
    }
}

/// O que o servidor diz de um treino do calendário: quem prescreveu, se a pessoa pode ajustá-lo (treino de um
/// treinador) e o ajuste em vigor. `server` é a última versão que veio do servidor, para desfazer uma mudança.
struct WorkoutOrigin: Codable, Equatable {
    var author: WorkoutAuthor
    var adjustable: Bool
    var adjustment: WorkoutAdjustment?
    var server: WireWorkout?
}

struct PendingImport: Identifiable {
    struct Replacement: Identifiable {
        var id: UUID { incoming.id }
        let old: [WorkoutSpec]
        let incoming: WorkoutSpec
    }

    let id = UUID()
    let source: String
    let additions: [WorkoutSpec]
    let replacements: [Replacement]
    /// Treinos que já estão nos dias que recebem treino novo, de outra modalidade (ex.: força num dia que ganha um longão).
    /// Não são substituídos automaticamente, mas a pessoa vê e pode tirar do calendário.
    let sameDay: [WorkoutSpec]
    let unchanged: Int
    let inboxIDs: [String]
}

/// Calendário de treinos do app: guarda os treinos, importa planilhas/links/envios do Claude
/// e mantém o relógio sincronizado.
@MainActor
@Observable
final class PlanStore {
    static let autoSyncKey = "sincronizarRelogio"
    static let windowKey = "janelaDias"

    private(set) var workouts: [WorkoutSpec] = []
    /// Autor e ajuste de cada treino, como o servidor informou (vazio para treinos que ainda não subiram).
    private(set) var origins: [UUID: WorkoutOrigin] = [:]
    /// Treinos de um treinador que a pessoa mudou sem dizer o motivo: a mudança só sobe com o motivo.
    private(set) var awaitingReason: [UUID] = []
    var issues: [ParseIssue] = []
    var statusMessage: String?
    var pendingImport: PendingImport?

    private(set) var scheduledIDs: Set<UUID> = []
    private(set) var completedOnWatch: Set<UUID> = []
    private(set) var scheduledCount = 0
    private(set) var isSyncing = false
    private(set) var lastSync: Date?
    var syncMessage: String?

    private var syncTask: Task<Void, Never>?
    private var needsAnotherSync = false

    init() {
        load()
        loadSkips()
    }

    // MARK: - Preferências

    var autoSync: Bool { UserDefaults.standard.object(forKey: Self.autoSyncKey) as? Bool ?? true }
    var windowDays: Int {
        let v = UserDefaults.standard.integer(forKey: Self.windowKey)
        return v == 0 ? 14 : v
    }

    // MARK: - Consultas

    var sortedWorkouts: [WorkoutSpec] {
        workouts.sorted { ($0.fullDate ?? .distantFuture) < ($1.fullDate ?? .distantFuture) }
    }

    func workouts(on day: Date) -> [WorkoutSpec] {
        let cal = Calendar.current
        return sortedWorkouts.filter { spec in
            guard let d = spec.fullDate else { return false }
            return cal.isDate(d, inSameDayAs: day)
        }
    }

    var undatedWorkouts: [WorkoutSpec] { workouts.filter { $0.fullDate == nil } }

    func workout(id: UUID) -> WorkoutSpec? { workouts.first { $0.id == id } }

    /// Próximo treino a partir de amanhã.
    func nextWorkout(after day: Date) -> WorkoutSpec? {
        let cal = Calendar.current
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day)) else { return nil }
        return sortedWorkouts.first { !$0.isRest && ($0.fullDate ?? .distantPast) >= tomorrow }
    }

    // MARK: - Autor, vários treinos no dia e ajuste de treino prescrito

    func origin(of id: UUID) -> WorkoutOrigin? { origins[id] }

    /// O treino foi prescrito por um treinador: a pessoa pode ajustar, mas precisa dizer o motivo.
    func needsReason(_ id: UUID) -> Bool { origins[id]?.adjustable == true }

    // MARK: - Pular treino

    private static let skipsKey = "treinosPulados"

    /// Treinos que a pessoa pulou, com o motivo.
    private(set) var skips: [UUID: WorkoutSkip] = [:]

    private func loadSkips() {
        guard let data = UserDefaults.standard.data(forKey: Self.skipsKey),
              let saved = try? JSONDecoder().decode([String: WorkoutSkip].self, from: data) else { return }
        skips = Dictionary(uniqueKeysWithValues: saved.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
    }

    private func saveSkips() {
        let plain = Dictionary(uniqueKeysWithValues: skips.map { ($0.key.uuidString, $0.value) })
        UserDefaults.standard.set(try? JSONEncoder().encode(plain), forKey: Self.skipsKey)
    }

    /// O plano sem os dias de descanso e sem os treinos que a pessoa pulou: é o que conta para a meta e o progresso da semana.
    var plannedWorkouts: [WorkoutSpec] { workouts.filter { !$0.isRest && skip(for: $0) == nil } }

    /// O "pular treino" em vigor para o treino (nil se não há, ou se o treino mudou de dia desde então).
    func skip(for spec: WorkoutSpec) -> WorkoutSkip? {
        guard let skip = skips[spec.id], SkipRules.isActive(skip, workoutDay: SkipRules.day(spec.date)) else { return nil }
        return skip
    }

    /// A pessoa pula o treino. Ele sai do relógio; quem prescreveu vê o motivo.
    func skipWorkout(_ id: UUID, reason: SkipReason, note: String) {
        guard let spec = workout(id: id), let day = SkipRules.day(spec.date) else { return }
        skips[id] = WorkoutSkip(reason: reason, note: SkipRules.cleanNote(note), day: day, at: Date())
        saveSkips()
        statusMessage = String(localized: "Treino “\(spec.name)” pulado.")
        scheduleSync()
        scheduleCloudSync()
    }

    func undoSkip(_ id: UUID) {
        guard skips[id] != nil else { return }
        skips[id] = nil
        saveSkips()
        scheduleSync()
        scheduleCloudSync()
    }

    /// Tira os treinos pulados que que saíram do calendário ou mudaram de dia.
    private func pruneSkips() {
        let days = Dictionary(workouts.map { ($0.id, SkipRules.day($0.date)) }, uniquingKeysWith: { a, _ in a })
        let kept = skips.filter { id, skip in SkipRules.isActive(skip, workoutDay: days[id] ?? nil) }
        if kept.count != skips.count {
            skips = kept
            saveSkips()
        }
    }

    private static let chosenKey = "treinosEscolhidos"
    private static let reasonsKey = "nuvemMotivos"

    /// Treinos que a pessoa marcou como "foi este que eu fiz" num dia com mais de um da mesma modalidade.
    private var chosen: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.chosenKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Self.chosenKey) }
    }

    /// Outros treinos do mesmo dia e da mesma modalidade (de outros autores, por exemplo).
    func siblings(of spec: WorkoutSpec) -> [WorkoutSpec] {
        guard !spec.isRest, let date = spec.fullDate else { return [] }
        return workouts(on: date).filter { $0.id != spec.id && $0.activity == spec.activity }
    }

    func isChosen(_ id: UUID) -> Bool { chosen.contains(id.uuidString) }

    /// A pessoa diz qual dos treinos do dia ela fez (ou vai fazer): a atividade do app Saúde conta para ele.
    func choose(_ spec: WorkoutSpec) {
        var set = chosen
        for other in siblings(of: spec) { set.remove(other.id.uuidString) }
        set.insert(spec.id.uuidString)
        chosen = set
        scheduleCloudSync()
    }

    /// A atividade do app Saúde que cumpriu este treino. **Uma atividade cumpre um treino só**: com mais de um
    /// treino da mesma modalidade no dia, vale o que a pessoa escolheu; sem escolha, o primeiro do dia.
    func completion(for spec: WorkoutSpec, health: HealthStore) -> HealthStore.Entry? {
        guard let entry = health.match(for: spec) else { return nil }
        let rivals = siblings(of: spec).filter { health.match(for: $0)?.id == entry.id }
        guard !rivals.isEmpty else { return entry }
        let all = ([spec] + rivals).sorted { ($0.fullDate ?? .distantFuture, $0.id.uuidString) < ($1.fullDate ?? .distantFuture, $1.id.uuidString) }
        let winner = all.first { isChosen($0.id) } ?? all[0]
        return winner.id == spec.id ? entry : nil
    }

    /// Motivos que a pessoa deu para mudar treinos prescritos e que ainda não subiram.
    private var pendingReasons: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: Self.reasonsKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Self.reasonsKey) }
    }

    /// Guarda o motivo da mudança num treino prescrito; a mudança sobe com ele e o treinador é avisado.
    func setAdjustmentReason(_ reason: String, for id: UUID) {
        let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var reasons = pendingReasons
        reasons[id.uuidString] = String(text.prefix(280))
        pendingReasons = reasons
        awaitingReason.removeAll { $0 == id }
        scheduleCloudSync()
    }

    /// Desfaz a mudança num treino prescrito: volta ao que está no servidor.
    func undoAdjustment(_ id: UUID) {
        awaitingReason.removeAll { $0 == id }
        var reasons = pendingReasons
        reasons[id.uuidString] = nil
        pendingReasons = reasons
        guard let server = origins[id]?.server, let spec = server.spec(id: id),
              let index = workouts.firstIndex(where: { $0.id == id }) else { return }
        workouts[index] = spec
        save()
        scheduleSync()
    }

    func status(for spec: WorkoutSpec, health: HealthStore) -> SyncStatus {
        if spec.isRest { return .rest }
        if completedOnWatch.contains(spec.id) || completion(for: spec, health: health) != nil { return .done }
        // Feito ganha de pulado: a pessoa pode ter mudado de ideia e treinado.
        if skip(for: spec) != nil { return .skipped }
        guard let date = spec.fullDate else { return .noDate }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        if date < today { return .missed }
        if scheduledIDs.contains(spec.id) { return .onWatch }
        if !autoSync { return .notSynced }
        let horizon = cal.date(byAdding: .day, value: windowDays, to: today) ?? today
        if date >= horizon {
            let entry = cal.date(byAdding: .day, value: -windowDays, to: cal.startOfDay(for: date)) ?? date
            return .later(entry)
        }
        return .pending
    }

    // MARK: - Importação

    func importFile(at url: URL) {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }

        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension)
        do {
            try FileManager.default.copyItem(at: url, to: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            let rows = try SpreadsheetReader.readRows(from: copy)
            prepareImport(PlanParser.parse(rows: rows), source: url.lastPathComponent)
        } catch {
            issues = [ParseIssue(row: nil, message: error.localizedDescription)]
            statusMessage = nil
        }
    }

    func importShared(from url: URL) async {
        do {
            let shared = try await ServerClient.fetchShared(from: url)
            prepareImport(WireWorkout.workouts(from: shared.workouts), source: shared.title ?? String(localized: "link compartilhado"))
        } catch {
            statusMessage = String(localized: "Não consegui abrir o link: \(error.localizedDescription)")
        }
    }

    /// Separa o que é novo, o que substitui treinos existentes e o que já estava igual.
    /// Conflito = treino existente no mesmo dia e da mesma modalidade.
    private func prepareImport(_ result: ParseResult, source: String, inboxIDs: [String] = []) {
        issues = result.issues
        guard !result.workouts.isEmpty else {
            statusMessage = String(localized: "Nenhum treino válido em \(source).")
            if !inboxIDs.isEmpty { Task { try? await ServerClient.acknowledge(ids: inboxIDs) } }
            return
        }
        let cal = Calendar.current
        var additions: [WorkoutSpec] = []
        var replacements: [PendingImport.Replacement] = []
        var unchanged = 0
        var alreadyReplaced = Set<UUID>()

        for incoming in result.workouts {
            guard let day = incoming.fullDate else {
                additions.append(incoming)
                continue
            }
            let conflicts = workouts.filter { old in
                guard let d = old.fullDate, !alreadyReplaced.contains(old.id) else { return false }
                return old.activity == incoming.activity && cal.isDate(d, inSameDayAs: day)
            }
            if conflicts.isEmpty {
                additions.append(incoming)
            } else if conflicts.count == 1, Self.sameContent(conflicts[0], incoming) {
                unchanged += 1
            } else {
                conflicts.forEach { alreadyReplaced.insert($0.id) }
                replacements.append(.init(old: conflicts, incoming: incoming))
            }
        }

        let incomingIDs = Set(result.workouts.map(\.id))
        let newDays = additions.compactMap(\.fullDate)
        let sameDay = workouts.filter { old in
            guard let d = old.fullDate, !alreadyReplaced.contains(old.id), !incomingIDs.contains(old.id) else { return false }
            return newDays.contains { cal.isDate($0, inSameDayAs: d) }
        }
        let pending = PendingImport(source: source, additions: additions, replacements: replacements,
                                    sameDay: sameDay, unchanged: unchanged, inboxIDs: inboxIDs)
        if replacements.isEmpty && sameDay.isEmpty {
            apply(pending, replace: true)
        } else {
            pendingImport = pending
        }
    }

    /// Aplica a importação. replace = substituir os treinos em conflito; false = manter os atuais.
    /// removing = treinos de outra modalidade nos mesmos dias que a pessoa escolheu tirar do calendário.
    func apply(_ pending: PendingImport, replace: Bool, removing: Set<UUID> = []) {
        let added = pending.additions.count
        if !removing.isEmpty {
            workouts.removeAll { removing.contains($0.id) }
        }
        if replace {
            let oldIDs = Set(pending.replacements.flatMap { $0.old.map(\.id) })
            workouts.removeAll { oldIDs.contains($0.id) }
            workouts.append(contentsOf: pending.replacements.map(\.incoming))
        }
        workouts.append(contentsOf: pending.additions)

        var parts: [String] = []
        if added > 0 { parts.append(String(localized: "\(added) treino(s) novo(s)")) }
        if replace && !pending.replacements.isEmpty { parts.append(String(localized: "\(pending.replacements.count) substituído(s)")) }
        if !replace && !pending.replacements.isEmpty { parts.append(String(localized: "\(pending.replacements.count) mantido(s) como estava(m)")) }
        if pending.unchanged > 0 { parts.append(String(localized: "\(pending.unchanged) já estava(m) igual(is)")) }
        if !removing.isEmpty { parts.append(String(localized: "\(removing.count) removido(s)")) }
        statusMessage = "\(pending.source): " + (parts.isEmpty ? String(localized: "nada mudou.") : parts.joined(separator: ", ") + ".")
        pendingImport = nil
        if !pending.inboxIDs.isEmpty {
            let ids = pending.inboxIDs
            Task { try? await ServerClient.acknowledge(ids: ids) }
        }
        changed()
    }

    /// Descarta uma importação pendente (envios do Claude não voltam a aparecer).
    func discard(_ pending: PendingImport) {
        pendingImport = nil
        statusMessage = String(localized: "Importação de \(pending.source) descartada.")
        if !pending.inboxIDs.isEmpty {
            let ids = pending.inboxIDs
            Task { try? await ServerClient.acknowledge(ids: ids) }
        }
    }

    private static func sameContent(_ a: WorkoutSpec, _ b: WorkoutSpec) -> Bool {
        PlanExporter.csv(for: [a]) == PlanExporter.csv(for: [b])
    }

    // MARK: - Edição

    /// Move o treino para outro dia, mantendo o horário.
    func move(_ id: UUID, to day: Date) {
        guard let i = workouts.firstIndex(where: { $0.id == id }) else { return }
        let cal = Calendar.current
        if let current = workouts[i].fullDate, cal.isDate(current, inSameDayAs: day) { return }
        var comps = cal.dateComponents([.year, .month, .day], from: day)
        comps.hour = workouts[i].date?.hour
        comps.minute = workouts[i].date?.minute
        workouts[i].date = comps
        statusMessage = String(localized: "“\(workouts[i].name)” movido para \(Fmt.dayTitle(day)).")
        changed()
    }

    func setDate(_ id: UUID, to date: Date) {
        guard let i = workouts.firstIndex(where: { $0.id == id }) else { return }
        workouts[i].date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        changed()
    }

    /// Salva um treino criado ou editado no app.
    func upsert(_ spec: WorkoutSpec) {
        if let i = workouts.firstIndex(where: { $0.id == spec.id }) {
            workouts[i] = spec
            statusMessage = String(localized: "“\(spec.name)” atualizado.")
        } else {
            workouts.append(spec)
            statusMessage = String(localized: "“\(spec.name)” criado.")
        }
        changed()
    }

    func delete(_ id: UUID) {
        workouts.removeAll { $0.id == id }
        changed()
    }

    /// Apaga do calendário os treinos de dias anteriores a hoje.
    func deletePast() {
        let today = Calendar.current.startOfDay(for: Date())
        let before = workouts.count
        workouts.removeAll { ($0.fullDate ?? .distantFuture) < today }
        statusMessage = String(localized: "\(before - workouts.count) treino(s) passado(s) apagado(s).")
        changed()
    }

    private func changed() {
        save()
        scheduleSync()
        scheduleCloudSync()
    }

    // MARK: - Persistência

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("calendario.json")
    }

    private func save() {
        do {
            let url = Self.fileURL
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(workouts).write(to: url, options: .atomic)
        } catch {
            statusMessage = String(localized: "Não consegui salvar o calendário: \(error.localizedDescription)")
        }
    }

    private func load() {
        if let data = try? Data(contentsOf: Self.originsURL),
           let saved = try? JSONDecoder().decode([String: WorkoutOrigin].self, from: data) {
            origins = Dictionary(saved.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } },
                                 uniquingKeysWith: { a, _ in a })
        }
        guard let data = try? Data(contentsOf: Self.fileURL),
              let saved = try? JSONDecoder().decode([WorkoutSpec].self, from: data) else { return }
        workouts = saved
    }

    private static var originsURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("origens.json")
    }

    private func saveOrigins() {
        let table = Dictionary(origins.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { a, _ in a })
        try? JSONEncoder().encode(table).write(to: Self.originsURL, options: .atomic)
    }

    // MARK: - Relógio

    /// Roda fora da main actor: assim o AuthorizationState (que não é Sendable)
    /// nunca atravessa de um contexto para outro; só o Bool volta.
    @concurrent
    nonisolated private static func isAuthorized(requestIfNeeded: Bool) async -> Bool {
        var state = await WorkoutScheduler.shared.authorizationState
        if requestIfNeeded && state == .notDetermined {
            state = await WorkoutScheduler.shared.requestAuthorization()
        }
        return state == .authorized
    }

    /// Agenda uma sincronização em breve (junta várias mudanças seguidas numa só).
    func scheduleSync() {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            if Task.isCancelled { return }
            await self?.syncWatch()
            self?.syncCalendar()
        }
    }

    /// Espelha o plano no Calendário do iPhone, se a pessoa ligou (Você → Ajustes → Integrações → Calendário do iPhone).
    func syncCalendar() {
        guard CalendarMirror.enabled else { return }
        let done = Set(workouts.filter { spec in
            completedOnWatch.contains(spec.id) || health?.match(for: spec) != nil
        }.map(\.id))
        CalendarMirror.shared.sync(workouts, done: done)
    }

    private static let signaturesKey = "assinaturasAgendadas"

    private func signature(_ spec: WorkoutSpec) -> String {
        "\(spec.fullDate?.timeIntervalSince1970 ?? 0)|\(AlertSettings.signature)|" + PlanExporter.csv(for: [spec])
    }

    /// Deixa o relógio igual ao calendário: agenda os treinos dos próximos dias,
    /// reenvia os que mudaram (dia, hora, etapas, alertas) e remove os que saíram.
    func syncWatch() async {
        if isSyncing {
            needsAnotherSync = true
            return
        }
        isSyncing = true
        defer {
            isSyncing = false
            if needsAnotherSync {
                needsAnotherSync = false
                scheduleSync()
            }
        }

        #if DEBUG
        // Capturas de tela no Simulador (`-modoCaptura YES`): mostra os treinos da janela como agendados,
        // como num iPhone com Apple Watch, sem pedir acesso ao relógio (o Simulador não envia treinos).
        if UserDefaults.standard.bool(forKey: "modoCaptura") {
            let today = Calendar.current.startOfDay(for: Date())
            let horizon = Calendar.current.date(byAdding: .day, value: windowDays, to: today) ?? today
            scheduledIDs = Set(workouts.filter { spec in
                guard let d = spec.fullDate else { return false }
                return d >= today && d < horizon
            }.map(\.id))
            scheduledCount = scheduledIDs.count
            lastSync = Date()
            return
        }
        #endif

        guard WorkoutScheduler.isSupported else {
            syncMessage = String(localized: "Este iPhone não aceita treinos agendados. Confira se o Apple Watch está pareado.")
            return
        }
        // Só pede acesso ao relógio quando há treino para enviar: sem isso, o pedido do sistema aparecia ao abrir o app
        // pela primeira vez, por cima da primeira abertura, antes de existir qualquer treino.
        let windowStart = Calendar.current.startOfDay(for: Date())
        let windowEnd = Calendar.current.date(byAdding: .day, value: windowDays, to: windowStart) ?? windowStart
        let hasUpcoming = workouts.contains { spec in
            guard let d = spec.fullDate, !spec.isRest else { return false }
            return d >= windowStart && d < windowEnd
        }
        guard await Self.isAuthorized(requestIfNeeded: hasUpcoming) else {
            if hasUpcoming {
                syncMessage = String(localized: "Sem permissão para agendar treinos. Libere nos Ajustes do iPhone, na seção do SportOS Training.")
            } else {
                scheduledIDs = []
                scheduledCount = 0
            }
            return
        }

        var current = await WorkoutScheduler.shared.scheduledWorkouts
        completedOnWatch.formUnion(current.filter(\.complete).map(\.plan.id))

        guard autoSync else {
            scheduledIDs = Set(current.map(\.plan.id))
            scheduledCount = current.count
            syncMessage = String(localized: "Sincronização automática desligada.")
            return
        }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let horizon = cal.date(byAdding: .day, value: windowDays, to: today) ?? today
        let desired = sortedWorkouts.filter { spec in
            guard let d = spec.fullDate, !spec.isRest, skip(for: spec) == nil else { return false }
            return d >= today && d < horizon
        }
        let desiredByID = Dictionary(uniqueKeysWithValues: desired.map { ($0.id, $0) })
        var signatures = UserDefaults.standard.dictionary(forKey: Self.signaturesKey) as? [String: String] ?? [:]

        // 1. Remove do relógio o que saiu do calendário, mudou ou já passou.
        var removed = 0
        for item in current {
            let id = item.plan.id
            if let spec = desiredByID[id], signatures[id.uuidString] == signature(spec) {
                continue
            }
            await WorkoutScheduler.shared.remove(item.plan, at: item.date)
            signatures[id.uuidString] = nil
            removed += 1
        }

        // 2. Agenda o que falta, em ordem de data, respeitando o limite da Apple.
        current = await WorkoutScheduler.shared.scheduledWorkouts
        let present = Set(current.map(\.plan.id))
        var free = WorkoutScheduler.maxAllowedScheduledWorkoutCount - current.count
        var added = 0
        var leftOut = 0
        for spec in desired where !present.contains(spec.id) {
            guard free > 0, let date = spec.fullDate else {
                leftOut += 1
                continue
            }
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            await WorkoutScheduler.shared.schedule(WorkoutBuilder.plan(for: spec), at: comps)
            signatures[spec.id.uuidString] = signature(spec)
            free -= 1
            added += 1
        }

        // Esquece assinaturas de treinos que não existem mais.
        let known = Set(workouts.map { $0.id.uuidString })
        signatures = signatures.filter { known.contains($0.key) }
        UserDefaults.standard.set(signatures, forKey: Self.signaturesKey)

        current = await WorkoutScheduler.shared.scheduledWorkouts
        scheduledIDs = Set(current.map(\.plan.id))
        scheduledCount = current.count
        lastSync = Date()

        var parts: [String] = []
        if added > 0 { parts.append(String(localized: "\(added) enviado(s)")) }
        if removed > 0 { parts.append(String(localized: "\(removed) atualizado(s) ou removido(s)")) }
        if leftOut > 0 { parts.append(String(localized: "\(leftOut) fora pelo limite de \(WorkoutScheduler.maxAllowedScheduledWorkoutCount)")) }
        syncMessage = parts.isEmpty ? String(localized: "Relógio em dia.") : String(localized: "Relógio: ") + parts.joined(separator: ", ") + "."
    }

    /// Remove do relógio todos os treinos agendados por este app.
    func removeAllFromWatch() async {
        guard await Self.isAuthorized(requestIfNeeded: true) else { return }
        await WorkoutScheduler.shared.removeAllWorkouts()
        UserDefaults.standard.removeObject(forKey: Self.signaturesKey)
        scheduledIDs = []
        scheduledCount = 0
        syncMessage = String(localized: "Todos os treinos agendados por este app foram removidos do relógio.")
    }

    // MARK: - Caixa de entrada (Claude e outras pessoas)

    /// Busca treinos enviados pelo Claude ou por pessoas conectadas. Conflitos pedem confirmação, como numa planilha.
    @ObservationIgnored private var isPullingInbox = false

    func pullInbox() async {
        // Evita buscar o mesmo envio duas vezes ao mesmo tempo (abrir o app dispara mais de uma atualização).
        guard ServerSettings.isSignedIn, pendingImport == nil, !isPullingInbox else { return }
        isPullingInbox = true
        defer { isPullingInbox = false }
        do {
            let items = try await ServerClient.fetchInbox()
            guard !items.isEmpty else { return }
            let workouts = items.flatMap(\.workouts)
            let title: String
            if items.count == 1 {
                let from = items[0].from ?? "Claude"
                title = items[0].title.map { String(localized: "\($0) (de \(from))") } ?? String(localized: "Envio de \(from)")
            } else {
                title = String(localized: "\(items.count) envios")
            }
            prepareImport(WireWorkout.workouts(from: workouts), source: title, inboxIDs: items.map(\.id))
        } catch {
            cloudMessage = String(localized: "Servidor: \(error.localizedDescription)")
        }
    }

    // MARK: - Nuvem (calendário na conta)

    private static let cloudCursorKey = "nuvemCursor"
    private static let cloudKnownKey = "nuvemConhecidos"
    private static let cloudUserKey = "nuvemUsuario"
    /// Assinatura do último histórico do app Saúde enviado (evita reenviar a cada mudança).
    static let historySignatureKey = "nuvemHistoricoAssinatura"

    /// Usado para mandar ao servidor a situação de cada treino (feito, no relógio…), que o professor vê.
    @ObservationIgnored var health: HealthStore?
    private(set) var cloudMessage: String?
    private(set) var lastCloudSync: Date?
    /// Mudanças que chegaram da nuvem desde a última vez que a pessoa viu o aviso (cartão na aba Hoje).
    private(set) var remoteChanges: CloudChanges?

    func dismissRemoteChanges() {
        remoteChanges = nil
    }
    @ObservationIgnored private var isCloudSyncing = false
    @ObservationIgnored private var cloudAgain = false
    @ObservationIgnored private var cloudTask: Task<Void, Never>?

    private func cloudSignature(_ spec: WorkoutSpec) -> String {
        PlanExporter.csv(for: [spec])
    }

    /// Agenda uma sincronização com a nuvem em breve (junta várias mudanças seguidas numa só).
    func scheduleCloudSync() {
        guard ServerSettings.isSignedIn else { return }
        cloudTask?.cancel()
        cloudTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            await self?.syncCloud()
        }
    }

    /// Deixa o calendário do app igual ao da conta: sobe o que mudou aqui (criado, editado, movido, apagado),
    /// baixa o que mudou lá (edições do professor, outro aparelho, painel web) e manda a situação de cada treino.
    /// Quem grava por último vence. O que mudar aqui durante a sincronização sobe na rodada seguinte.
    @discardableResult
    func syncCloud() async -> CloudChanges? {
        guard let userID = AccountStore.currentUserID else { return nil }
        if isCloudSyncing {
            cloudAgain = true
            return nil
        }
        isCloudSyncing = true
        defer {
            isCloudSyncing = false
            if cloudAgain {
                cloudAgain = false
                scheduleCloudSync()
            }
        }

        let defaults = UserDefaults.standard
        // Conta nova neste aparelho, ou a mesma conta noutro servidor: sobe tudo e baixa tudo.
        let account = userID + "@" + (ServerSettings.baseURL.host() ?? "")
        if defaults.string(forKey: Self.cloudUserKey) != account {
            defaults.removeObject(forKey: Self.cloudKnownKey)
            defaults.removeObject(forKey: Self.historySignatureKey)
            defaults.removeObject(forKey: Self.daysSignatureKey)
            defaults.set(0.0, forKey: Self.cloudCursorKey)
            defaults.set(account, forKey: Self.cloudUserKey)
            origins = [:]
            awaitingReason = []
            for id in skips.keys { skips[id]?.synced = false }
        }
        var known = defaults.dictionary(forKey: Self.cloudKnownKey) as? [String: String] ?? [:]
        let cursor = defaults.double(forKey: Self.cloudCursorKey)
        pruneSkips()
        let skipsSent = skips

        let before = Dictionary(workouts.map { ($0.id.uuidString, cloudSignature($0)) }, uniquingKeysWith: { a, _ in a })
        let changes = workouts.filter { known[$0.id.uuidString] != before[$0.id.uuidString] }
        let deleted = known.keys.filter { before[$0] == nil }
        var reasons = pendingReasons
        let request = SyncRequest(
            since: cursor,
            changes: changes.map {
                SyncRequest.Change(id: $0.id.uuidString, workout: WireWorkout(spec: $0),
                                   adjustmentReason: needsReason($0.id) ? reasons[$0.id.uuidString] : nil)
            },
            deleted: Array(deleted),
            statuses: statusesForCloud(),
            activities: historyForCloud(),
            days: daysForCloud()
        )

        do {
            var response = try await ServerClient.sync(request)
            let rejected = Set(response.rejected.compactMap { $0.id?.uppercased() })
            for spec in changes where !rejected.contains(spec.id.uuidString) {
                known[spec.id.uuidString] = before[spec.id.uuidString]
                reasons[spec.id.uuidString] = nil
            }
            for id in deleted {
                known[id] = nil
                reasons[id] = nil
            }
            // Mudança em treino de treinador sem motivo: fica no aparelho esperando a pessoa dizer por quê.
            let missingReason = response.rejected.filter { $0.code == "ADJUSTMENT_REASON_REQUIRED" }
                .compactMap { $0.id.flatMap { UUID(uuidString: $0) } }
            awaitingReason = missingReason.filter { id in workouts.contains { $0.id == id } }
            pendingReasons = reasons
            // O que subiu nesta rodada e não mudou enquanto isso está no servidor.
            for (id, sent) in skipsSent where skips[id] == sent && !sent.synced {
                skips[id]?.synced = true
            }

            var changedHere = false
            var originsChanged = false
            // Primeira sincronização da conta neste aparelho baixa tudo: não é "mudança" para avisar.
            let countChanges = cursor > 0
            let pushed = Set(changes.map(\.id.uuidString))
            var incoming = CloudChanges()
            var page = response
            while true {
                for row in page.workouts {
                    let key = row.id.uppercased()
                    guard let uuid = UUID(uuidString: key) else { continue }
                    if row.deleted {
                        if origins[uuid] != nil {
                            origins[uuid] = nil
                            originsChanged = true
                        }
                    } else if let author = row.author {
                        // Com a mudança local esperando o motivo, `server` continua sendo a versão do treinador.
                        let origin = WorkoutOrigin(author: author, adjustable: row.adjustable ?? false,
                                                   adjustment: row.adjustment, server: row.workout)
                        if origins[uuid] != origin {
                            origins[uuid] = origin
                            originsChanged = true
                        }
                    }
                    let index = workouts.firstIndex { $0.id == uuid }
                    if let index, cloudSignature(workouts[index]) != before[key] { continue }
                    // O que foi recusado continua como está no aparelho (a pessoa decide: dar o motivo ou desfazer).
                    if rejected.contains(key) { continue }
                    if row.deleted {
                        if let index {
                            if let d = workouts[index].fullDate { incoming.dates.append(d) }
                            incoming.removed += 1
                            workouts.remove(at: index)
                            changedHere = true
                        }
                        known[key] = nil
                        continue
                    }
                    guard let spec = row.workout.spec(id: uuid) else { continue }
                    let signature = cloudSignature(spec)
                    if let index {
                        if cloudSignature(workouts[index]) != signature {
                            // Eco do que acabou de subir daqui (só reformatado) não conta como mudança.
                            if !pushed.contains(key) {
                                incoming.updated += 1
                                if let d = spec.fullDate { incoming.dates.append(d) }
                            }
                            workouts[index] = spec
                            changedHere = true
                        }
                    } else {
                        incoming.added += 1
                        if let d = spec.fullDate { incoming.dates.append(d) }
                        workouts.append(spec)
                        changedHere = true
                        // Aparelho novo ou reinstalado: o treino pulado guardado no servidor volta junto.
                        if let merged = SkipRules.merged(local: skips[uuid], serverReason: row.skip?.reasonCode, serverNote: row.skip?.note,
                                                         workoutDay: SkipRules.day(spec.date), isNewHere: true, now: Date()) {
                            skips[uuid] = merged
                        }
                    }
                    known[key] = signature
                }
                // O servidor manda no máximo 2000 treinos por resposta: busca o resto a partir do cursor devolvido.
                guard page.hasMore == true else { break }
                page = try await ServerClient.sync(SyncRequest(since: page.cursor, changes: [], deleted: [], statuses: [], activities: nil))
                response = page
            }

            if let history = request.activities {
                defaults.set(historySignature(history), forKey: Self.historySignatureKey)
            }
            if let days = request.days {
                defaults.set(daysSignature(days), forKey: Self.daysSignatureKey)
            }
            pruneSkips()
            saveSkips()
            defaults.set(known, forKey: Self.cloudKnownKey)
            defaults.set(response.cursor, forKey: Self.cloudCursorKey)
            lastCloudSync = Date()
            // Servidor que ainda não aceita descanso programado: o descanso fica só no aparelho e tenta de novo
            // na próxima rodada (sobe sozinho quando o servidor passar a aceitar). Não é erro para mostrar.
            let restIDs = Set(changes.filter(\.isRest).map(\.id.uuidString))
            let restRefused = response.rejected.filter { restIDs.contains($0.id?.uppercased() ?? "") }
            let refused = rejected.count - missingReason.count - restRefused.count
            if refused > 0, let first = response.rejected.first(where: { r in
                r.code != "ADJUSTMENT_REASON_REQUIRED" && !restRefused.contains { $0.id == r.id }
            }) {
                cloudMessage = String(localized: "A nuvem recusou \(refused) treino(s): \(first.message ?? first.code)")
            } else {
                cloudMessage = nil
            }
            if originsChanged { saveOrigins() }
            if changedHere {
                save()
                scheduleSync()
            }
            guard countChanges, incoming.total > 0 else { return nil }
            var all = remoteChanges ?? CloudChanges()
            all.merge(incoming)
            remoteChanges = all
            return incoming
        } catch ServerError.unauthorized(_) {
            cloudMessage = String(localized: "Sua sessão expirou. Entre de novo em Você → Ajustes → Conta e privacidade.")
        } catch {
            cloudMessage = String(localized: "Nuvem: \(error.localizedDescription)")
        }
        return nil
    }

    /// Situação dos treinos dos últimos 60 dias em diante. O que vem do app Saúde ("Feito", "Não registrado" e o
    /// resumo do que foi feito) só sai do iPhone se o atleta autorizou (Você → Ajustes → Conta e privacidade → Privacidade).
    private func statusesForCloud() -> [SyncRequest.Status] {
        guard let health else { return [] }
        let shareHealth = ServerSettings.healthSharingAllowed
        let from = Calendar.current.date(byAdding: .day, value: -60, to: Date()) ?? Date()
        return workouts.compactMap { spec in
            guard let date = spec.fullDate, date >= from, !spec.isRest else { return nil }
            let current = self.status(for: spec, health: health)
            let wire = WireCodes.status(local: current.code) ?? ""
            if current == .skipped, let skip = self.skip(for: spec) {
                // Não é dado do app Saúde: é o que a pessoa conta a quem prescreveu.
                return SyncRequest.Status(id: spec.id.uuidString, status: wire, completion: nil,
                                          skip: SyncRequest.Skip(reasonCode: skip.reason.rawValue, note: skip.note.isEmpty ? nil : skip.note))
            }
            if !shareHealth {
                return SyncRequest.Status(id: spec.id.uuidString, status: WireCodes.isHealthStatus(wire) ? "" : wire, completion: nil)
            }
            var completion: Completion?
            if let entry = self.completion(for: spec, health: health) {
                completion = Completion(
                    km: entry.meters.map { ($0 / 10).rounded() / 100 },
                    durationS: Int(entry.duration.rounded()),
                    paceS: entry.pace.map { Int($0.rounded()) },
                    avgHr: entry.averageHeartRate.map { Int($0.rounded()) },
                    activityId: entry.id.uuidString
                )
            }
            return SyncRequest.Status(id: spec.id.uuidString, status: wire, completion: completion)
        }
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Histórico do app Saúde (corridas e musculação das últimas semanas), só com consentimento e só quando mudou.
    private func historyForCloud() -> [ActivityUpload]? {
        guard ServerSettings.healthSharingAllowed, let health, !health.entries.isEmpty else { return nil }
        // O app lê um ano de treinos (nível e recordes), mas só as últimas 12 semanas sobem para o servidor.
        let since = Date().addingTimeInterval(-84 * 86_400)
        let items: [ActivityUpload] = health.entries.compactMap { e in
            guard let activity = e.activity, e.start >= since else { return nil }
            return ActivityUpload(
                id: e.id.uuidString,
                date: Self.dayFormatter.string(from: e.start),
                activity: WireCodes.activity(activity),
                km: e.meters.map { ($0 / 10).rounded() / 100 },
                durationS: Int(e.duration.rounded()),
                paceS: e.pace.map { Int($0.rounded()) },
                avgHr: e.averageHeartRate.map { Int($0.rounded()) },
                indoor: e.isIndoor ? true : nil,
                splits: health.detail(for: e.id)?.splits,
                zones: health.detail(for: e.id)?.zones,
                effort: health.efforts[e.id]
            )
        }
        guard !items.isEmpty else { return nil }
        return historySignature(items) == UserDefaults.standard.string(forKey: Self.historySignatureKey) ? nil : items
    }

    private func historySignature(_ items: [ActivityUpload]) -> String {
        items.map { "\($0.id)|\($0.km ?? 0)|\($0.durationS ?? 0)\($0.indoor == true ? "|i" : "")\($0.splits == nil ? "" : "|d")\($0.effort.map { "|e\($0)" } ?? "")" }.sorted().joined(separator: ";")
    }

    static let daysSignatureKey = "nuvemDiasAssinatura"

    /// Sono e sinais de recuperação por dia, só quando mudaram desde o último envio. O servidor guarda cada parte só
    /// com o consentimento da categoria (sono; frequência cardíaca).
    private func daysForCloud() -> [DayUpload]? {
        guard ServerSettings.healthSharingAllowed, let health, !health.readinessDays.isEmpty else { return nil }
        let days = health.readinessDays
        return daysSignature(days) == UserDefaults.standard.string(forKey: Self.daysSignatureKey) ? nil : days
    }

    private func daysSignature(_ days: [DayUpload]) -> String {
        (try? String(decoding: JSONEncoder().encode(days), as: UTF8.self)) ?? ""
    }

    /// Rotina ao abrir o app: envios recebidos, nuvem, relógio e Calendário do iPhone.
    func refreshAll(health: HealthStore) async {
        self.health = health
        await pullInbox()
        if ServerSettings.isSignedIn && ServerSettings.healthSharingAllowed {
            await health.prefetchDetails()
        }
        await syncCloud()
        await syncWatch()
        syncCalendar()
        // Depois do resto: lê bastante do app Saúde e não deve atrasar o relógio nem o calendário.
        Task { await self.uploadDetails() }
        #if DEBUG
        // `-exportarDetalhes YES` ao abrir: grava em Documentos a estrutura e o detalhe calculado dos treinos recentes.
        if UserDefaults.standard.bool(forKey: "exportarDetalhes") {
            _ = health.exportWorkoutStructure()
            _ = await exportWorkoutDetails()
        }
        #endif
    }

    @ObservationIgnored private var isUploadingDetails = false

    /// O treino do calendário que cada atividade do app Saúde cumpriu (a mesma regra do "Feito").
    private func plannedWorkouts(health: HealthStore) -> [UUID: WorkoutSpec] {
        var result: [UUID: WorkoutSpec] = [:]
        for spec in workouts {
            if let entry = completion(for: spec, health: health), result[entry.id] == nil { result[entry.id] = spec }
        }
        return result
    }

    /// Calcula e envia o detalhe (etapas, parciais, sinais e série) dos treinos dos últimos 60 dias que o servidor
    /// ainda não tem, ou que foram calculados de um plano ou de uma versão da conta que mudou. Só com a categoria
    /// "Detalhes dos treinos" ligada para alguém; treino apagado do app Saúde sai do servidor na sincronização.
    func uploadDetails() async {
        guard let health, ServerSettings.isSignedIn, ServerSettings.workoutDetailSharingAllowed, !isUploadingDetails else { return }
        isUploadingDetails = true
        defer { isUploadingDetails = false }
        guard let known = try? await ServerClient.detailIndex() else { return }
        let since = Date().addingTimeInterval(-60 * 86_400)
        let planned = plannedWorkouts(health: health)
        for entry in health.entries where entry.activity != nil && entry.start >= since {
            let spec = planned[entry.id]
            let signature = "v\(WorkoutDetailMath.version)|\(WorkoutDetailLoader.planSignature(spec))|\(Int(entry.duration))|\(Int(entry.meters ?? 0))"
            let id = entry.id.uuidString
            guard known[id] != signature,
                  let detail = await health.detailWire(for: entry, spec: spec, signature: signature) else { continue }
            do {
                try await ServerClient.putDetail(detail, activityID: id)
            } catch ServerError.unauthorized {
                return
            } catch {
                // Atividade que o servidor ainda não tem, ou falha de rede: tenta de novo na próxima abertura.
                continue
            }
        }
    }

    #if DEBUG
    /// O detalhe calculado dos treinos dos últimos `days` dias, em JSON na pasta Documentos, para comparar com outra
    /// fonte no Mac. Fica só no aparelho de desenvolvimento.
    func exportWorkoutDetails(days: Int = 14) async -> URL? {
        guard let health else { return nil }
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        let planned = plannedWorkouts(health: health)
        var list: [ActivityDetailWire] = []
        for entry in health.entries where entry.activity != nil && entry.start >= since {
            if let detail = await health.detailWire(for: entry, spec: planned[entry.id], signature: "debug") { list.append(detail) }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(list),
              let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = docs.appendingPathComponent("detalhes-treinos.json")
        try? data.write(to: url)
        return url
    }
    #endif
}
