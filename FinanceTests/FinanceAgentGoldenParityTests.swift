import CoreFoundation
import Foundation
import XCTest
@testable import Finance

final class FinanceAgentGoldenParityTests: XCTestCase {
    func testPromptDirectoriesAreBundledAndReadableByFilename() {
        let strategy = PromptLibrary.shared.strategyText("二元决策.txt")
        let internalRule = PromptLibrary.shared.internalText("_STAGE1_OUTPUT_REMINDER")

        XCTAssertFalse(strategy.hasPrefix("[ERROR:"))
        XCTAssertFalse(strategy.isEmpty)
        XCTAssertFalse(internalRule.hasPrefix("[ERROR:"))
        XCTAssertFalse(internalRule.isEmpty)
    }

    func testSwiftFeaturePipelineMatchesAuthoritativePythonGoldenSamples() throws {
        for sample in try loadGoldenCases() {
            let name = try string(sample, "name")
            let bars = try dictionaries(sample, "bars").map(makeBar)
            let expected = try dictionary(sample, "expected")

            let indicators = computeIndicators(bars: bars)
            let frame = KlineFrame(
                symbol: "GOLDEN",
                timeframe: "1D",
                bars: bars,
                indicators: indicators,
                snapshotTsLocalMs: 0
            )
            let geometry = KlineFeatures.computeKlineGeometryFeatures(frame)
            let market = MarketFeatures.computeSimpleMarketFeatures(frame)
            let direction = DecisionNodes.judgeDirection(frame).0

            let actual: [String: Any] = [
                "indicators": indicatorsJSON(indicators),
                "geometry": geometry.map(geometryJSON),
                "market_features": marketJSON(market),
                "gate_nodes": DecisionNodes.programGateNodes(frame).map(\.anyObject),
                "program_direction": direction,
                "program_features": MarketFeatures.buildProgramFeaturesDict(frame).anyObject,
            ]

            assertJSONEqual(actual, expected, path: name)
        }
    }

    func testGoldenSamplesExerciseRequiredNumericalAndDecisionBoundaries() throws {
        let samples = try loadGoldenCases()
        let boundary = try namedCase("geometry_boundaries", in: samples)
        let expected = try dictionary(boundary, "expected")
        let indicators = try dictionary(expected, "indicators")
        let ema = try array(indicators, "ema20")
        let atr = try array(indicators, "atr14")
        XCTAssertTrue(ema.suffix(19).allSatisfy { $0 is NSNull })
        XCTAssertFalse(ema[ema.count - 20] is NSNull)
        XCTAssertTrue(atr.suffix(13).allSatisfy { $0 is NSNull })
        XCTAssertFalse(atr[atr.count - 14] is NSNull)

        let geometry = try dictionaries(expected, "geometry")
        XCTAssertEqual(try string(geometry[0], "bar_type"), "flat")
        XCTAssertTrue(geometry[0]["body_ratio"] is NSNull)
        XCTAssertTrue(geometry[0]["upper_wick_ratio"] is NSNull)
        XCTAssertTrue(geometry[0]["lower_wick_ratio"] is NSNull)
        XCTAssertTrue(geometry[0]["close_position"] is NSNull)
        XCTAssertEqual(try string(geometry[1], "bar_type"), "inside")
        XCTAssertEqual(try number(geometry[1], "body_ratio"), 0.889, accuracy: 1e-12)
        XCTAssertEqual(geometry[1]["ioi_pattern"] as? Bool, true)
        XCTAssertEqual(try string(geometry[5], "inside_sequence"), "ii")

        let threshold = try namedCase("net_two_bull", in: samples)
        let thresholdExpected = try dictionary(threshold, "expected")
        XCTAssertEqual(try string(thresholdExpected, "program_direction"), "bullish")
        let thresholdNodes = try dictionaries(thresholdExpected, "gate_nodes")
        let directionNode = try node("2.3", in: thresholdNodes)
        XCTAssertTrue(try string(directionNode, "reason").contains("多头2票/空头0票"))

        let bullBelowThreshold = try namedCase("net_one_bull_neutral", in: samples)
        let bullBelowExpected = try dictionary(bullBelowThreshold, "expected")
        XCTAssertEqual(try string(bullBelowExpected, "program_direction"), "neutral")
        XCTAssertTrue(
            try string(
                try node("2.3", in: dictionaries(bullBelowExpected, "gate_nodes")),
                "reason"
            ).contains("多头1票/空头0票")
        )

        let bearBelowThreshold = try namedCase("net_one_bear_neutral", in: samples)
        let bearBelowExpected = try dictionary(bearBelowThreshold, "expected")
        XCTAssertEqual(try string(bearBelowExpected, "program_direction"), "neutral")
        XCTAssertTrue(
            try string(
                try node("2.3", in: dictionaries(bearBelowExpected, "gate_nodes")),
                "reason"
            ).contains("多头0票/空头1票")
        )

        let neutral = try namedCase("neutral_flat", in: samples)
        XCTAssertEqual(
            try string(try dictionary(neutral, "expected"), "program_direction"),
            "neutral"
        )
    }

