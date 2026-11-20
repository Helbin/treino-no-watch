import Foundation
import Observation

/// Tênis da pessoa: os pares, qual foi usado em cada corrida e quantos quilômetros cada um tem.
/// Guarda no iPhone e, com conta, na nuvem (`/me/training/shoes`): o que muda aqui sobe; o resto vem de lá.
@Observable
final class ShoeStore {
    private(set) var shoes: [Shoe] = []
    /// Id da atividade no app Saúde → par usado.
    private(set) var assignments: [String: UUID] = [:]
    /// Corridas que a pessoa marcou como "sem tênis": não entram sozinhas no par padrão.
    private(set) var none: Set<String> = []
    /// Quilômetros de cada corrida ligada a um par, para o total sobreviver quando o app Saúde não a entrega mais.
    private(set) var knownKm: [String: Double] = [:]
    var message: String?

    private var deletedShoes: Set<UUID> = []
    private var pendingSet: Set<String> = []
    private var pendingRemove: Set<String> = []
    private var isSyncing = false

    private struct Saved: Codable {
        var shoes: [Shoe] = []
        var assignments: [String: UUID] = [:]
        var none: [String] = []
        var knownKm: [String: Double] = [:]
        var deletedShoes: [UUID] = []
        var pendingSet: [String] = []
        var pendingRemove: [String] = []
        var account: String?
    }

    private static let key = "tenis"
    private var account: String?

