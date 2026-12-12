import SwiftUI
import SwiftData

/// Liste des opérations + détail.
/// La liste est toujours affichée : à côté du détail quand l'écran est large (déplié),
/// en premier écran quand il est étroit (plié).
struct EntriesView: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [BudgetEntry]
    @Query(sort: Account.order) private var accounts: [Account]
    @AppStorage("entriesSort") private var sortRaw = EntrySort.nextDate.rawValue
    @AppStorage("entriesSortAscending") private var ascending = true
    /// "all" ou l'identifiant (`uid`) d'un compte.
    @AppStorage("entriesAccount") private var accountFilter = "all"
    @State private var selection: PersistentIdentifier?
    @State private var editorTarget: EditorTarget?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    enum EditorTarget: Identifiable {
        case new
        case edit(BudgetEntry)

        var id: String {
            switch self {
            case .new: "new"
            case .edit(let entry): "\(entry.persistentModelID.hashValue)"
            }
        }

        var entry: BudgetEntry? {
            if case .edit(let entry) = self { entry } else { nil }
        }
    }

    private var sort: EntrySort { EntrySort(rawValue: sortRaw) ?? .nextDate }
    private var filteredAccount: Account? { accounts.first { $0.uid == accountFilter } }

    private func visibleEntries() -> [BudgetEntry] {
        var list = entries
        if let account = filteredAccount {
            list = list.filter { $0.owner(in: accounts) === account }
        }
        return sort.sorted(list, ascending: ascending)
    }

    private var selectedEntry: BudgetEntry? {
        entries.first { $0.persistentModelID == selection }
    }

    private func accountName(_ entry: BudgetEntry) -> String? {
        accounts.current.count > 1 ? entry.owner(in: accounts)?.name : nil
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                // Écran large (déplié) : la liste reste toujours affichée à gauche, le détail à droite.
                HStack(spacing: 0) {
                    NavigationStack { entryList(compact: false) }
                        .frame(minWidth: 320, idealWidth: 380, maxWidth: 420)
                    Divider()
                    NavigationStack { detail }
                        .frame(maxWidth: .infinity)
                }
            } else {
                // Écran étroit (plié) : la liste, puis le détail en touchant une ligne.
                NavigationStack {
                    entryList(compact: true)
                        .navigationDestination(for: PersistentIdentifier.self) { id in
                            if let entry = entries.first(where: { $0.persistentModelID == id }) {
                                EntryDetailView(entry: entry, accountName: accountName(entry)) { editorTarget = .edit(entry) }
                            }
                        }
                }
            }
        }
        .sheet(item: $editorTarget) { target in
            NavigationStack {
                EntryEditorView(entry: target.entry, defaultAccount: filteredAccount)
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let entry = selectedEntry {
            EntryDetailView(entry: entry, accountName: accountName(entry)) { editorTarget = .edit(entry) }
        } else {
            ContentUnavailableView("Sélectionnez une opération", systemImage: "list.bullet.rectangle")
        }
    }

    @ViewBuilder
    private func row(_ entry: BudgetEntry, compact: Bool) -> some View {
        if compact {
            NavigationLink(value: entry.persistentModelID) {
                EntryRow(entry: entry, accountName: accountName(entry))
            }
        } else {
            EntryRow(entry: entry, accountName: accountName(entry))
                .tag(entry.persistentModelID)
        }
    }

    private func entryList(compact: Bool) -> some View {
        let list = visibleEntries()
        let expenses = list.filter { $0.kind == .expense }
        let incomes = list.filter { $0.kind == .income }
        return List(selection: compact ? nil : $selection) {
                if !expenses.isEmpty {
                    Section {
                        ForEach(expenses) { row($0, compact: compact) }
                            .onDelete { delete(expenses, at: $0) }
                    } header: {
                        Text("Dépenses (\(expenses.count))")
                    }
                }
                if !incomes.isEmpty {
                    Section {
                        ForEach(incomes) { row($0, compact: compact) }
                            .onDelete { delete(incomes, at: $0) }
                    } header: {
                        Text("Revenus (\(incomes.count))")
                    }
                }
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView {
                        Label("Aucune opération", systemImage: "tray")
                    } description: {
                        Text("Ajoutez vos prélèvements récurrents, votre salaire ou une dépense ponctuelle.")
                    } actions: {
                        Button("Ajouter une opération") { editorTarget = .new }
                            .buttonStyle(.borderedProminent)
                    }
                } else if list.isEmpty {
                    ContentUnavailableView("Aucune opération sur ce compte", systemImage: "tray")
                }
            }
            .navigationTitle("Opérations")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { sortMenu }
                ToolbarItem(placement: .primaryAction) {
                    Button("Ajouter", systemImage: "plus") { editorTarget = .new }
                }
            }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Trier par", selection: $sortRaw) {
                ForEach(EntrySort.allCases) { option in
                    Label(option.label, systemImage: option.systemImage).tag(option.rawValue)
                }
            }
            Picker("Ordre", selection: $ascending) {
                Text(sort.ascendingLabel).tag(true)
                Text(sort.descendingLabel).tag(false)
            }
            if accounts.current.count > 1 {
                Picker("Compte", selection: $accountFilter) {
                    Text("Tous les comptes").tag("all")
                    ForEach(accounts.current) { account in
                        Text(account.name).tag(account.uid)
                    }
                }
            }
        } label: {
            Label("Trier", systemImage: "arrow.up.arrow.down.circle")
        }
    }

    private func delete(_ source: [BudgetEntry], at offsets: IndexSet) {
        for index in offsets {
            let entry = source[index]
            if entry.persistentModelID == selection { selection = nil }
            context.delete(entry)
        }
    }
}

