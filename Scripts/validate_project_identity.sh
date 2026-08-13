#!/bin/sh

set -eu

PROJECT="${PROJECT:-Finance.xcodeproj}"
SCHEME="${SCHEME:-Finance}"

settings="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release -sdk iphonesimulator -showBuildSettings 2>/dev/null)"

read_setting() {
    key="$1"
    printf '%s\n' "$settings" | awk -F ' = ' -v key="$key" '$1 ~ "^[[:space:]]*" key "$" { print $2; exit }'
}

assert_equal() {
    label="$1"
    expected="$2"
    actual="$3"
    if [ "$actual" != "$expected" ]; then
        printf 'FAIL: %s expected "%s", got "%s"\n' "$label" "$expected" "$actual" >&2
        exit 1
    fi
}

assert_equal "deployment target" "17.0" "$(read_setting IPHONEOS_DEPLOYMENT_TARGET)"
assert_equal "Swift language mode" "5.0" "$(read_setting SWIFT_VERSION)"
assert_equal "bundle identifier" "com.nineofour.finance" "$(read_setting PRODUCT_BUNDLE_IDENTIFIER)"
assert_equal "display name" "Nine finance" "$(read_setting INFOPLIST_KEY_CFBundleDisplayName)"
# Release / default scheme stay unsigned so iphoneos archive can compile without a team.
assert_equal "code signing" "NO" "$(read_setting CODE_SIGNING_ALLOWED)"
assert_equal "entitlements" "" "$(read_setting CODE_SIGN_ENTITLEMENTS)"
assert_equal "development team" "" "$(read_setting DEVELOPMENT_TEAM)"

read_target_setting() {
    target="$1"
    configuration="$2"
    key="$3"
    xcodebuild -project "$PROJECT" -target "$target" -configuration "$configuration" -sdk iphonesimulator -showBuildSettings 2>/dev/null \
        | awk -F ' = ' -v key="$key" '$1 ~ "^[[:space:]]*" key "$" { print $2; exit }'
}

# Debug host + FinanceTests may ad-hoc sign so the simulator Keychain accepts ThisDeviceOnly items.
assert_equal "Debug Finance signing allowed" "YES" "$(read_target_setting Finance Debug CODE_SIGNING_ALLOWED)"
assert_equal "Debug Finance signing identity" "-" "$(read_target_setting Finance Debug CODE_SIGN_IDENTITY)"
assert_equal "Debug Finance entitlements" "" "$(read_target_setting Finance Debug CODE_SIGN_ENTITLEMENTS)"
assert_equal "Debug Finance development team" "" "$(read_target_setting Finance Debug DEVELOPMENT_TEAM)"
assert_equal "Debug FinanceTests signing allowed" "YES" "$(read_target_setting FinanceTests Debug CODE_SIGNING_ALLOWED)"
assert_equal "Debug FinanceTests signing identity" "-" "$(read_target_setting FinanceTests Debug CODE_SIGN_IDENTITY)"
assert_equal "Release Finance signing allowed" "NO" "$(read_target_setting Finance Release CODE_SIGNING_ALLOWED)"
assert_equal "Release FinanceTests signing allowed" "NO" "$(read_target_setting FinanceTests Release CODE_SIGNING_ALLOWED)"
assert_equal "Debug FinanceUITests signing allowed" "NO" "$(read_target_setting FinanceUITests Debug CODE_SIGNING_ALLOWED)"
assert_equal "Release FinanceUITests signing allowed" "NO" "$(read_target_setting FinanceUITests Release CODE_SIGNING_ALLOWED)"

targets="$(xcodebuild -project "$PROJECT" -list -json 2>/dev/null)"
printf '%s\n' "$targets" | grep -q '"FinanceTests"' || {
    printf 'FAIL: FinanceTests target is missing\n' >&2
    exit 1
}
printf '%s\n' "$targets" | grep -q '"FinanceUITests"' || {
    printf 'FAIL: FinanceUITests target is missing\n' >&2
    exit 1
}

printf 'PASS: project identity and test-target contract\n'
