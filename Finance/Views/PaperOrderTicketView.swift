import SwiftUI

struct PaperHoldingPickerView: View {
    @EnvironmentObject private var account: PaperTradingAccount
    let selection: (PaperPosition) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if account.positions.isEmpty {
                    PaperEmptyState(message: "暂无可卖持仓")
                } else {
                    List(account.positions) { position in
                        Button {
                            selection(position)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(position.name)
                                        .foregroundStyle(DesignTokens.fg)
                                    Text(position.security.code)
                                        .font(DesignTypography.number(size: 10))
                                        .foregroundStyle(DesignTokens.fg3)
                                }
                                Spacer()
                                Text("可卖 \(account.availablePositionQuantity(for: position.security)) 股")
                                    .font(DesignTypography.number(size: 11, weight: .medium))
                                    .foregroundStyle(DesignTokens.fg2)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("paper.sell.position.\(position.security.id)")
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(DesignTokens.bg)
            .appDetailChrome(title: Text("卖出 / 调仓"), subtitle: Text("模拟账户"), identifier: "paper-holdings")
        }
    }
}

struct PaperOrderTicketView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var account: PaperTradingAccount

    let side: PaperOrderSide
    let onSubmitted: () -> Void

    @State private var selectedSecurity: SecurityID?
    @State private var selectedName: String?
    @State private var quote: Quote?
    @State private var keyword = ""
    @State private var results: [SearchResult] = []
    @State private var isSearching = false
    @State private var limitPrice: Double?
    @State private var quantity = 100
    @State private var message: String?

    init(
        side: PaperOrderSide,
        initialSecurity: SecurityID?,
        initialName: String?,
        onSubmitted: @escaping () -> Void
    ) {
        self.side = side
        self.onSubmitted = onSubmitted
        _selectedSecurity = State(initialValue: initialSecurity)
        _selectedName = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    simulatedNotice
                    AppHairlineDivider()
                    if let selectedSecurity, let selectedName {
                        selectedInstrument(security: selectedSecurity, name: selectedName)
                        AppHairlineDivider()
                        if let quote, let quoteSnapshot = PaperMarketSnapshot(quote: quote) {
                            ticketControls(snapshot: quoteSnapshot)
                        } else {
                            ProgressView("正在获取真实行情…")
                                .frame(maxWidth: .infinity, minHeight: 120)
                                .tint(DesignTokens.acc)
                        }
                    } else {
                        securitySearch
                    }
                }
            }
            .background(DesignTokens.bg)
            .appDetailChrome(
                title: Text(side == .buy ? "模拟买入" : "模拟卖出"),
                subtitle: Text("不接入券商"),
                identifier: "paper-ticket"
            )
            .task(id: selectedSecurity?.id) {
                await loadQuote()
            }
            .task(id: keyword) {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                await search()
            }
        }
        .accessibilityIdentifier("paper.order.ticket")
    }

    private var simulatedNotice: some View {
        HStack(spacing: 8) {
            AppCapsuleChip(title: "模拟", foreground: DesignTokens.amber, fill: DesignTokens.amber.opacity(0.12))
            Text("本地练习委托，不会发送到任何券商。")
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var securitySearch: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionCaption("选择沪深 A 股")
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(DesignTokens.fg3)
                TextField("输入代码或名称", text: $keyword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("paper.order.search")
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(DesignTokens.raised)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if isSearching {
                ProgressView().tint(DesignTokens.acc)
            } else {
                ForEach(results) { result in
                    Button {
                        selectedSecurity = result.security
                        selectedName = result.name
                        keyword = ""
                        results = []
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.name)
                                    .font(DesignTypography.text(size: 13, weight: .semibold))
                                    .foregroundStyle(DesignTokens.fg)
                                Text("\(result.security.market.displayName) · \(result.security.code)")
                                    .font(DesignTypography.number(size: 10, weight: .medium))
                                    .foregroundStyle(DesignTokens.fg3)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(DesignTokens.fg3)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("paper.order.search.result.\(result.security.id)")
                    AppHairlineDivider()
                }
            }
            if let message {
                Text(message)
                    .font(DesignTypography.text(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
            }
        }
        .padding(16)
    }

    private func selectedInstrument(security: SecurityID, name: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(DesignTypography.text(size: 16, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                Text("\(security.market.displayName) · \(security.code)")
                    .font(DesignTypography.number(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
            }
            Spacer()
            Button("重新选择") {
                selectedSecurity = nil
                selectedName = nil
                quote = nil
                limitPrice = nil
            }
            .font(DesignTypography.text(size: 11, weight: .semibold))
            .foregroundStyle(DesignTokens.acc)
            .frame(minHeight: 44)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func ticketControls(snapshot: PaperMarketSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AppSectionCaption("限价")
                Spacer()
                Button("现价 \(paperPrice(snapshot.lastPrice, market: snapshot.security.market))") {
                    limitPrice = snapshot.lastPrice
                }
                .font(DesignTypography.number(size: 11, weight: .semibold))
                .foregroundStyle(DesignTokens.acc)
                .frame(minHeight: 44)
                .accessibilityIdentifier("paper.order.last-price")
            }
            PaperStepper(
                value: limitPrice.map { paperPrice($0, market: snapshot.security.market) } ?? "",
                decrementIdentifier: "paper.order.price.decrement",
                incrementIdentifier: "paper.order.price.increment",
                decrementLabel: "降低限价",
                incrementLabel: "提高限价",
                decrement: { limitPrice = PaperOrderSizing.adjustedLimitPrice(limitPrice, by: -0.01) },
                increment: { limitPrice = PaperOrderSizing.adjustedLimitPrice(limitPrice, by: 0.01) }
            )

            AppSectionCaption("数量")
            PaperStepper(
                value: "\(quantity) 股",
                decrementIdentifier: "paper.order.quantity.decrement",
                incrementIdentifier: "paper.order.quantity.increment",
                decrementLabel: "减少数量",
                incrementLabel: "增加数量",
                decrement: { quantity = max(100, quantity - 100) },
                increment: { quantity += 100 }
            )

            HStack(spacing: 7) {
                ForEach(PaperSizing.allCases) { sizing in
                    Button(sizing.title) {
                        quantity = PaperOrderSizing.sizedQuantity(for: sizing, maximumQuantity: maximumQuantity)
                    }
                    .font(DesignTypography.number(size: 11, weight: .semibold))
                    .foregroundStyle(DesignTokens.acc)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(DesignTokens.accSoft)
                    .clipShape(Capsule())
                    .accessibilityIdentifier("paper.order.size.\(sizing.rawValue)")
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                if side == .buy {
                    Text("现金可买 \(maximumQuantity) 股 · 可用资金 \(paperMoney(account.availableCashForOrders))")
                } else {
                    Text("持仓可卖 \(maximumQuantity) 股")
                }
                if let estimate = estimatedTotal {
                    Text(side == .buy ? "含费预估 \(paperMoney(estimate))" : "扣费后预估 \(paperMoney(estimate))")
                }
            }
            .font(DesignTypography.number(size: 11, weight: .medium))
            .foregroundStyle(DesignTokens.fg2)
            .accessibilityIdentifier("paper.order.estimate")

            Text("费率：佣金万分之 2.5、单笔最低 5 元；卖出另收印花税千分之 0.5；沪深收过户费十万分之 1。")
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("paper.order.fee-basis")

            if let message {
                Text(message)
                    .font(DesignTypography.text(size: 11, weight: .semibold))
                    .foregroundStyle(DesignTokens.amber)
                    .accessibilityIdentifier("paper.order.error")
            }

            Button {
                submit(snapshot: snapshot)
            } label: {
                Text(side == .buy ? "提交模拟买单" : "提交模拟卖单")
                    .font(DesignTypography.text(size: 14, weight: .bold))
                    .foregroundStyle(DesignTokens.accInk)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(DesignTokens.acc)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(limitPrice == nil || quantity <= 0 || account.storageError != nil)
            .accessibilityIdentifier("paper.order.submit")
        }
        .padding(16)
    }

    private var maximumQuantity: Int {
        guard let security = selectedSecurity else { return 0 }
        return PaperOrderSizing.maximumQuantity(
            side: side,
            market: security.market,
            limitPrice: limitPrice,
            availableCash: account.availableCashForOrders,
            availablePositionShares: account.availablePositionQuantity(for: security)
        )
    }

    private var estimatedTotal: Double? {
        guard let security = selectedSecurity else { return nil }
        return PaperOrderSizing.estimatedTotal(
            side: side,
            market: security.market,
            limitPrice: limitPrice,
            quantity: quantity
        )
    }

    private func loadQuote() async {
        guard let selectedSecurity else { return }
        do {
            let quotes = try await settings.repository.quotes(for: [selectedSecurity])
            guard !Task.isCancelled, self.selectedSecurity == selectedSecurity else { return }
            guard let loaded = quotes.first(where: { $0.security == selectedSecurity }),
                  loaded.lastPrice != nil else {
                quote = nil
                message = String(localized: "当前没有可用行情，价格留空且不可下单。")
                return
            }
            quote = loaded
            if limitPrice == nil { limitPrice = loaded.lastPrice }
            message = nil
        } catch {
            guard !Task.isCancelled else { return }
            quote = nil
            message = error.localizedDescription
        }
    }

    private func search() async {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else {
            results = []
            isSearching = false
            return
        }
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await settings.repository.search(keyword: term)
            guard !Task.isCancelled, keyword.trimmingCharacters(in: .whitespacesAndNewlines) == term else { return }
            results = found.filter { $0.security.market == .sh || $0.security.market == .sz }
            message = results.isEmpty ? String(localized: "没有找到可交易的沪深 A 股") : nil
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            message = error.localizedDescription
        }
    }

    private func submit(snapshot: PaperMarketSnapshot) {
        guard let security = selectedSecurity, let name = selectedName, let limitPrice else { return }
        do {
            _ = try account.submit(
                side: side,
                security: security,
                name: name,
                limitPrice: limitPrice,
                quantity: quantity,
                snapshot: snapshot
            )
            message = nil
            onSubmitted()
            dismiss()
        } catch {
            message = error.localizedDescription
        }
    }
}

private struct PaperStepper: View {
    let value: String
    let decrementIdentifier: String
    let incrementIdentifier: String
    let decrementLabel: LocalizedStringKey
    let incrementLabel: LocalizedStringKey
    let decrement: () -> Void
    let increment: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            stepButton(
                systemImage: "minus",
                identifier: decrementIdentifier,
                label: decrementLabel,
                action: decrement
            )
            Text(value)
                .font(DesignTypography.number(size: 18, weight: .semibold))
                .foregroundStyle(DesignTokens.fg)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(DesignTokens.panel)
                .accessibilityIdentifier("paper.order.stepper.value")
            stepButton(
                systemImage: "plus",
                identifier: incrementIdentifier,
                label: incrementLabel,
                action: increment
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(DesignTokens.line2, lineWidth: 1)
        }
    }

    private func stepButton(
        systemImage: String,
        identifier: String,
        label: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(DesignTypography.text(size: 15, weight: .bold))
                .foregroundStyle(DesignTokens.acc)
                .frame(width: 52, height: 44)
                .background(DesignTokens.raised)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityIdentifier(identifier)
    }
}

private extension PaperSizing {
    var title: LocalizedStringKey {
        switch self {
        case .quarter: return "1/4"
        case .third: return "1/3"
        case .half: return "1/2"
        case .all: return "全仓"
        }
    }
}
