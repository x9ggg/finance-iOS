import XCTest
@testable import Finance

final class AppPreferencesTests: XCTestCase {
    func testLanguageOverrideAndGainLossConventionAreSemantic() {
        XCTAssertNil(AppLanguage.system.locale)
        XCTAssertEqual(AppLanguage.simplifiedChinese.locale?.identifier, "zh-Hans")
        XCTAssertEqual(AppLanguage.english.locale?.identifier, "en")

        XCTAssertEqual(GainLossConvention.redUpGreenDown.role(for: 1), .red)
        XCTAssertEqual(GainLossConvention.redUpGreenDown.role(for: -1), .green)
        XCTAssertEqual(GainLossConvention.greenUpRedDown.role(for: 1), .green)
        XCTAssertEqual(GainLossConvention.greenUpRedDown.role(for: -1), .red)
        XCTAssertEqual(GainLossConvention.redUpGreenDown.role(for: nil), .neutral)
        XCTAssertEqual(GainLossConvention.greenUpRedDown.role(for: 0), .neutral)
        XCTAssertEqual(GainLossConvention.redUpGreenDown.symbol(for: 1), "▲")
        XCTAssertEqual(GainLossConvention.redUpGreenDown.symbol(for: -1), "▼")
        XCTAssertEqual(GainLossConvention.redUpGreenDown.symbol(for: 0), "—")
    }

    @MainActor
    func testAppearancePreferenceDefaultsToSystemAndPersistsAcrossSettingsInstances() {
        let defaults = UserDefaults.standard
        let key = "appAppearance"
        let previousValue = defaults.object(forKey: key)
        defer {
            if let previousValue {
                defaults.set(previousValue, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }

        defaults.removeObject(forKey: key)
        let initialSettings = AppSettings()
        XCTAssertEqual(initialSettings.appAppearance, .system)
        XCTAssertNil(initialSettings.appAppearance.colorScheme)

        initialSettings.appAppearance = .dark
        XCTAssertEqual(AppSettings().appAppearance, .dark)
        XCTAssertEqual(AppAppearance.light.colorScheme, .light)
    }
}
