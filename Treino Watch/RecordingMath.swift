import Foundation

/// Um ponto do GPS durante a gravação. Tipo simples (sem CoreLocation) para as contas rodarem em qualquer lugar.
struct TrackPoint: Codable, Equatable {
    var time: Date
    var latitude: Double
    var longitude: Double
    var altitude: Double
    /// Precisão horizontal em metros; negativa = leitura inválida.
    var accuracy: Double
    var verticalAccuracy: Double = -1
    var speed: Double = -1
    var course: Double = -1
}

/// Etapa do treino guiado: o que fazer, até quando e a faixa de ritmo que gera aviso (s/km, já com a folga).
struct GuidedStep: Equatable {
    var kind: StepKind
    var goal: GoalSpec
    /// Faixa do plano (o alvo), para mostrar e falar.
    var target: PaceRange? = nil
    var limits: PaceRange?
}

/// O que acontece durante a gravação e vira aviso por voz ou na tela.
enum RunEvent: Equatable {
    case stepStarted(index: Int)
    case planFinished
    /// Fechou mais uma unidade de distância (km ou milha): número da parcial e tempo dela.
    case split(number: Int, seconds: TimeInterval)
    case tooFast(pace: Double)
    case tooSlow(pace: Double)
}

/// Contas da gravação pelo celular: distância filtrada, parciais, ritmo atual, etapas do treino e alertas de ritmo.
/// Não depende do iPhone (testado no Mac por `scripts/testar-app.sh`) para servir também a um app Android.
struct RunTracker {
    /// Leituras com erro maior que isso não entram na distância.
    static let maxAccuracy: Double = 30
    /// Deslocamento menor que isso é tremor do GPS com a pessoa parada.
    static let minStep: Double = 2
    /// Janela do ritmo atual, em segundos de movimento.
    static let paceWindow: TimeInterval = 20
    /// O alerta só sai depois de tanto tempo fora da faixa, e não se repete antes do intervalo.
    static let alertAfter: TimeInterval = 8
    static let alertEvery: TimeInterval = 45
    /// Começo de etapa: tempo para a pessoa acertar o ritmo antes de qualquer alerta.
    static let settleTime: TimeInterval = 25

    /// Velocidade acima disso é salto do GPS (corrida: 9 m/s; pedal: 25 m/s).
    var maxSpeed: Double = 9
    /// Tamanho da parcial em metros (1000 ou 1609,344).
    var splitLength: Double = 1000
    var steps: [GuidedStep] = []

    private(set) var meters: Double = 0
    /// Pontos aceitos (os que formam a rota).
    private(set) var route: [TrackPoint] = []
    /// Distância acumulada ao longo do tempo de movimento, para o ritmo atual e para gravar as amostras.
    private(set) var series: [(elapsed: TimeInterval, meters: Double, time: Date)] = []
    private(set) var splits: [TimeInterval] = []
    private(set) var elevationGain: Double = 0

    /// Etapa atual; igual a `steps.count` quando o plano acabou (ou não há plano).
    private(set) var stepIndex = 0
    private(set) var stepStartMeters: Double = 0
    private(set) var stepStartElapsed: TimeInterval = 0

    private var last: TrackPoint?
    private var rejected = 0
    private var lastSplitElapsed: TimeInterval = 0
    private var outSince: TimeInterval?
    private var lastAlert: TimeInterval = -.infinity
    private var altitudeReference: Double?

    init(steps: [GuidedStep] = [], splitLength: Double = 1000, maxSpeed: Double = 9) {
        self.steps = steps
        self.splitLength = splitLength
        self.maxSpeed = maxSpeed
    }

    var currentStep: GuidedStep? { stepIndex < steps.count ? steps[stepIndex] : nil }
    var nextStep: GuidedStep? { stepIndex + 1 < steps.count ? steps[stepIndex + 1] : nil }
    var planFinished: Bool { !steps.isEmpty && stepIndex >= steps.count }

    /// Ritmo médio do treino (s/km).
    func averagePace(elapsed: TimeInterval) -> Double? {
        meters >= 50 ? elapsed / (meters / 1000) : nil
    }

    /// Ritmo dos últimos segundos de movimento (s/km). Nil enquanto não há deslocamento suficiente para confiar.
    func currentPace(elapsed: TimeInterval) -> Double? {
        guard let first = series.first(where: { $0.elapsed >= elapsed - Self.paceWindow }), let lastSample = series.last else { return nil }
        let seconds = elapsed - first.elapsed, distance = lastSample.meters - first.meters
        // Parado há um tempo: sem ritmo, em vez de um ritmo absurdo.
        guard seconds >= 8, distance >= 12, elapsed - lastSample.elapsed < 6 else { return nil }
        return seconds / (distance / 1000)
    }

