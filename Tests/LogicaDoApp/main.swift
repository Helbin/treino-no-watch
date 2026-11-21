// Testes da lógica do app que não depende de tela: leitura da planilha, formato do servidor (TreinoDTO),
// exportação em CSV e a montagem do treino para o relógio (WorkoutBuilder). Rodam no Mac, sem simulador:
//   scripts/testar-app.sh
import Foundation
import WorkoutKit

var falhas = 0
var total = 0

func confere(_ condicao: @autoclosure () -> Bool, _ nome: String, file: StaticString = #fileID, line: UInt = #line) {
    total += 1
    if condicao() {
        print("✔ \(nome)")
    } else {
        falhas += 1
        print("✘ \(nome)  (\(file):\(line))")
    }
}

// MARK: - Valores da planilha

confere(ValueParser.pace("6:15") == 375, "ritmo 6:15 = 375 s/km")
confere(ValueParser.pace("5'35") == 335, "ritmo 5'35 (apóstrofo)")
confere(ValueParser.pace("5:35/km") == 335, "ritmo com /km")
confere(ValueParser.pace("5:35:00") == 335, "ritmo que o Excel grava como 5h35")
confere(ValueParser.pace("0:30") == nil, "ritmo absurdo (30 s/km) é recusado")
confere(ValueParser.goal("1 km") == .distance(meters: 1000), "meta 1 km")
confere(ValueParser.goal("400") == .distance(meters: 400), "número sozinho acima de 50 = metros")
confere(ValueParser.goal("10") == .distance(meters: 10000), "número sozinho até 50 = km")
confere(ValueParser.goal("2 min") == .time(seconds: 120), "meta 2 min")
confere(ValueParser.goal("1:30") == .time(seconds: 90), "meta 1:30 = tempo")
confere(ValueParser.goal("livre") == .open, "meta livre")
confere(ValueParser.kind("Desaquecimento") == .cooldown, "desaquecimento não vira aquecimento")
confere(ValueParser.kind("Tiro") == .work, "tiro = esforço")
confere(ValueParser.kind("trote") == .recovery, "trote = recuperação")
confere(ValueParser.activity("Musculação") == .strength, "musculação")
let d = ValueParser.date("12/11/2026")
confere(d?.day == 12 && d?.month == 11 && d?.year == 2026, "data dd/mm/aaaa")
let iso = ValueParser.date("2026-11-21")
confere(iso?.day == 21 && iso?.month == 11 && iso?.year == 2026, "data aaaa-mm-dd")
confere(ValueParser.nameWithoutDatePrefix("Ter 10/11 · Leve 10 km") == "Leve 10 km", "tira o prefixo de data do nome")
confere(ValueParser.timeOfDay("06h30").map { $0.0 == 6 && $0.1 == 30 } == true, "hora 06h30")

// MARK: - Planilha inteira

let linhas: [[String]] = [
    ["Treino", "Data", "Hora", "Atividade", "Etapa", "Meta", "Ritmo rápido", "Ritmo lento", "Bloco", "Repetições", "Observações"],
    ["Intervalado 8×400", "10/11/2026", "06:00", "", "Aquecimento", "2 km", "", "", "", "", "Foco"],
    ["", "", "", "", "Esforço", "400 m", "4:30", "4:50", "A", "8", ""],
    ["", "", "", "", "Recuperação", "200 m", "", "", "A", "8", ""],
    ["", "", "", "", "Desaquecimento", "1,5 km", "", "", "", "", ""],
    ["Musculação", "11/11/2026", "18:30", "Musculação", "", "", "", "", "", "", "Agachamento 4×10"],
]
let resultado = PlanParser.parse(rows: linhas)
confere(resultado.issues.isEmpty, "planilha sem problemas (\(resultado.issues.map(\.message)))")
confere(resultado.workouts.count == 2, "dois treinos lidos")
if let tiros = resultado.workouts.first {
    confere(tiros.warmup?.goal == .distance(meters: 2000), "aquecimento de 2 km")
    confere(tiros.blocks.count == 1 && tiros.blocks[0].iterations == 8, "bloco A com 8 repetições")
    confere(tiros.blocks.first?.steps.count == 2, "bloco com esforço + recuperação")
    confere(tiros.cooldown?.goal == .distance(meters: 1500), "desaquecimento 1,5 km")
    confere(abs(tiros.totalMeters - 8300) < 0.5, "distância total 8,3 km")
    confere(tiros.date?.hour == 6, "hora 06:00")
}
confere(resultado.workouts.last?.activity == .strength, "segundo treino é musculação")

// MARK: - Formato do servidor e CSV (ida e volta sem perder nada)

let dtos = resultado.workouts.map { TreinoDTO(spec: $0) }
let json = try! JSONEncoder().encode(dtos)
let voltaDTO = try! JSONDecoder().decode([TreinoDTO].self, from: json)
let volta = TreinoDTO.workouts(from: voltaDTO)
confere(volta.issues.isEmpty && volta.workouts.count == 2, "JSON do servidor volta como 2 treinos")
confere(PlanExporter.csv(for: volta.workouts) == PlanExporter.csv(for: resultado.workouts), "CSV igual depois da ida e volta")
let solto = try! JSONDecoder().decode(TreinoDTO.self, from: Data(#"{"nome":"X","etapas":[{"tipo":"esforco","meta":"1 km","bloco":3,"repeticoes":"4"}]}"#.utf8))
confere(solto.etapas?.first?.bloco == "3" && solto.etapas?.first?.repeticoes == 4, "bloco e repetições aceitam número ou texto")

// MARK: - Treino para o relógio

func etapa(_ metros: Double, rapido: Double? = nil) -> StepSpec {
    StepSpec(kind: .work, goal: .distance(meters: metros),
             pace: rapido.map { PaceRange(fastSecondsPerKm: $0, slowSecondsPerKm: nil) }, blockKey: nil, repetitions: 1, sourceRow: 0)
}
// Padrão (desde 10/11): alerta pelo RITMO ATUAL com folga → as etapas vão como estão no plano.
UserDefaults.standard.removeObject(forKey: AlertSettings.metricKey)
let longaoAtual = WorkoutBuilder.expandedBlocks([BlockSpec(key: nil, steps: [etapa(10_000, rapido: 375)], iterations: 1)])
confere(longaoAtual.count == 1 && longaoAtual[0].iterations == 1, "ritmo atual: 10 km com alerta vão inteiros")
let tirosAtual = WorkoutBuilder.expandedBlocks([BlockSpec(key: nil, steps: [etapa(1_000, rapido: 300)], iterations: 6)])
confere(tirosAtual.count == 1 && tirosAtual[0].iterations == 6, "ritmo atual: tiros de 1 km mantêm o bloco com 6 repetições")

// Opção ritmo MÉDIO: trechos acima de 1,5 km com alerta viram repetições de 1 km (se o relógio aceitar ritmo médio).
UserDefaults.standard.set("media", forKey: AlertSettings.metricKey)
if WorkoutBuilder.supportsAveragePace {
    let longao = WorkoutBuilder.expandedBlocks([BlockSpec(key: nil, steps: [etapa(10_000, rapido: 375)], iterations: 1)])
    confere(longao.count == 1 && longao[0].iterations == 10, "ritmo médio: 10 km com alerta viram 10 × 1 km")
    let quebrado = WorkoutBuilder.expandedBlocks([BlockSpec(key: nil, steps: [etapa(5_500, rapido: 375)], iterations: 1)])
    confere(quebrado.count == 2 && quebrado[0].iterations == 5, "ritmo médio: 5,5 km = 5 × 1 km + 500 m")
    let semAlerta = WorkoutBuilder.expandedBlocks([BlockSpec(key: nil, steps: [etapa(10_000)], iterations: 1)])
    confere(semAlerta.count == 1 && semAlerta[0].iterations == 1, "ritmo médio: sem alerta, o trecho longo fica inteiro")
} else {
    print("– ritmo médio não suportado neste sistema: divisão em 1 km não testada aqui")
}
UserDefaults.standard.removeObject(forKey: AlertSettings.metricKey)

// MARK: - Resumo do atleta (PlanProgress e RaceCountdown)

var cal = Calendar(identifier: .gregorian)
cal.firstWeekday = 2
cal.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
func dia(_ d: Int, _ h: Int = 6) -> DateComponents { DateComponents(year: 2026, month: 11, day: d, hour: h, minute: 0) }
func corrida(_ nome: String, _ km: Double, _ c: DateComponents) -> WorkoutSpec {
    WorkoutSpec(name: nome, date: c, blocks: [BlockSpec(key: nil, steps: [etapa(km * 1000)], iterations: 1)])
}
// Quarta, 11/11/2026, 12:00. Semana de segunda 9/11 a domingo 15/11.
let agora = cal.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 12))!
let plano = [
    corrida("Leve", 6, dia(9)),              // segunda: feito
    corrida("Tiros", 8, dia(10)),            // terça: não feito
    corrida("Limiar", 9, dia(12)),           // quinta: ainda vai acontecer
    corrida("Longão", 16, dia(14, 7)),       // sábado
    corrida("Semana passada", 10, dia(4)),   // quarta da semana anterior
]
let feitos = [DoneSession(start: cal.date(from: dia(9, 6))!, activity: .running, meters: 6_200),
              DoneSession(start: cal.date(from: dia(11, 7))!, activity: .running, meters: 5_000), // fora do plano
              DoneSession(start: cal.date(from: dia(4, 6))!, activity: .running, meters: 10_000)]
let p = PlanProgress(plan: plano, done: feitos, isDone: { $0.name == "Leve" || $0.name == "Semana passada" }, now: agora, calendar: cal)
confere(abs(p.plannedMeters - 39_000) < 1, "semana: 39 km planejados (6+8+9+16)")
confere(abs(p.doneMeters - 11_200) < 1, "semana: 11,2 km feitos (inclui corrida fora do plano)")
confere(p.plannedSessions == 4 && p.dueSessions == 2 && p.doneSessions == 1, "semana: 1 de 2 cumpridos até agora, 4 na semana")
confere(p.next?.name == "Limiar", "próximo treino é o de quinta")
confere(p.weeks.count == 12 && abs(p.weeks[10].plannedMeters - 10_000) < 1 && abs(p.weeks[10].doneMeters - 10_000) < 1, "semana anterior no gráfico: 10 km × 10 km")

