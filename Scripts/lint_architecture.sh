#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

python3 - <<'PY'
import glob
import hashlib
import json
import os
import plistlib
import re
import subprocess
import sys

failures = []

def fail(msg: str) -> None:
    failures.append(msg)

def swift_files(*dirs: str, exclude=()):
    out = []
    ex = set(exclude)
    for d in dirs:
        for f in sorted(glob.glob(f"{d}/**/*.swift", recursive=True)):
            if os.path.basename(f) not in ex and f not in ex:
                out.append(f)
    return out

def strip_debug_blocks(source: str) -> str:
    lines = source.splitlines()
    out = []
    depth = 0
    debug_depths = set()
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("#if "):
            depth += 1
            if "DEBUG" in stripped:
                debug_depths.add(depth)
            continue
        if stripped.startswith("#elseif ") or stripped.startswith("#else"):
            if depth in debug_depths:
                debug_depths.discard(depth)
            continue
        if stripped.startswith("#endif"):
            debug_depths.discard(depth)
            depth = max(0, depth - 1)
            continue
        if not debug_depths:
            out.append(line)
    return "\n".join(out)

# L1: Repository & Layer Isolation
presentation_dirs = ["Finance/App", "Finance/Views", "Finance/Components", "Finance/Agent/Views"]
forbidden_in_views = [
    "HTTPClient.get",
    "URLSession.shared",
    "EastmoneyProvider(",
    "TencentProvider(",
    "YahooFinanceProvider(",
    "ResilientMarketDataProvider(",
    "CachedDataProvider(",
    "MarketSnapshotRouter(",
    "push2delay.eastmoney.com",
    "push2.eastmoney.com",
    "push2his.eastmoney.com",
    "push2ex.eastmoney.com",
    "datacenter-web.eastmoney.com",
    "qt.gtimg.cn",
    "ifzqgtimg",
    "query1.finance.yahoo.com",
    "query2.finance.yahoo.com",
    "hq.sinajs.cn",
]
for f in swift_files(*presentation_dirs):
    txt = open(f, encoding="utf-8").read()
    for tok in forbidden_in_views:
        if tok in txt:
            fail(f"[L1] {f} violates Repository boundary with '{tok}'")
    if re.search(r"https?://", txt):
        fail(f"[L1] {f} embeds an HTTP(S) URL literal in presentation code")

for adapter_glob, siblings in [
    ("Finance/DataSources/Eastmoney*.swift", ["TencentProvider(", "YahooFinanceProvider("]),
    ("Finance/DataSources/Tencent*.swift", ["EastmoneyProvider(", "YahooFinanceProvider("]),
    ("Finance/DataSources/Yahoo*.swift", ["EastmoneyProvider(", "TencentProvider("]),
]:
    for adapter in sorted(glob.glob(adapter_glob)):
        txt = open(adapter, encoding="utf-8").read()
        for sib in siblings:
            if sib in txt:
                fail(f"[L1] {adapter} constructs sibling provider '{sib}'")

for f in swift_files("Finance/Models", "Finance/DataSources", "Finance/Services"):
    txt = open(f, encoding="utf-8").read()
    if re.search(r"\bAgent[A-Z][A-Za-z0-9_]*", txt):
        fail(f"[L1] {f} couples core data/services layer to Finance/Agent")

for f in swift_files("Finance/Agent"):
    txt = open(f, encoding="utf-8").read()
    if re.search(r"\b(PaperTradingAccount|PaperTradingView|PaperOrder|PaperPosition|PaperFill)\b", txt):
        fail(f"[L1] {f} couples Finance/Agent reference plans to PaperTrading")

agent_view_forbidden = [
    "LLMClient(",
    "LLMClient()",
    "/chat/completions",
    "api.openai.com",
    "api.anthropic.com",
    "api.deepseek.com",
]
for f in swift_files("Finance/Agent/Views"):
    txt = open(f, encoding="utf-8").read()
    for tok in agent_view_forbidden:
        if tok in txt:
            fail(f"[L1] {f} constructs transport/vendor endpoint '{tok}'")

