import SwiftUI

/// Confirmação de uma importação (planilha, link, Claude ou envio de alguém) que mexe em dias que já têm treino:
/// - mesma modalidade no mesmo dia: substituir ou manter;
/// - outra modalidade no mesmo dia: mostra e deixa escolher o que sai do calendário.
struct ImportReviewView: View {
    let pending: PendingImport
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var removing: Set<UUID> = []

    private var hasReplacements: Bool { !pending.replacements.isEmpty }
    /// Envio de uma pessoa ou do Claude: fica guardado na caixa de entrada e volta a aparecer.
    private var canDecideLater: Bool { !pending.inboxIDs.isEmpty }

    var body: some View {
        NavigationStack {
            List { Group {
                Section {
                    Text(intro)
                        .font(.subheadline)
                }

                if hasReplacements {
                    Section("Vão ser substituídos") {
                        ForEach(pending.replacements) { replacement in
                            VStack(alignment: .leading, spacing: 4) {
                                if let date = replacement.incoming.fullDate {
                                    Text(Fmt.dayTitle(date).capitalized)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.secondary)
                                }
                                ForEach(replacement.old) { old in
                                    Label(old.name, systemImage: "minus.circle.fill")
                                        .foregroundStyle(Brand.dangerText)
                                }
                                Label(replacement.incoming.name, systemImage: "plus.circle.fill")
                                    .foregroundStyle(Brand.successText)
                            }
                            .font(.subheadline)
                            .padding(.vertical, 2)
                        }
                    }
                }

                if !pending.sameDay.isEmpty {
                    Section {
                        ForEach(pending.sameDay) { old in
                            Toggle(isOn: Binding(
                                get: { removing.contains(old.id) },
                                set: { on in
                                    if on { removing.insert(old.id) } else { removing.remove(old.id) }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(old.name)
                                        .font(.subheadline.weight(.semibold))
                                    if let date = old.fullDate {
                                        Text(Fmt.dayTitle(date).capitalized + (old.date?.hour != nil ? " · \(Fmt.time(date))" : ""))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Já estão nesses dias")
                    } footer: {
                        Text("São de outra modalidade, por isso não são trocados sozinhos. Ligue os que devem sair do calendário (por exemplo, se o novo treino era para substituir este).")
                    }
                }

                if !pending.additions.isEmpty || pending.unchanged > 0 {
                    Section {
                        if !pending.additions.isEmpty {
                            Text("Entram \(pending.additions.count) treino(s) novo(s): " +
                                 pending.additions.map(\.name).joined(separator: ", ") + ".")
                        }
                        if pending.unchanged > 0 {
                            Text("\(pending.unchanged) treino(s) já estavam iguais no calendário.")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                Section {
                    if hasReplacements {
                        Button {
                            store.apply(pending, replace: true, removing: removing)
                            dismiss()
                        } label: {
                            Label("Substituir pelos novos", systemImage: "arrow.triangle.swap")
                        }
                        Button {
                            store.apply(pending, replace: false, removing: removing)
                            dismiss()
                        } label: {
                            Label("Manter os atuais", systemImage: "hand.raised")
                        }
                    } else {
                        Button {
                            store.apply(pending, replace: true, removing: removing)
                            dismiss()
                        } label: {
                            Label(removing.isEmpty ? "Importar e manter os que já estão" : "Importar e tirar \(removing.count) treino(s)",
                                  systemImage: "square.and.arrow.down")
                        }
                    }
                    Button(role: .destructive) {
                        store.discard(pending)
                        dismiss()
                    } label: {
                        Label("Descartar esta importação", systemImage: "xmark")
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("O que sai do calendário também sai do relógio, e os novos são enviados no lugar.")
                        if canDecideLater {
                            Text("“Decidir depois” guarda o envio: ele volta a aparecer na próxima vez que o app abrir.")
                        }
                    }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .navigationTitle(hasReplacements ? "Substituir treinos?" : "Revisar importação")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if canDecideLater {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Decidir depois") { dismiss() }
                    }
                }
            }
        }
        // Planilha ou link não voltam sozinhos: a pessoa escolhe entre importar e descartar.
        .interactiveDismissDisabled(!canDecideLater)
    }

    private var intro: String {
        if hasReplacements {
            return String(localized: "\(pending.source) tem \(pending.replacements.count) treino(s) em dias que já têm treino da mesma modalidade.")
        }
        return String(localized: "\(pending.source) coloca treino(s) em dias que já têm outro treino. Confira se algum deve sair.")
    }
}
