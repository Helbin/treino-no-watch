import SwiftUI

/// Tela de convite (revisão de UX de 15/11, item 0.8): abre pelo link `treinowatch://convite?codigo=…` ou por
/// Equipe → Tenho um código, antes mesmo de a pessoa ter conta. Mostra a marca da assessoria (quando um professor
/// convida um aluno), o que a outra pessoa vai poder fazer e o que depende de consentimento, e um botão só:
/// "Aceitar" (com conta) ou entrar com a Apple, que aceita sozinho logo depois do login.
struct InviteView: View {
    let code: String
    /// Fecha a tela; `true` quando o convite foi aceito.
    let onClose: (Bool) -> Void

    @Environment(AccountStore.self) private var account
    @State private var info: PublicInvite?
    @State private var logo: UIImage?
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var isAccepting = false
    @State private var accepted = false

    private var tint: Color { Color(hex: info?.marca?.cor) ?? Brand.navy }
    /// Texto do cabeçalho: escuro quando a cor da assessoria é clara.
    private var headerInk: Color {
        guard let hex = info?.marca?.cor, hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return .white }
        return BrandPalette.contrast(BrandPalette.hex(value), BrandPalette.hex(0xFFFFFF)) >= 3 ? .white : Brand.navy
    }
    private var inviter: String { info?.de.nome.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Alguém") }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 16) {
                    if isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
                    } else if accepted {
                        acceptedCard
                    } else if info != nil {
                        Text(title)
                            .font(.title2.weight(.black))
                            .fixedSize(horizontal: false, vertical: true)
                        permissions
                        actions
                    } else {
                        Label(errorText ?? String(localized: "Convite não encontrado, já usado ou expirado."),
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.headline)
                            .foregroundStyle(Brand.warningText)
                        Button("Fechar") { onClose(false) }
                            .buttonStyle(NavyButtonStyle())
                    }
                }
                .padding(20)
            }
        }
        .background(Color(.systemGroupedBackground))
        .ignoresSafeArea(edges: .top)
        .task { await load() }
        // Entrou pela Apple ou pelo Google nesta tela: aceita sozinho.
        .onChange(of: account.isSignedIn) { _, signedIn in
            if signedIn, info != nil, !accepted { Task { await accept() } }
        }
    }

    // MARK: Partes

    private var header: some View {
        VStack(spacing: 10) {
            Group {
                if let logo {
                    Image(uiImage: logo).resizable().scaledToFit().padding(8).background(.white)
                } else {
                    Text(verbatim: String((info?.marca?.nome ?? inviter).prefix(1)).uppercased())
                        .font(.system(size: 40, weight: .black, design: .rounded))
                        .foregroundStyle(tint)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white)
                }
            }
            .frame(width: 88, height: 88)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityHidden(true)
            Text(info?.marca?.nome.flatMap { $0.isEmpty ? nil : $0 } ?? info?.grupo ?? "Treino no Watch")
                .font(.title2.weight(.black))
                .foregroundStyle(headerInk)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 72)
        .padding(.bottom, 26)
        .padding(.horizontal, 20)
        .background(tint)
    }

    private var title: String {
        switch info?.tipo {
        case "aluno": return String(localized: "\(inviter) quer ser seu professor no Treino no Watch")
        case "professor": return String(localized: "\(inviter) quer você como professor(a) no Treino no Watch")
        case "grupo": return String(localized: "\(inviter) chamou você para o grupo “\(info?.grupo ?? "")”")
        default: return String(localized: "\(inviter) quer trocar treinos com você")
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch info?.tipo {
            case "aluno":
                item(String(localized: "Vai poder"), String(localized: "Montar e mudar os treinos do seu calendário (eles vão sozinhos para o relógio) e ver o seu perfil de atleta."), icon: "calendar.badge.checkmark")
                item(String(localized: "Só se você deixar"), String(localized: "Ver o que você fez no app Saúde e as lesões do seu perfil. Você escolhe depois de aceitar e pode mudar quando quiser."), icon: "hand.raised.fill")
            case "professor":
                item(String(localized: "Você vai poder"), String(localized: "Ver e editar os treinos e o perfil de atleta de \(inviter)."), icon: "calendar.badge.checkmark")
                item(String(localized: "Só se a pessoa deixar"), String(localized: "Ver o que ela fez no app Saúde e as lesões do perfil."), icon: "hand.raised.fill")
            case "grupo":
                item(String(localized: "No grupo"), String(localized: "Vocês veem o mural uns dos outros: quem treinou, com o nome do treino, e o que cada um escolher mostrar."), icon: "person.3.fill")
                item(String(localized: "Só se você deixar"), String(localized: "Você só aparece no mural se ligar “Aparecer no mural”. Frequência cardíaca, sono, lesões e percurso nunca vão ao mural."), icon: "hand.raised.fill")
            default:
                item(String(localized: "Vocês vão poder"), String(localized: "Mandar treinos um para o outro. Cada envio pede confirmação antes de entrar no calendário."), icon: "paperplane.fill")
            }
        }
        .brandCard()
    }

    private func item(_ title: String, _ text: String, icon: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(tint == Brand.navy ? Color.accentColor : tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.heavy))
                Text(text).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if account.isSignedIn {
            Button {
                Task { await accept() }
            } label: {
                if isAccepting { ProgressView().tint(Brand.navy) } else { Text("Aceitar") }
            }
            .buttonStyle(LimeButtonStyle())
            .disabled(isAccepting)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Entre para aceitar. É rápido e o convite é aceito logo em seguida.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                AccountSignInView()
            }
        }
        if let errorText {
            Text(errorText).font(.footnote).foregroundStyle(Brand.dangerText)
        }
        Button("Agora não") { onClose(false) }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 44)
        if let expires = info?.expiraEm {
            Text("Convite válido até \(Fmt.format(Date(timeIntervalSince1970: expires / 1000), "d/M")). Você pode desfazer a conexão quando quiser, na aba Equipe.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
    }

    private var acceptedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Pronto! Vocês estão conectados.", systemImage: "checkmark.circle.fill")
                .font(.title3.weight(.black))
                .foregroundStyle(Brand.successText)
            Text(info?.tipo == "aluno"
                 ? String(localized: "Os treinos que \(inviter) montar aparecem no seu calendário e vão sozinhos para o relógio.")
                 : String(localized: "A conexão já aparece na aba Equipe."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Continuar") { onClose(true) }
                .buttonStyle(LimeButtonStyle())
        }
    }

    // MARK: Ações

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            info = try await ServerClient.publicInvite(code)
        } catch {
            // Servidor antigo (sem a prévia pública): com conta, usa a prévia de antes, sem marca.
            if account.isSignedIn, let old = try? await account.previewInvite(code) {
                info = PublicInvite(tipo: old.tipo, de: .init(nome: old.de.nome), expiraEm: nil, marca: nil, texto: old.texto)
            } else {
                errorText = error.localizedDescription
            }
        }
        if info?.marca?.temLogo == true, let data = try? await ServerClient.publicInviteLogo(code) {
            logo = UIImage(data: data)
        }
    }

    private func accept() async {
        isAccepting = true
        defer { isAccepting = false }
        do {
            try await account.acceptInvite(code)
            await account.refreshTeam()
            errorText = nil
            withAnimation { accepted = true }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Código de convite como item de folha (`sheet(item:)`).
struct PendingInviteCode: Identifiable {
    let id: String
}