    // MARK: - Swift result serialization

    private func indicatorsJSON(_ indicators: IndicatorBundle) -> [String: Any] {
        [
            "ema20": indicators.ema20.map(finiteJSON),
            "atr14": indicators.atr14.map(finiteJSON),
        ]
    }

    private func geometryJSON(_ feature: KlineGeometryFeature) -> [String: Any] {
        [
            "seq": feature.seq,
            "bar_type": feature.barType,
            "body_ratio": optionalJSON(feature.bodyRatio),
            "upper_wick_ratio": optionalJSON(feature.upperWickRatio),
            "lower_wick_ratio": optionalJSON(feature.lowerWickRatio),
            "close_position": optionalJSON(feature.closePosition),
            "range_atr_ratio": optionalJSON(feature.rangeAtrRatio),
            "ema_relation": feature.emaRelation,
            "overlap_prev_ratio": optionalJSON(feature.overlapPrevRatio),
            "inside_sequence": feature.insideSequence,
            "ioi_pattern": feature.ioiPattern,
            "micro_double": feature.microDouble,
            "gap_bar": feature.gapBar,
            "ema_gap_count": feature.emaGapCount,
            "breakout_prev": feature.breakoutPrev,
            "follow_through_12": feature.followThrough12,
        ]
    }

    private func marketJSON(_ features: SimpleMarketFeatures) -> [String: Any] {
        let count = features.hlCount
        return [
            "lookback_bars": features.lookbackBars,
            "range_high": optionalJSON(features.rangeHigh),
            "range_low": optionalJSON(features.rangeLow),
            "range_width_atr": optionalJSON(features.rangeWidthAtr),
            "price_position": optionalJSON(features.pricePosition),
            "zone": features.zone,
            "dist_to_high_atr": optionalJSON(features.distToHighAtr),
            "dist_to_low_atr": optionalJSON(features.distToLowAtr),
            "overlap_mean_10": optionalJSON(features.overlapMean10),
            "doji_inside_ratio_10": optionalJSON(features.dojiInsideRatio10),
            "barbwire_score": features.barbwireScore,
            "barbwire_candidate": features.barbwireCandidate,
            "swing_structure": features.swingStructure,
            "swings": features.swings.map {
                ["seq": $0.seq, "kind": $0.kind, "price": $0.price] as [String: Any]
            },
            "pullback_depth_atr": optionalJSON(features.pullbackDepthAtr),
            "pullback_bars": optionalJSON(features.pullbackBars),
            "breakout_events": features.breakoutEvents.map {
                [
                    "level_price": $0.levelPrice,
                    "level_kind": $0.levelKind,
                    "event": $0.event,
                    "trigger_seq": $0.triggerSeq,
                    "bar_range": $0.barRange,
                    "note": $0.note,
                ] as [String: Any]
            },
            "hl_count": [
                "bull_count": count.bullCount,
                "bear_count": count.bearCount,
                "last_bull_trigger_seq": optionalJSON(count.lastBullTriggerSeq),
                "last_bear_trigger_seq": optionalJSON(count.lastBearTriggerSeq),
                "bull_candidate": count.bullCandidate,
                "bear_candidate": count.bearCandidate,
                "bar_range": count.barRange,
            ] as [String: Any],
            "supports": features.supports,
            "resistances": features.resistances,
            "invalidation_long": optionalJSON(features.invalidationLong),
            "invalidation_short": optionalJSON(features.invalidationShort),
            "measured_moves": features.measuredMoves.map {
                [
                    "kind": $0.kind,
                    "reference": $0.reference,
                    "height": $0.height,
                    "target_price": $0.targetPrice,
                    "bar_range": $0.barRange,
                ] as [String: Any]
            },
        ]
    }

    private func finiteJSON(_ value: Double) -> Any {
        value.isFinite ? value : NSNull()
    }

    private func optionalJSON<T>(_ value: T?) -> Any {
        value ?? NSNull()
    }

    // MARK: - Golden fixture decoding

