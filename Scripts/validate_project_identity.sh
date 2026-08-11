#!/bin/sh

set -eu

PROJECT="${PROJECT:-Finance.xcodeproj}"
SCHEME="${SCHEME:-Finance}"

settings="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -sdk iphonesimulator -showBuildSettings 2>/dev/null)"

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
assert_equal "code signing" "NO" "$(read_setting CODE_SIGNING_ALLOWED)"
assert_equal "entitlements" "" "$(read_setting CODE_SIGN_ENTITLEMENTS)"
assert_equal "development team" "" "$(read_setting DEVELOPMENT_TEAM)"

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