    init() { load() }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        shoes = saved.shoes
        assignments = saved.assignments
        none = Set(saved.none)
        knownKm = saved.knownKm
        deletedShoes = Set(saved.deletedShoes)
        pendingSet = Set(saved.pendingSet)
        pendingRemove = Set(saved.pendingRemove)
        account = saved.account
    }

    private func save() {
        let saved = Saved(shoes: shoes, assignments: assignments, none: Array(none), knownKm: knownKm,
                          deletedShoes: Array(deletedShoes), pendingSet: Array(pendingSet), pendingRemove: Array(pendingRemove),
                          account: account)
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.key)
    }

    // MARK: - Consultas

    var active: [Shoe] { shoes.filter { !$0.retired } }
    var retired: [Shoe] { shoes.filter(\.retired) }
    var defaultShoe: Shoe? { shoes.first { $0.isDefault && !$0.retired } }

    func shoe(for activityID: UUID) -> Shoe? {
        assignments[activityID.uuidString].flatMap { id in shoes.first { $0.id == id } }
    }

    func usedKm(_ shoe: Shoe) -> Double { ShoeMath.usedKm(shoe, assignments: assignments, known: knownKm) }
    func runCount(_ shoe: Shoe) -> Int { assignments.values.filter { $0 == shoe.id }.count }

    /// O par padrão está perto do limite ou passou dele.
    var warning: (shoe: Shoe, wear: ShoeMath.Wear, usedKm: Double)? {
        guard let shoe = defaultShoe else { return nil }
        let used = usedKm(shoe)
        let wear = ShoeMath.wear(usedKm: used, limitKm: shoe.limitKm)
        return wear == .fine ? nil : (shoe, wear, used)
    }

    // MARK: - Mudanças

    /// Cria ou altera um par. O primeiro par cadastrado vira o padrão.
    func upsert(_ shoe: Shoe) {
        var shoe = shoe
        shoe.name = shoe.name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        shoe.dirty = true
        if shoe.retired { shoe.isDefault = false }
        if let i = shoes.firstIndex(where: { $0.id == shoe.id }) {
            shoes[i] = shoe
        } else {
            if active.isEmpty && !shoe.retired { shoe.isDefault = true }
            shoes.append(shoe)
        }
        shoes = ShoeMath.normalized(shoes, preferring: shoe.isDefault ? shoe.id : nil)
        changed()
    }

    func delete(_ id: UUID) {
        shoes.removeAll { $0.id == id }
        for (activity, shoeID) in assignments where shoeID == id {
            assignments[activity] = nil
            pendingSet.remove(activity)
        }
        deletedShoes.insert(id)
        changed()
    }

    /// Liga uma corrida a um par, ou a nenhum (`nil`: a corrida não volta sozinha para o par padrão).
    func assign(_ activityID: UUID, km: Double?, to shoeID: UUID?) {
        let key = activityID.uuidString
        if let shoeID {
            assignments[key] = shoeID
            none.remove(key)
            if let km { knownKm[key] = km }
            pendingSet.insert(key)
            pendingRemove.remove(key)
        } else {
            assignments[key] = nil
            none.insert(key)
            pendingSet.remove(key)
            pendingRemove.insert(key)
        }
        markUsedDirty()
        changed()
    }

    private func changed() {
        save()
        Task { await sync() }
    }

    /// O total de km de um par mudou: ele sobe de novo com o número atualizado.
    private func markUsedDirty() {
        for i in shoes.indices where abs(usedKm(shoes[i]) - shoes[i].serverUsedKm) >= 0.01 {
            shoes[i].dirty = true
        }
    }

    // MARK: - App Saúde e nuvem

    /// Depois de ler o app Saúde: corridas novas entram no par padrão, os km são atualizados e tudo sincroniza.
    func refresh(runs: [ShoeRun]) async {
        for run in runs where assignments[run.id] != nil { knownKm[run.id] = run.km }
        let today = SkipRules.day(Calendar.current.dateComponents([.year, .month, .day], from: Date())) ?? ""
        let added = ShoeMath.autoAssign(runs: runs, assignments: assignments, none: none, defaultShoe: defaultShoe, today: today)
        let kmByID = Dictionary(runs.map { ($0.id, $0.km) }, uniquingKeysWith: { a, _ in a })
        for (activity, shoeID) in added {
            assignments[activity] = shoeID
            knownKm[activity] = kmByID[activity]
            pendingSet.insert(activity)
        }
        markUsedDirty()
        save()
        await sync()
    }

    /// Sobe o que mudou no aparelho e traz o que está na conta. Sem conta, não faz nada.
    func sync() async {
        guard ServerSettings.isSignedIn, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        // Outra conta neste aparelho: os pares daqui sobem para ela como novos.
        let current = (ServerSettings.currentUserID ?? "") + "@" + (ServerSettings.baseURL.host() ?? "")
        if account != current {
            account = current
            for i in shoes.indices { shoes[i].dirty = true }
            pendingSet = Set(assignments.keys)
        }
        do {
            for id in deletedShoes {
                try? await ServerClient.deleteShoe(id)
                deletedShoes.remove(id)
            }
            for shoe in shoes where shoe.dirty {
                let used = usedKm(shoe)
                try await ServerClient.putShoe(shoe, usedKm: used)
                if let i = shoes.firstIndex(where: { $0.id == shoe.id }), shoes[i] == shoe {
                    shoes[i].dirty = false
                    shoes[i].serverUsedKm = used
                }
            }
            let set = pendingSet.compactMap { key in assignments[key].map { (key, $0) } }
            let remove = Array(pendingRemove)
            let remote: RemoteShoes
            if set.isEmpty && remove.isEmpty {
                remote = try await ServerClient.shoes()
            } else {
                remote = try await ServerClient.assignShoes(set: set, remove: remove)
                pendingSet.subtract(set.map(\.0))
                pendingRemove.subtract(remove)
            }
            merge(remote)
            message = nil
        } catch ServerError.server(404, _, _) {
            // Servidor que ainda não tem os tênis: tudo continua guardado no aparelho e sobe quando ele tiver.
            message = nil
        } catch {
            message = String(localized: "Não consegui sincronizar os tênis: \(error.localizedDescription)")
        }
        save()
    }

    /// O que está na conta vale para tudo que não tem mudança local esperando para subir.
    private func merge(_ remote: RemoteShoes) {
        var merged: [Shoe] = []
        let local = Dictionary(shoes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for item in remote.shoes {
            guard let id = UUID(uuidString: item.id), !deletedShoes.contains(id) else { continue }
            if let mine = local[id], mine.dirty {
                merged.append(mine)
            } else {
                merged.append(Shoe(id: id, name: item.name, brand: item.brand ?? "", startedOn: item.startedOn,
                                   initialKm: item.initialKm, limitKm: item.limitKm, isDefault: item.isDefault,
                                   retired: item.retiredAt != nil, serverUsedKm: item.usedKm, dirty: false))
            }
        }
        // Pares criados aqui que ainda não subiram.
        let seen = Set(merged.map(\.id))
        merged.append(contentsOf: shoes.filter { !seen.contains($0.id) && $0.dirty })
        shoes = ShoeMath.normalized(merged)

        var links: [String: UUID] = [:]
        for item in remote.assignments {
            let key = item.activityId.uppercased()
            guard let shoeID = UUID(uuidString: item.shoeId), !pendingRemove.contains(key), !none.contains(key) else { continue }
            links[key] = shoeID
        }
        for key in pendingSet { links[key] = assignments[key] }
        assignments = links
    }
}
