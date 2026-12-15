import Foundation
import Combine
import SwiftData
import SwiftUI

struct CacheMetadataEvent: Sendable {
    let key: String
    let provider: MarketDataSource
    let storedAt: Date
    let expiresAt: Date
}

@MainActor
final class CacheMetadataBus {
    static let shared = CacheMetadataBus()
    private var observer: ((CacheMetadataEvent) -> Void)?

    func observe(_ observer: @escaping (CacheMetadataEvent) -> Void) {
        self.observer = observer
    }

    func post(_ event: CacheMetadataEvent) {
        observer?(event)
    }
}

@Model
final class WatchlistRecord {
    @Attribute(.unique) var securityID: String
    var marketRaw: String
    var code: String
    var name: String
    var position: Int

    init(security: SecurityID, name: String, position: Int) {
        securityID = security.id
        marketRaw = security.market.rawValue
        code = security.code
        self.name = name
        self.position = position
    }

    var security: SecurityID? {
        guard let market = Market(rawValue: marketRaw) else { return nil }
        return SecurityID(market: market, code: code)
    }
}

@Model
final class BrowsingHistoryRecord {
    @Attribute(.unique) var securityID: String
    var marketRaw: String
    var code: String
    var name: String
    var viewedAt: Date

    init(security: SecurityID, name: String, viewedAt: Date = Date()) {
        securityID = security.id
        marketRaw = security.market.rawValue
        code = security.code
        self.name = name
        self.viewedAt = viewedAt
    }
}

/// Disk-persisted cache index only. Quote payloads remain in the bounded actor cache;
/// this model records provenance and age without serializing provider response bodies.
@Model
final class CacheMetadataRecord {
    @Attribute(.unique) var cacheKey: String
    var providerRaw: String
    var storedAt: Date
    var expiresAt: Date
    var schemaVersion: Int

    init(cacheKey: String, provider: MarketDataSource, storedAt: Date, expiresAt: Date, schemaVersion: Int = 1) {
        self.cacheKey = cacheKey
        providerRaw = provider.rawValue
        self.storedAt = storedAt
        self.expiresAt = expiresAt
        self.schemaVersion = schemaVersion
    }
}

@Model
final class PersistenceMarker {
    @Attribute(.unique) var key: String
    var value: String
    var updatedAt: Date

    init(key: String, value: String, updatedAt: Date = Date()) {
        self.key = key
        self.value = value
        self.updatedAt = updatedAt
    }
}

/// SwiftData-backed local watchlist and browsing history.
/// Existing `portfolios.json` data is imported once, normalized, deduplicated and backed up.
@MainActor
final class WatchlistStore: ObservableObject {
    struct Entry: Codable, Identifiable, Equatable {
        let security: SecurityID
        var name: String
        var id: String { security.id }
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var migrationIssue: String?
    @Published private(set) var persistenceIssue: String?
    private(set) var legacyBackupURL: URL?

    private static let migrationKey = "watchlist-json-v1"
    private let container: ModelContainer
    private let context: ModelContext

    private static let defaults: [Entry] = [
        Entry(security: SecurityID(market: .sh, code: "000001"), name: "上证指数"),
        Entry(security: SecurityID(market: .sz, code: "399001"), name: "深证成指"),
        Entry(security: SecurityID(market: .sh, code: "600000"), name: "浦发银行"),
    ]

    convenience init() {
#if DEBUG
        if ProcessInfo.processInfo.environment["UITEST_EMPTY_WATCHLIST"] == "1" {
            let container = try! Self.makeInMemoryContainer()
            let missing = FileManager.default.temporaryDirectory
                .appendingPathComponent("ui-test-no-legacy-\(UUID().uuidString).json")
            try! self.init(container: container, legacyJSONURL: missing, seedDefaultsWhenNoLegacy: false)
            return
        }
#endif
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let legacyURL = documents.appendingPathComponent("portfolios.json")
        do {
            try self.init(
                container: Self.makePersistentContainer(),
                legacyJSONURL: legacyURL,
                seedDefaultsWhenNoLegacy: true
            )
        } catch {
            try! self.init(
                container: Self.makeInMemoryContainer(),
                legacyJSONURL: legacyURL,
                seedDefaultsWhenNoLegacy: true
            )
            persistenceIssue = "Local database could not be opened. Changes are temporary until the next launch."
        }
    }

