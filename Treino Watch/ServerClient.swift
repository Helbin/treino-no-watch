import Foundation
import Security

/// Endereço do servidor e sessão da conta.
enum ServerSettings {
    /// Endereço alternativo (Você → Ajustes → Avançado). Vazio = servidor padrão.
    static let urlKey = "servidorURLv2"
    static let defaultURL = URL(string: "https://treino-no-watch.helbert-kreitlow.workers.dev")!
    static let sessionKey = "sessao"
    /// "Sign in with Apple" exige time pago (o do Fábio) e o bundle id aceito pelo servidor. O botão aparece quando o
    /// servidor lista este bundle em `/api/config` (apple_bundles); assim um servidor antigo nunca mostra um login que
    /// falharia. Com o Personal Team (sem a capability), deixe `appleSignInAllowed = false`.
    static let appleSignInAllowed = true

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

    static var token: String? { Keychain.get(sessionKey) }
    static var isSignedIn: Bool { token != nil }

    // Consentimento para dados do app Saúde (espelho local do que está na conta).
    static let shareCoachesKey = "compartilharSaudeProfessores"
    static let shareClaudeKey = "compartilharSaudeClaude"
    static let consentChosenKey = "consentimentoSaudeEscolhido"
    /// Só manda ao servidor o que vem do app Saúde se o atleta autorizou ao menos um destino.
    static var healthSharingAllowed: Bool {
        UserDefaults.standard.bool(forKey: shareCoachesKey) || UserDefaults.standard.bool(forKey: shareClaudeKey)
    }
}

/// Guarda a sessão no Keychain (não vai para backups nem para outros apps).
enum Keychain {
    private static let service = "com.helbertkreitlow.treinonowatch"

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
}

enum ServerError: LocalizedError {
    case notSignedIn
    case unauthorized(String)
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return String(localized: "Entre na sua conta em Você → Ajustes.")
        case .unauthorized(let message): return message
        case .server(_, let message): return message
        }
    }
}

// MARK: - Tipos da API

/// Marca da assessoria de um professor: nome e se tem logo (a imagem vem por `ServerClient.brandLogo`).
struct BrandInfo: Codable, Hashable {
    let nome: String?
    let temLogo: Bool
    /// Cor da assessoria (#RRGGBB), quando o professor escolheu uma.
    var cor: String? = nil
    enum CodingKeys: String, CodingKey {
        case nome, cor
        case temLogo = "tem_logo"
    }
}

struct AccountUser: Codable, Identifiable, Hashable {
    let id: String
    let nome: String
    let email: String?
    /// Só vem para professores, na lista de pessoas.
    var marca: BrandInfo? = nil
}

struct Consents: Codable, Equatable {
    var professores: Bool
    var claude: Bool
    /// "Aparecer no mural" da aba Equipe (consentimento próprio, desde 15/11).
    var mural: Bool = false
}

extension Consents {
    // Servidor antigo não manda `mural`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        professores = try c.decode(Bool.self, forKey: .professores)
        claude = try c.decode(Bool.self, forKey: .claude)
        mural = try c.decodeIfPresent(Bool.self, forKey: .mural) ?? false
    }
}

// MARK: - Equipe (grupos e mural)

struct TeamGroup: Codable, Identifiable, Hashable {
    let id: String
    let nome: String
    let papel: String
    let membros: Int
}

struct FeedPost: Codable, Identifiable, Hashable {
    struct Author: Codable, Hashable { let id: String; let nome: String }
    let id: String
    let autor: Author
    let tipo: String
    let titulo: String
    let detalhe: String?
    let criadoEm: Double
    var aplausos: Int
    var aplaudi: Bool
    let meu: Bool
    enum CodingKeys: String, CodingKey { case id, autor, tipo, titulo, detalhe, aplausos, aplaudi, meu, criadoEm = "criado_em" }
}

