import CoreLocation
import SwiftUI
import WorkoutKit

/// Detalhes de um treino: data/hora editáveis, descrição, envio ao relógio e compartilhamento.
struct WorkoutDetailView: View {
    let id: UUID
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(RunRecorder.self) private var recorder
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TrainingDevice.key) private var trainingDevice = ""

    @State private var showPreview = false
    @State private var exportURL: URL?
    @State private var linkURL: URL?
    @State private var linkError: String?
    @State private var isCreatingLink = false
    @State private var confirmDelete = false
    @State private var editor: EditorRequest?
    @State private var sendTo = false
    @Environment(RecordsStore.self) private var records
    @Environment(AccountStore.self) private var account
    @Environment(ShoeStore.self) private var shoes
    @State private var route: [CLLocation] = []
    @State private var sharingDone = false
    @State private var skipping = false

    var body: some View {
        if let spec = store.workout(id: id) {
            content(spec)
        } else {
            ContentUnavailableView("Treino removido", systemImage: "calendar.badge.minus")
        }
    }

    @ViewBuilder
    private func content(_ spec: WorkoutSpec) -> some View {
        // Quem não respondeu "Como você treina" vê os dois jeitos de começar.
        let usesPhone = TrainingDevice(rawValue: trainingDevice)?.usesPhone ?? false
        let done = health.match(for: spec)
        // O iPhone grava e guia por voz corrida ao ar livre (esteira não tem GPS).
        let canRecord = spec.activity == .running && !spec.isIndoor && done == nil
        let showWatch = !usesPhone && !spec.isRest
        List { Group {
            // Treino feito: o resultado e a análise abrem a tela, no lugar de "Abrir no relógio".
            if let done {
                Section {
                    DoneSummary(entry: done, spec: spec)
                    if done.activity == .running, !shoes.shoes.isEmpty {
                        ShoePickerRow(entry: done)
                    }
                }
                if route.count > 1 {
                    Section {
                        RouteMapView(locations: route)
                            .frame(height: 240)
                            .listRowInsets(EdgeInsets())
                    } footer: {
                        Text("Cores pelo ritmo: azul nos trechos mais lentos, vermelho nos mais rápidos.")
                    }
                }
                Section {
                    Button {
                        sharingDone = true
                    } label: {
                        Label("Compartilhar o treino feito", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
                .task(id: done.id) {
                    if !done.isIndoor { route = await health.routeWhenReady(for: done) }
                }
                .sheet(isPresented: $sharingDone) {
                    let record = records.records(setBy: done.id).first.map(WorkoutDoneView.recordText)
                    ShareCardSheet(stats: ShareCardStats(title: spec.name,
                                                         date: Fmt.format(done.start, "EEEE, d/M"),
                                                         distance: done.meters.flatMap { $0 > 0 ? Fmt.km($0) : nil },
                                                         duration: Fmt.duration(done.duration),
                                                         pace: done.pace.map { Fmt.paceUnit($0) },
                                                         record: record),
                                   locations: route, brands: ShareCardStats.brands(account))
                }
            } else if let skip = store.skip(for: spec) {
                Section {
                    SkipNote(skip: skip) { store.undoSkip(spec.id) }
                }
            } else if showWatch || canRecord {
                Section {
                    VStack(spacing: 10) {
                        if showWatch {
                            Button {
                                showPreview = true
                            } label: {
                                Label("Abrir no relógio", systemImage: "applewatch")
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                        if canRecord {
                            if showWatch {
                                Button {
                                    recorder.prepare(spec)
                                } label: {
                                    Label("Gravar com o iPhone", systemImage: "iphone.radiowaves.left.and.right")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.bordered)
                            } else {
                                Button {
                                    recorder.prepare(spec)
                                } label: {
                                    Label("Gravar com o iPhone", systemImage: "iphone.radiowaves.left.and.right")
                                }
                                .buttonStyle(PrimaryButtonStyle())
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } footer: {
                    if showWatch {
                        Text("Abrir no relógio mostra a prévia da Apple, de onde o treino vai direto para o app Exercício.")
                    }
                }
            }

            Section {
                WorkoutOriginInfo(spec: spec)
                LabeledContent("Atividade", value: spec.activity.label)
                if spec.activity == .running {
                    LabeledContent("Local", value: spec.isIndoor ? String(localized: "Esteira") : String(localized: "Ao ar livre"))
                }
                if spec.activity == .running && spec.totalMeters > 0 {
                    LabeledContent("Distância", value: Fmt.km(spec.totalMeters))
                }
                if let done {
                    // Treino feito: vale o dia e a hora em que aconteceu, e não dá mais para mudar.
                    LabeledContent("Feito em", value: "\(Fmt.dayTitle(done.start)) · \(Fmt.time(done.start))")
                } else {
                    DatePicker("Dia e hora", selection: Binding(
                        get: { spec.fullDate ?? Date() },
                        set: { store.setDate(spec.id, to: $0) }
                    ))
                    if !spec.isRest {
                        HStack {
                            Text("Relógio")
                            Spacer()
                            StatusBadge(status: store.status(for: spec, health: health))
                        }
                    }
                }
            } footer: {
                if spec.isRest {
                    Text("Descanso programado: não vai ao relógio e não conta como treino.")
                } else if done == nil {
                    Text("Mudou o dia ou a hora? O app reenvia ao relógio sozinho.")
                }
            }

            Section("Descrição") {
                StepsDescription(spec: spec)
                    .padding(.vertical, 4)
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
                    ErrorNote(text: linkError).errorRow()
                }
            } header: {
                Text("Compartilhar")
            } footer: {
                Text("A planilha vai por WhatsApp, e-mail ou AirDrop. O link abre uma página com o treino; quem tem o SportOS Training importa com um toque. Com conta, você também manda direto para as pessoas conectadas.")
            }

            Section {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label("Apagar do calendário", systemImage: "trash")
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
        .navigationTitle(spec.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Editar") { editor = .edit(spec) }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button {
                    editor = .duplicate(spec)
                } label: {
                    Label("Duplicar", systemImage: "plus.square.on.square")
                }
            }
            if done == nil, !spec.isRest, spec.fullDate != nil, store.skip(for: spec) == nil {
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        skipping = true
                    } label: {
                        Label("Pular treino…", systemImage: "minus.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $skipping) {
            SkipSheet(spec: spec)
        }
        .sheet(item: $editor) { request in
            WorkoutEditorView(spec: request.spec, isNew: request.isNew,
                              lockDate: !request.isNew && health.match(for: request.spec) != nil)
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
            linkURL = try await ServerClient.share([WireWorkout(spec: spec)], title: spec.name)
            linkError = nil
        } catch {
            linkError = error.localizedDescription
        }
    }
}
