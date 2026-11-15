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

    var label: String {
        switch self {
        case .done: return String(localized: "Feito")
        case .onWatch: return String(localized: "No relógio")
        case .pending: return String(localized: "Enviando…")
        case .later(let d): return String(localized: "Vai para o relógio em \(Fmt.format(d, "d/M"))")
        case .missed: return String(localized: "Não registrado")
        case .notSynced: return String(localized: "Fora do relógio")
        case .noDate: return String(localized: "Sem data")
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
        }
    }

    private static let laterPrefix = "Vai para o relógio em "

    /// Texto de tela para uma situação que veio do servidor (calendário de um aluno).
    static func label(forCode code: String) -> String {
        switch code {
        case "Feito": return SyncStatus.done.label
        case "No relógio": return SyncStatus.onWatch.label
        case "Enviando…": return SyncStatus.pending.label
        case "Não registrado": return SyncStatus.missed.label
        case "Fora do relógio": return SyncStatus.notSynced.label
        case "Sem data": return SyncStatus.noDate.label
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
        return sortedWorkouts.first { ($0.fullDate ?? .distantPast) >= tomorrow }
    }

    func status(for spec: WorkoutSpec, health: HealthStore) -> SyncStatus {
        if completedOnWatch.contains(spec.id) || health.match(for: spec) != nil { return .done }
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
            prepareImport(TreinoDTO.workouts(from: shared.treinos), source: shared.title ?? String(localized: "link compartilhado"))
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
        guard let data = try? Data(contentsOf: Self.fileURL),
              let saved = try? JSONDecoder().decode([WorkoutSpec].self, from: data) else { return }
        workouts = saved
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
            guard let d = spec.fullDate else { return false }
            return d >= windowStart && d < windowEnd
        }
        guard await Self.isAuthorized(requestIfNeeded: hasUpcoming) else {
            if hasUpcoming {
                syncMessage = String(localized: "Sem permissão para agendar treinos. Libere nos Ajustes do iPhone, na seção do Treino no Watch.")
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
            guard let d = spec.fullDate else { return false }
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
            let treinos = items.flatMap(\.treinos)
            let title: String
            if items.count == 1 {
                let from = items[0].de ?? "Claude"
                title = items[0].titulo.map { String(localized: "\($0) (de \(from))") } ?? String(localized: "Envio de \(from)")
            } else {
                title = String(localized: "\(items.count) envios")
            }
            prepareImport(TreinoDTO.workouts(from: treinos), source: title, inboxIDs: items.map(\.id))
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
        if defaults.string(forKey: Self.cloudUserKey) != userID {
            // Conta nova neste aparelho: sobe tudo e baixa tudo.
            defaults.removeObject(forKey: Self.cloudKnownKey)
            defaults.set(0.0, forKey: Self.cloudCursorKey)
            defaults.set(userID, forKey: Self.cloudUserKey)
        }
        var known = defaults.dictionary(forKey: Self.cloudKnownKey) as? [String: String] ?? [:]
        let cursor = defaults.double(forKey: Self.cloudCursorKey)

        let before = Dictionary(workouts.map { ($0.id.uuidString, cloudSignature($0)) }, uniquingKeysWith: { a, _ in a })
        let changes = workouts.filter { known[$0.id.uuidString] != before[$0.id.uuidString] }
        let deleted = known.keys.filter { before[$0] == nil }
        let request = SyncRequest(
            desde: cursor,
            alteracoes: changes.map { SyncRequest.Change(id: $0.id.uuidString, treino: TreinoDTO(spec: $0)) },
            apagados: Array(deleted),
            situacoes: statusesForCloud(),
            historico: historyForCloud()
        )

        do {
            let response = try await ServerClient.sync(request)
            let rejected = Set(response.rejeitados.compactMap { $0.id?.uppercased() })
            for spec in changes where !rejected.contains(spec.id.uuidString) {
                known[spec.id.uuidString] = before[spec.id.uuidString]
            }
            for id in deleted { known[id] = nil }

            var changedHere = false
            // Primeira sincronização da conta neste aparelho baixa tudo: não é "mudança" para avisar.
            let countChanges = cursor > 0
            let pushed = Set(changes.map(\.id.uuidString))
            var incoming = CloudChanges()
            for row in response.treinos {
                let key = row.id.uppercased()
                guard let uuid = UUID(uuidString: key) else { continue }
                let index = workouts.firstIndex { $0.id == uuid }
                if let index, cloudSignature(workouts[index]) != before[key] { continue }
                if row.apagado {
                    if let index {
                        if let d = workouts[index].fullDate { incoming.dates.append(d) }
                        incoming.removed += 1
                        workouts.remove(at: index)
                        changedHere = true
                    }
                    known[key] = nil
                    continue
                }
                guard let spec = row.treino.spec(id: uuid) else { continue }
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
                }
                known[key] = signature
            }

            if let history = request.historico {
                defaults.set(historySignature(history), forKey: Self.historySignatureKey)
            }
            defaults.set(known, forKey: Self.cloudKnownKey)
            defaults.set(response.agora, forKey: Self.cloudCursorKey)
            lastCloudSync = Date()
            if let first = response.rejeitados.first {
                cloudMessage = String(localized: "A nuvem recusou \(response.rejeitados.count) treino(s): \(first.erro)")
            } else {
                cloudMessage = nil
            }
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
            guard let date = spec.fullDate, date >= from else { return nil }
            let current = self.status(for: spec, health: health)
            if !shareHealth {
                let fromHealth = current == .done || current == .missed
                return SyncRequest.Status(id: spec.id.uuidString, situacao: fromHealth ? "" : current.code, realizado: nil)
            }
            var realizado: Realizado?
            if let entry = health.match(for: spec) {
                realizado = Realizado(
                    km: entry.meters.map { ($0 / 10).rounded() / 100 },
                    duracao: Fmt.duration(entry.duration),
                    ritmo: entry.pace.map { Fmt.pace($0) },
                    fc: entry.averageHeartRate.map { $0.rounded() }
                )
            }
            return SyncRequest.Status(id: spec.id.uuidString, situacao: current.code, realizado: realizado)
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
    private func historyForCloud() -> [HistoryItem]? {
        guard ServerSettings.healthSharingAllowed, let health, !health.entries.isEmpty else { return nil }
        // O app lê um ano de treinos (nível e recordes), mas só as últimas 12 semanas sobem para o servidor.
        let since = Date().addingTimeInterval(-84 * 86_400)
        let items: [HistoryItem] = health.entries.compactMap { e in
            guard let activity = e.activity, e.start >= since else { return nil }
            return HistoryItem(
                id: e.id.uuidString,
                data: Self.dayFormatter.string(from: e.start),
                atividade: activity == .strength ? "musculacao" : "corrida",
                km: e.meters.map { ($0 / 10).rounded() / 100 },
                duracaoS: Int(e.duration.rounded()),
                ritmoS: e.pace.map { Int($0.rounded()) },
                fc: e.averageHeartRate.map { Int($0.rounded()) },
                indoor: e.isIndoor ? true : nil,
                parciais: health.detail(for: e.id)?.splits,
                zonas: health.detail(for: e.id)?.zones
            )
        }
        guard !items.isEmpty else { return nil }
        return historySignature(items) == UserDefaults.standard.string(forKey: Self.historySignatureKey) ? nil : items
    }

    private func historySignature(_ items: [HistoryItem]) -> String {
        items.map { "\($0.id)|\($0.km ?? 0)|\($0.duracaoS ?? 0)\($0.indoor == true ? "|i" : "")\($0.parciais == nil ? "" : "|d")" }.sorted().joined(separator: ";")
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
    }
}