struct TeamInfo: Codable {
    let muralLigado: Bool
    let grupos: [TeamGroup]
    var mural: [FeedPost]
    enum CodingKeys: String, CodingKey { case grupos, mural, muralLigado = "mural_ligado" }
}

struct GroupDetail: Codable {
    struct Member: Codable, Identifiable, Hashable { let id: String; let nome: String; let papel: String }
    let grupo: TeamGroupHeader
    let membros: [Member]
    struct TeamGroupHeader: Codable { let id: String; let nome: String; let papel: String }
}

struct AccountInfo: Codable {
    struct Login: Codable { let apple: Bool; let google: Bool }
    let usuario: AccountUser
    let mcpURL: String
    let mcpURLPessoal: String?
    let login: Login
    let consentimentos: Consents?
    /// Declaração de idade (LGPD, art. 14). `nil` = servidor antigo, que não pergunta.
    let maioridadeConfirmada: Bool?

    enum CodingKeys: String, CodingKey {
        case usuario, login, consentimentos
        case mcpURL = "mcp_url"
        case mcpURLPessoal = "mcp_url_pessoal"
        case maioridadeConfirmada = "maioridade_confirmada"
    }
}

/// Um item de "Atividade da conta": logins, privacidade e acessos de outras pessoas aos seus dados.
struct ActivityItem: Codable, Identifiable, Hashable {
    var id: String { quando + acao + quem }
    let quando: String
    let quem: String
    let acao: String
    let via: String?
    let detalhe: String?

    var date: Date? { ISO8601DateFormatter.withFraction.date(from: quando) }
}

extension ISO8601DateFormatter {
    static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

/// Perfil de atleta: o que o Claude e os professores usam para montar os planos.
struct AthleteProfile: Codable, Equatable {
    var objetivo: String?
    var prova: String?
    var dataProva: String?
    var distanciaProvaKm: Double?
    var diasPorSemana: Double?
    var diasEHorarios: String?
    var nivel: String?
    var volumeAtualKmSemana: Double?
    var longaoAtualKm: Double?
    var ritmos: String?
    var restricoes: String?
    var observacoes: String?
    /// Retrato calculado do app Saúde pelo app do atleta; só leitura para os outros.
    var momentoSaude: String?
    /// Medidas do corpo (idade, altura, peso, composição) que o app do atleta manda quando ele escolhe incluir.
    var corpoSaude: String?

    enum CodingKeys: String, CodingKey {
        case objetivo, prova, nivel, ritmos, restricoes, observacoes
        case momentoSaude = "momento_saude"
        case corpoSaude = "corpo_saude"
        case dataProva = "data_prova"
        case distanciaProvaKm = "distancia_prova_km"
        case diasPorSemana = "dias_por_semana"
        case diasEHorarios = "dias_e_horarios"
        case volumeAtualKmSemana = "volume_atual_km_semana"
        case longaoAtualKm = "longao_atual_km"
    }
}

struct ProfileResponse: Codable {
    let usuario: AccountUser
    let perfil: AthleteProfile
    /// Lesões e restrições ocultas: o aluno não autorizou dados de saúde para professores.
    let restricoesOcultas: Bool?

    enum CodingKeys: String, CodingKey {
        case usuario, perfil
        case restricoesOcultas = "restricoes_ocultas"
    }
}

/// Aviso de mudança feita por outra pessoa (professor) no seu calendário ou perfil.
struct Notice: Codable, Identifiable, Hashable {
    let id: String
    let texto: String
    let de: String?
}

/// Um treino registrado no app Saúde (resumo), enviado só com consentimento.
struct HistoryItem: Encodable {
    let id: String
    let data: String
    let atividade: String
    let km: Double?
    let duracaoS: Int?
    let ritmoS: Int?
    let fc: Int?
    /// Corrida na esteira (só vai quando é verdade).
    var indoor: Bool? = nil
    /// Segundos de cada km completo.
    var parciais: [Int]? = nil
    /// Segundos em cada zona de FC, da Z1 à Z5.
    var zonas: [Int]? = nil

