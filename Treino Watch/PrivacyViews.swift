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
                    Text("O Treino no Watch pode ler no app Saúde os treinos que você fez (corridas e musculação): distância, tempo, ritmo, frequência cardíaca, calorias, cadência, potência, VO2 máx e a rota do GPS. Também lê quanto você dormiu, para comparar com o seu normal, e as medidas do corpo (idade, altura, peso e composição), que só saem do iPhone se você escolher incluí-las no perfil de atleta.")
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
                        Text("Continuar").frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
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
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func export() async {
        working = true
        defer { working = false }
        do {
            let data = try await ServerClient.exportData()
            let name = "treino-no-watch-dados-\(Fmt.format(Date(), "yyyy-MM-dd")).json"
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
        List {
            Section {
                if !loaded {
                    ProgressView()
                } else if let error {
                    Text(error).foregroundStyle(.red)
                } else if items.isEmpty {
                    Text("Nada registrado ainda.").foregroundStyle(.secondary)
                } else {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(item.quem) · \(item.acao)")
                                .font(.subheadline)
                            if let detalhe = item.detalhe {
                                Text(detalhe).font(.caption).foregroundStyle(.secondary)
                            }
                            Text([item.date.map { Fmt.format($0, "d/M/yyyy HH:mm") }, item.via].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            } footer: {
                Text("Fica registrado por 1 ano: logins, mudanças de privacidade, conexões e cada vez que um professor ou o Claude vê seu calendário, perfil ou dados de saúde.")
            }
        }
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
