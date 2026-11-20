import SwiftUI

// Aba Equipe, onda 1 da revisão de UX (15/11): mural com "treinou hoje", aplausos e grupos de amigos.
// Regras (decisão do Helbert, seção 9.2 da revisão):
// - automático: só "treinou hoje" e o nome do treino, para quem ligou "Aparecer no mural";
// - números, recorde ou medalha: só quando a pessoa escolhe "Mostrar no mural" no resumo do treino;
// - frequência cardíaca, sono, lesões e percurso nunca vão ao mural; desligar apaga as publicações na hora.

/// Mural da equipe: publicações dos amigos e das pessoas dos grupos (últimos 14 dias).
struct MuralSection: View {
    @Environment(AccountStore.self) private var account
    @State private var turningOn = false
    @State private var confirmLeave = false

    var body: some View {
        Section {
            if !account.consents.feed {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Aparecer no mural", systemImage: "megaphone.fill")
                        .font(.headline.weight(.heavy))
                    Text("Seus amigos e as pessoas dos seus grupos veem quando você treinou, com o nome do treino. Números, recordes e medalhas só aparecem quando você escolher mostrar. Frequência cardíaca, sono, lesões e percurso nunca vão ao mural.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        Task {
                            turningOn = true
                            await account.setMural(true)
                            turningOn = false
                        }
                    } label: {
                        if turningOn { ProgressView() } else { Text("Ligar") }
                    }
                    .buttonStyle(.bordered)
                    .font(.subheadline.weight(.heavy))
                }
                .padding(.vertical, 6)
            }
            if let posts = account.team?.feed, !posts.isEmpty {
                ForEach(posts) { post in
                    FeedRow(post: post)
                        .swipeActions {
                            if post.mine {
                                Button("Apagar", role: .destructive) {
                                    Task {
                                        try? await ServerClient.deletePost(post.id)
                                        await account.refreshTeam()
                                    }
                                }
                            }
                        }
                }
            } else if account.team != nil {
                Text("Nada nos últimos 14 dias. Quando seus amigos e grupos treinarem, aparece aqui.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Mural")
        } footer: {
            if account.consents.feed {
                Button("Você aparece no mural. Parar de aparecer") {
                    confirmLeave = true
                }
                .font(.footnote)
                .frame(minHeight: 44)
            }
        }
        .confirmationDialog("Parar de aparecer no mural?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Parar e apagar minhas publicações", role: .destructive) {
                Task { await account.setMural(false) }
            }
            Button("Continuar no mural", role: .cancel) {}
        } message: {
            Text("Suas publicações somem do mural na hora, para todo mundo. Você continua vendo as dos outros.")
        }
    }
}

/// Uma publicação: quem, o quê, quando e o aplauso.
struct FeedRow: View {
    @Environment(AccountStore.self) private var account
    @State var post: FeedPost

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: String(post.author.name.prefix(1)).uppercased())
                .font(.headline.weight(.black))
                .foregroundStyle(Brand.ink)
                .frame(width: 40, height: 40)
                .background(post.mine ? Brand.primary : Brand.aqua, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(post.mine ? String(localized: "Você treinou") : String(localized: "\(firstName) treinou"))
                    .font(.subheadline.weight(.heavy))
                Text(post.title)
                    .font(.subheadline)
                if let detail = post.detail {
                    Text(detail)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Text(post.date ?? Date(), format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        Task { await toggle() }
                    } label: {
                        Label(post.applause > 0 ? "\(post.applause)" : String(localized: "Aplaudir"),
                              systemImage: post.applauded ? "hands.clap.fill" : "hands.clap")
                            .font(.footnote.weight(.heavy))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .foregroundStyle(post.applauded ? Brand.ink : .primary)
                            .background(post.applauded ? Brand.primary : Brand.fill, in: Capsule())
                    }
                    .buttonStyle(.borderless)
                    .disabled(post.mine)
                    .accessibilityLabel(post.applauded ? String(localized: "Tirar aplauso") : String(localized: "Aplaudir"))
                    .sensoryFeedback(.success, trigger: post.applauded)
                    .accessibilityValue(String(localized: "\(post.applause) aplausos"))
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
    }

    private var firstName: String {
        post.author.name.split(separator: " ").first.map(String.init) ?? post.author.name
    }

    private func toggle() async {
        // Muda na hora e confirma com o servidor.
        let before = post
        post.applauded.toggle()
        post.applause += post.applauded ? 1 : -1
        do {
            let now = try await ServerClient.applaud(post.id)
            if now != post.applauded { post = before }
        } catch {
            post = before
        }
    }
}

/// Grupos de que a pessoa participa, e o botão de criar um.
struct GroupsSection: View {
    @Environment(AccountStore.self) private var account
    @State private var creating = false
    @State private var name = ""
    @State private var errorText: String?

