import SwiftUI
import UIKit

enum AppLayout {
    static let maximumColumnWidth: CGFloat = 720
}

private struct AppSectionSelectionKey: EnvironmentKey {
    static let defaultValue: Binding<AppSection> = .constant(.home)
}

private struct HidesAppTabBarBindingKey: EnvironmentKey {
    static let defaultValue: Binding<Bool> = .constant(false)
}

enum HidesAppTabBarPreference: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension EnvironmentValues {
    var appSectionSelection: Binding<AppSection> {
        get { self[AppSectionSelectionKey.self] }
        set { self[AppSectionSelectionKey.self] = newValue }
    }

    var hidesAppTabBar: Binding<Bool> {
        get { self[HidesAppTabBarBindingKey.self] }
        set { self[HidesAppTabBarBindingKey.self] = newValue }
    }
}

struct AppHairlineDivider: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(DesignTokens.line)
            .frame(height: 1 / displayScale)
            .accessibilityHidden(true)
    }
}

struct AppCapsuleChip: View {
    let title: LocalizedStringKey
    var foreground = DesignTokens.fg2
    var fill = DesignTokens.raised

    var body: some View {
        Text(title)
            .font(DesignTypography.text(size: 10, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(fill)
            .clipShape(Capsule())
    }
}

struct AppSectionCaption: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(DesignTypography.text(size: 10, weight: .semibold))
            .kerning(1.2)
            .foregroundStyle(DesignTokens.fg3)
            .textCase(.uppercase)
            .accessibilityAddTraits(.isHeader)
    }
}

struct AppTabBar: View {
    @Binding var selection: AppSection

