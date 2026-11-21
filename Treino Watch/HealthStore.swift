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
        /// Gravado por este app (pelo iPhone): só esses o app pode apagar do app Saúde.
        var isOwn = false

        /// Gravado por um Apple Watch.
        var isWatch = false

        /// Corrida curta demais para contar (menos de 1 km ou de 5 min): relógio iniciado sem querer ou treino partido.
        /// Aparece na lista, mas fica fora do volume da semana e da contagem de corridas.
        var isFragment: Bool {
            activity == .running && !isWalking && ((meters.map { $0 < 1000 } ?? false) || duration < 300)
        }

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
    /// Todos os treinos lidos, inclusive os repetidos (mesmo treino em dois aparelhos), para Você → Atividades.
    private(set) var allEntries: [Entry] = []
    /// Treinos repetidos que não contam (fica o do relógio).
    private(set) var duplicateIDs: Set<UUID> = []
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
    /// Resumo por dia (sono e sinais de recuperação) das últimas 8 semanas, para o servidor.
    private(set) var readinessDays: [DayUpload] = []
    /// Esforço de cada treino (1 a 10), quando o relógio registra: o informado pela pessoa vale mais que o estimado.
    private(set) var efforts: [UUID: Double] = [:]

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
    /// Sinais de recuperação das últimas 8 semanas (mais 4 para o normal da temperatura) e o esforço dos treinos.
    private func loadReadiness() async {
        let since = Calendar.current.date(byAdding: .day, value: -56, to: Date()) ?? Date()
        let withBaseline = Calendar.current.date(byAdding: .day, value: -84, to: Date()) ?? Date()
        func samples(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, from start: Date) async -> [(date: Date, value: Double)] {
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
                sortDescriptors: [SortDescriptor(\.startDate)]
            )
            let found = (try? await descriptor.result(for: store)) ?? []
            // O dia é o da manhã: a leitura da noite conta para o dia em que a pessoa acordou.
            return found.map { ($0.endDate, $0.quantity.doubleValue(for: unit)) }
        }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let resting = ReadinessMath.dailyAverages(await samples(.restingHeartRate, bpm, from: since))
        let hrv = ReadinessMath.dailyAverages(await samples(.heartRateVariabilitySDNN, .secondUnit(with: .milli), from: since))
        let breathing = ReadinessMath.dailyAverages(await samples(.respiratoryRate, bpm, from: since))
        let temperature = ReadinessMath.dailyAverages(await samples(.appleSleepingWristTemperature, .degreeCelsius(), from: withBaseline))
        let nights = await SleepStore.nights(days: 56, store: store) ?? []
        readinessDays = ReadinessMath.days(nights: nights, restingHr: resting, hrv: hrv, respiratory: breathing,
                                           wristTemperature: temperature, since: since)

        // Esforço: a amostra cobre o horário do treino. O informado pela pessoa ganha do estimado.
        let effortUnit = HKUnit.appleEffortScore()
        let estimated = await samples(.estimatedWorkoutEffortScore, effortUnit, from: withBaseline)
        let rated = await samples(.workoutEffortScore, effortUnit, from: withBaseline)
        var found: [UUID: Double] = [:]
        for entry in allEntries {
            let end = entry.start.addingTimeInterval(entry.duration)
            let inside = { (s: (date: Date, value: Double)) in s.date >= entry.start && s.date <= end.addingTimeInterval(600) }
            if let value = rated.last(where: inside)?.value ?? estimated.last(where: inside)?.value {
                found[entry.id] = (value * 10).rounded() / 10
            }
        }
        efforts = found
    }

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
        // Prontidão: sinais de recuperação para o plano aliviar a semana quando pioram juntos (ver ReadinessMath).
        HKQuantityType(.restingHeartRate),
        HKQuantityType(.heartRateVariabilitySDNN),
        HKQuantityType(.respiratoryRate),
        HKQuantityType(.appleSleepingWristTemperature),
        // Esforço de cada treino (1 a 10): o informado pela pessoa no relógio e o estimado.
        HKQuantityType(.workoutEffortScore),
        HKQuantityType(.estimatedWorkoutEffortScore),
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
        // Vazia não fica guardada: o relógio passa o GPS ao iPhone depois do treino, às vezes bem depois,
        // e guardar o vazio deixava o treino sem mapa até o app ser fechado.
        if !route.isEmpty { routeCache[id] = route }
        return route
    }

    /// Rota de um treino feito, esperando o GPS chegar do relógio. Logo depois do treino o app Saúde
    /// costuma ter o treino e ainda não a rota: enquanto a tela estiver aberta, tenta de novo por uns minutos.
    /// Só para treinos das últimas 24 horas; os mais antigos já chegaram, ou não têm rota.
    func routeWhenReady(for entry: Entry) async -> [CLLocation] {
        let delays: [Duration] = [.seconds(5), .seconds(5), .seconds(10), .seconds(20), .seconds(30),
                                  .seconds(30), .seconds(60), .seconds(60), .seconds(60)]
        var route = await route(for: entry.id)
        guard route.isEmpty, entry.start.addingTimeInterval(entry.duration) > Date().addingTimeInterval(-24 * 3600) else {
            return route
        }
        for delay in delays {
            try? await Task.sleep(for: delay)
            if Task.isCancelled { break }
            route = await self.route(for: entry.id)
            if !route.isEmpty { break }
        }
        return route
    }

    /// Apaga do app Saúde um treino gravado por este app, com a rota e as amostras que o app gravou no horário dele.
    /// Treinos de outros aparelhos (relógio, outros apps) o iOS não deixa apagar: isso é feito no app Saúde.
    func deleteOwn(_ entry: Entry) async throws {
        guard entry.isOwn, let workout = workouts[entry.id] else { return }
        var objects: [HKObject] = [workout]
        let routes = HKSampleQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
                                             sortDescriptors: [])
        objects += (try? await routes.result(for: store)) ?? []
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate),
            HKQuery.predicateForObjects(from: [workout.sourceRevision.source]),
        ])
        for type in [HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate)] {
            let samples = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: mine)], sortDescriptors: [])
            objects += (try? await samples.result(for: store)) ?? []
        }
        try await store.delete(objects)
        await load()
    }

    #if DEBUG
    /// Percurso do último treino gravado por este app, ponto a ponto (precisão, velocidade e erro da velocidade), em
    /// JSON na pasta Documentos. Serve para refazer a conta da distância no Mac e comparar com o relógio.
    func exportLastOwnRoute() async -> URL? {
        let own = Bundle.main.bundleIdentifier
        guard let workout = workouts.values
            .filter({ $0.sourceRevision.source.bundleIdentifier == own })
            .max(by: { $0.startDate < $1.startDate }) else { return nil }
        let locations = await RouteLoader.load(workout, store: store, maxAccuracy: .infinity)
        struct Export: Encodable {
            let start: Date, end: Date, meters: Double?, source: String
            let points: [TrackPoint]
        }
        let export = Export(
            start: workout.startDate, end: workout.endDate,
            meters: workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()),
            source: workout.sourceRevision.source.name,
            points: locations.map {
                TrackPoint(time: $0.timestamp, latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude,
                           altitude: $0.altitude, accuracy: $0.horizontalAccuracy, verticalAccuracy: $0.verticalAccuracy,
                           speed: $0.speed, course: $0.course, speedAccuracy: $0.speedAccuracy)
            })
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(export),
              let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = docs.appendingPathComponent("rota-iphone-\(Fmt.format(workout.startDate, "yyyy-MM-dd-HHmm")).json")
        try? data.write(to: url)
        return url
    }
    #endif

    /// Detalhe de um treino feito no formato do servidor: cada etapa contra o planejado (quando há treino do
    /// calendário vinculado), parciais, sinais e série reduzida. Nil se o treino não está mais no app Saúde.
    func detailWire(for entry: Entry, spec: WorkoutSpec?, signature: String) async -> ActivityDetailWire? {
        guard let workout = workouts[entry.id], let activity = entry.activity else { return nil }
        let input = await WorkoutDetailLoader.input(for: workout, spec: spec, store: store,
                                                    maxHeartRate: observedMaxHeartRate ?? 190)
        let result = WorkoutDetailMath.compute(input)
        var wire = ActivityDetailWire(date: Fmt.fixed(entry.start, "yyyy-MM-dd"), activity: WireCodes.activity(activity),
                                      calcVersion: WorkoutDetailMath.version)
        wire.startedAt = Fmt.fixed(entry.start, "yyyy-MM-dd'T'HH:mm")
        wire.signature = signature
        wire.workoutId = spec?.id.uuidString.lowercased()
        wire.stepsSource = result.stepsSource
        wire.summary = result.summary
        wire.zones = result.zones
        wire.splits = result.splits
        wire.driftPct = result.driftPct
        wire.driftBasis = result.driftBasis
        wire.adherence = result.adherence
        wire.steps = result.steps
        wire.signals = result.signals.isEmpty ? nil : result.signals
        wire.series = result.series
        return wire
    }

    #if DEBUG
    /// Como o app Saúde gravou a estrutura dos treinos dos últimos `days` dias (atividades, eventos e seus
    /// metadados), em JSON na pasta Documentos. Serve para conferir como as etapas de um treino personalizado ficam
    /// gravadas. Sem números de saúde: só horários, tipos e quantidades.
    func exportWorkoutStructure(days: Int = 14) -> URL? {
        struct Mark: Encodable { let type: String; let start: Double; let end: Double; let metadata: [String: String] }
        struct Item: Encodable {
            let start: Date, seconds: Double, type: UInt, source: String, product: String?
            let metadataKeys: [String]
            let activities: [Mark], events: [Mark]
        }
        func text(_ metadata: [String: Any]?) -> [String: String] {
            (metadata ?? [:]).mapValues { "\($0)" }
        }
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        let items = workouts.values.filter { $0.startDate >= since }.sorted { $0.startDate < $1.startDate }.map { w in
            Item(start: w.startDate, seconds: w.endDate.timeIntervalSince(w.startDate), type: w.workoutActivityType.rawValue,
                 source: w.sourceRevision.source.name, product: w.sourceRevision.productType,
                 metadataKeys: (w.metadata ?? [:]).keys.sorted(),
                 activities: w.workoutActivities.map {
                     Mark(type: "activity:\($0.workoutConfiguration.activityType.rawValue)",
                          start: $0.startDate.timeIntervalSince(w.startDate),
                          end: ($0.endDate ?? w.endDate).timeIntervalSince(w.startDate), metadata: text($0.metadata))
                 },
                 events: (w.workoutEvents ?? []).map {
                     Mark(type: "event:\($0.type.rawValue)", start: $0.dateInterval.start.timeIntervalSince(w.startDate),
                          end: $0.dateInterval.end.timeIntervalSince(w.startDate), metadata: text($0.metadata))
                 })
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(items),
              let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = docs.appendingPathComponent("estrutura-treinos.json")
        try? data.write(to: url)
        return url
    }
    #endif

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
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "modoCaptura") {
            loadCaptureDemo(weeks: weeks)
            return
        }
        #endif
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
                    isWalking: w.workoutActivityType == .walking,
                    isOwn: w.sourceRevision.source.bundleIdentifier == Bundle.main.bundleIdentifier,
                    isWatch: w.sourceRevision.productType?.hasPrefix("Watch") ?? false
                )
            }
            // O mesmo treino gravado no relógio e no iPhone ao mesmo tempo conta uma vez só (fica o do relógio).
            // O treino escondido continua em `workouts`, para a análise e a rota.
            let overlapItems = entries.map { e in
                WorkoutOverlap.Item(start: e.start, duration: e.duration,
                                    kind: "\(e.activity?.rawValue ?? e.typeName)|\(e.isWalking)", isOwn: e.isOwn,
                                    isWatch: e.isWatch, hasHeartRate: e.averageHeartRate != nil)
            }
            allEntries = entries
            entries = WorkoutOverlap.kept(overlapItems).map { entries[$0] }
            duplicateIDs = Set(allEntries.map(\.id)).subtracting(entries.map(\.id))
            // Treinos gravados pelo iPhone não trazem FC própria: a do Apple Watch (ou do fone) usado junto fica no
            // app Saúde no mesmo período.
            let ownBundle = Bundle.main.bundleIdentifier
            for i in entries.indices where entries[i].averageHeartRate == nil {
                guard let w = self.workouts[entries[i].id], w.sourceRevision.source.bundleIdentifier == ownBundle else { continue }
                entries[i].averageHeartRate = await WorkoutMetrics.periodHeartRate(w, store: store)?.average
            }
            message = entries.isEmpty
                ? String(localized: "Nenhum treino encontrado. Se você negou o acesso, libere em Ajustes > Saúde > Acesso a Dados > SportOS Training.")
                : nil
            lastLoad = Date()
            await loadVO2Max()
            await loadBody()
            await loadReadiness()
        } catch {
            message = String(localized: "Erro ao ler o app Saúde: \(error.localizedDescription)")
        }
    }

    #if DEBUG
    /// Capturas de tela no Simulador (`-modoCaptura YES -saudeLiberado YES`): um ano de treinos de exemplo no lugar
    /// do app Saúde, na mesma rotina do calendário de exemplo (`docs/app/dados-exemplo/`). Nada vai ao app Saúde.
    private func loadCaptureDemo(weeks: Int) {
        let cal = Calendar.mondayFirst
        let today = cal.startOfDay(for: Date())
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: today)?.start else { return }
        var seed: UInt64 = 2026
        func noise() -> Double {   // -0,5 a 0,5, sempre a mesma sequência
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 33) / Double(UInt64(1) << 31) - 0.5
        }
        // Dia da semana (0 = segunda), hora, modalidade, km, ritmo (s/km) e FC média da rotina de agora.
        let routine: [(day: Int, hour: Int, activity: ActivityKind, km: Double, pace: Double, bpm: Double)] = [
            (0, 6, .running, 6, 372, 142), (1, 6, .running, 8.3, 342, 157), (2, 18, .strength, 0, 0, 112),
            (3, 6, .running, 9.5, 328, 161), (5, 7, .running, 8, 370, 143), (6, 7, .running, 16, 366, 149),
        ]
        var list: [Entry] = []
        for offset in 0..<weeks {
            // Duas semanas de férias em julho: a sequência atual começa depois delas.
            guard offset != 18, offset != 19,
                  let week = cal.date(byAdding: .weekOfYear, value: -offset, to: thisWeek) else { continue }
            let ago = Double(offset) / Double(max(weeks, 1))            // 0 = agora, 1 = há um ano
            let volume = (1 - 0.45 * ago) * (offset % 4 == 3 ? 0.8 : 1)  // uma semana mais leve a cada quatro
            for item in routine {
                guard let day = cal.date(byAdding: .day, value: item.day, to: week), day < today,
                      let start = cal.date(bySettingHour: item.hour, minute: Int(abs(noise()) * 40), second: 0, of: day)
                else { continue }
                if item.activity == .strength {
                    list.append(Entry(id: UUID(), start: start, duration: 50 * 60 + noise() * 600, activity: .strength,
                                      typeName: Self.typeName(of: .traditionalStrengthTraining), meters: nil,
                                      averageHeartRate: item.bpm + noise() * 8, source: "Apple Watch"))
                    continue
                }
                let meters = (item.km * volume * (1 + noise() * 0.08) * 10).rounded() * 100
                let pace = item.pace * (1 + 0.07 * ago + noise() * 0.03)
                list.append(Entry(id: UUID(), start: start, duration: meters / 1000 * pace, activity: .running,
                                  typeName: Self.typeName(of: .running), meters: meters,
                                  averageHeartRate: item.bpm + noise() * 6, source: "Apple Watch"))
            }
        }
        entries = list.sorted { $0.start > $1.start }
        observedMaxHeartRate = 188
        vo2Max = (48.6, 46.9)
        message = nil
        lastLoad = Date()
    }
    #endif

    /// Treino feito no mesmo dia e da mesma modalidade de um treino planejado.
    func match(for spec: WorkoutSpec) -> Entry? {
        guard let date = spec.fullDate else { return nil }
        let cal = Calendar.current
        let sameDay = entries.filter { $0.activity == spec.activity && cal.isDate($0.start, inSameDayAs: date) }
        // Com mais de um no dia: um fragmento só vale se não houver outro; depois, o mais perto do horário planejado.
        let whole = sameDay.filter { !$0.isFragment }
        return (whole.isEmpty ? sameDay : whole).min {
            abs($0.start.timeIntervalSince(date)) < abs($1.start.timeIntervalSince(date))
        }
    }

    /// Resumo por semana (segunda a domingo), da mais recente para a mais antiga.
    func weeklySummaries(weeks: Int = 12) -> [WeekSummary] {
        let cal = Calendar.mondayFirst
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())?.start else { return [] }
        return (0..<weeks).compactMap { offset in
            guard let weekStart = cal.date(byAdding: .weekOfYear, value: -offset, to: thisWeek),
                  let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) else { return nil }
            let inWeek = entries.filter { $0.start >= weekStart && $0.start < weekEnd }
            let runs = inWeek.filter { $0.activity == .running && !$0.isFragment }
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