bridge_forbidden = [
    "import SwiftUI",
    "import UIKit",
    "LocalizedStringKey",
    "String(localized:",
    "DesignTokens.",
    "accessibilityLabel",
]
for f in swift_files("Finance/Agent/Bridge"):
    txt = open(f, encoding="utf-8").read()
    for tok in bridge_forbidden:
        if tok in txt:
            fail(f"[L1] {f} leaks presentation/localization token '{tok}' into Bridge")
    if os.path.basename(f) not in ("AgentSnapshotLoader.swift", "RepositoryKlineQualityPipeline.swift") and "MarketDataProvider" in txt:
        fail(f"[L1] {f} accesses MarketDataProvider directly; only AgentSnapshotLoader/RepositoryKlineQualityPipeline may access Repository")

# L2: Frozen Upstream Finance/Agent/Core & Prompt Resources SHA-256 Lock
manifest_path = "Scripts/core_freeze.sha256"
if not os.path.isfile(manifest_path):
    fail("[L2] Scripts/core_freeze.sha256 is missing")
else:
    expected_entries = {}
    for line in open(manifest_path, encoding="utf-8").read().splitlines():
        if not line.strip():
            continue
        digest, rel = line.split("  ", 1)
        expected_entries[rel] = digest
    actual_files = (
        sorted(glob.glob("Finance/Agent/Core/**/*.swift", recursive=True))
        + sorted(glob.glob("Finance/Agent/Resources/prompts/*.txt"))
        + sorted(glob.glob("Finance/Agent/Resources/prompts_internal/*.txt"))
    )
    if set(actual_files) != set(expected_entries.keys()):
        added = sorted(set(actual_files) - set(expected_entries.keys()))
        removed = sorted(set(expected_entries.keys()) - set(actual_files))
        fail(f"[L2] Frozen Core/prompt file set changed (added={added}, removed={removed})")
    for rel, exp_hash in expected_entries.items():
        if os.path.isfile(rel):
            act_hash = hashlib.sha256(open(rel, "rb").read()).hexdigest()
            if act_hash != exp_hash:
                fail(f"[L2] Frozen upstream file modified: {rel}")

# L3: DesignTokens, UpDownColor, Dynamic Type, Shell, Retired Routes, Accessibility IDs
color_patterns = [
    re.compile(r"\bColor\.(red|green)\b"),
    re.compile(r"\.(?:foregroundStyle|foregroundColor|tint|fill|stroke)\(\s*\.(red|green)\s*\)"),
    re.compile(r"\bU?IColor\s*\(\s*red\s*:|\bColor\s*\(\s*red\s*:"),
    re.compile(r"#[0-9A-Fa-f]{3,8}\b"),
]
for f in swift_files(*presentation_dirs, exclude=("DesignSystem.swift",)):
    txt = open(f, encoding="utf-8").read()
    for pat in color_patterns:
        m = pat.search(txt)
        if m:
            fail(f"[L3] {f} bypasses DesignTokens/UpDownColor with '{m.group(0)}'")

for f in swift_files("Finance/Views", "Finance/Components", exclude=("DesignSystem.swift",)):
    txt = open(f, encoding="utf-8").read()
    if "DesignTokens.gainLossColor" in txt:
        fail(f"[L3] {f} calls DesignTokens.gainLossColor directly instead of UpDownColor")
    if ".dynamicTypeSize(" in txt:
        fail(f"[L3] {f} overrides root .dynamicTypeSize(.medium); only AgentConversationView may unlock Dynamic Type")

app_src = open("Finance/App/FinanceApp.swift", encoding="utf-8").read()
if ".dynamicTypeSize(.medium)" not in app_src:
    fail("[L3] FinanceApp.swift must lock root .dynamicTypeSize(.medium)")
if "AppLayout.maximumColumnWidth" not in app_src or "NavigationSplitView" in app_src:
    fail("[L3] FinanceApp.swift must enforce bounded single-column NavigationStack shell")