    var body: some View {
        VStack(spacing: 0) {
            AppHairlineDivider()
            HStack(spacing: 0) {
                ForEach(AppSection.allCases) { section in
                    Button {
                        selection = section
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: section.presentation.systemImage)
                                .font(DesignTypography.text(size: 17, weight: .semibold))
                            Text(section.presentation.title)
                                .font(DesignTypography.text(size: 10, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(selection == section ? DesignTokens.acc : DesignTokens.fg3)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(section.presentation.title))
                    .accessibilityIdentifier("tab.\(section.rawValue)")
                    .accessibilityAddTraits(selection == section ? .isSelected : [])
                }
            }
            .padding(.horizontal, 4)
            .background(DesignTokens.panel)
        }
        .background(DesignTokens.panel)
    }
}

struct AppRootPageHeader: View {
    let section: AppSection
    let actions: AnyView

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            header(at: context.date)
        }
    }

    private func header(at date: Date) -> some View {
        let marketStatus = MarketClock.status(for: .sh, at: date)
        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(section.presentation.title)
                    .font(DesignTypography.text(size: 22, weight: .bold))
                    .foregroundStyle(DesignTokens.fg)
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: 8) {
                    Text(date, format: .dateTime.year().month(.abbreviated).day().weekday(.abbreviated))
                        .font(DesignTypography.number(size: 11, weight: .medium))
                        .foregroundStyle(DesignTokens.fg2)
                    AppCapsuleChip(
                        title: marketStatus.title,
                        foreground: marketStatus == .open ? DesignTokens.acc : DesignTokens.amber,
                        fill: marketStatus == .open ? DesignTokens.accSoft : DesignTokens.amber.opacity(0.12)
                    )
                    .accessibilityLabel(Text("市场状态"))
                    .accessibilityValue(Text(marketStatus.title))
                    .accessibilityIdentifier("header.session.\(section.rawValue)")
                }
            }

            Spacer(minLength: 8)
            actions

            NavigationLink {
                LazyView(SearchView())
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(DesignTypography.text(size: 16, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .frame(width: 36, height: 36)
                    .background(DesignTokens.raised)
                    .clipShape(Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("搜索"))
            .accessibilityIdentifier("header.search.\(section.rawValue)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(DesignTokens.bg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("header.root.\(section.rawValue)")
    }
}

struct AppDetailPageHeader: View {
    @Environment(\.dismiss) private var dismiss

    let title: Text
    let subtitle: Text
    let identifier: String
    let actions: AnyView

    var body: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(DesignTypography.text(size: 17, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .frame(width: 36, height: 36)
                    .background(DesignTokens.raised)
                    .clipShape(Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("返回"))
            .accessibilityIdentifier("navigation.back")

            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(DesignTypography.text(size: 17, weight: .semibold))
                    .foregroundStyle(DesignTokens.fg)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("header.detail.\(identifier).title")
                subtitle
                    .font(DesignTypography.text(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.fg2)
                    .lineLimit(1)
                    .accessibilityIdentifier("header.detail.\(identifier).subtitle")
            }

            Spacer(minLength: 4)
            actions
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DesignTokens.bg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("header.detail.\(identifier)")
    }
}

private extension MarketSessionStatus {
    var title: LocalizedStringKey {
        switch self {
        case .preMarket: return "盘前"
        case .open: return "交易中"
        case .breakTime: return "午间休市"
        case .closed, .unknown: return "休市"
        }
    }
}

private struct AppRootChromeModifier: ViewModifier {
    let section: AppSection
    let actions: AnyView

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            AppRootPageHeader(section: section, actions: actions)
            AppHairlineDivider()
            content
        }
        .background(DesignTokens.bg)
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct AppDetailChromeModifier: ViewModifier {
    let title: Text
    let subtitle: Text
    let identifier: String
    let actions: AnyView

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            AppDetailPageHeader(
                title: title,
                subtitle: subtitle,
                identifier: identifier,
                actions: actions
            )
            AppHairlineDivider()
            content
        }
        .background(DesignTokens.bg)
        .toolbar(.hidden, for: .navigationBar)
        .background(NavigationGestureRestorer().frame(width: 0, height: 0))
    }
}

extension View {
    func appRootChrome(section: AppSection) -> some View {
        modifier(AppRootChromeModifier(section: section, actions: AnyView(EmptyView())))
    }

    func appRootChrome<Actions: View>(
        section: AppSection,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        modifier(AppRootChromeModifier(section: section, actions: AnyView(actions())))
    }

    func appDetailChrome(title: Text, subtitle: Text, identifier: String) -> some View {
        modifier(AppDetailChromeModifier(
            title: title,
            subtitle: subtitle,
            identifier: identifier,
            actions: AnyView(EmptyView())
        ))
    }

    func appDetailChrome<Actions: View>(
        title: Text,
        subtitle: Text,
        identifier: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        modifier(AppDetailChromeModifier(
            title: title,
            subtitle: subtitle,
            identifier: identifier,
            actions: AnyView(actions())
        ))
    }

    func hidesAppTabBar(_ hidden: Bool = true) -> some View {
        modifier(HidesAppTabBarModifier(hidden: hidden))
    }
}

private struct HidesAppTabBarModifier: ViewModifier {
    @Environment(\.hidesAppTabBar) private var hidesAppTabBar
    let hidden: Bool

    func body(content: Content) -> some View {
        content
            // The shell's `TabView` keeps the system tab bar: hidden behind the
            // opaque `AppTabBar`, it is what supplies each tab's bottom safe
            // area and blocks touches under the bar. A destination that removes
            // `AppTabBar` must therefore hide the system bar as well, or the
            // system's floating bar is left drawn on its own — a stray pill
            // below the destination's own bottom chrome. `.toolbar(_:for:)`
            // only reaches the bar when it is applied from inside the tab, as
            // it is here, not on the `TabView` itself.
            .toolbar(hidden ? .hidden : .automatic, for: .tabBar)
            .background {
                Color.clear.preference(key: HidesAppTabBarPreference.self, value: hidden)
            }
            .onAppear {
                if hidden { hidesAppTabBar.wrappedValue = true }
            }
            .onDisappear {
                if hidden { hidesAppTabBar.wrappedValue = false }
            }
    }
}

/// `NavigationStack` still owns the transition. Hiding its bar can disable the
/// controller's recognizer, so secondary pages re-enable that system recognizer.
private struct NavigationGestureRestorer: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> RestoringController {
        RestoringController()
    }

    func updateUIViewController(_ controller: RestoringController, context: Context) {
        controller.restoreInteractivePopGesture()
    }

    final class RestoringController: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            restoreInteractivePopGesture()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            restoreInteractivePopGesture()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            restoreInteractivePopGesture()
        }

        func restoreInteractivePopGesture() {
            DispatchQueue.main.async { [weak self] in
                guard let navigationController = self?.navigationController,
                      navigationController.viewControllers.count > 1 else { return }
                navigationController.interactivePopGestureRecognizer?.delegate = nil
                navigationController.interactivePopGestureRecognizer?.isEnabled = true
            }
        }
    }
}
