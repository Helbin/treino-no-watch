import Foundation
import HealthKit
import CoreLocation
import Observation

/// Lê do app Saúde os treinos feitos (corridas e musculação). Só leitura.
@MainActor
@Observable
final class HealthStore {
    struct Entry: Identifiable {
        let id: UUID
        let start: Date
        let duration: TimeInterval
        let activity: ActivityKind?
        let typeName: String
        let meters: Double?
        var averageHeartRate: Double?
        /// Treino em ambiente fechado (esteira): não tem rota.
        var isIndoor = false
        /// App ou aparelho que gravou o treino (ex.: "Apple Watch de Ana", "Zepp", "COROS").
        var source: String? = nil
        /// Caminhada (conta nos desafios do mês).
        var isWalking = false

        /// Ritmo médio em segundos por km (corridas).
        var pace: Double? {
            guard let meters, meters > 100 else { return nil }
            return duration / (meters / 1000)
        }
    }

    struct WeekSummary: Identifiable {
        var id: Date { weekStart }
        let weekStart: Date
        let runKm: Double
        let runs: Int
        let longestKm: Double
        let strengthSessions: Int
    }

    var entries: [Entry] = []
    var message: String?
    var isLoading = false
    var lastLoad: Date?

    /// A pessoa viu a explicação e ligou o app Saúde (ou já tinha dado acesso numa versão anterior).
    static let allowedKey = "saudeLiberado"
    /// "Agora não" na explicação: não mostra de novo sozinho (dá para ligar em Perfil → App Saúde).
    static let introDismissedKey = "saudeExplicacaoDispensada"
    private(set) var allowed = UserDefaults.standard.bool(forKey: HealthStore.allowedKey)
    private(set) var introDismissed = UserDefaults.standard.bool(forKey: HealthStore.introDismissedKey)
    /// Já conferiu se o pedido de acesso foi feito antes (evita mostrar a explicação a quem já tinha liberado).
    private(set) var checkedPreviousRequest = false

    private let store = HKHealthStore()

    /// Treinos originais do app Saúde, para buscar as métricas completas sob demanda.
    @ObservationIgnored private var workouts: [UUID: HKWorkout] = [:]
    @ObservationIgnored private var metricsCache: [UUID: WorkoutMetrics] = [:]
    @ObservationIgnored private var analysisCache: [UUID: WorkoutAnalysis] = [:]
    @ObservationIgnored private var routeCache: [UUID: [CLLocation]] = [:]

    /// Maior frequência cardíaca vista nos treinos carregados; base das zonas de FC.
    private(set) var observedMaxHeartRate: Double?

    /// VO2 máx estimado pelo relógio: valor mais recente e o de cerca de 4 semanas antes.
    private(set) var vo2Max: (current: Double, previous: Double?)?
    /// Medidas do corpo registradas no app Saúde (idade, altura, peso, composição).
    private(set) var body: BodyMeasures?

    /// Parciais por km (s) e tempo em cada zona (s) de uma corrida: o resumo que vai para o professor e o Claude.
    struct HistoryDetail {
        let splits: [Int]
        let zones: [Int]
    }

    @ObservationIgnored private var detailCache: [UUID: HistoryDetail] = [:]

    func detail(for id: UUID) -> HistoryDetail? { detailCache[id] }

    /// Calcula o resumo das corridas mais recentes (só as que ainda não têm), antes de sincronizar com a nuvem.
    func prefetchDetails(limit: Int = 10) async {
        for entry in entries.filter({ $0.activity == .running }).prefix(limit) where detailCache[entry.id] == nil {
            guard let analysis = await analysis(for: entry.id), !analysis.isEmpty else { continue }
            detailCache[entry.id] = HistoryDetail(splits: analysis.kmSplitSeconds(),
                                                  zones: analysis.zones.map { Int($0.seconds.rounded()) })
        }
    }