    /// Quanto falta na etapa atual: metros, segundos ou nada (etapa livre).
    func remaining(elapsed: TimeInterval) -> GoalSpec? {
        guard let step = currentStep else { return nil }
        switch step.goal {
        case .distance(let goal): return .distance(meters: max(0, goal - (meters - stepStartMeters)))
        case .time(let goal): return .time(seconds: max(0, goal - (elapsed - stepStartElapsed)))
        case .open: return .open
        }
    }

    /// Fração da etapa atual já feita (0–1); nil em etapa livre.
    func stepFraction(elapsed: TimeInterval) -> Double? {
        guard let step = currentStep else { return nil }
        switch step.goal {
        case .distance(let goal) where goal > 0: return min(1, (meters - stepStartMeters) / goal)
        case .time(let goal) where goal > 0: return min(1, (elapsed - stepStartElapsed) / goal)
        default: return nil
        }
    }

    /// Começo do treino: anuncia a primeira etapa.
    mutating func start() -> [RunEvent] {
        steps.isEmpty ? [] : [.stepStarted(index: 0)]
    }

    /// Depois de uma pausa, a distância não liga o ponto de antes com o de depois.
    mutating func resume() {
        last = nil
        rejected = 0
        outSince = nil
    }

    /// Passa para a próxima etapa (botão da tela, ou fim de etapa livre).
    mutating func skipStep(elapsed: TimeInterval) -> [RunEvent] {
        guard stepIndex < steps.count else { return [] }
        return advance(elapsed: elapsed)
    }

    /// Chamado a cada ponto do GPS e a cada segundo (sem ponto). `elapsed` = tempo de movimento, sem as pausas.
    mutating func update(elapsed: TimeInterval, point: TrackPoint? = nil) -> [RunEvent] {
        var events: [RunEvent] = []
        if let point { accept(point, elapsed: elapsed, events: &events) }

        // Etapas: uma atualização pode fechar mais de uma (ex.: etapas curtas e GPS atrasado).
        while let step = currentStep {
            let done: Bool
            switch step.goal {
            case .distance(let goal): done = meters - stepStartMeters >= goal
            case .time(let goal): done = elapsed - stepStartElapsed >= goal
            case .open: done = false
            }
            guard done else { break }
            events.append(contentsOf: advance(elapsed: elapsed))
        }

        if let alert = paceAlert(elapsed: elapsed) { events.append(alert) }
        return events
    }

    private mutating func advance(elapsed: TimeInterval) -> [RunEvent] {
        stepIndex += 1
        stepStartMeters = meters
        stepStartElapsed = elapsed
        outSince = nil
        return stepIndex < steps.count ? [.stepStarted(index: stepIndex)] : [.planFinished]
    }

    private mutating func accept(_ point: TrackPoint, elapsed: TimeInterval, events: inout [RunEvent]) {
        guard point.accuracy >= 0, point.accuracy <= Self.maxAccuracy else { return }
        guard let previous = last else {
            last = point
            route.append(point)
            series.append((elapsed, meters, point.time))
            altitudeReference = point.altitude
            return
        }
        let seconds = point.time.timeIntervalSince(previous.time)
        guard seconds > 0 else { return }
        let distance = Self.distance(previous, point)
        if distance / seconds > maxSpeed {
            // Salto do GPS. Se insistir, é a posição anterior que estava errada: recomeça daqui sem somar.
            rejected += 1
            if rejected >= 3 {
                last = point
                rejected = 0
            }
            return
        }
        rejected = 0
        guard distance >= Self.minStep else { return }
        last = point
        meters += distance
        route.append(point)
        series.append((elapsed, meters, point.time))

        // Subida acumulada: só conta degraus de 3 m para não somar o ruído da altitude.
        if point.verticalAccuracy >= 0, point.verticalAccuracy <= 15, let reference = altitudeReference {
            let delta = point.altitude - reference
            if delta >= 3 {
                elevationGain += delta
                altitudeReference = point.altitude
            } else if delta <= -3 {
                altitudeReference = point.altitude
            }
        }

        while meters >= Double(splits.count + 1) * splitLength {
            // Tempo em que a parcial fechou, interpolado dentro do último trecho.
            let boundary = Double(splits.count + 1) * splitLength
            let before = series[series.count - 2]
            let fraction = (boundary - before.meters) / max(0.01, meters - before.meters)
            let crossed = before.elapsed + (elapsed - before.elapsed) * fraction
            splits.append(crossed - lastSplitElapsed)
            lastSplitElapsed = crossed
            events.append(.split(number: splits.count, seconds: splits[splits.count - 1]))
        }
    }

