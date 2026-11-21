import SwiftUI
import AuthenticationServices

// MARK: - Login

/// Botões de login (Apple sempre; Google quando o servidor tiver o login Google ligado).
struct AccountSignInView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var showEmail = false

    var body: some View {
        VStack(spacing: 10) {
            if let link = account.pendingLink {
                LinkAccountForm(link: link)
            } else {
                buttons
            }
            if account.isWorking {
                ProgressView()
            }
            if let message = account.message {
                ErrorNote(text: message)
            }
        }
        .task { await account.loadConfig() }
    }

    @ViewBuilder
    private var buttons: some View {
        if account.appleEnabled {
            SignInWithAppleButton(.signIn) { request in
                account.prepareAppleRequest(request)
            } onCompletion: { result in
                switch result {
                case .success(let authorization):
                    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                          let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }),
                          let code = credential.authorizationCode.flatMap({ String(data: $0, encoding: .utf8) }) else {
                        account.message = String(localized: "A Apple não devolveu o token de login.")
                        return
                    }
                    var name: String?
                    if let components = credential.fullName {
                        let text = PersonNameComponentsFormatter().string(from: components)
                        name = text.isEmpty ? nil : text
                    }
                    Task { await account.signInWithApple(identityToken: token, authorizationCode: code, name: name) }
                case .failure(let error):
                    if (error as? ASAuthorizationError)?.code != .canceled {
                        account.message = String(localized: "Não consegui entrar com a Apple: \(error.localizedDescription)")
                    }
                }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 46)
        }

        if account.googleEnabled {
            Button {
                Task { await account.signInWithGoogle(using: webAuthenticationSession) }
            } label: {
                Label("Entrar com Google", systemImage: "g.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered)
        }

        if showEmail || !(account.appleEnabled || account.googleEnabled) {
            EmailSignInForm()
        } else {
            Button {
                showEmail = true
            } label: {
                Label("Entrar com e-mail e senha", systemImage: "envelope")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.bordered)
        }
    }
}

/// Entrar (ou criar a conta) com e-mail e senha: a mesma conta do site do SportOS.
private struct EmailSignInForm: View {
    @Environment(AccountStore.self) private var account
    @State private var creating = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""

    private var canSend: Bool {
        email.contains("@") && password.count >= 8 && (!creating || name.trimmingCharacters(in: .whitespaces).count >= 3)
    }

