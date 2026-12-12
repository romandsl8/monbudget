import SwiftUI
import SwiftData

/// Onglet « Résumé » : semaine par semaine, les échéances à venir et le solde prévu de chaque compte.
struct SummaryView: View {
    @Query private var entries: [BudgetEntry]
    @Query(sort: Account.order) private var accounts: [Account]
    @AppStorage("summaryWeeks") private var weekCount = 8

    var body: some View {
        let ledger = Ledger.make(accounts: accounts, entries: entries)
        let weeks = ledger.weeks(from: .now, count: weekCount)
        let savings = accounts.savings.totalBalance
        let hasSavings = !accounts.savings.isEmpty
        ScrollView {
            VStack(spacing: 16) {
                OverdraftBanner(accounts: accounts, entries: entries)
                todayCard(hasSavings: hasSavings)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 16, alignment: .top)], spacing: 16) {
                    ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                        WeekCard(week: week, index: index,
                                 showsAccounts: ledger.parts.count > 1,
                                 savings: hasSavings ? savings : nil)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Résumé")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Période", selection: $weekCount) {
                        Text("4 semaines").tag(4)
                        Text("8 semaines").tag(8)
                        Text("13 semaines").tag(13)
                        Text("26 semaines").tag(26)
                    }
                } label: {
                    Label("Période", systemImage: "calendar.badge.clock")
                }
            }
        }
    }

    private func todayCard(hasSavings: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Aujourd'hui")
                .font(.headline)
            ForEach(accounts) { account in
                HStack {
                    Label(account.name, systemImage: account.isSavings ? "banknote" : "creditcard")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(Money.format(account.balance))
                        .monospacedDigit()
                        .foregroundStyle(account.balance < 0 ? Color.red : Color.primary)
                }
                .font(.subheadline)
            }
            if accounts.count > 1 {
                Divider()
                HStack {
                    Text(hasSavings ? "Total avec l'épargne" : "Total")
                    Spacer()
                    Text(Money.format(accounts.totalBalance)).monospacedDigit()
                }
                .font(.subheadline.bold())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: .rect(cornerRadius: 16))
    }
}

private struct WeekCard: View {
    let week: WeekSummary
    let index: Int
    let showsAccounts: Bool
    let savings: Decimal?

    private var title: String {
        switch index {
        case 0: "Cette semaine"
        case 1: "Semaine prochaine"
        default: "Semaine du \(week.start.formatted(.dateTime.day().month(.abbreviated)))"
        }
    }

    private var range: String {
        "\(week.start.formatted(.dateTime.day().month(.abbreviated))) – \(week.end.formatted(.dateTime.day().month(.abbreviated)))"
    }

    var body: some View {
        let today = Calendar.current.startOfDay(for: .now)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text(range).font(.caption).foregroundStyle(.secondary)
            }

            if week.occurrences.isEmpty {
                Text("Aucune échéance")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(week.occurrences) { occurrence in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(occurrence.name)
                                .font(.subheadline)
                            Text(detail(occurrence, today: today))
                                .font(.caption)
                                .foregroundStyle(occurrence.date < today ? Color.red : Color.secondary)
                        }
                        Spacer()
                        Text(Money.format(occurrence.amount, signed: true))
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(occurrence.amount < 0 ? Color.red : Color.green)
                    }
                }
                Text("+\(Money.format(week.income)) · −\(Money.format(week.expenses))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Divider()
            Text("Solde prévu le \(week.end.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(week.balances) { item in
                balanceRow(item.name, item.balance, bold: !showsAccounts && savings == nil)
            }
            if showsAccounts {
                balanceRow("Total des comptes", week.total, bold: savings == nil)
            }
            if let savings {
                balanceRow("Avec l'épargne", week.total + savings, bold: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: .rect(cornerRadius: 16))
    }

    private func balanceRow(_ name: String, _ value: Decimal, bold: Bool) -> some View {
        HStack {
            Text(name)
                .foregroundStyle(bold ? Color.primary : Color.secondary)
            Spacer()
            Text(Money.format(value))
                .monospacedDigit()
                .foregroundStyle(value < 0 ? Color.red : Color.primary)
        }
        .font(bold ? .subheadline.bold() : .subheadline)
    }

    private func detail(_ occurrence: Occurrence, today: Date) -> String {
        var parts = [occurrence.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))]
        if showsAccounts && !occurrence.accountName.isEmpty { parts.append(occurrence.accountName) }
        if occurrence.date < today { parts.append("en retard") }
        return parts.joined(separator: " · ")
    }
}
