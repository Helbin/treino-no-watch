import HealthKit

/// Sessão de treino do próprio iPhone (iOS 26+), aberta durante a gravação pelo iPhone.
///
/// Por que existe: sem sessão, o HealthKit não lê a frequência cardíaca de fones e cintas pareados com o iPhone
/// (Powerbeats Pro 2, AirPods Pro 3, cintas com o perfil Bluetooth de FC). Com a sessão, o sistema lê e grava as
/// amostras sozinho (WWDC25, sessão 322). De quebra, os dados de saúde ficam disponíveis com o iPhone bloqueado.
///
/// A distância continua sendo a do app (`RunTracker`, pela velocidade do GPS): a coleta de distância do sistema é
/// desligada para não somar em dobro.
@available(iOS 26.0, *)
final class PhoneWorkoutSession: NSObject, HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    private let session: HKWorkoutSession
    let builder: HKLiveWorkoutBuilder
    /// Chamado (na fila principal) quando o HealthKit coleta uma FC nova. Definido uma vez, antes de começar.
    nonisolated(unsafe) var onHeartRate: ((Int, Date) -> Void)?

    init(store: HKHealthStore, configuration: HKWorkoutConfiguration) throws {
        session = try HKWorkoutSession(healthStore: store, configuration: configuration)
        builder = session.associatedWorkoutBuilder()
        super.init()
        let source = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: configuration)
        source.disableCollection(for: HKQuantityType(.distanceWalkingRunning))
        builder.dataSource = source
        session.delegate = self
        builder.delegate = self
    }

    func start(at date: Date) async throws {
        session.startActivity(with: date)
        try await builder.beginCollection(at: date)
    }

    func pause() { session.pause() }
    func resume() { session.resume() }

    /// Encerra a sessão. O treino é fechado depois, por quem chamou, no `builder` (endCollection e finishWorkout).
    func end() { session.end() }

    /// Desiste do treino: encerra e descarta o que a sessão coletou.
    func discard() {
        session.end()
        builder.discardWorkout()
    }

    // MARK: HKWorkoutSessionDelegate

    // O HealthKit chama os delegados numa fila própria: nada aqui pode depender da fila principal.

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}

    // MARK: HKLiveWorkoutBuilderDelegate

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartType = HKQuantityType(.heartRate)
        guard collectedTypes.contains(heartType),
              let statistics = workoutBuilder.statistics(for: heartType),
              let quantity = statistics.mostRecentQuantity() else { return }
        let bpm = Int(quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute())).rounded())
        let time = statistics.mostRecentQuantityDateInterval()?.end ?? Date()
        let handler = onHeartRate
        DispatchQueue.main.async { handler?(bpm, time) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
