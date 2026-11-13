import AVFoundation
import CoreLocation
import CoreMotion
import HealthKit
import Observation
import UIKit

/// Uma corrida gravada pelo iPhone, como fica guardada no aparelho enquanto não foi para o app Saúde.
struct RecordedRun: Codable {
    var start: Date
    var end: Date?
    var name: String?
    var pauses: [DateInterval] = []
    /// Caminhada em vez de corrida (vazio = corrida, para as gravações antigas).
    var walking: Bool? = nil
    var points: [TrackPoint] = []
    /// Frequência cardíaca do sensor Bluetooth, quando houve.
    var heart: [HeartSample]? = nil
}

/// Gravação de corrida só com o iPhone: GPS, tempo, etapas do treino com avisos por voz e gravação no app Saúde.
/// Depois de salva, a corrida é um treino do app Saúde como os do relógio: resumo, análise, mapa e recordes vêm daí.
@MainActor
@Observable
final class RunRecorder: NSObject, CLLocationManagerDelegate, AVSpeechSynthesizerDelegate {
    enum Phase: Equatable {
        case idle, ready, running, paused, saving
    }

    static let voiceKey = "gravacaoVoz"
    static let autoPauseKey = "gravacaoPausaAutomatica"
    static let screenOnKey = "gravacaoTelaAcesa"

    private(set) var phase: Phase = .idle
    /// Tela de gravação aberta (a gravação continua mesmo com a tela fechada).
    var isPresented = false
    private(set) var spec: WorkoutSpec?
    private(set) var tracker = RunTracker()
    private(set) var elapsed: TimeInterval = 0
    /// Precisão do GPS em metros (nil = ainda sem sinal).
    private(set) var accuracy: Double?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var saveError: String?
    /// Pausado sozinho por estar parado (volta sozinho ao andar).
    private(set) var autoPaused = false
    /// Caminhada em vez de corrida; só na gravação livre, escolhida antes de começar.
    var walking = false
    /// Passos por minuto, pelo sensor de movimento do iPhone.
    private(set) var cadence: Double?
    /// Sensor de frequência cardíaca por Bluetooth (cinta ou relógio transmitindo).
    let heart = HeartRateMonitor()

