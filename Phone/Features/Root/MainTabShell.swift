import SwiftUI
import PhotosUI
import LuminaEditShared

public struct EditorLaunchRequest: Identifiable, Equatable {
    public let id = UUID()
    public let project: ProjectDocument
    public let initialTool: EditorToolTab
    public let openExportImmediately: Bool

    public init(project: ProjectDocument, initialTool: EditorToolTab = .adjustments, openExportImmediately: Bool = false) {
        self.project = project
        self.initialTool = initialTool
        self.openExportImmediately = openExportImmediately
    }
}

/// Root navigation shell featuring the one-handed floating iOS 26 Liquid Glass dock.
public struct MainTabShell: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let launchConfig: LaunchConfiguration

    @State private var selectedTab: RootTab
    @State private var activeEditorRequest: EditorLaunchRequest?
    @State private var quickPickerItem: PhotosPickerItem?
    @State private var didApplyInitialEditorLaunch = false
    @Namespace private var dockNamespace

    public init(launchConfig: LaunchConfiguration) {
        self.launchConfig = launchConfig
        self._selectedTab = State(initialValue: launchConfig.initialTab)
    }

    public var body: some View {
        let palette = theme.palette

        ZStack(alignment: .bottom) {
            palette.canvas.ignoresSafeArea()

            // Active primary studio view
            Group {
                switch selectedTab {
                case .home:
                    HomeView(
                        onOpenProject: { project, tool in
                            activeEditorRequest = EditorLaunchRequest(project: project, initialTool: tool)
                        },
                        onSwitchToDevice: {
                            withAnimation(.snappy(duration: 0.28)) {
                                selectedTab = .device
                            }
                        }
                    )

                case .device:
                    DeviceGalleryView(
                        onOpenProject: { project in
                            activeEditorRequest = EditorLaunchRequest(project: project, initialTool: .adjustments)
                        }
                    )

                case .edits:
                    EditsLibraryView(
                        onOpenProject: { project in
                            activeEditorRequest = EditorLaunchRequest(project: project, initialTool: .adjustments)
                        },
                        onSwitchToDevice: {
                            withAnimation(.snappy(duration: 0.28)) {
                                selectedTab = .device
                            }
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Subtle bottom fade so scrolling content glides cleanly beneath the floating glass dock
            LinearGradient(
                colors: [palette.canvas.opacity(0), palette.canvas.opacity(0.88)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 112)
            .allowsHitTesting(false)
            .ignoresSafeArea(edges: .bottom)

            floatingLiquidGlassDock
                .padding(.horizontal, theme.metrics.spacingMD)
                .padding(.bottom, theme.metrics.spacingSM)
        }
        .fullScreenCover(item: $activeEditorRequest) { request in
            EditorView(
                project: request.project,
                initialTool: request.initialTool,
                openExportOnAppear: request.openExportImmediately,
                onDismiss: {
                    activeEditorRequest = nil
                }
            )
            .environment(theme)
            .environment(photoService)
            .environment(repository)
            .preferredColorScheme(theme.palette.preferredColorScheme)
        }
        .onChange(of: quickPickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let doc = repository.importPickedImageData(data, suggestedTitle: "Foto da Fototeca") {
                    activeEditorRequest = EditorLaunchRequest(project: doc, initialTool: .adjustments)
                }
                quickPickerItem = nil
            }
        }
        .task {
            if !didApplyInitialEditorLaunch && launchConfig.openEditorOnLaunch {
                didApplyInitialEditorLaunch = true
                let seedProject = repository.projects.first ?? repository.openOrCreateProject(
                    title: "Cordilheira ao Poente",
                    source: .mockAsset(id: "alpine_dusk")
                )
                let tool: EditorToolTab
                var showExport = false
                switch launchConfig.mockScenario {
                case .stylesPad:
                    tool = .styles
                case .presets:
                    tool = .presets
                case .crop:
                    tool = .crop
                case .export:
                    tool = .adjustments
                    showExport = true
                case .adjustments, .none:
                    tool = .adjustments
                }
                activeEditorRequest = EditorLaunchRequest(
                    project: seedProject,
                    initialTool: tool,
                    openExportImmediately: showExport
                )
            }
        }
    }

    private var floatingLiquidGlassDock: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let typography = theme.typography

        return LuminaGlassGroup(spacing: metrics.spacingSM) {
            HStack(spacing: metrics.spacingSM) {
                // Main 3-destination Liquid Glass Capsule
                HStack(spacing: 4) {
                    ForEach(RootTab.allCases) { tab in
                        let isSelected = (selectedTab == tab)
                        Button {
                            Haptics.selection()
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                                selectedTab = tab
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tab.iconName)
                                    .font(typography.label)
                                    .symbolVariant(isSelected ? .fill : .none)

                                if !dynamicTypeSize.isAccessibilitySize {
                                    Text(tab.title)
                                        .font(typography.label)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                            }
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .padding(.horizontal, metrics.spacingSM)
                            .frame(maxWidth: .infinity)
                            .frame(height: metrics.dockHeight - 10)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(palette.accentSoft)
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(palette.accent.opacity(0.32), lineWidth: metrics.hairline)
                                        )
                                        .matchedGeometryEffect(id: "dockSelection", in: dockNamespace)
                                }
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tab.title)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(5)
                .frame(height: metrics.dockHeight)
                .luminaGlassCapsule(interactive: true)

                // Detached Liquid Glass quick-import orb (native iOS 26 separated action pattern)
                PhotosPicker(selection: $quickPickerItem, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: "plus")
                        .font(typography.sectionTitle)
                        .foregroundStyle(palette.accent)
                        .frame(width: metrics.dockHeight, height: metrics.dockHeight)
                        .contentShape(Circle())
                        .luminaGlass(in: Circle(), interactive: true, tint: palette.accentSoft)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abrir foto da fototeca")
            }
        }
    }
}
