// Teste de rede do app, de ponta a ponta: o cliente de verdade (`ServerClient.swift`) contra um SportOS rodando.
// Cria duas contas descartáveis (um atleta e um professor), passa por todas as rotas que o app usa e apaga as contas.
//   scripts/testar-rede.sh            (SportOS local em http://localhost:3350)
//   SERVIDOR=https://… scripts/testar-rede.sh
import Foundation

var falhas = 0
var total = 0

func confere(_ condicao: @autoclosure () -> Bool, _ nome: String, file: StaticString = #fileID, line: UInt = #line) {
    total += 1
    if condicao() {
        print("✔ \(nome)")
    } else {
        falhas += 1
        print("✘ \(nome)  (\(file):\(line))")
    }
}

/// Código do erro de uma chamada que deve ser recusada ("" se passou).
func codigo(_ chamada: () async throws -> Void) async -> String {
    do {
        try await chamada()
        return ""
    } catch let erro as ServerError {
        if case .unauthorized = erro { return "401" }
        return erro.code.isEmpty ? "ERRO" : erro.code
    } catch {
        return "ERRO"
    }
}

let servidor = ProcessInfo.processInfo.environment["SERVIDOR"] ?? "http://localhost:3350"
UserDefaults.standard.set(servidor, forKey: ServerSettings.urlKey)
print("Servidor: \(ServerSettings.baseURL.absoluteString)\n")

struct Sessao {
    var id: String
    var acesso: String
    var renovacao: String
}

var sessoes: [String: Sessao] = [:]
var atual = ""

/// Passa a agir como outra conta (guardando os tokens da atual, que podem ter sido renovados).
func agirComo(_ nome: String) {
    if !atual.isEmpty, let a = Keychain.get(ServerSettings.accessKey), let r = Keychain.get(ServerSettings.refreshKey) {
        sessoes[atual]?.acesso = a
        sessoes[atual]?.renovacao = r
    }
    guard let s = sessoes[nome] else { return }
    ServerSettings.store(access: s.acesso, refresh: s.renovacao)
    UserDefaults.standard.set(s.id, forKey: ServerSettings.userIDKey)
    atual = nome
}

func corrida(_ nome: String, dia: Int, km: Double) -> WorkoutSpec {
    var spec = WorkoutSpec(name: nome, date: DateComponents(year: 2026, month: 12, day: dia, hour: 6, minute: 30), activity: .running)
    spec.warmup = StepSpec(kind: .warmup, goal: .time(seconds: 600), repetitions: 1, sourceRow: 0)
    spec.blocks = [BlockSpec(steps: [StepSpec(kind: .work, goal: .distance(meters: km * 1000),
                                              pace: PaceRange(fastSecondsPerKm: 330, slowSecondsPerKm: 350),
                                              repetitions: 1, sourceRow: 0)], iterations: 1)]
    return spec
}

let marca = Int(Date().timeIntervalSince1970)
let senha = "Teste-\(marca)-Rede"
let contas = ["atleta": ("ZZ Rede Atleta", "tnw-rede-\(marca)-a@example.com"),
              "professor": ("ZZ Rede Professor", "tnw-rede-\(marca)-p@example.com")]

