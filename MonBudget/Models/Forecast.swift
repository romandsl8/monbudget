import Foundation

/// Un compte qui sera (ou est déjà) à découvert.
struct OverdraftWarning: Identifiable {
    let accountName: String
    let date: Date          // premier jour où le solde prévu est négatif
    let balance: Decimal    // solde prévu ce jour-là
    let isAlreadyNegative: Bool
    var id: String { accountName }
}

/// Solde d'un compte à la fin d'une semaine.
struct AccountBalance: Identifiable {
    let name: String
    let balance: Decimal
    var id: String { name }
}

/// Une semaine : ses échéances à pointer et le solde prévu de chaque compte à la fin.
struct WeekSummary: Identifiable {
    let start: Date
    let end: Date               // dernier jour de la semaine
    let occurrences: [Occurrence]
    let balances: [AccountBalance]
    var id: Date { start }

    var total: Decimal {
        var sum: Decimal = 0
        for item in balances { sum += item.balance }
        return sum
    }
    var income: Decimal { occurrences.filter { $0.amount > 0 }.total }
    var expenses: Decimal { -occurrences.filter { $0.amount < 0 }.total }
}

extension Ledger {
    /// Pour chaque compte, le premier jour (d'aujourd'hui à `end`) où le solde prévu devient négatif.
    func overdraftWarnings(from today: Date, through end: Date) -> [OverdraftWarning] {
        var result: [OverdraftWarning] = []
        let first = calendar.startOfDay(for: today)
        for part in parts {
            let points = part.engine.pendingProjection(from: first, through: end)
            guard let point = points.first(where: { $0.balance < 0 }) else { continue }
            result.append(OverdraftWarning(
                accountName: part.account.name,
                date: point.date,
                balance: point.balance,
                isAlreadyNegative: point.date <= first
            ))
        }
        result.sort { $0.date < $1.date }
        return result
    }

    /// `count` semaines à partir de celle qui contient `today`.
    /// Les échéances en retard (non cochées) sont rangées dans la première semaine.
    func weeks(from today: Date, count: Int) -> [WeekSummary] {
        guard count > 0,
              let firstWeek = calendar.dateInterval(of: .weekOfYear, for: today),
              let lastEnd = calendar.date(byAdding: .day, value: 7 * count - 1, to: firstWeek.start) else { return [] }

        // Échéances non pointées de chaque compte jusqu'à la dernière semaine.
        var pendingByPart: [[Occurrence]] = []
        for part in parts {
            var list: [Occurrence] = []
            for var occurrence in part.engine.checklist(through: lastEnd) where !occurrence.isCleared {
                occurrence.accountName = part.account.name
                list.append(occurrence)
            }
            pendingByPart.append(list)
        }

        var result: [WeekSummary] = []
        for index in 0..<count {
            guard let start = calendar.date(byAdding: .day, value: 7 * index, to: firstWeek.start),
                  let end = calendar.date(byAdding: .day, value: 6, to: start) else { continue }
            var occurrences: [Occurrence] = []
            var balances: [AccountBalance] = []
            for (partIndex, part) in parts.enumerated() {
                var balance = part.engine.startingBalance
                for occurrence in pendingByPart[partIndex] where occurrence.date <= end {
                    balance += occurrence.amount
                    let inWeek = occurrence.date >= start || index == 0
                    if inWeek { occurrences.append(occurrence) }
                }
                balances.append(AccountBalance(name: part.account.name, balance: balance))
            }
            occurrences.sort(by: BalanceEngine.isOrderedBefore)
            result.append(WeekSummary(start: start, end: end, occurrences: occurrences, balances: balances))
        }
        return result
    }
}
