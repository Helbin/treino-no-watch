import Foundation
// Calendário de exemplo para as telas da loja: semana de 9 a 15/11 (feita) e a seguinte (planejada).
let en = CommandLine.arguments.contains("en")
func t(_ pt: String, _ e: String) -> String { en ? e : pt }
func day(_ d: Int, _ h: Int, _ m: Int = 0) -> DateComponents { DateComponents(year: 2026, month: 11, day: d, hour: h, minute: m) }
func pace(_ s: String?) -> Double? { s.map { let p = $0.split(separator: ":").compactMap { Double($0) }; return p[0] * 60 + p[1] } }
func step(_ k: StepKind, km: Double? = nil, min: Double? = nil, fast: String? = nil, slow: String? = nil) -> StepSpec {
    let goal: GoalSpec = km.map { .distance(meters: $0 * 1000) } ?? min.map { .time(seconds: $0 * 60) } ?? .open
    let pr = (fast == nil && slow == nil) ? nil : PaceRange(fastSecondsPerKm: pace(fast), slowSecondsPerKm: pace(slow))
    return StepSpec(kind: k, goal: goal, pace: pr, blockKey: nil, repetitions: 1, sourceRow: 0)
}
func run(_ name: String, _ date: DateComponents, warm: Double? = 2, blocks: [BlockSpec], cool: Double? = 1, notes: String? = nil) -> WorkoutSpec {
    WorkoutSpec(name: name, date: date, activity: .running, notes: notes,
                warmup: warm.map { step(.warmup, km: $0, slow: "7:00") }, blocks: blocks, cooldown: cool.map { step(.cooldown, km: $0) })
}
func easy(_ n: String, _ km: Double, _ d: DateComponents) -> WorkoutSpec {
    run(n, d, warm: nil, blocks: [BlockSpec(key: nil, steps: [step(.work, km: km, fast: "6:00", slow: "6:40")], iterations: 1)], cool: nil)
}
let strength = { (d: DateComponents) in WorkoutSpec(name: t("Musculação — membros inferiores", "Strength — lower body"), date: d, activity: .strength,
    notes: t("Agachamento 4×10\nLevantamento terra romeno 3×10\nAfundo 3×12 cada perna\nPrancha 3×45 s", "Squat 4×10\nRomanian deadlift 3×10\nLunges 3×12 each leg\nPlank 3×45 s")) }
let w: [WorkoutSpec] = [
    easy(t("Leve 6 km", "Easy 6 km"), 6, day(9, 6)),
    run(t("Intervalado 8×400 m", "Intervals 8×400 m"), day(10, 6), blocks: [BlockSpec(key: "A", steps: [step(.work, km: 0.4, fast: "4:30", slow: "4:50"), step(.recovery, km: 0.2)], iterations: 8)], cool: 1.5),
    strength(day(11, 18, 30)),
    run(t("Limiar 3×2 km", "Threshold 3×2 km"), day(12, 6), blocks: [BlockSpec(key: "B", steps: [step(.work, km: 2, fast: "5:05", slow: "5:20"), step(.recovery, min: 2)], iterations: 3)]),
    easy(t("Leve 8 km", "Easy 8 km"), 8, day(14, 7)),
    run(t("Longão 16 km", "Long run 16 km"), day(15, 20), warm: nil, blocks: [BlockSpec(key: nil, steps: [step(.work, km: 16, fast: "6:00", slow: "6:30")], iterations: 1)], cool: nil,
        notes: t("Hidratação a cada 30 min. Termine forte nos últimos 2 km.", "Drink every 30 min. Finish strong in the last 2 km.")),
    easy(t("Regenerativo 5 km", "Recovery 5 km"), 5, day(16, 6)),
    run(t("Intervalado 6×800 m", "Intervals 6×800 m"), day(17, 6), blocks: [BlockSpec(key: "A", steps: [step(.work, km: 0.8, fast: "4:40", slow: "4:55"), step(.recovery, min: 2)], iterations: 6)]),
    strength(day(18, 18, 30)),
    run(t("Progressivo 10 km", "Progression 10 km"), day(19, 6), warm: nil, blocks: [BlockSpec(key: nil, steps: [
        step(.work, km: 4, fast: "6:00", slow: "6:20"), step(.work, km: 3, fast: "5:40", slow: "5:55"), step(.work, km: 3, fast: "5:20", slow: "5:35")], iterations: 1)], cool: nil),
    easy(t("Leve 8 km", "Easy 8 km"), 8, day(21, 7)),
    run(t("Longão 18 km", "Long run 18 km"), day(22, 7), warm: nil, blocks: [BlockSpec(key: nil, steps: [step(.work, km: 18, fast: "6:00", slow: "6:30")], iterations: 1)], cool: nil),
]
FileHandle.standardOutput.write(try! JSONEncoder().encode(w))
