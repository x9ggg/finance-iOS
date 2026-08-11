import Foundation

/// 无可靠免费公开源的产品能力目录。
/// 每条记录保留可发现入口所需字段，供设置页说明与文档交叉校验。
enum UnsupportedCapabilityCategory: String, CaseIterable, Identifiable, Sendable {
    case level2Depth
    case optionsFutures
    case specialSecurities
    case proprietaryIndicators
    case platformContent
    case realtimePush

    var id: String { rawValue }

    var title: String {
        switch self {
        case .level2Depth: return "Level-2 深度行情"
        case .optionsFutures: return "期权与期货"
        case .specialSecurities: return "特色证券与互联互通"
        case .proprietaryIndicators: return "厂商专有指标"
        case .platformContent: return "平台独家内容"
        case .realtimePush: return "实时推送通道"
        }
    }
}

struct UnsupportedCapabilityEntry: Identifiable, Equatable, Sendable {
    let id: String
    let category: UnsupportedCapabilityCategory
    let capabilityLabels: [String]
    let purpose: String
    let requiredFields: [String]
    let missingFields: [String]
    let reason: String
    let possibleAlternatives: [String]

    /// 说明页与敏感信息扫描使用的纯文本视图。
    var documentationText: String {
        ([purpose, reason] + capabilityLabels + requiredFields + missingFields + possibleAlternatives)
            .joined(separator: "\n")
    }
}

