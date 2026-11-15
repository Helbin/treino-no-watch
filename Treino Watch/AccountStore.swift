import Foundation
import Observation
import SwiftUI
import AuthenticationServices

/// Pessoa com quem o usuário pode trocar treinos.
struct Contact: Identifiable, Hashable {
    enum Role: String {
        case student = "Aluno(a)", coach = "Professor(a)", friend = "Amigo(a)"

        var label: String {
            switch self {
            case .student: return String(localized: "Aluno(a)")
            case .coach: return String(localized: "Professor(a)")
            case .friend: return String(localized: "Amigo(a)")
            }
        }
    }
    let id: String
    let name: String
    let role: Role
}

/// Conta no servidor: login (Apple ou Google), pessoas conectadas, convites e envio de treinos.
@MainActor
@Observable
final class AccountStore {
    static let userIDKey = "contaUsuarioID"
    static let userNameKey = "contaUsuarioNome"

    /// Usuário atual sem precisar da instância (usado pela sincronização do calendário).
    static var currentUserID: String? {
        ServerSettings.isSignedIn ? UserDefaults.standard.string(forKey: userIDKey) : nil
    }

    private(set) var user: AccountUser?
    private(set) var info: AccountInfo?
    private(set) var people: People?
    /// Visão geral dos alunos (só para quem tem alunos; nil em servidor antigo).
    private(set) var overview: [String: StudentOverview] = [:]
    /// Marca da própria assessoria (só para quem tem alunos).
    private(set) var myBrand: BrandInfo?
    /// Logos por id do professor (inclui a própria), para o cartão de compartilhamento.
    private(set) var brandLogos: [String: Data] = [:]

    func saveBrand(name: String, logo: Data?, removeLogo: Bool, color: String) async throws {
        myBrand = try await ServerClient.saveBrand(name: name, logo: logo, removeLogo: removeLogo, color: color)
        guard let id = user?.id else { return }
        if let logo { brandLogos[id] = logo } else if removeLogo { brandLogos[id] = nil }
    }

    /// Busca as marcas que faltam: as dos professores da pessoa e a dela, se tiver alunos.
    private func loadBrands() async {
        for coach in people?.professores ?? [] where coach.marca?.temLogo == true && brandLogos[coach.id] == nil {
            brandLogos[coach.id] = try? await ServerClient.brandLogo(of: coach.id)
        }
        guard let id = user?.id, !(people?.alunos.isEmpty ?? true) else { return }
        myBrand = (try? await ServerClient.myBrand()) ?? myBrand
        if myBrand?.temLogo == true, brandLogos[id] == nil {
            brandLogos[id] = try? await ServerClient.brandLogo(of: id)
        }
    }
    private(set) var googleEnabled = false
    /// O servidor aceita o login com a Apple deste app (bundle id listado em /api/config).
    private(set) var appleEnabled = false
    /// Avisos não lidos (ex.: "Seu professor alterou o treino de quinta").
    private(set) var notices: [Notice] = []
    /// Com quem o atleta compartilha os dados do app Saúde (espelho da conta).
    private(set) var consents = Consents(
        professores: UserDefaults.standard.bool(forKey: ServerSettings.shareCoachesKey),
        claude: UserDefaults.standard.bool(forKey: ServerSettings.shareClaudeKey),
        mural: UserDefaults.standard.bool(forKey: AccountStore.muralKey)
    )
    static let muralKey = "compartilharMural"
    /// Aba Equipe: grupos e mural (nil = ainda não carregou ou servidor antigo).
    var team: TeamInfo?

    func refreshTeam() async {
        guard isSignedIn else { team = nil; return }
        if let t = try? await ServerClient.team() { team = t }
    }

    /// Liga ou desliga "Aparecer no mural" sem mexer nos outros consentimentos. Desligar apaga as publicações.
    func setMural(_ on: Bool) async {
        var c = consents
        c.mural = on
        await setConsents(c)
        await refreshTeam()
    }
    /// O atleta já escolheu (sim ou não) sobre compartilhar os dados do Saúde.
    private(set) var consentChosen = UserDefaults.standard.bool(forKey: ServerSettings.consentChosenKey)
    var isWorking = false
    var message: String?
    /// Código de convite vindo de um link (treinowatch://convite?codigo=…), mostrado na aba Turma.
    var pendingInvite: String?

