import Foundation

enum EastmoneyDiscoverySupport {
    static func rankingSort(for type: RankingType) -> (field: String, ascending: Bool) {
        switch type {
        case .gainers: return ("f3", false)
        case .losers: return ("f3", true)
        case .changeAmount: return ("f4", false)
        case .volume: return ("f5", false)
        case .amount: return ("f6", false)
        case .turnover: return ("f8", false)
        case .volumeRatio: return ("f10", false)
        case .amplitude: return ("f7", false)
        }
    }
    static func parseBoardItem(_ d: [String: Any]) -> BoardItem? {
        guard let code = d.string("f12"), let name = d.string("f14") else { return nil }
        return BoardItem(code: code, name: name, changePercent: d.double("f3"), totalMarketCap: d.double("f20"), leaderName: d.string("f128"), leaderChangePercent: d.double("f136"))
    }
    static func parseColumnNews(_ list: [[String: Any]]) -> [NewsItem] {
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm:ss", timeZone: TimeZone(identifier: "Asia/Shanghai"))
        return list.compactMap { d in
            guard let title = d.string("title") else { return nil }
            let link = d.string("uniqueUrl") ?? d.string("url")
            return NewsItem(id: d.string("code") ?? title, title: title, summary: d.string("summary"), source: d.string("mediaName"), publishedAt: d.string("showTime").flatMap { formatter.date(from: $0) }, url: link.flatMap { URL(string: $0) })
        }
    }
    static func parseFlashNews(_ list: [[String: Any]]) -> [NewsItem] {
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm:ss", timeZone: TimeZone(identifier: "Asia/Shanghai"))
        return list.compactMap { d in
            guard let title = d.string("title") ?? d.string("summary") else { return nil }
            let link = d.string("code").map { "https://finance.eastmoney.com/a/\($0).html" }
            return NewsItem(id: d.string("code") ?? title, title: title, summary: d.string("summary") == title ? nil : d.string("summary"), source: "东方财富快讯", publishedAt: d.string("showTime").flatMap { formatter.date(from: $0) }, url: link.flatMap { URL(string: $0) })
        }
    }
    static func parseStockNews(_ items: [[String: Any]]) -> [NewsItem] {
        let formatter = DateFormatter.serverFormat("yyyy-MM-dd HH:mm:ss", timeZone: TimeZone(identifier: "Asia/Shanghai"))
        return items.compactMap { d in
            guard let title = d.string("title") else { return nil }
            return NewsItem(id: d.string("code") ?? title, title: title, summary: d.string("content"), source: d.string("mediaName"), publishedAt: d.string("date").flatMap { formatter.date(from: $0) }, url: d.string("url").flatMap { URL(string: $0) })
        }
    }
}
