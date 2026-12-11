import SwiftUI

private enum PaperAccountSection: String, CaseIterable, Identifiable {
    case positions
    case orders
    case fills

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .positions: return "持仓"
        case .orders: return "委托"
        case .fills: return "成交"
        }
    }
}

private struct PaperTicketRoute: Identifiable {
    let id = UUID()
    let side: PaperOrderSide
    let security: SecurityID?
    let name: String?
}

struct PaperTradingView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var account: PaperTradingAccount
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedSection: PaperAccountSection = .positions
    @State private var ticketRoute: PaperTicketRoute?
    @State private var showsHoldingPicker = false
    @State private var refreshMessage: String?
    @State private var showsAgent = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    accountHeader
                    AppHairlineDivider()
                    if account.storageError == nil {
                        equitySection
                        AppHairlineDivider()
                        summaryGrid
                        AppHairlineDivider()
                        actionBar
                        AppHairlineDivider()
                        sectionPicker
                        sectionContent
                    } else {
                        PaperEmptyState(message: "模拟账户已锁定，请前往数据来源与限制确认重置。")
                            .accessibilityIdentifier("paper.storage.locked")
                    }
                    brokerBoundary
                }
            }
            .background(DesignTokens.bg)
            .appRootChrome(section: .paper) {
                AgentEntryButton(identifier: "header.action.agent.paper") {
                    showsAgent = true
                }
            }
            .navigationDestination(isPresented: $showsAgent) {
                AgentCodeInputView()
            }
            .sheet(item: $ticketRoute) { route in
                PaperOrderTicketView(
                    side: route.side,
                    initialSecurity: route.security,
                    initialName: route.name
                ) {
                    selectedSection = .orders
                }
            }
            .sheet(isPresented: $showsHoldingPicker) {
                PaperHoldingPickerView { position in
                    showsHoldingPicker = false
                    ticketRoute = PaperTicketRoute(
                        side: .sell,
                        security: position.security,
                        name: position.name
                    )
                }
            }
            .task(id: refreshTaskKey) {
                guard scenePhase == .active else { return }
                await refreshReferencedQuotes()
                guard settings.refreshInterval > 0 else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(settings.refreshInterval))
                    guard !Task.isCancelled, scenePhase == .active else { return }
                    await refreshReferencedQuotes()
                }
            }
        }
    }

    private var accountHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                AppSectionCaption("模拟账户")
                AppCapsuleChip(
                    title: "模拟",
                    foreground: DesignTokens.amber,
                    fill: DesignTokens.amber.opacity(0.12)
                )
                Spacer()
                Text("初始资金 100 万元")
                    .font(DesignTypography.number(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
            }

            if account.storageError == nil {
                Text("总资产")
                    .font(DesignTypography.text(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.fg2)
                if let totalAssets = account.totalAssets {
                    Text(paperMoney(totalAssets))
                        .font(DesignTypography.number(size: 30, weight: .bold))
                        .foregroundStyle(DesignTokens.fg)
                        .accessibilityIdentifier("paper.total-assets")
                }

                HStack(spacing: 7) {
                    Text("今日盈亏")
                        .foregroundStyle(DesignTokens.fg2)
                    if let profit = account.todayProfitLoss {
                        Text(paperSignedMoney(profit))
                            .foregroundStyle(UpDownColor.for_(profit))
                    }
                    if let percent = account.todayProfitLossPercent {
                        Text(Format.percent(percent))
                            .foregroundStyle(UpDownColor.for_(percent))
                    }
                }
                .font(DesignTypography.number(size: 12, weight: .semibold))
            }

            if let storageError = account.storageError {
                Label(storageError, systemImage: "exclamationmark.triangle.fill")
                    .font(DesignTypography.text(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
                    .accessibilityIdentifier("paper.storage.error")
            } else if let refreshMessage {
                Label(refreshMessage, systemImage: "arrow.clockwise")
                    .font(DesignTypography.text(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
                    .accessibilityIdentifier("paper.refresh.error")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("paper.account.summary")
    }

    private var equitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            AppSectionCaption("净值曲线")
            if account.equityHistory.count >= 2 {
                PaperEquityChart(points: account.equityHistory)
                    .frame(height: 104)
                    .accessibilityLabel(Text("模拟账户净值曲线"))
                    .accessibilityValue(Text("共 \(account.equityHistory.count) 个自然日快照"))
                    .accessibilityIdentifier("paper.equity.chart")
            } else {
                Text("积累两个交易日后显示净值曲线")
                    .font(DesignTypography.text(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .accessibilityIdentifier("paper.equity.empty")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var summaryGrid: some View {
        HStack(spacing: 0) {
            PaperSummaryCell(title: "总盈亏", value: account.totalProfitLoss.map(paperSignedMoney), direction: account.totalProfitLoss)
            PaperSummaryCell(title: "持仓市值", value: account.positionMarketValue.map(paperMoney), direction: nil)
            PaperSummaryCell(title: "可用资金", value: paperMoney(account.availableCashForOrders), direction: nil)
        }
        .padding(.vertical, 12)
        .accessibilityIdentifier("paper.account.statistics")
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            PaperActionButton(title: "买入", systemImage: "plus") {
                ticketRoute = PaperTicketRoute(side: .buy, security: nil, name: nil)
            }
            .accessibilityIdentifier("paper.order.open.buy")

            PaperActionButton(title: "卖出 / 调仓", systemImage: "arrow.up.arrow.down") {
                showsHoldingPicker = true
            }
            .accessibilityIdentifier("paper.order.open.sell")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var sectionPicker: some View {
        HStack(spacing: 8) {
            ForEach(PaperAccountSection.allCases) { section in
                Button {
                    selectedSection = section
                } label: {
                    Text(section.title)
                        .font(DesignTypography.text(size: 12, weight: .semibold))
                        .foregroundStyle(selectedSection == section ? DesignTokens.acc : DesignTokens.fg2)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(selectedSection == section ? DesignTokens.accSoft : DesignTokens.raised)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("paper.section.\(section.rawValue)")
                .accessibilityAddTraits(selectedSection == section ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch selectedSection {
        case .positions:
            if account.positions.isEmpty {
                PaperEmptyState(message: "暂无模拟持仓")
            } else {
                ForEach(account.positions) { position in
                    NavigationLink {
                        StockDetailView(security: position.security, name: position.name)
                    } label: {
                        PaperPositionRow(position: position)
                    }
                    .buttonStyle(.plain)
                    AppHairlineDivider().padding(.leading, 16)
                }
            }
        case .orders:
            if account.orders.isEmpty {
                PaperEmptyState(message: "暂无模拟委托")
            } else {
                ForEach(account.orders) { order in
                    PaperOrderRow(order: order)
                    AppHairlineDivider().padding(.leading, 16)
                }
            }
        case .fills:
            if account.fills.isEmpty {
                PaperEmptyState(message: "暂无模拟成交")
            } else {
                ForEach(account.fills) { fill in
                    PaperFillRow(fill: fill)
                    AppHairlineDivider().padding(.leading, 16)
                }
            }
        }
    }

    private var brokerBoundary: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "shield.slash")
                .foregroundStyle(DesignTokens.amber)
            Text("所有委托与成交均为本地模拟，不接入任何券商交易通道。")
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("paper.broker-boundary")
    }

    private var refreshKey: String {
        let held = account.positions.map(\.security.id)
        let pending = account.orders
            .filter { $0.status == .pending }
            .map(\.security.id)
        return (held + pending + [settings.dataSourceRaw, String(settings.refreshInterval)])
            .sorted()
            .joined(separator: "|")
    }

    private var refreshTaskKey: String {
        refreshKey + (scenePhase == .active ? "|active" : "|inactive")
    }

    private func refreshReferencedQuotes() async {
        let securities = Set(
            account.positions.map(\.security)
                + account.orders.filter { $0.status == .pending }.map(\.security)
        )
        guard !securities.isEmpty else {
            refreshMessage = nil
            return
        }
        do {
            let quotes = try await settings.repository.quotes(for: Array(securities))
            guard !Task.isCancelled else { return }
            var received: Set<SecurityID> = []
            for quote in quotes {
                guard let snapshot = PaperMarketSnapshot(quote: quote) else { continue }
                try account.ingest(snapshot)
                received.insert(quote.security)
            }
            let missing = securities.subtracting(received)
            if missing.isEmpty {
                refreshMessage = nil
            } else {
                try account.markMarketDataUnavailable(for: missing)
                refreshMessage = String(localized: "部分证券当前无可用行情，相关现值已留空。")
            }
        } catch {
            guard !Task.isCancelled else { return }
            try? account.markMarketDataUnavailable(for: securities)
            refreshMessage = error.localizedDescription
        }
    }
}

private struct PaperSummaryCell: View {
    let title: LocalizedStringKey
    let value: String?
    let direction: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
            if let value {
                Text(value)
                    .font(DesignTypography.number(size: 12, weight: .semibold))
                    .foregroundStyle(direction.map(UpDownColor.for_) ?? DesignTokens.fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text("--")
                    .font(DesignTypography.number(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.flat)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .overlay(alignment: .trailing) {
            AppHairlineDivider().rotationEffect(.degrees(90)).frame(width: 36)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PaperActionButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(DesignTypography.text(size: 13, weight: .semibold))
                .foregroundStyle(DesignTokens.accInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(DesignTokens.acc)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct PaperEmptyState: View {
    let message: LocalizedStringKey

    var body: some View {
        Text(message)
            .font(DesignTypography.text(size: 12, weight: .medium))
            .foregroundStyle(DesignTokens.fg3)
            .frame(maxWidth: .infinity, minHeight: 96)
            .accessibilityIdentifier("paper.list.empty")
    }
}

private struct PaperPositionRow: View {
    @EnvironmentObject private var account: PaperTradingAccount
    let position: PaperPosition

    var body: some View {
        let valuation = account.valuation(for: position)
        HStack(spacing: 0) {
            Rectangle()
                .fill(positionBand(for: valuation.profitLossPercent))
                .frame(width: 4)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(position.name)
                                .font(DesignTypography.text(size: 14, weight: .semibold))
                                .foregroundStyle(DesignTokens.fg)
                            AppCapsuleChip(title: "模拟", foreground: DesignTokens.amber, fill: DesignTokens.amber.opacity(0.12))
                        }
                        Text("\(position.security.market.displayName) · \(position.security.code)")
                            .font(DesignTypography.number(size: 10, weight: .medium))
                            .foregroundStyle(DesignTokens.fg3)
                    }
                    Spacer()
                    if let profit = valuation.profitLoss {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(paperSignedMoney(profit))
                            if let percent = valuation.profitLossPercent {
                                Text(Format.percent(percent))
                            }
                        }
                        .font(DesignTypography.number(size: 12, weight: .semibold))
                        .foregroundStyle(UpDownColor.for_(profit))
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { metrics(valuation) }
                    VStack(alignment: .leading, spacing: 4) { metrics(valuation) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("模拟持仓，\(position.name)，\(position.security.code)"))
        .accessibilityValue(Text(accessibilityValue(valuation)))
        .accessibilityIdentifier("paper.position.\(position.security.id)")
    }

    @ViewBuilder
    private func metrics(_ valuation: PaperPositionValuation) -> some View {
        PaperMetric(label: "数量", value: "\(position.quantity) 股")
        PaperMetric(label: "成本", value: paperPrice(position.averageCost, market: position.security.market))
        if let current = valuation.currentPrice {
            PaperMetric(label: "现价", value: paperPrice(current, market: position.security.market))
        }
        if let marketValue = valuation.marketValue {
            PaperMetric(label: "市值", value: paperMoney(marketValue))
        }
        if let weight = valuation.portfolioWeight {
            PaperMetric(label: "权重", value: String(format: "%.2f%%", weight))
        }
    }

    private func accessibilityValue(_ valuation: PaperPositionValuation) -> String {
        var values = [
            String(format: String(localized: "数量 %lld 股"), position.quantity),
            String(
                format: String(localized: "成本 %@"),
                paperPrice(position.averageCost, market: position.security.market)
            )
        ]
        if let current = valuation.currentPrice {
            values.append(String(
                format: String(localized: "现价 %@"),
                paperPrice(current, market: position.security.market)
            ))
        }
        if let value = valuation.marketValue {
            values.append(String(format: String(localized: "市值 %@"), paperMoney(value)))
        }
        if let profit = valuation.profitLoss {
            values.append(String(format: String(localized: "盈亏 %@"), paperSignedMoney(profit)))
        }
        if let percent = valuation.profitLossPercent { values.append(Format.percent(percent)) }
        return values.joined(separator: String(localized: "，"))
    }

    private func positionBand(for percent: Double?) -> LinearGradient {
        let color = UpDownColor.for_(percent)
        let intensity = min(abs(percent ?? 0) / 10, 1)
        return LinearGradient(
            colors: [color.opacity(0.18 + intensity * 0.52), color.opacity(0.02)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct PaperMetric: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(spacing: 3) {
            Text(label).foregroundStyle(DesignTokens.fg3)
            Text(value).foregroundStyle(DesignTokens.fg2)
        }
        .font(DesignTypography.number(size: 9, weight: .medium))
    }
}

private struct PaperOrderRow: View {
    @EnvironmentObject private var account: PaperTradingAccount
    let order: PaperOrder
    @State private var cancellationError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(Format.shortTime(order.createdAt))
                    .font(DesignTypography.number(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                Text(order.side.title)
                    .font(DesignTypography.text(size: 11, weight: .bold))
                    .foregroundStyle(order.side.directionColor)
                AppCapsuleChip(title: "模拟", foreground: DesignTokens.amber, fill: DesignTokens.amber.opacity(0.12))
                Spacer()
                Text(order.status.title)
                    .font(DesignTypography.text(size: 11, weight: .semibold))
                    .foregroundStyle(order.status == .pending ? DesignTokens.amber : DesignTokens.fg2)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(order.name)
                        .font(DesignTypography.text(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg)
                    Text("\(order.security.market.displayName) · \(order.security.code)")
                        .font(DesignTypography.number(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(paperPrice(order.filledPrice ?? order.limitPrice, market: order.security.market))
                    Text("\(order.quantity) 股 · \(paperMoney(order.amount))")
                }
                .font(DesignTypography.number(size: 11, weight: .medium))
                .foregroundStyle(DesignTokens.fg2)
            }

            if order.status == .pending {
                Button("撤销委托") {
                    do {
                        try account.cancel(orderID: order.id)
                        cancellationError = nil
                    } catch {
                        cancellationError = error.localizedDescription
                    }
                }
                .font(DesignTypography.text(size: 11, weight: .semibold))
                .foregroundStyle(DesignTokens.acc)
                .frame(minHeight: 44)
                .accessibilityIdentifier("paper.order.cancel.\(order.id.uuidString)")
            }
            if let cancellationError {
                Text(cancellationError)
                    .font(DesignTypography.text(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.amber)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("paper.order.\(order.id.uuidString)")
    }
}

private struct PaperFillRow: View {
    let fill: PaperFill

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(Format.shortTime(fill.filledAt))
                    .font(DesignTypography.number(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                Text(fill.side.title)
                    .font(DesignTypography.text(size: 11, weight: .bold))
                    .foregroundStyle(fill.side.directionColor)
                AppCapsuleChip(title: "模拟", foreground: DesignTokens.amber, fill: DesignTokens.amber.opacity(0.12))
                Spacer()
                Text("已成交")
                    .font(DesignTypography.text(size: 11, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg2)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fill.name)
                        .font(DesignTypography.text(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg)
                    Text("\(fill.security.market.displayName) · \(fill.security.code)")
                        .font(DesignTypography.number(size: 10, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(paperPrice(fill.price, market: fill.security.market))
                    Text("\(fill.quantity) 股 · \(paperMoney(fill.amount))")
                    Text("费用 \(paperMoney(fill.fees))")
                }
                .font(DesignTypography.number(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.fg2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("模拟成交，\(fill.side.accessibilityTitle)，\(fill.name)，\(fill.security.code)"))
        .accessibilityValue(Text("价格 \(paperPrice(fill.price, market: fill.security.market))，数量 \(fill.quantity) 股，金额 \(paperMoney(fill.amount))，已成交"))
        .accessibilityIdentifier("paper.fill.\(fill.id.uuidString)")
    }
}

private struct PaperEquityChart: View {
    let points: [PaperEquityPoint]

    var body: some View {
        GeometryReader { geometry in
            let values = points.map(\.totalAssets)
            let minimum = values.min() ?? 0
            let maximum = values.max() ?? 0
            let spread = max(maximum - minimum, 1)
            let path = Path { path in
                for (index, point) in points.enumerated() {
                    let x = geometry.size.width * CGFloat(index) / CGFloat(max(points.count - 1, 1))
                    let normalized = (point.totalAssets - minimum) / spread
                    let y = geometry.size.height * (1 - CGFloat(normalized))
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            path.stroke(DesignTokens.acc, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
    }
}

private extension PaperOrderSide {
    var title: LocalizedStringKey { self == .buy ? "买入" : "卖出" }
    var accessibilityTitle: String {
        self == .buy ? String(localized: "买入") : String(localized: "卖出")
    }
    var directionColor: Color { self == .buy ? UpDownColor.up : UpDownColor.down }
}

private extension PaperOrderStatus {
    var title: LocalizedStringKey {
        switch self {
        case .pending: return "挂起中"
        case .filled: return "已成交"
        case .cancelled: return "已撤销"
        }
    }
}
