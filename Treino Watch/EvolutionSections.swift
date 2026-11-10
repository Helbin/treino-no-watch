import SwiftUI

/// Topo da aba Evolução: nível do ano, recordes pessoais e conquistas.
struct EvolutionSections: View {
    @Environment(HealthStore.self) private var health
    @Environment(RecordsStore.self) private var records

    var body: some View {
        let level = Journey.level(health.entries)
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Text(verbatim: "\(level.number)")
                        .font(.title.weight(.black))
                        .foregroundStyle(Brand.navy)
                        .frame(width: 52, height: 52)
                        .background(Brand.lime, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Nível \(level.number)")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Brand.navyMuted)
                        Text("\(Fmt.km(level.yearMeters)) neste ano")
                            .font(.title3.weight(.black))
                    }
                }
                ProgressView(value: level.fraction)
                    .tint(Brand.lime)
                    .background(Brand.navyTrack, in: Capsule())
                Text("Faltam \(Fmt.km(level.metersToNext)) para o nível \(level.number + 1)")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Brand.navyMuted)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 6)
            .listRowBackground(Brand.navy)
        }

        Section {
            if records.records.isEmpty && records.longest == nil {
                Text(records.isUpdating
                     ? "Procurando seus melhores tempos nas corridas do último ano…"
                     : "Seus melhores tempos em 1 km, 5 km, 10 km e meia maratona aparecem aqui depois das primeiras corridas.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(records.records) { record in
                        recordTile(title: RecordsStore.label(record.meters),
                                   value: Fmt.duration(record.seconds),
                                   record: record)
                    }
                    if let longest = records.longest {
                        recordTile(title: String(localized: "Mais longa"), value: Fmt.km(longest.meters), record: longest)
                    }
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                .listRowBackground(Color.clear)
            }
        } header: {
            Text("Recordes pessoais")
        }

        let achievements = Journey.achievements(health.entries)
        if !achievements.isEmpty {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(achievements) { item in
                        VStack(spacing: 6) {
                            Image(systemName: item.unlocked ? item.icon : "lock.fill")
                                .font(.title3)
                                .foregroundStyle(item.unlocked ? item.tint : Color.secondary)
                                .frame(width: 48, height: 48)
                                .background((item.unlocked ? item.tint : Color.secondary).opacity(0.15), in: Circle())
                            Text(item.title)
                                .font(.caption.weight(.heavy))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(item.unlocked ? Color.primary : Color.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 104, alignment: .top)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 6)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                .listRowBackground(Color.clear)
            } header: {
                Text("Conquistas")
            }
        }
    }

    private func recordTile(title: String, value: String, record: RecordsStore.Record) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(.secondary)
                Spacer()
                if record.isFresh {
                    Text("novo")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(Brand.navy)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Brand.lime, in: Capsule())
                }
            }
            Text(value)
                .font(.title2.weight(.black).monospacedDigit())
            Text(Fmt.format(record.date, "d MMM y"))
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(record.isFresh ? Brand.lime : Color.clear, lineWidth: 2))
    }
}
