import CoreLocation
import HealthKit
import SwiftUI
import UserNotifications

/// Resumo comemorativo de um treino feito: números, recorde pessoal, planejado × feito e sequência.
/// Abre sozinho ao voltar ao app depois de um treino e é para onde o aviso pós-treino leva.
struct WorkoutDoneView: View {
    let entry: HealthStore.Entry

    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(RecordsStore.self) private var records
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    @State private var analysis: WorkoutAnalysis?
    @State private var route: [CLLocation] = []
    @State private var sharing = false
    @State private var analyzing = false
    @State private var sharingToTeam = false

    private var spec: WorkoutSpec? {
        store.workouts.first { health.match(for: $0)?.id == entry.id }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                VStack(spacing: 12) {
                    ForEach(records.records(setBy: entry.id)) { record in
                        recordCard(record)
                    }
                    if let spec, spec.activity == .running, let plan = analysis?.stepResults(for: spec) {
                        planCard(plan.results)
                    }
                    streakCard
                    Button {
                        sharing = true
                    } label: {
                        Label("Compartilhar", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(InkButtonStyle())
                    if account.isSignedIn {
                        Button {
                            sharingToTeam = true
                        } label: {
                            Label("Mostrar no mural da equipe", systemImage: "megaphone.fill")
                        }
                        .font(.headline.weight(.heavy))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Brand.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    if entry.activity == .running {
                        Button("Ver análise completa") { analyzing = true }
                            .font(.headline.weight(.heavy))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Brand.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(Brand.background)
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .topTrailing) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Brand.inkSoft, in: Circle())
            }
            .accessibilityLabel("Fechar")
            .padding(.trailing, 16)
            .padding(.top, 8)
        }
        .sheet(isPresented: $sharing) {
            ShareCardSheet(stats: shareStats, locations: route, brands: ShareCardStats.brands(account))
        }
        .sheet(isPresented: $sharingToTeam) {
            ShareToTeamSheet(ref: entry.id.uuidString, title: spec?.name ?? entry.typeName,
                             numbers: teamNumbers, record: records.records(setBy: entry.id).first.map(Self.recordText))
        }
        .sheet(isPresented: $analyzing) {
            WorkoutAnalysisView(entry: entry, spec: spec)
        }
        .task {
            // O percurso vem primeiro: é o que o cartão de compartilhar precisa (antes chegava depois da análise,
            // e quem tocava em Compartilhar logo via um cartão preto, sem mapa).
            if !entry.isIndoor { route = await health.routeWhenReady(for: entry) }
            await records.update(health: health)
            analysis = await health.analysis(for: entry.id)
        }
    }

    private var shareStats: ShareCardStats {
        ShareCardStats(title: spec?.name ?? entry.typeName,
                       date: Fmt.format(entry.start, "EEEE, d/M"),
                       distance: entry.meters.flatMap { $0 > 0 ? Fmt.km($0) : nil },
                       duration: Fmt.duration(entry.duration),
                       pace: entry.pace.map { Fmt.paceUnit($0) },
                       record: records.records(setBy: entry.id).first.map(Self.recordText))
    }

    /// Distância e tempo (e ritmo, na corrida) para o mural, quando a pessoa escolhe mostrar.
    private var teamNumbers: String? {
        var parts: [String] = []
        if let meters = entry.meters, meters > 0 { parts.append(Fmt.km(meters)) }
        parts.append(Fmt.duration(entry.duration))
        if entry.activity == .running, let pace = entry.pace { parts.append(Fmt.paceUnit(pace)) }
        return parts.joined(separator: " · ")
    }

    static func recordText(_ record: RecordsStore.Record) -> String {
        record.meters == RecordsStore.distances.first || RecordsStore.distances.contains(record.meters)
            ? String(localized: "Recorde: \(RecordsStore.label(record.meters)) em \(Fmt.duration(record.seconds))")
            : String(localized: "Corrida mais longa: \(Fmt.km(record.meters))")
    }

    // MARK: - Partes

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: "checkmark")
                    .font(.title.weight(.black))
                    .foregroundStyle(Brand.ink)
                    .frame(width: 64, height: 64)
                    .background(Brand.primary, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(spec?.name ?? entry.typeName) · \(Fmt.format(entry.start, "EEE d/M, HH:mm"))")
                        .font(.footnote.weight(.heavy))
                        .foregroundStyle(Brand.primary)
                        .lineLimit(2)
                    Text("Treino feito!")
                        .font(.largeTitle.weight(.black))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            // Espaço do botão de fechar, que fica por cima deste canto.
            .padding(.trailing, 40)
            HStack(spacing: 10) {
                if let meters = entry.meters, meters > 0 {
                    stat(Fmt.km(meters), String(localized: "distância"))
                }
                stat(Fmt.duration(entry.duration), String(localized: "tempo"))
                if entry.activity == .running, let pace = entry.pace {
                    stat(Fmt.paceNumber(pace), String(localized: "ritmo /\(UnitSystem.distanceSymbol)"))
                } else if let hr = entry.averageHeartRate {
                    stat("\(Int(hr.rounded()))", String(localized: "FC média"))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.top, 72)
        .padding(.bottom, 26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.ink, in: UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32, style: .continuous))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.title3.weight(.black).monospacedDigit())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(label)
                .font(.caption.weight(.bold))
                .foregroundStyle(Brand.inkMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.inkSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func recordCard(_ record: RecordsStore.Record) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "trophy.fill")
                .font(.title)
            VStack(alignment: .leading, spacing: 1) {
                Text("Recorde pessoal")
                    .font(.footnote.weight(.heavy))
                Text(RecordsStore.distances.contains(record.meters)
                     ? String(localized: "\(RecordsStore.label(record.meters)) em \(Fmt.duration(record.seconds))")
                     : String(localized: "Corrida mais longa: \(Fmt.km(record.meters))"))
                    .font(.title3.weight(.black))
                if let previous = record.previousSeconds, RecordsStore.distances.contains(record.meters) {
                    Text("\(Int((previous - record.seconds).rounded())) s abaixo da marca anterior (\(Fmt.duration(previous)))")
                        .font(.footnote.weight(.bold))
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Brand.ink)
        .brandCard(Brand.primary)
    }