let prova = RaceCountdown(name: "Meia do Rio", isoDate: "2026-12-06", distanceKm: 21.1, plan: plano, now: agora, calendar: cal)
confere(prova?.daysLeft == 25, "faltam 25 dias para 06/12")
confere(prova?.weeksWithoutPlan == 3, "plano acaba em 14/11: 3 semanas sem treino antes da prova")
let cobre = RaceCountdown(name: nil, isoDate: "2026-11-15", distanceKm: nil, plan: plano, now: agora, calendar: cal)
confere(cobre?.weeksWithoutPlan == 0 && cobre?.name == "Sua prova", "prova na semana do plano: plano cobre")
confere(RaceCountdown(name: "Antiga", isoDate: "2026-10-01", distanceKm: nil, plan: plano, now: agora, calendar: cal) == nil, "prova que já passou não aparece")

// MARK: - Sono (SleepMath)

do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    func hora(_ dia: Int, _ h: Int, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: dia, hour: h, minute: m))!
    }
    // Noite de 10 para 11: relógio grava 23h–2h e 2h30–6h (30 min acordado); o iPhone repete 23h30–5h.
    let noite = [
        SleepInterval(start: hora(10, 23), end: hora(11, 2), kind: .asleep),
        SleepInterval(start: hora(11, 2), end: hora(11, 2, 30), kind: .awake),
        SleepInterval(start: hora(11, 2, 30), end: hora(11, 6), kind: .asleep),
        SleepInterval(start: hora(10, 23, 30), end: hora(11, 5), kind: .asleep),
        SleepInterval(start: hora(10, 22, 30), end: hora(11, 6, 10), kind: .inBed),
        // Cochilo da tarde não conta.
        SleepInterval(start: hora(11, 14), end: hora(11, 15), kind: .asleep),
    ]
    let noites = SleepMath.nights(from: noite, calendar: cal)
    confere(noites.count == 1, "sono: uma noite, cochilo da tarde fica de fora")
    confere(noites.first?.day == cal.startOfDay(for: hora(11, 8)), "sono: a noite pertence ao dia em que a pessoa acordou")
    confere(noites.first?.asleep == 6.5 * 3600, "sono: duas fontes sobrepostas não contam em dobro (6h30)")
    confere(noites.first?.awake == 1800 && noites.first?.estimated == false, "sono: 30 min acordado, com fases")
    confere(SleepMath.hoursMinutes(6.5 * 3600) == "6h30" && SleepMath.hoursMinutes(7 * 3600 + 5 * 60) == "7h05", "sono: formato 6h30 e 7h05")

    // Sem relógio: só "na cama" (23h–6h) com 20 min acordado vira estimativa de 6h40.
    let semRelogio = SleepMath.nights(from: [
        SleepInterval(start: hora(12, 23), end: hora(13, 6), kind: .inBed),
        SleepInterval(start: hora(13, 3), end: hora(13, 3, 20), kind: .awake),
    ], calendar: cal)
    confere(semRelogio.first?.estimated == true && semRelogio.first?.asleep == 7 * 3600 - 1200, "sono: sem fases, estima pelo tempo na cama")
    // Registro de 40 min é relógio fora do pulso, não noite em claro.
    confere(SleepMath.nights(from: [SleepInterval(start: hora(14, 2), end: hora(14, 2, 40), kind: .asleep)], calendar: cal).isEmpty,
            "sono: menos de 1 h de registro não vira noite")

    // Normal da pessoa: mediana das noites anteriores; precisa de 7.
    func noiteDe(_ dia: Int, horas: Double) -> SleepNight {
        SleepNight(day: cal.startOfDay(for: hora(dia, 8)), asleep: horas * 3600, awake: 0, bedtime: hora(dia, 0), wake: hora(dia, 7), estimated: false)
    }
    let seis = (1...6).map { noiteDe($0, horas: 7) }
    confere(SleepMath.baseline(seis, before: cal.startOfDay(for: hora(7, 8))) == nil, "sono: com 6 noites ainda não há normal")
    let historico = [6.0, 7, 7.5, 7, 8, 6.5, 7, 4].enumerated().map { noiteDe($0.offset + 1, horas: $0.element) }
    confere(SleepMath.baseline(historico, before: cal.startOfDay(for: hora(8, 8))) == 7 * 3600, "sono: normal = mediana das 7 noites anteriores (7h)")
    confere(SleepMath.baseline(historico, before: cal.startOfDay(for: hora(9, 8))) == 7 * 3600, "sono: uma noite ruim não derruba o normal")
}

// MARK: Medidas do corpo
do {
    var corpo = BodyMeasures(age: 38, sex: "masculino", heightMeters: 1.78, weightKg: 76.4, weightDate: nil, fatPercent: 18.2, leanKg: 62.5)
    confere(abs((corpo.bmi ?? 0) - 24.11) < 0.01, "corpo: IMC de 76,4 kg e 1,78 m é 24,1")
    confere(corpo.summary == "Idade: 38 anos. Sexo: masculino. Altura: 1,78 m. Peso: 76,4 kg. IMC: 24,1. Gordura corporal: 18,2%. Massa magra: 62,5 kg (82% do peso).",
            "corpo: resumo completo em português, kg e metros")
    corpo.leanKg = nil
    confere(corpo.summary?.hasSuffix("Massa magra estimada: 82% do peso.") == true, "corpo: sem a medida, massa magra sai do percentual de gordura")
    confere(BodyMeasures().summary == nil, "corpo: sem nada registrado não há resumo")
    confere(BodyMeasures(age: 41).summary == "Idade: 41 anos.", "corpo: só a idade também vale")
}

