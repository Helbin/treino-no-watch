import SwiftUI
import AuthenticationServices

// MARK: - Login

/// Botões de login (Apple sempre; Google quando o servidor tiver o login Google ligado).
struct AccountSignInView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        VStack(spacing: 10) {
            if account.appleEnabled {
            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                switch result {
                case .success(let authorization):
                    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                          let data = credential.identityToken,
                          let token = String(data: data, encoding: .utf8) else {
                        account.message = String(localized: "A Apple não devolveu o token de login.")
                        return
                    }
                    var name: String?
                    if let components = credential.fullName {
                        let text = PersonNameComponentsFormatter().string(from: components)
                        name = text.isEmpty ? nil : text
                    }
                    Task { await account.signInWithApple(identityToken: token, name: name) }
                case .failure(let error):
                    if (error as? ASAuthorizationError)?.code != .canceled {
                        account.message = String(localized: "Não consegui entrar com a Apple: \(error.localizedDescription)")
                    }
                }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            .frame(height: 46)
            }

            if account.googleEnabled || !account.appleEnabled {
                Button {
                    Task { await account.signInWithGoogle(using: webAuthenticationSession) }
                } label: {
                    Label("Entrar com Google", systemImage: "g.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.bordered)
            }

            if account.isWorking {
                ProgressView()
            }
            if let message = account.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(Brand.dangerText)
                    .multilineTextAlignment(.center)
            }
        }
        .task { await account.loadConfig() }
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

