import SwiftUI
import Charts

/// Aba "Você" (Perfil + Evolução, como no Strava): cabeçalho com nome e nível, três partes
/// (Evolução, Medalhas, Recordes) e, no fim, perfil de atleta, relógio e ajustes.
struct YouView: View {
    @Binding var section: YouSection
    @Environment(HealthStore.self) private var health
    @Environment(PlanStore.self) private var store
    @Environment(AccountStore.self) private var account
    @Environment(ShoeStore.self) private var shoes
    @State private var analyzing: HealthStore.Entry?
    /// Perfil de atleta (prova e data) para a contagem regressiva; só com conta.
    @State private var profile: AthleteProfile?

    var body: some View {
        NavigationStack {
            List { Group {
                // Sem nome (sem conta), o cabeçalho só repetia o título da tela.
                if account.user?.name.isEmpty == false { header }

                Section {
                    Picker("Parte", selection: $section) {
                        ForEach(YouSection.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                switch section {
                case .evolution: evolution
                case .medals: MedalsSections()
                case .records: RecordsSection()
                }

                Section {
                    NavigationLink {
                        ActivitiesView()
                    } label: {
                        Label("Todas as atividades", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink {
                        ShoesView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Meus tênis")
                                if let warning = shoes.warning {
                                    Text(warning.wear == .over ? "\(warning.shoe.name): hora de trocar" : "\(warning.shoe.name): perto do limite")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(warning.wear == .over ? Brand.dangerText : Brand.warningText)
                                }
                            }
                        } icon: {
                            Image(systemName: "shoe.2")
                        }
                    }
                    if account.isSignedIn {
                        NavigationLink {
                            AthleteProfileView(userID: "eu")
                        } label: {
                            Label("Perfil de atleta", systemImage: "figure.run.circle")
                        }
                    }
                    NavigationLink {
                        WatchConnectView()
                    } label: {
                        Label("Conecte seu relógio", systemImage: "applewatch")
                    }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .brandList()
            .navigationTitle("Você")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Ajustes", systemImage: "gearshape")
                    }
                }
            }
            .sheet(item: $analyzing) { entry in
                WorkoutAnalysisView(entry: entry)
            }
            .overlay {
                if health.isLoading && health.entries.isEmpty {
                    ProgressView("Lendo o app Saúde…")
                }
            }
            .refreshable {
                await health.load()
                await loadProfile()
            }
            .task { await loadProfile() }
        }
    }

    private var header: some View {
        let level = Journey.level(health.entries)
        let name = account.user?.name.split(separator: " ").first.map(String.init)
        return HStack(spacing: 14) {
            Group {
                // Sem conta (ou sem nome), um corredor no lugar da inicial.
                if let initial = name?.first {
                    Text(verbatim: String(initial).uppercased())
                } else {
                    Image(systemName: "figure.run")
                }
            }
                .font(.title2.weight(.black))
                .foregroundStyle(Brand.primary)
                .frame(width: 60, height: 60)
                .background(Brand.ink, in: Circle())
                .overlay(Circle().strokeBorder(Brand.primary, lineWidth: 3))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Você"))
                    .font(.title2.weight(.black))
                // Em Evolução o cartão do nível vem logo abaixo, com os mesmos números.
                if section != .evolution {
                    Text("Nível \(level.number) · \(Fmt.km(level.yearMeters)) neste ano")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
    }

    /// Parte "Evolução": nível, semana, prova, observações e o que foi feito (app Saúde).
    @ViewBuilder
    private var evolution: some View {
        if let message = health.message {
            Section {
                Text(message)
                    .font(.footnote)
            }
        }

        LevelSection()

        // Esta semana (planejado × feito) e rumo à prova, antes das observações.
        let progress = PlanProgress(
            plan: store.plannedWorkouts,
            done: health.entries.map { DoneSession(start: $0.start, activity: $0.activity, meters: $0.meters) },
            isDone: { store.status(for: $0, health: health) == .done },
            calendar: .mondayFirst)
        ThisWeekSection(progress: progress, healthOn: health.allowed)
        if let p = profile,
           let race = RaceCountdown(name: p.race, isoDate: p.raceDate, distanceKm: p.raceDistanceKm,
                                    plan: store.plannedWorkouts, calendar: .mondayFirst) {
            RaceSection(race: race)
        }

        let insights = Insights.make(health: health, plan: store.plannedWorkouts)
        if !insights.isEmpty {
            InsightsSection(insights: insights)
        }

        let weeks = health.weeklySummaries(weeks: 12)
        Section {
            PlannedVsDoneChart(weeks: progress.weeks, healthOn: health.allowed)
        } header: {
            Text("Últimas 12 semanas")
        }

        Section("Por semana") {
            ForEach(weeks) { week in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Semana de \(Fmt.format(week.weekStart, "d/M"))")
                            .font(.subheadline.weight(.semibold))
                        Text("\(week.runs) corrida(s) · maior \(Fmt.km(week.longestKm * 1000)) · \(week.strengthSessions) força")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Fmt.km(week.runKm * 1000))
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                }
            }
        }

        Section("Treinos recentes") {
            ForEach(health.entries.prefix(30)) { entry in
                // Só a corrida tem análise; as outras atividades ficam sem botão e sem seta.
                if entry.activity == .running {
                    Button {
                        analyzing = entry
                    } label: {
                        recentRow(entry)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Abre a análise do treino")
                } else {
                    recentRow(entry)
                }
            }
        }
    }

    private func recentRow(_ entry: HealthStore.Entry) -> some View {
        HStack(alignment: .top) {
            Image(systemName: entry.activity == .strength ? "dumbbell.fill"
                  : entry.activity == .running ? "figure.run" : "figure.mixed.cardio")
                .frame(width: 26)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.typeName)
                    .font(.subheadline.weight(.semibold))
                Text(Fmt.format(entry.start, "EEE d/M, HH:mm"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let m = entry.meters, m > 0 {
                    Text(Fmt.km(m))
                }
                HStack(spacing: 6) {
                    Text(Fmt.duration(entry.duration))
                    if entry.activity == .running, let p = entry.pace {
                        Text(Fmt.paceUnit(p))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .font(.subheadline.monospacedDigit())
            if entry.activity == .running {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    private func loadProfile() async {
        guard ServerSettings.isSignedIn else { profile = nil; return }
        if let p = try? await ServerClient.profile(of: "eu").profile { profile = p }
    }
}