// MARK: Gravação pelo celular
do {
    let inicio = Date(timeIntervalSince1970: 1_800_000_000)
    // Linha reta para o norte: 1 grau de latitude = 111,19 km; `ritmo` em s/km, um ponto por segundo.
    func ponto(_ segundo: Double, metros: Double, precisao: Double = 5) -> TrackPoint {
        TrackPoint(time: inicio.addingTimeInterval(segundo), latitude: -19.9 + metros / 111_194.9, longitude: -43.9,
                   altitude: 850, accuracy: precisao)
    }
    func correr(_ tracker: inout RunTracker, de: Double, ate: Double, ritmo: Double, metrosDe: Double) -> (eventos: [RunEvent], metros: Double) {
        var eventos: [RunEvent] = [], metros = metrosDe
        var t = de
        while t < ate {
            t += 1
            metros += 1000 / ritmo
            eventos += tracker.update(elapsed: t, point: ponto(t, metros: metros))
        }
        return (eventos, metros)
    }

    // Corrida livre: 2,2 km a 5:00/km dá duas parciais de 5:00.
    var livre = RunTracker()
    _ = livre.update(elapsed: 0, point: ponto(0, metros: 0))
    let corrida = correr(&livre, de: 0, ate: 660, ritmo: 300, metrosDe: 0)
    confere(abs(livre.meters - 2200) < 3, "gravação: 660 s a 5:00/km somam 2,2 km")
    confere(livre.splits.count == 2 && abs(livre.splits[0] - 300) < 1.5 && abs(livre.splits[1] - 300) < 1.5, "gravação: duas parciais de 5:00")
    confere(corrida.eventos.filter { if case .split = $0 { return true } else { return false } }.count == 2, "gravação: cada parcial vira um aviso")
    confere(abs((livre.currentPace(elapsed: 660) ?? 0) - 300) < 3, "gravação: ritmo atual de 5:00/km")
    confere(abs((livre.averagePace(elapsed: 660) ?? 0) - 300) < 1, "gravação: ritmo médio de 5:00/km")
    let pedacos = livre.distanceChunks()
    confere(abs(pedacos.reduce(0) { $0 + $1.meters } - livre.meters) < 0.5 && pedacos.count >= 60, "gravação: pedaços de 10 s somam a distância inteira")

    // Parado, com o GPS tremendo 1 m para cada lado: não soma distância nem inventa ritmo.
    var parado = RunTracker()
    for t in 0...120 { _ = parado.update(elapsed: Double(t), point: ponto(Double(t), metros: t % 2 == 0 ? 0 : 1)) }
    confere(parado.meters == 0 && parado.currentPace(elapsed: 120) == nil, "gravação: tremor do GPS parado não vira distância")

    // Leitura ruim (precisão de 80 m) e salto de 500 m em 1 s ficam de fora.
    var salto = RunTracker()
    _ = salto.update(elapsed: 0, point: ponto(0, metros: 0))
    _ = salto.update(elapsed: 1, point: ponto(1, metros: 40, precisao: 80))
    _ = salto.update(elapsed: 2, point: ponto(2, metros: 500))
    _ = salto.update(elapsed: 3, point: ponto(3, metros: 9))
    confere(abs(salto.meters - 9) < 0.5, "gravação: leitura imprecisa e salto do GPS não entram")

    // Pausa: o trecho andado com a gravação pausada não conta.
    var pausa = RunTracker()
    _ = pausa.update(elapsed: 0, point: ponto(0, metros: 0))
    _ = pausa.update(elapsed: 10, point: ponto(10, metros: 30))
    pausa.resume()
    _ = pausa.update(elapsed: 10, point: ponto(300, metros: 400))
    _ = pausa.update(elapsed: 20, point: ponto(310, metros: 430))
    confere(abs(pausa.meters - 60) < 0.5, "gravação: a distância não liga o antes e o depois da pausa")

    // Treino guiado: 400 m de aquecimento, 2 min de esforço com faixa 5:00–5:40, etapa livre no fim.
    let faixa = PaceRange(fastSecondsPerKm: 300, slowSecondsPerKm: 340)
    var guiado = RunTracker(steps: [
        GuidedStep(kind: .warmup, goal: .distance(meters: 400), limits: PaceRange(fastSecondsPerKm: 350, slowSecondsPerKm: nil)),
        GuidedStep(kind: .work, goal: .time(seconds: 120), limits: faixa),
        GuidedStep(kind: .cooldown, goal: .open, limits: nil),
    ])
    confere(guiado.start() == [.stepStarted(index: 0)], "guiado: começa anunciando a primeira etapa")
    _ = guiado.update(elapsed: 0, point: ponto(0, metros: 0))
    // Aquecimento a 6:40/km (150 m/min): 400 m levam 160 s.
    let aquecimento = correr(&guiado, de: 0, ate: 161, ritmo: 400, metrosDe: 0)
    confere(aquecimento.eventos == [.stepStarted(index: 1)] && guiado.stepIndex == 1, "guiado: fecha o aquecimento aos 400 m, sem alerta (ritmo lento permitido)")
    if case .time(let falta)? = guiado.remaining(elapsed: 181) { confere(abs(falta - 100) < 1.5, "guiado: faltam 1:40 na etapa de tempo") } else { confere(false, "guiado: faltam 1:40 na etapa de tempo") }
    // Esforço rápido demais (4:10/km): um alerta só nos primeiros 60 s, depois do tempo de acomodação.
    let rapido = correr(&guiado, de: 161, ate: 221, ritmo: 250, metrosDe: aquecimento.metros)
    let alertas = rapido.eventos.filter { if case .tooFast = $0 { return true } else { return false } }
    confere(alertas.count == 1, "guiado: um alerta de rápido demais, sem repetir antes de 45 s")
    // Acerta o ritmo (5:20/km): sem alerta, e a etapa de tempo fecha aos 2 min.
    let certo = correr(&guiado, de: 221, ate: 282, ritmo: 320, metrosDe: rapido.metros)
    confere(certo.eventos == [.stepStarted(index: 2)], "guiado: dentro da faixa não avisa; etapa de tempo fecha em 2 min")
    confere(guiado.remaining(elapsed: 300) == .open && guiado.stepFraction(elapsed: 300) == nil, "guiado: etapa livre não tem contagem")
    confere(guiado.skipStep(elapsed: 300) == [.planFinished] && guiado.planFinished, "guiado: avançar a última etapa conclui o plano")
    // Devagar demais numa etapa com limite lento.
    var lento = RunTracker(steps: [GuidedStep(kind: .work, goal: .distance(meters: 5000), limits: faixa)])
    _ = lento.update(elapsed: 0, point: ponto(0, metros: 0))
    let devagar = correr(&lento, de: 0, ate: 60, ritmo: 400, metrosDe: 0)
    confere(devagar.eventos.contains { if case .tooSlow = $0 { return true } else { return false } }, "guiado: abaixo do ritmo gera alerta")

    // Pausa automática: correndo não pausa; 10 s parado (com tremor de 1 m) pausa; ao andar de novo, retoma.
    var parada = AutoPause()
    var mudancas: [AutoPause.Change] = []
    for t in 0...30 { if let m = parada.update(ponto(Double(t), metros: Double(t) * 3)) { mudancas.append(m) } }
    confere(mudancas.isEmpty, "pausa automática: correndo não pausa")
    for t in 31...45 { if let m = parada.update(ponto(Double(t), metros: 90 + Double(t % 2))) { mudancas.append(m) } }
    confere(mudancas == [.pause] && parada.isPaused, "pausa automática: 10 s parado pausa uma vez só")
    for t in 46...50 { if let m = parada.update(ponto(Double(t), metros: 90 + Double(t - 45) * 3)) { mudancas.append(m) } }
    confere(mudancas == [.pause, .resume] && !parada.isPaused, "pausa automática: voltar a andar retoma")
    // Caminhada lenta (1 m/s) não é parada.
    var caminhada = AutoPause()
    var pausou = false
    for t in 0...60 { if caminhada.update(ponto(Double(t), metros: Double(t))) != nil { pausou = true } }
    confere(!pausou, "pausa automática: caminhada lenta não pausa")

    // Correção de 14/11 (teste real de 13/11: app 0,62 km × Apple Watch 0,48 km).
    // Ponto com desvio lateral (leste–oeste) e velocidade do GPS, como o iPhone entrega.
    func pontoGPS(_ segundo: Double, metros: Double, lado: Double = 0, velocidade: Double = -1, erroVelocidade: Double? = nil,
                  precisao: Double = 5, altitude: Double = 850, precisaoVertical: Double = -1) -> TrackPoint {
        TrackPoint(time: inicio.addingTimeInterval(segundo), latitude: -19.9 + metros / 111_194.9,
                   longitude: -43.9 + lado / (111_194.9 * cos(19.9 * .pi / 180)), altitude: altitude, accuracy: precisao,
                   verticalAccuracy: precisaoVertical, speed: velocidade, speedAccuracy: erroVelocidade)
    }
    // 3 min a 2,7 m/s (6:10/km, ~486 m) com o GPS oscilando 4 m para cada lado a cada segundo.
    var zigue = RunTracker()
    var semDoppler = RunTracker()
    for t in 0...180 {
        let lado = t % 2 == 0 ? 4.0 : -4.0
        _ = zigue.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: Double(t) * 2.7, lado: lado, velocidade: 2.7, erroVelocidade: 0.4))
        _ = semDoppler.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: Double(t) * 2.7, lado: lado))
    }
    // Com erro informado de 0,4 m/s, a correção do viés tira ~1% de uma velocidade que aqui é exata (481 m).
    confere(abs(zigue.meters - 486) < 8, "distância: com a velocidade do GPS, o zigue-zague não infla (486 m)")
    confere(semDoppler.meters > 1.5 * 486, "distância: somando posições, o mesmo zigue-zague infla (motivo da correção)")
    confere(abs((zigue.averagePace(elapsed: 180) ?? 0) - 370) < 5, "ritmo: médio volta a 6:10/km")

    // Parado com o GPS tremendo 3 m e Doppler de 0,2 m/s: nada de distância.
    var paradoDoppler = RunTracker()
    for t in 0...60 {
        _ = paradoDoppler.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: t % 2 == 0 ? 0 : 3, velocidade: 0.2, erroVelocidade: 0.3))
    }
    confere(paradoDoppler.meters == 0, "distância: parado com Doppler baixo não soma")

    // Correção de 17/11 (iPhone 9,1 km × Apple Watch 8,13 km, +12%): velocidade do GPS com ruído de ~1 m/s a 7:13/km.
    // O ruído é um vetor somado ao movimento; o tamanho da medida sai, na média, maior que a velocidade de verdade.
    var semente: UInt64 = 42
    func aleatorio() -> Double {
        semente = semente &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(semente >> 11) / Double(1 << 53)
    }
    func normal() -> Double { (-2 * log(max(aleatorio(), 1e-12))).squareRoot() * cos(2 * .pi * aleatorio()) }
    // Ruído de 1,1 m/s em cada direção, informado como erro da velocidade: a soma crua reproduz os +12% de 17/11.
    let verdade = 2.31, ruido = 1.1
    var ruidoso = RunTracker()
    var somaCrua = 0.0
    for t in 0...1800 {
        let frente = verdade + ruido * normal(), lado = ruido * normal()
        let velocidade = (frente * frente + lado * lado).squareRoot()
        if t > 0 { somaCrua += velocidade }
        _ = ruidoso.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: Double(t) * verdade, velocidade: velocidade,
                                                               erroVelocidade: ruido))
    }
    let real = 1800 * verdade
    confere(somaCrua > real * 1.08, "distância: velocidade do GPS com ruído, somada crua, infla mais de 8% (motivo da correção)")
    // Sem correção: +10,8% neste sorteio. Com ela: −3,1% (a correção tira um pouco a mais quando o ruído é grande).
    confere(abs(ruidoso.meters - real) / real < 0.04, "distância: com a correção do viés, fica a menos de 4% do real")

    // Velocidade com erro grande (3 m/s) é descartada: a distância sai das posições.
    var erroAlto = RunTracker()
    for t in 0...60 { _ = erroAlto.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: Double(t) * 3, velocidade: 9, erroVelocidade: 3)) }
    confere(abs(erroAlto.meters - 180) < 2, "distância: Doppler impreciso não é usado")

    // Primeira posição ruim (25 m) não vira ponto de partida: o salto até a posição certa não soma.
    var primeiro = RunTracker()
    _ = primeiro.update(elapsed: 0, point: pontoGPS(0, metros: -25, precisao: 25))
    for t in 1...20 { _ = primeiro.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: Double(t - 1) * 3, velocidade: 3, erroVelocidade: 0.3)) }
    confere(abs(primeiro.meters - 57) < 2, "distância: primeira posição imprecisa é ignorada")

    // Pedaços para o app Saúde não atravessam a pausa (a análise ignora o tempo pausado).
    var comPausa = RunTracker()
    for t in 0...20 { _ = comPausa.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: Double(t) * 3, velocidade: 3, erroVelocidade: 0.3)) }
    comPausa.resume()
    for t in 35...55 { _ = comPausa.update(elapsed: Double(t - 14), point: pontoGPS(Double(t), metros: 60 + Double(t - 35) * 3, velocidade: 3, erroVelocidade: 0.3)) }
    let pedacosPausa = comPausa.distanceChunks()
    let pausaInicio = inicio.addingTimeInterval(20), pausaFim = inicio.addingTimeInterval(35)
    confere(!pedacosPausa.contains { $0.start < pausaFim && $0.end > pausaInicio }, "pedaços: nenhum atravessa a pausa")
    confere(abs(pedacosPausa.reduce(0) { $0 + $1.meters } - comPausa.meters) < 0.5, "pedaços: somam a distância inteira com pausa")

    // Subida pelo barômetro: plano com ruído de 0,4 m não soma; subir 10 m soma ~10 m.
    var barometro = RunTracker()
    for i in 0..<60 { barometro.barometer(i % 2 == 0 ? 0.4 : -0.4) }
    confere(barometro.elevationGain == 0, "subida: ruído do barômetro não soma")
    for i in 0...40 { barometro.barometer(Double(i) * 0.25) }
    confere(abs(barometro.elevationGain - 10) <= 1, "subida: 10 m pelo barômetro")
    // Pelo GPS (sem barômetro), oscilação de ±4 m num plano não soma.
    var altitudeGPS = RunTracker()
    for t in 0...120 {
        _ = altitudeGPS.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: Double(t) * 3, velocidade: 3, erroVelocidade: 0.3,
                                                                    altitude: 850 + (t % 2 == 0 ? 4 : -4), precisaoVertical: 6))
    }
    confere(altitudeGPS.elevationGain == 0, "subida: oscilação da altitude do GPS num plano não soma (24 m em 13/11)")
    // Subida real pelo GPS: rampa de 30 m em 2 min, com o mesmo ruído, ainda aparece.
    var rampa = RunTracker()
    for t in 0...120 {
        _ = rampa.update(elapsed: Double(t), point: pontoGPS(Double(t), metros: Double(t) * 3, velocidade: 3, erroVelocidade: 0.3,
                                                              altitude: 850 + Double(t) * 0.25 + (t % 2 == 0 ? 4 : -4), precisaoVertical: 6))
    }
    confere(rampa.elevationGain >= 20 && rampa.elevationGain <= 32, "subida: rampa de 30 m pelo GPS aparece (\(Int(rampa.elevationGain)) m)")
    // Barômetro tem prioridade: a primeira leitura dele descarta a subida estimada pelo GPS.
    var misto = altitudeGPS
    misto.barometer(0)
    confere(misto.usesBarometer && misto.elevationGain == 0, "subida: barômetro substitui o GPS")

    // Rota do mapa suavizada: tira o zigue-zague, mantém início, fim e número de pontos.
    let suave = zigue.smoothedRoute()
    let ladoMedio = suave.dropFirst(2).dropLast(2).map { abs($0.longitude - (-43.9)) * 111_194.9 * cos(19.9 * .pi / 180) }.max() ?? 99
    confere(suave.count == zigue.route.count && ladoMedio < 1.5, "rota: média móvel reduz o zigue-zague de 4 m para menos de 1,5 m")

    // Sensor de frequência cardíaca (formato padrão do Bluetooth).
    confere(HeartRateParser.bpm(from: [0x00, 152]) == 152, "sensor de FC: valor em 8 bits")
    confere(HeartRateParser.bpm(from: [0x01, 0x98, 0x00]) == 152, "sensor de FC: valor em 16 bits")
    confere(HeartRateParser.bpm(from: [0x10, 148, 0x20, 0x03]) == 148, "sensor de FC: ignora os intervalos entre batimentos")
    confere(HeartRateParser.bpm(from: [0x00, 0]) == nil && HeartRateParser.bpm(from: [0x01, 0x98]) == nil && HeartRateParser.bpm(from: []) == nil,
            "sensor de FC: sem contato ou leitura incompleta não vira batimento")

    // Correção de 21/11 (corrida real de 20/11: iPhone 10,89 km × Apple Watch 9,73 km no mesmo trecho, e o alerta de
    // "rápido demais" a corrida toda). A velocidade do GPS vem 12% acima da real; o pedômetro anda na distância certa.
    struct Simulado { var t: Double = 0; var real: Double = 0; var passos: Double = 0 }
    func trecho(_ tr: inout RunTracker, _ s: inout Simulado, segundos: Int, real: Double, gps: Double,
                pedometro: Bool = true, precisao: Double = 5, pausado: Bool = false) -> [RunEvent] {
        var eventos: [RunEvent] = []
        for _ in 0..<segundos {
            s.t += 1
            s.real += real
            s.passos += real
            if pedometro, Int(s.t) % 2 == 0 { tr.pedometer(meters: s.passos, at: inicio.addingTimeInterval(s.t)) }
            if pausado { s.real -= real; continue }
            eventos += tr.update(elapsed: s.t, point: pontoGPS(s.t, metros: s.passos, velocidade: gps, erroVelocidade: 0.5, precisao: precisao))
        }
        return eventos
    }
    let leve = PaceRange(fastSecondsPerKm: 370, slowSecondsPerKm: nil)   // "não mais rápido que 6:10"
    let rapidos: ([RunEvent]) -> Int = { $0.filter { if case .tooFast = $0 { return true } else { return false } }.count }

    var comPassos = RunTracker(steps: [GuidedStep(kind: .work, goal: .distance(meters: 10_000), limits: leve)])
    var sp = Simulado()
    _ = comPassos.update(elapsed: 0, point: pontoGPS(0, metros: 0, velocidade: 0, erroVelocidade: 0.5))
    let eventosPassos = trecho(&comPassos, &sp, segundos: 600, real: 2.44, gps: 2.79)   // 6:50/km de verdade
    confere(abs(comPassos.meters - sp.real) / sp.real < 0.01, "pedômetro: distância pelos passos (\(Int(comPassos.meters)) m de \(Int(sp.real)) m)")
    confere(comPassos.gpsMeters > sp.real * 1.08, "pedômetro: a distância do GPS fica guardada à parte para comparar")
    confere(rapidos(eventosPassos) == 0, "pedômetro: correndo a 6:50 com limite de 6:10, nenhum aviso de rápido demais")

    var soGPS = RunTracker(steps: [GuidedStep(kind: .work, goal: .distance(meters: 10_000), limits: leve)])
    var sg = Simulado()
    _ = soGPS.update(elapsed: 0, point: pontoGPS(0, metros: 0, velocidade: 0, erroVelocidade: 0.5))
    let eventosGPS = trecho(&soGPS, &sg, segundos: 600, real: 2.44, gps: 2.79, pedometro: false)
    confere(soGPS.meters > sg.real * 1.08 && rapidos(eventosGPS) > 0, "pedômetro: sem ele, a distância volta a ser a do GPS (o erro de 20/11)")

    // Pedômetro para de responder por 60 s: o GPS conta o trecho, e a volta dele não soma o mesmo trecho de novo.
    var falha = RunTracker()
    var sf = Simulado()
    _ = falha.update(elapsed: 0, point: pontoGPS(0, metros: 0, velocidade: 0, erroVelocidade: 0.5))
    _ = trecho(&falha, &sf, segundos: 120, real: 2.5, gps: 2.5)
    _ = trecho(&falha, &sf, segundos: 60, real: 2.5, gps: 2.5, pedometro: false)
    _ = trecho(&falha, &sf, segundos: 120, real: 2.5, gps: 2.5)
    confere(abs(falha.meters - sf.real) < 15, "pedômetro: falha dele no meio não conta nada duas vezes (\(Int(falha.meters)) m de \(Int(sf.real)) m)")

    // Sem GPS por 60 s (sinal ruim): o que o pedômetro andou entra quando o GPS volta.
    var tunel = RunTracker()
    var st = Simulado()
    _ = tunel.update(elapsed: 0, point: pontoGPS(0, metros: 0, velocidade: 0, erroVelocidade: 0.5))
    _ = trecho(&tunel, &st, segundos: 120, real: 2.5, gps: 2.8)
    _ = trecho(&tunel, &st, segundos: 60, real: 2.5, gps: 2.8, precisao: 80)
    _ = trecho(&tunel, &st, segundos: 120, real: 2.5, gps: 2.8)
    confere(abs(tunel.meters - st.real) < 15, "pedômetro: trecho sem GPS não se perde (\(Int(tunel.meters)) m de \(Int(st.real)) m)")

    // Pausa: os passos dados com a gravação pausada não contam.
    var pausaPassos = RunTracker()
    var sq = Simulado()
    _ = pausaPassos.update(elapsed: 0, point: pontoGPS(0, metros: 0, velocidade: 0, erroVelocidade: 0.5))
    _ = trecho(&pausaPassos, &sq, segundos: 120, real: 2.5, gps: 2.5)
    _ = trecho(&pausaPassos, &sq, segundos: 60, real: 1.2, gps: 1.2, pausado: true)
    pausaPassos.resume()
    _ = trecho(&pausaPassos, &sq, segundos: 120, real: 2.5, gps: 2.5)
    confere(abs(pausaPassos.meters - sq.real) < 15, "pedômetro: o que andou na pausa não entra (\(Int(pausaPassos.meters)) m de \(Int(sq.real)) m)")
}


