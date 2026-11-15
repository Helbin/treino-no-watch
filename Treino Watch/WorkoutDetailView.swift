import SwiftUI
import WorkoutKit

/// Detalhes de um treino: data/hora editáveis, descrição, envio ao relógio e compartilhamento.
struct WorkoutDetailView: View {
    let id: UUID
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(\.dismiss) private var dismiss

    @State private var showPreview = false
    @State private var exportURL: URL?
    @State private var linkURL: URL?
    @State private var linkError: String?
    @State private var isCreatingLink = false
    @State private var confirmDelete = false
    @State private var editor: EditorRequest?
    @State private var sendTo = false

    var body: some View {
        if let spec = store.workout(id: id) {
            content(spec)
        } else {
            ContentUnavailableView("Treino removido", systemImage: "calendar.badge.minus")
        }
    }

    @ViewBuilder
    private func content(_ spec: WorkoutSpec) -> some View {
        List {
            Section {
                LabeledContent("Atividade", value: spec.activity.label)
                if spec.activity == .running {
                    LabeledContent("Local", value: spec.isIndoor ? String(localized: "Esteira") : String(localized: "Ao ar livre"))
                }
                if spec.activity == .running && spec.totalMeters > 0 {
                    LabeledContent("Distância", value: Fmt.km(spec.totalMeters))
                }
                DatePicker("Dia e hora", selection: Binding(
                    get: { spec.fullDate ?? Date() },
                    set: { store.setDate(spec.id, to: $0) }
                ))
                HStack {
                    Text("Relógio")
                    Spacer()
                    StatusBadge(status: store.status(for: spec, health: health))
                }
            } footer: {
                Text("Mudou o dia ou a hora? O app reenvia ao relógio sozinho.")
            }

            if let done = health.match(for: spec) {
                Section {
                    DoneSummary(entry: done, spec: spec)
                }
            }

            Section("Descrição") {
                StepsDescription(spec: spec)
                    .padding(.vertical, 4)
            }

            Section {
                Button {
                    showPreview = true
                } label: {
                    Label("Abrir no relógio agora", systemImage: "applewatch")
                }
            } footer: {
                Text("Abre a prévia da Apple, de onde o treino vai direto para o app Exercício.")
            }

            Section {
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Compartilhar como planilha (.csv)", systemImage: "doc.text")
                    }
                }
                if ServerSettings.isSignedIn {
                    Button {
                        sendTo = true
                    } label: {
                        Label("Enviar para aluno, professor ou amigo", systemImage: "paperplane")
                    }
                    if let linkURL {
                        ShareLink(item: linkURL) {
                            Label("Enviar link do treino", systemImage: "link")
                        }
                    } else {
                        Button {
                            Task { await createLink(for: spec) }
                        } label: {
                            if isCreatingLink {
                                ProgressView()
                            } else {
                                Label("Criar link para compartilhar", systemImage: "link.badge.plus")
                            }
                        }
                        .disabled(isCreatingLink)
                    }
                }
                if let linkError {
                    Text(linkError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Compartilhar")
            } footer: {
                Text("A planilha vai por WhatsApp, e-mail ou AirDrop. O link abre uma página com o treino; quem tem o Treino no Watch importa com um toque. Com conta, você também manda direto para as pessoas conectadas.")
            }

            Section {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Apagar do calendário", systemImage: "trash")
                }
            }
        }
        .brandList()
        .navigationTitle(spec.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        editor = .edit(spec)
                    } label: {
                        Label("Editar", systemImage: "pencil")
                    }
                    Button {
                        editor = .duplicate(spec)
                    } label: {
                        Label("Duplicar", systemImage: "plus.square.on.square")
                    }
                } label: {
                    Text("Editar")
                }
            }
        }
        .sheet(item: $editor) { request in
            WorkoutEditorView(spec: request.spec, isNew: request.isNew)
        }
        .workoutPreview(WorkoutBuilder.plan(for: spec), isPresented: $showPreview)
        .sheet(isPresented: $sendTo) {
            SendToPersonSheet(spec: spec)
        }
        .confirmationDialog("Apagar “\(spec.name)”? Ele também sai do relógio.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) {
                store.delete(spec.id)
                dismiss()
            }
        }
        .task(id: spec.name) {
            exportURL = try? PlanExporter.fileURL(for: [spec], name: spec.name)
        }
    }

    private func createLink(for spec: WorkoutSpec) async {
        isCreatingLink = true
        defer { isCreatingLink = false }
        do {
            linkURL = try await ServerClient.share([TreinoDTO(spec: spec)], title: spec.name)
            linkError = nil
        } catch {
            linkError = error.localizedDescription
        }
    }
}
