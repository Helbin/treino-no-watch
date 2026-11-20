import SwiftUI

/// Como a pessoa grava os treinos. Decide qual botão aparece em destaque no cartão do treino.
/// O valor gravado fica fixo em português; na tela use `title`.
enum TrainingDevice: String, CaseIterable, Identifiable {
    case appleWatch = "relogio"
    case phone = "celular"
    case otherWatch = "outro"

    static let key = "comoTreina"

    var id: String { rawValue }

    /// Nil enquanto a pessoa não respondeu: o app se comporta como sempre (Apple Watch em destaque).
    static var current: TrainingDevice? {
        TrainingDevice(rawValue: UserDefaults.standard.string(forKey: key) ?? "")
    }

    /// Sem Apple Watch, o treino é gravado e guiado pelo iPhone.
    var usesPhone: Bool { self != .appleWatch }

    var title: String {
        switch self {
        case .appleWatch: return String(localized: "Apple Watch")
        case .phone: return String(localized: "Só o celular")
        case .otherWatch: return String(localized: "Outro relógio")
        }
    }

    var subtitle: String {
        switch self {
        case .appleWatch: return String(localized: "Os treinos vão para o relógio, com alertas de ritmo")
        case .phone: return String(localized: "O iPhone grava a corrida e guia o treino por voz")
        case .otherWatch: return String(localized: "Coros, Amazfit, Huawei, Xiaomi, Garmin, Samsung")
        }
    }
}

/// O que o app faz com cada marca de relógio e como ligar a sincronização com o app Saúde.
struct WatchConnectView: View {
    struct Brand: Identifiable {
        let name: String
        /// O treino do plano chega ao relógio.
        let receives: Bool
        let steps: [String]
        var id: String { name }
    }

    static let brands: [Brand] = [
        Brand(name: "Apple Watch", receives: true, steps: [
            String(localized: "Não precisa ligar nada: os treinos vão sozinhos para o app Exercício do relógio."),
            String(localized: "O que você faz no relógio volta pelo app Saúde."),
        ]),
        Brand(name: "Coros", receives: false, steps: [
            String(localized: "No app COROS: Perfil → Configurações → Aplicativos de terceiros → Apple Saúde."),
            String(localized: "Ligue o envio de treinos (exercícios)."),
        ]),
        Brand(name: "Amazfit", receives: false, steps: [
            String(localized: "No app Zepp: Perfil → Adicionar contas → Apple Saúde."),
            String(localized: "Ligue o envio de exercícios."),
        ]),
        Brand(name: "Huawei", receives: false, steps: [
            String(localized: "No app Huawei Health: Eu → Gerenciamento de privacidade → Apple Saúde."),
            String(localized: "Ligue o compartilhamento de exercícios."),
        ]),
        Brand(name: "Xiaomi", receives: false, steps: [
            String(localized: "No app Mi Fitness: Perfil → Apple Saúde (ou Contas de terceiros)."),
            String(localized: "Ligue a sincronização de exercícios."),
        ]),
    ]

    var body: some View {
        Form { Group {
            Section {
                Text("O app lê os treinos feitos com qualquer relógio que grave no app Saúde do iPhone. O envio do treino do plano para o relógio, hoje, só existe no Apple Watch; nas outras marcas o iPhone guia por voz.")
                    .font(.subheadline)
            }
            ForEach(Self.brands) { brand in
                Section {
                    HStack(spacing: 6) {
                        tag(String(localized: "Lê os treinos feitos"), AppBrand.successSoft)
                        tag(brand.receives ? String(localized: "Recebe os treinos") : String(localized: "Treino guiado pelo iPhone"),
                            brand.receives ? AppBrand.successSoft : AppBrand.warningSoft)
                    }
                    ForEach(Array(brand.steps.enumerated()), id: \.offset) { index, step in
                        Label {
                            Text(step)
                        } icon: {
                            Text(verbatim: "\(index + 1)").font(.subheadline.weight(.heavy)).foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                } header: {
                    Text(verbatim: brand.name)
                }
            }
            Section {
                Text("Depois de ligar, grave um treino no relógio e abra este app: ele aparece em Evolução em alguns minutos. Os nomes dos menus mudam entre versões dos apps; procure por \"Apple Saúde\" ou \"Apple Health\".")
                Text("Para seguir as etapas de um treino do plano, abra o treino e toque em \"Gravar com o iPhone\". Se o relógio também gravar, o treino pode aparecer duas vezes no app Saúde.")
            } header: {
                Text("Dicas")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema.
        .listRowBackground(AppBrand.surface)
        }
        .scrollContentBackground(.hidden)
        .background(AppBrand.background)
        .navigationTitle("Conecte seu relógio")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.heavy))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color, in: Capsule())
    }
}

/// Você → Ajustes → Treino → Como você treina: a escolha e o caminho para ligar outros relógios.
struct TrainingDeviceSection: View {
    @AppStorage(TrainingDevice.key) private var device = ""

    var body: some View {
        Section {
            Picker("Gravo meus treinos com", selection: $device) {
                Text("Não informado").tag("")
                ForEach(TrainingDevice.allCases) { item in
                    Text(item.title).tag(item.rawValue)
                }
            }
            NavigationLink {
                WatchConnectView()
            } label: {
                Label("Conecte seu relógio", systemImage: "applewatch.radiowaves.left.and.right")
            }
        } header: {
            Text("Como você treina")
        } footer: {
            Text("Com \"Só o celular\" ou \"Outro relógio\", o botão principal de cada treino passa a ser \"Gravar com o iPhone\".")
        }
    }
}
