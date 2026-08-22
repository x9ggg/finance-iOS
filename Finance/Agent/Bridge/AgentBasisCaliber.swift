import Foundation

// Single Bridge-side owner of the per-bar feature-table and analysis-basis
// caliber. The model prompt's tables are assembled by frozen Core; this
// owner holds the authoritative caliber definitions and every Bridge-side
// take-up point — the disclosure tables, the follow-up model messages, the
// deterministic summary window — so when an upstream fix lands, this
// repository's share of the change is confined to this file. The owner
// mirrors Core's actual behavior, including its two known defects below,
// and never corrects it. The golden parity is generated against the
// upstream caliber, so "fixing" a mirror here would desynchronize the
// prompt from Core without making any field correct.

enum AgentBasisCaliber {
    /// 结构块窗口：40 根已收盘 K 线。One authoritative window that the model
    /// prompt's structure block (Core's default lookback), the deterministic
    /// summary's recompute window, and the spec'd geometry-table output
    /// truncation all align on.
    static let structureWindowBars = 40

    // MARK: - 逐棒几何表（模型提示侧与展示侧共用）

    /// Authoritative caliber for the geometry rows the model prompt
    /// carries. KNOWN UPSTREAM DEFECT: Core's `PromptAssembler` does not
    /// pass the row limit (FA_desktop#17, docs/ARCHITECTURE.md 已知代价 7),
    /// so stage 1 and 2 currently send the full ~120-bar window instead of
    /// the spec'd newest `structureWindowBars` rows. This function mirrors
    /// that actual behavior. When the upstream fix lands, this function is
    /// the single landing point: pass `limit: structureWindowBars` and the
    /// disclosure moves together with the fixed prompt.
    static func promptGeometryRows(for frame: KlineFrame) -> [KlineGeometryFeature] {
        KlineFeatures.computeKlineGeometryFeatures(frame)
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
    /// prompt block uses (its default lookback equals `structureWindowBars`).
    static func structureFeatures(for frame: KlineFrame) -> SimpleMarketFeatures {
        MarketFeatures.computeSimpleMarketFeatures(frame, lookback: structureWindowBars)
    }

    /// Disclosure fact row for the known-defect pullback field, so the
    /// annotation travels with the value instead of living at a call site.
    /// The value passes through frozen Core unchanged — see
    /// `AgentBasisKnownDefectField.pullbackFromRecentExtreme`.
    static func pullbackFact(from features: SimpleMarketFeatures) -> AgentBasisFactRow {
        AgentBasisFactRow(
            kind: AgentBasisKnownDefectField.pullbackFromRecentExtreme.factKind,
            value: .pullback(depthAtr: features.pullbackDepthAtr, bars: features.pullbackBars),
            signedValue: nil
        )
    }
}

/// Known-defect fields surfaced through the analysis basis. The values are
/// passed through unchanged from frozen Core; only the annotation — what is
/// wrong and where the fix lives — is owned here, in one place.
enum AgentBasisKnownDefectField: String, CaseIterable, Sendable, Equatable {
    /// 「自最近极点回撤」: upstream `pullbackMetrics` anchors on the window's
    /// OLDEST pivot, so the depth is always the window-edge value and the
    /// bar count is always the window length minus one — the title does not
    /// match the meaning. The rendered sentence also enters the model prompt,
    /// and the golden parity is generated against this upstream caliber
    /// (passing parity does not certify the field). Fix belongs upstream.
    case pullbackFromRecentExtreme = "pullback"

    /// The disclosure fact this annotation governs. The row builder routes
    /// through this mapping, so the annotation and the projected fact cannot
    /// drift apart.
    var factKind: AgentBasisFactKind {
        switch self {
        case .pullbackFromRecentExtreme: return .pullback
        }
    }

    /// Upstream tracking for the defect, one authoritative mapping.
    var upstreamIssue: String {
        switch self {
        case .pullbackFromRecentExtreme:
            return "FA_desktop#18"
        }
    }
}
