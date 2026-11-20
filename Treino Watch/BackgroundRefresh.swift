import Foundation
import BackgroundTasks
import UserNotifications

/// Avisos com o app fechado: o iOS acorda o app de tempos em tempos (Background App Refresh), o app sincroniza
/// com a conta, atualiza o relógio e, se algo mudou no plano, mostra uma notificação.
///
/// Limite: quem decide quando acordar é o iOS (em geral algumas vezes por dia, conforme o uso do app; nada se o
/// app foi fechado à força ou se "Atualização em segundo plano" estiver desligada). Aviso instantâneo exige push
/// pelo servidor (APNs), que depende de conta paga de desenvolvedor.
enum BackgroundRefresh {
    static let taskID = "com.helbertkreitlow.treinonowatch.atualizar"
    static let enabledKey = "notificarMudancas"
    private static let notifiedKey = "notificacoesEnviadas"
    /// Quando a atualização em segundo plano rodou neste processo (o aviso pós-treino usa para não confundir os dois despertares).
    private(set) static var lastRun: Date?

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Pede ao iOS a próxima verificação (no mínimo daqui a 1 hora).
    static func schedule() {
        guard enabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Pede permissão para notificações (o iOS só pergunta uma vez).
    @discardableResult
    static func requestPermission() async -> Bool {
        #if DEBUG
        // Capturas de tela no Simulador: sem o pedido do sistema por cima da tela.
        if UserDefaults.standard.bool(forKey: "modoCaptura") { return false }
        #endif
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        default:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    /// Roda em segundo plano: sincroniza e avisa o que mudou.
    @MainActor
    static func run(store: PlanStore, health: HealthStore) async {
        lastRun = Date()
        schedule()
        guard enabled, ServerSettings.isSignedIn else { return }
        store.health = health

        var notified = Set(UserDefaults.standard.stringArray(forKey: notifiedKey) ?? [])

        // 1. Mudanças feitas por outra pessoa ou pelo Claude (avisos do servidor).
        let notices = ((try? await ServerClient.notices()) ?? []).filter { !notified.contains("a:\($0.id)") }
        // 2. Treinos enviados para revisar (Claude, professor, amigos).
        let inbox = ((try? await ServerClient.fetchInbox()) ?? []).filter { !notified.contains("e:\($0.id)") }
        // 3. Calendário: baixa o que mudou e atualiza o relógio e o Calendário do iPhone.
        let changes = await store.syncCloud()
        await store.syncWatch()
        store.syncCalendar()

        if let first = notices.first {
            let extra = notices.count > 1 ? String(localized: " (e mais \(notices.count - 1) mudança(s))") : ""
            await post(title: String(localized: "Seu plano de treino mudou"), body: first.text + extra)
        } else if let changes, changes.total > 0 {
            await post(title: String(localized: "Treinos atualizados"), body: changes.summary)
        }
        if !inbox.isEmpty {
            let count = inbox.reduce(0) { $0 + $1.workouts.count }
            let from = inbox.first?.from ?? "Claude"
            await post(title: String(localized: "Treinos para revisar"),
                       body: String(localized: "\(from) enviou \(count) treino(s). Abra o app para conferir antes de irem para o relógio."))
        }

        notices.forEach { notified.insert("a:\($0.id)") }
        inbox.forEach { notified.insert("e:\($0.id)") }
        UserDefaults.standard.set(Array(notified.suffix(300)), forKey: notifiedKey)
    }

    private static func post(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