do {
    // ---- Conta: cadastro, login, dados da conta
    let config = try await ServerClient.config()
    confere(true, "logins disponíveis lidos (Apple \(config.apple.enabled), Google \(config.google.enabled))")
    for (nome, dados) in contas.sorted(by: { $0.key < $1.key }) {
        try await ServerClient.signUp(name: dados.0, email: dados.1, password: senha)
        let login = try await ServerClient.login(email: dados.1, password: senha)
        sessoes[nome] = Sessao(id: login.user.id, acesso: login.token, renovacao: login.refreshToken)
        confere(!login.token.isEmpty && !login.refreshToken.isEmpty && login.user.name == dados.0, "\(nome): conta criada e login com e-mail e senha")
    }
    let atleta = sessoes["atleta"]!.id, professor = sessoes["professor"]!.id

    agirComo("atleta")
    var eu = try await ServerClient.me()
    confere(eu.user.id == atleta && eu.user.email == contas["atleta"]!.1 && eu.login.password && !eu.login.apple, "conta: quem sou e como entro")
    confere(!eu.ageConfirmed && eu.grants.allSatisfy { !$0.granted } && !eu.policyVersion.isEmpty, "conta nova: sem declaração de idade e sem nenhuma concessão")

    // Sessão vencida: o cliente renova o par de tokens sozinho e repete a chamada.
    Keychain.set("vencido.vencido.vencido", for: ServerSettings.accessKey)
    let antes = Keychain.get(ServerSettings.refreshKey)
    _ = try await ServerClient.people()
    confere(Keychain.get(ServerSettings.accessKey) != "vencido.vencido.vencido" && Keychain.get(ServerSettings.refreshKey) != antes,
            "sessão vencida: renova sozinho, e o token de renovação troca")

    // ---- Privacidade
    let recusa = await codigo { _ = try await ServerClient.setGrants([Grant(granteeType: Grant.coaches, category: Grant.trainingDone, granted: true)]) }
    confere(recusa == "AGE_CONFIRMATION_REQUIRED", "privacidade: ligar sem declarar a idade é recusado (\(recusa))")
    _ = try await ServerClient.confirmAge()
    let concessoes = try await ServerClient.setGrants([
        Grant(granteeType: Grant.coaches, category: Grant.trainingDone, granted: true),
        Grant(granteeType: Grant.coaches, category: Grant.healthProfile, granted: true),
        Grant(granteeType: Grant.feed, category: Grant.trainingDone, granted: true),
    ])
    let resumo = Consents(grants: concessoes.grants)
    confere(concessoes.ageConfirmedAt != nil && resumo.coaches && resumo.feed && !resumo.assistant, "privacidade: concessões por destino e por categoria")

    // ---- Convite: o professor convida, o atleta vê a prévia (com e sem login) e aceita
    agirComo("professor")
    let convite = try await ServerClient.createInvite(kind: "ATHLETE")
    confere(convite.code.count >= 8 && convite.url.contains("/c/"), "convite criado (\(convite.url))")
    let publica = try await ServerClient.publicInvite(convite.code)
    confere(publica.kind == "ATHLETE" && publica.from.name == "ZZ Rede Professor" && publica.hasOtherCoaches != true && (publica.from.id ?? "").isEmpty,
            "prévia pública do convite, sem o id de quem convida nem dados de quem aceita (\(publica.from.id ?? "nil"))")
    agirComo("atleta")
    let previa = try await ServerClient.previewInvite(convite.code)
    confere(previa.kind == "ATHLETE" && previa.hasOtherCoaches == false, "prévia com login diz se já há outro treinador")
    try await ServerClient.acceptInvite(convite.code)
    var pessoas = try await ServerClient.people()
    confere(pessoas.coaches.map(\.id) == [professor] && pessoas.athletes.isEmpty && pessoas.organizations.isEmpty, "atleta: o professor aparece em Pessoas")
    let usado = await codigo { try await ServerClient.acceptInvite(convite.code) }
    confere(usado == "INVITE_NOT_FOUND", "convite usado não vale de novo (\(usado))")

    // ---- Sincronização: treino do próprio atleta sobe e volta com autor
    let meu = corrida("Meu leve", dia: 1, km: 6)
    var resposta = try await ServerClient.sync(SyncRequest(
        since: 0, changes: [.init(id: meu.id.uuidString, workout: WireWorkout(spec: meu))], deleted: [], statuses: [], activities: nil))
    var item = resposta.workouts.first { $0.id.uppercased() == meu.id.uuidString }
    confere(resposta.rejected.isEmpty && resposta.cursor > 0 && resposta.hasMore != true, "sync: treino aceito, com cursor")
    confere(item?.author?.type == "ATHLETE" && item?.editable == true && item?.adjustable == false, "sync: treino próprio volta como editável, autor = atleta")
    confere(item?.workout.spec(id: meu.id).map { PlanExporter.csv(for: [$0]) } == PlanExporter.csv(for: [meu]), "sync: o treino volta igual ao que subiu")
    var cursor = resposta.cursor

    // ---- O professor prescreve; o atleta recebe com o autor
    agirComo("professor")
    pessoas = try await ServerClient.people()
    confere(pessoas.athletes.map(\.id) == [atleta], "professor: o aluno aparece em Pessoas")
    let prescrito = corrida("Longo 12 km", dia: 2, km: 12)
    try await ServerClient.putWorkout(prescrito, for: atleta)
    var calendario = try await ServerClient.calendar(of: atleta, from: "2026-12-01", to: "2026-12-07")
    confere(calendario.workouts.map(\.workout.name) == ["Longo 12 km"], "professor vê só o que ele prescreveu (não o treino do atleta)")
    try await ServerClient.sendNote("Capricha no longo!", to: atleta)

    agirComo("atleta")
    resposta = try await ServerClient.sync(SyncRequest(since: cursor, changes: [], deleted: [], statuses: [], activities: nil))
    item = resposta.workouts.first { $0.id.uppercased() == prescrito.id.uuidString }
    confere(item?.author?.type == "COACH" && item?.author?.name == "ZZ Rede Professor", "atleta recebe o treino com o autor")
    confere(item?.editable == false && item?.adjustable == true && item?.adjustment == nil, "treino prescrito: não é editável, é ajustável")
    cursor = resposta.cursor
    var avisos = try await ServerClient.notices()
    confere(Set(avisos.map(\.kind)) == ["WORKOUT_ADDED", "COACH_NOTE"] && avisos.allSatisfy { !$0.text.isEmpty }, "atleta: avisos do treino novo e do recado (\(avisos.map(\.kind)))")
    try await ServerClient.markNoticesRead(avisos.map(\.id))
    let valor1 = try await ServerClient.notices()
    confere(valor1.isEmpty, "avisos marcados como lidos")

    // ---- Ajuste de treino prescrito: só com o motivo, e o professor é avisado
    let ajustado = { () -> WorkoutSpec in
        var s = corrida("Longo 10 km", dia: 2, km: 10)
        s.id = prescrito.id
        return s
    }()
    resposta = try await ServerClient.sync(SyncRequest(
        since: cursor, changes: [.init(id: ajustado.id.uuidString, workout: WireWorkout(spec: ajustado))], deleted: [], statuses: [], activities: nil))
    confere(resposta.rejected.map(\.code) == ["ADJUSTMENT_REASON_REQUIRED"], "ajuste sem motivo é recusado (\(resposta.rejected.map(\.code)))")
    let semMotivo = await codigo { try await ServerClient.putWorkout(ajustado, for: "eu") }
    confere(semMotivo == "ADJUSTMENT_REASON_REQUIRED", "ajuste sem motivo pela rota do treino também é recusado (\(semMotivo))")
    resposta = try await ServerClient.sync(SyncRequest(
        since: cursor, changes: [.init(id: ajustado.id.uuidString, workout: WireWorkout(spec: ajustado), adjustmentReason: "Dormi mal, pernas pesadas")],
        deleted: [], statuses: [], activities: nil))
    item = resposta.workouts.first { $0.id.uppercased() == prescrito.id.uuidString }
    confere(resposta.rejected.isEmpty && item?.workout.name == "Longo 10 km", "ajuste com motivo é aceito")
    confere(item?.adjustment?.reason == "Dormi mal, pernas pesadas" && item?.adjustment?.original?.name == "Longo 12 km" && item?.author?.type == "COACH",
            "o treino continua do professor e guarda o motivo e o original")
    cursor = resposta.cursor

    // ---- O que foi feito sobe com a concessão, ligado ao treino escolhido
    let atividade = UUID().uuidString
    resposta = try await ServerClient.sync(SyncRequest(
        since: cursor, changes: [], deleted: [],
        statuses: [.init(id: prescrito.id.uuidString, status: "DONE",
                         completion: Completion(km: 10.02, durationS: 3400, paceS: 339, avgHr: 152, activityId: atividade)),
                   .init(id: meu.id.uuidString, status: "ON_WATCH", completion: nil)],
        activities: [ActivityUpload(id: atividade, date: "2026-12-02", activity: "RUN", km: 10.02, durationS: 3400, paceS: 339, avgHr: 152,
                                    splits: [340, 338], zones: [60, 600, 2000, 700, 40])]))
    confere(resposta.rejected.isEmpty, "situações e histórico aceitos")

    // ---- Detalhe do treino (etapas, parciais, série): categoria própria, calculado no aparelho
    var entrada = WorkoutDetailMath.Input(elapsed: 1800)
    entrada.distance = (0..<720).map { .init(start: Double($0) * 2.5, end: Double($0) * 2.5 + 2.5, value: 7) }
    entrada.heart = (0..<360).map { .init(start: Double($0) * 5, end: Double($0) * 5, value: 140 + Double($0) / 20) }
    entrada.markers = [[0...600, 600...1500, 1500...1800]]
    entrada.plan = [.init(kind: "WARMUP", goal: .time(600)), .init(kind: "WORK", goal: .time(900), paceFast: 350, paceSlow: 365),
                    .init(kind: "COOLDOWN", goal: .open)]
    let conta = WorkoutDetailMath.compute(entrada)
    var detalheTreino = ActivityDetailWire(date: "2026-12-02", activity: "RUN", calcVersion: WorkoutDetailMath.version)
    detalheTreino.startedAt = "2026-12-02T06:55"
    detalheTreino.signature = "v1|teste"
    detalheTreino.workoutId = prescrito.id.uuidString.lowercased()
    detalheTreino.stepsSource = conta.stepsSource
    detalheTreino.summary = conta.summary
    detalheTreino.zones = conta.zones
    detalheTreino.splits = conta.splits
    detalheTreino.adherence = conta.adherence
    detalheTreino.steps = conta.steps
    detalheTreino.signals = conta.signals.isEmpty ? nil : conta.signals
    detalheTreino.series = conta.series
    confere(conta.steps?.count == 3 && conta.steps?[1].verdict == "IN" && conta.series?.t.count == 180, "detalheTreino calculado: 3 etapas e série de 30 min")
    let semCategoria = await codigo { try await ServerClient.putDetail(detalheTreino, activityID: atividade) }
    confere(semCategoria == "DETAIL_CONSENT_REQUIRED", "sem a categoria “Detalhes dos treinos” o servidor não guarda o detalheTreino (\(semCategoria))")
    _ = try await ServerClient.setGrants([Grant(granteeType: Grant.coaches, category: Grant.trainingDetail, granted: true)])
    try await ServerClient.putDetail(detalheTreino, activityID: atividade)
    var indice = try await ServerClient.detailIndex()
    confere(indice[atividade] == "v1|teste", "o servidor devolve de que o detalheTreino foi calculado")
    let desconhecida = await codigo { try await ServerClient.putDetail(detalheTreino, activityID: UUID().uuidString) }
    confere(desconhecida == "ACTIVITY_NOT_FOUND", "detalheTreino de atividade que o servidor não tem é recusado (\(desconhecida))")
    _ = try await ServerClient.setGrants([Grant(granteeType: Grant.coaches, category: Grant.trainingDetail, granted: false)])
    indice = try await ServerClient.detailIndex()
    confere(indice.isEmpty, "desligar a categoria apaga os detalhes do servidor")
    try await ServerClient.patchOwnProfile(summary: "Atualizado pelo teste. 3 corridas/semana.", weeklyKm: 30, longestKm: 12)
    var perfil = AthleteProfile()
    perfil.goal = "Meia maratona"
    perfil.race = "Meia de Vitória"
    perfil.raceDate = "2027-04-11"
    perfil.raceDistanceKm = 21.1
    perfil.restrictions = "Joelho direito"
    try await ServerClient.saveProfile(perfil, for: "eu")
    let meuPerfil = try await ServerClient.profile(of: "eu")
    confere(meuPerfil.profile.goal == "Meia maratona" && meuPerfil.profile.raceDistanceKm == 21.1 && meuPerfil.profile.restrictions == "Joelho direito",
            "perfil de atleta salvo e lido")
    confere(meuPerfil.profile.fitnessSummary?.contains("3 corridas") == true, "o retrato automático sobrevive ao salvar o perfil")

    agirComo("professor")
    avisos = try await ServerClient.notices()
    confere(avisos.contains { $0.kind == "ATHLETE_ADJUSTED_WORKOUT" && $0.text.contains("Dormi mal") && $0.text.contains("Longo 12 km") },
            "professor é avisado do ajuste, com o motivo (\(avisos.map(\.text)))")
    calendario = try await ServerClient.calendar(of: atleta, from: "2026-12-01", to: "2026-12-07")
    let visto = calendario.workouts.first
    confere(visto?.adjustment?.reason == "Dormi mal, pernas pesadas" && visto?.editable == true, "professor vê a versão ajustada, o motivo e continua dono")
    confere(calendario.healthShared == true && visto?.status == "DONE" && visto?.completion?.km == 10.02 && visto?.completion?.avgHr == 152,
            "professor vê o que foi feito, com a concessão")
    let resumoAlunos = try await ServerClient.studentsOverview()
    confere(resumoAlunos.athletes.first?.id == atleta && resumoAlunos.athletes.first?.healthShared == true, "visão geral dos alunos")
    let perfilAluno = try await ServerClient.profile(of: atleta)
    confere(perfilAluno.healthHidden == false && perfilAluno.profile.restrictions == "Joelho direito", "professor lê o perfil de saúde, com a concessão")
    // Prescrever de novo encerra o ajuste.
    try await ServerClient.putWorkout(prescrito, for: atleta)
    calendario = try await ServerClient.calendar(of: atleta, from: "2026-12-01", to: "2026-12-07")
    confere(calendario.workouts.first?.adjustment == nil && calendario.workouts.first?.workout.name == "Longo 12 km", "prescrever de novo encerra o ajuste")

    // ---- Envio para a caixa de entrada, link público, marca
    try await ServerClient.send([WireWorkout(spec: corrida("Sugestão", dia: 5, km: 5))], title: "Para sexta", to: atleta)
    let marcaSalva = try await ServerClient.saveBrand(name: "Assessoria ZZ", logo: nil, removeLogo: false, color: "#0A84FF")
    confere(marcaSalva?.name == "Assessoria ZZ" && marcaSalva?.color?.uppercased() == "#0A84FF" && marcaSalva?.hasLogo == false, "marca da assessoria gravada")
    let valor2 = try await ServerClient.myBrand()
    confere(valor2?.name == "Assessoria ZZ", "marca lida")

    agirComo("atleta")
    let caixa = try await ServerClient.fetchInbox()
    confere(caixa.count == 1 && caixa[0].title == "Para sexta" && caixa[0].from == "ZZ Rede Professor" && caixa[0].workouts.first?.name == "Sugestão",
            "caixa de entrada: envio do professor")
    confere(WireWorkout.workouts(from: caixa.flatMap(\.workouts)).workouts.count == 1, "o envio vira treino do app")
    try await ServerClient.acknowledge(ids: caixa.map(\.id))
    let valor3 = try await ServerClient.fetchInbox()
    confere(valor3.isEmpty, "caixa de entrada: confirmado, não volta")
    pessoas = try await ServerClient.people()
    confere(pessoas.coaches.first?.brand?.name == "Assessoria ZZ", "atleta vê a marca do professor")

    let link = try await ServerClient.share([WireWorkout(spec: meu)], title: "Meu leve")
    let compartilhado = try await ServerClient.fetchShared(from: link)
    confere(link.path.contains("/t/") && compartilhado.title == "Meu leve" && compartilhado.workouts.first?.name == "Meu leve", "link público criado e aberto (\(link))")

    // ---- Equipe: grupo e mural
    let grupo = try await ServerClient.createGroup("ZZ Grupo do teste")
    let conviteGrupo = try await ServerClient.groupInvite(grupo.id)
    try await ServerClient.postToFeed(kind: "TRAINED", ref: atividade, title: "Longo 10 km", detail: nil)
    var equipe = try await ServerClient.team()
    confere(equipe.feedEnabled && equipe.groups.map(\.id) == [grupo.id] && grupo.isOwner && !conviteGrupo.code.isEmpty, "equipe: grupo criado com convite")
    confere(equipe.feed.count == 1 && equipe.feed[0].mine && equipe.feed[0].kind == "TRAINED" && equipe.feed[0].date != nil, "mural: publicação de treino feito")
    let detalhe = try await ServerClient.group(grupo.id)
    confere(detalhe.members.count == 1 && detalhe.members[0].isOwner, "grupo: membros")
    try await ServerClient.deletePost(equipe.feed[0].id)
    equipe = try await ServerClient.team()
    confere(equipe.feed.isEmpty, "mural: publicação apagada")
    try await ServerClient.leaveGroup(grupo.id)

    // ---- Atividade da conta, exportação, conexões do Claude
    let registro = try await ServerClient.activity()
    confere(registro.contains { $0.action == "consent.changed" && $0.`self` } && registro.contains { !$0.`self` && $0.actorName == "ZZ Rede Professor" },
            "atividade da conta: o que eu fiz e o que o professor viu (\(Set(registro.map(\.action)).sorted()))")
    confere(registro.allSatisfy { $0.date != nil }, "atividade da conta: datas legíveis")
    let exportado = try await ServerClient.exportData()
    confere(exportado.count > 200 && String(data: exportado, encoding: .utf8)?.contains("Meia maratona") == true, "baixar meus dados traz o perfil")
    let valor4 = try await ServerClient.connectors()
    confere(valor4.isEmpty, "conexões do Claude: nenhuma")

    // ---- Não vou fazer: o atleta pula o treino prescrito com motivo; o professor lê e é avisado; desfazer limpa
    agirComo("atleta")
    let pulo = SyncRequest.Status(id: prescrito.id.uuidString, status: "SKIPPED", completion: nil,
                                  skip: .init(reasonCode: SkipReason.pain.rawValue, note: "Panturrilha dolorida"))
    resposta = try await ServerClient.sync(SyncRequest(since: 0, changes: [], deleted: [], statuses: [pulo], activities: nil))
    item = resposta.workouts.first { $0.id.uppercased() == prescrito.id.uuidString }
    confere(item?.status == "SKIPPED" && item?.skip?.reasonCode == "PAIN_OR_INJURY" && item?.skip?.note == "Panturrilha dolorida",
            "pular: o treino volta como SKIPPED, com o motivo")
    agirComo("professor")
    calendario = try await ServerClient.calendar(of: atleta, from: "2026-12-01", to: "2026-12-07")
    let pulado = calendario.workouts.first { $0.id.uppercased() == prescrito.id.uuidString }
    confere(pulado?.status == "SKIPPED" && pulado?.skip?.text == "\(SkipReason.pain.label) · “Panturrilha dolorida”", "pular: o professor lê o motivo no calendário do aluno")
    avisos = try await ServerClient.notices()
    confere(avisos.contains { $0.kind == "ATHLETE_SKIPPED_WORKOUT" && $0.text.contains("Panturrilha dolorida") }, "pular: o professor é avisado, com o motivo")
    try await ServerClient.markNoticesRead(avisos.map(\.id))
    agirComo("atleta")
    resposta = try await ServerClient.sync(SyncRequest(since: 0, changes: [], deleted: [],
                                                       statuses: [.init(id: prescrito.id.uuidString, status: "ON_WATCH", completion: nil)], activities: nil))
    item = resposta.workouts.first { $0.id.uppercased() == prescrito.id.uuidString }
    confere(item?.status == "ON_WATCH" && item?.skip == nil, "pular: desfazer manda outra situação e o motivo some")

    // ---- Tênis: os pares e as corridas ligadas ficam na conta do atleta, e só ele vê
    var par = Shoe(name: "Novablast 5", brand: "Asics", startedOn: "2026-11-01", initialKm: 120.5, limitKm: 700, isDefault: true)
    try await ServerClient.putShoe(par, usedKm: 310.2)
    let reserva = Shoe(name: "Reserva", limitKm: nil, isDefault: true)
    try await ServerClient.putShoe(reserva, usedKm: 0)
    var tenis = try await ServerClient.assignShoes(set: [("CORRIDA-1", par.id), ("CORRIDA-2", par.id), ("CORRIDA-3", UUID())], remove: [])
    let salvo = tenis.shoes.first { $0.id.uppercased() == par.id.uuidString }
    confere(salvo?.name == "Novablast 5" && salvo?.brand == "Asics" && salvo?.startedOn == "2026-11-01" && salvo?.initialKm == 120.5
            && salvo?.limitKm == 700 && salvo?.usedKm == 310.2, "tênis: o par volta como subiu")
    confere(salvo?.isDefault == false && tenis.shoes.first { $0.id.uppercased() == reserva.id.uuidString }?.isDefault == true, "tênis: só um par é o padrão (o último marcado)")
    confere(tenis.assignments.map(\.activityId).sorted() == ["CORRIDA-1", "CORRIDA-2"], "tênis: corridas ligadas ao par; par de outra pessoa é ignorado")
    tenis = try await ServerClient.assignShoes(set: [("CORRIDA-1", reserva.id)], remove: ["CORRIDA-2"])
    confere(tenis.assignments.count == 1 && tenis.assignments[0].shoeId.uppercased() == reserva.id.uuidString, "tênis: trocar o par de uma corrida e desligar outra")
    par.retired = true
    try await ServerClient.putShoe(par, usedKm: 310.2)
    try await ServerClient.deleteShoe(reserva.id)
    tenis = try await ServerClient.shoes()
    confere(tenis.shoes.count == 1 && tenis.shoes[0].retiredAt != nil && tenis.assignments.isEmpty, "tênis: aposentar guarda o par; apagar leva as corridas dele")
    agirComo("professor")
    let doProfessor = try await ServerClient.shoes()
    let tomar = await codigo { try await ServerClient.putShoe(par, usedKm: 0) }
    confere(doProfessor.shoes.isEmpty && tomar == "SHOE_ID_TAKEN", "tênis: o professor não vê nem toma os pares do aluno (\(tomar))")
    agirComo("atleta")

    // ---- Tirar um treino prescrito do calendário avisa o professor; desligar a concessão esconde o que foi feito
    try await ServerClient.deleteWorkout(prescrito.id.uuidString, for: "eu")
    _ = try await ServerClient.setGrants([Grant(granteeType: Grant.coaches, category: Grant.trainingDone, granted: false)])
    agirComo("professor")
    avisos = try await ServerClient.notices()
    confere(avisos.contains { $0.kind == "ATHLETE_REMOVED_WORKOUT" }, "professor é avisado quando o atleta tira um treino dele")
    let alheio = await codigo { try await ServerClient.deleteWorkout(meu.id.uuidString, for: atleta) }
    confere(alheio == "WORKOUT_NOT_FOUND", "professor não apaga o treino do próprio atleta (\(alheio))")
    calendario = try await ServerClient.calendar(of: atleta, from: "2026-12-01", to: "2026-12-07")
    confere(calendario.healthShared == false, "sem a concessão, o professor não vê o que foi feito")

    // ---- Desfazer a conexão e sair
    try await ServerClient.removeConnection(atleta, kind: "athlete")
    pessoas = try await ServerClient.people()
    confere(pessoas.athletes.isEmpty, "conexão desfeita")
    let semVinculo = await codigo { _ = try await ServerClient.calendar(of: atleta, from: "2026-12-01", to: "2026-12-07") }
    confere(semVinculo == "NOT_YOUR_ATHLETE", "sem conexão, o calendário do ex-aluno é recusado (\(semVinculo))")
    eu = try await ServerClient.me()
    confere(eu.user.id == professor, "professor continua com a sessão dele")
} catch {
    falhas += 1
    print("✘ interrompido: \(error.localizedDescription)")
}

// Apaga as contas descartáveis, aconteça o que acontecer.
for nome in ["atleta", "professor"] where sessoes[nome] != nil {
    agirComo(nome)
    do {
        try await ServerClient.deleteAccount()
        let depois = await codigo { _ = try await ServerClient.me() }
        confere(depois == "401" || depois == "ERRO", "\(nome): conta apagada e sessão encerrada (\(depois))")
    } catch {
        falhas += 1
        print("✘ não apaguei a conta de teste \(contas[nome]!.1): \(error.localizedDescription)")
    }
}

print("\n\(total - falhas) de \(total) verificações passaram.")
exit(falhas == 0 ? 0 : 1)
