import AppKit
import JingyanInstallerCore
import SwiftUI
import UniformTypeIdentifiers

private enum JingyanManagerMetrics {
    static let documentRowHeight: CGFloat = 88
    static let documentTitleLineLimit = 1
}

@MainActor
struct JingyanManagerView: View {
    @StateObject private var viewModel: JingyanLibraryViewModel
    @StateObject private var navigation: JingyanManagerNavigation
    @StateObject private var repositories: RepositoryViewModel
    @StateObject private var updates: UpdateViewModel
    @StateObject private var titlebarCoordinator = JingyanWorkspaceTitlebarCoordinator()
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system
    @State private var importRequest: ImportRequest?
    @State private var pendingExternalReceipt: PersonalLibraryReceipt?
    @State private var batchSelectionActive = false
    private var localizationBundle = Bundle.main

    init() {
        _viewModel = StateObject(wrappedValue: JingyanLibraryViewModel())
        _navigation = StateObject(wrappedValue: JingyanManagerNavigation())
        _repositories = StateObject(wrappedValue: RepositoryViewModel())
        _updates = StateObject(wrappedValue: UpdateViewModel())
    }

    init(navigation: JingyanManagerNavigation) {
        _viewModel = StateObject(wrappedValue: JingyanLibraryViewModel())
        _navigation = StateObject(wrappedValue: navigation)
        _repositories = StateObject(wrappedValue: RepositoryViewModel())
        _updates = StateObject(wrappedValue: UpdateViewModel())
    }

    init(viewModel: JingyanLibraryViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
        _navigation = StateObject(wrappedValue: JingyanManagerNavigation())
        _repositories = StateObject(wrappedValue: viewModel.repositories ?? RepositoryViewModel(home: viewModel.home))
        _updates = StateObject(wrappedValue: UpdateViewModel())
    }

    init(
        viewModel: JingyanLibraryViewModel,
        navigation: JingyanManagerNavigation,
        repositories: RepositoryViewModel? = nil,
        updates: UpdateViewModel? = nil,
        localizationBundle: Bundle = .main
    ) {
        _viewModel = StateObject(wrappedValue: viewModel)
        _navigation = StateObject(wrappedValue: navigation)
        _repositories = StateObject(wrappedValue: repositories ?? viewModel.repositories
                                    ?? RepositoryViewModel(home: viewModel.home))
        self.localizationBundle = localizationBundle
        _updates = StateObject(wrappedValue: updates ?? UpdateViewModel())
    }

