import SwiftUI
import UIKit

/// Dense, real-data watchlist with market filtering and gesture-first ordering.
struct WatchlistView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var watchlist: WatchlistStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var quotes: [String: Quote] = [:]
    @State private var loadError: Error?
    @State private var loadState: LoadPresentationState = .loading
    @State private var marketFilter: MarketFilter = .all
    @State private var gestureDraggedEntryID: String?
    @State private var gestureDragTranslation: CGFloat = 0
    @State private var showsAgent = false

    enum DisplayField: String, CaseIterable {
        case changePercent = "涨跌幅"
        case change = "涨跌额"
        case totalMarketCap = "总市值"
        case turnoverRate = "换手率"
        case amount = "成交额"
    }

    private enum MarketFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case aShare = "A股"
        case hk = "港股"
        case us = "美股"

        var id: String { identifier }

        var identifier: String {
            switch self {
            case .all: return "all"
            case .aShare: return "aShare"
            case .hk: return "hk"
            case .us: return "us"
            }
        }

        func includes(_ market: Market) -> Bool {
            switch self {
            case .all: return true
            case .aShare: return market == .sh || market == .sz
            case .hk: return market == .hk
            case .us: return market == .us
            }
        }
    }

    private struct BreadthSummary {
        let averageChangePercent: Double
        let advances: Int
        let declines: Int
        let flats: Int

        var total: Int { advances + declines + flats }
    }

    @AppStorage("watchlistField") private var fieldRaw = DisplayField.changePercent.rawValue

    private var field: DisplayField { DisplayField(rawValue: fieldRaw) ?? .changePercent }

    private var filteredEntries: [WatchlistStore.Entry] {
        watchlist.entries.filter { marketFilter.includes($0.security.market) }
    }

    private var breadthSummary: BreadthSummary? {
        let changes = filteredEntries.compactMap { quotes[$0.security.id]?.changePercent }
        guard !changes.isEmpty else { return nil }
        return BreadthSummary(
            averageChangePercent: changes.reduce(0, +) / Double(changes.count),
            advances: changes.count(where: { $0 > 0 }),
            declines: changes.count(where: { $0 < 0 }),
            flats: changes.count(where: { $0 == 0 })
        )
    }

    var body: some View {
        NavigationStack {
            Group {
                if watchlist.entries.isEmpty {
                    emptyWatchlist
                } else {
                    watchlistTable
                }
            }
            .refreshable { await load() }
            .task(id: "\(settings.dataSourceRaw)-\(scenePhase)") {
                guard scenePhase == .active else { return }
                await load()
            }
            .task(id: "\(settings.refreshInterval)-\(scenePhase)") { await autoRefreshLoop() }
            .onChange(of: watchlist.entries) { _, _ in
                Task { await load() }
            }
            .appRootChrome(section: .watchlist) {
                AgentEntryButton(identifier: "header.action.agent.watchlist") {
                    showsAgent = true
                }
            }
            .navigationDestination(isPresented: $showsAgent) {
                AgentCodeInputView()
            }
        }
    }

    private var emptyWatchlist: some View {
        VStack(spacing: 12) {
            storageIssueView
            Text("暂无自选股")
                .font(DesignTypography.text(size: 13, weight: .medium))
                .foregroundStyle(DesignTokens.fg2)
            NavigationLink("去搜索添加", destination: SearchView())
                .font(DesignTypography.text(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.acc)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignTokens.bg)
    }

    private var watchlistTable: some View {
        List {
            storageIssueView
                .watchlistListRow(EdgeInsets(top: 6, leading: 14, bottom: 4, trailing: 14))

            filterRow
                .watchlistListRow(EdgeInsets(top: 8, leading: 12, bottom: 6, trailing: 12))

            summaryRow
                .watchlistListRow(EdgeInsets(top: 2, leading: 12, bottom: 8, trailing: 12))

            tableHeader
                .watchlistListRow()

            if loadState == .loading, quotes.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .accessibilityIdentifier("load.state.loading")
                    .watchlistListRow(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            } else if (loadState == .failed || loadState == .unsupported),
                      let error = loadError,
                      quotes.isEmpty {
                LoadingErrorView(error: error) { Task { await load() } }
                    .accessibilityIdentifier("load.state.\(loadState.rawValue)")
                    .watchlistListRow(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }

            if filteredEntries.isEmpty {
                Text("此分组暂无自选")
                    .font(DesignTypography.text(size: 12))
                    .foregroundStyle(DesignTokens.fg3)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .watchlistListRow()
            } else {
                ForEach(filteredEntries) { entry in
                    watchlistLink(entry)
                        .watchlistListRow()
                }
            }
        }
        .environment(\.defaultMinListRowHeight, 0)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.bg)
    }

    @ViewBuilder
    private var storageIssueView: some View {
        if let issue = watchlist.persistenceIssue ?? watchlist.migrationIssue {
            Label(issue, systemImage: "externaldrive.badge.exclamationmark")
                .font(DesignTypography.text(size: 10, weight: .medium))
                .foregroundStyle(DesignTokens.amber)
        }
    }

    private var filterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(MarketFilter.allCases) { filter in
                    Button {
                        marketFilter = filter
                    } label: {
                        Text(LocalizedStringKey(filter.rawValue))
                            .font(DesignTypography.text(size: 11, weight: .semibold))
                            .foregroundStyle(filter == marketFilter ? DesignTokens.acc : DesignTokens.fg2)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(filter == marketFilter ? DesignTokens.accSoft : DesignTokens.bg)
                            .clipShape(Capsule())
                            .overlay {
                                Capsule()
                                    .stroke(filter == marketFilter ? DesignTokens.acc : DesignTokens.line2, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(
                        filter == marketFilter
                            ? Text(LocalizedStringKey("已选择"))
                            : Text(verbatim: "")
                    )
                    .accessibilityAddTraits(filter == marketFilter ? .isSelected : [])
                    .accessibilityIdentifier("watchlist.filter.\(filter.identifier)")
                }
            }
        }
    }

    @ViewBuilder
    private var summaryRow: some View {
        if let summary = breadthSummary {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("今日整体")
                        .font(DesignTypography.text(size: 10, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg3)
                    Text(Format.percent(summary.averageChangePercent))
                        .font(DesignTypography.number(size: 13, weight: .bold))
                        .foregroundStyle(UpDownColor.for_(summary.averageChangePercent))
                    Spacer(minLength: 8)
                    Text("\(summary.advances) \(String(localized: "涨")) · \(summary.declines) \(String(localized: "跌")) · \(summary.flats) \(String(localized: "平"))")
                        .font(DesignTypography.number(size: 10, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg2)
                }
                breadthBar(summary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("今日整体"))
            .accessibilityValue(Text("\(Format.percent(summary.averageChangePercent)), \(summary.advances) \(String(localized: "涨")), \(summary.declines) \(String(localized: "跌")), \(summary.flats) \(String(localized: "平"))"))
            .accessibilityIdentifier("watchlist.summary")
        } else {
            Text("暂无可用行情")
                .font(DesignTypography.text(size: 11))
                .foregroundStyle(DesignTokens.fg3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("watchlist.summary")
        }
    }

    private func breadthBar(_ summary: BreadthSummary) -> some View {
        GeometryReader { proxy in
            HStack(spacing: 1) {
                Rectangle()
                    .fill(UpDownColor.for_(1))
                    .frame(width: segmentWidth(summary.advances, total: summary.total, available: proxy.size.width))
                Rectangle()
                    .fill(UpDownColor.flat)
                    .frame(width: segmentWidth(summary.flats, total: summary.total, available: proxy.size.width))
                Rectangle()
                    .fill(UpDownColor.for_(-1))
                    .frame(width: segmentWidth(summary.declines, total: summary.total, available: proxy.size.width))
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    private var tableHeader: some View {
        HStack(spacing: 8) {
            Text("名称")
                .frame(width: 102, alignment: .leading)
            Text("走势")
                .frame(maxWidth: .infinity)
            Text("最新价")
                .frame(width: 62, alignment: .trailing)
            Button {
                cycleField()
            } label: {
                HStack(spacing: 3) {
                    Text(LocalizedStringKey(field.rawValue))
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(DesignTypography.text(size: 8, weight: .bold))
                }
                .frame(width: 72, alignment: .trailing)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("显示字段"))
            .accessibilityValue(Text(LocalizedStringKey(field.rawValue)))
            .accessibilityIdentifier("watchlist.field.cycle")
        }
        .font(DesignTypography.text(size: 9, weight: .semibold))
        .foregroundStyle(DesignTokens.fg3)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { AppHairlineDivider() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watchlist.table.header")
    }

    private func watchlistLink(_ entry: WatchlistStore.Entry) -> some View {
        QuoteNavigationLink(security: entry.security, name: entry.name) {
            watchRow(entry)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(quotes[entry.security.id]?.name ?? entry.name), \(entry.security.code)"))
        .accessibilityValue(Text(rowAccessibilityValue(entry)))
        .accessibilityIdentifier("watchlist.row.\(entry.security.id)")
        .accessibilityAction(named: Text("上移")) { move(entry, offset: -1) }
        .accessibilityAction(named: Text("下移")) { move(entry, offset: 1) }
        .offset(y: gestureDraggedEntryID == entry.id ? gestureDragTranslation : 0)
        .scaleEffect(gestureDraggedEntryID == entry.id ? 0.985 : 1)
        .opacity(gestureDraggedEntryID == entry.id ? 0.78 : 1)
        .zIndex(gestureDraggedEntryID == entry.id ? 1 : 0)
        .background {
            WatchlistLongPressDragBridge(
                onBegan: {
                    gestureDraggedEntryID = entry.id
                    gestureDragTranslation = 0
                },
                onChanged: { gestureDragTranslation = $0 },
                onEnded: { translation in
                    gestureDraggedEntryID = nil
                    gestureDragTranslation = 0
                    reorder(entry, verticalTranslation: translation)
                }
            )
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                watchlist.remove(entry.security)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func watchRow(_ entry: WatchlistStore.Entry) -> some View {
        let quote = quotes[entry.security.id]
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(quote?.name ?? entry.name)
                    .font(DesignTypography.text(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(LocalizedStringKey(entry.security.market.displayName))
                        .font(DesignTypography.text(size: 8, weight: .bold))
                        .foregroundStyle(DesignTokens.fg2)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(DesignTokens.raised)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    Text(entry.security.code)
                        .font(DesignTypography.number(size: 9, weight: .medium))
                        .foregroundStyle(DesignTokens.fg3)
                }
            }
            .frame(width: 102, alignment: .leading)

            MarketSparklineView(
                security: entry.security,
                height: 30,
                identifierPrefix: "watchlist.sparkline"
            )
            .frame(maxWidth: .infinity)

            Group {
                if let price = quote?.lastPrice {
                    Text(Format.price(price, market: entry.security.market))
                }
            }
            .font(DesignTypography.number(size: 11, weight: .semibold))
            .foregroundStyle(UpDownColor.for_(quote?.changePercent))
            .frame(width: 62, alignment: .trailing)

            fieldCell(quote)
                .frame(width: 72, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 54)
        .background(alignment: .leading) { movementBand(quote?.changePercent) }
        .overlay(alignment: .bottom) { AppHairlineDivider() }
        .contentShape(Rectangle())
    }

    private func fieldCell(_ quote: Quote?) -> some View {
        let values = fieldValues(quote)
        let color = field == .change || field == .changePercent
            ? UpDownColor.for_(quote?.changePercent)
            : DesignTokens.fg
        return VStack(alignment: .trailing, spacing: 2) {
            if let primary = values.primary {
                Text(primary)
                    .font(DesignTypography.number(size: 11, weight: .bold))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            if let secondary = values.secondary {
                Text(secondary)
                    .font(DesignTypography.number(size: 8, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
        }
    }

    @ViewBuilder
    private func movementBand(_ changePercent: Double?) -> some View {
        if let changePercent, changePercent != 0 {
            GeometryReader { proxy in
                LinearGradient(
                    colors: [
                        UpDownColor.for_(changePercent).opacity(0.24),
                        UpDownColor.for_(changePercent).opacity(0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: max(3, proxy.size.width * min(abs(changePercent) / 10, 1) * 0.34))
            }
            .accessibilityHidden(true)
        }
    }

    private func fieldValues(_ quote: Quote?) -> (primary: String?, secondary: String?) {
        guard let quote else { return (nil, nil) }
        switch field {
        case .changePercent:
            return (
                quote.changePercent.map { Format.percent($0) },
                quote.change.map { Format.change($0, market: quote.security.market) }
            )
        case .change:
            return (
                quote.change.map { Format.change($0, market: quote.security.market) },
                quote.changePercent.map { Format.percent($0) }
            )
        case .totalMarketCap:
            return (
                quote.totalMarketCap.map { Format.bigNumber($0) },
                quote.changePercent.map { Format.percent($0) }
            )
        case .turnoverRate:
            return (
                quote.turnoverRate.map { Format.rate($0) },
                quote.amount.map { Format.bigNumber($0) }
            )
        case .amount:
            return (
                quote.amount.map { Format.bigNumber($0) },
                quote.turnoverRate.map { Format.rate($0) }
            )
        }
    }

    private func rowAccessibilityValue(_ entry: WatchlistStore.Entry) -> String {
        guard let quote = quotes[entry.security.id] else { return "" }
        let values = fieldValues(quote)
        return [
            quote.lastPrice.map { Format.price($0, market: entry.security.market) },
            values.primary,
            values.secondary,
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    private func segmentWidth(_ count: Int, total: Int, available: CGFloat) -> CGFloat {
        guard total > 0 else { return 0 }
        return max(0, available - 2) * CGFloat(count) / CGFloat(total)
    }

    private func move(_ entry: WatchlistStore.Entry, offset: Int) {
        guard let source = watchlist.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let target = source + offset
        guard watchlist.entries.indices.contains(target) else { return }
        watchlist.move(
            fromOffsets: IndexSet(integer: source),
            toOffset: offset > 0 ? target + 1 : target
        )
    }

    private func reorder(_ entry: WatchlistStore.Entry, verticalTranslation: CGFloat) {
        guard let visibleSource = filteredEntries.firstIndex(where: { $0.id == entry.id }) else { return }
        let rowDelta = Int((verticalTranslation / 54).rounded())
        let visibleTarget = min(max(visibleSource + rowDelta, filteredEntries.startIndex), filteredEntries.endIndex - 1)
        let targetID = filteredEntries[visibleTarget].id
        guard targetID != entry.id,
              let source = watchlist.entries.firstIndex(where: { $0.id == entry.id }),
              let target = watchlist.entries.firstIndex(where: { $0.id == targetID }) else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            watchlist.move(
                fromOffsets: IndexSet(integer: source),
                toOffset: target > source ? target + 1 : target
            )
        }
    }

    private func autoRefreshLoop() async {
        guard settings.refreshInterval > 0, scenePhase == .active else { return }
        let interval = UInt64(settings.refreshInterval) * 1_000_000_000
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: interval)
            guard !Task.isCancelled, scenePhase == .active else { break }
            await load()
        }
    }

    private func cycleField() {
        let all = DisplayField.allCases
        let next = all[(all.firstIndex(of: field).map { ($0 + 1) % all.count }) ?? 0]
        fieldRaw = next.rawValue
    }

    private func load() async {
        let requestedIDs = watchlist.entries.map(\.security)
        let source = settings.dataSourceRaw
        if quotes.isEmpty { loadState = .loading }
        do {
            let fetched = try await settings.repository.quotes(for: requestedIDs)
            guard !Task.isCancelled,
                  settings.dataSourceRaw == source,
                  watchlist.entries.map(\.security) == requestedIDs else { return }
            quotes = Dictionary(uniqueKeysWithValues: fetched.map { ($0.security.id, $0) })
            loadError = nil
            loadState = aggregatePresentationState(for: fetched)
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error
            loadState = LoadPresentationState.resolve(
                hasValue: !quotes.isEmpty,
                isLoading: false,
                observation: mostDegradedObservation(in: Array(quotes.values)),
                error: error
            )
        }
    }

    private func aggregatePresentationState(for values: [Quote]) -> LoadPresentationState {
        guard !values.isEmpty else { return .cached }
        let states = values.map {
            $0.observation.map(LoadPresentationState.from(observation:)) ?? .cached
        }
        for degraded in [
            LoadPresentationState.offline,
            .stale,
            .cached,
            .delayed,
        ] where states.contains(degraded) {
            return degraded
        }
        return .fresh
    }

    private func mostDegradedObservation(in values: [Quote]) -> SourceObservation? {
        let rankedStates: [LoadPresentationState] = [.offline, .stale, .cached, .delayed, .fresh]
        return values.compactMap(\.observation).min { lhs, rhs in
            let lhsState = LoadPresentationState.from(observation: lhs)
            let rhsState = LoadPresentationState.from(observation: rhs)
            return (rankedStates.firstIndex(of: lhsState) ?? rankedStates.endIndex)
                < (rankedStates.firstIndex(of: rhsState) ?? rankedStates.endIndex)
        }
    }
}

/// Installs a non-cancelling long-press recognizer on the reused list cell. Attaching
/// to the cell (rather than layering a hit-testing view over it) lets NavigationLink
/// taps and the system's swipe actions continue to receive the same touch sequence.
private struct WatchlistLongPressDragBridge: UIViewRepresentable {
    let onBegan: () -> Void
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onBegan: onBegan, onChanged: onChanged, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> AttachmentView {
        let view = AttachmentView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: AttachmentView, context: Context) {
        context.coordinator.onBegan = onBegan
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        view.attachWhenReady()
    }

    static func dismantleUIView(_ view: AttachmentView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AttachmentView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attachWhenReady()
        }

        func attachWhenReady() {
            DispatchQueue.main.async { [weak self] in
                guard let self, window != nil else { return }
                var ancestor = superview
                while let current = ancestor, !(current is UICollectionViewCell) {
                    ancestor = current.superview
                }
                if let cell = ancestor as? UICollectionViewCell {
                    coordinator?.attach(to: cell)
                }
            }
        }

        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            false
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onBegan: () -> Void
        var onChanged: (CGFloat) -> Void
        var onEnded: (CGFloat) -> Void
        private weak var attachedView: UIView?
        private var startY: CGFloat = 0

        private lazy var recognizer: UILongPressGestureRecognizer = {
            let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.minimumPressDuration = 0.45
            recognizer.allowableMovement = 12
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = self
            return recognizer
        }()

        init(
            onBegan: @escaping () -> Void,
            onChanged: @escaping (CGFloat) -> Void,
            onEnded: @escaping (CGFloat) -> Void
        ) {
            self.onBegan = onBegan
            self.onChanged = onChanged
            self.onEnded = onEnded
        }

        func attach(to view: UIView) {
            guard attachedView !== view else { return }
            detach()
            attachedView = view
            view.addGestureRecognizer(recognizer)
        }

        func detach() {
            attachedView?.removeGestureRecognizer(recognizer)
            attachedView = nil
        }

        @objc private func handle(_ recognizer: UILongPressGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let currentY = recognizer.location(in: view).y
            switch recognizer.state {
            case .began:
                startY = currentY
                onBegan()
            case .changed:
                onChanged(currentY - startY)
            case .ended:
                onEnded(currentY - startY)
            case .cancelled, .failed:
                onEnded(0)
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

private extension View {
    func watchlistListRow(_ insets: EdgeInsets = EdgeInsets()) -> some View {
        listRowInsets(insets)
            .listRowSeparator(.hidden)
            .listRowBackground(DesignTokens.bg)
    }
}