    /// Chamado depois do login para subir o calendário local.
    @ObservationIgnored var onSignIn: (() async -> Void)?

    init() {
        if ServerSettings.isSignedIn, let id = UserDefaults.standard.string(forKey: Self.userIDKey) {
            user = AccountUser(id: id, nome: UserDefaults.standard.string(forKey: Self.userNameKey) ?? "", email: nil)
        }
    }

    var isSignedIn: Bool { user != nil }

    /// Falta a declaração de idade (contas criadas antes dela; servidor antigo responde `nil` e não pede).
    var needsAgeConfirmation: Bool { isSignedIn && info?.maioridadeConfirmada == false }

    /// Depois do login, pergunta uma vez sobre os dados de saúde (e a idade, se ainda não foi declarada).
    var needsConsentChoice: Bool { isSignedIn && (!consentChosen || needsAgeConfirmation) }

    var contacts: [Contact] {
        guard let people else { return [] }
        var seen = Set<String>()
        var list: [Contact] = []
        for s in people.alunos where seen.insert(s.id).inserted { list.append(Contact(id: s.id, name: s.nome, role: .student)) }
        for c in people.professores where seen.insert(c.id).inserted { list.append(Contact(id: c.id, name: c.nome, role: .coach)) }
        for f in people.amigos where seen.insert(f.id).inserted { list.append(Contact(id: f.id, name: f.nome, role: .friend)) }
        return list
    }

    // MARK: - Login

    func loadConfig() async {
        let config = try? await ServerClient.config()
        googleEnabled = (config?.googleClientID ?? "").isEmpty == false
        let bundle = Bundle.main.bundleIdentifier ?? ""
        appleEnabled = ServerSettings.appleSignInAllowed && (config?.appleBundles ?? []).contains(bundle)
    }

