import SwiftUI
import SwiftData

/// Réglages : les comptes bancaires et leur solde.
struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [BudgetEntry]
    @Query(sort: Account.order) private var accounts: [Account]
    @State private var showNewAccount = false
    @State private var accountToDelete: Account?

    private var total: Decimal {
        var sum: Decimal = 0
        for account in accounts { sum += account.balance }
        return sum
    }

    var body: some View {
        Form {
            Section {
                ForEach(accounts) { account in
                    NavigationLink {
                        AccountEditorView(account: account)
                    } label: {
                        LabeledContent(account.name, value: Money.format(account.balance))
                    }
                }
                .onDelete { offsets in
                    guard accounts.count > 1, let index = offsets.first else { return }
                    accountToDelete = accounts[index]
                }
                Button("Ajouter un compte", systemImage: "plus") { showNewAccount = true }
            } header: {
                Text("Comptes")
            } footer: {
                Text("Chaque opération est rattachée à un compte. Le solde dynamique est calculé pour chaque compte et pour l'ensemble.")
            }

            Section("Résumé") {
                LabeledContent("Opérations enregistrées", value: "\(entries.count)")
                if accounts.count > 1 {
                    LabeledContent("Solde total", value: Money.format(total))
                }
            }
        }
        .navigationTitle("Réglages")
        .sheet(isPresented: $showNewAccount) {
            NavigationStack { AccountEditorView(account: nil) }
        }
        .confirmationDialog(
            "Supprimer le compte « \(accountToDelete?.name ?? "") » ?",
            isPresented: Binding(get: { accountToDelete != nil }, set: { if !$0 { accountToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Supprimer le compte", role: .destructive, action: deleteAccount)
        } message: {
            Text("Ses opérations ne sont pas supprimées : elles sont rattachées au compte « \(replacement?.name ?? "") ».")
        }
    }

    private var replacement: Account? {
        accounts.first { $0 !== accountToDelete }
    }

    private func deleteAccount() {
        guard let account = accountToDelete, let target = replacement else { return }
        for entry in entries where entry.owner(in: accounts) === account {
            entry.account = target
        }
        context.delete(account)
        accountToDelete = nil
    }
}

/// Création ou modification d'un compte. Sert aussi d'écran d'accueil au premier lancement.
struct AccountEditorView: View {
    let account: Account?
    var isOnboarding = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: Account.order) private var accounts: [Account]
    @State private var name: String
    @State private var balanceText: String
    @State private var trackingStart: Date

    init(account: Account?, isOnboarding: Bool = false) {
        self.account = account
        self.isOnboarding = isOnboarding
        _name = State(initialValue: account?.name ?? (isOnboarding ? "Compte courant" : ""))
        _balanceText = State(initialValue: account.map { Money.editableText($0.balance) } ?? "")
        _trackingStart = State(initialValue: account?.trackingStart ?? .now)
    }

    private var parsedBalance: Decimal? { Money.parse(balanceText) }
    private var canSave: Bool {
        parsedBalance != nil && !name.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        Form {
            if isOnboarding {
                Section {
                    Text("Indiquez le solde de votre compte tel qu'il apparaît dans votre banque. Vous pourrez ajouter un deuxième compte dans les Réglages.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Compte") {
                TextField("Nom (ex. Caisse d'Épargne)", text: $name)
                    .textInputAutocapitalization(.words)
            }

            Section {
                HStack {
                    TextField("Solde (ex. 1250,40 ou -80)", text: $balanceText)
                        .keyboardType(.numbersAndPunctuation)
                    Text(Locale.current.currencySymbol ?? "€")
                        .foregroundStyle(.secondary)
                }
                DatePicker(account == nil ? "Constaté le" : "Échéances suivies depuis le",
                           selection: $trackingStart, displayedComponents: .date)
            } header: {
                Text("Solde actuel")
            } footer: {
                Text("Les opérations prévues après cette date restent « à venir » tant que vous ne les avez pas cochées, même si leur date est dépassée.")
            }
        }
        .navigationTitle(account == nil ? (isOnboarding ? "Bienvenue" : "Nouveau compte") : "Compte")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isOnboarding && account == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isOnboarding ? "Commencer" : "Enregistrer", action: save)
                    .disabled(!canSave)
            }
        }
    }

    private func save() {
        guard let balance = parsedBalance else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let start = Calendar.current.startOfDay(for: trackingStart)
        if let account {
            account.name = trimmed
            account.balance = balance
            account.trackingStart = start
        } else {
            var nextIndex = 0
            for existing in accounts { nextIndex = max(nextIndex, existing.sortIndex + 1) }
            context.insert(Account(name: trimmed, balance: balance, trackingStart: start, sortIndex: nextIndex))
        }
        dismiss()
    }
}