agent_conv = open("Finance/Agent/Views/AgentConversationView.swift", encoding="utf-8").read()
if ".dynamicTypeSize(" not in agent_conv:
    fail("[L3] AgentConversationView.swift must explicitly unlock Dynamic Type range")

for f in swift_files("Finance/App", "Finance/Views"):
    txt = open(f, encoding="utf-8").read()
    if re.search(r"\bNavigationView\b|\bnavigationViewStyle\b", txt):
        fail(f"[L3] {f} uses legacy NavigationView instead of NavigationStack")

retired_fragments = [
    "AHComparisonView",
    "ahComparison(",
    "HSGTSummaryView",
    ".hsgtSummary(",
    "market-stats.hsgt",
    "F10FinancialView",
    "F10ShareholdersView",
    "F10DividendsView",
    "detail.chart.adjustment",
    "detail.chart.main-indicator",
    "detail.chart.sub-indicator",
]
for f in swift_files(*presentation_dirs, "FinanceUITests"):
    txt = open(f, encoding="utf-8").read()
    for frag in retired_fragments:
        if frag in txt:
            fail(f"[L3] Retired presentation route '{frag}' referenced in {f}")

all_view_text = "\n".join(open(f, encoding="utf-8").read() for f in swift_files(*presentation_dirs))
for ns in ["tab.", "home.launcher.", "watchlist.row.", "pool.row.", "ipo.row.", "load.state.", "agent.confirm.", "agent.followup.", "agent.basis.disclosure"]:
    if ns not in all_view_text:
        fail(f"[L3] Required accessibility identifier namespace '{ns}' missing from presentation layer")

# L4: Production DEBUG Gates & Fixture/Scheme Isolation
debug_keys = [
    "UITEST_MARKET_FIXTURES",
    "UITEST_DETAIL",
    "UITEST_PAGE",
    "UITEST_CHART",
    "UITEST_AGENT_FIXTURES",
    "UITestMarketProvider",
]
for f in swift_files("Finance"):
    outside = strip_debug_blocks(open(f, encoding="utf-8").read())
    for key in debug_keys:
        if key in outside:
            fail(f"[L4] {f} references '{key}' outside #if DEBUG")

prod_fixtures = glob.glob("Finance/**/*.json", recursive=True) + glob.glob("Finance/**/*-quote.txt", recursive=True)
if prod_fixtures:
    fail(f"[L4] Production Finance/ tree contains test fixtures: {prod_fixtures}")

live_scheme = open("Finance.xcodeproj/xcshareddata/xcschemes/FinanceLiveTests.xcscheme", encoding="utf-8").read()
default_scheme = open("Finance.xcodeproj/xcshareddata/xcschemes/Finance.xcscheme", encoding="utf-8").read()
if "RUN_LIVE_PROVIDER_TESTS" not in live_scheme or "RUN_LIVE_PROVIDER_TESTS" in default_scheme:
    fail("[L4] Live public-network scheme separation broken between Finance and FinanceLiveTests")

# L5: Privacy, Transport, Redacted Logger, SDK Ban, & Fixture Redaction
sdk_ban = re.compile(r"\b(Firebase|Sentry|Crashlytics|AppCenter|GoogleAnalytics|CocoaPods)\b|\bimport\s+(?:akshare|yfinance|TradingView)\b")
for f in swift_files("Finance") + ["Finance.xcodeproj/project.pbxproj"]:
    txt = open(f, encoding="utf-8").read()
    if f.endswith(".pbxproj"):
        if "XCRemoteSwiftPackageReference" in txt:
            fail("[L5] External SwiftPM dependency detected in project.pbxproj")
        continue
    # Ignore comment mentions of akshare/yfinance
    code_only = "\n".join(line.split("//", 1)[0] for line in txt.splitlines())
    m = sdk_ban.search(code_only)
    if m:
        fail(f"[L5] {f} references banned third-party SDK '{m.group(0)}'")