enum UnsupportedCapabilityCatalog {
    static let all: [UnsupportedCapabilityEntry] = [
        UnsupportedCapabilityEntry(
            id: "level2-ten-thousand-queue",
            category: .level2Depth,
            capabilityLabels: [
                "十档/千档深度行情",
                "逐笔委托",
                "全息队列",
                "经纪席位",
            ],
            purpose: "十档/千档盘口、逐笔委托、全息队列与港股经纪席位",
            requiredFields: ["档位价格", "委托量", "队列明细", "经纪席位", "委托方向"],
            missingFields: ["十档以上盘口", "千档/全息队列", "逐笔委托还原", "港股经纪席位"],
            reason: "属于交易所 Level-2 / L2 Plus 付费深度行情，无可靠免费公开移动端契约",
            possibleAlternatives: ["交易所或持牌供应商商业深度行情", "用户自有授权后端"]
        ),
        UnsupportedCapabilityEntry(
            id: "hk-us-depth",
            category: .level2Depth,
            capabilityLabels: [
                "港美股深度盘口",
                "经纪席位",
            ],
            purpose: "港股与美股完整五档及深度字段",
            requiredFields: ["五档买卖价量", "经纪席位", "VCM/竞价扩展字段"],
            missingFields: ["港股/美股可靠免费五档", "经纪席位队列"],
            reason: "免费公开源通常仅提供一档或延迟摘要，不能伪装为完整五档",
            possibleAlternatives: ["持牌券商行情接口", "交易所许可供应商"]
        ),
        UnsupportedCapabilityEntry(
            id: "options",
            category: .optionsFutures,
            capabilityLabels: [
                "期权链",
                "T 型报价",
                "标的关联",
            ],
            purpose: "期权列表、T 型报价与标的关联",
            requiredFields: ["合约代码", "行权价", "到期日", "认购/认沽", "隐含波动", "盘口"],
            missingFields: ["完整期权链", "T 型报价盘口", "稳定免费实时字段"],
            reason: "免费来源的完整性、实时性和授权不可保证",
            possibleAlternatives: ["券商授权期权 API", "交易所许可数据供应商"]
        ),
        UnsupportedCapabilityEntry(
            id: "futures",
            category: .optionsFutures,
            capabilityLabels: [
                "期货全市场行情",
                "期货合约快照",
            ],
            purpose: "中金所/大商所/郑商所/上期所/能源中心等期货全市场行情",
            requiredFields: ["合约", "最新价", "结算价", "持仓量", "成交量额"],
            missingFields: ["全市场合约覆盖", "稳定结算与持仓字段"],
            reason: "免费源覆盖不稳定，当前不作为产品能力交付",
            possibleAlternatives: ["持牌期货数据服务", "后续在能力矩阵验证后扩展"]
        ),
        UnsupportedCapabilityEntry(
            id: "cdr-gdr-uk-offer",
            category: .specialSecurities,
            capabilityLabels: [
                "跨市场证券映射",
                "关联证券",
                "要约收购",
            ],
            purpose: "沪伦通 CDR/GDR、关联英股与要约收购",
            requiredFields: ["双边证券映射", "关联代码/市场", "双边价格", "要约价与期限"],
            missingFields: ["稳定免费证券映射", "完整双边行情", "要约状态字段"],
            reason: "缺少稳定完整的免费证券映射与行情契约",
            possibleAlternatives: ["交易所公告与公司行动数据", "商业公司行动服务"]
        ),
        UnsupportedCapabilityEntry(
            id: "price-volume-tables",
            category: .specialSecurities,
            capabilityLabels: [
                "分价表",
                "分量表",
            ],
            purpose: "分价表与分量表",
            requiredFields: ["价格档位", "成交量", "占比"],
            missingFields: ["直接公开分价/分量接口"],
            reason: "无直接公开接口；未来可由可靠逐笔本地聚合后扩展",
            possibleAlternatives: ["在逐笔契约稳定后本地聚合重建"]
        ),
        UnsupportedCapabilityEntry(
            id: "proprietary-fund-flow-indicators",
            category: .proprietaryIndicators,
            capabilityLabels: [
                "专有资金流指标",
            ],
            purpose: "DDX/DDY/DDZ/BBD 等专有资金流增值指标",
            requiredFields: ["DDX", "DDY", "DDZ", "BBD", "单数比"],
            missingFields: ["厂商自研指标算法与口径"],
            reason: "算法和口径未公开，公开源无法复现等价值",
            possibleAlternatives: ["使用公开成交数据定义新的指标，并标明口径"]
        ),
        UnsupportedCapabilityEntry(
            id: "vip-news-roadshow",
            category: .platformContent,
            capabilityLabels: [
                "VIP 资讯",
                "路演",
                "董秘互动",
                "公告与研报全文",
            ],
            purpose: "财联社 VIP、路演、董秘互动、公告全文与完整研报",
            requiredFields: ["VIP 栏目正文", "路演时间/主题/状态", "嘉宾与问答", "公告/研报正文"],
            missingFields: ["付费 VIP 正文", "路演互动", "稳定公开公告/研报移动端契约"],
            reason: "内容或交互受版权与授权限制，免费公开源无法完整替代",
            possibleAlternatives: ["发行人与交易所公告", "获授权新闻/研报服务", "公开资讯频道（非 VIP）"]
        ),
        UnsupportedCapabilityEntry(
            id: "subnew-ranking",
            category: .specialSecurities,
            capabilityLabels: [
                "次新股排行",
                "次新债排行",
            ],
            purpose: "次新股与次新债连板/排名统计",
            requiredFields: ["上市日", "连板天数", "排名", "涨跌"],
            missingFields: ["稳定直接的次新排行公开契约"],
            reason: "可由新股历史与行情推算，但当前无稳定直接替代",
            possibleAlternatives: ["新股日历 + 历史行情本地推算（待验证后扩展）"]
        ),
        UnsupportedCapabilityEntry(
            id: "realtime-push",
            category: .realtimePush,
            capabilityLabels: [
                "实时行情推送",
            ],
            purpose: "TCP/MQTT 秒级快照与逐笔推送",
            requiredFields: ["推送通道", "订阅主题", "秒级快照", "逐笔推送"],
            missingFields: ["公开可鉴权推送 SLA", "可持续的移动端推送契约"],
            reason: "公开数据源均为拉取式，无交易所级实时推送授权",
            possibleAlternatives: ["前台定时轮询（已实现）", "用户自有授权实时后端"]
        ),
    ]

    static func entries(in category: UnsupportedCapabilityCategory) -> [UnsupportedCapabilityEntry] {
        all.filter { $0.category == category }
    }
}
