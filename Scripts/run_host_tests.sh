#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

build_dir="$(mktemp -d "${TMPDIR:-/tmp}/finance_host_tests.XXXXXX")"
trap 'rm -rf "$build_dir"' EXIT

cat > "$build_dir/DesignTokensHostShim.swift" <<'SWIFT'
import SwiftUI

enum DesignTokens {
    static let flat = Color.gray
    static func gainLossColor(for role: GainLossColorRole) -> Color {
        switch role {
        case .red: return .red
        case .green: return .green
        case .neutral: return flat
        }
    }
}
SWIFT

sdk_platform="$(xcrun --sdk macosx --show-sdk-platform-path)"
sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
frameworks_dir="$sdk_platform/Developer/Library/Frameworks"
usr_lib_dir="$sdk_platform/Developer/usr/lib"

# Step 1: Compile pure headless Finance module (Models + DataSources + Services + Agent/Core + Agent/Bridge).
# Any upward dependency on Views/Components/App/UIKit is a hard compile error here.
domain_sources=(
    "$build_dir/DesignTokensHostShim.swift"
    Finance/Models/*.swift
    Finance/DataSources/*.swift
    Finance/Services/*.swift
)
while IFS= read -r f; do
    domain_sources+=("$f")
done < <(find Finance/Agent/Core Finance/Agent/Bridge -type f -name '*.swift' | LC_ALL=C sort)

xcrun swiftc \
    -sdk "$sdk_path" \
    -target arm64-apple-macosx14.0 \
    -DDEBUG \
    -enable-testing \
    -parse-as-library \
    -module-name Finance \
    -emit-module -emit-module-path "$build_dir/Finance.swiftmodule" \
    -emit-library -o "$build_dir/libFinance.dylib" \
    -Xlinker -install_name -Xlinker "@loader_path/libFinance.dylib" \
    "${domain_sources[@]}"

# Step 2: Build macOS XCTest bundle linking against headless Finance module.
bundle_dir="$build_dir/FinanceHostTests.xctest"
mkdir -p "$bundle_dir/Contents/MacOS" "$bundle_dir/Contents/Resources"
cp "$build_dir/libFinance.dylib" "$bundle_dir/Contents/MacOS/libFinance.dylib"
cp -R Finance/Agent/Resources/prompts "$bundle_dir/Contents/Resources/prompts"
cp -R Finance/Agent/Resources/prompts_internal "$bundle_dir/Contents/Resources/prompts_internal"
cp FinanceTests/Fixtures/* "$bundle_dir/Contents/Resources/"

cat > "$bundle_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>FinanceHostTests</string>
    <key>CFBundleIdentifier</key>
    <string>com.nineofour.finance.hosttests</string>
    <key>CFBundleName</key>
    <string>FinanceHostTests</string>
    <key>CFBundlePackageType</key>
    <string>BNDL</string>
</dict>
</plist>
PLIST

default_suites=(
    FinanceTests/AShareMarketToolkitTests.swift
    FinanceTests/AppPreferencesTests.swift
    FinanceTests/CapitalFundamentalsTests.swift
    FinanceTests/ChartingContractTests.swift
    FinanceTests/FinanceAgentAnalysisPageSessionTests.swift
    FinanceTests/FinanceAgentBasisCaliberTests.swift
    FinanceTests/FinanceAgentGoldenParityTests.swift
    FinanceTests/FinanceAgentKlineRoutingContractTests.swift
    FinanceTests/HomeMarketDiscoveryTests.swift
    FinanceTests/MarketCoreAndResilienceTests.swift
    FinanceTests/MarketDataRoutingTests.swift
    FinanceTests/PaperTradingAccountTests.swift
    FinanceTests/PrivacyAndUnsupportedCatalogTests.swift
    FinanceTests/TencentAshareQuoteContractTests.swift
)

if [ "$#" -gt 0 ]; then
    test_sources=("$@")
else
    test_sources=("${default_suites[@]}")
fi

xcrun swiftc \
    -sdk "$sdk_path" \
    -target arm64-apple-macosx14.0 \
    -DDEBUG \
    -parse-as-library \
    -module-name FinanceHostTests \
    -I "$build_dir" \
    -I "$usr_lib_dir" \
    -F "$frameworks_dir" \
    -L "$build_dir" \
    -L "$usr_lib_dir" \
    -lFinance \
    -lXCTestSwiftSupport \
    -framework XCTest \
    -Xlinker -bundle \
    -Xlinker -rpath -Xlinker "$frameworks_dir" \
    -Xlinker -rpath -Xlinker "$usr_lib_dir" \
    -Xlinker -rpath -Xlinker "@loader_path" \
    -o "$bundle_dir/Contents/MacOS/FinanceHostTests" \
    "${test_sources[@]}"

xcrun xctest "$bundle_dir"