plist = plistlib.load(open("Finance/Resources/Info.plist", "rb"))
if "NSAppTransportSecurity" in plist:
    fail("[L5] Info.plist must not define NSAppTransportSecurity exceptions")

for f in swift_files("Finance"):
    if f.startswith("Finance/Agent/Core/") or f == "Finance/Services/PrivacyDiagnostics.swift":
        continue
    code_only = "\n".join(line.split("//", 1)[0] for line in open(f, encoding="utf-8").read().splitlines())
    if re.search(r"\bprint\s*\(|\bLogger\s*\(", code_only):
        fail(f"[L5] {f} bypasses AppPrivacyLogger with raw print() or Logger()")

sensitive_re = re.compile(
    r"(?i)(https?://[^\s\"']+|authorization\s*:\s*bearer\s+(?!<redacted>)\S+|cookie\s*:\s*(?!<redacted>)\S+|api[_-]?key\s*=\s*(?!<redacted>)\S+|qt\.gtimg\.cn|push2(?:delay)?\.eastmoney\.com|query[12]\.finance\.yahoo\.com|hq\.sinajs\.cn)"
)
for fix in sorted(glob.glob("FinanceTests/Fixtures/*")):
    txt = open(fix, encoding="utf-8").read()
    m = sensitive_re.search(txt)
    if m:
        fail(f"[L5] Fixture {fix} contains unredacted endpoint/credential '{m.group(0)}'")

for doc in ["docs/CAPABILITY_MATRIX.md", "docs/DATA_SOURCES.md", "docs/PRIVACY.md"]:
    if os.path.isfile(doc):
        txt = open(doc, encoding="utf-8").read()
        m = sensitive_re.search(txt)
        if m:
            fail(f"[L5] Doc {doc} contains sensitive URL/credential '{m.group(0)}'")

# L6: Complete Bilingual Localization Gate
catalog = json.load(open("Finance/Resources/Localizable.xcstrings", encoding="utf-8"))
if catalog.get("sourceLanguage") != "zh-Hans":
    fail("[L6] Localizable.xcstrings sourceLanguage must be zh-Hans")
strings = catalog.get("strings", {})
missing_en = [
    k for k, v in strings.items()
    if k.strip()
    and v.get("shouldTranslate", True) is not False
    and not ((v.get("localizations", {}).get("en", {}).get("stringUnit", {}).get("value") or "").strip())
]
if missing_en:
    fail(f"[L6] Localizable.xcstrings has {len(missing_en)} entries without English translation (sample: {missing_en[:5]})")

ui_lit_re = re.compile(r'\b(?:Text|Button|Label|Section)\(\s*"([^"\\]*[\u4e00-\u9fff][^"\\]*)"')
untracked_ui = []
for f in swift_files(*presentation_dirs):
    txt = open(f, encoding="utf-8").read()
    for m in ui_lit_re.finditer(txt):
        s = m.group(1)
        if s not in strings:
            untracked_ui.append(f"{f}:{s}")
if untracked_ui:
    fail(f"[L6] Untranslated Chinese SwiftUI literals missing from Localizable.xcstrings: {untracked_ui[:10]}")

# L7: Router Timeout Budgets
router_txt = open("Finance/DataSources/MarketSnapshotRouter.swift", encoding="utf-8").read()
resilient_txt = open("Finance/DataSources/ResilientMarketDataProvider.swift", encoding="utf-8").read()
if "attemptTimeout: TimeInterval = 2" not in router_txt or "totalTimeout: TimeInterval = 6" not in router_txt:
    fail("[L7] MarketSnapshotRouter.swift missing 2s attempt / 6s total snapshot budget")
if "AsyncDeadline.run" not in resilient_txt or "seconds: 2" not in resilient_txt:
    fail("[L7] ResilientMarketDataProvider.swift missing 2s AsyncDeadline budget")

