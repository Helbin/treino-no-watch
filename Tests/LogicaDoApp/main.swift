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

print("\n\(total - falhas) de \(total) verificações passaram.")
exit(falhas == 0 ? 0 : 1)
