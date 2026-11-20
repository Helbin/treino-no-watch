import SwiftUI

// Quem prescreveu cada treino, o ajuste do atleta num treino de treinador (com o motivo, que o treinador lê) e a
// escolha de qual treino a pessoa fez quando o dia tem mais de um.

/// "Ajustado por … em d/M", o motivo e o que o treinador tinha prescrito.
struct AdjustmentNote: View {
    let adjustment: WorkoutAdjustment
    /// Nome do aluno, na tela do professor. Vazio = a própria pessoa.
    var byAthlete: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: "pencil.line")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Brand.warningText)
            Text("Motivo: “\(adjustment.reason)”")
                .font(.caption)
            if let original = adjustment.original?.spec(id: UUID()) {
                Text("Prescrito: \(original.name) · \(Fmt.summary(original))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String {
        let day = ISO8601DateFormatter.parse(adjustment.at).map { Fmt.format($0, "d/M") } ?? ""
        if let byAthlete, !byAthlete.isEmpty { return String(localized: "Ajustado por \(byAthlete) em \(day)") }
        return String(localized: "Você ajustou em \(day)")
    }
}

/// Linha com o autor do treino (quando não é a própria pessoa), o ajuste em vigor e, num dia com mais de um treino
/// da mesma modalidade, a escolha de qual deles conta como feito.
struct WorkoutOriginInfo: View {
    let spec: WorkoutSpec
    @Environment(PlanStore.self) private var store

    var body: some View {
        let origin = store.origin(of: spec.id)
        let rivals = store.siblings(of: spec)
        if origin?.author.type != nil && origin?.author.type != "ATHLETE" || origin?.adjustment != nil || !rivals.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if let author = origin?.author, author.type != "ATHLETE" {
                    Label(author.isCoach ? String(localized: "Prescrito por \(author.label)") : String(localized: "Criado pelo seu Claude"),
                          systemImage: author.isCoach ? "person.badge.shield.checkmark" : "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if let adjustment = origin?.adjustment {
                    AdjustmentNote(adjustment: adjustment)
                }
                if !rivals.isEmpty {
                    if store.isChosen(spec.id) {
                        Label("É este que conta como feito hoje", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Brand.successText)
                    } else {
                        Button {
                            store.choose(spec)
                        } label: {
                            Label("Há outro treino neste dia. Vou fazer este", systemImage: "hand.point.up.left")
                                .font(.caption.weight(.semibold))
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}

/// Cartão da aba Hoje: a pessoa mudou (ou moveu) um treino de um treinador sem dizer o motivo. A mudança só sobe com
/// o motivo, e o treinador é avisado; ou a pessoa desfaz.
struct ReasonNeededCard: View {
    @Environment(PlanStore.self) private var store
    @State private var reasons: [UUID: String] = [:]

    var body: some View {
        ForEach(store.awaitingReason, id: \.self) { id in
            if let spec = store.workout(id: id) {
                card(spec)
            }
        }
    }

    private func card(_ spec: WorkoutSpec) -> some View {
        let author = store.origin(of: spec.id)?.author.label ?? String(localized: "seu treinador")
        let text = Binding(get: { reasons[spec.id] ?? "" }, set: { reasons[spec.id] = $0 })
        return VStack(alignment: .leading, spacing: 8) {
            Label("Qual o motivo da mudança?", systemImage: "pencil.line")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Brand.warningText)
            Text("Você mudou “\(spec.name)”, prescrito por \(author). A mudança só é enviada com o motivo, e \(author) é avisado(a) e lê o que você escrever.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Ex.: dormi mal, vou fazer 10 km em vez de 12", text: text, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(BrandFieldStyle())
            HStack {
                Button("Enviar") {
                    store.setAdjustmentReason(text.wrappedValue, for: spec.id)
                    reasons[spec.id] = nil
                }
                .buttonStyle(CompactPrimaryButtonStyle())
                .disabled(text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
                Button("Desfazer a mudança") {
                    store.undoAdjustment(spec.id)
                    reasons[spec.id] = nil
                }
                .frame(minHeight: 44)
            }
            .font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Brand.warningSoft, in: RoundedRectangle(cornerRadius: 14))
    }
}
