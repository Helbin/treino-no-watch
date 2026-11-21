import Foundation
import Security

/// Endereço do servidor (SportOS) e sessão da conta.
enum ServerSettings {
    /// Endereço alternativo (Você → Ajustes → Avançado). Vazio = servidor padrão.
    static let urlKey = "servidorURLv3"
    static let defaultURL = URL(string: "https://api.sportos.com.br")!
    /// Par de tokens da sessão. O de acesso dura pouco; o de renovação troca a cada uso.
    static let accessKey = "sportosAcesso"
    static let refreshKey = "sportosRenovacao"
    /// Sessão do servidor antigo (Cloudflare): não vale no SportOS e é apagada na primeira abertura.
    static let legacySessionKey = "sessao"
    /// "Sign in with Apple" exige time pago (o do Fábio). O botão aparece quando o servidor diz que o login com a
    /// Apple está ligado (`/auth/providers`). Com o Personal Team (sem a capability), deixe `false`.
    static let appleSignInAllowed = true
    /// Client id do tipo iOS criado no Google Cloud para este app. Vazio = sem botão do Google no app.
    static var googleIOSClientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "GoogleIOSClientID") as? String) ?? ""
    }

    /// Endereço alternativo do servidor só vale em build de desenvolvimento: no app publicado, a sessão nunca é
    /// enviada para outro endereço (evita roubo de sessão por engenharia social).
    static var baseURL: URL {
        #if DEBUG
        guard let text = UserDefaults.standard.string(forKey: urlKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              let url = URL(string: text.hasSuffix("/") ? String(text.dropLast()) : text),
              url.scheme == "https" || url.host() == "localhost" || url.host() == "127.0.0.1" else { return defaultURL }
        return url
        #else
        return defaultURL
        #endif
    }

    /// Site do SportOS (política de privacidade, guia do Claude, páginas de convite e de treino compartilhado).
    static var siteURL: URL {
        let api = baseURL
        if api == defaultURL { return URL(string: "https://sportos.com.br")! }
        // Desenvolvimento: a API local fica na porta 3350 e o site na 5191.
        if api.host() == "localhost" || api.host() == "127.0.0.1" { return URL(string: "http://localhost:5191")! }
        var text = api.absoluteString
        if let range = text.range(of: "://api.") { text.replaceSubrange(range, with: "://") }
        return URL(string: text) ?? api
    }

    /// Endereço que a pessoa cola no Claude para ligar o conector.
    static var connectorURL: String { baseURL.absoluteString + "/mcp" }

    /// Abre no Claude a janela "Adicionar conector personalizado" com o nome e o endereço já preenchidos. A pessoa só
    /// confere e confirma lá; depois o Claude chama a tela de permissão do SportOS.
    static var claudeInstallURL: URL {
        var parts = URLComponents(string: "https://claude.ai/customize/connectors")!
        parts.queryItems = [
            URLQueryItem(name: "modal", value: "add-custom-connector"),
            URLQueryItem(name: "connectorName", value: "SportOS Training"),
            URLQueryItem(name: "connectorUrl", value: connectorURL),
        ]
        // O Claude espera o endereço com ":" e "/" codificados.
        parts.percentEncodedQuery = parts.queryItems?.map { item in
            let value = (item.value ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
            return "\(item.name)=\(value)"
        }.joined(separator: "&")
        return parts.url!
    }

    static var token: String? { Keychain.get(accessKey) }
    static var isSignedIn: Bool { Keychain.get(refreshKey) != nil }
    static let userIDKey = "contaUsuarioID"
    /// Id da conta que está no aparelho (para saber se um calendário é o da própria pessoa).
    static var currentUserID: String? { isSignedIn ? UserDefaults.standard.string(forKey: userIDKey) : nil }

    static func store(access: String, refresh: String) {
        Keychain.set(access, for: accessKey)
        Keychain.set(refresh, for: refreshKey)
    }

    static func clearSession() {
        Keychain.set(nil, for: accessKey)
        Keychain.set(nil, for: refreshKey)
        Keychain.set(nil, for: legacySessionKey)
    }

    // Consentimento para dados do app Saúde (espelho local do que está na conta).
    static let shareCoachesKey = "compartilharSaudeProfessores"
    static let shareClaudeKey = "compartilharSaudeClaude"
    static let shareOrganizationsKey = "compartilharSaudeOrganizacoes"
    static let shareHealthProfileKey = "compartilharPerfilSaude"
    static let shareWorkoutDetailKey = "compartilharDetalhesTreino"
    static let consentChosenKey = "consentimentoSaudeEscolhido"
    /// Só manda ao servidor o que vem do app Saúde se o atleta autorizou ao menos um destino (professores, uma
    /// organização ou o Claude). O mural sozinho não conta.
    static var healthSharingAllowed: Bool {
        let d = UserDefaults.standard
        return d.bool(forKey: shareCoachesKey) || d.bool(forKey: shareClaudeKey) || d.bool(forKey: shareOrganizationsKey)
    }
    /// O detalhe de cada treino (etapas, FC, potência, altitude) só sai do iPhone com a categoria própria ligada para
    /// alguém, além dos treinos realizados.
    static var workoutDetailSharingAllowed: Bool {
        healthSharingAllowed && UserDefaults.standard.bool(forKey: shareWorkoutDetailKey)
    }
    /// O retrato do app Saúde e as medidas do corpo no perfil precisam da categoria "perfil de saúde".
    static var healthProfileSharingAllowed: Bool {
        UserDefaults.standard.bool(forKey: shareHealthProfileKey)
    }
}

/// Guarda a sessão no Keychain (não vai para backups nem para outros apps).
enum Keychain {
    private static let service = "com.helbertkreitlow.treinonowatch"

    #if TESTING
    /// Nos testes de rede (scripts/testar-rede.sh) a sessão fica na memória, sem tocar no Keychain do Mac.
    nonisolated(unsafe) static var memory: [String: String] = [:]
    static func get(_ key: String) -> String? { memory[key] }
    static func set(_ value: String?, for key: String) { memory[key] = value }
    #else
    static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String?, for key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    #endif
}

/// Conta que já existe com o mesmo e-mail do login social: a pessoa prova que é dela (senha ou código por e-mail).
struct LinkRequired: Codable, Equatable {
    let linkToken: String
    /// E-mail mascarado, para mostrar na tela.
    let email: String
    /// "PASSWORD" e/ou "EMAIL_CODE".
    let methods: [String]
}

enum ServerError: LocalizedError {
    case notSignedIn
    case unauthorized(String)
    /// Erro do servidor: status HTTP, código estável (pode vir vazio) e mensagem no idioma do app.
    /// **Decida pelo código, nunca pelo texto.**
    case server(Int, String, code: String = "")
    case linkRequired(LinkRequired)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return String(localized: "Entre na sua conta em Você → Ajustes.")
        case .unauthorized(let message): return message
        case .server(_, let message, _): return message
        case .linkRequired: return String(localized: "Já existe uma conta com este e-mail. Confirme que ela é sua.")
        }
    }

    /// Código do erro (ex.: "ADJUSTMENT_REASON_REQUIRED"), quando o servidor mandou um.
    var code: String {
        if case .server(_, _, let code) = self { return code }
        return ""
    }
}