    var body: some View {
        NavigationSplitView {
            JingyanSidebar(
                viewModel: viewModel,
                navigation: navigation,
                updates: updates
            )
                .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 300)
        } content: {
            middlePane
                .environment(\.locale, language.locale)
                .navigationSplitViewColumnWidth(
                    min: JingyanThreeColumnLayout.middleMinWidth,
                    ideal: JingyanThreeColumnLayout.middleIdealWidth,
                    max: JingyanThreeColumnLayout.middleMaxWidth
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(JingyanSurfaceStyle.contentBackground)
                .background {
                    JingyanWorkspaceColumnFrameTracker(
                        column: .middle,
                        coordinator: titlebarCoordinator
                    )
                }
        } detail: {
            detailPane
                .environment(\.locale, language.locale)
                .background {
                    JingyanWorkspaceColumnFrameTracker(
                        column: .detail,
                        coordinator: titlebarCoordinator
                    )
                }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 900, minHeight: 620)
        .background(JingyanSurfaceStyle.contentBackground)
        .background {
            JingyanWorkspaceTitlebarInstaller(
                middleTitle: middleTitle,
                detailTitle: detailTitle,
                coordinator: titlebarCoordinator
            )
        }
        .sheet(item: $importRequest) { request in
            ImportResourceSheet(
                viewModel: viewModel,
                archiveURL: request.archiveURL,
                onImported: {
                    batchSelectionActive = viewModel.selectedDocuments.count > 1
                }
            )
        }
        .modifier(JingyanLibraryAlerts(
            viewModel: viewModel,
            enabled: importRequest == nil,
            localizationBundle: localizationBundle
        ))
        .sheet(isPresented: $repositories.browsePresented, onDismiss: completeExternalImport) {
            RepositoryBrowserView(model: RepositoryBrowserModel(bridge: repositories.bridge),
                availableForImport: repositories.snapshot.map { !$0.setupNeeded && $0.gitAvailable } ?? false,
                onClose: { repositories.browsePresented = false },
                onImported: {
                    pendingExternalReceipt = $0
                    repositories.browsePresented = false
                },
                localizationBundle: localizationBundle)
        }
        .modifier(RepositorySheets(model: repositories, enabled: importRequest == nil && !repositories.browsePresented
                                   && viewModel.pendingTrash == nil && !viewModel.loading,
                                   localizationBundle: localizationBundle))
        .modifier(RepositoryFeedback(model: repositories,
                                     show: navigation.destination == .library && importRequest == nil,
                                     localizationBundle: localizationBundle))
        .task { if viewModel.sources.isEmpty { await viewModel.refresh() } }
        .onChange(of: navigation.destination) { destination in
            guard destination != .library, batchSelectionActive else { return }
            batchSelectionActive = false
            viewModel.finishBatchSelection()
        }
        .onReceive(NotificationCenter.default.publisher(for: .jingyanImportRequested)) { _ in
            chooseImportPackage()
        }
        .onReceive(NotificationCenter.default.publisher(for: .jingyanRefreshRequested)) { _ in
            Task { await viewModel.refresh(); await repositories.refresh() }
        }
        .toolbar {
            if navigation.destination == .library {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { repositories.browsePresented = true } label: {
                        Label("library.browse.title", systemImage: "globe")
                    }
                    .help("library.browse.title")
                    .disabled(viewModel.mutationBlocked)
                    Button(action: chooseImportPackage) {
                        Label("library.import", systemImage: "folder.badge.plus")
                    }
                    .help("library.import")
                    .disabled(viewModel.mutationBlocked)

                    Button(action: toggleBatchSelection) {
                        Label(
                            batchSelectionActive ? "common.done" : "library.batch_export",
                            systemImage: batchSelectionActive
                                ? "xmark.circle"
                                : "square.and.arrow.up"
                        )
                    }
                    .help(batchSelectionActive ? "common.done" : "library.batch_export")

                    Button(action: { Task { await viewModel.refresh(); await repositories.refresh() } }) {
                        Label("library.refresh", systemImage: "arrow.clockwise")
                    }
                    .help("library.refresh")
                    .disabled(viewModel.loading)
                }
            }
        }
    }

    private func completeExternalImport() {
        guard let receipt = pendingExternalReceipt else { return }
        pendingExternalReceipt = nil
        Task { await repositories.externalImportCompleted(receipt) }
    }

    @ViewBuilder
    private var middlePane: some View {
        if navigation.destination == .library {
            JingyanListPane(
                viewModel: viewModel,
                batchSelectionActive: $batchSelectionActive,
                exportAction: chooseExportDestinationForSelection,
                trashAction: viewModel.requestTrashSelection,
                localizationBundle: localizationBundle
            )
        } else {
            JingyanSettingsSectionList(navigation: navigation, updates: updates)
        }
    }

    private var detailPane: some View {
        Group {
            if navigation.destination == .library {
                JingyanReaderPane(
                    viewModel: viewModel,
                    trashAction: viewModel.requestTrashSelection,
                    exportAction: chooseExportDestinationForSelection
                )
            } else {
                JingyanSettingsDetailView(navigation: navigation, repositories: repositories, updates: updates)
            }
        }
        .frame(
            minWidth: JingyanThreeColumnLayout.detailMinWidth,
            maxWidth: .infinity,
            maxHeight: .infinity
        )
        .background(JingyanSurfaceStyle.contentBackground)
    }

    private var middleTitle: String {
        if navigation.destination == .library {
            return language.localized("library.title")
        }
        return language.localized("settings.title")
    }

    private var detailTitle: String {
        if navigation.destination == .library {
            return language.localized("library.detail.title")
        }
        return language.localized(navigation.settingsSection.localizationKey)
    }

    private func chooseImportPackage() {
        let panel = NSOpenPanel()
        panel.title = language.localized("library.import.panel.title")
        panel.message = language.localized("library.import.panel.message")
        panel.prompt = language.localized("library.import.panel.choose")
        panel.allowedContentTypes = [.zip]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let archive = panel.url else { return }
            importRequest = ImportRequest(archiveURL: archive)
        }
    }

    private func toggleBatchSelection() {
        batchSelectionActive.toggle()
        if !batchSelectionActive {
            viewModel.finishBatchSelection()
        }
    }

    private func chooseExportDestinationForSelection() {
        let selectionCount = viewModel.selectedDocuments.count
        guard selectionCount > 0 else { return }
        let panel = NSSavePanel()
        panel.title = language.localized("library.export.panel.title")
        panel.message = String(
            format: language.localized("library.export.panel.message"),
            selectionCount
        )
        panel.prompt = language.localized("library.export.panel.choose")
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = "jingyan.zip"
        panel.begin { response in
            guard response == .OK, let archive = panel.url else { return }
            Task {
                guard let exported = await viewModel.exportSelected(to: archive) else { return }
                NSWorkspace.shared.activateFileViewerSelecting([exported])
                if batchSelectionActive {
                    batchSelectionActive = false
                    viewModel.finishBatchSelection()
                }
            }
        }
    }
}

