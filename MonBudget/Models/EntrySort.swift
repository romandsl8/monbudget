import Foundation

/// Tri de la liste des opérations.
enum EntrySort: String, CaseIterable, Identifiable {
    case nextDate
    case name
    case amount
    case remaining
    case category

    var id: Self { self }

    var label: String {
        switch self {
        case .nextDate: "Prochaine échéance"
        case .name: "Nom"
        case .amount: "Montant"
        case .remaining: "Restant à payer"
        case .category: "Catégorie"
        }
    }

    var systemImage: String {
        switch self {
        case .nextDate: "calendar"
        case .name: "textformat"
        case .amount: "eurosign"
        case .remaining: "hourglass"
        case .category: "tag"
        }
    }

    var ascendingLabel: String {
        switch self {
        case .nextDate: "La plus proche d'abord"
        case .name, .category: "De A à Z"
        case .amount, .remaining: "Du plus petit au plus grand"
        }
    }

    var descendingLabel: String {
        switch self {
        case .nextDate: "La plus lointaine d'abord"
        case .name, .category: "De Z à A"
        case .amount, .remaining: "Du plus grand au plus petit"
        }
    }

    /// Trie les opérations. Celles sans valeur (pas de prochaine échéance, pas de restant,
    /// pas de catégorie) vont toujours à la fin ; à égalité, ordre alphabétique.
    func sorted(_ entries: [BudgetEntry], ascending: Bool,
                today: Date = .now, calendar: Calendar = .current) -> [BudgetEntry] {
        struct Item {
            let entry: BudgetEntry
            let date: Date?
            let number: Decimal?
            let text: String?
        }
        var items: [Item] = []
        for entry in entries {
            switch self {
            case .nextDate:
                items.append(Item(entry: entry, date: entry.nextDate(from: today, calendar: calendar), number: nil, text: nil))
            case .name:
                items.append(Item(entry: entry, date: nil, number: nil, text: entry.name))
            case .amount:
                items.append(Item(entry: entry, date: nil, number: entry.amount, text: nil))
            case .remaining:
                let status = entry.installmentStatus(today: today, calendar: calendar)
                items.append(Item(entry: entry, date: nil, number: status?.remainingAmount, text: nil))
            case .category:
                items.append(Item(entry: entry, date: nil, number: nil, text: entry.category.isEmpty ? nil : entry.category))
            }
        }

        items.sort { lhs, rhs in
            let decided: Bool?
            switch self {
            case .nextDate: decided = Self.order(lhs.date, rhs.date, ascending: ascending)
            case .amount, .remaining: decided = Self.order(lhs.number, rhs.number, ascending: ascending)
            case .name, .category: decided = Self.textOrder(lhs.text, rhs.text, ascending: ascending)
            }
            if let decided { return decided }
            return lhs.entry.name.localizedStandardCompare(rhs.entry.name) == .orderedAscending
        }

        var result: [BudgetEntry] = []
        for item in items { result.append(item.entry) }
        return result
    }

    /// nil = égalité (départager autrement).
    private static func order<T: Comparable>(_ lhs: T?, _ rhs: T?, ascending: Bool) -> Bool? {
        switch (lhs, rhs) {
        case let (l?, r?):
            if l == r { return nil }
            return ascending ? l < r : l > r
        case (nil, nil): return nil
        case (nil, _): return false
        case (_, nil): return true
        }
    }

    private static func textOrder(_ lhs: String?, _ rhs: String?, ascending: Bool) -> Bool? {
        switch (lhs, rhs) {
        case let (l?, r?):
            let result = l.localizedStandardCompare(r)
            if result == .orderedSame { return nil }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        case (nil, nil): return nil
        case (nil, _): return false
        case (_, nil): return true
        }
    }
}