    enum CodingKeys: String, CodingKey {
        case id, data, atividade, km, fc, indoor, parciais, zonas
        case duracaoS = "duracao_s"
        case ritmoS = "ritmo_s"
    }
}

struct ServerConfig: Codable {
    let googleClientID: String?
    /// Bundle ids aceitos no login com a Apple (servidores antigos não mandam).
    let appleBundles: [String]?
    enum CodingKeys: String, CodingKey {
        case googleClientID = "google_client_id"
        case appleBundles = "apple_bundles"
    }
}

struct LoginResponse: Codable {
    let token: String
    let usuario: AccountUser
}

struct WebCode: Codable {
    let codigo: String
    let url: String
}

struct Invite: Codable, Identifiable {
    var id: String { codigo }
    let codigo: String
    let url: String
    let texto: String
}

/// Prévia pública do convite (sem login), com a marca da assessoria quando um professor convida um aluno.
struct PublicInvite: Codable {
    struct From: Codable { let nome: String? }
    struct Brand: Codable {
        let nome: String?
        let cor: String?
        let temLogo: Bool
        enum CodingKeys: String, CodingKey { case nome, cor, temLogo = "tem_logo" }
    }
    let tipo: String
    let de: From
    let expiraEm: Double?
    let marca: Brand?
    var grupo: String? = nil
    let texto: String
    enum CodingKeys: String, CodingKey { case tipo, de, marca, grupo, texto, expiraEm = "expira_em" }
}

struct InvitePreview: Codable {
    let tipo: String
    let de: AccountUser
    let texto: String
}

struct Student: Codable, Identifiable, Hashable {
    struct LastDone: Codable, Hashable {
        let data: String?
        let nome: String
    }
    let id: String
    let nome: String
    let email: String?
    let proximos7Dias: Int
    let ultimoFeito: LastDone?

    enum CodingKeys: String, CodingKey {
        case id, nome, email
        case proximos7Dias = "proximos_7_dias"
        case ultimoFeito = "ultimo_feito"
    }
}

/// Visão geral de um aluno para o professor (GET /api/alunos/resumo). Campos do app Saúde vêm nil sem consentimento.
struct StudentOverview: Codable, Identifiable, Hashable {
    struct Week: Codable, Hashable {
        let inicio: String
        let planejados: Int
        let ateHoje: Int
        let feitos: Int?
        let naoRegistrados: Int?
        let kmPlanejado: Double
        let kmFeito: Double?
        enum CodingKeys: String, CodingKey {
            case inicio, planejados, feitos
            case ateHoje = "ate_hoje"
            case naoRegistrados = "nao_registrados"
            case kmPlanejado = "km_planejado"
            case kmFeito = "km_feito"
        }
    }
    /// Alerta em código (cada tela traduz): sem_treinos_semana, sem_plano_proxima_semana, nao_registrados (n), salto_volume (pct).
    struct Attention: Codable, Hashable {
        let codigo: String
        let n: Int?
        let pct: Int?
    }
    let id: String
    let nome: String
    let saudeCompartilhada: Bool
    let semana: Week
    let proximaSemana: Int
    let atencao: [Attention]
    enum CodingKeys: String, CodingKey {
        case id, nome, semana, atencao
        case saudeCompartilhada = "saude_compartilhada"
        case proximaSemana = "proxima_semana"
    }
}

struct StudentsOverview: Codable {
    let semanaInicio: String
    let alunos: [StudentOverview]
    enum CodingKeys: String, CodingKey {
        case alunos
        case semanaInicio = "semana_inicio"
    }
}

struct People: Codable {
    var professores: [AccountUser]
    var alunos: [Student]
    var amigos: [AccountUser]
}

/// O que o app Saúde registrou para um treino (vai para o professor ver).
struct Realizado: Codable, Hashable {
    var km: Double?
    var duracao: String?
    var ritmo: String?
    var fc: Double?

