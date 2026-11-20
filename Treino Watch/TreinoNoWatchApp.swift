import SwiftUI

@main
struct TreinoNoWatchApp: App {
    @State private var planStore = PlanStore()
    @State private var healthStore = HealthStore()
    @State private var accountStore = AccountStore()
    @State private var recordsStore = RecordsStore()
    @State private var sleepStore = SleepStore()
    @State private var runRecorder = RunRecorder()
    @State private var shoeStore = ShoeStore()

    init() {
        // Com o app fechado, o app Saúde acorda o app quando um treino novo é gravado, e sai o aviso pós-treino.
        WorkoutNotifier.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(planStore)
                .environment(healthStore)
                .environment(accountStore)
                .environment(recordsStore)
                .environment(sleepStore)
                .environment(runRecorder)
                .environment(shoeStore)
        }
        // App fechado: o iOS acorda o app de tempos em tempos para sincronizar e avisar mudanças no plano.
        .backgroundTask(.appRefresh(BackgroundRefresh.taskID)) { [planStore, healthStore] in
            await BackgroundRefresh.run(store: planStore, health: healthStore)
        }
    }
}
