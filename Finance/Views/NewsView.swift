import SwiftUI

struct NewsView: View {
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var session = NewsChannelSession()

    var body: some View {
        VStack(spacing: 0) {
            channelBar
            AppHairlineDivider()
            feed
        }
        .background(DesignTokens.bg)
        .task(id: settings.dataSourceRaw) {
            await session.reload(provider: settings.repository)
        }
        .appDetailChrome(
            title: Text("财经资讯"),
            subtitle: Text(settings.dataSourceKind.displayName) + Text(verbatim: " · ") + Text("5 个频道"),
            identifier: "news"
        )
    }

    private var channelBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(NewsChannel.allCases) { channel in
                    Button {
                        Task { await session.select(channel: channel, provider: settings.repository) }
                    } label: {
                        Text(LocalizedStringKey(channel.rawValue))
                            .font(DesignTypography.text(size: 11, weight: .semibold))
                            .foregroundStyle(session.channel == channel ? DesignTokens.acc : DesignTokens.fg2)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(session.channel == channel ? DesignTokens.accSoft : DesignTokens.bg)
                            .clipShape(Capsule())
                            .overlay {
                                Capsule()
                                    .stroke(
                                        session.channel == channel ? DesignTokens.acc : DesignTokens.line2,
                                        lineWidth: 1
                                    )
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("news.channel.\(channel.identifierComponent)")
                    .accessibilityAddTraits(session.channel == channel ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
        }
        .accessibilityIdentifier("news.channels")
    }

    @ViewBuilder
    private var feed: some View {
        if presentation == .failed || presentation == .unsupported,
           let error = session.loadError,
           session.items.isEmpty {
            ScrollView {
                LoadingErrorView(error: error) {
                    Task { await session.reload(provider: settings.repository) }
                }
                .accessibilityIdentifier("load.state.failed")
            }
            .refreshable { await session.reload(provider: settings.repository) }
            .accessibilityIdentifier("news.list")
        } else if presentation == .loading, session.items.isEmpty {
            ProgressView("正在加载资讯")
                .tint(DesignTokens.acc)
                .foregroundStyle(DesignTokens.fg2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("load.state.loading")
        } else if session.items.isEmpty {
            DataUnavailableView(message: "暂无要闻")
                .frame(maxHeight: .infinity)
                .accessibilityIdentifier("load.state.empty")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(session.items.enumerated()), id: \.element.id) { index, item in
                        NewsRow(
                            item: item,
                            channel: session.channel,
                            identifier: "news.row.\(session.channel.identifierComponent).\(index)"
                        )
                    }
                    if session.canLoadMore { loadMoreButton }
                }
            }
            .refreshable { await session.reload(provider: settings.repository) }
            .accessibilityIdentifier("news.list")
        }
    }

    /// News responses do not carry `SourceObservation`, so successful values and
    /// successful empty responses are cached rather than assigned invented freshness.
    private var presentation: LoadPresentationState {
        if session.isLoading { return .loading }
        if let error = session.loadError {
            return LoadPresentationState.resolve(
                hasValue: !session.items.isEmpty,
                isLoading: false,
                observation: nil,
                error: error
            )
        }
        return .cached
    }

    private var loadMoreButton: some View {
        Button {
            Task { await session.loadMore(provider: settings.repository) }
        } label: {
            HStack(spacing: 7) {
                if session.isLoadingMore { ProgressView().tint(DesignTokens.acc) }
                Text("加载更多")
                    .font(DesignTypography.text(size: 12, weight: .semibold))
            }
            .foregroundStyle(DesignTokens.acc)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(session.isLoadingMore)
        .accessibilityIdentifier("news.loadMore")
    }
}

struct NewsRow: View {
    let item: NewsItem
    let channel: NewsChannel
    let identifier: String

    var body: some View {
        Group {
            if let url = item.url {
                Link(destination: url) { content }
            } else {
                content
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(item.title))
        .accessibilityValue(metadataAccessibilityValue)
        .accessibilityAddTraits(item.url == nil ? [] : .isLink)
        .accessibilityIdentifier(identifier)
    }

    private var content: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                if let publishedAt = item.publishedAt {
                    Text(Format.shortTime(publishedAt))
                        .font(DesignTypography.number(size: 10, weight: .semibold))
                        .foregroundStyle(DesignTokens.fg2)
                }
                AppCapsuleChip(
                    title: LocalizedStringKey(channel.rawValue),
                    foreground: DesignTokens.acc,
                    fill: DesignTokens.accSoft
                )
            }
            .frame(width: 62, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(DesignTypography.text(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .lineLimit(3)

                if let displaySummary {
                    Text(displaySummary)
                        .font(DesignTypography.text(size: 11, weight: .regular))
                        .foregroundStyle(DesignTokens.fg2)
                        .lineLimit(2)
                }

                if let displaySource {
                    HStack(spacing: 5) {
                        Text(displaySource)
                        if item.url != nil {
                            Image(systemName: "link")
                                .font(DesignTypography.text(size: 9, weight: .medium))
                                .accessibilityHidden(true)
                        }
                    }
                    .font(DesignTypography.text(size: 10, weight: .medium))
                    .foregroundStyle(DesignTokens.fg3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { AppHairlineDivider().padding(.leading, 16) }
    }

    private var metadataAccessibilityValue: Text {
        var value = Text(verbatim: NSLocalizedString(channel.rawValue, comment: ""))
        if let publishedAt = item.publishedAt {
            value = Text(Format.shortTime(publishedAt)) + Text(", ") + value
        }
        if let displaySummary {
            value = value + Text(", ") + Text(displaySummary)
        }
        if let displaySource {
            value = value + Text(", ") + Text(displaySource)
        }
        return value
    }

    private var displaySummary: String? {
        guard let summary = item.summary, !summary.isEmpty, summary != item.title else { return nil }
        return summary
    }

    private var displaySource: String? {
        guard let source = item.source, !source.isEmpty else { return nil }
        return source
    }
}

private extension NewsChannel {
    var identifierComponent: String {
        switch self {
        case .flash: return "flash"
        case .headline: return "headline"
        case .company: return "company"
        case .global: return "global"
        case .strategy: return "strategy"
        }
    }
}