    /// Login com a Apple (botão nativo). Recebe só os textos, extraídos da credencial.
    func signInWithApple(identityToken: String, name: String?) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await ServerClient.loginApple(identityToken: identityToken, name: name)
            await finishLogin(token: response.token, user: response.usuario)
        } catch {
            message = String(localized: "Não consegui entrar: \(error.localizedDescription)")
        }
    }

    /// Login com Google: abre a página do servidor numa janela segura e volta por treinowatch://auth?token=…
    func signInWithGoogle(using session: WebAuthenticationSession) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let url = ServerSettings.baseURL.appendingPathComponent("auth/google/app")
            let callback = try await session.authenticate(using: url, callbackURLScheme: "treinowatch",
                                                          preferredBrowserSession: nil)
            guard let token = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "token" })?.value else {
                message = String(localized: "O login com Google não devolveu a sessão.")
                return
            }
            let me = try await ServerClient.me(token: token)
            await finishLogin(token: token, user: me.usuario)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            message = String(localized: "Não consegui entrar com Google: \(error.localizedDescription)")
        }
    }

    private func finishLogin(token: String, user: AccountUser) async {
        Keychain.set(token, for: ServerSettings.sessionKey)
        UserDefaults.standard.set(user.id, forKey: Self.userIDKey)
        UserDefaults.standard.set(user.nome, forKey: Self.userNameKey)
        self.user = user
        message = nil
        await refresh()
        await onSignIn?()
    }

    func signOut() async {
        await ServerClient.logout()
        clearLocalSession()
    }

    func deleteAccount() async {
        do {
            try await ServerClient.deleteAccount()
            clearLocalSession()
        } catch {
            message = String(localized: "Não consegui apagar a conta: \(error.localizedDescription)")
        }
    }

    private func clearLocalSession() {
        Keychain.set(nil, for: ServerSettings.sessionKey)
        for key in [Self.userIDKey, Self.userNameKey, ServerSettings.shareCoachesKey, ServerSettings.shareClaudeKey,
                    ServerSettings.consentChosenKey, PlanStore.historySignatureKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        user = nil
        info = nil
        people = nil
        overview = [:]
        notices = []
        consents = Consents(professores: false, claude: false)
        team = nil
        consentChosen = false
    }

    // MARK: - Privacidade

    private func applyConsents(_ c: Consents) {
        consents = c
        UserDefaults.standard.set(c.professores, forKey: ServerSettings.shareCoachesKey)
        UserDefaults.standard.set(c.claude, forKey: ServerSettings.shareClaudeKey)
        UserDefaults.standard.set(c.mural, forKey: AccountStore.muralKey)
    }

    /// Grava a escolha do atleta na conta (e a declaração de idade, se veio junto).
    /// Desligar tudo apaga do servidor os dados do Saúde.
    func setConsents(_ c: Consents, confirmAge: Bool = false) async {
        do {
            let (saved, ageConfirmed) = try await ServerClient.updateConsents(c, confirmAge: confirmAge)
            applyConsents(saved)
            if let ageConfirmed, let current = info {
                info = AccountInfo(usuario: current.usuario, mcpURL: current.mcpURL, mcpURLPessoal: current.mcpURLPessoal,
                                   login: current.login, consentimentos: saved, maioridadeConfirmada: ageConfirmed)
            }
            consentChosen = true
            UserDefaults.standard.set(true, forKey: ServerSettings.consentChosenKey)
            // O retrato do perfil é apagado do servidor ao desligar; ao religar, sobe de novo.
            AutoProfile.forgetSent()
            // Reenvia o histórico na próxima sincronização (ou para de enviar).
            UserDefaults.standard.removeObject(forKey: PlanStore.historySignatureKey)
            await onSignIn?()
        } catch {
            message = String(localized: "Não consegui salvar a privacidade: \(error.localizedDescription)")
        }
    }

    // MARK: - Avisos

    func dismissNotices() async {
        let ids = notices.map(\.id)
        notices = []
        try? await ServerClient.markNoticesRead(ids)
    }

    // MARK: - Dados da conta

    func refresh() async {
        guard ServerSettings.isSignedIn else { return }
        do {
            let me = try await ServerClient.me()
            info = me
            user = me.usuario
            UserDefaults.standard.set(me.usuario.nome, forKey: Self.userNameKey)
            if let c = me.consentimentos { applyConsents(c) }
            people = try await ServerClient.people()
            if let alunos = people?.alunos, !alunos.isEmpty,
               let o = try? await ServerClient.studentsOverview() {
                overview = Dictionary(o.alunos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            } else {
                overview = [:]
            }
            notices = (try? await ServerClient.notices()) ?? notices
            await loadBrands()
        } catch ServerError.unauthorized(_) {
            clearLocalSession()
            message = String(localized: "Sua sessão expirou. Entre de novo.")
        } catch {
            message = error.localizedDescription
        }
    }

    func webCode() async throws -> WebCode {
        try await ServerClient.webCode()
    }

    // MARK: - Pessoas

    func createInvite(kind: String) async throws -> Invite {
        try await ServerClient.createInvite(kind: kind)
    }

    func previewInvite(_ code: String) async throws -> InvitePreview {
        try await ServerClient.previewInvite(code)
    }

    func acceptInvite(_ code: String) async throws {
        try await ServerClient.acceptInvite(code)
        people = try? await ServerClient.people()
    }

    func remove(_ contactID: String, kind: String) async throws {
        try await ServerClient.removeConnection(contactID, kind: kind)
        people = try? await ServerClient.people()
    }

    /// Manda um treino para a caixa de entrada de outra pessoa (o app dela pede confirmação).
    func send(_ spec: WorkoutSpec, to contact: Contact) async throws {
        try await ServerClient.send([TreinoDTO(spec: spec)], title: spec.name, to: contact.id)
    }

    /// Professor: grava o treino direto no calendário do aluno (como cópia, com id novo).
    func schedule(_ spec: WorkoutSpec, for student: Contact) async throws {
        var copy = spec
        copy.id = UUID()
        try await ServerClient.putWorkout(copy, for: student.id)
    }
}
