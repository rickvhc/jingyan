import SwiftUI

enum JingyanSettingsScrollLayout {
    static func minimumContentHeight(viewportHeight: CGFloat) -> CGFloat {
        max(viewportHeight, 0)
    }
}

enum JingyanSettingsSectionListStyle {
    static let headerHeight: CGFloat = 52
    static let separatorOpacity = 0.12
}

struct JingyanSettingsSectionList: View {
    @ObservedObject var navigation: JingyanManagerNavigation
    @ObservedObject var updates: UpdateViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("settings.sidebar.groups")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: JingyanSettingsSectionListStyle.headerHeight)

            Divider().opacity(
                JingyanSettingsSectionListStyle.separatorOpacity
            )

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 4) {
                    ForEach(JingyanSettingsSection.allCases) { section in
                        JingyanSettingsSectionRow(
                            section: section,
                            selected: navigation.settingsSection == section,
                            updateAvailable: section == .updates && updates.updateAvailable,
                            action: { navigation.settingsSection = section }
                        )
                    }
                }
                .padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(JingyanSurfaceStyle.contentBackground)
    }
}

private struct JingyanSettingsSectionRow: View {
    let section: JingyanSettingsSection
    let selected: Bool
    let updateAvailable: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Label(section.titleKey, systemImage: section.systemImage)
                Spacer(minLength: 0)
                Image(systemName: "circle.fill").font(.system(size: 7))
                    .frame(width: 10).opacity(updateAvailable ? 1 : 0)
                    .accessibilityLabel(Text("updates.found"))
                    .accessibilityHidden(!updateAvailable)
            }
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .padding(.horizontal, 10)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(backgroundColor)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var backgroundColor: Color {
        if selected {
            return JingyanSurfaceStyle.activeBackground
        }
        return hovering ? Color.primary.opacity(0.06) : .clear
    }
}

struct JingyanSettingsDetailView: View {
    @ObservedObject var navigation: JingyanManagerNavigation
    @ObservedObject var repositories: RepositoryViewModel
    @ObservedObject var updates: UpdateViewModel

    var body: some View {
        Group {
            switch navigation.settingsSection {
            case .general:
                JingyanGeneralSettingsView()
            case .installation:
                GeometryReader { geometry in
                    ScrollView {
                        InstallerView(presentation: .settings)
                            .frame(
                                minHeight: JingyanSettingsScrollLayout
                                    .minimumContentHeight(
                                        viewportHeight: geometry.size.height
                                    )
                            )
                    }
                }
            case .repositories:
                RepositorySettingsView(model: repositories)
            case .updates:
                UpdateSettingsView(model: updates)
            }
        }
        .background(JingyanSurfaceStyle.contentBackground)
    }
}

private struct JingyanGeneralSettingsView: View {
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system

    var body: some View {
        Form {
            Section {
                JingyanSettingsTrailingControlLayout {
                    Text("settings.language")
                    Picker("settings.language", selection: $language) {
                        Text("settings.language.system")
                            .tag(JingyanAppLanguage.system)
                        Text("settings.language.zh_hans")
                            .tag(JingyanAppLanguage.simplifiedChinese)
                        Text("settings.language.en")
                            .tag(JingyanAppLanguage.english)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .frame(maxWidth: .infinity)

                Text("settings.language.hint")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("settings.language.capture_hint")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("settings.general.interface")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(JingyanSurfaceStyle.contentBackground)
    }
}
