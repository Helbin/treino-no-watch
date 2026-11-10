import SwiftUI
import Charts

/// Aba "Evolução": nível, recordes e conquistas, as observações e o que foi feito (app Saúde).
struct HistoryView: View {
    @Environment(HealthStore.self) private var health
    @Environment(PlanStore.self) private var store
    @State private var analyzing: HealthStore.Entry?

    var body: some View {
        NavigationStack {
            List {
                if let message = health.message {
                    Section {
                        Text(message)
                            .font(.footnote)
                    }
                }

                EvolutionSections()

                let insights = Insights.make(health: health, plan: store.workouts)
                if !insights.isEmpty {
                    InsightsSection(insights: insights)
                }

                let weeks = health.weeklySummaries(weeks: 12)
                Section {
                    Chart(weeks) { week in
                        BarMark(
                            x: .value("Semana", week.weekStart, unit: .weekOfYear),
                            y: .value("Distância", week.runKm * 1000 / UnitSystem.metersPerUnit)
                        )
                        .foregroundStyle(Color.accentColor)
                    }
                    .chartYAxisLabel("\(UnitSystem.distanceSymbol) de corrida")
                    .frame(height: 180)
                    .padding(.vertical, 6)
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
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if entry.activity == .running { analyzing = entry }
                        }
                    }
                }
            }
            .navigationTitle("Evolução")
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
            }
        }
    }
}
