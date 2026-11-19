import SwiftUI

/// Tela da gravação pelo iPhone: antes de começar (sinal do GPS), durante (números grandes, etapa atual e ritmo)
/// e a pausa (retomar ou terminar).
struct RecordingView: View {
    @Environment(RunRecorder.self) private var recorder
    @Environment(HealthStore.self) private var health
    @Environment(\.openURL) private var openURL
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @State private var countdown: Int?

    var body: some View {
        @Bindable var recorder = recorder
        VStack(spacing: 18) {
            header
            if recorder.phase == .ready {
                ready
            } else {
                numbers
                if let step = recorder.tracker.currentStep {
                    stepCard(step)
                } else if recorder.tracker.planFinished {
                    Label("Treino do plano concluído", systemImage: "checkmark.seal.fill")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Brand.navy)
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .background(Brand.lime, in: RoundedRectangle(cornerRadius: Brand.corner, style: .continuous))
                } else {
                    splits
                }
                Spacer(minLength: 0)
                if let error = recorder.saveError {
                    Text(error)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Brand.peach)
                        .multilineTextAlignment(.center)
                }
                controls
            }
        }
        // Resposta tátil: começar/pausar/retomar, troca de etapa e contagem (dá para sentir sem olhar a tela).
        .sensoryFeedback(.impact(weight: .heavy), trigger: recorder.phase)
        .sensoryFeedback(.impact(weight: .medium), trigger: recorder.tracker.stepIndex)
        .sensoryFeedback(.selection, trigger: countdown)
        // Os números da gravação já são grandes; acima disso o desenho quebra.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Brand.navy.ignoresSafeArea())
        .overlay {
            if let countdown {
                Text(verbatim: "\(countdown)")
                    .font(.system(size: 180, weight: .black, design: .rounded))
                    .foregroundStyle(Brand.lime)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Brand.navy.ignoresSafeArea())
                    .contentTransition(.numericText())
                    .accessibilityLabel(String(localized: "Começa em \(countdown)"))
            }
        }
        .foregroundStyle(.white)
        .fontDesign(.rounded)
        .confirmationDialog("Terminar a corrida?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Terminar e salvar") {
                Task { _ = await recorder.finish(health: health) }
            }
            Button("Descartar", role: .destructive) { confirmDiscard = true }
            Button("Continuar correndo", role: .cancel) {}
        } message: {
            Text("A corrida é salva no app Saúde, com o percurso.")
        }
        .confirmationDialog("Descartar esta corrida? Ela não será salva.", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Descartar", role: .destructive) { recorder.discard() }
            Button("Voltar", role: .cancel) {}
        }
        .interactiveDismissDisabled(recorder.isActive)
    }

    // MARK: Topo

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(recorder.spec?.name ?? (recorder.walking ? String(localized: "Caminhada livre") : String(localized: "Corrida livre")))
                    .font(.title3.weight(.heavy))
                    .lineLimit(1)
                signal
            }
            Spacer()
            Button {
                recorder.voiceEnabled.toggle()
            } label: {
                Image(systemName: recorder.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(Brand.navySoft, in: Circle())
            }
            .accessibilityLabel(recorder.voiceEnabled ? String(localized: "Desligar avisos por voz") : String(localized: "Ligar avisos por voz"))
            Button {
                if recorder.isActive { recorder.isPresented = false } else { recorder.discard() }
            } label: {
                Image(systemName: recorder.isActive ? "chevron.down" : "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(Brand.navySoft, in: Circle())
            }
            .accessibilityLabel(recorder.isActive ? String(localized: "Esconder a gravação") : String(localized: "Fechar"))
        }
    }

    private var signal: some View {
        let (text, color): (String, Color) = {
            if recorder.locationDenied { return (String(localized: "Sem acesso à localização"), Brand.orange) }
            guard let accuracy = recorder.accuracy else { return (String(localized: "Procurando o GPS…"), Brand.navyMuted) }
            if accuracy <= 12 { return (String(localized: "GPS forte"), Brand.lime) }
            if accuracy <= RunTracker.maxAccuracy { return (String(localized: "GPS bom"), Brand.lime) }
            return (String(localized: "GPS fraco"), Brand.orange)
        }()
        return Label(text, systemImage: "location.fill")
            .font(.caption.weight(.heavy))
            .foregroundStyle(color)
    }

    // MARK: Antes de começar

    /// Cabe na tela: fica centralizado. Não cabe (letra grande, iPhone pequeno): rola, com "Começar" no fim.
    private var ready: some View {
        ViewThatFits(in: .vertical) {
            readyContent
            ScrollView {
                readyContent
            }
            .scrollIndicators(.hidden)
        }
    }

    private var readyContent: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 12)
            Image(systemName: recorder.walking ? "figure.walk" : "figure.run")
                .font(.system(size: 64, weight: .black))
                .foregroundStyle(Brand.lime)
            if recorder.spec == nil {
                Picker("Atividade", selection: Binding(get: { recorder.walking }, set: { recorder.walking = $0 })) {
                    Text("Corrida").tag(false)
                    Text("Caminhada").tag(true)
                }
                .pickerStyle(.segmented)
                .colorScheme(.dark)
            }
            if let spec = recorder.spec {
                Text(Fmt.summary(spec))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Brand.navyMuted)
                    .multilineTextAlignment(.center)
                Text("O iPhone avisa por voz cada etapa e quando o ritmo sair da faixa. Funciona com a tela bloqueada e com música.")
                    .font(.subheadline)
                    .foregroundStyle(Brand.navyMuted)
                    .multilineTextAlignment(.center)
            } else {
                Text("O iPhone grava distância, tempo, ritmo e o percurso, e avisa por voz a cada \(UnitSystem.isImperial ? String(localized: "milha") : String(localized: "quilômetro")). Funciona com a tela bloqueada.")
                    .font(.subheadline)
                    .foregroundStyle(Brand.navyMuted)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 12)
            if recorder.locationDenied {
                Text("Para gravar o percurso, libere a localização para o SportOS Training nos Ajustes do iPhone.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.peach)
                    .multilineTextAlignment(.center)
                Button("Abrir os Ajustes") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(LimeButtonStyle())
            } else {
                if !recorder.hasGoodSignal {
                    Text("Espere o sinal do GPS em local aberto para a distância sair certa. Dá para começar assim mesmo.")
                        .font(.footnote)
                        .foregroundStyle(Brand.navyMuted)
                        .multilineTextAlignment(.center)
                }
                VStack(spacing: 10) {
                    Toggle("Pausar sozinho quando eu parar", isOn: Binding(get: { recorder.autoPauseEnabled }, set: { recorder.autoPauseEnabled = $0 }))
                    Toggle("Manter a tela acesa", isOn: Binding(get: { recorder.keepScreenOn }, set: { recorder.keepScreenOn = $0 }))
                    Toggle("Sensor de frequência cardíaca", isOn: Binding(get: { recorder.heart.enabled }, set: { on in
                        recorder.heart.enabled = on
                        if on { recorder.heart.start() } else { recorder.heart.stop() }
                    }))
                    if recorder.heart.enabled {
                        Text(heartStatus)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Brand.navyMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .font(.subheadline.weight(.bold))
                .tint(Brand.lime)
                .padding(14)
                .background(Brand.navySoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Button {
                    startWithCountdown()
                } label: {
                    Label("Começar", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LimeButtonStyle())
                .disabled(countdown != nil)
            }
            Text("A corrida é salva no app Saúde do iPhone.")
                .font(.caption)
                .foregroundStyle(Brand.navyMuted)
            if !(TrainingDevice.current?.usesPhone ?? false) {
                Text("Gravando também no Apple Watch? O app conta a corrida uma vez só, com os números do relógio.")
                    .font(.caption)
                    .foregroundStyle(Brand.navyMuted)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var heartStatus: String {
        if recorder.heart.unavailable { return String(localized: "Ligue o Bluetooth e libere o acesso para o app nos Ajustes do iPhone.") }
        if let name = recorder.heart.deviceName {
            return recorder.heart.currentBPM.map { String(localized: "\(name): \($0) bpm") } ?? String(localized: "\(name) conectado")
        }
        return String(localized: "Procurando… Vista a cinta ou ligue \"transmitir frequência cardíaca\" no relógio.")
    }

    /// 3, 2, 1 e começa: tempo de guardar o iPhone.
    private func startWithCountdown() {
        Task {
            for number in [3, 2, 1] {
                withAnimation { countdown = number }
                try? await Task.sleep(for: .seconds(1))
                guard recorder.phase == .ready, recorder.isPresented else {
                    countdown = nil
                    return
                }
            }
            countdown = nil
            recorder.start()
        }
    }

    // MARK: Durante

    private var numbers: some View {
        let tracker = recorder.tracker
        let pace = tracker.currentPace(elapsed: recorder.elapsed)
        return VStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(Fmt.duration(recorder.elapsed))
                    .font(.system(size: 72, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                Text(recorder.phase == .paused
                     ? (recorder.autoPaused ? String(localized: "pausa automática") : String(localized: "pausado"))
                     : String(localized: "tempo"))
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(recorder.phase == .paused ? Brand.orange : Brand.navyMuted)
            }
            HStack(spacing: 10) {
                tile(Fmt.km(tracker.meters), String(localized: "distância"))
                tile(pace.map(Fmt.paceNumber) ?? "–:––",
                     paceHint(pace).map { String(localized: "ritmo · \($0)") } ?? String(localized: "ritmo atual"),
                     color: paceColor(pace))
                tile(tracker.averagePace(elapsed: recorder.elapsed).map(Fmt.paceNumber) ?? "–:––", String(localized: "ritmo médio"))
            }
            if recorder.heart.enabled || recorder.currentBPM != nil || recorder.cadence != nil {
                HStack(spacing: 10) {
                    if recorder.heart.enabled || recorder.currentBPM != nil {
                        tile(recorder.currentBPM.map { "\($0)" } ?? "––", String(localized: "batimentos"))
                    }
                    if let cadence = recorder.cadence {
                        tile("\(Int(cadence.rounded()))", String(localized: "passos/min"))
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Verde dentro da faixa da etapa, laranja fora. Sem faixa, branco.
    private func paceColor(_ pace: Double?) -> Color {
        guard let pace, let limits = recorder.tracker.currentStep?.limits else { return .white }
        if let fast = limits.fastSecondsPerKm, pace < fast { return Brand.orange }
        if let slow = limits.slowSecondsPerKm, pace > slow { return Brand.orange }
        return Brand.lime
    }

    /// Fora da faixa da etapa: a palavra, além da cor (para quem não distingue as cores e para ler de relance).
    private func paceHint(_ pace: Double?) -> String? {
        guard let pace, let limits = recorder.tracker.currentStep?.limits else { return nil }
        if let fast = limits.fastSecondsPerKm, pace < fast { return String(localized: "segure") }
        if let slow = limits.slowSecondsPerKm, pace > slow { return String(localized: "acelere") }
        return String(localized: "na faixa")
    }

    private func tile(_ value: String, _ label: String, color: Color = .white) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.largeTitle, design: .rounded).weight(.black))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundStyle(color)
            Text(label)
                .font(.caption.weight(.heavy))
                .foregroundStyle(Brand.navyMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Brand.navySoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func stepCard(_ step: GuidedStep) -> some View {
        let tracker = recorder.tracker
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Etapa \(tracker.stepIndex + 1) de \(tracker.steps.count)")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Brand.navyMuted)
                Spacer()
                Button {
                    recorder.skipStep()
                } label: {
                    Label("Próxima etapa", systemImage: "forward.end.fill")
                        .font(.subheadline.weight(.heavy))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Brand.navyTrack, in: Capsule())
                }
                .tint(Brand.lime)
                .disabled(recorder.phase != .running)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(step.kind.label)
                    .font(.title2.weight(.black))
                Spacer()
                if let remaining = tracker.remaining(elapsed: recorder.elapsed) {
                    Text(remaining == .open ? String(localized: "livre") : String(localized: "faltam \(Fmt.goal(remaining))"))
                        .font(.title3.weight(.heavy))
                        .monospacedDigit()
                        .foregroundStyle(Brand.lime)
                }
            }
            if let fraction = tracker.stepFraction(elapsed: recorder.elapsed) {
                ProgressView(value: fraction)
                    .tint(Brand.lime)
                    .background(Brand.navyTrack, in: Capsule())
            }
            if let target = paceText(step.target) {
                Label(target, systemImage: "speedometer")
                    .font(.subheadline.weight(.bold))
            }
            if let next = tracker.nextStep {
                Text("Depois: \(next.kind.label) · \(Fmt.goal(next.goal))")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.navyMuted)
            }
        }
        .padding(16)
        .background(Brand.navySoft, in: RoundedRectangle(cornerRadius: Brand.corner, style: .continuous))
    }

    private func paceText(_ range: PaceRange?) -> String? {
        switch (range?.fastSecondsPerKm, range?.slowSecondsPerKm) {
        case let (fast?, slow?): return "\(Fmt.paceNumber(fast))–\(Fmt.paceUnit(slow))"
        case let (fast?, nil): return String(localized: "sem passar de \(Fmt.paceUnit(fast))")
        case let (nil, slow?): return String(localized: "até \(Fmt.paceUnit(slow))")
        default: return nil
        }
    }

    /// Corrida livre: as últimas parciais.
    private var splits: some View {
        let all = recorder.tracker.splits
        return VStack(alignment: .leading, spacing: 8) {
            Text("Parciais")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Brand.navyMuted)
            if all.isEmpty {
                Text("A primeira parcial aparece ao fechar 1 \(UnitSystem.distanceSymbol).")
                    .font(.footnote)
                    .foregroundStyle(Brand.navyMuted)
            }
            ForEach(Array(all.enumerated()).suffix(4), id: \.offset) { index, seconds in
                HStack {
                    Text(verbatim: "\(index + 1) \(UnitSystem.distanceSymbol)")
                        .font(.subheadline.weight(.heavy))
                    Spacer()
                    Text(Fmt.duration(seconds))
                        .font(.subheadline.weight(.heavy))
                        .monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Brand.navySoft, in: RoundedRectangle(cornerRadius: Brand.corner, style: .continuous))
    }

    @ViewBuilder
    private var controls: some View {
        switch recorder.phase {
        case .running:
            Button {
                recorder.pause()
            } label: {
                Label("Pausar", systemImage: "pause.fill")
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(LimeButtonStyle())
        case .paused:
            HStack(spacing: 12) {
                Button {
                    confirmFinish = true
                } label: {
                    Label("Terminar", systemImage: "stop.fill")
                        .font(.headline.weight(.heavy))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        // Vermelho-tijolo: contraste de 5,99:1 com o texto branco (o laranja da marca dava 3,06:1).
                        .background(Color(red: 0.710, green: 0.212, blue: 0.102), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                Button {
                    recorder.resume()
                } label: {
                    Label("Retomar", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(LimeButtonStyle())
            }
        case .saving:
            ProgressView("Salvando no app Saúde…")
                .tint(.white)
        default:
            EmptyView()
        }
    }
}

/// Botão grande do centro da barra de abas (protótipo de 14/11): abre a escolha do que gravar,
/// ou volta para a gravação em andamento.
struct RecordTabButton: View {
    @Environment(RunRecorder.self) private var recorder
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Image(systemName: recorder.isActive ? "record.circle.fill" : "record.circle")
                    .font(.system(size: 26, weight: .bold))
                Text(recorder.isActive ? "Gravando" : "Gravar")
                    .font(.caption2.weight(.black))
            }
            // O botão tem tamanho fixo (66 pt): o texto não pode crescer além disso.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .foregroundStyle(recorder.isActive ? Color.white : Brand.navy)
            .frame(width: 66, height: 66)
            .background(recorder.isActive ? Color.red : Brand.lime, in: Circle())
            .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 4))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recorder.isActive ? String(localized: "Voltar para a gravação") : String(localized: "Gravar treino"))
    }
}

/// O que gravar: o treino de hoje em primeiro lugar, depois corrida livre e caminhada.
struct RecordChooserSheet: View {
    enum Choice {
        case planned(WorkoutSpec)
        case freeRun
        case walk
    }

    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TrainingDevice.key) private var trainingDevice = ""
    @AppStorage(HeartRateMonitor.enabledKey) private var heartSensor = false
    @AppStorage(RunRecorder.voiceKey) private var voice = true
    let onPick: (Choice) -> Void

    /// Corrida de hoje, na rua e ainda não feita.
    private var today: WorkoutSpec? {
        store.sortedWorkouts.first { spec in
            spec.activity == .running && !spec.isIndoor && health.match(for: spec) == nil &&
            (spec.fullDate.map { Calendar.current.isDateInToday($0) } ?? false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("O que vamos gravar?")
                        .font(.title2.weight(.black))
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.black))
                            .frame(width: 36, height: 36)
                            .background(Color(.tertiarySystemFill), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Fechar"))
                }

                if let spec = today {
                    Button {
                        onPick(.planned(spec))
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("TREINO DE HOJE")
                                .font(.caption.weight(.black))
                                .tracking(0.6)
                            Text(spec.name)
                                .font(.title2.weight(.black))
                                .multilineTextAlignment(.leading)
                            Text("Guiado por voz: etapas e ritmo")
                                .font(.subheadline.weight(.bold))
                            Label("Começar", systemImage: "play.fill")
                                .font(.headline.weight(.black))
                                .foregroundStyle(Brand.lime)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(Brand.navy, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .foregroundStyle(Brand.navy)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(Brand.lime, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 10) {
                    choiceTile(title: String(localized: "Corrida livre"), detail: String(localized: "Sem plano, parciais por km"),
                               icon: "figure.run", tint: Brand.lime) { onPick(.freeRun) }
                    choiceTile(title: String(localized: "Caminhada"), detail: String(localized: "Conta para os desafios"),
                               icon: "figure.walk", tint: Brand.cyan) { onPick(.walk) }
                }

                if today != nil, (TrainingDevice(rawValue: trainingDevice) ?? .appleWatch) == .appleWatch {
                    HStack(spacing: 12) {
                        Image(systemName: "applewatch")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Vai com o Apple Watch?")
                                .font(.subheadline.weight(.heavy))
                            Text("O treino de hoje já está no app Exercício do relógio. Grave por lá.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                HStack(spacing: 8) {
                    chip(voice ? String(localized: "Voz ligada") : String(localized: "Voz desligada"), icon: "speaker.wave.2.fill")
                    if heartSensor {
                        chip(String(localized: "Sensor de FC ligado"), icon: "heart.fill")
                    }
                }
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func choiceTile(title: String, detail: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .font(.title.weight(.bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.headline.weight(.black))
                Text(detail)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func chip(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.footnote.weight(.bold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.tertiarySystemFill), in: Capsule())
    }
}