// Desafios do mês (14/11): metas a partir dos 3 meses anteriores, nunca mais de 10% acima.
do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    func d(_ m: Int, _ dia: Int, _ h: Int = 7) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: dia, hour: h))! }
    var base: [ChallengeSession] = []
    // Agosto a outubro: 8 corridas de 10 km por mês (80 km), maior 16 km em outubro.
    for m in 8...10 { for i in 0..<8 { base.append(ChallengeSession(start: d(m, 2 + i * 3, 6), meters: 10_000, kind: .run)) } }
    base.append(ChallengeSession(start: d(10, 28, 6), meters: 16_000, kind: .run))
    let nov = MonthChallenges.make(month: d(11, 14), sessions: base, calendar: cal)
    let volume = nov.items.first { $0.kind == .volume }!
    // Média (80+80+96)/3 = 85,3 km; +10% = 93,9 → 90 km.
    confere(volume.target == 90_000 && volume.progress == 0, "desafios: volume é a média dos 3 meses + 10%, arredondada para baixo")
    let dias = nov.items.first { $0.kind == .days }!
    confere(dias.target == 9, "desafios: dias com treino = média de antes + 1")
    confere(nov.items.count == 3 && nov.items[2].kind == .strongWeeks, "desafios: novembro tem o tema semanas fortes")
    confere(nov.medal == .none, "desafios: mês sem treino ainda não tem medalha")

    // Dezembro (tema longão): no máximo 5% acima da maior corrida recente.
    let dez = MonthChallenges.make(month: d(12, 1), sessions: base, calendar: cal)
    let longao = dez.items.first { $0.kind == .longRun }
    confere(longao?.target == 16_500, "desafios: longão vai até 5% acima da maior corrida (16 → 16,5 km)")

    // Novembro com 3 treinos numa semana e 90 km: volume e semanas fortes concluídos = prata.
    var mes = base
    for i in 0..<9 { mes.append(ChallengeSession(start: d(11, 2 + i, 6), meters: 10_000, kind: .run)) }
    let feito = MonthChallenges.make(month: d(11, 20), sessions: mes, calendar: cal)
    confere(feito.items.first { $0.kind == .volume }!.isDone && feito.medal >= .silver, "desafios: concluir dois desafios dá prata")
    confere(feito.completed == 3 && feito.medal == .gold, "desafios: 9 dias e 2 semanas fortes completam os três = ouro")

    // Quem está começando: metas mínimas, sem comparar com meses vazios.
    let novo = MonthChallenges.make(month: d(11, 1), sessions: [], calendar: cal)
    confere(novo.items[0].target == 10_000 && novo.items[1].target == 4, "desafios: sem histórico, 10 km e 4 dias")
    // Quem só caminha: o volume conta caminhada.
    let caminha = (0..<10).map { ChallengeSession(start: d(10, 1 + $0 * 2), meters: 3_000, kind: .walk) }
    let soCaminha = MonthChallenges.make(month: d(11, 1), sessions: caminha, calendar: cal)
    confere(soCaminha.items[0].target == 30_000, "desafios: sem corridas, o volume é de caminhada")

    // Projeção do treino de hoje: soma ao volume sem mudar a meta.
    let hoje = MonthChallenges.projected(month: d(11, 14), sessions: base,
                                         adding: ChallengeSession(start: d(11, 14), meters: 12_000, kind: .run), calendar: cal)
    confere(hoje.items[0].progress == 12_000 && hoje.items[0].target == 90_000, "desafios: o treino de hoje soma ao volume sem mudar a meta")

    // Galeria: só meses com treino, do mais recente para o mais antigo.
    let galeria = MonthChallenges.history(before: d(11, 14), sessions: mes, calendar: cal)
    confere(galeria.count == 3 && cal.component(.month, from: galeria[0].month) == 10, "desafios: galeria mostra os meses com treino, mais recente primeiro")
}

