import Foundation

// Single Bridge-side owner of the per-bar feature-table and analysis-basis
// caliber. The model prompt's tables are assembled by Core; this owner holds
// the authoritative caliber definitions and every Bridge-side take-up point —
// the disclosure tables, the follow-up model messages, and the deterministic
// summary window — so model-facing and UI-disclosed tables never drift.

enum AgentBasisCaliber {
    /// 结构块窗口：40 根已收盘 K 线。One authoritative window that the model
    /// prompt's structure block (`MarketFeatures.defaultLookback`), the
    /// deterministic summary's recompute window, and the geometry-table output
    /// truncation all align on.
    static let structureWindowBars = MarketFeatures.defaultLookback

    // MARK: - 逐棒几何表（模型提示侧与展示侧共用）

    /// Authoritative caliber for the geometry rows the model prompt carries:
    /// multi-bar geometry features are computed across the full closed-bar
    /// window first, then truncated to the newest `structureWindowBars` rows.
    static func promptGeometryRows(for frame: KlineFrame) -> [KlineGeometryFeature] {
        KlineFeatures.computeKlineGeometryFeatures(frame, limit: structureWindowBars)
    }

    /// Geometry rows the analysis-basis disclosure renders: a mirror of what
    /// the model actually received, never an independent window.
    static func disclosureGeometryRows(for frame: KlineFrame) -> [KlineGeometryFeature] {
        promptGeometryRows(for: frame)
    }

    // MARK: - K 线数据表（模型提示侧）

    /// Kline data table attached to model-facing messages (the follow-up
    /// source-snapshot block). Full analysis window, no truncation — the
    /// same caliber Core's `PromptAssembler` uses for stage 1/2.
    static func modelKlineTable(for snapshot: AnalysisSnapshot) -> String {
        KlineTableRenderer.renderKlineTable(snapshot.asKlineFrame())
    }

    // MARK: - 结构辅助特征（分析依据 · 结构辅助块）

    /// Structure features for the disclosure's 结构辅助块， computed on the
    /// full frame with the shared structure window — the same inputs Core's
    /// prompt block uses (`MarketFeatures.defaultLookback`).
    static func structureFeatures(for frame: KlineFrame) -> SimpleMarketFeatures {
        MarketFeatures.computeSimpleMarketFeatures(frame, lookback: structureWindowBars)
    }

    /// Disclosure fact row for the recent-pivot pullback field, routed through
    /// the single owner so no parallel construction site can drift.
    static func pullbackFact(from features: SimpleMarketFeatures) -> AgentBasisFactRow {
        AgentBasisFactRow(
            kind: .pullback,
            value: .pullback(depthAtr: features.pullbackDepthAtr, bars: features.pullbackBars),
            signedValue: nil
        )
    }
}

/// Registry of any remaining upstream known-defect fields surfaced through the
/// analysis basis. Empty once `FA_desktop#17` and `FA_desktop#18` are resolved
/// and synced; retained in the owner so future upstream defect annotations have
/// a single canonical home.
enum AgentBasisKnownDefectField: CaseIterable, Sendable, Equatable {
    static let allCases: [AgentBasisKnownDefectField] = []

    var factKind: AgentBasisFactKind {
        switch self {}
    }

    var upstreamIssue: String {
        switch self {}
    }
}