    private func planCard(_ results: [WorkoutAnalysis.StepResult]) -> some View {
        let work = results.filter { $0.step.kind == .work && $0.pace != nil }
        var onTarget = 0, fast = 0, slow = 0
        for r in work {
            switch r.verdict {
            case .onTarget: onTarget += 1
            case .tooFast: fast += 1
            case .tooSlow: slow += 1
            case .noTarget: break
            }
        }
        let judged = onTarget + fast + slow
        return VStack(alignment: .leading, spacing: 10) {
            Text("Planejado × feito")
                .font(.headline.weight(.heavy))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(work.prefix(12)) { r in
                        VStack(spacing: 1) {
                            Text(Fmt.paceNumber(r.pace ?? 0))
                                .font(.subheadline.weight(.black).monospacedDigit())
                            Text(label(of: r.verdict))
                                .font(.caption2.weight(.heavy))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                        .frame(minWidth: 52)
                        .foregroundStyle(foreground(of: r.verdict))
                        .background(background(of: r.verdict), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            if judged > 0 {
                Text(fast > slow
                     ? String(localized: "\(onTarget) de \(judged) etapas no alvo. \(fast) saíram rápidas: segure a largada na próxima.")
                     : slow > 0
                        ? String(localized: "\(onTarget) de \(judged) etapas no alvo. \(slow) ficaram abaixo do ritmo.")
                        : String(localized: "Todas as \(judged) etapas com alvo ficaram no ritmo."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .brandCard()
    }

    private func label(of verdict: WorkoutAnalysis.Verdict) -> String {
        switch verdict {
        case .onTarget: return String(localized: "no alvo")
        case .tooFast: return String(localized: "rápido")
        case .tooSlow: return String(localized: "lento")
        case .noTarget: return String(localized: "livre")
        }
    }

    private func background(of verdict: WorkoutAnalysis.Verdict) -> Color {
        switch verdict {
        case .onTarget: return Brand.successSoft
        case .tooFast: return Brand.accentSoft
        case .tooSlow: return Brand.accentSoft
        case .noTarget: return Brand.fill
        }
    }

    private func foreground(of verdict: WorkoutAnalysis.Verdict) -> Color {
        switch verdict {
        case .onTarget: return Brand.successText
        case .tooFast: return Brand.onAccentSoft
        case .tooSlow, .noTarget: return .primary
        }
    }

    private var streakCard: some View {
        let streak = Journey.streakWeeks(health.entries)
        let goal = Journey.weekGoal(health: health, plan: store.plannedWorkouts)
        let left = max(0, goal.planned - goal.done)
        return HStack(spacing: 12) {
            Image(systemName: "flame.fill")
                .font(.title2)
                .foregroundStyle(Brand.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(streak == 1 ? String(localized: "1 semana com treino") : String(localized: "\(streak) semanas seguidas"))
                    .font(.headline.weight(.heavy))
                Text(left == 0 ? String(localized: "Meta da semana fechada")
                     : left == 1 ? String(localized: "Falta 1 treino para fechar a meta desta semana")
                     : String(localized: "Faltam \(left) treinos para fechar a meta desta semana"))
                    .font(.footnote.weight(.bold))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Brand.onAccentSoft)
        .brandCard(Brand.accentSoft)
    }
}

/// Aviso logo depois do treino: o app Saúde acorda o app quando um treino novo é gravado.
/// Funciona com o app fechado, por isso não depende das telas nem dos stores.
///
/// Com o iPhone bloqueado (o caso comum: ele está no bolso quando o relógio termina o treino), o app Saúde avisa
/// que há treino novo mas não deixa ler os dados. Aí sai um aviso sem números; os números aparecem ao abrir o app.
enum WorkoutNotifier {
    private static let store = HKHealthStore()
    private static var query: HKObserverQuery?
    private static let notifiedKey = "ultimoTreinoAvisado"
    private static let genericKey = "ultimoAvisoSemNumeros"
    static let celebratedKey = "ultimoTreinoComemorado"
    /// Última vez que o app Saúde acordou o app e o que aconteceu (para conferir se o aviso está funcionando).
    static let logKey = "avisoTreinoUltimoEvento"
    /// A gravação pelo iPhone acabou de salvar um treino com o app aberto: o resumo já aparece na tela, sem notificação.
    static var suppressUntil: Date?

    static func start() {
        guard HKHealthStore.isHealthDataAvailable(), query == nil,
              UserDefaults.standard.bool(forKey: HealthStore.allowedKey) else { return }
        let observer = HKObserverQuery(sampleType: .workoutType(), predicate: nil) { _, completion, _ in
            Task {
                await notifyLatest()
                completion()
            }
        }
        query = observer
        store.execute(observer)
        store.enableBackgroundDelivery(for: .workoutType(), frequency: .immediate) { ok, error in
            if !ok { Task { await log("o iOS recusou a entrega em segundo plano: \(error?.localizedDescription ?? "?")") } }
        }
    }

    private static func log(_ text: String) {
        UserDefaults.standard.set(Fmt.fixed(Date(), "dd/MM HH:mm") + " · " + text, forKey: logKey)
    }

    private static func notifyLatest() async {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-2 * 3600), end: nil))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        let workout: HKWorkout?
        do {
            workout = try await descriptor.result(for: store).first
        } catch {
            await notifyWithoutNumbers()
            return
        }
        guard let workout else { return }
        let id = workout.uuid.uuidString
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: notifiedKey) != id, defaults.string(forKey: celebratedKey) != id else { return }
        defaults.set(id, forKey: notifiedKey)
        if let suppressUntil, suppressUntil > Date() { return }
        // Já saiu o aviso sem números para este treino (o iPhone estava bloqueado): não avisa duas vezes.
        if let generic = defaults.object(forKey: genericKey) as? Date, generic >= workout.endDate { return }

        var parts: [String] = []
        let meters = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
        if meters > 100 { parts.append(Fmt.km(meters)) }
        parts.append(Fmt.duration(workout.duration))
        if workout.workoutActivityType == .running, meters > 100 {
            parts.append(Fmt.paceUnit(workout.duration / (meters / 1000)))
        }
        let body = String(localized: "Mais um treino concluído:") + " " + parts.joined(separator: " · ") + ". "
            + String(localized: "Toque para ver o resumo e o que saiu do plano.")
        let sent = await post(id: "treino-\(id)", body: body)
        log(sent ? "aviso com os números do treino" : "treino novo, mas as notificações estão desligadas")
    }

    /// iPhone bloqueado: sabemos que há treino novo, mas não dá para ler distância nem tempo.
    private static func notifyWithoutNumbers() async {
        guard !UIApplication.shared.isProtectedDataAvailable else {
            log("não consegui ler o treino no app Saúde")
            return
        }
        // Ao ser aberto pelo iOS, o observador sempre chama uma vez. Se quem abriu foi a atualização em segundo
        // plano (e não um treino novo), essa chamada não quer dizer nada.
        try? await Task.sleep(for: .seconds(3))
        if let refresh = BackgroundRefresh.lastRun, refresh > Date().addingTimeInterval(-60) { return }
        let defaults = UserDefaults.standard
        // Strava, Runna e outros gravam o mesmo treino no app Saúde logo depois: um aviso só.
        if let last = defaults.object(forKey: genericKey) as? Date, last > Date().addingTimeInterval(-3 * 3600) { return }
        defaults.set(Date(), forKey: genericKey)
        let sent = await post(id: "treino-concluido", body: String(localized: "Mais um treino concluído. Toque para ver o resumo e o que saiu do plano."))
        log(sent ? "aviso sem números (iPhone bloqueado)" : "treino novo com o iPhone bloqueado, mas as notificações estão desligadas")
    }

    private static func post(id: String, body: String) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return false }
        let name = (UserDefaults.standard.string(forKey: AccountStore.userNameKey) ?? "")
            .split(separator: " ").first.map(String.init) ?? ""
        let content = UNMutableNotificationContent()
        content.title = name.isEmpty ? String(localized: "Muito bem! Treino feito.") : String(localized: "Muito bem, \(name)! Treino feito.")
        content.body = body
        content.sound = .default
        return (try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))) != nil
    }
}
