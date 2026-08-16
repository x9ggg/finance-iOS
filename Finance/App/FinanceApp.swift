import SwiftUI
import UIKit
import Darwin

private enum LaunchPerformance {
    /// Kernel-recorded process creation time includes dyld and pre-main work, unlike an
    /// application-delegate timestamp. Used only by the opt-in launch acceptance test.
    static func processStartDate() -> Date? {
        var processInfo = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        let result = mib.withUnsafeMutableBufferPointer { pointer in
            sysctl(pointer.baseAddress, u_int(pointer.count), &processInfo, &size, nil, 0)
        }
        guard result == 0 else { return nil }
        let start = processInfo.kp_proc.p_starttime
        return Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
    }
}

/// Finance — 原生 SwiftUI 行情与模拟交易应用。
///
/// 数据源：东方财富公开接口（akshare 底层）/ Yahoo Finance 公开接口（yfinance 底层），
/// 可在「设置 → 数据源」切换。全部界面为原生 SwiftUI，无第三方 SDK。
/// 无公开数据源的功能清单见 README.md 与「我 → 数据源说明」。
@main
struct FinanceApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var watchlist = WatchlistStore()
    @StateObject private var paperAccount = PaperTradingAccount()
    @StateObject private var agentSettings = AgentSettingsStore()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(settings)
                .environmentObject(watchlist)
                .environmentObject(paperAccount)
                .environmentObject(agentSettings)
                .environment(\.locale, settings.appLanguage.locale ?? .autoupdatingCurrent)
                .preferredColorScheme(settings.appAppearance.colorScheme)
                .dynamicTypeSize(.medium)
                .tint(DesignTokens.acc)
                .foregroundStyle(DesignTokens.fg)
                .background(DesignTokens.bg.ignoresSafeArea())
        }
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case home
    case watchlist
    case markets
    case paper
    case settings

    var id: String { rawValue }

    var presentation: (title: LocalizedStringKey, systemImage: String) {
        switch self {
        case .home: return ("首页", "house.fill")
        case .watchlist: return ("自选", "star.fill")
        case .markets: return ("市场", "chart.line.uptrend.xyaxis")
        case .paper: return ("模拟盘", "chart.xyaxis.line")
        case .settings: return ("设置", "gearshape.fill")
        }
    }
}

/// Five persistent section roots. `TabView` keeps each section's navigation and
/// scroll state while `AppTabBar` supplies the visual and accessibility chrome.
struct RootTabView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var watchlist: WatchlistStore
    @State private var selectedSection: AppSection = .home
    @State private var lockedSection: AppSection = .home
    @State private var shellReadyMetric = "pending"
    @State private var shellContentReady = false
    @State private var hidesAppTabBar = false

    var body: some View {
#if DEBUG
        // DEBUG-only automation entry points. Release builds always use the normal shell.
        if let detail = ProcessInfo.processInfo.environment["UITEST_DETAIL"],
           let dot = detail.firstIndex(of: "."),
           let market = Market(rawValue: String(detail[..<dot])) {
            NavigationStack {
                StockDetailView(security: SecurityID(market: market, code: String(detail[detail.index(after: dot)...])),
                                name: "")
            }
        } else if let page = ProcessInfo.processInfo.environment["UITEST_PAGE"] {
            NavigationStack {
                switch page {
                case "stats": MarketStatsView()
                case "lhb": DragonTigerView()
                case "ipo": IPOCalendarView()
                case "fflow": FundFlowRankView()
                case "cb": ConvertibleBondView()
                case "pool": LimitUpView()
                default: MarketStatsView()
                }
            }
        } else {
            preloadingShell
        }
#else
        preloadingShell
#endif
    }

    @ViewBuilder
    private var appShell: some View {
        ZStack {
            DesignTokens.bg.ignoresSafeArea()
            if shellContentReady {
                TabView(selection: $selectedSection) {
                    ForEach(AppSection.allCases) { section in
                        sectionView(section)
                            // The system bar must be hidden from *inside* each tab.
                            // Applying it to the `TabView` targets an enclosing tab
                            // bar instead, which leaves the floating system bar
                            // drawn behind `AppTabBar` — visible as a stray pill on
                            // any destination that hides the custom bar.
                            .toolbar(.hidden, for: .tabBar)
                            .tag(section)
                    }
                }
                .environment(\.appSectionSelection, $selectedSection)
                .frame(maxWidth: AppLayout.maximumColumnWidth)
                .accessibilityIdentifier("app.column")
            } else {
                // The custom controls form an immediately interactive shell; expensive
                // navigation roots are attached on the next main-actor turn.
                Color.clear
                    .frame(maxWidth: AppLayout.maximumColumnWidth)
                    .accessibilityHidden(true)
            }
        }
        .environment(\.hidesAppTabBar, $hidesAppTabBar)
        .onPreferenceChange(HidesAppTabBarPreference.self) { hidesAppTabBar = $0 }
        .onChange(of: hidesAppTabBar) { _, hidden in
            if hidden { lockedSection = selectedSection }
        }
        .onChange(of: selectedSection) { _, newValue in
            if hidesAppTabBar, newValue != lockedSection {
                selectedSection = lockedSection
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !hidesAppTabBar {
                AppTabBar(selection: $selectedSection)
                    .frame(maxWidth: AppLayout.maximumColumnWidth)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func sectionView(_ section: AppSection) -> some View {
        switch section {
        case .home: HomeView()
        case .watchlist: WatchlistView()
        case .markets: MarketView()
        case .paper: PaperTradingView()
        case .settings: MeView()
        }
    }

    @ViewBuilder
    private var instrumentedShell: some View {
        if ProcessInfo.processInfo.arguments.contains("-UITEST_LAUNCH_METRICS") {
            appShell
                .overlay(alignment: .topLeading) {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: "Launch metric"))
                        .accessibilityValue(Text(verbatim: shellReadyMetric))
                        .accessibilityIdentifier("app.shell")
                        .allowsHitTesting(false)
                }
                .onAppear {
                    shellDidAppear(measureLaunch: true)
                }
        } else {
            appShell
                .onAppear { shellDidAppear(measureLaunch: false) }
        }
    }

    private func shellDidAppear(measureLaunch: Bool) {
        if measureLaunch, shellReadyMetric == "pending" {
            if let processStart = LaunchPerformance.processStartDate() {
                let duration = Date().timeIntervalSince(processStart)
                shellReadyMetric = "kernel:\(String(format: "%.6f", duration))"
            } else {
                shellReadyMetric = "unavailable"
            }
        }
        guard !shellContentReady else { return }
        Task { @MainActor in
            await Task.yield()
            shellContentReady = true
        }
    }

    private var preloadingShell: some View {
        instrumentedShell
        // 启动即预热常用数据（指数/自选/要闻/涨幅榜/板块），各 Tab 首开秒出；
        // 切换数据源后重新预热
        .task(id: settings.dataSourceRaw) {
            await Preloader.warmUp(provider: settings.repository,
                                   watchlist: watchlist.entries.map { $0.security })
        }
    }
}
