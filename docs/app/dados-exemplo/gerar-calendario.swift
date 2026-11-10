import Foundation

func day(_ d: Int, _ m: Int, _ h: Int? = nil, _ min: Int = 0) -> DateComponents {
    var c = DateComponents(year: 2026, month: m, day: d)
    if let h { c.hour = h; c.minute = min }
    return c
}
func pace(_ s: String?) -> Double? {
    guard let s else { return nil }
    let p = s.split(separator: ":").compactMap { Double($0) }
    return p[0] * 60 + p[1]
}
func step(_ k: StepKind, km: Double? = nil, min: Double? = nil, fast: String? = nil, slow: String? = nil) -> StepSpec {
    let goal: GoalSpec = km.map { .distance(meters: $0 * 1000) } ?? min.map { .time(seconds: $0 * 60) } ?? .open
    let pr = (fast == nil && slow == nil) ? nil : PaceRange(fastSecondsPerKm: pace(fast), slowSecondsPerKm: pace(slow))
    return StepSpec(kind: k, goal: goal, pace: pr, blockKey: nil, repetitions: 1, sourceRow: 0)
}
func run(_ name: String, _ date: DateComponents, warm: Double? = 2, blocks: [BlockSpec], cool: Double? = 1, notes: String? = nil) -> WorkoutSpec {
    WorkoutSpec(name: name, date: date, activity: .running, notes: notes,
                warmup: warm.map { step(.warmup, km: $0, slow: "7:00") }, blocks: blocks,
                cooldown: cool.map { step(.cooldown, km: $0) })
}
let w: [WorkoutSpec] = [
    run("Leve 6 km", day(9, 11, 6), warm: nil, blocks: [BlockSpec(key: nil, steps: [step(.work, km: 6, fast: "6:00", slow: "6:40")], iterations: 1)], cool: nil),
    run("Intervalado 8×400 m", day(10, 11, 6), blocks: [BlockSpec(key: "A", steps: [step(.work, km: 0.4, fast: "4:30", slow: "4:50"), step(.recovery, km: 0.2)], iterations: 8)], cool: 1.5,
        notes: "Recuperação trotando leve. Foque em manter os tiros iguais."),
    WorkoutSpec(name: "Musculação — membros inferiores", date: day(11, 11, 18, 30), activity: .strength,
                notes: "Agachamento 4×10\nLevantamento terra romeno 3×10\nAfundo 3×12 cada perna\nPanturrilha 4×15\nPrancha 3×45 s"),
    run("Limiar 3×2 km", day(12, 11, 6), blocks: [BlockSpec(key: "B", steps: [step(.work, km: 2, fast: "5:05", slow: "5:20"), step(.recovery, min: 2)], iterations: 3)]),
    run("Longão 16 km", day(14, 11, 7), warm: nil, blocks: [BlockSpec(key: nil, steps: [step(.work, km: 16, fast: "6:15")], iterations: 1)], cool: nil,
        notes: "Hidratação a cada 30 min. Não passe de 6:15/km."),
    run("Leve 8 km", day(17, 11, 6), warm: nil, blocks: [BlockSpec(key: nil, steps: [step(.work, km: 8, fast: "6:00", slow: "6:40")], iterations: 1)], cool: nil),
    run("Progressivo 10 km", day(19, 11, 6), warm: nil, blocks: [BlockSpec(key: nil, steps: [
        step(.work, km: 4, fast: "6:00", slow: "6:20"), step(.work, km: 3, fast: "5:40", slow: "5:55"), step(.work, km: 3, fast: "5:20", slow: "5:35")], iterations: 1)], cool: nil),
    run("Longão 18 km", day(21, 11, 7), warm: nil, blocks: [BlockSpec(key: nil, steps: [step(.work, km: 18, fast: "6:15")], iterations: 1)], cool: nil),
]
FileHandle.standardOutput.write(try JSONEncoder().encode(w))
