import Foundation
import EventKit
import UIKit

/// Espelha os treinos do app no Calendário do iPhone (e, por ele, no Mac/iPad via iCloud, no relógio e em contas
/// Google/Outlook configuradas no iPhone, se a pessoa escolher um calendário delas).
///
/// Mão única: o app é a fonte. Treino novo, movido, alterado ou apagado no app (ou pelo professor, pelo Claude, pelo
/// painel) muda o evento; mexer no evento pelo Calendário não muda o treino e é desfeito na próxima sincronização.
/// Cada evento leva o link treinowatch://treino?id=… — tocar nele abre o dia do treino no app.
@MainActor
@Observable
final class CalendarMirror {
    static let shared = CalendarMirror()

    static let enabledKey = "calendarioAtivo"
    static let calendarKey = "calendarioID"
    static let alertKey = "calendarioAlertaMin"           // minutos antes; -1 = sem lembrete
    private static let eventsKey = "calendarioEventos"    // [id do treino: id do evento]
    private static let createdKey = "calendarioCriadoPeloApp"
    private static let historyDays = 30                   // treinos mais antigos que isso ficam como estão
    static let defaultTitle = String(localized: "Treinos")

    @ObservationIgnored private let eventStore = EKEventStore()
    private(set) var message: String?
    private(set) var lastSync: Date?
    private(set) var eventCount = 0
    /// Muda quando o acesso ou os calendários mudam (a tela de Ajustes recarrega a lista).
    private(set) var revision = 0

    private init() {}

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static var alertMinutes: Int { UserDefaults.standard.object(forKey: alertKey) as? Int ?? 30 }

