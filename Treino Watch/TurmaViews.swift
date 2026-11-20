import PhotosUI
import SwiftUI

/// Contadores da turma no topo da aba Turma: quem está em dia, quem pede atenção e quem não treinou.
struct TurmaSummaryCard: View {
    let students: [Student]
    let overview: [String: StudentOverview]

    var body: some View {
        let known = students.compactMap { overview[$0.id] }
        let onTrack = known.filter { $0.attention.isEmpty }.count
        let attention = known.filter { !$0.attention.isEmpty }.count
        let missing = known.filter { o in
            o.attention.contains { $0.code == "NO_WORKOUTS_THIS_WEEK" || $0.code == "NOT_RECORDED" }
        }.count
        HStack(spacing: 8) {
            tile(onTrack, String(localized: "em dia"), Brand.successText)
            tile(attention, String(localized: "pedem atenção"), Brand.warningText)
            tile(missing, String(localized: "sem treinar"), Brand.dangerText)
        }
    }

    private func tile(_ value: Int, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(value)")
                .font(.title.weight(.black))
                .foregroundStyle(color)
            Text(label)
                .font(.caption.weight(.heavy))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Brand.corner, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Marca da assessoria (professor): nome e logo que os alunos podem pôr no cartão de compartilhamento.
struct BrandEditorSection: View {
    @Environment(AccountStore.self) private var account

    @State private var name = ""
    @State private var item: PhotosPickerItem?
    @State private var newLogo: Data?
    @State private var removeLogo = false
    @State private var useColor = false
    @State private var color = Brand.primary
    @State private var isSaving = false
    @State private var status: String?

    private var shownLogo: UIImage? {
        if let newLogo { return UIImage(data: newLogo) }
        if removeLogo { return nil }
        return account.user.flatMap { account.brandLogos[$0.id] }.flatMap(UIImage.init(data:))
    }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Group {
                    if let logo = shownLogo {
                        Image(uiImage: logo).resizable().scaledToFit()
                    } else {
                        Image(systemName: "photo").font(.title3).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 52, height: 52)
                .background(Brand.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
                TextField("Nome da assessoria", text: $name)
            }
            PhotosPicker(selection: $item, matching: .images) {
                Label(shownLogo == nil ? "Escolher logo" : "Trocar logo", systemImage: "photo.on.rectangle")
            }
            if shownLogo != nil {
                Button("Remover logo", role: .destructive) {
                    newLogo = nil
                    removeLogo = true
                }
            }
            Toggle("Usar a cor da assessoria", isOn: $useColor)
            if useColor {
                ColorPicker("Cor", selection: $color, supportsOpacity: false)
            }
            Button {
                Task { await save() }
            } label: {
                if isSaving { ProgressView() } else { Text("Salvar marca") }
            }
            .disabled(isSaving)
            if let status {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Marca da assessoria")
        } footer: {
            Text("Aparece no cartão que seus alunos compartilham nas redes e na página do seu convite. Prefira uma logo quadrada; ela é reduzida para caber.")
        }
        .task {
            name = account.myBrand?.name ?? ""
            if let saved = Color(hex: account.myBrand?.color) {
                color = saved
                useColor = true
            }
        }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            Task {
                guard let data = try? await picked.loadTransferable(type: Data.self), let small = Self.shrink(data) else {
                    status = String(localized: "Não consegui ler essa imagem.")
                    return
                }
                newLogo = small
                removeLogo = false
                status = nil
            }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await account.saveBrand(name: name.trimmingCharacters(in: .whitespaces), logo: newLogo, removeLogo: removeLogo,
                                        color: useColor ? color.hexString : "")
            newLogo = nil
            removeLogo = false
            status = String(localized: "Marca salva.")
        } catch {
            status = String(localized: "Não salvei: \(error.localizedDescription)")
        }
    }

    /// Reduz a imagem para caber em 256 × 256 e ficar abaixo do limite do servidor (200 KB).
    private static func shrink(_ data: Data) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, 256 / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        if let png = small.pngData(), png.count <= 190 * 1024 { return png }
        return small.jpegData(compressionQuality: 0.8)
    }
}

/// Equipe → Meus alunos → Minha assessoria: a marca que aparece no cartão e no painel dos alunos.
struct AssessoriaView: View {
    var body: some View {
        Form { Group {
            BrandEditorSection()
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Minha assessoria")
        .navigationBarTitleDisplayMode(.inline)
    }
}