// MARK: - Cartão de compartilhar: números × percurso × foto
do {
    let formatos = [CGSize(width: 360, height: 640), CGSize(width: 360, height: 450), CGSize(width: 360, height: 360)]
    var separados = true, dentro = true, espaco = true
    for size in formatos {
        let card = CGRect(origin: .zero, size: size)
        for layout in ShareLayout.allCases {
            let numeros = layout.metricsRect(in: size), rota = layout.routeArea(in: size)
            if numeros.intersects(rota) { separados = false }
            if !card.contains(numeros) || !card.contains(rota) { dentro = false }
            if rota.width < 80 || rota.height < 80 { espaco = false }
        }
    }
    confere(separados, "compartilhar: o percurso nunca fica embaixo dos números")
    confere(dentro, "compartilhar: números e percurso cabem no cartão em todos os formatos")
    confere(espaco, "compartilhar: sobra espaço para o percurso em todos os layouts")

    let story = CGSize(width: 360, height: 640)
    confere(ShareLayout.best(avoiding: [], size: story) == .stripBottom, "compartilhar: sem foto, números embaixo")
    // Pessoa ocupando a metade de baixo da foto: os números sobem.
    let pessoaEmbaixo = CGRect(x: 60, y: 300, width: 240, height: 340)
    confere(ShareLayout.best(avoiding: [pessoaEmbaixo], size: story).isTop, "compartilhar: pessoa embaixo leva os números para cima")
    // Rosto no alto à esquerda e corpo descendo pela esquerda: os números vão para a direita ou para baixo sem cobri-lo.
    let esquerda = CGRect(x: 0, y: 0, width: 170, height: 640)
    let escolhido = ShareLayout.best(avoiding: [esquerda], size: story)
    confere(ShareLayout.area(escolhido.metricsRect(in: story).intersection(esquerda)) == 0, "compartilhar: objeto à esquerda não é coberto")

    // Foto: preenche o cartão, o deslocamento é limitado e a caixa da Vision cai no lugar certo.
    let foto = CGSize(width: 4000, height: 3000)
    let cheia = SharePhotoFrame.displayed(image: foto, card: story, zoom: 1, offset: .zero)
    confere(cheia.height == 640 && cheia.minX < 0 && cheia.maxX > 360, "compartilhar: foto deitada preenche o stories")
    let limite = SharePhotoFrame.clamped(CGSize(width: 10_000, height: 50), image: foto, card: story, zoom: 1)
    confere(abs(limite.width - (cheia.width - 360) / 2) < 0.01 && limite.height == 0, "compartilhar: arrastar a foto não deixa borda vazia")
    let topo = SharePhotoFrame.toCard(CGRect(x: 0.5, y: 0.75, width: 0.5, height: 0.25), displayed: CGRect(x: 0, y: 0, width: 400, height: 800))
    confere(topo == CGRect(x: 200, y: 0, width: 200, height: 200), "compartilhar: caixa da Vision convertida (origem embaixo vira em cima)")
}

// MARK: - Contraste das cores semânticas (WCAG AA: 4,5:1 para texto)
do {
    let p = BrandPalette.self
    let textos: [(String, BrandPalette.Pair)] = [("sucesso", p.successText), ("aviso", p.warningText),
        ("erro", p.dangerText), ("informação", p.infoText), ("força", p.strengthText)]
    for (nome, cor) in textos {
        confere(p.contrast(cor.light, p.cardLight) >= 4.5 && p.contrast(cor.light, p.groupedLight) >= 4.5,
                "cores: texto de \(nome) legível no modo claro")
        confere(p.contrast(cor.dark, p.cardDark) >= 4.5 && p.contrast(cor.dark, p.groupedDark) >= 4.5,
                "cores: texto de \(nome) legível no modo escuro")
    }
    let pares: [(String, BrandPalette.Pair, BrandPalette.Pair)] = [("sucesso", p.successText, p.successSoft),
        ("aviso", p.onWarningSoft, p.warningSoft), ("destaque", p.onAccentSoft, p.accentSoft), ("erro", p.dangerText, p.dangerSoft),
        ("cor de destaque", p.onAccent, p.accent)]
    for (nome, texto, fundo) in pares {
        confere(p.contrast(texto.light, fundo.light) >= 4.5 && p.contrast(texto.dark, fundo.dark) >= 4.5,
                "cores: etiqueta de \(nome) legível nos dois modos")
    }
}

confere(BrandPalette.contrast(BrandPalette.hex(0xFFE600), BrandPalette.hex(0xFFFFFF)) < 3, "convite: amarelo pede texto escuro")
confere(BrandPalette.contrast(BrandPalette.hex(0x1B2556), BrandPalette.hex(0xFFFFFF)) >= 3, "convite: azul-marinho mantém o texto branco")

// MARK: - Treinos sobrepostos (relógio e iPhone gravando juntos, 17/11)
do {
    let hoje = Date(timeIntervalSince1970: 1_800_000_000)
    let relogio = WorkoutOverlap.Item(start: hoje, duration: 3518, kind: "corrida|false", isOwn: false)
    let iphone = WorkoutOverlap.Item(start: hoje.addingTimeInterval(-10), duration: 3533, kind: "corrida|false", isOwn: true)
    let forca = WorkoutOverlap.Item(start: hoje.addingTimeInterval(600), duration: 1200, kind: "forca|false", isOwn: false)
    let depois = WorkoutOverlap.Item(start: hoje.addingTimeInterval(4000), duration: 1800, kind: "corrida|false", isOwn: true)
    confere(WorkoutOverlap.kept([iphone, relogio]) == [1], "sobrepostos: fica o do relógio, não o do iPhone")
    confere(WorkoutOverlap.kept([relogio, iphone, forca, depois]) == [0, 2, 3], "sobrepostos: outra modalidade e outro horário ficam")
    let curto = WorkoutOverlap.Item(start: hoje.addingTimeInterval(3300), duration: 1200, kind: "corrida|false", isOwn: true)
    confere(WorkoutOverlap.kept([relogio, curto]) == [0, 1], "sobrepostos: encostar no fim não é o mesmo treino")
}

