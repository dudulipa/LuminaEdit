import SwiftUI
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

/// Root navigation. The native tab bar brings real Liquid Glass, safe-area insets and accessibility sizes for free.
public struct MainTabShell: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository

    let launchConfig: LaunchConfiguration

    @State private var selectedTab: RootTab
    @State private var activeEditorRequest: EditorLaunchRequest?
    @State private var didApplyInitialEditorLaunch = false

    public init(launchConfig: LaunchConfiguration) {
        self.launchConfig = launchConfig
        self._selectedTab = State(initialValue: launchConfig.initialTab)
    }

    public var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(RootTab.allCases) { tab in
                Tab(tab.title, systemImage: tab.iconName, value: tab) {
                    screen(for: tab)
                }
            }
        }
        .tint(theme.palette.textPrimary)
        .sensoryFeedback(.selection, trigger: selectedTab)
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
        .onAppear {
            if !didApplyInitialEditorLaunch && launchConfig.openEditorOnLaunch {
                didApplyInitialEditorLaunch = true
                activeEditorRequest = makeScenarioLaunchRequest(for: launchConfig.mockScenario)
            }
        }
    }

    @ViewBuilder
    private func screen(for tab: RootTab) -> some View {
        let open: (ProjectDocument) -> Void = { activeEditorRequest = EditorLaunchRequest(project: $0) }
        switch tab {
        case .home: HomeView(onOpenProject: open, onSwitchToDevice: { selectedTab = .device })
        case .device: DeviceGalleryView(onOpenProject: open)
        case .edits: EditsLibraryView(onOpenProject: open, onSwitchToDevice: { selectedTab = .device })
        }
    }

    /// CI screenshots only: the portrait shows skin and glow, the valley shows sky, clouds and foliage.
    private func makeScenarioLaunchRequest(for scenario: MockEditorScenario?) -> EditorLaunchRequest {
        func project(_ assetID: String, _ style: PhotographicStyleID, _ edit: (inout EditRecipe) -> Void = { _ in }) -> ProjectDocument {
            var project = repository.projects.first(where: { $0.source == .mockAsset(id: assetID) })
                ?? repository.openOrCreateProject(title: "Vale ao Meio-Dia", source: .mockAsset(id: assetID))
            project.recipe = .neutral
            project.recipe.applyStyle(style)
            edit(&project.recipe)
            return project
        }

        switch scenario {
        case .stylesCarouselSubtons:
            return EditorLaunchRequest(project: project("portrait_garden", .gold))
        case .stylesCarouselAmbiente:
            return EditorLaunchRequest(project: project("valley_noon", .dramatic))
        case .stylesPaletteIdle:
            return EditorLaunchRequest(project: project("portrait_garden", .gold), openStylePadImmediately: true)
        case .stylesPaletteDragging:
            return EditorLaunchRequest(
                project: project("valley_noon", .gold) {
                    $0.styleTone = 27
                    $0.styleColor = 14
                    $0.stylePalette = 85
                },
                openStylePadImmediately: true,
                forcePadDraggingImmediately: true
            )
        case .stylesTextureFilmGrain:
            return EditorLaunchRequest(
                project: project("valley_noon", .dramatic),
                openStylePadImmediately: true,
                initialStyleSection: .texture
            )
        case .stylesTextureRuler:
            return EditorLaunchRequest(
                project: project("portrait_garden", .roseGold) { $0.textureIntensity = 51 },
                openStylePadImmediately: true,
                initialStyleSection: .texture,
                forceTextureRulerImmediately: true
            )
        case .crop:
            return EditorLaunchRequest(
                project: project("valley_noon", .vibrant) {
                    $0.straightenAngle = -2.5
                    $0.cropRect = NormalizedRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84)
                },
                initialTool: .crop
            )
        case .export:
            return EditorLaunchRequest(project: project("portrait_garden", .gold), openExportImmediately: true)
        case .adjustments, .none:
            return EditorLaunchRequest(
                project: project("valley_noon", .natural) {
                    $0.exposure = 0.35
                    $0.contrast = 0.12
                    $0.highlights = -0.30
                },
                initialTool: .adjustments
            )
        }
    }
}