    var body: some View {
        VStack(spacing: 8) {
            if creating {
                TextField("Seu nome", text: $name)
                    .textContentType(.name)
            }
            TextField("E-mail", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField(creating ? String(localized: "Senha (8 caracteres ou mais)") : String(localized: "Senha"), text: $password)
                .textContentType(creating ? .newPassword : .password)
            Button {
                Task {
                    if creating {
                        await account.signUp(name: name, email: email, password: password)
                    } else {
                        await account.signIn(email: email, password: password)
                    }
                }
            } label: {
                Text(creating ? "Criar conta" : "Entrar")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canSend || account.isWorking)
            Button(creating ? String(localized: "Já tenho conta") : String(localized: "Criar conta com e-mail")) {
                creating.toggle()
            }
            .font(.footnote)
            .frame(minHeight: 44)
        }
        .textFieldStyle(BrandFieldStyle())
    }
}

/// Já existe uma conta com o e-mail do login social: a pessoa prova que é dela com a senha ou com um código
/// enviado para o e-mail, e os dois jeitos de entrar passam a valer para a mesma conta.
private struct LinkAccountForm: View {
    let link: LinkRequired
    @Environment(AccountStore.self) private var account
    @State private var password = ""
    @State private var code = ""
    @State private var codeSent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Já existe uma conta com o e-mail \(link.email).")
                .font(.subheadline.weight(.semibold))
            Text("Confirme que ela é sua para entrar também por aqui.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if link.methods.contains("PASSWORD") {
                SecureField("Senha dessa conta", text: $password)
                    .textContentType(.password)
                Button("Confirmar com a senha") {
                    Task { await account.confirmLink(password: password, code: nil) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(password.isEmpty || account.isWorking)
            }
            if link.methods.contains("EMAIL_CODE") {
                if codeSent {
                    TextField("Código recebido por e-mail", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                    Button("Confirmar com o código") {
                        Task { await account.confirmLink(password: nil, code: code) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(code.isEmpty || account.isWorking)
                } else {
                    Button("Mandar um código para o e-mail") {
                        Task {
                            await account.sendLinkCode()
                            codeSent = account.message == nil
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
            Button("Cancelar") { account.pendingLink = nil }
                .font(.footnote)
                .frame(minHeight: 44)
        }
        .textFieldStyle(BrandFieldStyle())
    }
}

// MARK: - Aba Pessoas

/// Aba "Equipe" (revisão de UX de 15/11). Duas partes:
/// - **Minha equipe** (todo mundo): professores, que editam seu calendário, e amigos, que trocam treinos;
/// - **Meus alunos** (só para quem tem alunos): a turma do professor, com a visão geral e a marca da assessoria.
/// Antes era uma lista só, com "Meus alunos" no topo mesmo para quem não é professor.
struct PeopleView: View {
    @Environment(AccountStore.self) private var account

    @State private var invite: Invite?
    @State private var askCode = false
    @State private var codeText = ""
    @State private var removing: RemovalRequest?
    @State private var showAllStudents = false
    @State private var errorText: String?
    @State private var noteFor: Student?
    @State private var route: StudentRoute?
    @State private var profileOf: Student?
    /// Parte aberta para quem é professor (lembrada entre aberturas).
    @AppStorage("equipeParte") private var part = Part.students.rawValue

    enum Part: String { case team, students }

    struct RemovalRequest: Identifiable {
        let id: String
        let name: String
        let kind: String
    }

    /// Calendário de um aluno, aberto pela linha (semana atual) ou por "Semana que vem".
    struct StudentRoute: Hashable {
        let student: Student
        var week: Date? = nil
    }

    private static var nextWeek: Date {
        Calendar.current.date(byAdding: .day, value: 7, to: Week.start(of: Date())) ?? Date()
    }

    private var isCoach: Bool { !(account.people?.athletes.isEmpty ?? true) }
    private var showingStudents: Bool { isCoach && part == Part.students.rawValue }

    var body: some View {
        NavigationStack {
            Group {
                if account.isSignedIn {
                    peopleList
                } else {
                    signedOut
                }
            }
            .navigationTitle(showingStudents ? String(localized: "Meus alunos") : String(localized: "Equipe"))
            .toolbar {
                if account.isSignedIn {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            if showingStudents {
                                Button { Task { await makeInvite("ATHLETE") } } label: {
                                    Label("Convidar aluno(a)", systemImage: "figure.run")
                                }
                            } else {
                                Button { Task { await makeInvite("FRIEND") } } label: {
                                    Label("Convidar amigo(a)", systemImage: "person.2")
                                }
                                Button { Task { await makeInvite("COACH") } } label: {
                                    Label("Convidar meu professor(a)", systemImage: "person.badge.shield.checkmark")
                                }
                            }
                            Button {
                                codeText = ""
                                askCode = true
                            } label: {
                                Label("Tenho um código", systemImage: "number")
                            }
                            if !isCoach {
                                Section("Para professores") {
                                    Button { Task { await makeInvite("ATHLETE") } } label: {
                                        Label("Convidar aluno(a)", systemImage: "figure.run")
                                    }
                                }
                            }
                        } label: {
                            Label("Convidar", systemImage: "person.badge.plus")
                        }
                    }
                }
            }
            .sheet(item: $invite) { InviteSheet(invite: $0) }
            .sheet(item: $noteFor) { NoteSheet(student: $0) }
            .navigationDestination(for: StudentRoute.self) { r in
                StudentCalendarView(student: r.student, initialWeek: r.week)
            }
            .navigationDestination(item: $route) { r in
                StudentCalendarView(student: r.student, initialWeek: r.week)
            }
            .navigationDestination(item: $profileOf) { s in
                AthleteProfileView(userID: s.id, title: String(localized: "Perfil de \(s.name)"))
            }
            .alert("Código do convite", isPresented: $askCode) {
                TextField("ABCD-2345", text: $codeText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Ver convite") {
                    let clean = codeText.uppercased().filter { $0.isLetter || $0.isNumber }
                    if !clean.isEmpty { account.pendingInvite = clean }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .confirmationDialog("Remover \(removing?.name ?? "")?",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { r in
                Button("Remover", role: .destructive) { Task { await remove(r) } }
            } message: { r in
                Text(removalText(r))
            }
            .alert("Não deu certo", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorText ?? "")
            }
        }
    }

    private var signedOut: some View {
        List { Group {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Treine com a sua equipe")
                        .font(.title3.weight(.black))
                    Text("Seu professor monta e ajusta seus treinos direto no seu calendário, e eles vão sozinhos para o relógio. Com amigos, vocês trocam treinos. O calendário fica salvo na nuvem.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    DisclaimerText()
                }
                .padding(.vertical, 4)
            }
            Section {
                AccountSignInView()
                    .listRowBackground(Color.clear)
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .brandList()
    }

    private var peopleList: some View {
        List { Group {
            if isCoach {
                Section {
                    Picker("Parte", selection: $part) {
                        Text("Minha equipe").tag(Part.team.rawValue)
                        Text("Meus alunos").tag(Part.students.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            if showingStudents {
                studentSections
            } else {
                teamSections
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .brandList()
        .refreshable {
            await account.refresh()
            await account.refreshTeam()
        }
        .task {
            await account.refresh()
            await account.refreshTeam()
        }
    }

    // MARK: Minha equipe

    @ViewBuilder
    private var teamSections: some View {
        let people = account.people
        MuralSection()
        GroupsSection()
        Section {
            if let list = people?.coaches, !list.isEmpty {
                ForEach(list) { p in
                    personRow(p, subtitle: String(localized: "Monta e ajusta seus treinos"))
                        .swipeActions {
                            Button("Remover", role: .destructive) {
                                removing = RemovalRequest(id: p.id, name: p.name, kind: "coach")
                            }
                        }
                }
            } else {
                emptyCard(icon: "person.badge.shield.checkmark",
                          title: String(localized: "Treina com professor ou assessoria?"),
                          text: String(localized: "Peça o código do convite a ele. Ao aceitar, ele monta seus treinos direto no seu calendário, e eles vão sozinhos para o relógio."),
                          button: String(localized: "Tenho um código")) {
                    codeText = ""
                    askCode = true
                }
            }
        } header: {
            Text("Professores")
        }

        if let organizations = people?.organizations, !organizations.isEmpty {
            Section {
                ForEach(organizations) { org in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(org.name).font(.body.weight(.semibold))
                            Text(org.joined ? sharedText(with: org) : String(localized: "Você é aluno(a) aqui. Receba os treinos pelo app."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if !org.joined {
                            Button("Receber treinos") {
                                Task {
                                    do { try await account.joinOrganization(org.id) } catch { errorText = error.localizedDescription }
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .swipeActions {
                        if org.joined {
                            Button("Sair", role: .destructive) {
                                removing = RemovalRequest(id: org.id, name: org.name, kind: "organization")
                            }
                        }
                    }
                }
                NavigationLink("O que cada uma pode ver") { PrivacySettingsView() }
                    .font(.subheadline)
            } header: {
                Text("Minhas organizações")
            } footer: {
                Text("Cada uma vê só o plano que prescreveu. O que você treinou só aparece para quem você autorizar.")
            }
        }

        Section {
            if let list = people?.friends, !list.isEmpty {
                ForEach(list) { f in
                    personRow(f, subtitle: String(localized: "Trocam treinos"))
                        .swipeActions {
                            Button("Remover", role: .destructive) {
                                removing = RemovalRequest(id: f.id, name: f.name, kind: "friend")
                            }
                        }
                }
            } else {
                emptyCard(icon: "person.2.fill",
                          title: String(localized: "Treinar junto é mais fácil"),
                          text: String(localized: "Chame amigos para trocar treinos. Em breve: ver quem treinou hoje e fazer desafios juntos."),
                          button: String(localized: "Convidar amigo(a)")) {
                    Task { await makeInvite("FRIEND") }
                }
            }
        } header: {
            Text("Amigos")
        } footer: {
            if !(people?.friends.isEmpty ?? true) {
                Text("Para mandar um treino: abra o treino e toque em “Enviar para…”.")
            }
        }
    }

    // MARK: Meus alunos

    @ViewBuilder
    private var studentSections: some View {
        let alunos = account.people?.athletes ?? []
        Section {
            let needing = alunos.filter { !(account.overview[$0.id]?.attention.isEmpty ?? true) }
            if !account.overview.isEmpty {
                TurmaSummaryCard(students: alunos, overview: account.overview)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    .listRowBackground(Color.clear)
                Picker("Mostrar", selection: $showAllStudents) {
                    Text("Precisam de você (\(needing.count))").tag(false)
                    Text("Todos (\(alunos.count))").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                if !showAllStudents && needing.isEmpty {
                    Label("Todos em dia nesta semana", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Brand.successText)
                }
            }
            // Quem tem mais pendências primeiro. Sem a visão geral (servidor antigo), mostra todos.
            let ordered = (account.overview.isEmpty || showAllStudents ? alunos : needing).sorted {
                (account.overview[$0.id]?.attention.count ?? 0) > (account.overview[$1.id]?.attention.count ?? 0)
            }
            ForEach(ordered) { s in
                NavigationLink(value: StudentRoute(student: s)) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.name).font(.body.weight(.semibold))
                        if let o = account.overview[s.id] {
                            StudentWeekSummary(overview: o)
                        } else {
                            Text(studentSummary(s))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        // Ações rápidas para quem pede atenção (revisão de UX de 15/11, item 0.4).
                        if !(account.overview[s.id]?.attention.isEmpty ?? true) {
                            HStack(spacing: 8) {
                                Button {
                                    noteFor = s
                                } label: {
                                    Label("Recado", systemImage: "text.bubble.fill")
                                }
                                Button {
                                    route = StudentRoute(student: s, week: Self.nextWeek)
                                } label: {
                                    Label("Semana que vem", systemImage: "calendar.badge.plus")
                                }
                            }
                            .font(.footnote.weight(.heavy))
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                            .padding(.top, 2)
                        }
                    }
                }
                .swipeActions {
                    Button("Remover", role: .destructive) {
                        removing = RemovalRequest(id: s.id, name: s.name, kind: "athlete")
                    }
                }
                .swipeActions(edge: .leading) {
                    Button {
                        noteFor = s
                    } label: {
                        Label("Recado", systemImage: "text.bubble.fill")
                    }
                    .tint(Brand.ink)
                }
                .contextMenu {
                    Button { noteFor = s } label: { Label("Mandar recado", systemImage: "text.bubble") }
                    Button { route = StudentRoute(student: s, week: Self.nextWeek) } label: {
                        Label("Planejar a semana que vem", systemImage: "calendar.badge.plus")
                    }
                    Button { profileOf = s } label: { Label("Ver perfil", systemImage: "person.text.rectangle") }
                }
            }
        } header: {
            Text("Alunos")
        } footer: {
            Text("Você vê e edita o calendário dos alunos. As mudanças chegam ao relógio deles na próxima sincronização.")
        }

        Section {
            NavigationLink {
                AssessoriaView()
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Minha assessoria")
                        Text(account.myBrand?.name.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Nome, logo e cor no cartão dos alunos"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "flag.fill")
                }
            }
            Button {
                Task { await makeInvite("ATHLETE") }
            } label: {
                Label("Convidar aluno(a)", systemImage: "person.badge.plus")
            }
        }
    }

    /// Estado vazio que explica o valor e já oferece a ação.
    private func emptyCard(icon: String, title: String, text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.headline.weight(.heavy))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button(button, action: action)
                .font(.subheadline.weight(.heavy))
                .buttonStyle(.bordered)
                .padding(.top, 2)
        }
        .padding(.vertical, 6)
    }

    private func personRow(_ p: AccountUser, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(p.name).font(.body.weight(.semibold))
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private func studentSummary(_ s: Student) -> String {
        var parts = [String(localized: "\(s.next7Days) treino(s) nos próximos 7 dias")]
        if s.next7Days == 0 { parts.insert(String(localized: "Sem treino planejado"), at: 0) }
        if let days = Self.daysSince(s.lastDone?.date), days >= 6 {
            parts.insert(String(localized: "Sem treinar há \(days) dias"), at: 0)
        }
        if let last = s.lastDone {
            let day = last.date.map { String($0.split(separator: "-").reversed().prefix(2).joined(separator: "/")) } ?? ""
            parts.append(String(localized: "último feito: \(last.name) \(day)"))
        }
        return parts.joined(separator: " · ")
    }

    /// Dias desde uma data AAAA-MM-DD.
    private static func daysSince(_ text: String?) -> Int? {
        guard let text else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: text) else { return nil }
        return Calendar.current.dateComponents([.day], from: date, to: Date()).day
    }

    /// O que a organização vê hoje, pelas concessões da conta.
    private func sharedText(with org: OrganizationRef) -> String {
        var parts: [String] = []
        if account.isGranted(Grant.tenant, Grant.trainingDone, granteeID: org.id) { parts.append(String(localized: "treinos realizados")) }
        if account.isGranted(Grant.tenant, Grant.healthProfile, granteeID: org.id) { parts.append(String(localized: "lesões e medidas")) }
        return parts.isEmpty ? String(localized: "Vê só o plano que prescreveu")
                             : String(localized: "Vê o plano que prescreveu e: \(parts.joined(separator: ", "))")
    }

    private func removalText(_ r: RemovalRequest) -> String {
        switch r.kind {
        case "athlete": return String(localized: "Você deixa de ver e editar os treinos que prescreveu para essa pessoa.")
        case "coach": return String(localized: "Essa pessoa deixa de prescrever treinos para você. Os que ela já passou ficam no seu calendário.")
        case "organization": return String(localized: "Ela deixa de ver seus dados na hora. Os treinos que já prescreveu ficam no seu calendário.")
        default: return String(localized: "Vocês deixam de trocar treinos.")
        }
    }

    private func makeInvite(_ kind: String) async {
        do {
            invite = try await account.createInvite(kind: kind)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func remove(_ r: RemovalRequest) async {
        do {
            try await account.remove(r.id, kind: r.kind)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Convite criado: código, link e botão de compartilhar (WhatsApp, Mensagens…).
struct InviteSheet: View {
    let invite: Invite
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text("Mande o convite para a pessoa. Vale 7 dias e só uma vez.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Text(invite.code)
                    .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                    .textSelection(.enabled)
                ShareLink(item: invite.text ?? invite.url) {
                    Label("Enviar convite", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PrimaryButtonStyle())
                Text("Quem tem o app abre o link e aceita. Quem não tem o app vê na página do convite como instalar e depois digita o código em Equipe → Tenho um código.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .padding(24)
            .navigationTitle("Convite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Calendário de um aluno

/// Semana de um aluno: ver o planejado e o feito, criar, editar, duplicar e apagar treinos dele.
struct StudentCalendarView: View {
    let student: Student
    /// Semana que abre primeiro (ex.: "Semana que vem"); `nil` = a atual.
    var initialWeek: Date? = nil
    @Environment(PlanStore.self) private var store

    @State private var weekStart = Week.start(of: Date())
    @State private var entries: [Entry] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var editor: EditorRequest?
    @State private var copied: String?
    @State private var healthShared = true
    @State private var appliedInitialWeek = false
    @State private var deleting: Entry?

    struct Entry: Identifiable {
        let id: String
        let spec: WorkoutSpec
        /// DONE, NOT_RECORDED, ON_WATCH… (vazio quando o aluno não compartilha o que foi feito).
        let status: String?
        let completion: Completion?
        /// O aluno ajustou este treino, dizendo o motivo.
        var adjustment: WorkoutAdjustment? = nil
        /// O aluno pulou este treino.
        var skip: RemoteSkip? = nil
    }

    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        List { Group {
            Section {
                HStack {
                    Button {
                        shift(-7)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Semana anterior")
                    Spacer()
                    Text(Week.rangeText(from: weekStart))
                        .font(.subheadline.weight(.semibold))
                    if isLoading {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                    Button {
                        shift(7)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Próxima semana")
                }
            }

            if !healthShared {
                Section {
                    Text("\(student.name) não compartilha com professores o que foi feito (app Saúde). Você vê e edita o planejado.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(Week.days(from: weekStart), id: \.self) { day in
                Section {
                    let list = entries.filter { e in e.spec.fullDate.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false }
                    if list.isEmpty {
                        // Vazio é "falta planejar"; o descanso programado aparece como um item do dia.
                        Label("Sem plano", systemImage: "calendar.badge.exclamationmark")
                            .foregroundStyle(day >= Calendar.current.startOfDay(for: Date()) ? Brand.warningText : .secondary)
                    }
                    ForEach(list) { entry in
                        Button {
                            editor = .edit(entry.spec)
                        } label: {
                            entryRow(entry)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { editor = .edit(entry.spec) } label: { Label("Editar", systemImage: "pencil") }
                            Button { editor = .duplicate(entry.spec) } label: { Label("Duplicar", systemImage: "plus.square.on.square") }
                            Button {
                                var mine = entry.spec
                                mine.id = UUID()
                                store.upsert(mine)
                                copied = String(localized: "“\(mine.name)” copiado para o seu calendário.")
                            } label: {
                                Label("Copiar para o meu calendário", systemImage: "square.and.arrow.down")
                            }
                            Button(role: .destructive) {
                                deleting = entry
                            } label: {
                                Label("Apagar", systemImage: "trash")
                            }
                        }
                        // Sem `role: .destructive` a linha não some antes de a pessoa confirmar.
                        .swipeActions {
                            Button("Apagar") { deleting = entry }
                                .tint(.red)
                        }
                    }
                } header: {
                    HStack {
                        Text(Fmt.dayTitle(day).capitalized)
                        Spacer()
                        NewWorkoutMenu(day: day, onPick: { editor = $0 }) {
                            Image(systemName: "plus.circle")
                        }
                    }
                }
            }

            if let errorText {
                Section { ErrorNote(text: errorText).errorRow() }
            } else if let copied {
                Section {
                    Label(copied, systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Brand.successText)
                }
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .brandList()
        .navigationTitle(student.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    AthleteProfileView(userID: student.id, title: String(localized: "Perfil de \(student.name)"))
                } label: {
                    Label("Perfil", systemImage: "person.text.rectangle")
                }
            }
        }
        .refreshable { await load() }
        .onAppear {
            if !appliedInitialWeek, let initialWeek {
                weekStart = Week.start(of: initialWeek)
            }
            appliedInitialWeek = true
        }
        .task(id: weekStart) { await load() }
        .confirmationDialog("Apagar “\(deleting?.spec.name ?? "")” do calendário de \(student.name)?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { entry in
            Button("Apagar treino", role: .destructive) { Task { await delete(entry) } }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("O treino sai do calendário e do relógio de \(student.name) na próxima sincronização. Não dá para desfazer.")
        }
        .sheet(item: $editor) { request in
            WorkoutEditorView(spec: request.spec, isNew: request.isNew,
                              context: String(localized: "Calendário de \(student.name)")) { spec in
                try await ServerClient.putWorkout(spec, for: student.id)
                await load()
            }
        }
    }

    private func entryRow(_ entry: Entry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: Fmt.activityIcon(entry.spec.activity))
                .foregroundStyle(entry.spec.activity.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.spec.name).font(.body.weight(.semibold))
                HStack(spacing: 6) {
                    if let d = entry.spec.fullDate, entry.spec.date?.hour != nil { Text(Fmt.time(d)) }
                    Text(Fmt.summary(entry.spec))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let status = entry.status {
                    Text(SyncStatus.label(forWire: status))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(status == "DONE" ? Brand.successText : status == "NOT_RECORDED" ? Brand.dangerText
                                         : status == "SKIPPED" ? Brand.warningText : Color.secondary)
                }
                if let completion = entry.completion, !completion.text.isEmpty {
                    Label(completion.text, systemImage: "heart.text.square.fill")
                        .font(.caption)
                        .foregroundStyle(Brand.successText)
                }
                if let adjustment = entry.adjustment {
                    AdjustmentNote(adjustment: adjustment, byAthlete: student.name)
                }
                if let skip = entry.skip {
                    Label(String(localized: "\(student.name) pulou este treino: \(skip.text)"), systemImage: "minus.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Brand.warningText)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private func shift(_ days: Int) {
        guard let d = Calendar.current.date(byAdding: .day, value: days, to: weekStart) else { return }
        withAnimation(.snappy) { weekStart = d }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        let end = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        do {
            let calendar = try await ServerClient.calendar(of: student.id,
                                                           from: Self.isoFormatter.string(from: weekStart),
                                                           to: Self.isoFormatter.string(from: end))
            healthShared = calendar.healthShared ?? true
            entries = calendar.workouts.compactMap { item in
                guard !item.deleted, let uuid = UUID(uuidString: item.id.uppercased()),
                      let spec = item.workout.spec(id: uuid) else { return nil }
                return Entry(id: item.id, spec: spec, status: item.status, completion: item.completion,
                             adjustment: item.adjustment, skip: item.skip)
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func delete(_ entry: Entry) async {
        do {
            try await ServerClient.deleteWorkout(entry.spec.id.uuidString, for: student.id)
            await load()
        } catch {
            errorText = String(localized: "Não apaguei: \(error.localizedDescription)")
        }
    }
}

// MARK: - Recado para um aluno

/// Recado do professor: chega ao aluno como aviso (cartão na aba Hoje e notificação).
private struct NoteSheet: View {
    let student: Student
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var sending = false
    @State private var errorText: String?
    @State private var sent = false

    private let quick = [String(localized: "Bom treino hoje!"), String(localized: "Como você está se sentindo?"),
                         String(localized: "Parabéns pelo treino!"), String(localized: "Ajustei sua semana, dá uma olhada.")]

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    TextField("Escreva o recado", text: $text, axis: .vertical)
                        .lineLimit(3...6)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quick, id: \.self) { item in
                                Button(item) { text = item }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                    }
                } footer: {
                    Text(sent ? String(localized: "Enviado. \(student.name) vê na aba Hoje.")
                         : String(localized: "\(student.name) recebe como aviso na aba Hoje (e notificação, se ligada). Até 280 caracteres."))
                }
                if let errorText {
                    Section { ErrorNote(text: errorText).errorRow() }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .navigationTitle("Recado para \(student.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await sendNote() }
                    } label: {
                        if sending { ProgressView() } else { Text("Enviar") }
                    }
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 280)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sendNote() async {
        sending = true
        defer { sending = false }
        do {
            try await ServerClient.sendNote(text, to: student.id)
            errorText = nil
            sent = true
            try? await Task.sleep(for: .milliseconds(700))
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - Enviar para…

/// Manda um treino para uma pessoa conectada. Para alunos, dá para gravar direto no calendário deles.
struct SendToPersonSheet: View {
    let spec: WorkoutSpec
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var done: [String: String] = [:]
    @State private var working: String?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List { Group {
                if !account.isSignedIn {
                    Section {
                        Text("Entre na sua conta (aba Equipe ou Você → Ajustes) para mandar treinos a alunos, professores e amigos.")
                            .foregroundStyle(.secondary)
                    }
                } else if account.contacts.isEmpty {
                    Section {
                        Text("Você ainda não está conectado a ninguém. Convide pela aba Equipe.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach(account.contacts) { contact in
                            row(contact)
                        }
                    } footer: {
                        Text("“Enviar” manda para a caixa de entrada: o app da pessoa pede confirmação antes de pôr no calendário. “Agendar” (só alunos) grava direto no calendário do aluno.")
                    }
                }
                if let errorText {
                    Section {
                        ErrorNote(text: errorText).errorRow()
                    }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .navigationTitle("Enviar “\(spec.name)”")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            .task {
                if account.isSignedIn && account.people == nil { await account.refresh() }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ contact: Contact) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name).font(.body.weight(.semibold))
                Text(contact.role.label).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let status = done[contact.id] {
                Label(status, systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.successText)
            } else if working == contact.id {
                ProgressView()
            } else {
                if contact.role == .student {
                    Button("Agendar") { Task { await run(contact, schedule: true) } }
                        .buttonStyle(.bordered)
                }
                Button("Enviar") { Task { await run(contact, schedule: false) } }
                    .buttonStyle(CompactPrimaryButtonStyle())
            }
        }
    }

    private func run(_ contact: Contact, schedule: Bool) async {
        working = contact.id
        defer { working = nil }
        do {
            if schedule {
                try await account.schedule(spec, for: contact)
                done[contact.id] = String(localized: "Agendado")
            } else {
                try await account.send(spec, to: contact)
                done[contact.id] = String(localized: "Enviado")
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}