// MARK: - Formato do servidor (SportOS): ida e volta entre o aparelho e o contrato novo
do {
    // Os treinos da planilha acima vão para o servidor e voltam iguais.
    let wire = resultado.workouts.map { WireWorkout(spec: $0) }
    let bytes = try! JSONEncoder().encode(wire)
    let back = try! JSONDecoder().decode([WireWorkout].self, from: bytes)
    let again = WireWorkout.workouts(from: back)
    confere(again.issues.isEmpty, "contrato novo: volta sem problemas (\(again.issues.map(\.message)))")
    confere(PlanExporter.csv(for: again.workouts) == PlanExporter.csv(for: resultado.workouts), "contrato novo: ida e volta não muda o treino")

    let tiros = wire[0]
    confere(tiros.activity == "RUN" && tiros.date == "2026-11-10" && tiros.time == "06:00", "contrato novo: atividade, data e hora")
    confere(tiros.steps?.map(\.kind) == ["WARMUP", "WORK", "RECOVERY", "COOLDOWN"], "contrato novo: tipos de etapa em inglês")
    confere(tiros.steps?[0].goal == WireWorkout.Goal(type: "DISTANCE", value: 2000), "contrato novo: meta em metros, como estrutura")
    confere(tiros.steps?[1].paceFast == "4:30" && tiros.steps?[1].paceSlow == "4:50", "contrato novo: faixa de ritmo")
    confere(tiros.steps?[1].repeats == 8 && tiros.steps?[2].repeats == nil, "contrato novo: repetições só na primeira etapa do bloco")
    confere(tiros.steps?[3].goal == WireWorkout.Goal(type: "DISTANCE", value: 1500), "contrato novo: 1,5 km = 1500 m")
    confere(wire[1].activity == "STRENGTH", "contrato novo: musculação = STRENGTH")
    let texto = String(data: bytes, encoding: .utf8) ?? ""
    confere(!texto.contains("\"nome\"") && !texto.contains("etapas") && !texto.contains("ritmo_"), "contrato novo: nenhum campo em português no JSON")

    // Tempo, etapa aberta e esteira.
    var esteira = WorkoutSpec(name: "Esteira", date: DateComponents(year: 2026, month: 11, day: 20), activity: .running)
    esteira.indoor = true
    esteira.warmup = StepSpec(kind: .warmup, goal: .time(seconds: 600), repetitions: 1, sourceRow: 0)
    esteira.blocks = [BlockSpec(steps: [StepSpec(kind: .work, goal: .open, repetitions: 1, sourceRow: 0)], iterations: 1)]
    let w = WireWorkout(spec: esteira)
    confere(w.location == "TREADMILL" && w.time == nil, "contrato novo: esteira = TREADMILL, sem hora quando não há")
    confere(w.steps?[0].goal == WireWorkout.Goal(type: "TIME", value: 600) && w.steps?[1].goal == nil, "contrato novo: tempo em segundos; etapa aberta sem meta")
    let id = UUID()
    let voltou = w.spec(id: id)
    confere(voltou?.id == id && voltou?.isIndoor == true && voltou?.warmup?.goal == .time(seconds: 600), "contrato novo: volta mantém o id, a esteira e o tempo")
    if case .open? = voltou?.blocks.first?.steps.first?.goal { confere(true, "contrato novo: etapa aberta volta aberta") } else { confere(false, "contrato novo: etapa aberta volta aberta") }

    // O que o servidor manda (ex.: treino escrito pelo Claude ou por um treinador no site).
    let json = #"{"name":"Tiros","date":"2026-11-20","time":"06:30","activity":"RUN","location":"TREADMILL","steps":[{"kind":"WARMUP","goal":{"type":"TIME","value":600}},{"kind":"WORK","goal":{"type":"DISTANCE","value":400},"paceFast":"4:00","paceSlow":"4:15","block":"A","repeats":10},{"kind":"RECOVERY","goal":{"type":"DISTANCE","value":200},"block":"A"},{"kind":"COOLDOWN"}]}"#
    let doServidor = try! JSONDecoder().decode(WireWorkout.self, from: Data(json.utf8)).spec(id: UUID())
    confere(doServidor?.blocks.first?.iterations == 10 && doServidor?.blocks.first?.steps.count == 2, "contrato novo: bloco de tiros do servidor")
    confere(doServidor?.date?.hour == 6 && doServidor?.date?.minute == 30 && doServidor?.isIndoor == true, "contrato novo: hora e esteira do servidor")
    confere(doServidor?.cooldown != nil && doServidor?.warmup?.goal == .time(seconds: 600), "contrato novo: aquecimento e desaquecimento do servidor")

    // Situações: o que está gravado no aparelho (português) ↔ o valor do servidor.
    let pares = ["Feito": "DONE", "Não registrado": "NOT_RECORDED", "No relógio": "ON_WATCH", "Enviando…": "SENDING",
                 "Fora do relógio": "NOT_SYNCED", "Sem data": "NO_DATE"]
    confere(pares.allSatisfy { WireCodes.status(local: $0.key) == $0.value && WireCodes.localStatus(wire: $0.value) == $0.key }, "situações: ida e volta")
    confere(WireCodes.status(local: "Vai para o relógio em 3/12") == "SCHEDULED", "situação com data vira SCHEDULED (a data não sobe)")
    confere(WireCodes.status(local: "qualquer coisa") == nil && WireCodes.localStatus(wire: "OUTRO") == nil, "situação desconhecida não é inventada")
    confere(WireCodes.isHealthStatus("DONE") && WireCodes.isHealthStatus("NOT_RECORDED") && !WireCodes.isHealthStatus("ON_WATCH"), "só Feito e Não registrado são dado de saúde")
    confere(WireCodes.wireStep(sheet: "Recuperação") == "RECOVERY" && WireCodes.sheetStep("COOLDOWN") == "desaquecimento", "tipos de etapa: planilha ↔ servidor")
}

// MARK: - Detalhe do treino feito (planejado × realizado por etapa)

/// Um trecho de treino sintético: duração, velocidade (m/s), FC no começo e no fim, potência e inclinação (%).
struct Trecho {
    var s: Double
    var v: Double
    var fc: (Double, Double) = (150, 150)
    var w: Double? = nil
    var inclinacao: Double = 0
    /// O relógio gravou uma divisão no fim deste trecho.
    var marca = true
}

/// Monta as amostras como o relógio grava: distância e potência a cada 2,5 s, FC a cada 5 s, percurso a cada 1 s.
func treinoSintetico(_ trechos: [Trecho], plano: [WorkoutDetailMath.PlanStep], comMarcas: Bool = true) -> WorkoutDetailMath.Input {
    var input = WorkoutDetailMath.Input(elapsed: trechos.reduce(0) { $0 + $1.s })
    input.plan = plano
    var t = 0.0, altitude = 800.0, proximaFC = 0.0
    var marcas: [ClosedRange<Double>] = []
    var inicio = 0.0
    for trecho in trechos {
        var dentro = 0.0
        while dentro < trecho.s {
            let passo = min(2.5, trecho.s - dentro)
            input.distance.append(.init(start: t, end: t + passo, value: trecho.v * passo))
            input.steps.append(.init(start: t, end: t + passo, value: trecho.v > 0.5 ? 2.8 * passo : 0))
            if let w = trecho.w { input.power.append(.init(start: t, end: t + passo, value: w)) }
            if t >= proximaFC {
                proximaFC = t + 5
                let fc = trecho.fc.0 + (trecho.fc.1 - trecho.fc.0) * dentro / trecho.s
                input.heart.append(.init(start: t, end: t, value: fc))
            }
            altitude += trecho.v * passo * trecho.inclinacao / 100
            input.route.append(.init(t: t, altitude: altitude, speed: trecho.v))
            t += passo
            dentro += passo
        }
        if trecho.marca {
            marcas.append(inicio...t)
            inicio = t
        }
    }
    if comMarcas { input.markers = [marcas] }
    return input
}