private struct ImportRequest: Identifiable {
    let id = UUID()
    let archiveURL: URL
}

private struct JingyanSidebar: View {
    @ObservedObject var viewModel: JingyanLibraryViewModel
    @ObservedObject var navigation: JingyanManagerNavigation
    @ObservedObject var updates: UpdateViewModel
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system
    @State private var hoveringSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 3) {
                    sectionHeader("library.sidebar.types")
                    JingyanSidebarFilterRow(
                        title: language.localized("library.sidebar.all"),
                        systemImage: "square.grid.2x2",
                        count: viewModel.documentCount(
                            filterID: JingyanLibraryViewModel.allFilterID
                        ),
                        selected: selected(
                            JingyanLibraryViewModel.allFilterID
                        ),
                        action: { selectFilter(JingyanLibraryViewModel.allFilterID) }
                    )
                    JingyanSidebarFilterRow(
                        title: language.localized("library.sidebar.jingyan"),
                        systemImage: "note.text",
                        count: viewModel.documentCount(
                            filterID: JingyanLibraryViewModel.jingyanFilterID
                        ),
                        selected: selected(
                            JingyanLibraryViewModel.jingyanFilterID
                        ),
                        action: {
                            selectFilter(JingyanLibraryViewModel.jingyanFilterID)
                        }
                    )
                    JingyanSidebarFilterRow(
                        title: language.localized("library.sidebar.failures"),
                        systemImage: "exclamationmark.triangle",
                        count: viewModel.documentCount(
                            filterID: JingyanLibraryViewModel.failuresFilterID
                        ),
                        selected: selected(
                            JingyanLibraryViewModel.failuresFilterID
                        ),
                        action: {
                            selectFilter(JingyanLibraryViewModel.failuresFilterID)
                        }
                    )
                    JingyanSidebarFilterRow(
                        title: language.localized("library.sidebar.skills"),
                        systemImage: "hammer",
                        count: viewModel.documentCount(
                            filterID: JingyanLibraryViewModel.skillsFilterID
                        ),
                        selected: selected(
                            JingyanLibraryViewModel.skillsFilterID
                        ),
                        action: { selectFilter(JingyanLibraryViewModel.skillsFilterID) }
                    )

                    sectionHeader("library.sidebar.locations")
                        .padding(.top, 10)
                    ForEach(viewModel.sources) { source in
                        JingyanSidebarFilterRow(
                            title: RepositoryPresentation.sourceName(source, language: language),
                            systemImage: !source.writable ? "lock"
                                : (source.kind == .global ? "globe" : "folder"),
                            count: viewModel.documentCount(filterID: source.id),
                            available: source.available,
                            selected: selected(source.id),
                            action: { selectFilter(source.id) }
                        )
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 10)
            }

            Divider()

            settingsButton
                .padding(.horizontal, 9)
                .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .navigationTitle("Jingyan")
    }

    private var settingsButton: some View {
        Button {
            navigation.showSettings(section: updates.updateAvailable ? .updates : nil)
        } label: {
            HStack {
                Label("settings.title", systemImage: "gearshape")
                Spacer(minLength: 0)
                Image(systemName: "arrow.down.circle.fill").frame(width: 18)
                    .opacity(updates.updateAvailable ? 1 : 0)
                    .help("updates.found").accessibilityLabel(Text("updates.found"))
                    .accessibilityHidden(!updates.updateAvailable)
            }
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .padding(.horizontal, 9)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(settingsBackground)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringSettings = $0 }
        .accessibilityLabel(Text("settings.title"))
        .accessibilityAddTraits(
            navigation.destination == .settings ? .isSelected : []
        )
    }

    private var settingsBackground: Color {
        if navigation.destination == .settings {
            return JingyanSurfaceStyle.activeBackground
        }
        return hoveringSettings ? Color.primary.opacity(0.07) : .clear
    }

    private func selected(_ filterID: String) -> Bool {
        navigation.destination == .library && viewModel.selectedFilterID == filterID
    }

    private func selectFilter(_ filterID: String) {
        viewModel.selectFilter(filterID)
        navigation.showLibrary()
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.bottom, 3)
    }
}

