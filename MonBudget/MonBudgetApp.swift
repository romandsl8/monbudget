import SwiftUI
import SwiftData

@main
struct MonBudgetApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: [BudgetEntry.self, Account.self])
    }
}

enum AppTab: Hashable {
    case dashboard, summary, months, entries, credits, settings
}

/// Racine : barre d'onglets sur écran étroit (téléphone plié),
/// barre latérale quand la largeur est « regular » (téléphone déplié / iPad).
struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: Account.order) private var accounts: [Account]
    @State private var selection: AppTab = .dashboard
    @State private var showSetup = false
    private var legacy = AccountSettings()

    var body: some View {
        TabView(selection: $selection) {
            Tab("Solde", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.dashboard) {
                NavigationStack { DashboardView() }
            }
            Tab("Résumé", systemImage: "list.bullet.rectangle.portrait", value: AppTab.summary) {
                NavigationStack { SummaryView() }
            }
            Tab("Mois", systemImage: "calendar", value: AppTab.months) {
                MonthsView()
            }
            Tab("Opérations", systemImage: "arrow.left.arrow.right", value: AppTab.entries) {
                EntriesView()
            }
            Tab("Crédits", systemImage: "building.columns", value: AppTab.credits) {
                NavigationStack { CreditsView() }
            }
            Tab("Réglages", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .onAppear(perform: setUpAccounts)
        .sheet(isPresented: $showSetup) {
            NavigationStack { AccountEditorView(account: nil, isOnboarding: true) }
                .interactiveDismissDisabled()
        }
    }

    /// Premier lancement : création du premier compte. Ancienne version (un seul solde) :
    /// le solde enregistré devient le « Compte principal ».
    private func setUpAccounts() {
        guard accounts.isEmpty else { return }
        if legacy.isConfigured {
            let account = Account(name: "Compte principal",
                                  balance: legacy.startingBalance,
                                  trackingStart: legacy.trackingStart)
            context.insert(account)
            try? context.save()
        } else {
            showSetup = true
        }
    }
}
