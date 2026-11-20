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
    @State private var info: InvitePreview?
    /// Convite de organização: o que ela pode ver, por categoria. Tudo desligado até a pessoa ligar.
    @State private var shareDone = false
    @State private var shareHealth = false
    @State private var adult = false
    @State private var logo: UIImage?
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var isAccepting = false
    @State private var accepted = false

    private var tint: Color { Color(hex: info?.brand?.color) ?? Brand.ink }
    /// Texto do cabeçalho: escuro quando a cor da assessoria é clara.
    private var headerInk: Color {
        guard let hex = info?.brand?.color, hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return .white }
        return BrandPalette.contrast(BrandPalette.hex(value), BrandPalette.hex(0xFFFFFF)) >= 3 ? .white : Brand.ink
    }
    private var inviter: String { info?.from.name.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Alguém") }
    private var organization: String { info?.organization?.name ?? "" }
    private var isOrganization: Bool { info?.kind == "ORGANIZATION" }
    /// Ligar uma permissão exige a declaração de idade (uma vez por conta).
    private var needsAge: Bool { isOrganization && (shareDone || shareHealth) && account.needsAgeConfirmation }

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
                            .buttonStyle(InkButtonStyle())
                    }
                }
                .padding(20)
            }
        }
        .background(Brand.background)
        .ignoresSafeArea(edges: .top)
        .task { await load() }
        // Entrou nesta tela: aceita sozinho. Convite de organização espera a pessoa escolher o que compartilha.
        .onChange(of: account.isSignedIn) { _, signedIn in
            guard signedIn, info != nil, !accepted else { return }
            Task {
                if isOrganization { await load() } else { await accept() }
            }
        }
    }

    // MARK: Partes

    private var header: some View {
        VStack(spacing: 10) {
            Group {
                if let logo {
                    Image(uiImage: logo).resizable().scaledToFit().padding(8).background(.white)
                } else {
                    Text(verbatim: String((info?.brand?.name ?? inviter).prefix(1)).uppercased())
                        .font(.system(size: 40, weight: .black))
                        .foregroundStyle(tint)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white)
                }
            }
            .frame(width: 88, height: 88)
            .clipShape(RoundedRectangle(cornerRadius: Brand.corner, style: .continuous))
            .accessibilityHidden(true)
            Text(info?.brand?.name.flatMap { $0.isEmpty ? nil : $0 } ?? info?.organization?.name ?? info?.group ?? "SportOS Training")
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
        switch info?.kind {
        case "ATHLETE": return String(localized: "\(inviter) quer ser seu professor no SportOS Training")
        case "COACH": return String(localized: "\(inviter) quer você como professor(a) no SportOS Training")
        case "GROUP": return String(localized: "\(inviter) chamou você para o grupo “\(info?.group ?? "")”")
        case "ORGANIZATION": return String(localized: "\(organization) quer passar seus treinos pelo SportOS Training")
        default: return String(localized: "\(inviter) quer trocar treinos com você")
        }
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch info?.kind {
            case "ORGANIZATION":
                item(String(localized: "Vai poder"), String(localized: "Montar e mudar os treinos que ela prescrever no seu calendário (eles vão sozinhos para o relógio) e ver o seu perfil de atleta, sem os dados de saúde."), icon: "calendar.badge.checkmark")
                item(String(localized: "Só se você deixar"), String(localized: "Escolha abaixo o que \(organization) pode ver. Está tudo desligado; você pode mudar quando quiser em Você → Ajustes → Conta e privacidade."), icon: "hand.raised.fill")
                Toggle("Treinos realizados", isOn: $shareDone)
                    .tint(Color.accentColor)
                if info?.hasOtherCoaches == true {
                    Text("Se você liberar, a \(organization) recebe os dados de tudo o que você treinar, inclusive treinos de outros treinadores. Ela não vê o que os outros prescreveram.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Toggle("Lesões, restrições e medidas", isOn: $shareHealth)
                    .tint(Color.accentColor)
                if needsAge {
                    Toggle("Tenho 18 anos ou mais, ou tenho autorização do meu responsável legal", isOn: $adult)
                        .font(.subheadline)
                        .tint(Color.accentColor)
                }
            case "ATHLETE":
                item(String(localized: "Vai poder"), String(localized: "Montar e mudar os treinos do seu calendário (eles vão sozinhos para o relógio) e ver o seu perfil de atleta."), icon: "calendar.badge.checkmark")
                item(String(localized: "Só se você deixar"), String(localized: "Ver o que você fez no app Saúde e as lesões do seu perfil. Você escolhe depois de aceitar e pode mudar quando quiser."), icon: "hand.raised.fill")
            case "COACH":
                item(String(localized: "Você vai poder"), String(localized: "Ver e editar os treinos e o perfil de atleta de \(inviter)."), icon: "calendar.badge.checkmark")
                item(String(localized: "Só se a pessoa deixar"), String(localized: "Ver o que ela fez no app Saúde e as lesões do perfil."), icon: "hand.raised.fill")
            case "GROUP":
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
                .foregroundStyle(tint == Brand.ink ? Color.accentColor : tint)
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
                if isAccepting { ProgressView().tint(Brand.ink) } else { Text("Aceitar") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isAccepting || (needsAge && !adult))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Entre para aceitar. É rápido e o convite é aceito logo em seguida.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                AccountSignInView()
            }
        }
        if let errorText {
            ErrorNote(text: errorText)
        }
        Button("Agora não") { onClose(false) }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 44)
        if let expires = info?.expiresAt.flatMap({ ISO8601DateFormatter.parse($0) }) {
            Text("Convite válido até \(Fmt.format(expires, "d/M")). Você pode desfazer a conexão quando quiser, na aba Equipe.")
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
            Text(info?.kind == "ATHLETE" || isOrganization
                 ? String(localized: "Os treinos que \(isOrganization ? organization : inviter) montar aparecem no seu calendário, com o nome de quem prescreveu, e vão sozinhos para o relógio.")
                 : String(localized: "A conexão já aparece na aba Equipe."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Continuar") { onClose(true) }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    // MARK: Ações

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            // Com conta, a prévia diz também se a pessoa já tem outro treinador (só um sim ou não).
            if account.isSignedIn, let mine = try? await account.previewInvite(code) {
                info = mine
            } else {
                info = try await ServerClient.publicInvite(code)
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        if info?.brand?.hasLogo == true, let data = try? await ServerClient.publicInviteLogo(code) {
            logo = UIImage(data: data)
        }
    }

    private func accept() async {
        isAccepting = true
        defer { isAccepting = false }
        do {
            var grants: [Grant] = []
            if isOrganization, let id = info?.organization?.id {
                if needsAge { await account.setGrants([], confirmAge: true) }
                grants = [Grant(granteeType: Grant.tenant, granteeId: id, category: Grant.trainingDone, granted: shareDone),
                          Grant(granteeType: Grant.tenant, granteeId: id, category: Grant.healthProfile, granted: shareHealth)]
            }
            try await account.acceptInvite(code, grants: grants)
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
