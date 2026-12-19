import SwiftUI
import PhotosUI
import LuminaEditShared

public struct EditorLaunchRequest: Identifiable, Equatable {
    public let id = UUID()
    public let project: ProjectDocument
    public let initialTool: EditorToolTab
    public let openStylePadImmediately: Bool
    public let initialStyleSection: StyleCustomizeSection
    public let forcePadDraggingImmediately: Bool
    public let forceTextureRulerImmediately: Bool
    public let openExportImmediately: Bool

    public init(
        project: ProjectDocument,
        initialTool: EditorToolTab = .styles,
        openStylePadImmediately: Bool = false,
        initialStyleSection: StyleCustomizeSection = .palette,
        forcePadDraggingImmediately: Bool = false,
        forceTextureRulerImmediately: Bool = false,
        openExportImmediately: Bool = false
    ) {
        self.project = project
        self.initialTool = initialTool
        self.openStylePadImmediately = openStylePadImmediately
        self.initialStyleSection = initialStyleSection
        self.forcePadDraggingImmediately = forcePadDraggingImmediately
        self.forceTextureRulerImmediately = forceTextureRulerImmediately
        self.openExportImmediately = openExportImmediately
    }
}

/// Root navigation shell featuring a clean, translucent native iOS 26+ Liquid Glass floating dock.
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
                forcePadDraggingOnAppear: request.forcePadDraggingImmediately,
                forceTextureRulerOnAppear: request.forceTextureRulerImmediately,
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
                if let doc = await PhotoIngestionService.importPickerItem(newItem, into: repository, suggestedTitle: "Foto da Fototeca") {
                    activeEditorRequest = EditorLaunchRequest(project: doc, initialTool: .styles)
                }
                quickPickerItem = nil
            }
        }
        .onAppear {
            if !didApplyInitialEditorLaunch && launchConfig.openEditorOnLaunch {
                didApplyInitialEditorLaunch = true
                activeEditorRequest = makeScenarioLaunchRequest(for: launchConfig.mockScenario)
            }
        }
    }

    private func makeScenarioLaunchRequest(for scenario: MockEditorScenario?) -> EditorLaunchRequest {
        var seedProject = repository.projects.first ?? repository.openOrCreateProject(
            title: "Cordilheira ao Poente",
            source: .mockAsset(id: "alpine_dusk")
        )

        switch scenario {
        case .stylesCarouselSubtons:
            // SUBTONS + DOURADO + PELE SUAVE
            var r = EditRecipe.neutral
            r.applyStyle(.gold)
            seedProject.recipe = r
            return EditorLaunchRequest(project: seedProject, initialTool: .styles)

        case .stylesCarouselAmbiente:
            // AMBIENTE + DRAMÁTICO + FILME
            var r = EditRecipe.neutral
            r.applyStyle(.dramatic)
            seedProject.recipe = r
            return EditorLaunchRequest(project: seedProject, initialTool: .styles)

        case .stylesPaletteIdle:
            // PALETA | TEXTURA + Pad 2D + `− |||||||| +`
            var r = EditRecipe.neutral
            r.applyStyle(.gold)
            seedProject.recipe = r
            return EditorLaunchRequest(
                project: seedProject,
                initialTool: .styles,
                openStylePadImmediately: true,
                initialStyleSection: .palette
            )

        case .stylesPaletteDragging:
            // `TOM 27   COR 14   PALETA 85` + expanded lens effect
            var r = EditRecipe.neutral
            r.applyStyle(.gold)
            r.styleTone = 27
            r.styleColor = 14
            r.stylePalette = 85
            seedProject.recipe = r
            return EditorLaunchRequest(
                project: seedProject,
                initialTool: .styles,
                openStylePadImmediately: true,
                initialStyleSection: .palette,
                forcePadDraggingImmediately: true
            )

        case .stylesTextureFilmGrain:
            // FILME + GRANULAR simultaneously active + mini bar aligned under FILME
            var r = EditRecipe.neutral
            r.applyStyle(.dramatic)
            r.applyTextureMode(.film)
            r.textureIntensity = 50
            r.isGrainEnabled = true
            seedProject.recipe = r
            return EditorLaunchRequest(
                project: seedProject,
                initialTool: .styles,
                openStylePadImmediately: true,
                initialStyleSection: .texture
            )

        case .stylesTextureRuler:
            // Large number `51` + full-width sliding horizontal ruler
            var r = EditRecipe.neutral
            r.applyStyle(.gold)
            r.applyTextureMode(.glow)
            r.textureIntensity = 51
            seedProject.recipe = r
            return EditorLaunchRequest(
                project: seedProject,
                initialTool: .styles,
                openStylePadImmediately: true,
                initialStyleSection: .texture,
                forceTextureRulerImmediately: true
            )

        case .crop:
            return EditorLaunchRequest(project: seedProject, initialTool: .crop)

        case .export:
            var r = EditRecipe.neutral
            r.applyStyle(.gold)
            seedProject.recipe = r
            return EditorLaunchRequest(
                project: seedProject,
                initialTool: .styles,
                openExportImmediately: true
            )

        case .adjustments, .none:
            return EditorLaunchRequest(project: seedProject, initialTool: .adjustments)
        }
    }

    private var floatingLiquidGlassDock: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let typography = theme.typography

        return LuminaGlassGroup(spacing: metrics.spacingSM) {
            HStack(spacing: metrics.spacingSM) {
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
                                    .font(typography.iconMedium)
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

                PhotosPicker(selection: $quickPickerItem, matching: .images, photoLibrary: .shared()) {
                    Image(systemName: "plus")
                        .font(typography.iconTexture)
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