    private mutating func paceAlert(elapsed: TimeInterval) -> RunEvent? {
        guard let limits = currentStep?.limits, elapsed - stepStartElapsed >= Self.settleTime,
              let pace = currentPace(elapsed: elapsed) else {
            outSince = nil
            return nil
        }
        let fast = limits.fastSecondsPerKm.map { pace < $0 } ?? false
        let slow = limits.slowSecondsPerKm.map { pace > $0 } ?? false
        guard fast || slow else {
            outSince = nil
            return nil
        }
        let since = outSince ?? elapsed
        outSince = since
        guard elapsed - since >= Self.alertAfter, elapsed - lastAlert >= Self.alertEvery else { return nil }
        lastAlert = elapsed
        return fast ? .tooFast(pace: pace) : .tooSlow(pace: pace)
    }

    /// Distância em metros entre dois pontos (haversine).
    static func distance(_ a: TrackPoint, _ b: TrackPoint) -> Double {
        let radius = 6_371_000.0
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1, dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * radius * asin(min(1, sqrt(h)))
    }

    /// Distância em pedaços de até `seconds` de relógio, para gravar no app Saúde (é o que gera parciais e gráficos).
    func distanceChunks(seconds: TimeInterval = 10) -> [(start: Date, end: Date, meters: Double)] {
        var chunks: [(start: Date, end: Date, meters: Double)] = []
        guard var from = series.first else { return [] }
        var previous = from
        for sample in series.dropFirst() {
            // Um buraco grande entre dois pontos é pausa: fecha o pedaço antes dele.
            let gap = sample.time.timeIntervalSince(previous.time) > 30
            if gap || sample.time.timeIntervalSince(from.time) >= seconds {
                let end = gap ? previous : sample
                if end.meters > from.meters, end.time > from.time {
                    chunks.append((from.time, end.time, end.meters - from.meters))
                }
                from = gap ? sample : end
            }
            previous = sample
        }
        if previous.meters > from.meters, previous.time > from.time {
            chunks.append((from.time, previous.time, previous.meters - from.meters))
        }
        return chunks
    }
}

/// Pausa automática: parou (semáforo, amarrar o tênis) → pausa; voltou a andar → retoma.
struct AutoPause {
    enum Change: Equatable {
        case pause, resume
    }

    /// Tempo parado até pausar.
    static let stillSeconds: TimeInterval = 10
    /// Deslocamento mínimo para contar como movimento (cresce com a imprecisão do GPS).
    static let moveMeters: Double = 6

    private(set) var isPaused = false
    private var anchor: TrackPoint?

    /// Chamado a cada ponto do GPS, inclusive durante a pausa automática.
    mutating func update(_ point: TrackPoint) -> Change? {
        guard point.accuracy >= 0, point.accuracy <= RunTracker.maxAccuracy else { return nil }
        guard let reference = anchor else {
            anchor = point
            return nil
        }
        if RunTracker.distance(reference, point) >= max(Self.moveMeters, point.accuracy * 0.8) {
            anchor = point
            guard isPaused else { return nil }
            isPaused = false
            return .resume
        }
        if !isPaused, point.time.timeIntervalSince(reference.time) >= Self.stillSeconds {
            isPaused = true
            return .pause
        }
        return nil
    }
}

/// Leitura do sensor de frequência cardíaca no formato padrão do Bluetooth (característica 2A37).
enum HeartRateParser {
    /// O primeiro byte diz se o valor vem em 8 ou 16 bits. Valores fora de 25–250 bpm são descartados.
    static func bpm(from bytes: [UInt8]) -> Int? {
        guard bytes.count >= 2 else { return nil }
        let value: Int
        if bytes[0] & 0x01 == 0 {
            value = Int(bytes[1])
        } else {
            guard bytes.count >= 3 else { return nil }
            value = Int(bytes[1]) | Int(bytes[2]) << 8
        }
        return (25...250).contains(value) ? value : nil
    }
}

/// Uma leitura de frequência cardíaca durante a gravação.
struct HeartSample: Codable, Equatable {
    var time: Date
    var bpm: Int
}