// MARK: - Tipos da API

/// Marca da assessoria de um professor: nome e se tem logo (a imagem vem por `ServerClient.brandLogo`).
struct BrandInfo: Codable, Hashable {
    let name: String?
    /// Cor da assessoria (#RRGGBB), quando o professor escolheu uma.
    var color: String? = nil
    let hasLogo: Bool
}

struct AccountUser: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    /// Só vem para a própria conta. O e-mail das outras pessoas não é devolvido.
    var email: String? = nil
    /// Só vem para professores, na lista de pessoas.
    var brand: BrandInfo? = nil
}

/// Uma concessão: para quem (`granteeType`, e a organização em `granteeId`) e o quê (`category`).
struct Grant: Codable, Hashable {
    static let coaches = "COACHES", tenant = "TENANT", assistant = "ASSISTANT", feed = "FEED"
    static let trainingDone = "TRAINING_DONE", healthProfile = "HEALTH_PROFILE", trainingDetail = "TRAINING_DETAIL"

    var granteeType: String
    var granteeId: String? = nil
    var granteeName: String? = nil
    var category: String
    var granted: Bool
}

/// Resumo das concessões no formato que as telas antigas usam (uma chave por destino).
struct Consents: Equatable {
    /// Professores pessoais recebem os treinos realizados.
    var coaches: Bool
    /// O Claude da própria pessoa recebe os treinos realizados.
    var assistant: Bool
    /// "Aparecer no mural" da aba Equipe.
    var feed: Bool = false

    init(coaches: Bool, assistant: Bool, feed: Bool = false) {
        self.coaches = coaches
        self.assistant = assistant
        self.feed = feed
    }

    init(grants: [Grant]) {
        func on(_ type: String, _ category: String) -> Bool {
            grants.contains { $0.granteeType == type && $0.category == category && $0.granted }
        }
        coaches = on(Grant.coaches, Grant.trainingDone)
        assistant = on(Grant.assistant, Grant.trainingDone)
        feed = on(Grant.feed, Grant.trainingDone)
    }
}

struct GrantsInfo: Codable {
    let policyVersion: String
    /// Quando a pessoa declarou ter 18 anos ou autorização do responsável. Ausente = ainda não declarou.
    let ageConfirmedAt: String?
    let grants: [Grant]
}

// MARK: - Equipe (grupos e mural)

struct TeamGroup: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    /// OWNER | MEMBER
    let role: String
    let members: Int

    var isOwner: Bool { role == "OWNER" }
}

struct FeedPost: Codable, Identifiable, Hashable {
    struct Author: Codable, Hashable { let id: String; let name: String }
    let id: String
    let author: Author
    /// TRAINED (só o nome do treino) | SHARED (com os números que a pessoa escolheu)
    let kind: String
    let title: String
    let detail: String?
    let createdAt: String
    var applause: Int
    var applauded: Bool
    let mine: Bool

    var date: Date? { ISO8601DateFormatter.parse(createdAt) }
}

struct TeamInfo: Codable {
    let feedEnabled: Bool
    let groups: [TeamGroup]
    var feed: [FeedPost]
}

struct GroupDetail: Codable {
    struct Member: Codable, Identifiable, Hashable {
        let id: String
        let name: String
        let role: String
        var isOwner: Bool { role == "OWNER" }
    }
    struct Header: Codable {
        let id: String
        let name: String
        let role: String
        var isOwner: Bool { role == "OWNER" }
    }
    let group: Header
    let members: [Member]
}

/// Conta, formas de entrar e privacidade (montado de três rotas do servidor).
struct AccountInfo {
    struct Login { let apple: Bool; let google: Bool; let password: Bool }
    var user: AccountUser
    var login: Login
    var grants: [Grant]
    /// Declaração de idade (LGPD, art. 14).
    var ageConfirmed: Bool
    var policyVersion: String

    var consents: Consents { Consents(grants: grants) }
}