    var text: String {
        [km.map { Fmt.km($0 * 1000) },
         duracao,
         ritmo.map { Fmt.paceUnit(text: $0) },
         fc.map { String(localized: "FC \(Int($0))") }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

struct RemoteWorkout: Codable, Identifiable {
    let id: String
    let treino: TreinoDTO
    let atualizadoEm: Double
    let atualizadoPor: String?
    let apagado: Bool
    let situacao: String?
    let realizado: Realizado?

    enum CodingKeys: String, CodingKey {
        case id, treino, apagado, situacao, realizado
        case atualizadoEm = "atualizado_em"
        case atualizadoPor = "atualizado_por"
    }
}

struct UserCalendar: Codable {
    let usuario: AccountUser
    let treinos: [RemoteWorkout]
    let saudeCompartilhada: Bool?

    enum CodingKeys: String, CodingKey {
        case usuario, treinos
        case saudeCompartilhada = "saude_compartilhada"
    }
}

struct SyncRequest: Encodable {
    struct Change: Encodable {
        let id: String
        let treino: TreinoDTO
    }
    struct Status: Encodable {
        let id: String
        let situacao: String
        let realizado: Realizado?
    }
    let desde: Double
    let alteracoes: [Change]
    let apagados: [String]
    let situacoes: [Status]
    /// Histórico do app Saúde. Nil = não mexe no que está no servidor.
    let historico: [HistoryItem]?
}

struct SyncResponse: Decodable {
    struct Rejected: Decodable {
        let id: String?
        let erro: String
    }
    let agora: Double
    let treinos: [RemoteWorkout]
    let rejeitados: [Rejected]
}

/// Envio que chegou pelo Claude ou por outra pessoa e ainda não foi importado.
struct InboxItem: Codable, Identifiable {
    let id: String
    let titulo: String?
    let de: String?
    let treinos: [TreinoDTO]
}

private struct InboxResponse: Codable { let envios: [InboxItem] }
private struct ShareRequest: Codable { let titulo: String; let treinos: [TreinoDTO] }
private struct ShareResponse: Codable { let id: String; let url: String }
private struct SharedPlan: Codable { let titulo: String?; let treinos: [TreinoDTO] }
private struct IDsRequest: Codable { let ids: [String] }
private struct AppleLoginRequest: Codable { let identityToken: String; let nome: String?; let cliente: String }
private struct CodeRequest: Codable { let codigo: String }
private struct InviteRequest: Codable { let tipo: String }
private struct SendRequest: Codable { let para: String; let titulo: String; let treinos: [TreinoDTO] }
private struct WorkoutPut: Codable { let treino: TreinoDTO }
private struct ErrorBody: Codable { let erro: String }
private struct ConsentsPatch: Codable { let consentimentos: Consents; let maioridade: Bool? }
private struct ConsentsResponse: Codable {
    let consentimentos: Consents
    let maioridadeConfirmada: Bool?
    enum CodingKeys: String, CodingKey {
        case consentimentos
        case maioridadeConfirmada = "maioridade_confirmada"
    }
}
private struct ActivityResponse: Codable { let atividade: [ActivityItem] }
private struct ProfilePut: Codable { let perfil: AthleteProfile }
private struct NoticesResponse: Codable { let avisos: [Notice] }
private struct NoticeIDs: Codable { let ids: [String] }
private struct Empty: Codable {}

// MARK: - Cliente

enum ServerClient {
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        try JSONEncoder().encode(value)
    }

    private static func request(_ path: String, method: String = "GET", body: Data? = nil,
                                token: String? = nil, authorized: Bool = true) throws -> URLRequest {
        guard let url = URL(string: ServerSettings.baseURL.absoluteString + path) else {
            throw ServerError.server(0, String(localized: "Endereço inválido."))
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 25
        // O servidor responde erros e avisos no idioma do app.
        req.setValue(Bundle.main.preferredLocalizations.first ?? "pt-BR", forHTTPHeaderField: "Accept-Language")
        if authorized {
            guard let token = token ?? ServerSettings.token else { throw ServerError.notSignedIn }
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    @discardableResult
    private static func send(_ req: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data).erro)
                ?? String(data: data, encoding: .utf8).map { String($0.prefix(200)) }
                ?? String(localized: "Erro \(code)")
            if code == 401 { throw ServerError.unauthorized(message) }
            throw ServerError.server(code, message)
        }
        return data
    }

    private static func get<T: Decodable>(_ type: T.Type, _ path: String, token: String? = nil) async throws -> T {
        try JSONDecoder().decode(type, from: try await send(try request(path, token: token)))
    }

    private static func post<T: Decodable, B: Encodable>(_ type: T.Type, _ path: String, _ body: B,
                                                          method: String = "POST", authorized: Bool = true) async throws -> T {
        let data = try await send(try request(path, method: method, body: try encode(body), authorized: authorized))
        return try JSONDecoder().decode(type, from: data)
    }

    // Conta

    static func config() async throws -> ServerConfig {
        try JSONDecoder().decode(ServerConfig.self, from: try await send(try request("/api/config", authorized: false)))
    }

    static func loginApple(identityToken: String, name: String?) async throws -> LoginResponse {
        try await post(LoginResponse.self, "/auth/apple",
                       AppleLoginRequest(identityToken: identityToken, nome: name, cliente: "app"), authorized: false)
    }

    static func me(token: String? = nil) async throws -> AccountInfo {
        try await get(AccountInfo.self, "/api/eu", token: token)
    }

    static func logout() async {
        _ = try? await send(try request("/auth/sair", method: "POST"))
    }

    static func deleteAccount() async throws {
        try await send(try request("/api/eu", method: "DELETE"))
    }

    /// Grava o compartilhamento de dados de saúde e, se `confirmAge`, a declaração de idade.
    static func updateConsents(_ consents: Consents, confirmAge: Bool = false) async throws -> (Consents, Bool?) {
        let r = try await post(ConsentsResponse.self, "/api/eu",
                               ConsentsPatch(consentimentos: consents, maioridade: confirmAge ? true : nil), method: "PATCH")
        return (r.consentimentos, r.maioridadeConfirmada)
    }

    /// Todos os dados da conta guardados no servidor, em JSON (LGPD: acesso e portabilidade).
    static func exportData() async throws -> Data {
        try await send(try request("/api/eu/exportar"))
    }

    /// Logins, mudanças de privacidade e acessos de professores e do Claude aos seus dados.
    static func activity() async throws -> [ActivityItem] {
        try await get(ActivityResponse.self, "/api/eu/atividade").atividade
    }

    /// Perfil de atleta: "eu" ou o id de um aluno.
    static func profile(of userID: String) async throws -> ProfileResponse {
        try await get(ProfileResponse.self, "/api/usuarios/\(userID)/perfil")
    }

    static func saveProfile(_ profile: AthleteProfile, for userID: String) async throws {
        try await send(try request("/api/usuarios/\(userID)/perfil", method: "PUT", body: try encode(ProfilePut(perfil: profile))))
    }

    static func notices() async throws -> [Notice] {
        try await get(NoticesResponse.self, "/api/avisos").avisos
    }

    static func markNoticesRead(_ ids: [String]) async throws {
        try await send(try request("/api/avisos/lidos", method: "POST", body: try encode(NoticeIDs(ids: ids))))
    }

    static func webCode() async throws -> WebCode {
        try await post(WebCode.self, "/api/codigo-web", Empty())
    }

    // Pessoas

    /// Visão geral dos alunos (professor). Servidores antigos não têm a rota: quem chama trata o erro.
    static func studentsOverview() async throws -> StudentsOverview {
        try await get(StudentsOverview.self, "/api/alunos/resumo")
    }

    static func people() async throws -> People {
        try await get(People.self, "/api/pessoas")
    }

    static func createInvite(kind: String) async throws -> Invite {
        try await post(Invite.self, "/api/convites", InviteRequest(tipo: kind))
    }

    static func previewInvite(_ code: String) async throws -> InvitePreview {
        let clean = code.uppercased().filter { $0.isLetter || $0.isNumber }
        return try await get(InvitePreview.self, "/api/convites/\(clean)")
    }

    static func publicInvite(_ code: String) async throws -> PublicInvite {
        let clean = code.uppercased().filter { $0.isLetter || $0.isNumber }
        return try JSONDecoder().decode(PublicInvite.self,
                                        from: try await send(try request("/api/convites/\(clean)/previa", authorized: false)))
    }

    static func publicInviteLogo(_ code: String) async throws -> Data {
        let clean = code.uppercased().filter { $0.isLetter || $0.isNumber }
        return try await send(try request("/api/convites/\(clean)/logo", authorized: false))
    }

    // Equipe

    static func team() async throws -> TeamInfo {
        try await get(TeamInfo.self, "/api/equipe")
    }

    static func createGroup(_ name: String) async throws -> TeamGroup {
        struct Body: Encodable { let nome: String }
        struct Response: Decodable { let grupo: TeamGroup }
        return try await post(Response.self, "/api/grupos", Body(nome: name)).grupo
    }

    static func group(_ id: String) async throws -> GroupDetail {
        try await get(GroupDetail.self, "/api/grupos/\(id)")
    }

    static func groupInvite(_ id: String) async throws -> Invite {
        try JSONDecoder().decode(Invite.self, from: try await send(try request("/api/grupos/\(id)/convite", method: "POST")))
    }

    static func leaveGroup(_ id: String) async throws {
        try await send(try request("/api/grupos/\(id)/membros/eu", method: "DELETE"))
    }

    /// Publica no mural: "treinou" (só o nome do treino) ou "compartilhado" (com os números que a pessoa escolheu).
    static func postToMural(kind: String, ref: String, title: String, detail: String?) async throws {
        struct Body: Encodable { let tipo: String; let ref: String; let titulo: String; let detalhe: String? }
        try await send(try request("/api/mural", method: "POST", body: try encode(Body(tipo: kind, ref: ref, titulo: title, detalhe: detail))))
    }

    static func deletePost(_ id: String) async throws {
        try await send(try request("/api/mural/\(id)", method: "DELETE"))
    }

    static func applaud(_ id: String) async throws -> Bool {
        struct Response: Decodable { let aplaudi: Bool }
        return try JSONDecoder().decode(Response.self, from: try await send(try request("/api/mural/\(id)/aplauso", method: "POST"))).aplaudi
    }

    /// Recado do professor para um aluno (vira um aviso no app do aluno).
    static func sendNote(_ text: String, to studentID: String) async throws {
        struct Body: Encodable { let para: String; let texto: String }
        try await send(try request("/api/avisos", method: "POST", body: try encode(Body(para: studentID, texto: text))))
    }

    static func acceptInvite(_ code: String) async throws {
        try await send(try request("/api/convites/aceitar", method: "POST", body: try encode(CodeRequest(codigo: code))))
    }

    static func removeConnection(_ userID: String, kind: String) async throws {
        try await send(try request("/api/pessoas/\(userID)?tipo=\(kind)", method: "DELETE"))
    }

    static func send(_ treinos: [TreinoDTO], title: String, to userID: String) async throws {
        try await send(try request("/api/enviar", method: "POST",
                                   body: try encode(SendRequest(para: userID, titulo: title, treinos: treinos))))
    }

    // Calendário

    static func sync(_ body: SyncRequest) async throws -> SyncResponse {
        try await post(SyncResponse.self, "/api/sync", body)
    }

    static func calendar(of userID: String, from: String, to: String) async throws -> UserCalendar {
        try await get(UserCalendar.self, "/api/usuarios/\(userID)/treinos?desde=\(from)&ate=\(to)")
    }

    static func putWorkout(_ spec: WorkoutSpec, for userID: String) async throws {
        try await send(try request("/api/usuarios/\(userID)/treinos/\(spec.id.uuidString)", method: "PUT",
                                   body: try encode(WorkoutPut(treino: TreinoDTO(spec: spec)))))
    }

    static func deleteWorkout(_ id: String, for userID: String) async throws {
        try await send(try request("/api/usuarios/\(userID)/treinos/\(id)", method: "DELETE"))
    }

    // Caixa de entrada (Claude e outras pessoas)

    static func fetchInbox() async throws -> [InboxItem] {
        try await get(InboxResponse.self, "/api/inbox").envios
    }

    static func acknowledge(ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        try await send(try request("/api/inbox/ack", method: "POST", body: try encode(IDsRequest(ids: ids))))
    }

    // Links

    /// Cria um link público para os treinos e devolve o endereço.
    static func share(_ treinos: [TreinoDTO], title: String) async throws -> URL {
        let response = try await post(ShareResponse.self, "/api/share", ShareRequest(titulo: title, treinos: treinos))
        guard let url = URL(string: response.url) else { throw ServerError.server(200, response.url) }
        return url
    }

    /// Baixa treinos de um link compartilhado (não precisa de conta).
    static func fetchShared(from url: URL) async throws -> (title: String?, treinos: [TreinoDTO]) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        let plan = try JSONDecoder().decode(SharedPlan.self, from: try await send(req))
        return (plan.titulo, plan.treinos)
    }
}

// MARK: - Marca da assessoria

extension ServerClient {
    private struct BrandBody: Encodable {
        let nome: String
        let logo_base64: String?
        let remover_logo: Bool
        let cor: String
    }

