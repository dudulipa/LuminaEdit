import SwiftUI
import PhotosUI
import LuminaEditShared

public struct EditorLaunchRequest: Identifiable, Equatable {
    public let id = UUID()
    public let project: ProjectDocument
    public let initialTool: EditorToolTab
    public let openStylePadImmediately: Bool
    public let initialStyleSection: StyleCustomizeSection
    public let openExportImmediately: Bool

    public init(
        project: ProjectDocument,
        initialTool: EditorToolTab = .styles,
        openStylePadImmediately: Bool = false,
        initialStyleSection: StyleCustomizeSection = .palette,
        openExportImmediately: Bool = false
    ) {
        self.project = project
        self.initialTool = initialTool
        self.openStylePadImmediately = openStylePadImmediately
        self.initialStyleSection = initialStyleSection
        self.openExportImmediately = openExportImmediately
    }
}

/// Root navigation shell featuring a clean, translucent native iOS 26 Liquid Glass floating dock.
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

            // Active primary view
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
                            activeEditorRequest = EditorLaunchRequest(project: project, initialTool: .styles)
                        }
                    )

                case .edits:
                    EditsLibraryView(
                        onOpenProject: { project in
                            activeEditorRequest = EditorLaunchRequest(project: project, initialTool: .styles)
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

            // Subtle bottom fade so scrolling content glides cleanly beneath the floating Liquid Glass dock
            LinearGradient(
                colors: [palette.canvas.opacity(0), palette.canvas.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 104)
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
                openStylePadOnAppear: request.openStylePadImmediately,
                initialStyleSection: request.initialStyleSection,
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
                    activeEditorRequest = EditorLaunchRequest(project: doc, initialTool: .styles)
                }
                quickPickerItem = nil
            }
        }
        .onAppear {
            if !didApplyInitialEditorLaunch && launchConfig.openEditorOnLaunch {
                didApplyInitialEditorLaunch = true
                let seedProject = repository.projects.first ?? repository.openOrCreateProject(
                    title: "Cordilheira ao Poente",
                    source: .mockAsset(id: "alpine_dusk")
                )
                let tool: EditorToolTab
                var showStylePad = false
                var styleSection: StyleCustomizeSection = .palette
                var showExport = false
                switch launchConfig.mockScenario {
                case .stylesCarousel:
                    tool = .styles
                case .stylesPalette:
                    tool = .styles
                    showStylePad = true
                    styleSection = .palette
                case .stylesTexture:
                    tool = .styles
                    showStylePad = true
                    styleSection = .texture
                case .crop:
                    tool = .crop
                case .export:
                    tool = .styles
                    showExport = true
                case .adjustments, .none:
                    tool = .adjustments
                }
                activeEditorRequest = EditorLaunchRequest(
                    project: seedProject,
                    initialTool: tool,
                    openStylePadImmediately: showStylePad,
                    initialStyleSection: styleSection,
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
                // Main 3-destination pure Liquid Glass Capsule (zero opaque brown fills)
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
                                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                                    .symbolVariant(isSelected ? .fill : .none)

                                if !dynamicTypeSize.isAccessibilitySize {
                                    Text(tab.title)
                                        .font(typography.label)
                                        .fontWeight(isSelected ? .semibold : .medium)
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
                                        .fill(palette.glassSelectionFill)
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

                // Detached pure Liquid Glass quick-import orb
                PhotosPicker(selection: $quickPickerItem, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: metrics.dockHeight, height: metrics.dockHeight)
                        .contentShape(Circle())
                        .luminaGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Abrir foto da fototeca")
            }
        }
    }
}