/// Um item de "Atividade da conta": logins, privacidade e acessos de outras pessoas aos seus dados.
struct ActivityItem: Codable, Identifiable, Hashable {
    var id: String { createdAt + action + (actorName ?? "") + (tenantName ?? "") }
    let createdAt: String
    /// Código da ação (ex.: "calendar.viewed"); a tela traduz.
    let action: String
    /// APP | WEB | ASSISTANT | SYSTEM
    let via: String?
    let detail: String?
    let actorName: String?
    let tenantName: String?
    /// Foi a própria pessoa.
    let `self`: Bool

    var date: Date? { ISO8601DateFormatter.parse(createdAt) }
}

extension ISO8601DateFormatter {
    static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// O servidor manda instantes com ou sem fração de segundo.
    static func parse(_ text: String) -> Date? {
        withFraction.date(from: text) ?? plain.date(from: text)
    }
}

/// Perfil de atleta: o que o Claude e os professores usam para montar os planos.
struct AthleteProfile: Codable, Equatable {
    var goal: String?
    var race: String?
    var raceDate: String?
    var raceDistanceKm: Double?
    var daysPerWeek: Double?
    var availability: String?
    var level: String?
    var weeklyKm: Double?
    var longRunKm: Double?
    var paces: String?
    /// Lesões e restrições (dado de saúde).
    var restrictions: String?
    var notes: String?
    /// Retrato calculado do app Saúde pelo app do atleta; só leitura para os outros.
    var fitnessSummary: String?
    /// Medidas do corpo (idade, altura, peso, composição) que o app do atleta manda quando ele escolhe incluir.
    var bodySummary: String?
}

struct ProfileResponse: Codable {
    let athlete: AccountUser
    let profile: AthleteProfile
    /// Campos de saúde ocultos: o atleta não autorizou o perfil de saúde para quem está vendo.
    let healthHidden: Bool?
}

/// Aviso de mudança feita por outra pessoa no seu calendário ou perfil (ou, para o professor, pelo aluno).
struct Notice: Codable, Identifiable, Hashable {
    struct From: Codable, Hashable {
        var name: String? = nil
        var organizationName: String? = nil
    }
    let id: String
    /// WORKOUT_ADDED, WORKOUT_CHANGED, ATHLETE_ADJUSTED_WORKOUT… (o texto já vem pronto no idioma do app).
    let kind: String
    let text: String
    let from: From?
}

/// Um treino registrado no app Saúde (resumo), enviado só com consentimento.
struct ActivityUpload: Encodable {
    let id: String
    let date: String
    /// RUN | STRENGTH | WALK
    let activity: String
    let km: Double?
    let durationS: Int?
    let paceS: Int?
    let avgHr: Int?
    /// Corrida na esteira (só vai quando é verdade).
    var indoor: Bool? = nil
    /// Segundos de cada km completo.
    var splits: [Int]? = nil
    /// Segundos em cada zona de FC, da Z1 à Z5.
    var zones: [Int]? = nil
    /// Pontuação de esforço do treino (1 a 10), quando o relógio registra.
    var effort: Double? = nil
}

/// Quais logins o servidor aceita.
struct ServerConfig: Codable {
    struct Provider: Codable {
        let enabled: Bool
        var clientId: String? = nil
    }
    let apple: Provider
    let google: Provider
}

struct LoginResponse: Codable {
    let token: String
    let refreshToken: String
    let user: AccountUser
    /// "ACCOUNT_LINKED" quando este login acabou de ser ligado a uma conta que já existia.
    var notice: String? = nil
}

struct Invite: Codable, Identifiable {
    var id: String { code }
    let code: String
    let url: String
    let text: String?
}

/// Prévia de um convite. A versão pública (sem login) não traz `from.id` nem `hasOtherCoaches`.
struct InvitePreview: Codable {
    struct From: Codable {
        var id: String? = nil
        var name: String? = nil
    }
    struct Organization: Codable, Hashable {
        let id: String
        let name: String
        var logo: String? = nil
    }
    /// ATHLETE | COACH | FRIEND | GROUP | ORGANIZATION
    let kind: String
    let from: From
    var organization: Organization? = nil
    var group: String? = nil
    var brand: BrandInfo? = nil
    var expiresAt: String? = nil
    /// A pessoa já tem outro treinador (só um sim ou não, sem nomes).
    var hasOtherCoaches: Bool? = nil
    var text: String? = nil
}

struct Student: Codable, Identifiable, Hashable {
    struct LastDone: Codable, Hashable {
        var date: String? = nil
        let name: String
    }
    let id: String
    let name: String
    let next7Days: Int
    let lastDone: LastDone?
}

/// Organização (assessoria, academia) da qual a pessoa é atleta.
struct OrganizationRef: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    var logo: String? = nil
    /// Falso = a pessoa é aluna lá, mas ainda não aderiu ao treino pelo app.
    let joined: Bool
    var since: String? = nil
}

/// Visão geral de um aluno para o professor. Campos do app Saúde vêm nil sem consentimento.
struct StudentOverview: Codable, Identifiable, Hashable {
    struct Week: Codable, Hashable {
        let start: String
        let planned: Int
        let dueByToday: Int
        let done: Int?
        let notRecorded: Int?
        let plannedKm: Double
        let kmDone: Double?
    }
    /// Alerta em código (cada tela traduz): NO_WORKOUTS_THIS_WEEK, NO_PLAN_NEXT_WEEK, NOT_RECORDED (n), VOLUME_JUMP (pct).
    struct Attention: Codable, Hashable {
        let code: String
        let n: Int?
        let pct: Int?
    }
    let id: String
    let name: String
    let healthShared: Bool
    let week: Week
    let nextWeek: Int
    let attention: [Attention]
}