    init(
        container: ModelContainer,
        legacyJSONURL: URL,
        seedDefaultsWhenNoLegacy: Bool
    ) throws {
        self.container = container
        context = ModelContext(container)
        observeCacheMetadata()
        try migrateIfNeeded(from: legacyJSONURL, seedDefaultsWhenNoLegacy: seedDefaultsWhenNoLegacy)
        try reload()
    }

    static func makeInMemoryContainer() throws -> ModelContainer {
        try makeContainer(inMemory: true)
    }

    private static func makePersistentContainer() throws -> ModelContainer {
        try makeContainer(inMemory: false)
    }

    private static func makeContainer(inMemory: Bool) throws -> ModelContainer {
        let schema = Schema([
            WatchlistRecord.self,
            BrowsingHistoryRecord.self,
            CacheMetadataRecord.self,
            PersistenceMarker.self,
        ])
        let configuration = ModelConfiguration("NineFinance", schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    func contains(_ security: SecurityID) -> Bool {
        entries.contains { $0.security == security }
    }

    func add(security: SecurityID, name: String) {
        let canonical = SecurityID(market: security.market, code: security.code)
        guard !contains(canonical) else { return }
        context.insert(WatchlistRecord(security: canonical, name: name, position: 0))
        shiftPositions(startingAt: 0, excluding: canonical.id)
        persistAndReload()
    }

    func remove(_ security: SecurityID) {
        let canonicalID = SecurityID(market: security.market, code: security.code).id
        if let record = fetchRecords().first(where: { $0.securityID == canonicalID }) {
            context.delete(record)
            persistAndReload()
        }
    }

    func remove(atOffsets offsets: IndexSet) {
        let removedIDs = Set(offsets.compactMap { entries.indices.contains($0) ? entries[$0].id : nil })
        for record in fetchRecords() where removedIDs.contains(record.securityID) {
            context.delete(record)
        }
        persistAndReload()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var reordered = entries
        reordered.move(fromOffsets: source, toOffset: destination)
        let records = Dictionary(uniqueKeysWithValues: fetchRecords().map { ($0.securityID, $0) })
        for (position, entry) in reordered.enumerated() { records[entry.id]?.position = position }
        persistAndReload()
    }

    func toggle(security: SecurityID, name: String) {
        contains(security) ? remove(security) : add(security: security, name: name)
    }

    func recordViewed(security: SecurityID, name: String, at date: Date = Date()) {
        let id = security.id
        let descriptor = FetchDescriptor<BrowsingHistoryRecord>(predicate: #Predicate { $0.securityID == id })
        if let record = try? context.fetch(descriptor).first {
            record.name = name
            record.viewedAt = date
        } else {
            context.insert(BrowsingHistoryRecord(security: security, name: name, viewedAt: date))
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            persistenceIssue = "Browsing history could not be saved."
        }
    }

    func recentHistory(limit: Int = 20) -> [Entry] {
        var descriptor = FetchDescriptor<BrowsingHistoryRecord>(sortBy: [SortDescriptor(\.viewedAt, order: .reverse)])
        descriptor.fetchLimit = limit
        return (try? context.fetch(descriptor))?.compactMap { record in
            guard let market = Market(rawValue: record.marketRaw) else { return nil }
            return Entry(security: SecurityID(market: market, code: record.code), name: record.name)
        } ?? []
    }

    func cacheMetadataCount() -> Int {
        (try? context.fetch(FetchDescriptor<CacheMetadataRecord>()).count) ?? 0
    }

    private func observeCacheMetadata() {
        CacheMetadataBus.shared.observe { [weak self] event in
                guard let self else { return }
                self.recordCacheMetadata(
                    key: event.key,
                    providerRaw: event.provider.rawValue,
                    storedAt: event.storedAt,
                    expiresAt: event.expiresAt
                )
        }
    }

    func recordCacheMetadata(
        key: String,
        providerRaw: String,
        storedAt: Date,
        expiresAt: Date
    ) {
        let descriptor = FetchDescriptor<CacheMetadataRecord>(predicate: #Predicate { $0.cacheKey == key })
        if let record = try? context.fetch(descriptor).first {
            record.providerRaw = providerRaw
            record.storedAt = storedAt
            record.expiresAt = expiresAt
        } else {
            let provider = MarketDataSource(rawValue: providerRaw) ?? .unknown
            context.insert(CacheMetadataRecord(
                cacheKey: key,
                provider: provider,
                storedAt: storedAt,
                expiresAt: expiresAt
            ))
        }
        // 元数据只用于来源/年龄诊断，容量受限，避免长期浏览导致磁盘索引无界增长。
        let all = FetchDescriptor<CacheMetadataRecord>(sortBy: [SortDescriptor(\.storedAt, order: .reverse)])
        if let records = try? context.fetch(all), records.count > 512 {
            records.dropFirst(512).forEach(context.delete)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            persistenceIssue = "Cache metadata could not be saved: \(error.localizedDescription)"
        }
    }

    private func migrateIfNeeded(from legacyURL: URL, seedDefaultsWhenNoLegacy: Bool) throws {
        let key = Self.migrationKey
        let markerDescriptor = FetchDescriptor<PersistenceMarker>(predicate: #Predicate { $0.key == key })
        if try !context.fetch(markerDescriptor).isEmpty { return }

        let existing = fetchRecords()
        if !existing.isEmpty {
            context.insert(PersistenceMarker(key: key, value: "existing-swiftdata"))
            try context.save()
            return
        }

        guard FileManager.default.fileExists(atPath: legacyURL.path) else {
            if seedDefaultsWhenNoLegacy { insert(Self.defaults) }
            context.insert(PersistenceMarker(key: key, value: "no-legacy"))
            try context.save()
            return
        }

        let original = try Data(contentsOf: legacyURL)
        let decoded: [Entry]
        do {
            decoded = try JSONDecoder().decode([Entry].self, from: original)
        } catch {
            migrationIssue = "Saved watchlist file could not be read; the file was left unchanged."
            return
        }

        var seen = Set<String>()
        let normalized = decoded.compactMap { entry -> Entry? in
            let security = SecurityID(market: entry.security.market, code: entry.security.code)
            guard !security.code.isEmpty, seen.insert(security.id).inserted else { return nil }
            return Entry(security: security, name: entry.name)
        }
        let backup = legacyURL.deletingPathExtension().appendingPathExtension("migrated-backup.json")
        do {
            if !FileManager.default.fileExists(atPath: backup.path) {
                try FileManager.default.copyItem(at: legacyURL, to: backup)
            }
            insert(normalized)
            context.insert(PersistenceMarker(key: key, value: "imported"))
            try context.save()
            legacyBackupURL = backup
        } catch {
            context.rollback()
            migrationIssue = "Watchlist import will retry on the next launch."
        }
    }

    private func insert(_ values: [Entry]) {
        for (position, entry) in values.enumerated() {
            context.insert(WatchlistRecord(security: entry.security, name: entry.name, position: position))
        }
    }

    private func fetchRecords() -> [WatchlistRecord] {
        let descriptor = FetchDescriptor<WatchlistRecord>(sortBy: [SortDescriptor(\.position)])
        return (try? context.fetch(descriptor)) ?? []
    }

    private func reload() throws {
        entries = fetchRecords().compactMap { record in
            record.security.map { Entry(security: $0, name: record.name) }
        }
    }

    private func persistAndReload() {
        let records = fetchRecords()
        for (position, record) in records.enumerated() { record.position = position }
        do {
            try context.save()
            try reload()
        } catch {
            context.rollback()
            persistenceIssue = "Watchlist changes could not be saved. Please retry."
            try? reload()
        }
    }

    private func shiftPositions(startingAt start: Int, excluding excludedID: String) {
        for record in fetchRecords() where record.securityID != excludedID && record.position >= start {
            record.position += 1
        }
    }
}
