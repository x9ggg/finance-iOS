import SwiftUI

/// Search remains backed by the repository and the existing persisted browsing/search history.
struct SearchView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var watchlist: WatchlistStore

    var onSelect: ((SecurityID, String) -> Void)? = nil

    @State private var keyword = ""
    @State private var results: [SearchResult] = []
    @State private var searchError: Error?
    @State private var presentation: LoadPresentationState = .cached
    @State private var recent: [WatchlistStore.Entry] = []
    @State private var history: [String] = UserDefaults.standard.stringArray(forKey: "searchHistory") ?? []

    var body: some View {
        VStack(spacing: 0) {
            searchField
            AppHairlineDivider()
            searchContent
        }
        .background(DesignTokens.bg)
        .task(id: "\(keyword)-\(settings.dataSourceRaw)") {
            // Preserve the existing 300 ms debounce and task-cancellation behavior.
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await search()
        }
        .onAppear { recent = watchlist.recentHistory(limit: 10) }
        .appDetailChrome(title: Text("搜索"), subtitle: Text("市场"), identifier: "search")
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(DesignTypography.text(size: 14, weight: .semibold))
                .foregroundStyle(DesignTokens.fg3)
                .accessibilityHidden(true)
            TextField("代码 / 名称 / 拼音", text: $keyword)
                .font(DesignTypography.text(size: 14, weight: .medium))
                .foregroundStyle(DesignTokens.fg)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel(Text("搜索"))
                .accessibilityIdentifier("market.search")
            if !keyword.isEmpty {
                Button { keyword = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(DesignTypography.text(size: 15, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg3)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("清除"))
                .accessibilityIdentifier("market.search.clear")
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, keyword.isEmpty ? 13 : 0)
        .frame(height: 44)
        .background(DesignTokens.raised)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var searchContent: some View {
        if keyword.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !recent.isEmpty { recentSection }
                    if !history.isEmpty { historySection }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("search.landing")
        } else if presentation == .loading {
            ProgressView("正在搜索…")
                .tint(DesignTokens.acc)
                .foregroundStyle(DesignTokens.fg2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("load.state.loading")
        } else if presentation == .failed || presentation == .unsupported,
                  let searchError {
            ScrollView {
                LoadingErrorView(error: searchError) { Task { await search() } }
                    .accessibilityIdentifier("load.state.failed")
            }
        } else if results.isEmpty {
            DataUnavailableView(message: "没有找到相关的股票")
                .frame(maxHeight: .infinity)
                .accessibilityIdentifier("load.state.empty")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(results) { result in
                        SearchSecurityRow(
                            security: result.security,
                            name: result.name,
                            typeName: result.typeName,
                            rowIdentifier: "search.result.\(result.security.id)",
                            onSelect: onSelect
                        )
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("search.results")
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            AppSectionCaption("最近浏览")
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 7)
                .accessibilityIdentifier("search.recent.section")
            ForEach(recent) { entry in
                SearchSecurityRow(
                    security: entry.security,
                    name: entry.name,
                    typeName: nil,
                    rowIdentifier: "search.recent.\(entry.security.id)",
                    onSelect: onSelect
                )
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                AppSectionCaption("搜索历史")
                    .accessibilityIdentifier("search.history.section")
                Spacer()
                Button("清除搜索记录") {
                    history = []
                    UserDefaults.standard.set(history, forKey: "searchHistory")
                }
                .font(DesignTypography.text(size: 11, weight: .medium))
                .foregroundStyle(DesignTokens.fg3)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.history.clear")
            }
            .padding(.horizontal, 16)
            .padding(.top, 11)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(history.enumerated()), id: \.element) { index, term in
                        Button { keyword = term } label: {
                            Text(term)
                                .font(DesignTypography.text(size: 11, weight: .semibold))
                                .foregroundStyle(DesignTokens.fg2)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(DesignTokens.bg)
                                .clipShape(Capsule())
                                .overlay { Capsule().stroke(DesignTokens.line2, lineWidth: 1) }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("search.history.\(index)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 5)
            }
        }
    }

    private func search() async {
        let term = keyword.trimmingCharacters(in: .whitespaces)
        guard !term.isEmpty else {
            results = []
            searchError = nil
            presentation = .cached
            return
        }
        let source = settings.dataSourceRaw
        presentation = .loading
        do {
            let found = try await settings.repository.search(keyword: term)
            guard !Task.isCancelled,
                  keyword.trimmingCharacters(in: .whitespaces) == term,
                  settings.dataSourceRaw == source else { return }
            results = found
            searchError = nil
            presentation = .cached
            if !found.isEmpty {
                var newHistory = history.filter { $0 != term }
                newHistory.insert(term, at: 0)
                history = Array(newHistory.prefix(10))
                UserDefaults.standard.set(history, forKey: "searchHistory")
            }
        } catch {
            guard !Task.isCancelled,
                  keyword.trimmingCharacters(in: .whitespaces) == term,
                  settings.dataSourceRaw == source else { return }
            searchError = error
            results = []
            presentation = LoadPresentationState.resolve(
                hasValue: false,
                isLoading: false,
                observation: nil,
                error: error
            )
        }
    }
}

private struct SearchSecurityRow: View {
    @EnvironmentObject private var watchlist: WatchlistStore

    let security: SecurityID
    let name: String
    let typeName: String?
    let rowIdentifier: String
    var onSelect: ((SecurityID, String) -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            rowLink
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(rowAccessibilityLabel)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(rowIdentifier)

            Button {
                watchlist.toggle(security: security, name: name)
            } label: {
                Image(systemName: watchlist.contains(security) ? "star.fill" : "star")
                    .font(DesignTypography.text(size: 16, weight: .semibold))
                    .foregroundStyle(watchlist.contains(security) ? DesignTokens.acc : DesignTokens.fg2)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(watchlist.contains(security) ? "移出自选" : "加入自选"))
            .accessibilityValue(Text("\(name), \(security.code)"))
            .accessibilityIdentifier("watchlist.toggle.\(security.id)")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .overlay(alignment: .bottom) { AppHairlineDivider().padding(.leading, 16) }
    }

    @ViewBuilder
    private var rowLink: some View {
        if let onSelect {
            Button {
                onSelect(security, name)
            } label: {
                rowLabel
            }
            .buttonStyle(.plain)
        } else {
            QuoteNavigationLink(security: security, name: name) {
                rowLabel
            }
        }
    }

    private var rowLabel: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(DesignTypography.text(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .lineLimit(1)
                Text(security.code)
                    .font(DesignTypography.number(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
            }
            Spacer(minLength: 8)
            if let typeName {
                AppCapsuleChip(
                    title: LocalizedStringKey(typeName),
                    foreground: DesignTokens.fg2,
                    fill: DesignTokens.raised
                )
            }
        }
        .frame(maxWidth: .infinity, minHeight: 49, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var rowAccessibilityLabel: Text {
        let base = Text(name) + Text(", ") + Text(security.code)
        guard let typeName else { return base }
        return base + Text(", ") + Text(verbatim: NSLocalizedString(typeName, comment: ""))
    }
}
