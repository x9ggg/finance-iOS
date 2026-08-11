import Foundation
import Combine
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case simplifiedChinese
    case english

    var id: String { rawValue }

    var locale: Locale? {
        switch self {
        case .system: return nil
        case .simplifiedChinese: return Locale(identifier: "zh-Hans")
        case .english: return Locale(identifier: "en")
        }
    }

    var titleKey: LocalizedStringKey {
        switch self {
        case .system: return "跟随系统"
        case .simplifiedChinese: return "简体中文"
        case .english: return "英文"
        }
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case dark
    case light

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    var titleKey: LocalizedStringKey {
        switch self {
        case .system: return "跟随系统"
        case .dark: return "深色"
        case .light: return "浅色"
        }
    }
}

enum GainLossColorRole: Equatable {
    case red
    case green
    case neutral
}

enum GainLossConvention: String, CaseIterable, Identifiable {
    case redUpGreenDown
    case greenUpRedDown

    var id: String { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .redUpGreenDown: return "红涨绿跌"
        case .greenUpRedDown: return "绿涨红跌"
        }
    }

    func role(for value: Double?) -> GainLossColorRole {
        guard let value, value != 0 else { return .neutral }
        switch (self, value > 0) {
        case (.redUpGreenDown, true), (.greenUpRedDown, false): return .red
        case (.redUpGreenDown, false), (.greenUpRedDown, true): return .green
        }
    }

    func symbol(for value: Double?) -> String {
        guard let value, value != 0 else { return "—" }
        return value > 0 ? "▲" : "▼"
    }
}

enum RefreshInterval: Int, CaseIterable, Identifiable {
    case off = 0
    case fiveSeconds = 5
    case fifteenSeconds = 15
    case thirtySeconds = 30
    case sixtySeconds = 60

    var id: Int { rawValue }

    var titleKey: LocalizedStringKey {
        switch self {
        case .off: return "不自动刷新"
        case .fiveSeconds: return "5 秒"
        case .fifteenSeconds: return "15 秒"
        case .thirtySeconds: return "30 秒"
        case .sixtySeconds: return "60 秒"
        }
    }
}

/// 数据源种类。按能力自动路由或手动选择公开数据源。
enum DataSourceKind: String, CaseIterable, Identifiable, Hashable {
    case automatic
    case eastmoney // akshare 底层（东方财富）
    case tencent   // 腾讯财经
    case yahoo     // yfinance 底层（Yahoo Finance）

    var id: String { rawValue }

    var displayName: LocalizedStringKey {
        switch self {
        case .automatic: return "自动选择"
        case .eastmoney: return "东方财富 (akshare)"
        case .tencent: return "腾讯财经"
        case .yahoo: return "Yahoo Finance (yfinance)"
        }
    }

    var footnote: LocalizedStringKey {
        switch self {
        case .automatic:
            return "按市场和能力选择来源；A股快照优先腾讯，排行、资讯和扩展数据使用东方财富。"
        case .eastmoney:
            return "akshare 股票接口的底层数据源，能力最全：沪深港美行情、五档、排行、板块、资讯、新股、涨停池、龙虎榜、资金流、F10 等。东财主机不稳时自动回退腾讯/新浪/Yahoo。"
        case .tencent:
            return "主机最稳、响应最快。覆盖沪深港美行情快照、A股五档、分时/五日分时、复权K线、搜索；不提供排行、板块、资讯、涨停池、F10 等（会显示「数据源不支持」）。"
        case .yahoo:
            return "yfinance 的底层数据源，覆盖行情快照、分时、K线、搜索、个股新闻；不提供五档、逐笔、排行、板块、涨停池、新股日历、F10。"
        }
    }
}

/// 全局设置，包含数据源、外观、语言和刷新策略。
@MainActor
final class AppSettings: ObservableObject {
    @AppStorage("dataSource") var dataSourceRaw: String = DataSourceKind.automatic.rawValue
    /// 行情自动刷新间隔（秒），0 = 不自动刷新。
    /// 公开数据源无推送通道时，统一使用轮询刷新。
    @AppStorage("refreshInterval") var refreshInterval: Int = 15
    @AppStorage("appLanguage") var appLanguageRaw: String = AppLanguage.system.rawValue
    @AppStorage("gainLossConvention") var gainLossConventionRaw: String = GainLossConvention.redUpGreenDown.rawValue
    @AppStorage("appAppearance") var appAppearanceRaw: String = AppAppearance.system.rawValue
    private var providerCache: [DataSourceKind: MarketDataProvider] = [:]
#if DEBUG
    private var uiTestProvider: MarketDataProvider?
#endif

    var dataSourceKind: DataSourceKind {
        get { DataSourceKind(rawValue: dataSourceRaw) ?? .automatic }
        set {
            dataSourceRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var appLanguage: AppLanguage {
        get { AppLanguage(rawValue: appLanguageRaw) ?? .system }
        set {
            appLanguageRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var gainLossConvention: GainLossConvention {
        get { GainLossConvention(rawValue: gainLossConventionRaw) ?? .redUpGreenDown }
        set {
            gainLossConventionRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var appAppearance: AppAppearance {
        get { AppAppearance(rawValue: appAppearanceRaw) ?? .system }
        set {
            appAppearanceRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    /// 当前数据源实例（带 TTL 缓存 + 并发请求合并，见 ResponseCache）
    var provider: MarketDataProvider {
#if DEBUG
        if ProcessInfo.processInfo.environment["UITEST_MARKET_FIXTURES"] == "1" {
            if let uiTestProvider { return uiTestProvider }
            let created = CachedDataProvider(base: UITestMarketProvider())
            uiTestProvider = created
            return created
        }
#endif
        if let cached = providerCache[dataSourceKind] { return cached }
        let created = CachedDataProvider(base: ResilientMarketDataProvider(mode: dataSourceKind))
        providerCache[dataSourceKind] = created
        return created
    }

    /// Unified repository boundary used by all pages. Alias of `provider` so View/ViewModel
    /// call sites express Repository rather than a concrete adapter.
    var repository: MarketDataProvider { provider }

    func provider(for capability: MarketDataCapability, market: Market) -> MarketDataProvider {
        // 路由器在内部按证券市场和能力选择来源；保留参数让调用点明确表达意图，
        // 同时避免页面自行决定 Provider。
        _ = capability
        _ = market
        return repository
    }

    static let refreshChoices = RefreshInterval.allCases
}