struct StudentsOverview: Codable {
    let weekStart: String
    let athletes: [StudentOverview]
}

struct People: Codable {
    var coaches: [AccountUser]
    var athletes: [Student]
    var friends: [AccountUser]
    var organizations: [OrganizationRef]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        coaches = try c.decodeIfPresent([AccountUser].self, forKey: .coaches) ?? []
        athletes = try c.decodeIfPresent([Student].self, forKey: .athletes) ?? []
        friends = try c.decodeIfPresent([AccountUser].self, forKey: .friends) ?? []
        organizations = try c.decodeIfPresent([OrganizationRef].self, forKey: .organizations) ?? []
    }
}

/// O que o app Saúde registrou para um treino (dado de saúde).
struct Completion: Codable, Hashable {
    var km: Double?
    var durationS: Int?
    var paceS: Int?
    var avgHr: Int?
    /// Id da atividade do app Saúde que cumpriu o treino. Uma atividade cumpre um treino só.
    var activityId: String?

    var text: String {
        [km.map { Fmt.km($0 * 1000) },
         durationS.map { Fmt.duration(TimeInterval($0)) },
         paceS.map { Fmt.paceUnit(text: Fmt.pace(Double($0))) },
         avgHr.map { String(localized: "FC \($0)") }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

/// Quem prescreveu um treino.
struct WorkoutAuthor: Codable, Hashable {
    /// ATHLETE (a própria pessoa) | COACH (professor pessoal) | ORGANIZATION | ASSISTANT (o Claude da pessoa)
    var type: String
    var userId: String? = nil
    var name: String? = nil
    var organizationId: String? = nil
    var organizationName: String? = nil

    var isCoach: Bool { type == "COACH" || type == "ORGANIZATION" }

    /// Texto para a tela: "Você", "Claude", "Ana" ou "Ana · Assessoria X".
    var label: String {
        switch type {
        case "ATHLETE": return String(localized: "Você")
        case "ASSISTANT": return "Claude"
        default:
            let parts = [name, organizationName].compactMap { $0 }.filter { !$0.isEmpty }
            return parts.isEmpty ? String(localized: "Seu treinador") : parts.joined(separator: " · ")
        }
    }
}

/// O atleta ajustou um treino prescrito: o motivo e o treino como o treinador tinha passado.
struct WorkoutAdjustment: Codable, Hashable {
    let reason: String
    let at: String
    var original: WireWorkout? = nil

    static func == (a: WorkoutAdjustment, b: WorkoutAdjustment) -> Bool { a.reason == b.reason && a.at == b.at }
    func hash(into hasher: inout Hasher) {
        hasher.combine(reason)
        hasher.combine(at)
    }
}

struct RemoteWorkout: Codable, Identifiable {
    let id: String
    let workout: WireWorkout
    let updatedAt: Double
    let deleted: Bool
    /// DONE, NOT_RECORDED, ON_WATCH, SENDING, SCHEDULED, NOT_SYNCED, NO_DATE
    let status: String?
    let completion: Completion?
    var author: WorkoutAuthor? = nil
    /// Quem está vendo é o dono do treino e o altera livremente.
    var editable: Bool? = nil
    /// Quem está vendo é o atleta e o treino é de um treinador: pode ajustar dizendo o motivo.
    var adjustable: Bool? = nil
    var adjustment: WorkoutAdjustment? = nil
    /// Presente enquanto `status` for SKIPPED: o atleta pulou o treino, e por quê.
    var skip: RemoteSkip? = nil
}

struct RemoteSkip: Codable, Hashable {
    let reasonCode: String
    var note: String? = nil

    /// "Dor ou lesão · “Panturrilha dolorida”"
    var text: String {
        let reason = SkipReason(wire: reasonCode).label
        guard let note, !note.isEmpty else { return reason }
        return "\(reason) · “\(note)”"
    }
}

struct UserCalendar: Codable {
    let athlete: AccountUser
    let workouts: [RemoteWorkout]
    let healthShared: Bool?
}

struct SyncRequest: Encodable {
    struct Change: Encodable {
        let id: String
        let workout: WireWorkout
        /// Obrigatório quando a mudança é num treino prescrito por um treinador.
        var adjustmentReason: String? = nil
    }
    struct Skip: Encodable {
        let reasonCode: String
        let note: String?
    }
    struct Status: Encodable {
        let id: String
        let status: String
        let completion: Completion?
        /// Vai junto com SKIPPED.
        var skip: Skip? = nil
    }
    let since: Double
    let changes: [Change]
    let deleted: [String]
    let statuses: [Status]
    /// Histórico do app Saúde. Nil = não mexe no que está no servidor.
    let activities: [ActivityUpload]?
    /// Resumo por dia (sono e sinais de recuperação). Nil = não mexe no que está no servidor.
    var days: [DayUpload]? = nil
}

struct SyncResponse: Decodable {
    struct Rejected: Decodable {
        let id: String?
        let code: String
        var message: String? = nil
    }
    let cursor: Double
    var hasMore: Bool? = nil
    let workouts: [RemoteWorkout]
    let rejected: [Rejected]
}

/// Envio que chegou pelo Claude ou por outra pessoa e ainda não foi importado.
struct InboxItem: Codable, Identifiable {
    let id: String
    let title: String?
    var from: String? = nil
    var fromAssistant: Bool? = nil
    let workouts: [WireWorkout]
}

/// Conexão do Claude (ou de outro assistente) com a conta.
struct Connector: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    var since: String? = nil
    var lastUsed: String? = nil
}

private struct Envelope<T: Decodable>: Decodable {
    let data: T?
}

private struct ErrorEnvelope: Decodable {
    var message: String? = nil
    var code: String? = nil
}

private struct LinkEnvelope: Decodable { let data: LinkRequired? }
private struct OK: Decodable {}
private struct InboxResponse: Codable { let items: [InboxItem] }
private struct ShareRequest: Codable { let title: String; let workouts: [WireWorkout] }
private struct ShareResponse: Codable { let id: String; let url: String }
private struct SharedPlan: Codable { let title: String?; let workouts: [WireWorkout] }
private struct IDsRequest: Codable { let ids: [String] }
private struct SendRequest: Codable { let to: String; let title: String; let workouts: [WireWorkout] }
private struct WorkoutPut: Codable { let workout: WireWorkout; var adjustmentReason: String? = nil }
private struct NoticesResponse: Codable { let notices: [Notice] }
private struct ProfilePut: Codable { let profile: AthleteProfile }
private struct Empty: Codable {}

// MARK: - Cliente

enum ServerClient {
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        try JSONEncoder().encode(value)
    }

    private static func request(_ path: String, method: String = "GET", body: Data? = nil,
                                token: String? = nil, authorized: Bool = true) throws -> URLRequest {
        guard let url = URL(string: ServerSettings.baseURL.absoluteString + "/api" + path) else {
            throw ServerError.server(0, String(localized: "Endereço inválido."))
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        // O servidor responde erros e avisos no idioma do app e registra que o acesso veio do app.
        req.setValue(Bundle.main.preferredLocalizations.first ?? "pt-BR", forHTTPHeaderField: "Accept-Language")
        req.setValue("APP", forHTTPHeaderField: "X-Client")
        if authorized {
            guard let token = token ?? ServerSettings.token ?? (ServerSettings.isSignedIn ? "" : nil) else {
                throw ServerError.notSignedIn
            }
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private static func failure(_ code: Int, _ data: Data) -> ServerError {
        let body = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
        let message = body?.message
            ?? String(data: data, encoding: .utf8).map { String($0.prefix(200)) }
            ?? String(localized: "Erro \(code)")
        if body?.code == "LINK_REQUIRED", let link = try? JSONDecoder().decode(LinkEnvelope.self, from: data).data {
            return .linkRequired(link)
        }
        if code == 401 { return .unauthorized(message) }
        return .server(code, message, code: body?.code ?? "")
    }

    /// Renovação em andamento: várias chamadas que recebem 401 ao mesmo tempo esperam a mesma troca de tokens
    /// (o token de renovação vale uma vez só).
    private static var renewal: Task<Bool, Never>?

    private static func renew() async -> Bool {
        if let renewal { return await renewal.value }
        let task = Task<Bool, Never> {
            struct Body: Encodable { let refreshToken: String }
            guard let refresh = Keychain.get(ServerSettings.refreshKey),
                  let req = try? request("/auth/refresh", method: "POST", body: try? encode(Body(refreshToken: refresh)),
                                         authorized: false),
                  let (data, response) = try? await URLSession.shared.data(for: req) else { return false }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status),
                  let login = try? JSONDecoder().decode(Envelope<LoginResponse>.self, from: data).data else {
                // Recusado pelo servidor: a sessão acabou. Falha de rede não apaga nada.
                if status == 401 || status == 403 { ServerSettings.clearSession() }
                return false
            }
            ServerSettings.store(access: login.token, refresh: login.refreshToken)
            return true
        }
        renewal = task
        let ok = await task.value
        renewal = nil
        return ok
    }

    /// Manda o pedido. Com a sessão vencida (401), renova o par de tokens uma vez e repete.
    @discardableResult
    private static func send(_ req: URLRequest, retry: Bool = true) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let usesSession = req.value(forHTTPHeaderField: "Authorization") != nil
            if code == 401, retry, usesSession, ServerSettings.isSignedIn {
                if await renew(), let token = ServerSettings.token {
                    var again = req
                    again.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    return try await send(again, retry: false)
                }
                // A renovação falhou sem o servidor recusar (sem rede, por exemplo): a sessão continua guardada e
                // a próxima chamada tenta de novo. Só um "não" do servidor desconecta a pessoa.
                if ServerSettings.isSignedIn {
                    throw ServerError.server(0, String(localized: "Não consegui falar com o servidor. Tente de novo."))
                }
            }
            throw failure(code, data)
        }
        return data
    }

    /// Lê o `data` do envelope `{"success": true, "data": …}`.
    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        guard let value = try JSONDecoder().decode(Envelope<T>.self, from: data).data else {
            throw ServerError.server(200, String(localized: "Resposta inesperada do servidor."))
        }
        return value
    }