    var body: some View {
        Section {
            ForEach(account.team?.groups ?? []) { group in
                NavigationLink {
                    GroupDetailView(group: group)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.name).font(.body.weight(.semibold))
                        Text(group.members == 1 ? String(localized: "Só você, por enquanto") : String(localized: "\(group.members) pessoas"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Button {
                name = ""
                creating = true
            } label: {
                Label("Criar grupo", systemImage: "plus.circle.fill")
            }
            if let errorText {
                ErrorNote(text: errorText).errorRow()
            }
        } header: {
            Text("Grupos")
        } footer: {
            if (account.team?.groups ?? []).isEmpty {
                Text("Um grupo junta várias pessoas no mesmo mural: a turma do treino de domingo, os colegas da prova. Crie e mande o convite.")
            }
        }
        .alert("Novo grupo", isPresented: $creating) {
            TextField("Nome do grupo", text: $name)
            Button("Criar") { Task { await create() } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func create() async {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        do {
            _ = try await ServerClient.createGroup(clean)
            errorText = nil
            await account.refreshTeam()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Um grupo: pessoas, convite e sair.
struct GroupDetailView: View {
    let group: TeamGroup
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var detail: GroupDetail?
    @State private var invite: Invite?
    @State private var confirmLeave = false
    @State private var errorText: String?

    var body: some View {
        List { Group {
            Section {
                Button {
                    Task { await makeInvite() }
                } label: {
                    Label("Convidar para o grupo", systemImage: "person.badge.plus")
                }
            } footer: {
                Text("O convite vale 7 dias e serve para quantas pessoas você mandar.")
            }
            Section {
                ForEach(detail?.members ?? []) { member in
                    HStack {
                        Text(member.name)
                        Spacer()
                        if member.isOwner {
                            Text("criou o grupo").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Pessoas")
            }
            if let errorText {
                Section { ErrorNote(text: errorText).errorRow() }
            }
            Section {
                Button("Sair do grupo", role: .destructive) { confirmLeave = true }
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .brandList()
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { detail = try? await ServerClient.group(group.id) }
        .refreshable { detail = try? await ServerClient.group(group.id) }
        .sheet(item: $invite) { InviteSheet(invite: $0) }
        .confirmationDialog("Sair de “\(group.name)”?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await leave() } }
        } message: {
            Text("Você deixa de ver o mural do grupo e as pessoas dele deixam de ver o seu (a menos que sejam seus amigos).")
        }
    }

    private func makeInvite() async {
        do {
            invite = try await ServerClient.groupInvite(group.id)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func leave() async {
        do {
            try await ServerClient.leaveGroup(group.id)
            await account.refreshTeam()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// "Mostrar no mural" no resumo do treino: a pessoa escolhe o que vai junto.
struct ShareToTeamSheet: View {
    let ref: String
    let title: String
    let numbers: String?
    let record: String?
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var includeNumbers = true
    @State private var includeRecord = true
    @State private var sending = false
    @State private var errorText: String?

    private var detail: String? {
        let parts = [includeNumbers ? numbers : nil, includeRecord ? record : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                if !account.isSignedIn {
                    Section {
                        Text("Entre na sua conta (aba Equipe) para usar o mural.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Você treinou").font(.subheadline.weight(.heavy))
                            Text(title).font(.subheadline)
                            if let detail {
                                Text(detail).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Como vai aparecer")
                    }
                    Section {
                        if numbers != nil { Toggle("Distância e tempo", isOn: $includeNumbers) }
                        if record != nil { Toggle("Recorde", isOn: $includeRecord) }
                    } footer: {
                        Text(account.consents.feed
                             ? String(localized: "Seus amigos e as pessoas dos seus grupos veem. Frequência cardíaca e percurso nunca vão ao mural.")
                             : String(localized: "Publicar liga “Aparecer no mural”: seus amigos e as pessoas dos seus grupos passam a ver quando você treina, com o nome do treino. Desligue quando quiser na aba Equipe."))
                    }
                    if let errorText {
                        Section { ErrorNote(text: errorText).errorRow() }
                    }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .navigationTitle("Mostrar no mural")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await publish() }
                    } label: {
                        if sending { ProgressView() } else { Text("Publicar") }
                    }
                    .disabled(!account.isSignedIn || sending)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func publish() async {
        sending = true
        defer { sending = false }
        if !account.consents.feed { await account.setMural(true) }
        do {
            try await ServerClient.postToFeed(kind: "SHARED", ref: ref, title: title, detail: detail)
            MuralSync.markPosted(ref)
            await account.refreshTeam()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// "Treinou hoje" automático: com o mural ligado, cada treino das últimas 36 horas vira uma publicação
/// com o nome do treino do plano (ou o tipo do treino), uma vez só.
enum MuralSync {
    private static let postedKey = "muralPublicados"

    static func markPosted(_ ref: String) {
        var posted = Set(UserDefaults.standard.stringArray(forKey: postedKey) ?? [])
        posted.insert(ref)
        UserDefaults.standard.set(Array(posted.suffix(200)), forKey: postedKey)
    }

    static func publishRecent(health: HealthStore, store: PlanStore, account: AccountStore) async {
        guard account.isSignedIn, account.consents.feed else { return }
        let posted = Set(UserDefaults.standard.stringArray(forKey: postedKey) ?? [])
        let since = Date().addingTimeInterval(-36 * 3600)
        let recent = health.entries.filter { $0.activity != nil && $0.start > since && !posted.contains($0.id.uuidString) }
        guard !recent.isEmpty else { return }
        for entry in recent {
            let spec = store.workouts.first { health.match(for: $0)?.id == entry.id }
            do {
                try await ServerClient.postToFeed(kind: "TRAINED", ref: entry.id.uuidString,
                                                   title: spec?.name ?? entry.typeName, detail: nil)
                markPosted(entry.id.uuidString)
            } catch {
                return // tenta de novo na próxima abertura
            }
        }
        await account.refreshTeam()
    }
}
