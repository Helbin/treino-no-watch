import Foundation

// MARK: - Comparação de datas sem depender do símbolo novo do iOS 27.2

/// O SDK do iOS 27.2 (Xcode 27.2) traz `Date.>=` e `Date.<=` próprios, "back-deployed": o app usa a cópia embutida
/// em sistemas antigos e o símbolo do sistema a partir do iOS 27.2. Betas antigos do iOS 27.2 (ex.: 24B5089g) dizem
/// ser 27.2 mas ainda não têm o símbolo, e o app fechava com EXC_BAD_ACCESS no endereço 0 ao comparar datas
/// (crash do build 1.0 (2611101820) em 10/11/2026, em `PlanStore.statusesForCloud` e `nextWorkout`).
/// Estas versões do módulo têm prioridade sobre as da Foundation e não dependem do sistema.
/// Pode remover quando o mínimo de iOS suportado pelo app for um que já tenha o símbolo (iOS 27.2 final).
extension Date {
    @inline(__always)
    static func >= (lhs: Date, rhs: Date) -> Bool {
        lhs.timeIntervalSinceReferenceDate >= rhs.timeIntervalSinceReferenceDate
    }

    @inline(__always)
    static func <= (lhs: Date, rhs: Date) -> Bool {
        lhs.timeIntervalSinceReferenceDate <= rhs.timeIntervalSinceReferenceDate
    }
}