    // MARK: - Acesso

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// Negado antes (ou só "adicionar eventos"): o iOS não pergunta de novo, só pelos Ajustes do iPhone.
    var needsSettings: Bool {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .denied, .restricted, .writeOnly: return true
        default: return false
        }
    }

    /// Pede acesso total (preciso ler os eventos do app para mover e apagar quando o plano muda).
    func requestAccess() async -> Bool {
        if hasAccess { return true }
        let granted = (try? await eventStore.requestFullAccessToEvents()) ?? false
        message = granted ? nil : Self.noAccessText
        revision += 1
        return granted
    }

    private static let noAccessText = String(localized: "Sem acesso ao Calendário. Libere em Ajustes do iPhone → Apps → SportOS Training → Calendários → Acesso Total.")

    // MARK: - Calendários

    struct CalendarOption: Identifiable, Hashable {
        let id: String
        let title: String
        let source: String
    }

    /// Calendários onde dá para escrever, para a pessoa escolher onde os treinos aparecem.
    func calendarOptions() -> [CalendarOption] {
        guard hasAccess else { return [] }
        return eventStore.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .map { CalendarOption(id: $0.calendarIdentifier, title: $0.title, source: $0.source.title) }
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
    }

    /// Calendário escolhido; se não houver (ou foi apagado), cria "Treinos" no iCloud (ou no iPhone).
    private func targetCalendar() -> EKCalendar? {
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: Self.calendarKey), !id.isEmpty,
           let calendar = eventStore.calendar(withIdentifier: id), calendar.allowsContentModifications {
            return calendar
        }
        let sources = eventStore.sources
        let candidates: [EKSource] = [
            sources.first { $0.sourceType == .calDAV && $0.title.localizedCaseInsensitiveContains("icloud") },
            sources.first { $0.sourceType == .local },
            eventStore.defaultCalendarForNewEvents?.source,
        ].compactMap { $0 }
        for source in candidates {
            let calendar = EKCalendar(for: .event, eventStore: eventStore)
            calendar.title = Self.defaultTitle
            calendar.cgColor = UIColor.systemGreen.cgColor
            calendar.source = source
            if (try? eventStore.saveCalendar(calendar, commit: true)) != nil {
                defaults.set(calendar.calendarIdentifier, forKey: Self.calendarKey)
                defaults.set(calendar.calendarIdentifier, forKey: Self.createdKey)
                revision += 1
                return calendar
            }
        }
        // Sem como criar um calendário próprio: usa o calendário padrão do iPhone.
        if let fallback = eventStore.defaultCalendarForNewEvents {
            defaults.set(fallback.calendarIdentifier, forKey: Self.calendarKey)
            revision += 1
            return fallback
        }
        return nil
    }

    // MARK: - Sincronizar

    /// Deixa o Calendário igual ao plano: cria, atualiza e apaga os eventos dos treinos (dos últimos 30 dias em diante).
    func sync(_ workouts: [WorkoutSpec], done: Set<UUID>) {
        guard Self.enabled else { return }
        guard hasAccess else {
            message = Self.noAccessText
            return
        }
        guard let calendar = targetCalendar() else {
            message = String(localized: "Não encontrei um calendário onde gravar os treinos.")
            return
        }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let from = cal.date(byAdding: .day, value: -Self.historyDays, to: today) ?? today
        let wanted = workouts.filter { ($0.fullDate ?? .distantPast) >= from }
        let byID = Dictionary(workouts.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { a, _ in a })
        var map = (UserDefaults.standard.dictionary(forKey: Self.eventsKey) as? [String: String]) ?? [:]

        // Eventos do app já gravados (achados pelo link): recupera o que o mapa perdeu e acha duplicatas.
        let last = wanted.compactMap(\.fullDate).max() ?? today
        let until = cal.date(byAdding: .day, value: 2, to: max(last, today)) ?? last
        var found: [String: [EKEvent]] = [:]
        let predicate = eventStore.predicateForEvents(withStart: from, end: until, calendars: [calendar])
        for event in eventStore.events(matching: predicate) {
            if let id = Self.workoutID(from: event.url) { found[id, default: []].append(event) }
        }

        var failures = 0
        var kept = Set<String>()

        for spec in wanted {
            let key = spec.id.uuidString
            kept.insert(key)
            var candidates = found[key] ?? []
            if let eventID = map[key], let mapped = eventStore.event(withIdentifier: eventID),
               !candidates.contains(where: { $0.eventIdentifier == mapped.eventIdentifier }) {
                candidates.insert(mapped, at: 0)
            }
            for extra in candidates.dropFirst() {
                try? eventStore.remove(extra, span: .thisEvent, commit: true)
            }
            let event = candidates.first ?? EKEvent(eventStore: eventStore)
            if fill(event, with: spec, done: done.contains(spec.id), calendar: calendar) {
                do {
                    try eventStore.save(event, span: .thisEvent, commit: true)
                } catch {
                    failures += 1
                    continue
                }
            }
            if let eventID = event.eventIdentifier { map[key] = eventID }
        }

        // Treino apagado (ou que perdeu a data): sai do Calendário. Treino antigo que ainda existe: fica como está.
        func shouldRemove(_ key: String) -> Bool {
            guard let spec = byID[key] else { return true }
            return spec.fullDate == nil
        }
        for (key, eventID) in map where !kept.contains(key) {
            if shouldRemove(key), let event = eventStore.event(withIdentifier: eventID) {
                try? eventStore.remove(event, span: .thisEvent, commit: true)
            }
            map.removeValue(forKey: key)
        }
        for (key, events) in found where !kept.contains(key) && shouldRemove(key) {
            events.forEach { try? eventStore.remove($0, span: .thisEvent, commit: true) }
        }

        UserDefaults.standard.set(map, forKey: Self.eventsKey)
        eventCount = kept.count
        lastSync = Date()
        message = failures > 0 ? String(localized: "Não consegui gravar \(failures) treino(s) no Calendário.") : nil
    }

    /// Desliga. Com removeEvents, apaga o calendário "Treinos" criado pelo app (ou, num calendário da pessoa,
    /// só os eventos do app); sem, os eventos ficam lá e param de ser atualizados.
    func turnOff(removeEvents: Bool) {
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: Self.enabledKey)
        defer {
            defaults.removeObject(forKey: Self.eventsKey)
            eventCount = 0
            message = nil
            revision += 1
        }
        guard removeEvents, hasAccess else { return }

        if let created = defaults.string(forKey: Self.createdKey),
           defaults.string(forKey: Self.calendarKey) == created,
           let calendar = eventStore.calendar(withIdentifier: created) {
            try? eventStore.removeCalendar(calendar, commit: true)
            defaults.removeObject(forKey: Self.createdKey)
            defaults.removeObject(forKey: Self.calendarKey)
            return
        }

        let map = (defaults.dictionary(forKey: Self.eventsKey) as? [String: String]) ?? [:]
        for eventID in map.values {
            if let event = eventStore.event(withIdentifier: eventID) {
                try? eventStore.remove(event, span: .thisEvent, commit: true)
            }
        }
        if let id = defaults.string(forKey: Self.calendarKey), let calendar = eventStore.calendar(withIdentifier: id) {
            let cal = Calendar.current
            let start = cal.date(byAdding: .day, value: -Self.historyDays, to: Date()) ?? Date()
            let end = cal.date(byAdding: .year, value: 2, to: Date()) ?? Date()
            let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: [calendar])
            for event in eventStore.events(matching: predicate) where Self.workoutID(from: event.url) != nil {
                try? eventStore.remove(event, span: .thisEvent, commit: true)
            }
        }
    }

    // MARK: - Evento

    /// Preenche o evento; devolve true se algo mudou (só então grava).
    private func fill(_ event: EKEvent, with spec: WorkoutSpec, done: Bool, calendar: EKCalendar) -> Bool {
        guard let start = spec.fullDate else { return false }
        let cal = Calendar.current
        let timed = spec.date?.hour != nil
        var changed = false

        if event.calendar?.calendarIdentifier != calendar.calendarIdentifier {
            event.calendar = calendar
            changed = true
        }
        let title = (done ? "✓ " : "") + spec.name
        if event.title != title {
            event.title = title
            changed = true
        }
        if event.isAllDay != !timed {
            event.isAllDay = !timed
            changed = true
        }
        if timed {
            let end = start.addingTimeInterval(spec.calendarDuration)
            if event.startDate != start || event.endDate != end {
                event.startDate = start
                event.endDate = end
                changed = true
            }
        } else {
            let day = cal.startOfDay(for: start)
            if event.startDate == nil || !cal.isDate(event.startDate, inSameDayAs: day) {
                event.startDate = day
                event.endDate = day
                changed = true
            }
        }
        let notes = Self.notes(for: spec)
        if event.notes != notes {
            event.notes = notes
            changed = true
        }
        let url = Self.link(for: spec.id)
        if event.url != url {
            event.url = url
            changed = true
        }
        // Lembrete só para treino com hora, ainda por vir e não feito (descanso não lembra).
        let minutes = Self.alertMinutes
        let offsets: [TimeInterval] = (timed && !done && !spec.isRest && start > Date() && minutes >= 0) ? [TimeInterval(-minutes * 60)] : []
        if (event.alarms ?? []).map(\.relativeOffset) != offsets {
            event.alarms = offsets.map { EKAlarm(relativeOffset: $0) }
            changed = true
        }
        return changed
    }

    private static func notes(for spec: WorkoutSpec) -> String {
        func step(_ s: StepSpec) -> String {
            var text = "\(s.kind.label) \(Fmt.goal(s.goal))"
            if let range = Fmt.paceRange(s.pace, onlyFast: false) { text += " (\(range))" }
            return text
        }
        var lines: [String] = []
        if spec.activity == .running {
            if let warmup = spec.warmup { lines.append(step(warmup)) }
            for block in spec.blocks {
                let inner = block.steps.map(step).joined(separator: " + ")
                lines.append(block.iterations > 1 ? "\(block.iterations)× [\(inner)]" : inner)
            }
            if let cooldown = spec.cooldown { lines.append(step(cooldown)) }
            if spec.totalMeters > 0 { lines.append(String(localized: "Total: ") + Fmt.km(spec.totalMeters)) }
        }
        if let text = spec.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            if !lines.isEmpty { lines.append("") }
            lines.append(text)
        }
        if !lines.isEmpty { lines.append("") }
        lines.append(String(localized: "SportOS Training: mude o treino no app e este evento acompanha."))
        return lines.joined(separator: "\n")
    }

    // MARK: - Link

    static func link(for id: UUID) -> URL? {
        URL(string: "treinowatch://treino?id=\(id.uuidString)")
    }

    /// Id do treino num link treinowatch://treino?id=…
    static func workoutID(from url: URL?) -> String? {
        guard let url, url.scheme?.lowercased() == "treinowatch", url.host() == "treino" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "id" })?.value
    }
}
