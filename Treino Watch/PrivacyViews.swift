import SwiftUI

// MARK: - Explicação do app Saúde

/// Aparece uma vez, antes do pedido de acesso do sistema: diz o que o app lê, para quê e o que sai do iPhone.
struct HealthIntroView: View {
    @Environment(HealthStore.self) private var health
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "heart.text.square.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(.pink)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                    Text("Ligar o app Saúde?")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity)
                    Text("O SportOS Training pode ler no app Saúde os treinos que você fez (corridas e musculação): distância, tempo, ritmo, frequência cardíaca, calorias, cadência, potência, esforço, VO2 máx e a rota do GPS. Também lê o seu sono e os sinais de recuperação (frequência cardíaca de repouso, variabilidade da frequência cardíaca, respiração e temperatura do pulso durante o sono), para o plano aliviar quando você está cansado, e as medidas do corpo (idade, altura, peso e composição), que só saem do iPhone se você escolher incluí-las no perfil de atleta.")
                    VStack(alignment: .leading, spacing: 12) {
                        point("checkmark.circle", "Para quê", "Marcar o que foi feito no calendário e mostrar seu histórico.")
                        point("eye", "Grava só o que você gravar", "O app só escreve no app Saúde as corridas que você gravar pelo iPhone. O resto é leitura.")
                        point("iphone", "Fica no iPhone", "A rota e os gráficos nunca saem do aparelho. Sem conta, nada sai daqui. Com conta, só um resumo vai ao servidor, e só se você autorizar em Você → Ajustes → Conta e privacidade → Privacidade.")
                        point("slider.horizontal.3", "Você decide", "Na próxima tela, escolha o que liberar. Dá para mudar depois em Ajustes do iPhone → Saúde → Acesso a Dados.")
                    }
                    .padding()
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button {
                        Task {
                            await health.allowAndLoad()
                            dismiss()
                        }
                    } label: {
                        Text("Continuar")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("Agora não") {
                        health.dismissIntro()
                        dismiss()
                    }
                }
                .padding()
                .background(.bar)
            }
            .interactiveDismissDisabled()
        }
    }

    private func point(_ icon: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Seus dados (LGPD)

/// "Baixar meus dados": gera o arquivo com tudo o que o servidor guarda da conta e abre o compartilhamento.
struct ExportDataRow: View {
    @State private var fileURL: URL?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        Group {
            Button {
                Task { await export() }
            } label: {
                HStack {
                    Label("Baixar meus dados", systemImage: "square.and.arrow.down")
                    if working { Spacer(); ProgressView() }
                }
            }
            .disabled(working)
            if let fileURL {
                ShareLink(item: fileURL) {
                    Label("Salvar ou enviar o arquivo", systemImage: "square.and.arrow.up")
                }
            }
            if let error {
                ErrorNote(text: error).errorRow()
            }
        }
    }

    private func export() async {
        working = true
        defer { working = false }
        do {
            let data = try await ServerClient.exportData()
            let name = "sportos-training-dados-\(Fmt.format(Date(), "yyyy-MM-dd")).json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            fileURL = url
            error = nil
        } catch {
            self.error = String(localized: "Não consegui gerar o arquivo: \(error.localizedDescription)")
        }
    }
}

/// "Atividade da conta": logins, mudanças de privacidade e acessos de professores e do Claude aos seus dados.
struct AccountActivityView: View {
    @State private var items: [ActivityItem] = []
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        List { Group {
            Section {
                if !loaded {
                    ProgressView()
                } else if let error {
                    ErrorNote(text: error).errorRow()
                } else if items.isEmpty {
                    Text("Nada registrado ainda.").foregroundStyle(.secondary)
                } else {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(item.who) · \(item.what)")
                                .font(.subheadline)
                            if let detalhe = item.detail, !detalhe.isEmpty {
                                Text(detalhe).font(.caption).foregroundStyle(.secondary)
                            }
                            Text([item.date.map { Fmt.format($0, "d/M/yyyy HH:mm") }, item.channel].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            } footer: {
                Text("Fica registrado por 1 ano: logins, mudanças de privacidade, conexões e cada vez que um professor, uma organização ou o Claude vê seu calendário, perfil ou dados de saúde.")
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Atividade da conta")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            items = try await ServerClient.activity()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }
}


extension ActivityItem {
    /// Quem fez: a própria pessoa, o Claude dela, um professor ou alguém de uma organização.
    var who: String {
        if via == "ASSISTANT", self.`self` || actorName == nil { return String(localized: "Seu Claude") }
        if self.`self` { return String(localized: "Você") }
        let parts = [actorName, tenantName].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? String(localized: "Sistema") : parts.joined(separator: " · ")
    }

    /// O que foi feito, a partir do código que o servidor manda.
    var what: String {
        switch action {
        case "login": return String(localized: "Entrou na conta")
        case "calendar.viewed": return String(localized: "Viu o calendário")
        case "calendar.viewed_with_health": return String(localized: "Viu o calendário com o que foi feito")
        case "activities.viewed": return String(localized: "Viu os treinos realizados")
        case "profile.viewed": return String(localized: "Viu o perfil de atleta")
        case "profile.viewed_with_health": return String(localized: "Viu o perfil de atleta com os dados de saúde")
        case "profile.body_shared": return String(localized: "Medidas do corpo incluídas no perfil")
        case "profile.body_removed": return String(localized: "Medidas do corpo retiradas do perfil")
        case "training.updated": return String(localized: "Alterou o calendário ou o perfil")
        case "training.read": return String(localized: "Consultou os dados de treino")
        case "consent.changed": return String(localized: "Mudou a privacidade")
        case "data.exported": return String(localized: "Baixou os dados da conta")
        case "data.purged": return String(localized: "Dados de saúde apagados do servidor")
        case "connection.created": return String(localized: "Nova conexão")
        case "connection.removed": return String(localized: "Conexão desfeita")
        case "connector.authorized": return String(localized: "Claude conectado à conta")
        case "connector.revoked": return String(localized: "Conexão do Claude encerrada")
        default: return action
        }
    }

    var channel: String? {
        switch via {
        case "APP": return String(localized: "pelo app")
        case "WEB": return String(localized: "pelo site")
        case "ASSISTANT": return String(localized: "pelo Claude")
        default: return nil
        }
    }
}
