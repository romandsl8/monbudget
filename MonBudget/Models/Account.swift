import Foundation
import SwiftData

/// Un compte bancaire : son solde actuel et le jour à partir duquel on suit ses échéances.
///
/// `balance` est le solde réel du compte : saisi à la main, puis ajusté à chaque échéance cochée.
/// `trackingStart` ne bouge pas quand on corrige le solde : toutes les échéances postérieures
/// restent « à venir » tant qu'elles ne sont pas cochées, même si leur date est dépassée.
@Model
final class Account {
    var uid: String = UUID().uuidString
    var name: String = ""
    var balance: Decimal = 0
    var trackingStart: Date = Date.now
    var sortIndex: Int = 0
    var createdAt: Date = Date.now
    /// Épargne (livret…) : comptée dans le solde total, mais pas dans le reste à dépenser.
    var isSavings: Bool = false
    @Relationship(deleteRule: .nullify, inverse: \BudgetEntry.account)
    var entries: [BudgetEntry]? = []

    init(name: String, balance: Decimal, trackingStart: Date, sortIndex: Int = 0) {
        self.name = name
        self.balance = balance
        self.trackingStart = trackingStart
        self.sortIndex = sortIndex
    }
}

extension Account {
    /// Ordre d'affichage des comptes.
    static var order: [SortDescriptor<Account>] {
        [SortDescriptor(\Account.sortIndex), SortDescriptor(\Account.createdAt)]
    }
}

extension BudgetEntry {
    /// Compte de l'opération ; sans compte, elle est rattachée au premier compte courant.
    func owner(in accounts: [Account]) -> Account? {
        account ?? accounts.first { !$0.isSavings } ?? accounts.first
    }
}

extension Array where Element == Account {
    /// Comptes courants (hors épargne).
    var current: [Account] { filter { !$0.isSavings } }
    var savings: [Account] { filter(\.isSavings) }

    var totalBalance: Decimal {
        var total: Decimal = 0
        for account in self { total += account.balance }
        return total
    }
}

/// Plusieurs comptes vus ensemble (ou un seul) : un moteur de solde par compte, résultats additionnés.
struct Ledger {
    struct Part {
        let account: Account
        let engine: BalanceEngine
    }

    let parts: [Part]
    var calendar: Calendar = .current

    /// `scope` : un seul compte, ou nil pour tous les comptes courants (l'épargne est à part).
    static func make(accounts: [Account], entries: [BudgetEntry], scope: Account? = nil,
                     calendar: Calendar = .current) -> Ledger {
        var parts: [Part] = []
        for account in accounts {
            if let scope {
                if scope !== account { continue }
            } else if account.isSavings {
                continue
            }
            let mine = entries.filter { $0.owner(in: accounts) === account }
            let engine = BalanceEngine(startingBalance: account.balance,
                                       referenceDate: account.trackingStart,
                                       entries: mine,
                                       calendar: calendar)
            parts.append(Part(account: account, engine: engine))
        }
        return Ledger(parts: parts, calendar: calendar)
    }

    /// Solde actuel cumulé.
    var balance: Decimal {
        var total: Decimal = 0
        for part in parts { total += part.engine.startingBalance }
        return total
    }

    var entries: [BudgetEntry] {
        var result: [BudgetEntry] = []
        for part in parts { result.append(contentsOf: part.engine.entries) }
        return result
    }

    /// Échéances à pointer de tous les comptes, triées, avec le nom du compte.
    func checklist(through end: Date) -> [Occurrence] {
        var result: [Occurrence] = []
        for part in parts {
            for var occurrence in part.engine.checklist(through: end) {
                occurrence.accountName = part.account.name
                result.append(occurrence)
            }
        }
        result.sort(by: BalanceEngine.isOrderedBefore)
        return result
    }

    /// Solde prévu à la fin du jour `end` : solde actuel + échéances non pointées jusque-là.
    func leftToSpend(through end: Date) -> Decimal {
        balance + checklist(through: end).filter { !$0.isCleared }.total
    }

    func pendingProjection(from start: Date, through end: Date) -> [BalancePoint] {
        var result: [BalancePoint] = []
        for part in parts {
            let points = part.engine.pendingProjection(from: start, through: end)
            if result.isEmpty {
                result = points
            } else {
                var merged: [BalancePoint] = []
                for (lhs, rhs) in zip(result, points) {
                    merged.append(BalancePoint(date: lhs.date, balance: lhs.balance + rhs.balance))
                }
                result = merged
            }
        }
        return result
    }

    /// Revenus et dépenses du mois civil, tous les comptes du périmètre confondus.
    func monthSummary(containing date: Date) -> MonthSummary {
        BalanceEngine(startingBalance: 0, referenceDate: date, entries: entries, calendar: calendar)
            .monthSummary(containing: date)
    }
}