    private struct BrandResponse: Decodable {
        let marca: BrandInfo?
    }

    static func myBrand() async throws -> BrandInfo? {
        try await get(BrandResponse.self, "/api/marca").marca
    }

    /// `color` vazio apaga a cor da assessoria.
    static func saveBrand(name: String, logo: Data?, removeLogo: Bool, color: String) async throws -> BrandInfo? {
        let body = BrandBody(nome: name, logo_base64: logo?.base64EncodedString(), remover_logo: removeLogo, cor: color)
        let data = try await send(try request("/api/marca", method: "PUT", body: try encode(body)))
        return try JSONDecoder().decode(BrandResponse.self, from: data).marca
    }

    /// Logo de um professor (o próprio ou um professor de quem a pessoa é aluna).
    static func brandLogo(of userID: String) async throws -> Data {
        try await send(try request("/api/marca/\(userID)/logo"))
    }
}

// MARK: - Perfil automático

extension ServerClient {
    private struct AutoProfileBody: Encodable {
        struct Fields: Encodable {
            let momento_saude: String
            let volume_atual_km_semana: Double
            let longao_atual_km: Double
        }
        let perfil: Fields
    }

    /// Grava (ou, com nil, apaga) só as medidas do corpo do próprio perfil.
    static func patchOwnBody(_ text: String?) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["perfil": ["corpo_saude": text.map { $0 as Any } ?? NSNull()]])
        try await send(try request("/api/usuarios/eu/perfil", method: "PATCH", body: body))
    }

    /// Atualiza só o momento atual do próprio perfil (calculado do app Saúde), sem tocar no resto.
    static func patchOwnProfile(momento: String, weeklyKm: Double, longestKm: Double) async throws {
        let body = AutoProfileBody(perfil: .init(momento_saude: momento, volume_atual_km_semana: weeklyKm, longao_atual_km: longestKm))
        try await send(try request("/api/usuarios/eu/perfil", method: "PATCH", body: try encode(body)))
    }
}
