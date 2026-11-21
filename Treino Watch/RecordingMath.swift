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
    /// Erro da velocidade em m/s (CLLocation.speedAccuracy). Opcional para ler gravações antigas.
    var speedAccuracy: Double? = nil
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
    /// Deslocamento menor que isso é tremor do GPS com a pessoa parada (só quando não há velocidade do GPS).
    static let minStep: Double = 2
    /// Primeira posição (início e depois de cada pausa): só com sinal bom, para não somar o salto até o ponto certo.
    static let firstFixAccuracy: Double = 20
    /// Velocidade do GPS (Doppler) abaixo disso é tremor de quem está parado.
    static let stillSpeed: Double = 0.5
    /// Velocidade do GPS com erro maior que isso não é usada; a distância sai das posições.
    static let maxSpeedError: Double = 1.5
    /// Subida pelo barômetro: degraus de 1 m. Pelo GPS (sem barômetro): 5 m, com precisão vertical de até 10 m.
    static let barometerStep: Double = 1
    static let gpsAltitudeStep: Double = 5
    /// Janela do ritmo atual mostrado na tela, em segundos de movimento.
    static let paceWindow: TimeInterval = 20
    /// Janela do ritmo que decide o alerta: mais longa que a da tela, para o vaivém de poucos segundos não virar aviso.
    /// Em 20/11, com 20 s, o ritmo do iPhone oscilou entre 5:49 e 6:37 numa corrida constante.
    static let alertWindow: TimeInterval = 50
    /// O alerta só sai depois de tanto tempo fora da faixa, e não se repete antes do intervalo.
    static let alertAfter: TimeInterval = 20
    static let alertEvery: TimeInterval = 45
    /// Leitura do pedômetro mais velha que isso não vale: a distância volta a sair do GPS.
    static let pedometerStale: TimeInterval = 10
    /// Começo de etapa: tempo para a pessoa acertar o ritmo antes de qualquer alerta.
    static let settleTime: TimeInterval = 25

    /// Velocidade acima disso é salto do GPS (corrida: 9 m/s; pedal: 25 m/s).
    var maxSpeed: Double = 9
    /// Tamanho da parcial em metros (1000 ou 1609,344).
    var splitLength: Double = 1000
    var steps: [GuidedStep] = []

    private(set) var meters: Double = 0
    /// Distância só pelo GPS (velocidade do GPS ou posições), guardada à parte para comparar com o pedômetro.
    private(set) var gpsMeters: Double = 0
    /// Última leitura do pedômetro: distância pelos passos desde o início da gravação (CMPedometer).
    private(set) var pedometerMeters: Double?
    private var pedometerTime: Date?
    /// Leitura do pedômetro já contada na distância (nil: a próxima só serve de referência, sem somar).
    private var pedometerBase: Double?
    /// Distância do GPS quando o pedômetro andou pela última vez: se ele parar de responder, o GPS cobre desde ali.
    private var gpsAtPedometerMove: Double = 0
    /// Pontos aceitos (os que formam a rota).
    private(set) var route: [TrackPoint] = []
    /// Distância acumulada ao longo do tempo de movimento, para o ritmo atual e para gravar as amostras.
    /// `segment` muda a cada pausa: os pedaços gravados no app Saúde nunca atravessam uma pausa.
    private(set) var series: [(elapsed: TimeInterval, meters: Double, time: Date, segment: Int)] = []
    private(set) var splits: [TimeInterval] = []
    private(set) var elevationGain: Double = 0
    /// A subida vem do barômetro (a partir da primeira leitura dele, a da altitude do GPS é descartada).
    private(set) var usesBarometer = false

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
    private var barometerReference: Double?
    /// Últimas altitudes do GPS (com boa precisão vertical): a subida usa a média delas, não o ponto solto.
    private var recentAltitudes: [Double] = []
    private var segment = 0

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
    func currentPace(elapsed: TimeInterval, window: TimeInterval = paceWindow) -> Double? {
        guard let first = series.first(where: { $0.elapsed >= elapsed - window }), let lastSample = series.last else { return nil }
        let seconds = elapsed - first.elapsed, distance = lastSample.meters - first.meters
        // Parado há um tempo: sem ritmo, em vez de um ritmo absurdo.
        guard seconds >= min(8, window * 0.4), distance >= 12, elapsed - lastSample.elapsed < 6 else { return nil }
        return seconds / (distance / 1000)
    }

    /// Nova leitura do pedômetro do iPhone: distância pelos passos desde o início da gravação.
    /// Quando ele está em dia, a distância sai dele, e não do GPS. Em 20/11 a velocidade do GPS do iPhone deu
    /// 10,89 km contra 9,73 km do Apple Watch no mesmo trecho (+12%), e o ritmo saía uns 40 s/km rápido demais.
    mutating func pedometer(meters: Double, at time: Date) {
        guard meters >= (pedometerMeters ?? 0) else { return }
        pedometerMeters = meters
        pedometerTime = time
    }

    /// Quanto o pedômetro andou desde a última conta, ou nil quando ele não serve (sem leitura recente).
    /// Trecho contado pelo GPS (pedômetro parado) faz a próxima leitura servir só de referência, para nada ser somado
    /// duas vezes. Sem GPS por um tempo (túnel, sinal ruim), o que o pedômetro andou entra quando o GPS volta.
    private mutating func pedometerStep(at time: Date) -> Double? {
        guard let reading = freshPedometer(at: time) else {
            // Acabou de parar de responder: o GPS cobre também os segundos em que ele ficou parado antes de vencer.
            defer { pedometerBase = nil }
            return pedometerBase == nil ? nil : max(0, gpsMeters - gpsAtPedometerMove)
        }
        defer { pedometerBase = reading }
        guard let base = pedometerBase else {
            gpsAtPedometerMove = gpsMeters
            return nil
        }
        if reading > base { gpsAtPedometerMove = gpsMeters }
        return reading - base
    }

    private func freshPedometer(at time: Date) -> Double? {
        guard let reading = pedometerMeters, let readingTime = pedometerTime,
              time.timeIntervalSince(readingTime) <= Self.pedometerStale else { return nil }
        return reading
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
        pedometerBase = nil
        segment += 1
        barometerReference = nil
    }

    /// Altitude relativa do barômetro (CMAltimeter), bem mais estável que a do GPS.
    mutating func barometer(_ relativeAltitude: Double) {
        if !usesBarometer {
            usesBarometer = true
            elevationGain = 0
        }
        guard let reference = barometerReference else {
            barometerReference = relativeAltitude
            return
        }
        let delta = relativeAltitude - reference
        if delta >= Self.barometerStep {
            elevationGain += delta
            barometerReference = relativeAltitude
        } else if delta <= -Self.barometerStep {
            barometerReference = relativeAltitude
        }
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
            guard point.accuracy <= Self.firstFixAccuracy else { return }
            // Começo (ou volta da pausa): o pedômetro passa a contar daqui.
            pedometerBase = freshPedometer(at: point.time)
            last = point
            route.append(point)
            series.append((elapsed, meters, point.time, segment))
            return
        }
        let seconds = point.time.timeIntervalSince(previous.time)
        guard seconds > 0 else { return }
        let positional = Self.distance(previous, point)
        if positional / seconds > maxSpeed {
            // Salto do GPS. Se insistir, é a posição anterior que estava errada: recomeça daqui sem somar.
            rejected += 1
            if rejected >= 3 {
                last = point
                rejected = 0
            }
            return
        }
        rejected = 0
        // Distância pela velocidade do GPS (Doppler) vezes o tempo. Somar a distância entre posições infla o total:
        // o erro de posição (alguns metros para cada lado) vira zigue-zague e cada zigue soma. No teste de 13/11 isso
        // deu 0,62 km contra 0,48 km do Apple Watch. Sem velocidade confiável, volta para as posições.
        var gpsStep: Double = 0
        if let speed = Self.doppler(previous, point) {
            last = point
            if speed >= Self.stillSpeed { gpsStep = min(speed, maxSpeed) * seconds }
        } else if positional >= max(Self.minStep, point.accuracy * 0.4) {
            last = point
            gpsStep = positional
        }
        gpsMeters += gpsStep
        // Com o pedômetro em dia, a distância é a dele (o GPS fica para o mapa); sem ele, a do GPS.
        let step = pedometerStep(at: point.time) ?? gpsStep
        guard step > 0 else { return }
        meters += step
        route.append(point)
        series.append((elapsed, meters, point.time, segment))

        // Subida pelo GPS só sem barômetro: média das últimas 10 altitudes e degraus de 5 m (a altitude do GPS oscila
        // vários metros de um ponto para o outro; com degraus de 3 m no ponto solto, um plano deu 24 m em 13/11).
        if !usesBarometer, point.verticalAccuracy >= 0, point.verticalAccuracy <= 10 {
            recentAltitudes.append(point.altitude)
            if recentAltitudes.count > 10 { recentAltitudes.removeFirst() }
            let average = recentAltitudes.reduce(0, +) / Double(recentAltitudes.count)
            if recentAltitudes.count >= 5 {
                if let reference = altitudeReference {
                    let delta = average - reference
                    if delta >= Self.gpsAltitudeStep {
                        elevationGain += delta
                        altitudeReference = average
                    } else if delta <= -Self.gpsAltitudeStep {
                        altitudeReference = average
                    }
                } else {
                    altitudeReference = average
                }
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
              let pace = currentPace(elapsed: elapsed, window: Self.alertWindow) else {
            outSince = nil
            return nil
        }
        // Fora da faixa no ritmo longo e também no curto: quem acabou de corrigir o ritmo não recebe mais um aviso
        // só porque a janela longa ainda guarda o trecho de antes.
        let now = currentPace(elapsed: elapsed) ?? pace
        let fast = limits.fastSecondsPerKm.map { pace < $0 && now < $0 } ?? false
        let slow = limits.slowSecondsPerKm.map { pace > $0 && now > $0 } ?? false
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

    /// Velocidade do GPS entre dois pontos (m/s), quando é confiável: média dos dois, ou só a do ponto novo.
    static func doppler(_ a: TrackPoint, _ b: TrackPoint) -> Double? {
        func valid(_ p: TrackPoint) -> Double? {
            guard p.speed >= 0 else { return nil }
            guard let error = p.speedAccuracy else { return p.speed }
            guard error >= 0, error <= maxSpeedError else { return nil }
            return unbiased(speed: p.speed, error: error)
        }
        guard let current = valid(b) else { return nil }
        return valid(a).map { ($0 + current) / 2 } ?? current
    }

    /// Velocidade do GPS sem o viés do ruído. O erro entra como um vetor somado ao movimento: para um lado ou para o
    /// outro, ele quase sempre aumenta o tamanho da velocidade medida (|medida|² ≈ v² + erro²). Em ritmo lento o
    /// efeito é grande: em 17/11 o iPhone deu 9,1 km contra 8,13 km do Apple Watch no mesmo percurso (+12%), o que
    /// bate com um erro em torno de 1 m/s a 2,3 m/s.
    static func unbiased(speed: Double, error: Double) -> Double {
        (max(0, speed * speed - error * error)).squareRoot()
    }

    /// Rota para o mapa: média móvel de 5 pontos na latitude e longitude, sem atravessar buracos de mais de 15 s.
    /// Tira o zigue-zague do GPS do desenho; a distância não sai daqui.
    func smoothedRoute(window: Int = 5) -> [TrackPoint] {
        guard route.count > 2 else { return route }
        let half = window / 2
        // Trechos contínuos (sem buraco de tempo), para a média não ligar o antes e o depois de uma pausa.
        var pieces: [Range<Int>] = []
        var start = 0
        for i in 1..<route.count where route[i].time.timeIntervalSince(route[i - 1].time) > 15 {
            pieces.append(start..<i)
            start = i
        }
        pieces.append(start..<route.count)
        var result = route
        for piece in pieces where piece.count > 2 {
            for i in piece {
                let lower = max(piece.lowerBound, i - half), upper = min(piece.upperBound - 1, i + half)
                let nearby = route[lower...upper]
                result[i].latitude = nearby.reduce(0) { $0 + $1.latitude } / Double(nearby.count)
                result[i].longitude = nearby.reduce(0) { $0 + $1.longitude } / Double(nearby.count)
            }
        }
        return result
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
            // Pausa (troca de trecho) ou buraco grande entre dois pontos: fecha o pedaço antes dele. Um pedaço que
            // atravessa a pausa perde a distância na análise, que ignora o tempo pausado (511 m contra 620 m em 13/11).
            let gap = sample.segment != previous.segment || sample.time.timeIntervalSince(previous.time) > 30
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

/// Leitura do pedômetro: distância pelos passos desde o início da gravação.
struct PedometerSample: Codable, Equatable {
    var time: Date
    var meters: Double
}
