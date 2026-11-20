import SwiftUI

/// "Não vou fazer este treino": a pessoa escolhe o motivo e, se quiser, escreve uma frase.
/// Em treino de treinador, o motivo vai para quem prescreveu.
struct SkipSheet: View {
    let spec: WorkoutSpec
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var reason: SkipReason?
    @State private var note = ""
    @State private var done = false

    /// Quem prescreveu, quando não foi a própria pessoa.
    private var coach: String? {
        guard let origin = store.origin(of: spec.id), origin.adjustable else { return nil }
        return origin.author.label
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    ForEach(SkipReason.allCases) { item in
                        Button {
                            reason = item
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.icon)
                                    .frame(width: 26)
                                    .foregroundStyle(.secondary)
                                Text(item.label)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if reason == item {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.bold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(reason == item ? .isSelected : [])
                    }
                } header: {
                    Text("Por quê?")
                }
                Section {
                    TextField("Quer contar mais? (opcional)", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                } footer: {
                    if let coach {
                        Text("\(coach) é avisado(a) e lê o motivo. O treino sai do relógio e continua no calendário; dá para desfazer.")
                    } else {
                        Text("O treino sai do relógio e continua no calendário, marcado como “não vou fazer”. Dá para desfazer.")
                    }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Não vou fazer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirmar") {
                        guard let reason else { return }
                        store.skipWorkout(spec.id, reason: reason, note: note)
                        done = true
                        dismiss()
                    }
                    .disabled(reason == nil || note.count > SkipRules.maxNote)
                }
            }
        }
        .presentationDetents([.large])
        .sensoryFeedback(.success, trigger: done)
    }
}

/// O "não vou fazer" de um treino, com o motivo e o botão de desfazer.
struct SkipNote: View {
    let skip: WorkoutSkip
    let onUndo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("Não vou fazer · \(skip.reason.label)")
            } icon: {
                Image(systemName: "minus.circle.fill")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            if !skip.note.isEmpty {
                Text(verbatim: "“\(skip.note)”")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button("Desfazer", action: onUndo)
                .font(.footnote.weight(.bold))
                .frame(minHeight: 44)
        }
    }
}
