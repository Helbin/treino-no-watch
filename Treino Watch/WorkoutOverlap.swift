import Foundation

/// O mesmo treino gravado por dois aparelhos ao mesmo tempo (ex.: Apple Watch e o iPhone pelo app) aparece duas vezes
/// no app Saúde. Em 17/11 a semana somou 17,3 km em vez de 8,1 km. Aqui se decide qual dos dois fica.
/// Só Foundation, para ser testado no Mac (`scripts/testar-app.sh`).
enum WorkoutOverlap {
    struct Item {
        var start: Date
        var duration: TimeInterval
        /// Modalidade (corrida, caminhada, força…): só treinos da mesma modalidade são o mesmo treino.
        var kind: String
        /// Gravado por este app (pelo iPhone). Entre os dois, fica o do outro aparelho (relógio, cinta…).
        var isOwn: Bool
        /// Gravado por um Apple Watch.
        var isWatch = false
        /// Tem frequência cardíaca própria.
        var hasHeartRate = false

        var end: Date { start.addingTimeInterval(duration) }
    }

    /// Sobreposição mínima, em fração do treino mais curto, para contar como o mesmo treino.
    static let minShare = 0.5

    /// Índices que ficam, na ordem original.
    static func kept(_ items: [Item]) -> [Int] {
        var hidden = Set<Int>()
        for i in items.indices where !hidden.contains(i) {
            for j in items.indices where j > i && !hidden.contains(j) && items[i].kind == items[j].kind {
                let a = items[i], b = items[j]
                let overlap = min(a.end, b.end).timeIntervalSince(max(a.start, b.start))
                let shorter = min(a.duration, b.duration)
                guard shorter > 0, overlap >= shorter * minShare else { continue }
                // Fica o do outro aparelho; entre dois de fora, o do Apple Watch; depois o que tem FC; por fim o mais longo.
                let dropFirst: Bool
                if a.isOwn != b.isOwn {
                    dropFirst = a.isOwn
                } else if a.isWatch != b.isWatch {
                    dropFirst = b.isWatch
                } else if a.hasHeartRate != b.hasHeartRate {
                    dropFirst = b.hasHeartRate
                } else {
                    dropFirst = a.duration < b.duration
                }
                hidden.insert(dropFirst ? i : j)
                if dropFirst { break }
            }
        }
        return items.indices.filter { !hidden.contains($0) }
    }
}
