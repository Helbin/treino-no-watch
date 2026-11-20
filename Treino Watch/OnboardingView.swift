import SwiftUI

/// Primeira abertura em três passos: quem é a pessoa, o primeiro treino e como ele chega ao relógio.
struct OnboardingView: View {
    /// Aba para abrir ao terminar (2 = Equipe, para quem tem assessoria ou é professor).
    var onFinish: (_ tab: Int?) -> Void

    @Environment(PlanStore.self) private var store

    enum Profile: String, CaseIterable, Identifiable {
        case starting = "iniciante", improving = "melhorar", coached = "assessoria", coach = "professor"
        var id: String { rawValue }

        var title: String {
            switch self {
            case .starting: return String(localized: "Estou começando")
            case .improving: return String(localized: "Quero melhorar meu tempo")
            case .coached: return String(localized: "Treino com uma assessoria")
            case .coach: return String(localized: "Sou professor")
            }
        }

        var subtitle: String {
            switch self {
            case .starting: return String(localized: "Quero criar o hábito, sem pressa")
            case .improving: return String(localized: "Já corro e tenho uma prova em vista")
            case .coached: return String(localized: "Tenho um código do meu professor")
            case .coach: return String(localized: "Quero acompanhar meus alunos")
            }
        }
    }

    static let doneKey = "boasVindasFeitas"
    static let profileKey = "perfilInicial"

    @State private var step = 0
    /// Nenhuma opção vem marcada: a pessoa escolhe antes de continuar.
    @State private var profile: Profile?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Quem tem assessoria ou é professor não escolhe o primeiro treino: os treinos vêm da conta.
    private var viaTeam: Bool { profile == .coached || profile == .coach }
    @State private var template: WorkoutTemplate = .easy
    @State private var device: TrainingDevice = .appleWatch

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image("SportOSMarkOnDark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 22)
                Text(verbatim: "Training")
                    .font(.headline.weight(.heavy).italic())
                    .foregroundStyle(.white)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "SportOS Training"))
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? Brand.primary : Brand.inkTrack)
                        .frame(height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Passo \(step + 1) de 3"))

            // Cabe na tela: fica como está. Não cabe (letra grande, iPhone pequeno): rola, com os botões fixos embaixo.
            ViewThatFits(in: .vertical) {
                stepContent
                ScrollView {
                    stepContent
                }
                .scrollIndicators(.hidden)
            }

            Spacer(minLength: 0)

            VStack(spacing: 12) {
                Button(step == 2 ? String(localized: "Começar") : String(localized: "Continuar")) { advance() }
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Brand.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Brand.primary, in: RoundedRectangle(cornerRadius: Brand.buttonCorner, style: .continuous))
                    .disabled(step == 0 && profile == nil)
                    .opacity(step == 0 && profile == nil ? 0.5 : 1)
                Button(step == 0 ? String(localized: "Pular por agora") : String(localized: "Voltar")) {
                    if step == 0 {
                        finish(tab: nil)
                    } else {
                        withAnimation(reduceMotion ? nil : .default) { step = (step == 2 && viaTeam) ? 0 : step - 1 }
                    }
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Brand.inkMuted)
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 20)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.ink.ignoresSafeArea())
    }

    // MARK: - Passos

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case 0: profileStep
        case 1: workoutStep
        default: watchStep
        }
    }

    private func heading(_ kicker: String, _ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kicker)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Brand.primary)
            Text(title)
                .font(.largeTitle.weight(.black))
                .fixedSize(horizontal: false, vertical: true)
            Text(text)
                .font(.body.weight(.medium))
                .foregroundStyle(Brand.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func option(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline.weight(.black))
                    Text(subtitle).font(.subheadline.weight(.semibold)).opacity(0.85)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark").font(.headline.weight(.black))
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(selected ? Brand.ink : .white)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Brand.primary : Brand.inkSoft, in: RoundedRectangle(cornerRadius: Brand.corner, style: .continuous))
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var profileStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading(String(localized: "Passo 1 de 3 · sobre você"),
                    String(localized: "Seu treino, direto no relógio"),
                    String(localized: "Conte como você corre hoje. A gente monta o primeiro treino e mostra como ele chega ao relógio."))
            VStack(spacing: 10) {
                ForEach(Profile.allCases) { item in
                    option(title: item.title, subtitle: item.subtitle, selected: profile == item) { profile = item }
                }
            }
        }
    }

    private var workoutStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading(String(localized: "Passo 2 de 3 · primeiro treino"),
                    String(localized: "Escolha um treino para amanhã"),
                    String(localized: "Dá para mudar tudo depois: distância, ritmo, dia e hora."))
            VStack(spacing: 10) {
                option(title: String(localized: "Corrida leve"), subtitle: String(localized: "Ritmo de conversa, para criar base"),
                       selected: template == .easy) { template = .easy }
                option(title: String(localized: "Intervalado"), subtitle: String(localized: "Tiros curtos com recuperação"),
                       selected: template == .intervals) { template = .intervals }
                option(title: String(localized: "Longão"), subtitle: String(localized: "O treino mais longo da semana"),
                       selected: template == .longRun) { template = .longRun }
            }
        }
    }

    private var watchStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading(String(localized: "Passo 3 de 3 · como você treina"),
                    String(localized: "Como você treina?"),
                    String(localized: "O app se ajusta ao que você usa. Dá para mudar depois em Você → Ajustes → Treino."))
            VStack(spacing: 10) {
                ForEach(TrainingDevice.allCases) { item in
                    option(title: item.title, subtitle: item.subtitle, selected: device == item) { device = item }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                switch device {
                case .appleWatch:
                    Label(String(localized: "O treino aparece sozinho no app Exercício do relógio. O iPhone vai pedir permissão para agendar treinos e ler o app Saúde."), systemImage: "applewatch")
                case .phone:
                    Label(String(localized: "Em cada treino, toque em \"Gravar com o iPhone\": ele grava o percurso e avisa por voz cada etapa."), systemImage: "iphone")
                case .otherWatch:
                    Label(String(localized: "O app lê o que seu relógio grava no app Saúde. Para seguir as etapas do plano, o iPhone guia por voz. Veja como ligar em Você → Conecte seu relógio."), systemImage: "applewatch.radiowaves.left.and.right")
                }
                Label(String(localized: "Sem conta, tudo fica só no seu iPhone."), systemImage: "lock.fill")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Brand.inkMuted)
        }
    }

    // MARK: - Fluxo

    private func advance() {
        if step == 0, viaTeam {
            // Pula só a escolha do primeiro treino; "Como você treina" vale para todo mundo.
            withAnimation(reduceMotion ? nil : .default) { step = 2 }
            return
        }
        if step < 2 {
            withAnimation(reduceMotion ? nil : .default) { step += 1 }
            return
        }
        if viaTeam {
            // Começa pela conta, na aba Equipe: os treinos vêm de lá.
            finish(tab: 2)
            return
        }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))
        store.upsert(template.make(on: tomorrow))
        finish(tab: nil)
    }

    private func finish(tab: Int?) {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        UserDefaults.standard.set(profile?.rawValue ?? "", forKey: Self.profileKey)
        // Só grava a resposta de quem chegou ao passo da pergunta.
        if step == 2 { UserDefaults.standard.set(device.rawValue, forKey: TrainingDevice.key) }
        onFinish(tab)
    }
}
