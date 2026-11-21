import Foundation
import WorkoutKit

/// Textos para mostrar os treinos, no idioma do app (português ou inglês).
enum Fmt {
    /// Idioma do app com a região do aparelho: decide vírgula ou ponto e a ordem dia/mês.
    static let locale: Locale = {
        var components = Locale.Components(locale: .current)
        let language = Bundle.main.preferredLocalizations.first ?? "pt-BR"
        components.languageComponents = Locale.Language.Components(identifier: language)
        return Locale(components: components)
    }()

    static func pace(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    /// Ritmo na unidade da pessoa, com a unidade: "5:30/km" ou "8:51/mi". Entra em segundos por km.
    static func paceUnit(_ secondsPerKm: Double) -> String {
        paceNumber(secondsPerKm) + "/" + UnitSystem.distanceSymbol
    }

    /// Ritmo na unidade da pessoa, sem a unidade.
    static func paceNumber(_ secondsPerKm: Double) -> String {
        pace(secondsPerKm * UnitSystem.paceFactor)
    }

    /// Converte um ritmo escrito por km ("5:30") para a unidade da pessoa, com a unidade.
    static func paceUnit(text: String) -> String {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        guard parts.count == 2 else { return text + "/km" }
        return paceUnit(parts[0] * 60 + parts[1])
    }

    /// Distância na unidade da pessoa: "10,0 km" ou "6,2 mi". O nome ficou do tempo em que só havia km.
    static func km(_ meters: Double) -> String {
        let f = NumberFormatter()
        f.locale = locale
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 2
        let value = meters / UnitSystem.metersPerUnit
        return (f.string(from: NSNumber(value: value)) ?? "\(value)") + " " + UnitSystem.distanceSymbol
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    static func goal(_ g: GoalSpec) -> String {
        switch g {
        case .open:
            return String(localized: "livre")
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
            return String(localized: "não mais rápido que \(paceUnit(f))")
        }
        switch (p.fastSecondsPerKm, p.slowSecondsPerKm) {
        case let (f?, s?): return "\(paceNumber(f))–\(paceUnit(s))"
        case let (f?, nil): return String(localized: "não mais rápido que \(paceUnit(f))")
        case let (nil, s?): return String(localized: "não mais lento que \(paceUnit(s))")
        default: return nil
        }
    }

    /// Faixa que vai para o relógio (plano + folga, e só o lado rápido nas etapas leves se assim escolhido).
    static func alertRange(_ s: StepSpec) -> String? {
        paceRange(AlertSettings.limits(for: s))
    }

    static func step(_ s: StepSpec) -> String {
        var parts = [s.kind.label, goal(s.goal)]
        if let range = paceRange(s.pace) { parts.append(range) }
        return parts.joined(separator: " · ")
    }

    /// Formata a data com os campos do padrão ("EEEE, d/M", "d MMM"…), na ordem do idioma do app.
    /// Padrões com hífen (nomes de arquivo) ficam exatamente como escritos.
    static func format(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = locale
        if pattern.contains("-") {
            f.dateFormat = pattern
        } else {
            let fields = pattern.filter(\.isLetter)
            f.dateFormat = DateFormatter.dateFormat(fromTemplate: fields, options: 0, locale: locale) ?? pattern
        }
        return f.string(from: date)
    }

    /// Data em formato fixo, para o que é dado e não texto de tela (situação enviada ao servidor).
    static func fixed(_ date: Date, _ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.dateFormat = pattern
        return f.string(from: date)
    }

    /// "segunda-feira, 9/11"
    static func dayTitle(_ date: Date) -> String { format(date, "EEEE, d/M") }

    /// "06:55"
    static func time(_ date: Date) -> String { format(date, "HH:mm") }

    static func date(_ comps: DateComponents?) -> String {
        guard let comps, let d = Calendar.current.date(from: comps) else { return String(localized: "sem data") }
        let day = format(d, "EEE, d/M")
        return comps.hour == nil ? day : String(localized: "\(day) às \(time(d))")
    }

    static func activityIcon(_ activity: ActivityKind) -> String {
        switch activity {
        case .running: return "figure.run"
        case .strength: return "dumbbell.fill"
        case .rest: return "bed.double.fill"
        }
    }

    /// Resumo curto: "10 etapas · 10,0 km", "Musculação" ou "Descanso".
    static func summary(_ spec: WorkoutSpec) -> String {
        if spec.activity != .running { return spec.activity.label }
        var parts = [spec.stepCount == 1 ? String(localized: "1 etapa") : String(localized: "\(spec.stepCount) etapas")]
        if spec.totalMeters > 0 { parts.append(km(spec.totalMeters)) }
        if spec.isIndoor { parts.append(String(localized: "esteira")) }
        return parts.joined(separator: " · ")
    }

    static func name(of plan: WorkoutPlan) -> String {
        if case .custom(let workout) = plan.workout {
            return workout.displayName ?? String(localized: "Treino")
        }
        return String(localized: "Treino")
    }
}