    private var isCoach: Bool { !(account.people?.alunos.isEmpty ?? true) }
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
                                Button { Task { await makeInvite("aluno") } } label: {
                                    Label("Convidar aluno(a)", systemImage: "figure.run")
                                }
                            } else {
                                Button { Task { await makeInvite("amigo") } } label: {
                                    Label("Convidar amigo(a)", systemImage: "person.2")
                                }
                                Button { Task { await makeInvite("professor") } } label: {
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
                                    Button { Task { await makeInvite("aluno") } } label: {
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
                AthleteProfileView(userID: s.id, title: String(localized: "Perfil de \(s.nome)"))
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
        List {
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
        .brandList()
    }

    private var peopleList: some View {
        List {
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
            if let list = people?.professores, !list.isEmpty {
                ForEach(list) { p in
                    personRow(p, subtitle: String(localized: "Monta e ajusta seus treinos"))
                        .swipeActions {
                            Button("Remover", role: .destructive) {
                                removing = RemovalRequest(id: p.id, name: p.nome, kind: "professor")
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

        Section {
            if let list = people?.amigos, !list.isEmpty {
                ForEach(list) { f in
                    personRow(f, subtitle: String(localized: "Trocam treinos"))
                        .swipeActions {
                            Button("Remover", role: .destructive) {
                                removing = RemovalRequest(id: f.id, name: f.nome, kind: "amigo")
                            }
                        }
                }
            } else {
                emptyCard(icon: "person.2.fill",
                          title: String(localized: "Treinar junto é mais fácil"),
                          text: String(localized: "Chame amigos para trocar treinos. Em breve: ver quem treinou hoje e fazer desafios juntos."),
                          button: String(localized: "Convidar amigo(a)")) {
                    Task { await makeInvite("amigo") }
                }
            }
        } header: {
            Text("Amigos")
        } footer: {
            if !(people?.amigos.isEmpty ?? true) {
                Text("Para mandar um treino: abra o treino e toque em “Enviar para…”.")
            }
        }
    }

    // MARK: Meus alunos

    @ViewBuilder
    private var studentSections: some View {
        let alunos = account.people?.alunos ?? []
        Section {
            let needing = alunos.filter { !(account.overview[$0.id]?.atencao.isEmpty ?? true) }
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
                (account.overview[$0.id]?.atencao.count ?? 0) > (account.overview[$1.id]?.atencao.count ?? 0)
            }
            ForEach(ordered) { s in
                NavigationLink(value: StudentRoute(student: s)) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.nome).font(.body.weight(.semibold))
                        if let o = account.overview[s.id] {
                            StudentWeekSummary(overview: o)
                        } else {
                            Text(studentSummary(s))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        // Ações rápidas para quem pede atenção (revisão de UX de 15/11, item 0.4).
                        if !(account.overview[s.id]?.atencao.isEmpty ?? true) {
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
                            .controlSize(.small)
                            .padding(.top, 2)
                        }
                    }
                }
                .swipeActions {
                    Button("Remover", role: .destructive) {
                        removing = RemovalRequest(id: s.id, name: s.nome, kind: "aluno")
                    }
                }
                .swipeActions(edge: .leading) {
                    Button {
                        noteFor = s
                    } label: {
                        Label("Recado", systemImage: "text.bubble.fill")
                    }
                    .tint(Brand.navy)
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
                        Text(account.myBrand?.nome.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Nome, logo e cor no cartão dos alunos"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "flag.fill")
                }
            }
            Button {
                Task { await makeInvite("aluno") }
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
            Text(p.nome).font(.body.weight(.semibold))
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private func studentSummary(_ s: Student) -> String {
        var parts = [String(localized: "\(s.proximos7Dias) treino(s) nos próximos 7 dias")]
        if s.proximos7Dias == 0 { parts.insert(String(localized: "Sem treino planejado"), at: 0) }
        if let days = Self.daysSince(s.ultimoFeito?.data), days >= 6 {
            parts.insert(String(localized: "Sem treinar há \(days) dias"), at: 0)
        }
        if let last = s.ultimoFeito {
            let day = last.data.map { String($0.split(separator: "-").reversed().prefix(2).joined(separator: "/")) } ?? ""
            parts.append(String(localized: "último feito: \(last.nome) \(day)"))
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

    private func removalText(_ r: RemovalRequest) -> String {
        switch r.kind {
        case String(localized: "aluno"): return String(localized: "Você deixa de ver e editar os treinos dessa pessoa.")
        case String(localized: "professor"): return String(localized: "Essa pessoa deixa de ver e editar seus treinos.")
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
                Text(invite.codigo)
                    .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                    .textSelection(.enabled)
                ShareLink(item: invite.texto) {
                    Label("Enviar convite", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(LimeButtonStyle())
                Text("Quem tem o app abre o link e aceita. Quem não tem pode digitar o código em Equipe → Tenho um código, ou aceitar pelo painel web.")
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

    struct Entry: Identifiable {
        let id: String
        let spec: WorkoutSpec
        let situacao: String?
        let realizado: Realizado?
    }

    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        List {
            Section {
                HStack {
                    Button {
                        shift(-7)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.borderless)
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
                    }
                    .buttonStyle(.borderless)
                }
            }

            if !healthShared {
                Section {
                    Text("\(student.nome) não compartilha com professores o que foi feito (app Saúde). Você vê e edita o planejado.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(Week.days(from: weekStart), id: \.self) { day in
                Section {
                    let list = entries.filter { e in e.spec.fullDate.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false }
                    if list.isEmpty {
                        Text("Descanso")
                            .foregroundStyle(.secondary)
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
                                Task { await delete(entry) }
                            } label: {
                                Label("Apagar", systemImage: "trash")
                            }
                        }
                        .swipeActions {
                            Button("Apagar", role: .destructive) { Task { await delete(entry) } }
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

            if let message = errorText ?? copied {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(errorText == nil ? Color.secondary : Brand.dangerText)
                }
            }
        }
        .brandList()
        .navigationTitle(student.nome)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    AthleteProfileView(userID: student.id, title: String(localized: "Perfil de \(student.nome)"))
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
        .sheet(item: $editor) { request in
            WorkoutEditorView(spec: request.spec, isNew: request.isNew,
                              context: String(localized: "Calendário de \(student.nome)")) { spec in
                Task { await save(spec) }
            }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 40)
                .onEnded { value in
                    if value.translation.width < -80 { shift(7) }
                    if value.translation.width > 80 { shift(-7) }
                }
        )
    }

    private func entryRow(_ entry: Entry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: Fmt.activityIcon(entry.spec.activity))
                .foregroundStyle(entry.spec.activity == .strength ? Brand.strengthText : Color.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.spec.name).font(.body.weight(.semibold))
                HStack(spacing: 6) {
                    if let d = entry.spec.fullDate, entry.spec.date?.hour != nil { Text(Fmt.time(d)) }
                    Text(Fmt.summary(entry.spec))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let situacao = entry.situacao {
                    Text(SyncStatus.label(forCode: situacao))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(situacao == "Feito" ? Brand.successText : situacao == "Não registrado" ? Brand.dangerText : Color.secondary)
                }
                if let realizado = entry.realizado, !realizado.text.isEmpty {
                    Label(realizado.text, systemImage: "heart.text.square.fill")
                        .font(.caption)
                        .foregroundStyle(Brand.successText)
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
            healthShared = calendar.saudeCompartilhada ?? true
            entries = calendar.treinos.compactMap { item in
                guard let uuid = UUID(uuidString: item.id.uppercased()), let spec = item.treino.spec(id: uuid) else { return nil }
                return Entry(id: item.id, spec: spec, situacao: item.situacao, realizado: item.realizado)
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save(_ spec: WorkoutSpec) async {
        do {
            try await ServerClient.putWorkout(spec, for: student.id)
            await load()
        } catch {
            errorText = String(localized: "Não salvei: \(error.localizedDescription)")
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
            Form {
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
                    Text(sent ? String(localized: "Enviado. \(student.nome) vê na aba Hoje.")
                         : String(localized: "\(student.nome) recebe como aviso na aba Hoje (e notificação, se ligada). Até 280 caracteres."))
                }
                if let errorText {
                    Section { Text(errorText).foregroundStyle(Brand.dangerText) }
                }
            }
            .navigationTitle("Recado para \(student.nome)")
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
            List {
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
                        Text(errorText).foregroundStyle(Brand.dangerText)
                    }
                }
            }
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
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Brand.onAccent)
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