    private func loadGoldenCases() throws -> [[String: Any]] {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: "finance-agent-golden", withExtension: "json")
        )
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let root = try XCTUnwrap(object as? [String: Any])
        return try dictionaries(root, "cases")
    }

    private func makeBar(_ object: [String: Any]) throws -> KlineBar {
        KlineBar(
            seq: try integer(object, "seq"),
            tsOpen: try number(object, "ts_open"),
            open: try number(object, "open"),
            high: try number(object, "high"),
            low: try number(object, "low"),
            close: try number(object, "close"),
            volume: try number(object, "volume")
        )
    }

    private func namedCase(_ name: String, in samples: [[String: Any]]) throws -> [String: Any] {
        try XCTUnwrap(samples.first { ($0["name"] as? String) == name })
    }

    private func node(_ id: String, in nodes: [[String: Any]]) throws -> [String: Any] {
        try XCTUnwrap(nodes.first { ($0["node_id"] as? String) == id })
    }

    private func dictionary(_ object: [String: Any], _ key: String) throws -> [String: Any] {
        try XCTUnwrap(object[key] as? [String: Any], "missing dictionary \(key)")
    }

    private func dictionaries(_ object: [String: Any], _ key: String) throws -> [[String: Any]] {
        try XCTUnwrap(object[key] as? [[String: Any]], "missing dictionaries \(key)")
    }

    private func array(_ object: [String: Any], _ key: String) throws -> [Any] {
        try XCTUnwrap(object[key] as? [Any], "missing array \(key)")
    }

    private func string(_ object: [String: Any], _ key: String) throws -> String {
        try XCTUnwrap(object[key] as? String, "missing string \(key)")
    }

    private func number(_ object: [String: Any], _ key: String) throws -> Double {
        try XCTUnwrap(object[key] as? NSNumber, "missing number \(key)").doubleValue
    }

    private func integer(_ object: [String: Any], _ key: String) throws -> Int {
        try XCTUnwrap(object[key] as? NSNumber, "missing integer \(key)").intValue
    }

    // MARK: - Recursive comparison

    private func assertJSONEqual(
        _ actual: Any,
        _ expected: Any,
        path: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if expected is NSNull {
            XCTAssertTrue(actual is NSNull, "\(path): expected null, got \(actual)", file: file, line: line)
            return
        }
        if let expectedDictionary = expected as? [String: Any] {
            guard let actualDictionary = actual as? [String: Any] else {
                XCTFail("\(path): expected object, got \(actual)", file: file, line: line)
                return
            }
            XCTAssertEqual(
                Set(actualDictionary.keys), Set(expectedDictionary.keys),
                "\(path): object keys differ", file: file, line: line
            )
            for key in expectedDictionary.keys.sorted() {
                guard let actualValue = actualDictionary[key] else { continue }
                assertJSONEqual(
                    actualValue, expectedDictionary[key] as Any,
                    path: "\(path).\(key)", file: file, line: line
                )
            }
            return
        }
        if let expectedArray = expected as? [Any] {
            guard let actualArray = actual as? [Any] else {
                XCTFail("\(path): expected array, got \(actual)", file: file, line: line)
                return
            }
            XCTAssertEqual(actualArray.count, expectedArray.count, "\(path): array count", file: file, line: line)
            for index in 0..<min(actualArray.count, expectedArray.count) {
                assertJSONEqual(
                    actualArray[index], expectedArray[index],
                    path: "\(path)[\(index)]", file: file, line: line
                )
            }
            return
        }
        if let expectedNumber = expected as? NSNumber,
           let actualNumber = actual as? NSNumber {
            let expectedIsBool = CFGetTypeID(expectedNumber) == CFBooleanGetTypeID()
            let actualIsBool = CFGetTypeID(actualNumber) == CFBooleanGetTypeID()
            XCTAssertEqual(actualIsBool, expectedIsBool, "\(path): number/bool type", file: file, line: line)
            if expectedIsBool {
                XCTAssertEqual(actualNumber.boolValue, expectedNumber.boolValue, path, file: file, line: line)
            } else {
                let tolerance = max(1.0, abs(expectedNumber.doubleValue)) * 1e-10
                XCTAssertEqual(
                    actualNumber.doubleValue, expectedNumber.doubleValue,
                    accuracy: tolerance, path, file: file, line: line
                )
            }
            return
        }
        if let expectedString = expected as? String,
           let actualString = actual as? String {
            XCTAssertEqual(actualString, expectedString, path, file: file, line: line)
            return
        }
        XCTFail("\(path): unsupported mismatch expected=\(expected) actual=\(actual)", file: file, line: line)
    }
}
