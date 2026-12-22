import SwiftUI
import UIKit
import LuminaEditShared

/// Photo editor: Metal viewport between a two-row top bar and a fixed-height workspace (Estilos, Ajustar, Recortar).
public struct EditorView: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository

    @State private var project: ProjectDocument
    @State private var recipe: EditRecipe
    @State private var history: RecipeHistory
    @State private var selectedTool: EditorToolTab
    @State private var isCustomizingStylePad: Bool
    @State private var styleCustomizeSection: StyleCustomizeSection
    @State private var ingestedPayload: IngestedPhotoPayload?
    /// ~1500 px bitmap of the photo, prepared off the main thread. Export still reads the full-size payload.
    @State private var viewportImage: CIImage?
    @State private var semanticMasks: SemanticMaskSet?
    @State private var isComparingOriginal = false
    @State private var showExportSheet = false
    @State private var showLiveHistogram = false
    @State private var histogramData: RGBHistogramData = .empty
    @State private var transientHUDText: String?
    @State private var hudDismissTask: Task<Void, Never>?
    @State private var persistTask: Task<Void, Never>?
    /// The photo could not be loaded: show a message instead of silently editing a sample landscape.
    @State private var photoLoadFailed = false
    /// Last version the user kept (as stored when the editor opened, or the one confirmed with OK).
    /// Edits auto-save while editing, so `Cancelar` restores this version.
    @State private var confirmedRecipe: EditRecipe?
    @State private var hasUnconfirmedSaves = false

    private let initialRecipeSnapshot: EditRecipe
    private let forcePadDraggingOnAppear: Bool
    private let forceTextureRulerOnAppear: Bool
    private let openExportOnAppear: Bool
    private let onDismiss: () -> Void
    @Namespace private var toolRailNamespace

    public init(
        project: ProjectDocument,
        initialTool: EditorToolTab = .styles,
        openStylePadOnAppear: Bool = false,
        initialStyleSection: StyleCustomizeSection = .palette,
        forcePadDraggingOnAppear: Bool = false,
        forceTextureRulerOnAppear: Bool = false,
        openExportOnAppear: Bool = false,
        onDismiss: @escaping () -> Void
    ) {
        self._project = State(initialValue: project)
        self._recipe = State(initialValue: project.recipe)
        self._history = State(initialValue: RecipeHistory(initial: project.recipe))
        self._selectedTool = State(initialValue: initialTool)
        self._isCustomizingStylePad = State(initialValue: openStylePadOnAppear)
        self._styleCustomizeSection = State(initialValue: initialStyleSection)
        self.initialRecipeSnapshot = project.recipe
        self.forcePadDraggingOnAppear = forcePadDraggingOnAppear
        self.forceTextureRulerOnAppear = forceTextureRulerOnAppear
        self.openExportOnAppear = openExportOnAppear
        self.onDismiss = onDismiss
    }

    private var isInStyleCustomizeMode: Bool {
        selectedTool == .styles && isCustomizingStylePad
    }

    private var hasStyleCustomizationToReset: Bool {
        let p = recipe.styleID.profile
        return abs(recipe.styleTone - p.defaultTone) > 0.5
            || (!p.isMonochrome && abs(recipe.styleColor - p.defaultColor) > 0.5)
            || abs(recipe.stylePalette - p.defaultPaletteIntensity) > 0.5
            || recipe.textureMode != p.defaultTextureMode
            || abs(recipe.textureIntensity - p.defaultTextureIntensity) > 0.5
            || recipe.isGrainEnabled != p.defaultGrainEnabled
    }

    private var headerToolTitle: String {
        switch selectedTool {
        case .styles: return "ESTILOS"
        case .adjustments: return "AJUSTAR"
        case .crop: return "RECORTAR"
        }
    }

    private var viewportRecipe: EditRecipe {
        guard selectedTool == .crop else { return recipe }
        var uncropped = recipe
        uncropped.cropRect = .full
        return uncropped
    }

    private var effectiveImageAspectRatio: CGFloat {
        let baseW = viewportImage?.extent.width ?? CGFloat(project.pixelWidth)
        let baseH = viewportImage?.extent.height ?? CGFloat(project.pixelHeight)
        let swapped = (recipe.quarterTurns % 2 == 1)
        let w = swapped ? baseH : baseW
        let h = swapped ? baseW : baseH
        return max(w / max(h, 1), 0.1)
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(spacing: 0) {
            // Fixed-height top header container so transitioning Carousel <-> Personalizar NEVER jumps the photo
            editorHeader
                .frame(height: metrics.editorHeaderHeight)
                .padding(.horizontal, metrics.spacingMD)
                .padding(.top, 2)
                .zIndex(1) // the glass shadow falls over the viewport instead of being cut at its edge

            // Center GPU Photo Viewport (60/120fps EDR Metal)
            ZStack {
                if let viewportImage {
                    MetalCanvasView(
                        sourceImage: viewportImage,
                        semanticMasks: semanticMasks,
                        recipe: viewportRecipe,
                        applyGeometry: true,
                        enableHDR: ingestedPayload?.isHDR ?? false,
                        backgroundColor: UIColor(palette.canvasViewport),
                        allowsZoom: selectedTool != .crop,
                        isComparingOriginal: $isComparingOriginal
                    )
                    .overlay {
                        if selectedTool == .crop && !isComparingOriginal {
                            CropOverlayView(
                                imageAspectRatio: effectiveImageAspectRatio,
                                recipe: $recipe,
                                onCommit: commitRecipeChange
                            )
                        }
                    }
                } else if photoLoadFailed {
                    VStack(spacing: metrics.spacingSM) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(theme.typography.iconMedium)
                            .foregroundStyle(palette.textSecondary)
                        Text("Não foi possível abrir esta foto.")
                            .font(theme.typography.bodyEmphasized)
                            .foregroundStyle(palette.textPrimary)
                        Text("Ela pode ter sido apagada ou ainda estar baixando do iCloud. Toque em Cancelar e tente de novo.")
                            .font(theme.typography.label)
                            .foregroundStyle(palette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, metrics.spacingLG)
                } else {
                    ProgressView()
                        .tint(palette.accent)
                }

                // Discreet diagnostic Apple capture badge, live RGB histogram, and transient HUD
                VStack(spacing: metrics.spacingXS) {
                    HStack(alignment: .top) {
                        if let capturedInfo = ingestedPayload?.capturedStyleInfo,
                           !isComparingOriginal,
                           !isInStyleCustomizeMode {
                            LuminaPhotoBadge(capturedInfo.diagnosticBadgeText)
                                .transition(.opacity)
                        }
                        Spacer()
                        if showLiveHistogram && histogramData.binCount > 1 {
                            LiveHistogramView(histogram: histogramData)
                                .transition(.scale(scale: 0.92).combined(with: .opacity))
                        }
                    }

                    if isComparingOriginal {
                        LuminaPhotoBadge("ORIGINAL")
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    } else if let transientHUDText {
                        LuminaPhotoBadge(transientHUDText)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }

                    Spacer()
                }
                .padding(.horizontal, metrics.spacingSM)
                .padding(.top, metrics.spacingXS)
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.18), value: isComparingOriginal)
                .animation(.easeInOut(duration: 0.18), value: transientHUDText)
                .animation(.easeInOut(duration: 0.20), value: showLiveHistogram)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.canvasViewport)

            // Fixed-height Bottom Thumb Workspace (zero photo jump across Carousel, Personalizar, Paleta, Textura, Ruler)
            bottomToolWorkspace
        }
        .background(palette.canvasViewport.ignoresSafeArea())
        // The bars have a fixed height by design; above this size labels are reachable through the large content viewer
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Photos hides the status bar while editing; with it visible, time/battery sat on top of Cancelar/OK and ate the taps
        .statusBarHidden(true)
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(project: project, payload: ingestedPayload, recipe: recipe)
                .environment(theme)
                .environment(photoService)
                .presentationDetents([.height(308)])
                .presentationDragIndicator(.visible)
        }
        .task {
            if confirmedRecipe == nil {
                confirmedRecipe = repository.projects.first(where: { $0.id == project.id })?.recipe ?? initialRecipeSnapshot
            }
            if let loaded = await photoService.loadIngestedPayload(for: project.source) {
                ingestedPayload = loaded
            } else {
                // Never substitute a sample photo: the user could edit and save the wrong image.
                photoLoadFailed = true
            }

            if let payload = ingestedPayload {
                viewportImage = await ImagePipeline.shared.makeViewportImageAsync(from: payload.ciImage)
                // Once per photo, in the background: the picture is already on screen while this runs
                semanticMasks = await SemanticMaskEngine.shared.resolveMasks(for: payload, cacheKey: project.id.uuidString)
            }

            if openExportOnAppear && ingestedPayload != nil {
                try? await Task.sleep(for: .milliseconds(700))
                showExportSheet = true
            }
        }
        .task(id: showLiveHistogram) {
            // Refreshes at a steady pace while visible instead of once per slider tick on the main thread
            var lastRecipe: EditRecipe?
            while showLiveHistogram, !Task.isCancelled {
                if let viewportImage, lastRecipe != viewportRecipe {
                    let current = viewportRecipe
                    histogramData = await ImagePipeline.shared.computeRGBHistogramAsync(source: viewportImage, recipe: current, masks: semanticMasks)
                    lastRecipe = current
                }
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
        .onDisappear {
            hudDismissTask?.cancel()
            if persistTask != nil {
                persistCurrentProject()
            }
        }
    }

    // MARK: - Top Bar

    /// Two fixed rows in every state, so nothing here can move the photo.
    private var editorHeader: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(spacing: metrics.spacingXS) {
            ZStack {
                Text(headerToolTitle)
                    .font(theme.typography.editorHeaderTitle)
                    .tracking(metrics.labelTracking)
                    .foregroundStyle(palette.textPrimary)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)

                if isInStyleCustomizeMode {
                    customizeHeaderRow
                        .transition(.opacity)
                } else {
                    mainHeaderRow
                        .transition(.opacity)
                }
            }
            .frame(height: metrics.editorControlSize)

            ZStack {
                if isInStyleCustomizeMode {
                    Text(recipe.combinedDisplayTitle)
                        .font(theme.typography.styleCombinedTitle)
                        .tracking(metrics.labelTracking)
                        .foregroundStyle(palette.textSecondary)
                        .contentTransition(.numericText())
                        .transition(.opacity)
                } else {
                    if selectedTool == .styles, let family = recipe.styleID.familyBadgeTitle {
                        Text(family)
                            .font(theme.typography.familyBadge)
                            .tracking(metrics.labelTracking)
                            .foregroundStyle(palette.textSecondary)
                            .contentTransition(.numericText())
                            .padding(.horizontal, metrics.spacingSM)
                            .frame(height: 24)
                            .luminaGlassCapsule()
                            .transition(.opacity)
                    }
                    historyAndToolsRow
                        .transition(.opacity)
                }
            }
            .frame(height: metrics.editorControlSize)
        }
        .animation(.easeInOut(duration: 0.22), value: isInStyleCustomizeMode)
        .animation(.easeInOut(duration: 0.20), value: recipe.styleID.familyBadgeTitle)
    }

    private var mainHeaderRow: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return HStack {
            Button {
                Haptics.lightTap()
                discardUnconfirmedEdits()
                onDismiss()
            } label: {
                Text("Cancelar")
                    .font(theme.typography.label)
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, metrics.spacingMD)
                    .frame(height: metrics.editorControlSize)
                    .contentShape(Capsule())
                    .luminaGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancelar edição")

            Spacer()

            Button {
                Haptics.mediumTap()
                persistCurrentProject()
                confirmedRecipe = project.recipe
                hasUnconfirmedSaves = false
                showExportSheet = true
            } label: {
                Text("OK")
                    .font(theme.typography.label)
                    .foregroundStyle(palette.confirmPillText)
                    .padding(.horizontal, metrics.spacingLG)
                    .frame(height: metrics.editorControlSize)
                    .background(palette.confirmPillFill, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(ingestedPayload == nil)
            .opacity(ingestedPayload == nil ? metrics.disabledOpacity : 1)
            .accessibilityLabel("OK e exportar")
        }
    }

    private var historyAndToolsRow: some View {
        let metrics = theme.metrics

        return GlassEffectContainer(spacing: metrics.spacingXXS) {
            HStack(spacing: metrics.spacingXS) {
                HStack(spacing: 0) {
                    historyButton("arrow.uturn.backward", "Desfazer", isEnabled: history.canUndo) {
                        recipe = history.undo()
                        showTransientHUD("Desfeito")
                    }
                    historyButton("arrow.uturn.forward", "Refazer", isEnabled: history.canRedo) {
                        recipe = history.redo()
                        showTransientHUD("Refeito")
                    }
                }
                .luminaGlassCapsule(interactive: true)

                Spacer()

                LuminaGlassIconOrb(
                    systemName: "chart.bar.xaxis",
                    accessibilityLabel: "Histograma",
                    size: metrics.editorControlSize,
                    isActive: showLiveHistogram
                ) {
                    withAnimation(.snappy(duration: 0.26)) {
                        showLiveHistogram.toggle()
                    }
                }
                .accessibilityAddTraits(showLiveHistogram ? .isSelected : [])

                LuminaGlassIconOrb(
                    systemName: "arrow.counterclockwise",
                    accessibilityLabel: "Redefinir todos os ajustes",
                    size: metrics.editorControlSize,
                    isDisabled: recipe.isIdentity
                ) {
                    recipe = .neutral
                    commitRecipeChange()
                    showTransientHUD("Redefinido")
                }
            }
        }
    }

    private func historyButton(_ icon: String, _ label: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        let metrics = theme.metrics
        return Button {
            Haptics.lightTap()
            action()
            persistCurrentProject()
        } label: {
            Image(systemName: icon)
                .font(theme.typography.iconMedium)
                .foregroundStyle(theme.palette.textPrimary)
                .opacity(isEnabled ? 1 : metrics.disabledOpacity)
                .frame(width: metrics.touchTarget, height: metrics.editorControlSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    /// `PERSONALIZAR`: back to the carousel, reset this style only.
    private var customizeHeaderRow: some View {
        let metrics = theme.metrics

        return HStack {
            LuminaGlassIconOrb(systemName: "chevron.left", accessibilityLabel: "Voltar para os estilos", size: metrics.editorControlSize) {
                isCustomizingStylePad = false
            }
            Spacer()
            LuminaGlassIconOrb(
                systemName: "arrow.counterclockwise",
                accessibilityLabel: "Redefinir personalização do estilo",
                size: metrics.editorControlSize,
                isDisabled: !hasStyleCustomizationToReset
            ) {
                withAnimation(.snappy(duration: 0.28)) {
                    recipe.resetStyleCustomization()
                }
                commitRecipeChange()
            }
        }
    }

    // MARK: - Bottom Workspace

    /// Same height for every tool, PERSONALIZAR included, so the photo never moves.
    private var bottomToolWorkspace: some View {
        let metrics = theme.metrics

        return VStack(spacing: metrics.spacingXS) {
            Group {
                switch selectedTool {
                case .styles:
                    StylesPad2DView(
                        sourceImage: viewportImage,
                        semanticMasks: semanticMasks,
                        sourceCacheKey: project.id.uuidString,
                        recipe: $recipe,
                        isCustomizingPad: $isCustomizingStylePad,
                        customizeSection: $styleCustomizeSection,
                        initialForcePadDragging: forcePadDraggingOnAppear,
                        initialForceTextureRuler: forceTextureRulerOnAppear,
                        onCommit: commitRecipeChange
                    )
                case .adjustments:
                    AdjustmentsSheet(recipe: $recipe, onCommit: commitRecipeChange)
                case .crop:
                    CropControlsTray(
                        imageAspectRatio: effectiveImageAspectRatio,
                        recipe: $recipe,
                        onCommit: commitRecipeChange
                    )
                }
            }
            .padding(.horizontal, metrics.spacingMD)
            .frame(maxHeight: .infinity)

            if !isInStyleCustomizeMode {
                toolDock
                    .padding(.horizontal, metrics.spacingXL)
                    .transition(.opacity)
            }
        }
        .padding(.top, metrics.spacingXS)
        .frame(height: metrics.editorWorkspaceHeight)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: isInStyleCustomizeMode)
    }

    private var toolDock: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return HStack(spacing: metrics.spacingXXS) {
            ForEach(EditorToolTab.allCases) { tool in
                let isSelected = selectedTool == tool
                Button {
                    guard !isSelected else { return }
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.26)) {
                        selectedTool = tool
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tool.iconName)
                            .font(theme.typography.iconMedium)
                        Text(tool.title)
                            .font(theme.typography.orbLabel)
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: metrics.touchTarget)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(palette.glassSelectionFill)
                                .matchedGeometryEffect(id: "editorToolPill", in: toolRailNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityShowsLargeContentViewer {
                    Label(tool.title, systemImage: tool.iconName)
                }
            }
        }
        .padding(metrics.spacingXXS)
        .luminaGlassCapsule(interactive: true)
    }

    // MARK: - History, Persistence & Transient HUD

    private func commitRecipeChange() {
        let clamped = recipe.clamped()
        recipe = clamped
        history.commit(clamped)
        // Saving re-publishes `repository.projects`, which makes Home / Edições re-render every thumbnail;
        // swiping the carousel commits on every style that passes the center, so save once it settles.
        persistTask?.cancel()
        persistTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            persistCurrentProject()
        }
    }

    private func persistCurrentProject() {
        persistTask?.cancel()
        persistTask = nil
        project.recipe = recipe.clamped()
        repository.saveProject(project)
        hasUnconfirmedSaves = true
    }

    /// `Cancelar`: drop the pending auto-save and put back the version the user last kept.
    private func discardUnconfirmedEdits() {
        persistTask?.cancel()
        persistTask = nil
        guard hasUnconfirmedSaves, let confirmedRecipe else { return }
        project.recipe = confirmedRecipe
        repository.saveProject(project)
        hasUnconfirmedSaves = false
    }

    private func showTransientHUD(_ text: String) {
        hudDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) {
            transientHUDText = text
        }
        hudDismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.22)) {
                transientHUDText = nil
            }
        }
    }
}