private struct JingyanSidebarFilterRow: View {
    let title: String
    let systemImage: String
    let count: Int
    var available = true
    let selected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label {
                HStack {
                    Text(title)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if !available {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help("library.source.unavailable")
                    }
                    Text(count, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: systemImage)
                    .frame(width: 18)
            }
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .padding(.horizontal, 9)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(backgroundColor)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var backgroundColor: Color {
        if selected {
            return JingyanSurfaceStyle.activeBackground
        }
        return hovering ? Color.primary.opacity(0.07) : .clear
    }
}

private struct JingyanListPane: View {
    @ObservedObject var viewModel: JingyanLibraryViewModel
    @Binding var batchSelectionActive: Bool
    let exportAction: () -> Void
    let trashAction: () -> Void
    let localizationBundle: Bundle
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 9)

            Divider().opacity(0.18)

            if batchSelectionActive {
                selectionBar
                Divider().opacity(0.12)
            }

            Group {
                if viewModel.filteredDocuments.isEmpty {
                    EmptyLibraryView(
                        searching: !viewModel.searchText
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .isEmpty
                    )
                    .background {
                        JingyanListBackgroundInteraction(clearSelection: viewModel.clearDocumentSelection)
                            .accessibilityHidden(true)
                    }
                } else {
                    GeometryReader { geometry in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 6) {
                                ForEach(viewModel.filteredDocuments) { document in
                                    Button {
                                        select(document)
                                    } label: {
                                        JingyanDocumentRow(
                                            document: document,
                                            selected: viewModel.selectedDocumentIDs.contains(document.id),
                                            selectionVisible: batchSelectionActive
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .overlay {
                                        JingyanResourceRowInteraction(
                                            identifier: document.id,
                                            exportTitle: language.localized(
                                                "library.export", bundle: localizationBundle
                                            ),
                                            trashTitle: language.localized(
                                                "library.delete", bundle: localizationBundle
                                            ),
                                            selectAction: { select(document, modifiers: $0) },
                                            contextSelectionAction: {
                                                viewModel.selectDocumentForContextMenu(document)
                                            },
                                            exportAction: exportAction,
                                            trashAction: !viewModel.canMutate(document.source)
                                                || viewModel.mutationBlocked ? nil : trashAction
                                        )
                                        .accessibilityHidden(true)
                                    }
                                    .accessibilityAction(named: Text("library.export")) {
                                        viewModel.selectDocumentForContextMenu(document)
                                        exportAction()
                                    }
                                    .accessibilityAction(named: Text("library.delete")) {
                                        viewModel.selectDocumentForContextMenu(document)
                                        trashAction()
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(minHeight: geometry.size.height, alignment: .top)
                            .background {
                                JingyanListBackgroundInteraction(
                                    clearSelection: viewModel.clearDocumentSelection
                                )
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
        }
        .background(JingyanSurfaceStyle.contentBackground)
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("library.search", text: $viewModel.searchText)
                .textFieldStyle(.plain)
            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("library.search")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.065))
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 10) {
            Text(selectedCountTitle)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer(minLength: 4)

            Button {
                if viewModel.allFilteredDocumentsSelected {
                    viewModel.clearDocumentSelection()
                } else {
                    viewModel.selectAllFilteredDocuments()
                }
            } label: {
                Text(
                    viewModel.allFilteredDocumentsSelected
                        ? "library.selection.clear"
                        : "library.selection.select_all"
                )
            }
            .buttonStyle(.borderless)

            Button(action: exportAction) {
                Label("library.export", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(viewModel.selectedDocuments.isEmpty)
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
    }

    private var selectedCountTitle: String {
        String(
            format: language.localized("library.selection.selected_count"),
            viewModel.selectedDocuments.count
        )
    }

    private func select(_ document: JingyanDocument, modifiers: NSEvent.ModifierFlags = []) {
        if batchSelectionActive && modifiers.intersection([.command, .shift]).isEmpty {
            viewModel.toggleDocumentSelection(document)
        } else {
            viewModel.selectDocument(document, modifiers: modifiers)
        }
    }
}

private struct EmptyLibraryView: View {
    let searching: Bool

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: searching ? "magnifyingglass" : "tray")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(
                LocalizedStringKey(
                    searching ? "library.empty_search.title" : "library.empty.title"
                )
            )
            .font(.headline)
            Text(
                LocalizedStringKey(
                    searching ? "library.empty_search.message" : "library.empty.message"
                )
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(28)
        .jingyanGlassSurface(
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct JingyanDocumentRow: View {
    let document: JingyanDocument
    let selected: Bool
    let selectionVisible: Bool

    @State private var hovering = false
    @AppStorage(JingyanAppLanguage.storageKey) private var language: JingyanAppLanguage = .system

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Image(systemName: resourceIcon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 22, height: 22)
                .padding(.trailing, 10)
            ViewThatFits(in: .vertical) {
                standardDescription
                compactDescription
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            if selectionVisible {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(selected ? Color.orange : Color.secondary)
                    .padding(.leading, 10)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: JingyanManagerMetrics.documentRowHeight)
        .clipped()
        .contentShape(Rectangle())
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(backgroundColor)
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.12), value: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(document.title)
        .accessibilityValue(accessibilitySummary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var standardDescription: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(document.title)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(JingyanManagerMetrics.documentTitleLineLimit)
            resourceMetadata
                .font(.caption)
            Text(document.sortDate, format: .dateTime.year().month().day())
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var compactDescription: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(document.title)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(JingyanManagerMetrics.documentTitleLineLimit)
            HStack(spacing: 4) {
                resourceMetadata
                Text("·")
                Text(document.sortDate, format: .dateTime.year().month().day())
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private var resourceMetadata: some View {
        HStack(spacing: 6) {
            Text(resourceTypeTitle)
            if document.resourceType == .jingyan {
                Text("·")
                Text(document.kind)
            }
            Text("·")
            Text(verbatim: RepositoryPresentation.sourceName(document.source, language: language))
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var accessibilitySummary: Text {
        var summary = Text(resourceTypeTitle)
        if document.resourceType == .jingyan {
            summary = summary + Text(verbatim: ", \(document.kind)")
        }
        return summary
            + Text(verbatim: ", \(RepositoryPresentation.sourceName(document.source, language: language)), ")
            + Text(document.sortDate, format: .dateTime.year().month().day())
    }

    private var resourceTypeTitle: LocalizedStringKey {
        LocalizedStringKey(JingyanResourcePresentation.typeTitleKey(document))
    }

    private var resourceIcon: String {
        JingyanResourcePresentation.icon(document)
    }

    private var iconColor: Color {
        if JingyanResourcePresentation.failure(document) || selected {
            return .orange
        }
        return .secondary
    }

    private var backgroundColor: Color {
        if selected {
            return JingyanSurfaceStyle.activeBackground
        }
        return hovering ? Color.primary.opacity(0.07) : .clear
    }
}

private struct JingyanReaderPane: View {
    @ObservedObject var viewModel: JingyanLibraryViewModel
    let trashAction: () -> Void
    let exportAction: () -> Void
    @AppStorage(JingyanAppLanguage.storageKey)
    private var language: JingyanAppLanguage = .system

    var body: some View {
        Group {
            if let document = viewModel.selectedDocument {
                VStack(spacing: 0) {
                    readerHeader(document)
                    Divider()
                    if JingyanResourcePresentation.failure(document) {
                        failureNotice(document)
                        Divider()
                    }
                    if document.markdownBody.isEmpty {
                        Text("library.empty_body")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ResourceMarkdownView(
                            markdown: document.markdownBody,
                            title: document.title
                        )
                            .textSelection(.enabled)
                    }
                    Divider()
                    actionBar(document)
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 38, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("library.no_selection")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(JingyanSurfaceStyle.contentBackground)
    }

    private func failureNotice(_ document: JingyanDocument) -> some View {
        Group {
            if let notice = JingyanResourcePresentation.failureNotice(for: document) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("library.failure_notice.title")
                            .font(.callout.weight(.semibold))
                        Text("library.failure_notice.message")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("library.failure_notice.reason")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, 5)
                        Text(notice.reason)
                            .font(.callout)
                            .textSelection(.enabled)
                        HStack(spacing: 5) {
                            Text("library.failure_notice.confidence")
                            Text(confidenceTitle(notice.confidence))
                                .fontWeight(.semibold)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                        if notice.requiresUserJudgment {
                            Text("library.failure_notice.judgment_required")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                                .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 11)
                .background(Color.orange.opacity(0.09))
            }
        }
    }

    private func confidenceTitle(
        _ confidence: FailureReasonConfidence
    ) -> LocalizedStringKey {
        LocalizedStringKey("library.failure_confidence.\(confidence.rawValue)")
    }

    private func readerHeader(_ document: JingyanDocument) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(document.title)
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                Spacer()
                Label(resourceTypeTitle(document), systemImage: resourceIcon(document))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text(verbatim: RepositoryPresentation.sourceName(document.source, language: language))
                Text("·")
                Text(document.packageName)
                Text("·")
                Text(document.sortDate, format: .dateTime.year().month().day())
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(.bar)
    }

    private func actionBar(_ document: JingyanDocument) -> some View {
        HStack(spacing: 10) {
            Button("library.reveal") {
                NSWorkspace.shared.activateFileViewerSelecting([document.manifestURL])
            }
            Button {
                exportAction()
            } label: {
                Label("library.export", systemImage: "square.and.arrow.up")
            }
            Spacer()
            Button("library.delete", role: .destructive) {
                trashAction()
            }
            .disabled(viewModel.mutationBlocked || viewModel.selectedDocuments.contains {
                !viewModel.canMutate($0.source)
            })
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func resourceTypeTitle(_ document: JingyanDocument) -> LocalizedStringKey {
        LocalizedStringKey(JingyanResourcePresentation.typeTitleKey(document))
    }

    private func resourceIcon(_ document: JingyanDocument) -> String {
        JingyanResourcePresentation.icon(document)
    }
}