    private static func get<T: Decodable>(_ type: T.Type, _ path: String, authorized: Bool = true) async throws -> T {
        try decode(type, try await send(try request(path, authorized: authorized)))
    }

    private static func post<T: Decodable, B: Encodable>(_ type: T.Type, _ path: String, _ body: B,
                                                          method: String = "POST", authorized: Bool = true) async throws -> T {
        try decode(type, try await send(try request(path, method: method, body: try encode(body), authorized: authorized)))
    }

    private static func call<B: Encodable>(_ path: String, method: String = "POST", _ body: B) async throws {
        try await send(try request(path, method: method, body: try encode(body)))
    }

    private static func call(_ path: String, method: String) async throws {
        try await send(try request(path, method: method))
    }

    /// Caminho das rotas de calendário e perfil: o próprio atleta ou um aluno.
    private static func scope(_ userID: String) -> String {
        userID == "eu" || userID == ServerSettings.currentUserID ? "/me/training" : "/me/athletes/\(userID)"
    }

    // Conta

    static func config() async throws -> ServerConfig {
        try await get(ServerConfig.self, "/auth/providers", authorized: false)
    }

    /// Login com a Apple. `nonce` é o valor que o app gerou para este pedido (a Apple recebeu o SHA-256 dele).
    static func loginApple(identityToken: String, authorizationCode: String, nonce: String, name: String?) async throws -> LoginResponse {
        struct Body: Encodable {
            let identityToken: String, authorizationCode: String, nonce: String
            let name: String?
            let client: String
        }
        return try await post(LoginResponse.self, "/auth/apple",
                              Body(identityToken: identityToken, authorizationCode: authorizationCode, nonce: nonce,
                                   name: name, client: "APP"), authorized: false)
    }