struct EntryRow: View {
    let entry: BudgetEntry
    var accountName: String? = nil

    var body: some View {
        let status = entry.installmentStatus()
        HStack(spacing: 12) {
            Image(systemName: entry.kind == .income ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .font(.title2)
                .foregroundStyle(entry.kind == .income ? .green : .red)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.format(entry.signedAmount, signed: true))
                if let status {
                    Text(remainingLabel(status))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
        }
        .opacity(entry.isActive ? 1 : 0.45)
    }

    /// Opération en plusieurs fois : total restant et nombre d'échéances restantes.
    private func remainingLabel(_ status: LoanStatus) -> String {
        if status.isFinished { return "terminé" }
        let verb = entry.kind == .income ? "reste à recevoir" : "reste"
        return "\(verb) \(Money.format(status.remainingAmount)) · \(status.remainingPayments)×"
    }

    private var subtitle: String {
        var parts = [entry.frequency.label]
        if !entry.isActive {
            parts.append("en pause")
        } else if let next = entry.nextDate() {
            parts.append("prochaine : " + next.formatted(.dateTime.day().month(.abbreviated)))
        } else {
            parts.append("terminée")
        }
        if let accountName {
            parts.append(accountName)
        }
        return parts.joined(separator: " · ")
    }
}

struct EntryDetailView: View {
    @Bindable var entry: BudgetEntry
    var accountName: String? = nil
    let onEdit: () -> Void

    private var nextDates: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
              let horizon = calendar.date(byAdding: .year, value: 3, to: today) else { return [] }
        return Array(entry.occurrenceDates(after: yesterday, through: horizon).prefix(12))
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Montant", value: Money.format(entry.signedAmount, signed: true))
                LabeledContent("Fréquence", value: entry.frequency.label)
                LabeledContent(entry.frequency == .once ? "Date" : "Première échéance",
                               value: entry.startDate.formatted(date: .long, time: .omitted))
                if let end = entry.endDate {
                    LabeledContent("Dernière échéance", value: end.formatted(date: .long, time: .omitted))
                }
                if let accountName {
                    LabeledContent("Compte", value: accountName)
                }
                if !entry.category.isEmpty {
                    LabeledContent("Catégorie", value: entry.category)
                }
                Toggle("Active", isOn: $entry.isActive)
            }
            if let status = entry.installmentStatus() {
                Section("Paiement en plusieurs fois") {
                    LabeledContent(entry.kind == .income ? "Restant à recevoir" : "Restant à payer",
                                   value: Money.format(status.remainingAmount))
                    LabeledContent("Échéances restantes", value: "\(status.remainingPayments) / \(status.totalPayments)")
                    LabeledContent("Total", value: Money.format(status.totalAmount))
                }
            }
            if !entry.note.isEmpty {
                Section("Note") { Text(entry.note) }
            }
            Section("Prochaines échéances") {
                if nextDates.isEmpty {
                    Text("Aucune échéance à venir").foregroundStyle(.secondary)
                }
                ForEach(nextDates, id: \.self) { date in
                    Text(date.formatted(date: .complete, time: .omitted))
                }
            }
        }
        .navigationTitle(entry.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Modifier", action: onEdit)
            }
        }
    }
}