# L8: Behavioral Unit Tests Must Not String-Grep Production Swift Source Files or Rely on Unhosted Bundle.main Localization
allowed_structural_test_files = {
    "FinalAcceptanceTests.swift",
    "FinanceAgentBasisCaliberTests.swift",
    "FinanceAgentBasisDisclosureTests.swift",
    "FinanceAgentSettingsAndCredentialsTests.swift",
}
for f in swift_files("FinanceTests"):
    txt = open(f, encoding="utf-8").read()
    code_only = "\n".join(line.split("//", 1)[0] for line in txt.splitlines())
    if re.search(r'(?<!")\bString\(\s*localized\s*:(?![^)]*\bbundle\s*:)', code_only):
        fail(f"[L8] {f} calls String(localized:) without explicit bundle: (breaks unhosted xcrun xctest on non-zh-Hans runners)")
    if os.path.basename(f) in allowed_structural_test_files:
        continue
    if re.search(r'Finance/[A-Za-z0-9_./-]+\.swift"', txt):
        fail(f"[L8] Behavioral test suite {f} reads production .swift source text instead of testing behavior")

for f in swift_files("Finance", "FinanceTests", "FinanceUITests"):
    code_only = "\n".join(line.split("//", 1)[0] for line in open(f, encoding="utf-8").read().splitlines())
    if "@unchecked Sendable" in code_only:
        fail(f"[L9] {f} uses '@unchecked Sendable' (zero exemptions repository-wide)")

for f in swift_files("FinanceUITests"):
    txt = open(f, encoding="utf-8").read()
    for m in re.finditer(r"(?m)^(?:final\s+)?class\s+(\w+)\s*:", txt):
        prefix = txt[:m.start()].rstrip().splitlines()
        if not prefix or prefix[-1].strip() != "@MainActor":
            fail(f"[L8] {f} UI test class '{m.group(1)}' must be @MainActor for XCUIAutomation strict concurrency")
    for m in re.finditer(r"(?m)^func\s+(\w+)\s*\(", txt):
        prefix = txt[:m.start()].rstrip().splitlines()
        if not prefix or prefix[-1].strip() != "@MainActor":
            fail(f"[L8] {f} top-level UI test helper '{m.group(1)}' must be @MainActor for XCUIAutomation strict concurrency")

# L9: Project Identity, Universal Device Family, Signing Matrix & iPad Orientations
ipad_orientations = set(plist.get("UISupportedInterfaceOrientations~ipad", []))
for required_orientation in ("UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"):
    if required_orientation not in ipad_orientations:
        fail(f"[L9] Info.plist missing iPad landscape orientation '{required_orientation}'")

pbx_json = subprocess.check_output(
    ["/usr/bin/plutil", "-convert", "json", "-o", "-", "Finance.xcodeproj/project.pbxproj"]
)
pbx = json.loads(pbx_json)
pbx_objects = pbx.get("objects", {})
pbx_root = pbx_objects.get(pbx.get("rootObject", ""), {})

if pbx_root.get("packageReferences"):
    fail("[L9] project.pbxproj must not declare SwiftPM packageReferences")

for obj_id, obj in pbx_objects.items():
    if obj.get("isa") == "XCBuildConfiguration":
        bs = obj.get("buildSettings", {})
        if str(bs.get("DEVELOPMENT_TEAM", "")).strip():
            fail(f"[L9] XCBuildConfiguration {obj.get('name', obj_id)} commits non-empty DEVELOPMENT_TEAM")
        if str(bs.get("CODE_SIGN_ENTITLEMENTS", "")).strip():
            fail(f"[L9] XCBuildConfiguration {obj.get('name', obj_id)} commits non-empty CODE_SIGN_ENTITLEMENTS")

def configs_by_name(config_list_id: str) -> dict[str, dict]:
    cfg_list = pbx_objects.get(config_list_id, {})
    out = {}
    for cid in cfg_list.get("buildConfigurations", []):
        cfg = pbx_objects.get(cid, {})
        name = cfg.get("name")
        if name:
            out[name] = cfg.get("buildSettings", {})
    return out