    static func loginGoogle(idToken: String, nonce: String) async throws -> LoginResponse {
        struct Body: Encodable { let idToken: String, nonce: String, client: String }
        return try await post(LoginResponse.self, "/auth/google", Body(idToken: idToken, nonce: nonce, client: "APP"),
                              authorized: false)
    }

    static func login(email: String, password: String) async throws -> LoginResponse {
        struct Body: Encodable { let email: String, password: String, client: String }
        return try await post(LoginResponse.self, "/auth/login", Body(email: email, password: password, client: "APP"),
                              authorized: false)
    }

    /// Conta nova com e-mail e senha.
    static func signUp(name: String, email: String, password: String) async throws {
        struct Body: Encodable { let name: String, email: String, password: String }
        try await send(try request("/auth/public-signup", method: "POST",
                                   body: try encode(Body(name: name, email: email, password: password)), authorized: false))
    }

    /// Pede o código por e-mail para ligar o login social a uma conta que já existe.
    static func sendLinkCode(_ linkToken: String) async throws {
        struct Body: Encodable { let linkToken: String }
        try await send(try request("/auth/link/code", method: "POST", body: try encode(Body(linkToken: linkToken)),
                                   authorized: false))
    }

    /// Prova que a conta é da pessoa (senha ou código) e conclui o login.
    static func confirmLink(_ linkToken: String, password: String?, code: String?) async throws -> LoginResponse {
        struct Body: Encodable { let linkToken: String; let password: String?; let code: String? }
        return try await post(LoginResponse.self, "/auth/link/confirm",
                              Body(linkToken: linkToken, password: password, code: code), authorized: false)
    }

    static func me() async throws -> AccountInfo {
        struct Me: Decodable { let user: AccountUser }
        struct Identities: Decodable {
            struct Item: Decodable { let provider: String }
            let identities: [Item]
            let hasPassword: Bool
        }
        let m = try await get(Me.self, "/auth/me")
        let g = try await get(GrantsInfo.self, "/privacy/grants")
        let i = try await get(Identities.self, "/auth/identities")
        let providers = Set(i.identities.map { $0.provider.uppercased() })
        return AccountInfo(user: m.user,
                           login: .init(apple: providers.contains("APPLE"), google: providers.contains("GOOGLE"),
                                        password: i.hasPassword),
                           grants: g.grants, ageConfirmed: g.ageConfirmedAt != nil, policyVersion: g.policyVersion)
    }

    static func logout() async {
        _ = try? await send(try request("/auth/logout", method: "POST"), retry: false)
    }

    static func deleteAccount() async throws {
        struct Body: Encodable { let confirmation = "DELETE" }
        try await call("/auth/me", method: "DELETE", Body())
    }

    /// Liga ou desliga concessões. Devolve como ficou a conta.
    static func setGrants(_ grants: [Grant]) async throws -> GrantsInfo {
        struct Body: Encodable { let grants: [Grant] }
        return try await post(GrantsInfo.self, "/privacy/grants", Body(grants: grants), method: "PUT")
    }

    /// Declaração de idade: "tenho 18 anos ou mais, ou meu responsável autoriza".
    static func confirmAge() async throws -> GrantsInfo {
        struct Body: Encodable { let confirmed = true }
        return try await post(GrantsInfo.self, "/privacy/age-confirmation", Body())
    }