do {
    typealias P = WorkoutDetailMath.PlanStep
    // Subidas 8 × 60 s (12/11): a caminhada de 30 s depois da 8ª repetição foi avançada aos 21 s e sobrou um trecho de 12 s.
    var plano: [P] = [P(kind: "WARMUP", goal: .distance(1500), paceSlow: 375), P(kind: "RECOVERY", goal: .open)]
    for rep in 1...8 {
        plano += [P(kind: "WORK", goal: .time(60), rep: rep, reps: 8), P(kind: "RECOVERY", goal: .time(30), rep: rep, reps: 8),
                  P(kind: "RECOVERY", goal: .open, rep: rep, reps: 8)]
    }
    plano.append(P(kind: "COOLDOWN", goal: .distance(1500), paceSlow: 375))
    var trechos = [Trecho(s: 1500 / (1000.0 / 387), v: 1000.0 / 387, fc: (130, 151)), Trecho(s: 125, v: 2.5, fc: (140, 136))]
    for rep in 1...8 {
        trechos.append(Trecho(s: 60, v: 220.0 / 60, fc: (140, 161), w: 380 + Double(rep) * 3, inclinacao: 4.7))
        if rep == 8 {
            trechos += [Trecho(s: 21, v: 1.2, fc: (174, 165)), Trecho(s: 12, v: 1.2, fc: (165, 160))]
        } else {
            trechos.append(Trecho(s: 30, v: 1.2, fc: (161, 150)))
        }
        trechos.append(Trecho(s: 100, v: 2.2, fc: (150, 132), inclinacao: -3.4))
    }
    trechos.append(Trecho(s: 1500 / (1000.0 / 417), v: 1000.0 / 417, fc: (150, 158)))
    let subidas = WorkoutDetailMath.compute(treinoSintetico(trechos, plano: plano))
    let etapas = subidas.steps ?? []
    confere(etapas.count == 28 && subidas.stepsSource == "WATCH", "subidas: 27 etapas do plano + 1 sem par, pelas divisões do relógio")
    confere(etapas[0].verdict == "SLOW" && etapas[0].deltaS == 12 && abs((etapas[0].meters ?? 0) - 1500) < 15, "subidas: aquecimento 1,5 km a 6:27 = lento +12 s")
    confere(etapas[2].kind == "WORK" && etapas[2].rep == 1 && abs((etapas[2].meters ?? 0) - 220) <= 3 && etapas[2].movingS == 60, "subidas: 1ª repetição com 220 m em 60 s")
    confere(etapas[2].powerW == 383 && abs((etapas[2].gradePct ?? 0) - 4.7) < 0.8 && (etapas[2].ascentM ?? 0) >= 8, "subidas: potência, inclinação e subida da repetição")
    confere(etapas[3].kind == "RECOVERY" && etapas[3].paceS == nil && abs((etapas[3].hrStart ?? 0) - 161) <= 2 && abs((etapas[3].hrEnd ?? 0) - 150) <= 3, "subidas: recuperação mostra a FC do começo e do fim, sem ritmo")
    confere(etapas[24].flags == ["ADVANCED_EARLY"] && etapas[24].movingS == 21, "subidas: etapa 25 avançada antes da meta (21 s de 30 s)")
    confere(etapas[25].flags == ["EXTRA"] && etapas[25].planned == nil && etapas[25].movingS == 12, "subidas: etapa 26 é o resto, sem par no plano")
    confere(etapas[27].kind == "COOLDOWN" && etapas[27].verdict == "SLOW", "subidas: o desaquecimento continua casado depois da etapa a mais")
    confere(subidas.signals.contains { $0.code == "ADVANCED_EARLY" && $0.step == 25 && $0.value == 21 && $0.goal == 30 }, "subidas: sinal da etapa avançada com o realizado e a meta")
    confere(subidas.signals.contains { $0.code == "STEPS_EXTRA" && $0.count == 1 }, "subidas: sinal de etapa a mais")
    confere(subidas.adherence?.withRange == 2 && subidas.adherence?.inside == 0, "subidas: aderência conta só as etapas com faixa")
    let serie = subidas.series
    confere(serie != nil && serie!.t.count == serie!.dist.count && serie!.t.count == serie!.step.count && serie!.intervalS == 10, "subidas: série a cada 10 s, colunas do mesmo tamanho")
    confere(serie?.step.first == .some(1) && serie?.step.last == .some(28), "subidas: cada ponto da série diz a etapa")

    // Leve 10 km interrompido aos 7,13 km (11/11), com o alerta pelo ritmo médio: foi ao relógio em trechos de 1 km.
    let leve = [P(kind: "WORK", goal: .distance(10000), paceFast: 420, paceSlow: 460, pieceMeters: Array(repeating: 1000, count: 10))]
    var km: [Trecho] = (1...7).map { _ in Trecho(s: 451, v: 1000.0 / 451, fc: (140, 146)) }
    km[6] = Trecho(s: 451, v: 1000.0 / 451, fc: (146, 148), marca: false)
    let parado = Trecho(s: 300, v: 0, fc: (148, 110), marca: true)
    km.insert(parado, at: 7)
    km.append(Trecho(s: 59, v: 130.0 / 59, fc: (120, 140)))
    let interrompido = WorkoutDetailMath.compute(treinoSintetico(km, plano: leve))
    let unica = interrompido.steps?.first
    confere(interrompido.steps?.count == 1 && unica?.flags == ["INTERRUPTED"], "interrompido: os trechos de 1 km voltam a ser uma etapa só, marcada como interrompida")
    confere(abs((unica?.meters ?? 0) - 7130) < 20 && unica?.verdict == "IN", "interrompido: 7,13 km dentro da faixa")
    confere(interrompido.summary.pauses == 1 && abs(interrompido.summary.pauseS - 300) <= 12, "interrompido: a parada de 5 min aparece nas pausas")
    confere(abs((interrompido.summary.paceS ?? 0) - 451) <= 3 && (interrompido.summary.totalS ?? 0) - (interrompido.summary.movingS ?? 0) >= 285, "interrompido: o ritmo usa o tempo em movimento")
    confere(interrompido.signals.contains { $0.code == "INTERRUPTED" && $0.step == 1 && $0.goal == 10000 }, "interrompido: sinal com planejado e realizado")
    confere(interrompido.splits?.count == 8 && interrompido.splits?.last?.meters ?? 0 < 200 && interrompido.splits?[0].s == 451, "interrompido: 7 parciais de 1 km e a última parcial")

    // Longão progressivo sem divisões gravadas: etapas reconstruídas pelas metas; a FC sobe com o ritmo igual.
    let longo = [P(kind: "WORK", goal: .distance(10000), paceFast: 365, paceSlow: 385), P(kind: "WORK", goal: .distance(5000), paceFast: 355, paceSlow: 365)]
    let blocos = [Trecho(s: 3750, v: 1000.0 / 375, fc: (148, 166), w: 240), Trecho(s: 1745, v: 1000.0 / 349, fc: (166, 175), w: 255)]
    let estimado = WorkoutDetailMath.compute(treinoSintetico(blocos, plano: longo, comMarcas: false))
    confere(estimado.stepsSource == "ESTIMATED" && estimado.steps?.count == 2 && estimado.signals.contains { $0.code == "STEPS_ESTIMATED" }, "sem divisões: etapas aproximadas, com o sinal")
    confere(estimado.steps?[0].verdict == "IN" && (estimado.steps?[0].inRangePct ?? 0) >= 95, "sem divisões: bloco 1 dentro da faixa quase o tempo todo")
    confere(estimado.steps?[1].verdict == "FAST" && estimado.steps?[1].deltaS == 6, "sem divisões: bloco 2 rápido +6 s")
    confere((estimado.steps?[0].driftPct ?? 0) > 5 && estimado.driftBasis == "POWER" && estimado.signals.contains { $0.code == "DRIFT" && $0.step == 1 }, "deriva cardíaca acima de 5% no bloco de 62 min")
    confere(estimado.zones?.count == 5 && estimado.zones!.reduce(0, +) > 5000, "zonas de FC somam o treino")

    // Treino sem plano: resumo, parciais e série; nada de etapas. Pico de GPS e FC improvável são sinalizados.
    var avulso = treinoSintetico([Trecho(s: 1800, v: 2.7, fc: (140, 150))], plano: [])
    avulso.route[300].speed = 9.2
    avulso.heart.append(.init(start: 601, end: 601, value: 95))
    let solto = WorkoutDetailMath.compute(avulso)
    confere(solto.steps == nil && solto.adherence == nil && solto.splits?.count == 5, "avulso: sem etapas, com parciais")
    confere(solto.signals.contains { $0.code == "GPS_SPIKE" && $0.value == 33 } && solto.signals.contains { $0.code == "HR_JUMP" }, "avulso: pico de GPS (33 km/h) e salto de FC sinalizados")
    confere(solto.driftPct != nil && solto.driftBasis == "SPEED", "avulso de 30 min: deriva no treino inteiro")

    // A subida que o relógio mediu em cada etapa (barômetro) vale mais que a conta pela altitude do percurso.
    var medido = treinoSintetico([Trecho(s: 600, v: 2.6, inclinacao: 1), Trecho(s: 600, v: 3.0, inclinacao: 2)],
                                 plano: [P(kind: "WARMUP", goal: .time(600)), P(kind: "WORK", goal: .time(600))])
    medido.markerAscent = [11, 31]
    medido.ascentMeta = 31
    let comBarometro = WorkoutDetailMath.compute(medido)
    confere(comBarometro.steps?[0].ascentM == 11 && comBarometro.steps?[1].ascentM == 31 && comBarometro.summary.ascentM == 42,
            "subida: por etapa a do relógio; no total a soma das etapas, não o total incompleto do treino")
    medido.markerAscent = [11, nil]
    let parcial = WorkoutDetailMath.compute(medido).summary.ascentM ?? 0
    confere(parcial >= 11 + 30 && parcial <= 11 + 38, "subida: a etapa sem a medida do relógio entra pela altitude do percurso (\(parcial) m)")
    var comSalto = avulso
    comSalto.route[300].speed = 2.7
    comSalto.gpsSpikes = [9.2, 12]
    confere(WorkoutDetailMath.compute(comSalto).signals.contains { $0.code == "GPS_SPIKE" && $0.count == 2 && $0.value == 43 }, "pico de GPS achado no percurso bruto")

    // Musculação: só o resumo.
    var forca = WorkoutDetailMath.Input(elapsed: 3000, isRun: false)
    forca.averageHeartRate = 112
    forca.topHeartRate = 141
    forca.kcal = 310
    let musculacao = WorkoutDetailMath.compute(forca)
    confere(musculacao.summary.avgHr == 112 && musculacao.summary.kcal == 310 && musculacao.steps == nil && musculacao.series == nil && musculacao.splits == nil, "musculação: só duração, FC e calorias")

    // Formato do servidor: campos vazios não vão; treino de 2 h cabe em 1.000 pontos.
    var wire = ActivityDetailWire(date: "2026-11-12", activity: "RUN", calcVersion: WorkoutDetailMath.version)
    wire.steps = subidas.steps
    wire.series = subidas.series
    let json = String(data: (try? JSONEncoder().encode(wire)) ?? Data(), encoding: .utf8) ?? ""
    confere(json.contains("\"planned\"") && !json.contains("\"verdict\":null") && !json.contains("\"workoutId\""), "formato do servidor: sem campos nulos nas etapas")
    let duasHoras = WorkoutDetailMath.compute(treinoSintetico([Trecho(s: 7200, v: 2.8)], plano: []))
    confere(duasHoras.series?.t.count == 720, "treino de 2 h: 720 pontos na série")
    let seisHoras = WorkoutDetailMath.compute(treinoSintetico([Trecho(s: 21600, v: 2.0)], plano: []))
    confere((seisHoras.series?.t.count ?? 2000) <= 1000 && seisHoras.series?.intervalS == 30, "treino de 6 h: o intervalo da série aumenta para caber em 1.000 pontos")
}

// MARK: - Pular treino

do {
    let dia = SkipRules.day(DateComponents(year: 2026, month: 11, day: 5))
    confere(dia == "2026-11-05" && SkipRules.day(nil) == nil && SkipRules.day(DateComponents(year: 2026)) == nil, "pular: o dia do treino vira AAAA-MM-DD; sem data, nada")
    let pulado = WorkoutSkip(reason: .pain, note: "Panturrilha", day: "2026-11-05", at: Date())
    confere(SkipRules.isActive(pulado, workoutDay: "2026-11-05"), "pular: vale enquanto o treino está no mesmo dia")
    confere(!SkipRules.isActive(pulado, workoutDay: "2026-11-06") && !SkipRules.isActive(pulado, workoutDay: nil) && !SkipRules.isActive(nil, workoutDay: "2026-11-05"),
            "pular: treino que mudou de dia (ou ficou sem data) volta a valer")
    confere(SkipRules.cleanNote("  dormi \n mal  ") == "dormi mal" && SkipRules.cleanNote(String(repeating: "a", count: 400)).count == 280, "pular: o motivo escrito é limpo e cortado em 280")
    confere(SkipReason(wire: "pain_or_injury") == .pain && SkipReason(wire: "NOVO_NO_SERVIDOR") == .other, "pular: código desconhecido do servidor vira outro motivo")
    confere(Set(SkipReason.allCases.map(\.rawValue)) == ["TIRED", "PAIN_OR_INJURY", "SICK", "NO_TIME", "WEATHER", "TRAVEL", "OTHER"], "pular: os códigos são os do servidor")
    // O aparelho manda: o do servidor só entra em treino que acabou de chegar.
    let agora = Date()
    let doServidor = SkipRules.merged(local: nil, serverReason: "SICK", serverNote: " gripe ", workoutDay: "2026-11-05", isNewHere: true, now: agora)
    confere(doServidor?.reason == .sick && doServidor?.note == "gripe" && doServidor?.synced == true, "pular: aparelho novo recebe o que estava no servidor")
    confere(SkipRules.merged(local: nil, serverReason: "SICK", serverNote: nil, workoutDay: "2026-11-05", isNewHere: false, now: agora) == nil,
            "pular: treino que já estava no aparelho não é pulado pelo servidor (a pessoa pode ter acabado de desfazer)")
    confere(SkipRules.merged(local: pulado, serverReason: "SICK", serverNote: nil, workoutDay: "2026-11-05", isNewHere: true, now: agora) == pulado,
            "pular: o que está marcado no aparelho ganha do servidor")
    confere(WireCodes.status(local: "Pulado") == "SKIPPED" && WireCodes.status(local: "Não vou fazer") == "SKIPPED" && WireCodes.localStatus(wire: "SKIPPED") == "Pulado" && !WireCodes.isHealthStatus("SKIPPED"),
            "pular: SKIPPED vai e volta do servidor e não é dado de saúde")
}

