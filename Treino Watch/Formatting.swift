import Foundation
import WorkoutKit

/// Textos em português para mostrar os treinos.
enum Fmt {
    static let ptBR = Locale(identifier: "pt_BR")

    static func pace(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    static func km(_ meters: Double) -> String {
        let f = NumberFormatter()
        f.locale = ptBR
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 2
        return (f.string(from: NSNumber(value: meters / 1000)) ?? "\(meters / 1000)") + " km"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func goal(_ g: GoalSpec) -> String {
        switch g {
        case .open:
            return "livre"
        case .distance(let m):
            return m < 1000 ? "\(Int(m.rounded())) m" : km(m)
        case .time(let s):
            let total = Int(s.rounded())
            if total < 120 { return "\(total) s" }
            if total % 60 == 0 { return "\(total / 60) min" }
            return "\(total / 60):" + String(format: "%02d", total % 60) + " min"
        }
    }

    /// Faixa do plano (o alvo). Para a faixa que o relógio usa no alerta, veja `alertRange`.
    static func paceRange(_ p: PaceRange?, onlyFast: Bool = false) -> String? {
        guard let p else { return nil }
        if onlyFast {
            guard let f = p.fastSecondsPerKm else { return nil }
            return "não mais rápido que \(pace(f))/km"
        }
        switch (p.fastSecondsPerKm, p.slowSecondsPerKm) {
        case let (f?, s?): return "\(pace(f))–\(pace(s))/km"
        case let (f?, nil): return "não mais rápido que \(pace(f))/km"
        case let (nil, s?): return "não mais lento que \(pace(s))/km"
        default: return nil
        }
    }

    /// Faixa que vai para o relógio (plano + folga, e só o lado rápido nas etapas leves se assim escolhido).
    static func alertRange(_ s: StepSpec) -> String? {
        paceRange(AlertSettings.limits(for: s))
    }

    static func step(_ s: StepSpec) -> String {
        var parts = [s.kind.rawValue, goal(s.goal)]
        if let range = paceRange(s.pace) { parts.append(range) }
        return parts.joined(separator: " · ")
    }

    static func format(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = ptBR
        f.dateFormat = pattern
        return f.string(from: date)
    }

    /// "segunda-feira, 9/11"
    static func dayTitle(_ date: Date) -> String { format(date, "EEEE, d/M") }

    /// "06:55"
    static func time(_ date: Date) -> String { format(date, "HH:mm") }

    static func date(_ comps: DateComponents?) -> String {
        guard let comps, let d = Calendar.current.date(from: comps) else { return "sem data" }
        return format(d, comps.hour == nil ? "EEE, d/M" : "EEE, d/M 'às' HH:mm")
    }

    static func activityIcon(_ activity: ActivityKind) -> String {
        activity == .strength ? "dumbbell.fill" : "figure.run"
    }

    /// Resumo curto: "10 etapas · 10,0 km" ou "Musculação".
    static func summary(_ spec: WorkoutSpec) -> String {
        if spec.activity == .strength { return "Musculação" }
        var parts = [spec.stepCount == 1 ? "1 etapa" : "\(spec.stepCount) etapas"]
        if spec.totalMeters > 0 { parts.append(km(spec.totalMeters)) }
        return parts.joined(separator: " · ")
    }

    static func name(of plan: WorkoutPlan) -> String {
        if case .custom(let workout) = plan.workout {
            return workout.displayName ?? "Treino"
        }
        return "Treino"
    }
}