    /// Todos os dados da conta guardados no servidor, em JSON (LGPD: acesso e portabilidade).
    static func exportData() async throws -> Data {
        let raw = try await send(try request("/privacy/export"))
        // O arquivo que a pessoa guarda traz só os dados dela, sem o envelope da resposta.
        guard let object = try? JSONSerialization.jsonObject(with: raw) as? [String: Any], let data = object["data"],
              JSONSerialization.isValidJSONObject(data),
              let pretty = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]) else { return raw }
        return pretty
    }

    /// Logins, mudanças de privacidade e acessos de professores, organizações e do Claude aos seus dados.
    static func activity() async throws -> [ActivityItem] {
        try await get([ActivityItem].self, "/privacy/activity")
    }

    /// Perfil de atleta: "eu" ou o id de um aluno.
    static func profile(of userID: String) async throws -> ProfileResponse {
        try await get(ProfileResponse.self, scope(userID) + "/profile")
    }

    static func saveProfile(_ profile: AthleteProfile, for userID: String) async throws {
        try await call(scope(userID) + "/profile", method: "PUT", ProfilePut(profile: profile))
    }

    static func notices() async throws -> [Notice] {
        try await get(NoticesResponse.self, "/me/notices").notices
    }

    static func markNoticesRead(_ ids: [String]) async throws {
        try await call("/me/notices/read", IDsRequest(ids: ids))
    }

    // Conector do Claude

    static func connectors() async throws -> [Connector] {
        struct Response: Decodable { let connectors: [Connector] }
        return try await get(Response.self, "/me/connectors").connectors
    }

    static func revokeConnector(_ id: String) async throws {
        try await call("/me/connectors/\(id)", method: "DELETE")
    }

    // Pessoas

    /// Visão geral dos alunos (professor).
    static func studentsOverview() async throws -> StudentsOverview {
        try await get(StudentsOverview.self, "/me/athletes/overview")
    }

    static func people() async throws -> People {
        try await get(People.self, "/me/people")
    }

    /// `kind`: ATHLETE, COACH ou FRIEND.
    static func createInvite(kind: String) async throws -> Invite {
        struct Body: Encodable { let kind: String }
        return try await post(Invite.self, "/me/invites", Body(kind: kind))
    }

    private static func clean(_ code: String) -> String {
        code.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    static func previewInvite(_ code: String) async throws -> InvitePreview {
        try await get(InvitePreview.self, "/me/invites/\(clean(code))")
    }

    static func publicInvite(_ code: String) async throws -> InvitePreview {
        try await get(InvitePreview.self, "/public/training/invites/\(clean(code))", authorized: false)
    }

    static func publicInviteLogo(_ code: String) async throws -> Data {
        try await send(try request("/public/training/invites/\(clean(code))/logo", authorized: false))
    }

    /// Aceita um convite. `grants` são as chaves da tela de convite de organização (desligadas por padrão).
    static func acceptInvite(_ code: String, grants: [Grant] = []) async throws {
        struct Choice: Encodable { let category: String; let granted: Bool }
        struct Body: Encodable { let grants: [Choice] }
        try await call("/me/invites/\(clean(code))/accept",
                       Body(grants: grants.map { Choice(category: $0.category, granted: $0.granted) }))
    }

    /// `kind`: "coach", "athlete" ou "friend".
    static func removeConnection(_ userID: String, kind: String) async throws {
        let path: String
        switch kind {
        case "coach": path = "/me/coaches/\(userID)"
        case "athlete": path = "/me/athletes/\(userID)"
        default: path = "/me/friends/\(userID)"
        }
        try await call(path, method: "DELETE")
    }

    /// Adere ao treino pelo app numa organização onde a pessoa já é aluna.
    static func joinOrganization(_ tenantID: String) async throws {
        try await call("/me/organizations/\(tenantID)/join", method: "POST")
    }

    /// Sai da organização: as concessões dela são apagadas na hora; os treinos que ela prescreveu ficam.
    static func leaveOrganization(_ tenantID: String) async throws {
        try await call("/me/organizations/\(tenantID)", method: "DELETE")
    }

    // Equipe

    static func team() async throws -> TeamInfo {
        try await get(TeamInfo.self, "/me/team")
    }

    static func createGroup(_ name: String) async throws -> TeamGroup {
        struct Body: Encodable { let name: String }
        struct Response: Decodable { let group: TeamGroup }
        return try await post(Response.self, "/me/groups", Body(name: name)).group
    }

    static func group(_ id: String) async throws -> GroupDetail {
        try await get(GroupDetail.self, "/me/groups/\(id)")
    }

    static func groupInvite(_ id: String) async throws -> Invite {
        try decode(Invite.self, try await send(try request("/me/groups/\(id)/invites", method: "POST")))
    }

    static func leaveGroup(_ id: String) async throws {
        try await call("/me/groups/\(id)/membership", method: "DELETE")
    }

    /// Publica no mural: "TRAINED" (só o nome do treino) ou "SHARED" (com os números que a pessoa escolheu).
    static func postToFeed(kind: String, ref: String, title: String, detail: String?) async throws {
        struct Body: Encodable { let kind: String; let ref: String; let title: String; let detail: String? }
        try await call("/me/feed", Body(kind: kind, ref: ref, title: title, detail: detail))
    }

    static func deletePost(_ id: String) async throws {
        try await call("/me/feed/\(id)", method: "DELETE")
    }

    static func applaud(_ id: String) async throws -> Bool {
        struct Response: Decodable { let applauded: Bool }
        return try decode(Response.self, try await send(try request("/me/feed/\(id)/applause", method: "POST"))).applauded
    }

    /// Recado do professor para um aluno (vira um aviso no app do aluno).
    static func sendNote(_ text: String, to studentID: String) async throws {
        struct Body: Encodable { let text: String }
        try await call("/me/athletes/\(studentID)/notes", Body(text: text))
    }

    static func send(_ workouts: [WireWorkout], title: String, to userID: String) async throws {
        try await call("/me/inbox/send", SendRequest(to: userID, title: title, workouts: workouts))
    }

    // Calendário

    static func sync(_ body: SyncRequest) async throws -> SyncResponse {
        try await post(SyncResponse.self, "/me/training/sync", body)
    }

    /// O que o servidor já tem de detalhe dos treinos feitos: id da atividade → de que foi calculado.
    static func detailIndex() async throws -> [String: String] {
        struct Entry: Decodable { let id: String; let signature: String }
        struct Index: Decodable { let details: [Entry] }
        let index = try await get(Index.self, "/me/training/activities/details")
        return Dictionary(index.details.map { ($0.id.uppercased(), $0.signature) }, uniquingKeysWith: { first, _ in first })
    }

    /// Envia o detalhe de um treino feito (etapas, parciais, sinais e série reduzida).
    static func putDetail(_ detail: ActivityDetailWire, activityID: String) async throws {
        try await call("/me/training/activities/\(activityID)/detail", method: "PUT", detail)
    }

    static func calendar(of userID: String, from: String, to: String) async throws -> UserCalendar {
        try await get(UserCalendar.self, scope(userID) + "/workouts?from=\(from)&to=\(to)")
    }

    /// Grava um treino. `reason` é o motivo, obrigatório quando o atleta altera um treino prescrito.
    static func putWorkout(_ spec: WorkoutSpec, for userID: String, reason: String? = nil) async throws {
        try await call(scope(userID) + "/workouts/\(spec.id.uuidString.lowercased())", method: "PUT",
                       WorkoutPut(workout: WireWorkout(spec: spec), adjustmentReason: reason))
    }

    static func deleteWorkout(_ id: String, for userID: String) async throws {
        try await call(scope(userID) + "/workouts/\(id.lowercased())", method: "DELETE")
    }

    // Caixa de entrada (Claude e outras pessoas)

    static func fetchInbox() async throws -> [InboxItem] {
        try await get(InboxResponse.self, "/me/inbox").items
    }

    static func acknowledge(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        try await call("/me/inbox/ack", IDsRequest(ids: ids))
    }

    // Links

    /// Cria um link público para os treinos e devolve o endereço.
    static func share(_ workouts: [WireWorkout], title: String) async throws -> URL {
        let response = try await post(ShareResponse.self, "/me/shares", ShareRequest(title: title, workouts: workouts))
        guard let url = URL(string: response.url) else { throw ServerError.server(200, response.url) }
        return url
    }

    /// Baixa treinos de um link compartilhado (não precisa de conta). Aceita o endereço da página (`…/t/<id>`)
    /// ou o da API.
    static func fetchShared(from url: URL) async throws -> (title: String?, workouts: [WireWorkout]) {
        var id = url.lastPathComponent
        if id.hasSuffix(".json") { id = String(id.dropLast(5)) }
        let plan = try await get(SharedPlan.self, "/public/training/shares/\(id)", authorized: false)
        return (plan.title, plan.workouts)
    }
}

