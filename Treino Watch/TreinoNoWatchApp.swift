import SwiftUI

@main
struct TreinoNoWatchApp: App {
    @State private var planStore = PlanStore()
    @State private var healthStore = HealthStore()
    @State private var accountStore = AccountStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(planStore)
                .environment(healthStore)
                .environment(accountStore)
        }
        // App fechado: o iOS acorda o app de tempos em tempos para sincronizar e avisar mudanças no plano.
        .backgroundTask(.appRefresh(BackgroundRefresh.taskID)) { [planStore, healthStore] in
            await BackgroundRefresh.run(store: planStore, health: healthStore)
        }
    }
}