    /// Idade, sexo, altura e as medidas mais recentes de peso e composição. Fica nil quando não há nada registrado.
    private func loadBody() async {
        var body = BodyMeasures()
        if let birth = try? store.dateOfBirthComponents(), let date = Calendar.current.date(from: birth) {
            body.age = Calendar.current.dateComponents([.year], from: date, to: Date()).year
        }
        switch (try? store.biologicalSex())?.biologicalSex {
        case .male: body.sex = "masculino"
        case .female: body.sex = "feminino"
        default: break
        }
        func latest(_ id: HKQuantityTypeIdentifier) async -> HKQuantitySample? {
            let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id))],
                                                     sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
            return try? await descriptor.result(for: store).first
        }
        body.heightMeters = await latest(.height)?.quantity.doubleValue(for: .meter())
        if let weight = await latest(.bodyMass) {
            body.weightKg = weight.quantity.doubleValue(for: .gramUnit(with: .kilo))
            body.weightDate = weight.startDate
        }
        // Composição de mais de um ano atrás já não descreve a pessoa.
        let recent = Date().addingTimeInterval(-365 * 86_400)
        if let fat = await latest(.bodyFatPercentage), fat.startDate >= recent {
            body.fatPercent = fat.quantity.doubleValue(for: .percent()) * 100
        }
        if let lean = await latest(.leanBodyMass), lean.startDate >= recent {
            body.leanKg = lean.quantity.doubleValue(for: .gramUnit(with: .kilo))
        }
        self.body = body.isEmpty ? nil : body
    }

    private func loadVO2Max() async {
        let start = Calendar.current.date(byAdding: .day, value: -120, to: Date())
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.vo2Max),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        guard let samples = try? await descriptor.result(for: store), let latest = samples.first else {
            vo2Max = nil
            return
        }
        let unit = HKUnit(from: "ml/kg*min")
        let cutoff = latest.startDate.addingTimeInterval(-28 * 86_400)
        let previous = samples.first { $0.startDate <= cutoff }
        vo2Max = (latest.quantity.doubleValue(for: unit), previous?.quantity.doubleValue(for: unit))
    }

    /// Tudo o que o app lê do Saúde. Tipos novos fazem o iOS mostrar a folha de permissão de novo.
    static let readTypes: Set<HKObjectType> = [
        HKObjectType.workoutType(),
        HKSeriesType.workoutRoute(),
        HKQuantityType(.distanceWalkingRunning),
        HKQuantityType(.heartRate),
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.stepCount),
        HKQuantityType(.runningPower),
        HKQuantityType(.runningSpeed),
        HKQuantityType(.runningStrideLength),
        HKQuantityType(.runningVerticalOscillation),
        HKQuantityType(.runningGroundContactTime),
        HKQuantityType(.vo2Max),
        HKQuantityType(.heartRateRecoveryOneMinute),
        // Sono: para comparar a noite passada com o normal da pessoa (ver SleepStore).
        HKCategoryType(.sleepAnalysis),
        // Medidas do corpo: para o plano considerar idade, peso, altura e composição (ver BodyMeasures).
        HKQuantityType(.bodyMass),
        HKQuantityType(.height),
        HKQuantityType(.bodyFatPercentage),
        HKQuantityType(.leanBodyMass),
        HKCharacteristicType(.dateOfBirth),
        HKCharacteristicType(.biologicalSex),
    ]

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Métricas completas de um treino feito (calorias, cadência, potência, elevação, clima…).
    func metrics(for id: UUID) async -> WorkoutMetrics? {
        if let cached = metricsCache[id] { return cached }
        guard let workout = workouts[id] else { return nil }
        let metrics = await WorkoutMetrics.load(workout, store: store)
        metricsCache[id] = metrics
        return metrics
    }

    /// Rota (GPS) de um treino feito; vazia na esteira ou sem permissão.
    func route(for id: UUID) async -> [CLLocation] {
        if let cached = routeCache[id] { return cached }
        guard let workout = workouts[id] else { return [] }
        let route = await RouteLoader.load(workout, store: store)
        routeCache[id] = route
        return route
    }

    /// Parciais, zonas e linha do tempo de um treino feito.
    func analysis(for id: UUID) async -> WorkoutAnalysis? {
        if let cached = analysisCache[id], cached.splitMeters == UnitSystem.metersPerUnit { return cached }
        guard let workout = workouts[id] else { return nil }
        let analysis = await WorkoutAnalysis.load(workout, store: store, maxHeartRate: observedMaxHeartRate ?? 190)
        analysisCache[id] = analysis
        return analysis
    }

    /// Mostra a explicação antes do pedido do sistema (só uma vez, e só se fizer sentido).
    var shouldShowIntro: Bool { isAvailable && checkedPreviousRequest && !allowed && !introDismissed }

    /// Versões anteriores pediam acesso ao abrir. Se o pedido já foi feito, segue como liberado, sem explicação nova.
    func checkPreviousRequest() async {
        defer { checkedPreviousRequest = true }
        guard isAvailable, !allowed else { return }
        if let status = try? await store.statusForAuthorizationRequest(toShare: Set<HKSampleType>(), read: Self.readTypes),
           status == .unnecessary {
            setAllowed()
        }
    }

    /// "Continuar" na explicação ou "Ligar o app Saúde" nos Ajustes: pede o acesso e lê.
    func allowAndLoad() async {
        setAllowed()
        await load()
    }

    func dismissIntro() {
        introDismissed = true
        UserDefaults.standard.set(true, forKey: Self.introDismissedKey)
        message = String(localized: "App Saúde desligado. Para marcar o que foi feito e ver o histórico, ligue em Você → Ajustes → Conta e privacidade → App Saúde.")
    }

    private func setAllowed() {
        allowed = true
        UserDefaults.standard.set(true, forKey: Self.allowedKey)
    }

    /// Linha do tempo de um treino sem guardar em memória (para varrer muitos treinos em busca de recordes).
    func timeline(for id: UUID) async -> WorkoutAnalysis? {
        guard let workout = workouts[id] else { return nil }
        let analysis = await WorkoutAnalysis.load(workout, store: store, maxHeartRate: observedMaxHeartRate ?? 190)
        return analysis.isEmpty ? nil : analysis
    }

    /// Lê um ano de treinos: o nível e os recordes olham o ano inteiro; os resumos semanais, as últimas 12 semanas.
    func load(weeks: Int = 53) async {
        guard isAvailable else {
            message = String(localized: "O app Saúde não está disponível neste aparelho.")
            return
        }
        // Sem a pessoa ter visto a explicação, não pede acesso (o pedido do sistema só aparece uma vez).
        guard allowed else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            try await store.requestAuthorization(toShare: Set<HKSampleType>(), read: Self.readTypes)
        } catch {
            message = String(localized: "Não consegui pedir acesso ao app Saúde: \(error.localizedDescription)")
            return
        }

        let start = Calendar.current.date(byAdding: .day, value: -7 * weeks, to: Date()) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        do {
            let workouts = try await descriptor.result(for: store)
            self.workouts = Dictionary(workouts.map { ($0.uuid, $0) }, uniquingKeysWith: { first, _ in first })
            metricsCache = metricsCache.filter { self.workouts[$0.key] != nil }
            analysisCache = [:]
            routeCache = routeCache.filter { self.workouts[$0.key] != nil }
            observedMaxHeartRate = workouts.compactMap {
                $0.statistics(for: HKQuantityType(.heartRate))?.maximumQuantity()?
                    .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            }.max()
            let distanceType = HKQuantityType(.distanceWalkingRunning)
            let heartType = HKQuantityType(.heartRate)
            let bpm = HKUnit.count().unitDivided(by: .minute())
            entries = workouts.map { w in
                Entry(
                    id: w.uuid,
                    start: w.startDate,
                    duration: w.duration,
                    activity: Self.activity(of: w.workoutActivityType),
                    typeName: Self.typeName(of: w.workoutActivityType, indoor: Self.isIndoor(w)),
                    meters: w.statistics(for: distanceType)?.sumQuantity()?.doubleValue(for: .meter()),
                    averageHeartRate: w.statistics(for: heartType)?.averageQuantity()?.doubleValue(for: bpm),
                    isIndoor: Self.isIndoor(w),
                    source: w.sourceRevision.source.name,
                    isWalking: w.workoutActivityType == .walking
                )
            }
            // Treinos gravados pelo iPhone não trazem FC própria: a do Apple Watch (ou do fone) usado junto fica no
            // app Saúde no mesmo período.
            let ownBundle = Bundle.main.bundleIdentifier
            for i in entries.indices where entries[i].averageHeartRate == nil {
                guard let w = self.workouts[entries[i].id], w.sourceRevision.source.bundleIdentifier == ownBundle else { continue }
                entries[i].averageHeartRate = await WorkoutMetrics.periodHeartRate(w, store: store)?.average
            }
            message = entries.isEmpty
                ? String(localized: "Nenhum treino encontrado. Se você negou o acesso, libere em Ajustes > Saúde > Acesso a Dados > Treino no Watch.")
                : nil
            lastLoad = Date()
            await loadVO2Max()
            await loadBody()
        } catch {
            message = String(localized: "Erro ao ler o app Saúde: \(error.localizedDescription)")
        }
    }

    /// Treino feito no mesmo dia e da mesma modalidade de um treino planejado.
    func match(for spec: WorkoutSpec) -> Entry? {
        guard let date = spec.fullDate else { return nil }
        let cal = Calendar.current
        return entries.first { $0.activity == spec.activity && cal.isDate($0.start, inSameDayAs: date) }
    }

    /// Resumo por semana (segunda a domingo), da mais recente para a mais antiga.
    func weeklySummaries(weeks: Int = 12) -> [WeekSummary] {
        let cal = Calendar.mondayFirst
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return [] }
        return (0..<weeks).compactMap { offset in
            guard let weekStart = cal.date(byAdding: .weekOfYear, value: -offset, to: thisWeek),
                  let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return nil }
            let inWeek = entries.filter { $0.start >= weekStart && $0.start < weekEnd }
            let runs = inWeek.filter { $0.activity == .running }
            let kms = runs.map { ($0.meters ?? 0) / 1000 }
            return WeekSummary(weekStart: weekStart,
                               runKm: kms.reduce(0, +),
                               runs: runs.count,
                               longestKm: kms.max() ?? 0,
                               strengthSessions: inWeek.filter { $0.activity == .strength }.count)
        }
    }

    private static func activity(of type: HKWorkoutActivityType) -> ActivityKind? {
        switch type {
        case .running: return .running
        case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining: return .strength
        default: return nil
        }
    }

    private static func isIndoor(_ workout: HKWorkout) -> Bool {
        (workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool) ?? false
    }

    private static func typeName(of type: HKWorkoutActivityType, indoor: Bool = false) -> String {
        if type == .running && indoor { return String(localized: "Corrida na esteira") }
        switch type {
        case .running: return String(localized: "Corrida")
        case .walking: return String(localized: "Caminhada")
        case .traditionalStrengthTraining: return String(localized: "Musculação")
        case .functionalStrengthTraining: return String(localized: "Treino funcional")
        case .coreTraining: return String(localized: "Core")
        case .swimming: return String(localized: "Natação")
        case .cycling: return String(localized: "Ciclismo")
        case .hiking: return String(localized: "Trilha")
        default: return String(localized: "Outro treino")
        }
    }
}

extension Calendar {
    /// Calendário com a semana começando na segunda-feira.
    static var mondayFirst: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2
        return cal
    }
}