// MARK: - Tênis

do {
    var diario = Shoe(name: "Diário", startedOn: "2026-11-01", initialKm: 100, limitKm: 700, isDefault: true)
    let prova = Shoe(name: "Prova", limitKm: nil)
    let ligadas = ["A": diario.id, "B": diario.id, "C": prova.id]
    confere(ShoeMath.usedKm(diario, assignments: ligadas, known: ["A": 10.004, "B": 8.2, "C": 21.1]) == 118.2, "tênis: km = o que já tinha + as corridas ligadas ao par")
    confere(ShoeMath.usedKm(prova, assignments: ligadas, known: ["C": 21.1]) == 21.1, "tênis: cada par soma só as suas corridas")
    // Falta o km de uma corrida (aparelho novo): vale o total que estava na conta, se for maior.
    diario.serverUsedKm = 250
    confere(ShoeMath.usedKm(diario, assignments: ligadas, known: ["A": 10]) == 250, "tênis: sem o km de uma corrida antiga, vale o total guardado na conta")
    confere(ShoeMath.usedKm(diario, assignments: ligadas, known: ["A": 10, "B": 8]) == 118, "tênis: com todas as corridas conhecidas, vale a conta feita no aparelho")

    confere(ShoeMath.wear(usedKm: 590, limitKm: 700) == .fine && ShoeMath.wear(usedKm: 595, limitKm: 700) == .near && ShoeMath.wear(usedKm: 700, limitKm: 700) == .over,
            "tênis: aviso a partir de 85% do limite e de novo ao passar dele")
    confere(ShoeMath.wear(usedKm: 5000, limitKm: nil) == .fine && ShoeMath.fraction(usedKm: 5000, limitKm: nil) == nil, "tênis: sem limite não há aviso")
    confere(ShoeMath.fraction(usedKm: 350, limitKm: 700) == 0.5 && ShoeMath.fraction(usedKm: 900, limitKm: 700) == 1, "tênis: a barra vai de 0 a 1")

    let corridas = [ShoeRun(id: "ANTIGA", day: "2026-10-20", km: 12), ShoeRun(id: "NOVA", day: "2026-11-05", km: 8),
                    ShoeRun(id: "JA", day: "2026-11-06", km: 6), ShoeRun(id: "SEM", day: "2026-11-07", km: 5)]
    let auto = ShoeMath.autoAssign(runs: corridas, assignments: ["JA": prova.id], none: ["SEM"], defaultShoe: diario, today: "2026-11-19")
    confere(auto == ["NOVA": diario.id], "tênis: só a corrida sem par, a partir do primeiro uso e não marcada como “sem tênis” entra no par padrão")
    var semData = diario
    semData.startedOn = nil
    confere(ShoeMath.autoAssign(runs: corridas, assignments: [:], none: [], defaultShoe: semData, today: "2026-11-06").keys.sorted() == ["JA", "SEM"],
            "tênis: par sem data de primeiro uso pega só as corridas de hoje em diante")
    var aposentado = diario
    aposentado.retired = true
    confere(ShoeMath.autoAssign(runs: corridas, assignments: [:], none: [], defaultShoe: aposentado, today: "2026-11-01").isEmpty
            && ShoeMath.autoAssign(runs: corridas, assignments: [:], none: [], defaultShoe: nil, today: "2026-11-01").isEmpty,
            "tênis: sem par padrão (ou com ele aposentado) nenhuma corrida entra sozinha")

    var outro = Shoe(name: "Outro", isDefault: true)
    outro.dirty = false
    let normal = ShoeMath.normalized([diario, outro, aposentado], preferring: outro.id)
    confere(normal.filter(\.isDefault).map(\.id) == [outro.id] && normal[0].dirty && !normal[2].isDefault, "tênis: só um par é o padrão, e aposentado nunca é")
}

// MARK: - Prontidão (sono e sinais de recuperação por dia)
do {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
    func dia(_ d: Int, _ h: Int = 0, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m))!
    }
    // Noite de 19 para 20/11 com fases: 1h de profundo (em dois trechos, um repetido por outra fonte) e 1h30 de REM.
    let fases = [
        SleepInterval(start: dia(19, 23), end: dia(20, 6), kind: .asleep),
        SleepInterval(start: dia(19, 23, 30), end: dia(20, 0), kind: .asleep, stage: .deep),
        SleepInterval(start: dia(20, 1), end: dia(20, 1, 30), kind: .asleep, stage: .deep),
        SleepInterval(start: dia(20, 1, 10), end: dia(20, 1, 30), kind: .asleep, stage: .deep),
        SleepInterval(start: dia(20, 3), end: dia(20, 4, 30), kind: .asleep, stage: .rem),
    ]
    let noites = SleepMath.nights(from: fases, calendar: cal)
    confere(noites.count == 1 && noites[0].deep == 3600 && noites[0].rem == 5400, "prontidão: fases do sono somadas sem contar duas vezes")

    // Temperatura do pulso: diferença para a mediana das noites anteriores, só a partir da 6ª noite.
    var temperaturas: [Date: Double] = [:]
    for d in 1...6 { temperaturas[dia(d)] = 34.0 + (d == 6 ? 0.6 : Double(d % 2) * 0.1) }
    let deltas = ReadinessMath.temperatureDeltas(temperaturas)
    confere(deltas[dia(5)] == nil && abs((deltas[dia(6)] ?? 0) - 0.5) < 0.001, "prontidão: temperatura comparada ao normal da pessoa (+0,5 °C)")

    let medias = ReadinessMath.dailyAverages([(dia(20, 3), 60), (dia(20, 5), 64), (dia(21, 4), 70)], calendar: cal)
    confere(medias[dia(20)] == 62 && medias[dia(21)] == 70, "prontidão: média por dia das leituras soltas")

    let dias = ReadinessMath.days(nights: noites, restingHr: [dia(20): 51.6, dia(10): 50], hrv: [dia(20): 61.54],
                                  respiratory: [dia(21): 14.26], wristTemperature: [:], since: dia(15), calendar: cal)
    confere(dias.map(\.date) == ["2026-11-20", "2026-11-21"], "prontidão: um registro por dia, do mais antigo, sem os de antes do período")
    confere(dias.first == DayUpload(date: "2026-11-20", sleepMin: 420, deepMin: 60, remMin: 90, awakeMin: 0, restingHr: 52, hrvMs: 61.5),
            "prontidão: sono, fases, FC de repouso e VFC arredondados no dia em que a pessoa acordou")
    confere(dias.last?.respiratoryRate == 14.3 && dias.last?.sleepMin == nil, "prontidão: dia só com respiração vai sem sono")

    // Sem relógio no pulso (sono estimado pela cama), não há fases.
    let cama = SleepMath.nights(from: [SleepInterval(start: dia(21, 23), end: dia(22, 7), kind: .inBed)], calendar: cal)
    let semFases = ReadinessMath.days(nights: cama, restingHr: [:], hrv: [:], respiratory: [:], wristTemperature: [:], since: dia(15), calendar: cal)
    confere(semFases.count == 1 && semFases[0].deepMin == nil && semFases[0].sleepMin == 480, "prontidão: sono estimado vai sem fases")
}

// MARK: - Descanso programado (21/11): a folga que o professor marca, diferente do dia vazio
do {
    confere(ValueParser.activity("Descanso") == .rest && ValueParser.activity("folga") == .rest, "descanso: planilha reconhece Descanso e folga")
    confere(ValueParser.kind("Descanso") == .recovery, "descanso: na coluna Etapa continua sendo recuperação")
    let planilha: [[String]] = [
        ["Treino", "Data", "Hora", "Atividade", "Etapa", "Meta", "Ritmo rápido", "Ritmo lento", "Bloco", "Repetições", "Observações"],
        ["Descanso", "23/11/2026", "", "Descanso", "", "", "", "", "", "", "Alongar 15 min"],
        ["Folga com etapa", "24/11/2026", "", "Descanso", "Esforço", "5 km", "", "", "", "", ""],
    ]
    let lido = PlanParser.parse(rows: planilha)
    confere(lido.issues.isEmpty, "descanso: sem etapa não é problema (\(lido.issues.map(\.message)))")
    confere(lido.workouts.count == 2 && lido.workouts.allSatisfy { $0.isRest && $0.blocks.isEmpty && $0.stepCount == 0 },
            "descanso: vira um item sem etapas (etapa escrita por engano é ignorada)")
    confere(lido.workouts.first?.notes == "Alongar 15 min" && lido.workouts.first?.date?.day == 23, "descanso: guarda a data e a observação")

    let descanso = lido.workouts[0]
    let wire = WireWorkout(spec: descanso)
    confere(wire.activity == "REST" && (wire.steps ?? []).isEmpty, "descanso: no servidor é REST, sem etapas")
    let voltou = wire.spec(id: descanso.id)
    confere(voltou?.isRest == true && voltou?.notes == "Alongar 15 min" && voltou?.id == descanso.id, "descanso: volta do servidor como descanso")
    confere(PlanExporter.csv(for: [descanso]) == PlanExporter.csv(for: PlanParser.parse(rows: TreinoDTO.rows([TreinoDTO(spec: descanso)])).workouts),
            "descanso: CSV ida e volta")
    confere(TreinoDTO(spec: descanso).atividade == "descanso" && WireCodes.sheetActivity("REST") == "descanso", "descanso: texto da planilha")
    confere(Fmt.summary(descanso) == "Descanso" && Fmt.activityIcon(.rest) == "bed.double.fill", "descanso: resumo e ícone")
    confere(descanso.totalMeters == 0 && descanso.estimatedDuration == nil, "descanso: não soma distância nem tempo")
}

print("\n\(total - falhas) de \(total) verificações passaram.")
exit(falhas == 0 ? 0 : 1)
