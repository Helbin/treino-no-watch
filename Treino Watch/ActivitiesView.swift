import SwiftUI

/// Você → Todas as atividades: tudo o que está no app Saúde (o último ano), com data, tipo, distância e de onde veio.
/// Treinos repetidos (o mesmo treino no relógio e no iPhone) aparecem marcados; os gravados por este app podem ser
/// apagados daqui.
struct ActivitiesView: View {
    @Environment(HealthStore.self) private var health
    @State private var deleting: HealthStore.Entry?
    @State private var analyzing: HealthStore.Entry?
    @State private var errorText: String?

    /// Agrupado por mês, do mais recente para o mais antigo.
    private var months: [(title: String, entries: [HealthStore.Entry])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: health.allEntries) { calendar.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }
        return groups.keys.sorted(by: >).map { month in
            (Fmt.format(month, "MMMM yyyy").capitalized, groups[month, default: []].sorted { $0.start > $1.start })
        }
    }

    var body: some View {
        List { Group {
            if let errorText {
                Section { ErrorNote(text: errorText).errorRow() }
            }
            if health.allEntries.isEmpty {
                ContentUnavailableView("Nenhuma atividade", systemImage: "figure.run",
                                       description: Text("As atividades vêm do app Saúde: o que o relógio, o iPhone ou outros apps gravaram."))
            }
            ForEach(months, id: \.title) { month in
                Section(month.title) {
                    ForEach(month.entries) { entry in
                        row(entry)
                            .swipeActions {
                                if entry.isOwn {
                                    Button(role: .destructive) {
                                        deleting = entry
                                    } label: {
                                        Label("Apagar", systemImage: "trash")
                                    }
                                }
                            }
                    }
                }
            }
            if !health.allEntries.isEmpty {
                Section {
                } footer: {
                    Text("Deslize para a esquerda para apagar uma atividade gravada pelo iPhone neste app. As do relógio e de outros apps só podem ser apagadas no app Saúde, em Treinos → Mostrar Todos os Dados.")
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
        .navigationTitle("Atividades")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await health.load() }
        .sheet(item: $analyzing) { entry in
            WorkoutAnalysisView(entry: entry)
        }
        .confirmationDialog("Apagar esta atividade do app Saúde?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { entry in
            Button("Apagar", role: .destructive) {
                Task {
                    do {
                        try await health.deleteOwn(entry)
                        errorText = nil
                    } catch {
                        errorText = String(localized: "Não consegui apagar: \(error.localizedDescription)")
                    }
                }
            }
        } message: { _ in
            Text("Ela some do app Saúde, com o percurso, e deixa de contar no app. Não dá para desfazer.")
        }
    }

    @ViewBuilder
    private func row(_ entry: HealthStore.Entry) -> some View {
        if entry.activity == .running {
            Button {
                analyzing = entry
            } label: {
                content(entry)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Abre a análise do treino")
        } else {
            content(entry)
        }
    }

    private func content(_ entry: HealthStore.Entry) -> some View {
        let duplicate = health.duplicateIDs.contains(entry.id)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: entry.activity == .strength ? "dumbbell.fill"
                  : entry.isWalking ? "figure.walk" : entry.activity == .running ? "figure.run" : "figure.mixed.cardio")
                .frame(width: 26)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.typeName)
                    .font(.subheadline.weight(.semibold))
                Text(Fmt.format(entry.start, "EEE d/M, HH:mm"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Label(entry.isOwn ? String(localized: "Gravado pelo iPhone neste app") : (entry.source ?? String(localized: "Origem desconhecida")),
                      systemImage: entry.isOwn ? "iphone" : "applewatch")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if duplicate {
                    Text("Repetida · não conta")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Brand.onWarningSoft)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Brand.warningSoft, in: Capsule())
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                if let meters = entry.meters, meters > 0 {
                    Text(Fmt.km(meters))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                Text(Fmt.duration(entry.duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .opacity(duplicate ? 0.75 : 1)
        .accessibilityElement(children: .combine)
    }
}
