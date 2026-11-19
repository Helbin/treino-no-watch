import Foundation
import Observation
import SwiftUI
import AuthenticationServices
import CryptoKit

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
    static let userIDKey = ServerSettings.userIDKey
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
        for coach in people?.coaches ?? [] where coach.brand?.hasLogo == true && brandLogos[coach.id] == nil {
            brandLogos[coach.id] = try? await ServerClient.brandLogo(of: coach.id)
        }
        guard let id = user?.id, !(people?.athletes.isEmpty ?? true) else { return }
        myBrand = (try? await ServerClient.myBrand()) ?? myBrand
        if myBrand?.hasLogo == true, brandLogos[id] == nil {
            brandLogos[id] = try? await ServerClient.brandLogo(of: id)
        }
    }
    private(set) var googleEnabled = false
    /// O servidor aceita o login com a Apple (`/auth/providers`).
    private(set) var appleEnabled = false
    /// Já existe uma conta com o e-mail do login social: falta a pessoa provar que é dela.
    var pendingLink: LinkRequired?
    /// Conexões do Claude com a conta.
    private(set) var connectors: [Connector] = []
    /// Concessões da conta, por destino e por categoria.
    private(set) var grants: [Grant] = []
    /// Valor aleatório do pedido de login com a Apple em andamento (a Apple recebe o SHA-256; o servidor, o valor).
    @ObservationIgnored private var appleNonce: String?
    /// Avisos não lidos (ex.: "Seu professor alterou o treino de quinta").
    private(set) var notices: [Notice] = []
    /// Com quem o atleta compartilha os dados do app Saúde (espelho da conta).
    private(set) var consents = Consents(
        coaches: UserDefaults.standard.bool(forKey: ServerSettings.shareCoachesKey),
        assistant: UserDefaults.standard.bool(forKey: ServerSettings.shareClaudeKey),
        feed: UserDefaults.standard.bool(forKey: AccountStore.muralKey)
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
        await setGrants([Grant(granteeType: Grant.feed, category: Grant.trainingDone, granted: on)])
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
        // A sessão do servidor antigo não vale no SportOS: a pessoa entra de novo (o calendário do aparelho fica).
        if !ServerSettings.isSignedIn, Keychain.get(ServerSettings.legacySessionKey) != nil {
            ServerSettings.clearSession()
            for key in [Self.userIDKey, Self.userNameKey] { UserDefaults.standard.removeObject(forKey: key) }
        }
        if ServerSettings.isSignedIn, let id = UserDefaults.standard.string(forKey: Self.userIDKey) {
            user = AccountUser(id: id, name: UserDefaults.standard.string(forKey: Self.userNameKey) ?? "")
        }
    }

    var isSignedIn: Bool { user != nil }

    /// Falta a declaração de idade (contas criadas antes dela; servidor antigo responde `nil` e não pede).
    var needsAgeConfirmation: Bool { isSignedIn && info?.ageConfirmed == false }

    /// Depois do login, pergunta uma vez sobre os dados de saúde (e a idade, se ainda não foi declarada).
    var needsConsentChoice: Bool { isSignedIn && (!consentChosen || needsAgeConfirmation) }

    var contacts: [Contact] {
        guard let people else { return [] }
        var seen = Set<String>()
        var list: [Contact] = []
        for s in people.athletes where seen.insert(s.id).inserted { list.append(Contact(id: s.id, name: s.name, role: .student)) }
        for c in people.coaches where seen.insert(c.id).inserted { list.append(Contact(id: c.id, name: c.name, role: .coach)) }
        for f in people.friends where seen.insert(f.id).inserted { list.append(Contact(id: f.id, name: f.name, role: .friend)) }
        return list
    }

    // MARK: - Login

    func loadConfig() async {
        let config = try? await ServerClient.config()
        appleEnabled = ServerSettings.appleSignInAllowed && config?.apple.enabled == true
        // O Google no app precisa do client id do tipo iOS (Info.plist) além de estar ligado no servidor.
        googleEnabled = config?.google.enabled == true && !ServerSettings.googleIOSClientID.isEmpty
    }

    private static func randomText(_ bytes: Int = 32) -> String {
        var data = Data(count: bytes)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Prepara o pedido do botão da Apple: nome, e-mail e o nonce deste login.
    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomText()
        appleNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256Hex(nonce)
    }

    /// Login com a Apple (botão nativo). Recebe só os textos, extraídos da credencial.
    func signInWithApple(identityToken: String, authorizationCode: String, name: String?) async {
        guard let nonce = appleNonce else {
            message = String(localized: "Não consegui entrar com a Apple. Tente de novo.")
            return
        }
        appleNonce = nil
        await signIn { try await ServerClient.loginApple(identityToken: identityToken, authorizationCode: authorizationCode,
                                                         nonce: nonce, name: name) }
    }

    /// Login com Google: abre a página do Google numa janela segura (código de autorização com PKCE) e troca o
    /// código pelo token de identidade, que o servidor confere.
    func signInWithGoogle(using session: WebAuthenticationSession) async {
        let clientID = ServerSettings.googleIOSClientID
        guard !clientID.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let scheme = clientID.split(separator: ".").reversed().joined(separator: ".")
            let redirect = scheme + ":/oauth2redirect"
            let verifier = Self.randomText(48), nonce = Self.randomText(), state = Self.randomText(16)
            let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            components.queryItems = [
                .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect),
                .init(name: "response_type", value: "code"), .init(name: "scope", value: "openid email profile"),
                .init(name: "code_challenge", value: challenge), .init(name: "code_challenge_method", value: "S256"),
                .init(name: "nonce", value: nonce), .init(name: "state", value: state),
            ]
            let callback = try await session.authenticate(using: components.url!, callbackURLScheme: scheme,
                                                          preferredBrowserSession: nil)
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard items.first(where: { $0.name == "state" })?.value == state,
                  let code = items.first(where: { $0.name == "code" })?.value else {
                message = String(localized: "O login com Google não devolveu a sessão.")
                return
            }
            var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var form = URLComponents()
            form.queryItems = [
                .init(name: "grant_type", value: "authorization_code"), .init(name: "code", value: code),
                .init(name: "client_id", value: clientID), .init(name: "code_verifier", value: verifier),
                .init(name: "redirect_uri", value: redirect),
            ]
            request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
            struct TokenResponse: Decodable { let id_token: String? }
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let idToken = try? JSONDecoder().decode(TokenResponse.self, from: data).id_token else {
                message = String(localized: "O login com Google não devolveu a sessão.")
                return
            }
            await signIn { try await ServerClient.loginGoogle(idToken: idToken, nonce: nonce) }
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch {
            message = String(localized: "Não consegui entrar com Google: \(error.localizedDescription)")
        }
    }

    /// Login com e-mail e senha (a mesma conta do site do SportOS).
    func signIn(email: String, password: String) async {
        await signIn { try await ServerClient.login(email: email.trimmingCharacters(in: .whitespaces), password: password) }
    }

    /// Conta nova com e-mail e senha; entra em seguida.
    func signUp(name: String, email: String, password: String) async {
        let mail = email.trimmingCharacters(in: .whitespaces)
        await signIn {
            try await ServerClient.signUp(name: name.trimmingCharacters(in: .whitespaces), email: mail, password: password)
            return try await ServerClient.login(email: mail, password: password)
        }
    }

    /// Pede o código por e-mail para provar que a conta existente é da pessoa.
    func sendLinkCode() async {
        guard let link = pendingLink else { return }
        do {
            try await ServerClient.sendLinkCode(link.linkToken)
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    /// Conclui o login social numa conta que já existia, com a senha dela ou o código recebido por e-mail.
    func confirmLink(password: String?, code: String?) async {
        guard let link = pendingLink else { return }
        await signIn { try await ServerClient.confirmLink(link.linkToken, password: password, code: code) }
    }

    private func signIn(_ login: () async throws -> LoginResponse) async {
        isWorking = true
        defer { isWorking = false }
        do {
            let response = try await login()
            pendingLink = nil
            await finishLogin(response)
        } catch ServerError.linkRequired(let link) {
            pendingLink = link
            message = nil
        } catch {
            message = String(localized: "Não consegui entrar: \(error.localizedDescription)")
        }
    }

    private func finishLogin(_ login: LoginResponse) async {
        ServerSettings.store(access: login.token, refresh: login.refreshToken)
        UserDefaults.standard.set(login.user.id, forKey: Self.userIDKey)
        UserDefaults.standard.set(login.user.name, forKey: Self.userNameKey)
        user = login.user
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
        ServerSettings.clearSession()
        for key in [Self.userIDKey, Self.userNameKey, ServerSettings.shareCoachesKey, ServerSettings.shareClaudeKey,
                    ServerSettings.shareOrganizationsKey, ServerSettings.shareHealthProfileKey,
                    ServerSettings.shareWorkoutDetailKey,
                    ServerSettings.consentChosenKey, PlanStore.historySignatureKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        user = nil
        info = nil
        people = nil
        overview = [:]
        notices = []
        consents = Consents(coaches: false, assistant: false)
        grants = []
        connectors = []
        pendingLink = nil
        team = nil
        consentChosen = false
    }

    // MARK: - Privacidade

    /// Guarda as concessões da conta e o espelho local que decide o que sai do iPhone.
    private func applyGrants(_ list: [Grant]) {
        grants = list
        consents = Consents(grants: list)
        func any(_ category: String, _ types: [String]) -> Bool {
            list.contains { $0.granted && $0.category == category && types.contains($0.granteeType) }
        }
        let d = UserDefaults.standard
        d.set(consents.coaches, forKey: ServerSettings.shareCoachesKey)
        d.set(consents.assistant, forKey: ServerSettings.shareClaudeKey)
        d.set(any(Grant.trainingDone, [Grant.tenant]), forKey: ServerSettings.shareOrganizationsKey)
        d.set(any(Grant.healthProfile, [Grant.coaches, Grant.tenant, Grant.assistant]), forKey: ServerSettings.shareHealthProfileKey)
        d.set(any(Grant.trainingDetail, [Grant.coaches, Grant.tenant, Grant.assistant]), forKey: ServerSettings.shareWorkoutDetailKey)
        d.set(consents.feed, forKey: AccountStore.muralKey)
    }

    /// A concessão está ligada? `granteeID` só vale para organizações.
    func isGranted(_ type: String, _ category: String, granteeID: String? = nil) -> Bool {
        grants.contains { $0.granted && $0.granteeType == type && $0.category == category
            && (type != Grant.tenant || $0.granteeId == granteeID) }
    }

    /// Grava a escolha do atleta nos dois destinos gerais (professores e Claude), nas duas categorias, e no mural.
    /// É o que a tela de primeira escolha usa; a tela de privacidade liga e desliga uma a uma com `setGrants`.
    func setConsents(_ c: Consents, confirmAge: Bool = false) async {
        var list: [Grant] = []
        for (type, on) in [(Grant.coaches, c.coaches), (Grant.assistant, c.assistant)] {
            for category in [Grant.trainingDone, Grant.healthProfile] {
                list.append(Grant(granteeType: type, category: category, granted: on))
            }
        }
        list.append(Grant(granteeType: Grant.feed, category: Grant.trainingDone, granted: c.feed))
        await setGrants(list, confirmAge: confirmAge)
    }

    /// Liga ou desliga concessões (e grava a declaração de idade, se veio junto).
    /// Desligar a última de uma categoria apaga do servidor os dados dela.
    func setGrants(_ changes: [Grant], confirmAge: Bool = false) async {
        do {
            var result: GrantsInfo?
            if confirmAge { result = try await ServerClient.confirmAge() }
            // Sem a declaração de idade o servidor recusa ligar; desligar sempre pode.
            let allowed = (result?.ageConfirmedAt != nil || info?.ageConfirmed == true) ? changes : changes.filter { !$0.granted }
            if !allowed.isEmpty { result = try await ServerClient.setGrants(allowed) }
            if let result {
                applyGrants(result.grants)
                info?.grants = result.grants
                info?.ageConfirmed = result.ageConfirmedAt != nil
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
            user = me.user
            UserDefaults.standard.set(me.user.id, forKey: Self.userIDKey)
            UserDefaults.standard.set(me.user.name, forKey: Self.userNameKey)
            applyGrants(me.grants)
            people = try await ServerClient.people()
            if let athletes = people?.athletes, !athletes.isEmpty,
               let o = try? await ServerClient.studentsOverview() {
                overview = Dictionary(o.athletes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            } else {
                overview = [:]
            }
            notices = (try? await ServerClient.notices()) ?? notices
            connectors = (try? await ServerClient.connectors()) ?? connectors
            await loadBrands()
        } catch ServerError.unauthorized(_) {
            clearLocalSession()
            message = String(localized: "Sua sessão expirou. Entre de novo.")
        } catch {
            message = error.localizedDescription
        }
    }

    /// Encerra uma conexão do Claude com a conta.
    func revokeConnector(_ id: String) async {
        do {
            try await ServerClient.revokeConnector(id)
            connectors.removeAll { $0.id == id }
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: - Pessoas

    func createInvite(kind: String) async throws -> Invite {
        try await ServerClient.createInvite(kind: kind)
    }

    func previewInvite(_ code: String) async throws -> InvitePreview {
        try await ServerClient.previewInvite(code)
    }

    /// Aceita um convite. `grants` são as chaves escolhidas na tela de convite de organização.
    func acceptInvite(_ code: String, grants: [Grant] = []) async throws {
        try await ServerClient.acceptInvite(code, grants: grants)
        await refresh()
    }

    /// Adere ao treino pelo app numa organização onde a pessoa já é aluna.
    func joinOrganization(_ id: String) async throws {
        try await ServerClient.joinOrganization(id)
        await refresh()
    }

    /// Sai da organização: ela deixa de ver os dados na hora; os treinos que prescreveu ficam no calendário.
    func leaveOrganization(_ id: String) async throws {
        try await ServerClient.leaveOrganization(id)
        await refresh()
    }

    func remove(_ contactID: String, kind: String) async throws {
        if kind == "organization" {
            try await ServerClient.leaveOrganization(contactID)
            await refresh()
            return
        }
        try await ServerClient.removeConnection(contactID, kind: kind)
        people = try? await ServerClient.people()
    }

    /// Manda um treino para a caixa de entrada de outra pessoa (o app dela pede confirmação).
    func send(_ spec: WorkoutSpec, to contact: Contact) async throws {
        try await ServerClient.send([WireWorkout(spec: spec)], title: spec.name, to: contact.id)
    }

    /// Professor: grava o treino direto no calendário do aluno (como cópia, com id novo).
    func schedule(_ spec: WorkoutSpec, for student: Contact) async throws {
        var copy = spec
        copy.id = UUID()
        try await ServerClient.putWorkout(copy, for: student.id)
    }
}
