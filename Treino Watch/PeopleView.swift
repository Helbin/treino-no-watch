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
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .task { await account.loadConfig() }
    }
}

// MARK: - Aba Pessoas

/// Aba "Pessoas": alunos (calendário que você edita), professores (editam o seu) e amigos (trocam treinos).
struct PeopleView: View {
    @Environment(AccountStore.self) private var account

    @State private var invite: Invite?
    @State private var askCode = false
    @State private var codeText = ""
    @State private var preview: PendingInvitePreview?
    @State private var removing: RemovalRequest?
    @State private var showAllStudents = false
    @State private var errorText: String?

    struct PendingInvitePreview: Identifiable {
        let id: String
        let info: InvitePreview
    }

    struct RemovalRequest: Identifiable {
        let id: String
        let name: String
        let kind: String
    }

    var body: some View {
        NavigationStack {
            Group {
                if account.isSignedIn {
                    peopleList
                } else {
                    signedOut
                }
            }
            .navigationTitle("Turma")
            .toolbar {
                if account.isSignedIn {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button { Task { await makeInvite("aluno") } } label: {
                                Label("Convidar aluno(a)", systemImage: "figure.run")
                            }
                            Button { Task { await makeInvite("professor") } } label: {
                                Label("Convidar professor(a)", systemImage: "person.badge.shield.checkmark")
                            }
                            Button { Task { await makeInvite("amigo") } } label: {
                                Label("Convidar amigo(a)", systemImage: "person.2")
                            }
                            Divider()
                            Button {
                                codeText = ""
                                askCode = true
                            } label: {
                                Label("Tenho um código", systemImage: "number")
                            }
                        } label: {
                            Label("Convidar", systemImage: "person.badge.plus")
                        }
                    }
                }
            }
            .sheet(item: $invite) { InviteSheet(invite: $0) }
            .alert("Código do convite", isPresented: $askCode) {
                TextField("ABCD-2345", text: $codeText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Ver convite") { Task { await loadPreview(codeText) } }
                Button("Cancelar", role: .cancel) {}
            }
            .alert("Convite", isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } }),
                   presenting: preview) { p in
                Button("Aceitar") { Task { await accept(p.id) } }
                Button("Agora não", role: .cancel) {}
            } message: { p in
                Text(p.info.texto)
            }
            .confirmationDialog("Remover \(removing?.name ?? "")?",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { r in
                Button("Remover", role: .destructive) { Task { await remove(r) } }
            } message: { r in
                Text(removalText(r))
            }
            .onChange(of: account.pendingInvite, initial: true) {
                guard let code = account.pendingInvite, account.isSignedIn else { return }
                account.pendingInvite = nil
                Task { await loadPreview(code) }
            }
            .onChange(of: account.isSignedIn) {
                if account.isSignedIn, let code = account.pendingInvite {
                    account.pendingInvite = nil
                    Task { await loadPreview(code) }
                }
            }
        }
    }

    private var signedOut: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Treine com outras pessoas")
                        .font(.headline)
                    Text("Com uma conta, seu professor acompanha e edita seus treinos, você acompanha seus alunos e troca treinos com amigos. O calendário fica salvo na nuvem e o Claude pode mandar treinos para o app.")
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
            if account.pendingInvite != nil {
                Section {
                    Label("Você abriu um convite. Entre para aceitá-lo.", systemImage: "envelope.open")
                }
            }
        }
        .brandList()
    }

    private var peopleList: some View {
        List {
            let people = account.people
            Section {
                if let alunos = people?.alunos, !alunos.isEmpty {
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
                                .foregroundStyle(.green)
                        }
                    }
                    // Quem tem mais pendências primeiro. Sem a visão geral (servidor antigo), mostra todos.
                    let ordered = (account.overview.isEmpty || showAllStudents ? alunos : needing).sorted {
                        (account.overview[$0.id]?.atencao.count ?? 0) > (account.overview[$1.id]?.atencao.count ?? 0)
                    }
                    ForEach(ordered) { s in
                        NavigationLink {
                            StudentCalendarView(student: s)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.nome).font(.body.weight(.semibold))
                                if let o = account.overview[s.id] {
                                    StudentWeekSummary(overview: o)
                                } else {
                                    Text(studentSummary(s))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Remover", role: .destructive) {
                                removing = RemovalRequest(id: s.id, name: s.nome, kind: "aluno")
                            }
                        }
                    }
                } else {
                    emptyRow(String(localized: "Nenhum aluno. Convide pelo botão no canto superior."))
                }
            } header: {
                Text("Meus alunos")
            } footer: {
                Text("Você vê e edita o calendário dos alunos. As mudanças chegam ao relógio deles na próxima sincronização.")
            }

            if !(people?.alunos.isEmpty ?? true) {
                BrandEditorSection()
            }

            Section {
                if let list = people?.professores, !list.isEmpty {
                    ForEach(list) { p in
                        personRow(p, subtitle: String(localized: "Vê e edita seus treinos"))
                            .swipeActions {
                                Button("Remover", role: .destructive) {
                                    removing = RemovalRequest(id: p.id, name: p.nome, kind: "professor")
                                }
                            }
                    }
                } else {
                    emptyRow(String(localized: "Nenhum professor."))
                }
            } header: {
                Text("Meus professores")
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
                    emptyRow(String(localized: "Nenhum amigo."))
                }
            } header: {
                Text("Amigos")
            } footer: {
                Text("Para mandar um treino: abra o treino e toque em “Enviar para…”.")
            }

            if let errorText {
                Section {
                    Text(errorText)
                        .foregroundStyle(.red)
                }
            }
        }
        .brandList()
        .refreshable { await account.refresh() }
        .task { await account.refresh() }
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

    private func loadPreview(_ code: String) async {
        let clean = code.uppercased().filter { $0.isLetter || $0.isNumber }
        guard !clean.isEmpty else { return }
        do {
            preview = PendingInvitePreview(id: clean, info: try await account.previewInvite(clean))
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func accept(_ code: String) async {
        do {
            try await account.acceptInvite(code)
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
private struct InviteSheet: View {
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
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                Text("Quem tem o app abre o link e aceita. Quem não tem pode digitar o código em Turma → Tenho um código, ou aceitar pelo painel web.")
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
    @Environment(PlanStore.self) private var store

    @State private var weekStart = Week.start(of: Date())
    @State private var entries: [Entry] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var editor: EditorRequest?
    @State private var copied: String?
    @State private var healthShared = true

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
                        .foregroundStyle(errorText == nil ? Color.secondary : Color.red)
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
                .foregroundStyle(entry.spec.activity == .strength ? Color.purple : Color.accentColor)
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
                        .foregroundStyle(situacao == "Feito" ? Color.green : situacao == "Não registrado" ? Color.red : Color.secondary)
                }
                if let realizado = entry.realizado, !realizado.text.isEmpty {
                    Label(realizado.text, systemImage: "heart.text.square.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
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
                        Text("Entre na sua conta (aba Turma ou Você → Ajustes) para mandar treinos a alunos, professores e amigos.")
                            .foregroundStyle(.secondary)
                    }
                } else if account.contacts.isEmpty {
                    Section {
                        Text("Você ainda não está conectado a ninguém. Convide pela aba Turma.")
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
                        Text(errorText).foregroundStyle(.red)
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
                    .foregroundStyle(.green)
            } else if working == contact.id {
                ProgressView()
            } else {
                if contact.role == .student {
                    Button("Agendar") { Task { await run(contact, schedule: true) } }
                        .buttonStyle(.bordered)
                }
                Button("Enviar") { Task { await run(contact, schedule: false) } }
                    .buttonStyle(.borderedProminent)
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
