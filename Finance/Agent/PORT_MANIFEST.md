# Finance Agent port manifest

Authoritative Swift source: `/Users/nineofour/MyProject/FinanceAgent/FA_desktop` at
commit `b4ef0407fc511e8ba2167818940a4b9a533a6170`.

## Ported Core

- `AI/`: 21 files. This is the full 24-file upstream directory minus the three
  explicitly out-of-scope modules listed below.
- `Data/`: `BarCloseWait.swift`, `DataQualityGate.swift`, `Indicators.swift`,
  `MarketSeriesIdentity.swift`, and `TradingCalendar.swift`.
- `Models/`: `Kline.swift`.
- `Records/`: `AnalysisRunAndTrace.swift`, `AnalysisTraceWriter.swift`, and
  `PendingWriter.swift`.
- `Util/`: `JSONValue.swift` and `TimeFormat.swift`.
- `Resources/`: all 29 `prompts` files and all 22 `prompts_internal` text resources (plus 1 `.gitkeep` that is not a prompt resource),
  copied byte-for-byte and attached to the app as folder references.

The excluded upstream AI modules are `PlanReplayEngine.swift`,
`ForecastEvaluation.swift`, and `ModelComparison.swift`. Market adapters,
replay/accounting, forecast evaluation, model comparison, tracking sessions,
and macOS views were not ported.

## Mechanical Core renames

These are the complete Core differences from the mapped upstream sources:

| Upstream | iOS port | Reason |
| --- | --- | --- |
| `AppSettings` | `AgentCoreSettings` | Avoid the app's existing global settings type. |
| `AppPaths` | `AgentCorePaths` | Use the isolated iOS cache-path adapter. |
| `Indicators` and `Indicators.swift` | `AgentIndicators` and `AgentIndicators.swift` | Avoid the app's existing indicator type and Xcode basename collision. |
| `DataSourceError` | `AgentDataSourceError` | Avoid the app's existing data-source error type. |

Run `Scripts/verify_finance_agent_core_port.sh` to reverse those four renames
in a temporary directory and byte-compare all 32 Core Swift files and both
resource directories with the pinned upstream checkout.

## Bridge-only dependencies

The Bridge contains only platform/compile adapters required by the unchanged
Core: the minimal runtime settings shape (without persistence or keychain read),
cache-directory paths, main-bundle resource lookup, provider trust tier,
redaction helper, Strategy Version identity, follow-up snapshot identity, the
single forecast vocabulary constant used by normalization, and the upstream
price formatter. These are physically outside Core and are not included in the
Core byte-parity claim.

No `Finance/DataSources/` or `Finance/Services/` file is changed by this port.

## Python golden reference

`Scripts/generate_finance_agent_golden.py` executes the authoritative
`/Users/nineofour/FA_Skill/.claude/skills/kline-two-stage-analysis/scripts/features.py`
whose SHA-256 is
`f1dd1b7986f81fa6dbc30bf2fbd17eb7631890fa6f4cc038a738ebf2d487e2b5`.
The committed fixture is generated from that Python, never from Swift.

The reference currently chooses the newest pullback pivot (`[0]`, `<=`), while
FA_desktop `MarketFeatures.pullbackMetrics` chooses the oldest pivot (`[-1]`,
`>=`). Per the reference documentation's Swift-compatibility instruction, the
generator applies only that narrow compatibility patch in memory when producing
the pullback expectation. The ported Swift Core remains byte-identical after
reversing the mechanical renames above.
