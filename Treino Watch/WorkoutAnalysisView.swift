import Charts
import CoreLocation
import SwiftUI

/// Análise de um treino feito: planejado × feito, parciais por km, gráficos e zonas de FC.
struct WorkoutAnalysisView: View {
    let entry: HealthStore.Entry
    var spec: WorkoutSpec? = nil

    @Environment(HealthStore.self) private var health
    @Environment(AccountStore.self) private var account
    @Environment(RecordsStore.self) private var records
    @Environment(\.dismiss) private var dismiss
    @State private var analysis: WorkoutAnalysis?
    @State private var isLoading = true
    @State private var route: [CLLocation] = []
    @State private var sharing = false

    var body: some View {
        NavigationStack {
            Group {
                if let analysis, !analysis.isEmpty {
                    content(analysis)
                } else if isLoading {
                    ProgressView("Lendo o app Saúde…")
                } else {
                    ContentUnavailableView("Sem dados detalhados",
                                           systemImage: "chart.xyaxis.line",
                                           description: Text("O app Saúde não tem distância nem frequência cardíaca ao longo deste treino."))
                }
            }
            .brandList()
            .navigationTitle(spec?.name ?? entry.typeName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        sharing = true
                    } label: {
                        Label("Compartilhar", systemImage: "square.and.arrow.up")
                    }
                    .disabled(isLoading)
                }
            }
            .sheet(isPresented: $sharing) {
                ShareCardSheet(stats: shareStats, locations: route, brands: ShareCardStats.brands(account))
            }
        }
        .task {
            analysis = await health.analysis(for: entry.id)
            isLoading = false
            if !entry.isIndoor {
                route = await health.routeWhenReady(for: entry)
            }
        }
    }

    private var shareStats: ShareCardStats {
        ShareCardStats(title: spec?.name ?? entry.typeName,
                       date: Fmt.format(entry.start, "EEEE, d/M"),
                       distance: entry.meters.flatMap { $0 > 0 ? Fmt.km($0) : nil },
                       duration: Fmt.duration(entry.duration),
                       pace: entry.pace.map { Fmt.paceUnit($0) },
                       record: records.records(setBy: entry.id).first.map(WorkoutDoneView.recordText))
    }

    private func content(_ analysis: WorkoutAnalysis) -> some View {
        List { Group {
            Section {
                HStack(spacing: 14) {
                    if let m = entry.meters, m > 0 { Text(Fmt.km(m)) }
                    Text(Fmt.duration(entry.duration))
                    if let p = entry.pace { Text(Fmt.paceUnit(p)) }
                    if let hr = entry.averageHeartRate { Text("FC \(Int(hr.rounded()))") }
                }
                .font(.subheadline.monospacedDigit())
            } header: {
                Text(Fmt.format(entry.start, "EEEE, d/M"))
            }

            if route.count > 1 {
                Section {
                    RouteMapView(locations: route)
                        .frame(height: 260)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    Text("Cores pelo ritmo: azul nos trechos mais lentos, vermelho nos mais rápidos.")
                }
            } else if entry.isIndoor {
                Section {
                    Label("Corrida na esteira: sem GPS, não há rota.", systemImage: "figure.run.treadmill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if let spec, spec.activity == .running, let plan = analysis.stepResults(for: spec) {
                planSection(plan.results, source: plan.source)
            }
            if !analysis.splits.isEmpty {
                splitsSection(analysis.splits, elevation: RouteLoader.elevationDeltas(route, splitMeters: analysis.splitMeters, totalMeters: analysis.totalMeters))
            }
            chartsSection(analysis)
            if !analysis.zones.isEmpty {
                zonesSection(analysis)
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
    }

    // MARK: - Planejado × feito

    private func planSection(_ results: [WorkoutAnalysis.StepResult], source: WorkoutAnalysis.StepSource) -> some View {
        Section {
            if let summary = planSummary(results) {
                Label(summary.text, systemImage: summary.icon)
                    .font(.subheadline)
                    .foregroundStyle(summary.color)
            }
            ForEach(results) { r in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(r.step.kind.label) · \(Fmt.goal(r.step.goal))")
                            .font(.subheadline.weight(.medium))
                        if let target = Fmt.paceRange(r.step.pace, onlyFast: false) {
                            Text(target)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        if let pace = r.pace {
                            Text(Fmt.paceUnit(pace))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(color(of: r.verdict))
                        }
                        Text(detail(of: r))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text("Planejado × feito")
        } footer: {
            Text(source == .watch
                 ? "Limites de cada etapa gravados pelo relógio."
                 : "Limites de cada etapa estimados pelas metas do plano, na ordem. Se você pulou ou encerrou uma etapa antes, a comparação desalinha.")
        }
    }

    private func detail(of r: WorkoutAnalysis.StepResult) -> String {
        var parts: [String] = []
        switch r.verdict {
        case .tooFast(let delta): parts.append(String(localized: "\(Int(delta.rounded())) s mais rápido"))
        case .tooSlow(let delta): parts.append(String(localized: "\(Int(delta.rounded())) s mais lento"))
        case .onTarget: parts.append(String(localized: "no alvo"))
        case .noTarget: parts.append(Fmt.duration(r.seconds))
        }
        if let hr = r.heartRate { parts.append(String(localized: "FC \(Int(hr.rounded()))")) }
        return parts.joined(separator: " · ")
    }

    private func color(of verdict: WorkoutAnalysis.Verdict) -> Color {
        switch verdict {
        case .onTarget: return Brand.successText
        case .tooFast: return Brand.warningText
        case .tooSlow: return Brand.infoText
        case .noTarget: return .primary
        }
    }

    private func planSummary(_ results: [WorkoutAnalysis.StepResult]) -> (text: String, icon: String, color: Color)? {
        var fast = 0, slow = 0, onTarget = 0
        for r in results {
            switch r.verdict {
            case .tooFast: fast += 1
            case .tooSlow: slow += 1
            case .onTarget: onTarget += 1
            case .noTarget: break
            }
        }
        let total = fast + slow + onTarget
        guard total > 0 else { return nil }
        if fast == 0 && slow == 0 {
            return (String(localized: "Todas as \(total) etapas com alvo ficaram no ritmo."), "checkmark.circle.fill", Brand.successText)
        }
        if fast >= slow {
            return (String(localized: "\(fast) de \(total) etapas mais rápidas que o alvo."), "hare.fill", Brand.warningText)
        }
        return (String(localized: "\(slow) de \(total) etapas mais lentas que o alvo."), "tortoise.fill", Brand.infoText)
    }

    // MARK: - Parciais

    private func splitsSection(_ splits: [WorkoutAnalysis.Split], elevation: [Double]) -> some View {
        let fastest = splits.filter { !$0.isPartial }.map(\.pace).min() ?? splits.map(\.pace).min() ?? 1
        return Section("Parciais por \(UnitSystem.distanceSymbol)") {
            ForEach(splits) { split in
                HStack(spacing: 10) {
                    Text(split.isPartial ? Fmt.goal(.distance(meters: split.meters)) : "\(split.id)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .leading)
                    Text(Fmt.paceNumber(split.pace))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(width: 48, alignment: .leading)
                    ProgressView(value: min(1, fastest / split.pace))
                        .tint(split.pace <= fastest + 0.5 ? Brand.successText : Color.accentColor)
                    if elevation.indices.contains(split.id - 1) {
                        Text(elevationText(elevation[split.id - 1]))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 46, alignment: .trailing)
                    }
                    if let hr = split.heartRate {
                        Label("\(Int(hr.rounded()))", systemImage: "heart.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 58, alignment: .trailing)
                    }
                }
            }
        }
    }

    /// "+12 m", "−8 m" (ou em pés).
    private func elevationText(_ meters: Double) -> String {
        let value = Int((UnitSystem.isImperial ? meters * 3.28084 : meters).rounded())
        return (value > 0 ? "+" : value < 0 ? "−" : "") + "\(abs(value)) " + (UnitSystem.isImperial ? "ft" : "m")
    }

    // MARK: - Gráficos

    @ViewBuilder
    private func chartsSection(_ analysis: WorkoutAnalysis) -> some View {
        let average = analysis.totalMeters > 0 ? analysis.totalSeconds / (analysis.totalMeters / 1000) : 0
        let pacePoints = analysis.points.filter { ($0.pace ?? .infinity) <= average * 1.8 }
        if pacePoints.count > 3 {
            Section("Ritmo") {
                Chart(pacePoints) { p in
                    LineMark(x: .value("Minuto", p.seconds / 60), y: .value("Ritmo", p.pace ?? average))
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let v = value.as(Double.self) { Text(Fmt.paceNumber(v)) }
                        }
                    }
                }
                .chartXAxisLabel("min")
                .frame(height: 160)
                .padding(.vertical, 4)
            }
        }
        if analysis.hasHeartRate {
            Section("Frequência cardíaca") {
                Chart(analysis.points.filter { $0.heartRate != nil }) { p in
                    LineMark(x: .value("Minuto", p.seconds / 60), y: .value("FC", p.heartRate ?? 0))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Brand.dangerText)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxisLabel("min")
                .frame(height: 160)
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Zonas

    private func zonesSection(_ analysis: WorkoutAnalysis) -> some View {
        let total = max(1, analysis.zones.reduce(0) { $0 + $1.seconds })
        let colors: [Color] = [.gray, .blue, .green, .orange, .red]
        return Section {
            ForEach(analysis.zones.reversed()) { zone in
                HStack(spacing: 10) {
                    Text("Z\(zone.id)")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 28, alignment: .leading)
                    Text(zone.upper.map { "\(zone.lower)–\($0)" } ?? "\(zone.lower)+")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 64, alignment: .leading)
                    ProgressView(value: zone.seconds / total)
                        .tint(colors[zone.id - 1])
                    Text(Fmt.duration(zone.seconds))
                        .font(.caption.monospacedDigit())
                        .frame(width: 52, alignment: .trailing)
                }
            }
        } header: {
            Text("Zonas de frequência cardíaca")
        } footer: {
            Text("Zonas calculadas sobre \(Int(analysis.maxHeartRate.rounded())) bpm, a maior frequência cardíaca dos seus treinos do último ano.")
        }
    }
}