// MARK: - Marca da assessoria

extension ServerClient {
    private struct BrandBody: Encodable {
        let name: String
        let color: String
        let logoBase64: String?
        let removeLogo: Bool
    }

    private struct BrandResponse: Decodable {
        let brand: BrandInfo?
    }

    static func myBrand() async throws -> BrandInfo? {
        try decodeBrand(try await send(try request("/me/brand")))
    }

    /// `color` vazio apaga a cor da assessoria.
    static func saveBrand(name: String, logo: Data?, removeLogo: Bool, color: String) async throws -> BrandInfo? {
        let body = BrandBody(name: name, color: color, logoBase64: logo?.base64EncodedString(), removeLogo: removeLogo)
        return try decodeBrand(try await send(try request("/me/brand", method: "PUT", body: try encode(body))))
    }

    private static func decodeBrand(_ data: Data) throws -> BrandInfo? {
        try JSONDecoder().decode(Envelope<BrandResponse>.self, from: data).data?.brand
    }

    /// Logo de um professor (o próprio ou um professor de quem a pessoa é aluna).
    static func brandLogo(of userID: String) async throws -> Data {
        try await send(try request("/me/coaches/\(userID)/brand/logo"))
    }
}

// MARK: - Tênis

extension ServerClient {
    private struct ShoeBody: Encodable {
        let name: String
        let brand: String
        let startedOn: String
        let initialKm: Double
        let limitKm: Double?
        let usedKm: Double
        let isDefault: Bool
        let retired: Bool
    }
    private struct ShoeAssignmentsBody: Encodable {
        let set: [RemoteShoeAssignment]
        let remove: [String]
    }

    static func shoes() async throws -> RemoteShoes {
        try await get(RemoteShoes.self, "/me/training/shoes")
    }

    static func putShoe(_ shoe: Shoe, usedKm: Double) async throws {
        try await call("/me/training/shoes/\(shoe.id.uuidString.lowercased())", method: "PUT",
                       ShoeBody(name: shoe.name, brand: shoe.brand, startedOn: shoe.startedOn ?? "", initialKm: shoe.initialKm,
                                limitKm: shoe.limitKm, usedKm: usedKm, isDefault: shoe.isDefault, retired: shoe.retired))
    }

    static func deleteShoe(_ id: UUID) async throws {
        try await call("/me/training/shoes/\(id.uuidString.lowercased())", method: "DELETE")
    }

    /// `set`: (id da atividade no app Saúde, par). Devolve como ficou na conta.
    static func assignShoes(set: [(String, UUID)], remove: [String]) async throws -> RemoteShoes {
        let body = ShoeAssignmentsBody(set: set.map { RemoteShoeAssignment(activityId: $0.0, shoeId: $0.1.uuidString.lowercased()) },
                                       remove: remove)
        return try decode(RemoteShoes.self, try await send(try request("/me/training/shoes/assignments", method: "PUT", body: try encode(body))))
    }
}

// MARK: - Perfil automático

extension ServerClient {
    private static func patchOwn(_ fields: [String: Any]) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["profile": fields])
        try await send(try request("/me/training/profile", method: "PATCH", body: body))
    }

    /// Grava (ou, com nil, apaga) só as medidas do corpo do próprio perfil.
    static func patchOwnBody(_ text: String?) async throws {
        try await patchOwn(["bodySummary": text.map { $0 as Any } ?? NSNull()])
    }

    /// Atualiza só o momento atual do próprio perfil (calculado do app Saúde), sem tocar no resto.
    static func patchOwnProfile(summary: String, weeklyKm: Double, longestKm: Double) async throws {
        try await patchOwn(["fitnessSummary": summary, "weeklyKm": weeklyKm, "longRunKm": longestKm])
    }
}