project_cfgs = configs_by_name(pbx_root.get("buildConfigurationList", ""))
targets_by_name = {}
for tid in pbx_root.get("targets", []):
    t = pbx_objects.get(tid, {})
    tname = t.get("name")
    if tname:
        targets_by_name[tname] = t
        if t.get("packageProductDependencies"):
            fail(f"[L9] Target {tname} must not declare SwiftPM packageProductDependencies")

for required_target in ("Finance", "FinanceTests", "FinanceUITests"):
    if required_target not in targets_by_name:
        fail(f"[L9] Missing Xcode native target '{required_target}'")

def effective_setting(target_name: str, config_name: str, key: str) -> str:
    merged = dict(project_cfgs.get(config_name, {}))
    t = targets_by_name.get(target_name, {})
    t_cfgs = configs_by_name(t.get("buildConfigurationList", ""))
    merged.update(t_cfgs.get(config_name, {}))
    return str(merged.get(key, "")).strip()

expected_matrix = [
    ("Finance", "Debug", "IPHONEOS_DEPLOYMENT_TARGET", "17.0"),
    ("Finance", "Release", "IPHONEOS_DEPLOYMENT_TARGET", "17.0"),
    ("Finance", "Debug", "SWIFT_VERSION", "5.0"),
    ("Finance", "Release", "SWIFT_VERSION", "5.0"),
    ("Finance", "Debug", "TARGETED_DEVICE_FAMILY", "1,2"),
    ("Finance", "Release", "TARGETED_DEVICE_FAMILY", "1,2"),
    ("Finance", "Debug", "PRODUCT_BUNDLE_IDENTIFIER", "com.nineofour.finance"),
    ("Finance", "Release", "PRODUCT_BUNDLE_IDENTIFIER", "com.nineofour.finance"),
    ("Finance", "Debug", "INFOPLIST_KEY_CFBundleDisplayName", "Nine finance"),
    ("Finance", "Release", "INFOPLIST_KEY_CFBundleDisplayName", "Nine finance"),
    ("Finance", "Debug", "CODE_SIGNING_ALLOWED", "YES"),
    ("Finance", "Debug", "CODE_SIGN_IDENTITY", "-"),
    ("Finance", "Release", "CODE_SIGNING_ALLOWED", "NO"),
    ("FinanceTests", "Debug", "SWIFT_VERSION", "5.0"),
    ("FinanceTests", "Debug", "CODE_SIGNING_ALLOWED", "YES"),
    ("FinanceTests", "Debug", "CODE_SIGN_IDENTITY", "-"),
    ("FinanceTests", "Release", "CODE_SIGNING_ALLOWED", "NO"),
    ("FinanceUITests", "Debug", "SWIFT_VERSION", "5.0"),
    ("FinanceUITests", "Debug", "CODE_SIGNING_ALLOWED", "NO"),
    ("FinanceUITests", "Release", "CODE_SIGNING_ALLOWED", "NO"),
]
for tname in ("Finance", "FinanceTests", "FinanceUITests"):
    for cname in ("Debug", "Release"):
        expected_matrix.append((tname, cname, "SWIFT_STRICT_CONCURRENCY", "complete"))
        expected_matrix.append((tname, cname, "SWIFT_UPCOMING_FEATURE_INFER_SENDABLE_FROM_CAPTURES", "YES"))
        expected_matrix.append((tname, cname, "SWIFT_TREAT_WARNINGS_AS_ERRORS", "YES"))
        expected_matrix.append((tname, cname, "GCC_TREAT_WARNINGS_AS_ERRORS", "YES"))
for tname, cname, key, expected in expected_matrix:
    if tname not in targets_by_name:
        continue
    actual = effective_setting(tname, cname, key)
    if actual != expected:
        fail(f"[L9] {tname} [{cname}] {key} expected '{expected}', got '{actual}'")

if failures:
    for item in failures:
        print(f"FAIL: {item}", file=sys.stderr)
    sys.exit(1)

print("PASS: all 9 architecture, core-freeze, token, debug-gate, privacy, localization, budget, test, and project-identity checks")
PY
