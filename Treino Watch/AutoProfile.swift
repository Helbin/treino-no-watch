import Foundation

/// Retrato do momento atual do atleta, calculado das corridas lidas do app Saúde.
/// Preenche o perfil de atleta sozinho e sobe para o servidor (só com o compartilhamento do Saúde ligado),
/// para o professor e o Claude montarem o plano em cima do que a pessoa está fazendo de fato.
struct AthleteSnapshot {
    /// Média das últimas 4 semanas completas.
    let runsPerWeek: Double
    let weeklyKm: Double
    /// Corrida mais longa das últimas 6 semanas.
    let longestKm: Double
    /// Faixa de ritmo das corridas leves (s/km), quando há corridas suficientes com frequência cardíaca.
    let easyPace: ClosedRange<Double>?
    /// Resumo em texto que vai para o servidor (campo `momento_saude`). É dado, não tela: sempre em português e km.
    let summary: String
}

enum AutoProfile {
    static let enabledKey = "perfilAutomatico"
    private static let sentKey = "perfilAutomaticoEnviado"
    /// Medidas do corpo: só sobem se a pessoa ligar (desligado por padrão), além do compartilhamento do Saúde.
    static let bodyEnabledKey = "incluirMedidasCorpo"
    private static let bodySentKey = "medidasCorpoEnviadas"

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Nil quando ainda há pouco histórico (menos de 3 corridas em 6 semanas).
    static func snapshot(health: HealthStore, records: RecordsStore) -> AthleteSnapshot? {
        let now = Date()
        let day: TimeInterval = 86_400
        let recentRuns = health.entries.filter { $0.activity == .running && $0.start >= now.addingTimeInterval(-42 * day) }
        guard recentRuns.count >= 3 else { return nil }

        let weeks = health.weeklySummaries(weeks: 7)
        let complete = Array(weeks.dropFirst().prefix(4))
        guard !complete.isEmpty else { return nil }
        let weeklyKm = complete.map(\.runKm).reduce(0, +) / Double(complete.count)
        let runsPerWeek = Double(complete.map(\.runs).reduce(0, +)) / Double(complete.count)
        let longestKm = (recentRuns.compactMap(\.meters).max() ?? 0) / 1000

        var easyPace: ClosedRange<Double>?
        if let maxHeartRate = health.observedMaxHeartRate {
            let paces = health.entries
                .filter { $0.activity == .running && $0.start >= now.addingTimeInterval(-56 * day) }
                .filter { ($0.meters ?? 0) >= 3000 && ($0.averageHeartRate ?? .infinity) < maxHeartRate * 0.78 }
                .compactMap(\.pace)
                .sorted()
            if paces.count >= 3 {
                easyPace = paces[paces.count / 4]...paces[min(paces.count - 1, paces.count * 3 / 4)]
                // Ritmo padrão de etapa nova no editor e nos modelos, arredondado para 5 s.
                UserDefaults.standard.set((paces[paces.count / 4] / 5).rounded() * 5, forKey: WorkoutTemplate.easyPaceKey)
            }
        }

        func number(_ value: Double) -> String { String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",") }
        var parts = ["Últimas 4 semanas: \(number(runsPerWeek)) corridas/semana, \(number(weeklyKm)) km/semana",
                     "Corrida mais longa (6 semanas): \(number(longestKm)) km"]
        if let easyPace {
            parts.append("Ritmo leve: \(Fmt.pace(easyPace.lowerBound))–\(Fmt.pace(easyPace.upperBound))/km")
        }
        if !records.records.isEmpty {
            let list = records.records.map { record -> String in
                let label = record.meters == 21_097.5 ? "meia maratona" : RecordsStore.label(record.meters)
                return "\(label) \(Fmt.duration(record.seconds)) (\(Fmt.fixed(record.date, "MM/yyyy")))"
            }
            parts.append("Recordes: " + list.joined(separator: "; "))
        }
        if let vo2 = health.vo2Max { parts.append("VO2 máx \(number(vo2.current))") }
        if let maxHeartRate = health.observedMaxHeartRate { parts.append("FC máxima observada: \(Int(maxHeartRate.rounded())) bpm") }
        let streak = Journey.streakWeeks(health.entries)
        if streak > 0 { parts.append("Sequência: \(streak) semana(s) com treino") }

        return AthleteSnapshot(runsPerWeek: runsPerWeek, weeklyKm: weeklyKm, longestKm: longestKm,
                               easyPace: easyPace, summary: parts.joined(separator: ". ") + ".")
    }

    /// Manda o retrato ao servidor quando ele mudou. Só com conta, com o Saúde compartilhado e com a opção ligada.
    static func sync(health: HealthStore, records: RecordsStore) async {
        guard enabled, ServerSettings.isSignedIn, ServerSettings.healthProfileSharingAllowed,
              let snapshot = snapshot(health: health, records: records) else { return }
        guard UserDefaults.standard.string(forKey: sentKey) != snapshot.summary else { return }
        let text = "Atualizado em \(Fmt.fixed(Date(), "dd/MM/yyyy")) pelo app. " + snapshot.summary
        do {
            try await ServerClient.patchOwnProfile(summary: text,
                                                   weeklyKm: (snapshot.weeklyKm * 10).rounded() / 10,
                                                   longestKm: (snapshot.longestKm * 10).rounded() / 10)
            UserDefaults.standard.set(snapshot.summary, forKey: sentKey)
        } catch {
            // Sem rede ou servidor antigo: tenta de novo na próxima abertura.
        }
    }

    /// Medidas do corpo: sobem quando mudam; ao desligar a opção, saem do servidor.
    static func syncBody(health: HealthStore) async {
        let defaults = UserDefaults.standard
        guard ServerSettings.isSignedIn else { return }
        let wanted = defaults.bool(forKey: bodyEnabledKey) && ServerSettings.healthProfileSharingAllowed
        let sent = defaults.string(forKey: bodySentKey)
        if !wanted {
            // Só apaga o que este aparelho mandou (sem o Saúde compartilhado, o servidor já apagou).
            guard sent != nil else { return }
            var cleared = !ServerSettings.healthProfileSharingAllowed
            if !cleared { cleared = (try? await ServerClient.patchOwnBody(nil)) != nil }
            if cleared { defaults.removeObject(forKey: bodySentKey) }
            return
        }
        guard health.lastLoad != nil, let summary = health.body?.summary, summary != sent else { return }
        let text = "Atualizado em \(Fmt.fixed(Date(), "dd/MM/yyyy")) pelo app. " + summary
        if (try? await ServerClient.patchOwnBody(text)) != nil {
            defaults.set(summary, forKey: bodySentKey)
        }
    }

    /// Ao desligar o compartilhamento ou a opção, o que foi mandado deixa de valer como "já enviado".
    static func forgetSent() {
        UserDefaults.standard.removeObject(forKey: bodySentKey)
        UserDefaults.standard.removeObject(forKey: sentKey)
    }
}