    var voiceEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.voiceKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.voiceKey) }
    }

    var autoPauseEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoPauseKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoPauseKey) }
    }

    var keepScreenOn: Bool {
        get { UserDefaults.standard.bool(forKey: Self.screenOnKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.screenOnKey)
            UIApplication.shared.isIdleTimerDisabled = newValue && isPresented && phase != .idle
        }
    }

    var isActive: Bool { phase == .running || phase == .paused || phase == .saving }
    var hasGoodSignal: Bool { (accuracy ?? .infinity) <= RunTracker.maxAccuracy }
    var locationDenied: Bool { authorization == .denied || authorization == .restricted }

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var run = RecordedRun(start: Date())
    @ObservationIgnored private var accumulated: TimeInterval = 0
    @ObservationIgnored private var resumedAt: Date?
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var lastCheckpoint = Date.distantPast
    @ObservationIgnored private var stillness = AutoPause()
    @ObservationIgnored private let pedometer = CMPedometer()

    private static let shareTypes: Set<HKSampleType> = [
        .workoutType(), HKSeriesType.workoutRoute(),
        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate),
    ]

    private static var checkpointURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("gravacao-em-andamento.json")
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        synthesizer.delegate = self
        authorization = manager.authorizationStatus
    }

    // MARK: Fluxo

    /// Abre a tela de gravação (com um treino do plano ou corrida livre) e já começa a procurar o sinal do GPS.
    func prepare(_ spec: WorkoutSpec?) {
        isPresented = true
        guard !isActive else { return }
        self.spec = spec
        let steps = spec.map { WorkoutBuilder.flatSteps(for: $0) } ?? []
        tracker = RunTracker(
            steps: steps.map { GuidedStep(kind: $0.kind, goal: $0.goal, target: $0.pace, limits: AlertSettings.limits(for: $0)) },
            splitLength: UnitSystem.metersPerUnit
        )
        elapsed = 0
        accuracy = nil
        saveError = nil
        walking = false
        phase = .ready
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
        heart.start()
        UIApplication.shared.isIdleTimerDisabled = keepScreenOn
        Task { try? await store.requestAuthorization(toShare: Self.shareTypes, read: HealthStore.readTypes) }
    }

    func start() {
        guard phase == .ready else { return }
        run = RecordedRun(start: Date(), name: spec?.name, walking: spec == nil && walking ? true : nil)
        stillness = AutoPause()
        autoPaused = false
        accumulated = 0
        resumedAt = run.start
        phase = .running
        keepRunningInBackground(true)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        if CMPedometer.isCadenceAvailable() {
            pedometer.startUpdates(from: run.start) { [weak self] data, _ in
                let stepsPerSecond = data?.currentCadence?.doubleValue
                Task { @MainActor in self?.cadence = stepsPerSecond.map { $0 * 60 } }
            }
        }
        say(String(localized: "Treino iniciado."))
        handle(tracker.start())
    }

    func pause(auto: Bool = false) {
        guard phase == .running else { return }
        accumulated = currentElapsed
        resumedAt = nil
        pausedAt = Date()
        autoPaused = auto
        phase = .paused
        say(auto ? String(localized: "Pausa automática.") : String(localized: "Treino pausado."))
    }

    func resume() {
        guard phase == .paused else { return }
        if let pausedAt { run.pauses.append(DateInterval(start: pausedAt, end: Date())) }
        pausedAt = nil
        resumedAt = Date()
        autoPaused = false
        stillness = AutoPause()
        tracker.resume()
        phase = .running
        say(String(localized: "Treino retomado."))
    }

    func skipStep() {
        guard phase == .running else { return }
        handle(tracker.skipStep(elapsed: currentElapsed))
    }

    /// Fecha a tela sem gravar nada (antes de começar) ou descarta a corrida.
    func discard() {
        stopEverything()
        try? FileManager.default.removeItem(at: Self.checkpointURL)
        phase = .idle
        isPresented = false
    }

    /// Termina e grava no app Saúde. Devolve true quando deu certo; em caso de erro a corrida fica guardada no iPhone.
    func finish(health: HealthStore) async -> Bool {
        guard phase == .running || phase == .paused else { return false }
        if phase == .running { accumulated = currentElapsed }
        let end = pausedAt ?? Date()
        resumedAt = nil
        run.end = end
        run.points = tracker.route
        timer?.invalidate()
        phase = .saving
        saveError = nil
        writeCheckpoint()
        do {
            WorkoutNotifier.suppressUntil = Date().addingTimeInterval(120)
            try await Self.save(run, tracker: tracker, weightKg: health.body?.weightKg, store: store)
            try? FileManager.default.removeItem(at: Self.checkpointURL)
            stopEverything()
            if health.allowed { await health.load() } else { await health.allowAndLoad() }
            phase = .idle
            isPresented = false
            return true
        } catch {
            saveError = String(localized: "Não consegui salvar no app Saúde: \(error.localizedDescription) A corrida ficou guardada neste iPhone; tente de novo.")
            phase = .paused
            pausedAt = end
            return false
        }
    }

    /// Corrida interrompida (app fechado pelo sistema ou bateria): salva o que foi gravado até ali.
    func recoverInterrupted(health: HealthStore) async {
        guard phase == .idle, let data = try? Data(contentsOf: Self.checkpointURL),
              var saved = try? JSONDecoder().decode(RecordedRun.self, from: data) else { return }
        defer { try? FileManager.default.removeItem(at: Self.checkpointURL) }
        guard let lastPoint = saved.points.last else { return }
        saved.end = saved.end ?? lastPoint.time
        var replay = RunTracker()
        for point in saved.points { _ = replay.update(elapsed: point.time.timeIntervalSince(saved.start), point: point) }
        guard replay.meters >= 200 else { return }
        WorkoutNotifier.suppressUntil = Date().addingTimeInterval(120)
        if (try? await Self.save(saved, tracker: replay, weightKg: health.body?.weightKg, store: store)) != nil {
            await health.load()
        }
    }

    // MARK: Relógio e GPS

    private var currentElapsed: TimeInterval {
        accumulated + (resumedAt.map { Date().timeIntervalSince($0) } ?? 0)
    }

    private func tick() {
        guard phase == .running else { return }
        elapsed = currentElapsed
        handle(tracker.update(elapsed: elapsed))
        // Frequência cardíaca do sensor: uma leitura a cada 5 s vai para o app Saúde.
        if let bpm = heart.currentBPM, Date().timeIntervalSince(run.heart?.last?.time ?? .distantPast) >= 5 {
            run.heart = (run.heart ?? []) + [HeartSample(time: Date(), bpm: bpm)]
        }
        if Date().timeIntervalSince(lastCheckpoint) > 60 { writeCheckpoint() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            for location in locations {
                accuracy = location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil
                guard phase == .running || (phase == .paused && autoPaused) else { continue }
                let point = TrackPoint(time: location.timestamp, latitude: location.coordinate.latitude,
                                       longitude: location.coordinate.longitude, altitude: location.altitude,
                                       accuracy: location.horizontalAccuracy, verticalAccuracy: location.verticalAccuracy,
                                       speed: location.speed, course: location.course)
                // Pontos de antes do início (o GPS entrega alguns guardados) não contam.
                guard point.time >= run.start else { continue }
                if autoPauseEnabled {
                    switch stillness.update(point) {
                    case .pause: pause(auto: true)
                    case .resume: resume()
                    case nil: break
                    }
                }
                guard phase == .running else { continue }
                elapsed = currentElapsed
                handle(tracker.update(elapsed: elapsed, point: point))
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            authorization = manager.authorizationStatus
            if phase == .ready, authorization == .authorizedWhenInUse || authorization == .authorizedAlways {
                manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func keepRunningInBackground(_ on: Bool) {
        // Só existe com o modo "location" no Info.plist; sem ele, ligar isso derruba o app.
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        guard modes.contains("location") else { return }
        manager.allowsBackgroundLocationUpdates = on
        manager.showsBackgroundLocationIndicator = on
    }

    private func stopEverything() {
        timer?.invalidate()
        timer = nil
        manager.stopUpdatingLocation()
        keepRunningInBackground(false)
        pedometer.stopUpdates()
        cadence = nil
        heart.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        synthesizer.stopSpeaking(at: .immediate)
        resumedAt = nil
        pausedAt = nil
    }

    private func writeCheckpoint() {
        lastCheckpoint = Date()
        run.points = tracker.route
        if let data = try? JSONEncoder().encode(run) { try? data.write(to: Self.checkpointURL, options: .atomic) }
    }

    // MARK: Avisos por voz

    private func handle(_ events: [RunEvent]) {
        for event in events {
            switch event {
            case .stepStarted(let index):
                guard index < tracker.steps.count else { continue }
                say(Self.describe(tracker.steps[index]))
            case .planFinished:
                say(String(localized: "Treino do plano concluído. Você pode terminar ou continuar."))
            case .split(let number, let seconds):
                // Em treino guiado as etapas já dão o compasso; a parcial falada fica para a corrida livre.
                guard tracker.steps.isEmpty || tracker.planFinished else { continue }
                let unit = UnitSystem.isImperial ? String(localized: "Milha \(number).") : String(localized: "Quilômetro \(number).")
                say(unit + " " + String(localized: "Parcial em \(Self.spoken(seconds)).") + " "
                    + String(localized: "Tempo total: \(Self.spoken(elapsed))."))
            case .tooFast(let pace):
                say(String(localized: "Rápido demais. Ritmo atual: \(Self.spoken(pace * UnitSystem.paceFactor))."))
            case .tooSlow(let pace):
                say(String(localized: "Abaixo do ritmo. Ritmo atual: \(Self.spoken(pace * UnitSystem.paceFactor))."))
            }
        }
    }

    /// "Esforço, 1 km, ritmo entre 5 minutos e 10 e 5 minutos e 30."
    private static func describe(_ step: GuidedStep) -> String {
        var parts = [step.kind.label]
        if step.goal != .open { parts.append(Fmt.goal(step.goal)) }
        let factor = UnitSystem.paceFactor
        switch (step.target?.fastSecondsPerKm, step.target?.slowSecondsPerKm) {
        case let (fast?, slow?): parts.append(String(localized: "ritmo entre \(spoken(fast * factor)) e \(spoken(slow * factor))"))
        case let (fast?, nil): parts.append(String(localized: "sem passar de \(spoken(fast * factor))"))
        case let (nil, slow?): parts.append(String(localized: "ritmo até \(spoken(slow * factor))"))
        default: break
        }
        return parts.joined(separator: ", ") + "."
    }

    /// Tempo ou ritmo por extenso para a voz: "5 minutos e 30".
    static func spoken(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = (total % 3600) / 60, rest = total % 60
        if hours > 0 { return String(localized: "\(hours) horas e \(minutes) minutos") }
        if minutes == 0 { return String(localized: "\(rest) segundos") }
        return rest == 0 ? String(localized: "\(minutes) minutos") : String(localized: "\(minutes) minutos e \(rest)")
    }

    private func say(_ text: String) {
        guard voiceEnabled else { return }
        let session = AVAudioSession.sharedInstance()
        // Abaixa a música enquanto fala e devolve o volume depois.
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        let portuguese = Bundle.main.preferredLocalizations.first?.hasPrefix("pt") ?? true
        utterance.voice = AVSpeechSynthesisVoice(language: portuguese ? "pt-BR" : "en-US")
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard !self.synthesizer.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: App Saúde

    /// Grava a corrida como treino do app Saúde, com distância em pedaços de 10 s (parciais e gráficos), pausas e rota.
    private static func save(_ run: RecordedRun, tracker: RunTracker, weightKg: Double?, store: HKHealthStore) async throws {
        let end = run.end ?? Date()
        let configuration = HKWorkoutConfiguration()
        let walking = run.walking == true
        configuration.activityType = walking ? .walking : .running
        configuration.locationType = .outdoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
        try await builder.beginCollection(at: run.start)

        var samples: [HKSample] = tracker.distanceChunks().map {
            HKQuantitySample(type: HKQuantityType(.distanceWalkingRunning),
                             quantity: HKQuantity(unit: .meter(), doubleValue: $0.meters), start: $0.start, end: $0.end)
        }
        // Calorias: estimativa clássica (cerca de 1 kcal por kg por km na corrida, 0,75 na caminhada), só com o peso conhecido.
        if let weightKg, tracker.meters > 0 {
            let factor = walking ? 0.75 : 1.0
            samples.append(HKQuantitySample(type: HKQuantityType(.activeEnergyBurned),
                                            quantity: HKQuantity(unit: .kilocalorie(), doubleValue: factor * weightKg * tracker.meters / 1000),
                                            start: run.start, end: end))
        }
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        samples += (run.heart ?? []).filter { $0.time >= run.start && $0.time <= end }.map {
            HKQuantitySample(type: HKQuantityType(.heartRate), quantity: HKQuantity(unit: perMinute, doubleValue: Double($0.bpm)),
                             start: $0.time, end: $0.time)
        }
        if !samples.isEmpty { try await builder.addSamples(samples) }

        let events = run.pauses.flatMap { pause in
            [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: pause.start, duration: 0), metadata: nil),
             HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: pause.end, duration: 0), metadata: nil)]
        }
        if !events.isEmpty { try await builder.addWorkoutEvents(events) }

        var metadata: [String: Any] = [HKMetadataKeyIndoorWorkout: false]
        if tracker.elevationGain > 0 {
            metadata[HKMetadataKeyElevationAscended] = HKQuantity(unit: .meter(), doubleValue: tracker.elevationGain)
        }
        try await builder.addMetadata(metadata)
        try await builder.endCollection(at: end)
        guard let workout = try await builder.finishWorkout() else { return }

        let locations = run.points.map {
            CLLocation(coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude), altitude: $0.altitude,
                       horizontalAccuracy: $0.accuracy, verticalAccuracy: $0.verticalAccuracy,
                       course: $0.course, speed: $0.speed, timestamp: $0.time)
        }
        guard locations.count >= 2 else { return }
        // A rota é um extra: se ela falhar, o treino já está salvo.
        let route = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        try? await route.insertRouteData(locations)
        _ = try? await route.finishRoute(with: workout, metadata: nil)
    }
}
