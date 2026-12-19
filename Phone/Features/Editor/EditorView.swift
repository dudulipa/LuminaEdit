import SwiftUI
import UIKit
import LuminaEditShared

/// Full-fidelity Photographic Styles 3 (iPhone 18 Pro / iOS 27) photo editor:
/// - 60/120fps EDR Metal viewport with 3-level semantic masking and hold-to-compare
/// - Matching top header transitions (`Cancelar / OK` + `Undo/Redo · ESTILOS · SUBTONS/AMBIENTE` <-> `< · ESTILOS · ↺`)
/// - Fixed-height bottom workspace so the photo NEVER jumps vertically between Carousel, Personalizar, Paleta, Textura, or Ruler
/// - Lean 3-tab Liquid Glass dock (`Estilos`, `Ajustar`, `Recortar`)
/// - Optional live `CIAreaHistogram` RGB histogram and diagnostic Apple capture badge
public struct EditorView: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var project: ProjectDocument
    @State private var recipe: EditRecipe
    @State private var history: RecipeHistory
    @State private var selectedTool: EditorToolTab
    @State private var isCustomizingStylePad: Bool
    @State private var styleCustomizeSection: StyleCustomizeSection
    @State private var ingestedPayload: IngestedPhotoPayload?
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

    private var sourceCIImage: CIImage? {
        ingestedPayload?.ciImage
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
        let baseW = sourceCIImage?.extent.width ?? CGFloat(project.pixelWidth)
        let baseH = sourceCIImage?.extent.height ?? CGFloat(project.pixelHeight)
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
            editorHeaderContainer
                .frame(height: metrics.editorHeaderHeight)
                .padding(.horizontal, metrics.spacingMD)
                .padding(.top, 2)

            // Center GPU Photo Viewport (60/120fps EDR Metal)
            ZStack {
                if let sourceCIImage {
                    MetalCanvasView(
                        sourceImage: sourceCIImage,
                        semanticMasks: semanticMasks,
                        recipe: viewportRecipe,
                        applyGeometry: true,
                        enableHDR: ingestedPayload?.isHDR ?? false,
                        backgroundColor: UIColor(palette.canvasViewport),
                        isComparingOriginal: $isComparingOriginal,
                        onRenderedImageUpdated: { rendered in
                            if showLiveHistogram {
                                histogramData = ImagePipeline.shared.computeRGBHistogram(for: rendered)
                            }
                        }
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
                            LuminaTelemetryBadge(capturedInfo.diagnosticBadgeText, emphasized: false, overPhoto: true)
                                .transition(.opacity)
                        }
                        Spacer()
                        if showLiveHistogram && histogramData.binCount > 1 {
                            LiveHistogramView(histogram: histogramData)
                                .transition(.scale(scale: 0.92).combined(with: .opacity))
                        }
                    }

                    if isComparingOriginal {
                        LuminaTelemetryBadge("ORIGINAL", emphasized: false, overPhoto: true)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    } else if let transientHUDText {
                        LuminaTelemetryBadge(transientHUDText, emphasized: false, overPhoto: true)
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
                // Resolve 3-level semantic masks in background without blocking first frame
                let cacheKey = project.id.uuidString
                Task {
                    let masks = await SemanticMaskEngine.shared.resolveMasks(
                        for: payload,
                        cacheKey: cacheKey,
                        quality: .preview
                    )
                    semanticMasks = masks
                }
            }

            if openExportOnAppear && ingestedPayload != nil {
                try? await Task.sleep(for: .milliseconds(700))
                showExportSheet = true
            }
        }
        .onChange(of: showLiveHistogram) { _, enabled in
            if enabled, let sourceCIImage {
                let proxy = ImagePipeline.shared.makePreviewProxy(from: sourceCIImage, maxLongEdge: 320)
                let rendered = ImagePipeline.shared.renderCIImage(
                    source: proxy,
                    recipe: viewportRecipe,
                    masks: nil,
                    applyGeometry: true,
                    includeMetalPost: true
                )
                histogramData = ImagePipeline.shared.computeRGBHistogram(for: rendered)
            }
        }
        .onDisappear {
            hudDismissTask?.cancel()
            if persistTask != nil {
                persistCurrentProject()
            }
        }
    }

    // MARK: - Top Header Container (Exact iOS 27 Transitions)

    private var editorHeaderContainer: some View {
        ZStack {
            if isInStyleCustomizeMode {
                customizeStyleTopHeader
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                standardEditorTopHeader
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: isInStyleCustomizeMode)
    }

    /// State A Header:
    /// Row 1: `Cancelar` (Liquid Glass capsule) ... `OK` (highlighted yellow/gold capsule)
    /// Row 2: Undo/Redo unified glass capsule ... `ESTILOS` ... Histogram & Reset glass orbs
    /// Row 3: Dynamic Family Badge (`SUBTONS` / `AMBIENTE`, fades out smoothly on `PADRÃO`)
    private var standardEditorTopHeader: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let familyBadge = (selectedTool == .styles) ? recipe.styleID.familyBadgeTitle : nil
        let isPhotoReady = ingestedPayload != nil
        let isOKActive = isPhotoReady && (!recipe.isIdentity || (recipe != initialRecipeSnapshot))

        return VStack(spacing: 6) {
            // Row 1: Cancelar & OK / Exportar
            LuminaGlassGroup(spacing: metrics.spacingXS) {
                HStack {
                    Button {
                        Haptics.lightTap()
                        discardUnconfirmedEdits()
                        onDismiss()
                    } label: {
                        Text("Cancelar")
                            .font(theme.typography.label)
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, metrics.spacingMD)
                            .frame(height: 36)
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
                        Text(dynamicTypeSize.isAccessibilitySize ? "OK" : "OK")
                            .font(theme.typography.label)
                            .foregroundStyle(isOKActive ? palette.confirmPillText : palette.textTertiary)
                            .padding(.horizontal, 20)
                            .frame(height: 36)
                            .background(
                                Capsule().fill(isOKActive ? palette.confirmPillFill : palette.confirmPillDisabledFill)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isPhotoReady)
                    .accessibilityLabel("OK e Exportar")
                }
            }

            // Row 2: Undo/Redo capsule (left) · ESTILOS (center) · Histogram & Reset orbs (right)
            LuminaGlassGroup(spacing: metrics.spacingXS) {
                ZStack {
                    Text(headerToolTitle)
                        .font(theme.typography.editorHeaderTitle)
                        .tracking(1.0)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)

                    HStack(spacing: metrics.spacingXS) {
                        // Unified Undo / Redo Liquid Glass Capsule
                        HStack(spacing: 0) {
                            Button {
                                Haptics.lightTap()
                                recipe = history.undo()
                                persistCurrentProject()
                                showTransientHUD("Desfeito")
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(theme.typography.iconMedium)
                                    .foregroundStyle(history.canUndo ? palette.textPrimary : palette.textTertiary)
                                    .frame(width: 38, height: 36)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!history.canUndo)
                            .accessibilityLabel("Desfazer")

                            Rectangle()
                                .fill(palette.hairline)
                                .frame(width: metrics.hairline, height: 16)

                            Button {
                                Haptics.lightTap()
                                recipe = history.redo()
                                persistCurrentProject()
                                showTransientHUD("Refeito")
                            } label: {
                                Image(systemName: "arrow.uturn.forward")
                                    .font(theme.typography.iconMedium)
                                    .foregroundStyle(history.canRedo ? palette.textPrimary : palette.textTertiary)
                                    .frame(width: 38, height: 36)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!history.canRedo)
                            .accessibilityLabel("Refazer")
                        }
                        .luminaGlassCapsule(interactive: true)

                        Spacer()

                        // Live RGB Histogram toggle orb
                        Button {
                            Haptics.lightTap()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                showLiveHistogram.toggle()
                            }
                        } label: {
                            Image(systemName: "chart.bar.xaxis")
                                .font(theme.typography.iconSmall)
                                .foregroundStyle(showLiveHistogram ? palette.accent : palette.textPrimary)
                                .frame(width: 36, height: 36)
                                .contentShape(Circle())
                                .luminaGlass(in: Circle(), interactive: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Alternar histograma ao vivo")

                        // Reset all edits orb
                        Button {
                            Haptics.detent()
                            recipe = .neutral
                            commitRecipeChange()
                            showTransientHUD("Redefinido")
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(theme.typography.iconSmall)
                                .foregroundStyle(recipe.isIdentity ? palette.textTertiary : palette.textPrimary)
                                .frame(width: 36, height: 36)
                                .contentShape(Circle())
                                .luminaGlass(in: Circle(), interactive: !recipe.isIdentity)
                        }
                        .buttonStyle(.plain)
                        .disabled(recipe.isIdentity)
                        .accessibilityLabel("Redefinir ajustes")
                    }
                }
            }

            // Row 3: Dynamic Family Badge (`SUBTONS` / `AMBIENTE`, fades out smoothly on `PADRÃO`)
            ZStack {
                if let familyBadge {
                    Text(familyBadge)
                        .font(theme.typography.familyBadge)
                        .tracking(0.8)
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(palette.familyBadgeFill))
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }
            .frame(height: 22)
            .animation(.easeInOut(duration: 0.20), value: familyBadge)
        }
    }

    /// State B Header (`PERSONALIZAR` — matches video 00:22–00:30):
    /// `<` (back to carousel) left · `ESTILOS` center · `↺` (reset current style customization) right.
    private var customizeStyleTopHeader: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return LuminaGlassGroup(spacing: metrics.spacingXS) {
            ZStack {
                Text("ESTILOS")
                    .font(theme.typography.editorHeaderTitle)
                    .tracking(1.0)
                    .foregroundStyle(palette.textSecondary)

                HStack {
                    Button {
                        Haptics.lightTap()
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                            isCustomizingStylePad = false
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(theme.typography.iconOrb)
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                            .luminaGlass(in: Circle(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Voltar para o carrossel de estilos")

                    Spacer()

                    Button {
                        Haptics.detent()
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                            recipe.resetStyleCustomization()
                        }
                        commitRecipeChange()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(theme.typography.iconMedium)
                            .foregroundStyle(hasStyleCustomizationToReset ? palette.textPrimary : palette.textTertiary)
                            .frame(width: 40, height: 40)
                            .contentShape(Circle())
                            .luminaGlass(in: Circle(), interactive: hasStyleCustomizationToReset)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasStyleCustomizationToReset)
                    .accessibilityLabel("Redefinir personalização do estilo")
                }
            }
        }
    }

    // MARK: - Bottom Fixed-Height Thumb Workspace + 3-Tab Liquid Glass Dock

    private var bottomToolWorkspace: some View {
        let metrics = theme.metrics

        return VStack(spacing: 0) {
            if isInStyleCustomizeMode {
                // State B (`PERSONALIZAR`): occupies full fixed bottom height cleanly without bottom dock (matches video 00:16–00:30)
                StylesPad2DView(
                    sourceImage: sourceCIImage,
                    sourceCacheKey: project.id.uuidString,
                    recipe: $recipe,
                    isCustomizingPad: $isCustomizingStylePad,
                    customizeSection: $styleCustomizeSection,
                    initialForcePadDragging: forcePadDraggingOnAppear,
                    initialForceTextureRuler: forceTextureRulerOnAppear,
                    onCommit: commitRecipeChange
                )
                .padding(.horizontal, metrics.spacingMD)
                .padding(.top, 10)
                .padding(.bottom, metrics.spacingXS)
                .frame(height: metrics.editorStylesWorkspaceHeight, alignment: .top)
            } else {
                // State A (`Estilos` Carrossel / `Ajustar` / `Recortar`) + 3-Tab Liquid Glass Dock
                VStack(spacing: 12) {
                    Group {
                        switch selectedTool {
                        case .styles:
                            StylesPad2DView(
                                sourceImage: sourceCIImage,
                                sourceCacheKey: project.id.uuidString,
                                recipe: $recipe,
                                isCustomizingPad: $isCustomizingStylePad,
                                customizeSection: $styleCustomizeSection,
                                onCommit: commitRecipeChange
                            )
                            .padding(.top, 10)

                        case .adjustments:
                            AdjustmentsSheet(recipe: $recipe, onCommit: commitRecipeChange)
                                .padding(.top, 8)

                        case .crop:
                            CropControlsTray(
                                imageAspectRatio: effectiveImageAspectRatio,
                                recipe: $recipe,
                                onCommit: commitRecipeChange
                            )
                            .padding(.top, 8)
                        }
                    }
                    .padding(.horizontal, metrics.spacingMD)
                    .frame(maxHeight: .infinity, alignment: .top)

                    // 3-Tab Native Liquid Glass Dock (`Estilos` · `Ajustar` · `Recortar`)
                    bottomThreeTabDock
                        .padding(.horizontal, metrics.spacingXL)
                        .padding(.bottom, metrics.spacingSM)
                }
                .frame(height: metrics.editorStylesWorkspaceHeight)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: isInStyleCustomizeMode)
        .animation(.spring(response: 0.30, dampingFraction: 0.84), value: selectedTool)
    }

    private var bottomThreeTabDock: some View {
        let palette = theme.palette

        return LuminaGlassGroup(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(EditorToolTab.allCases) { tool in
                    let isSelected = (selectedTool == tool)
                    Button {
                        Haptics.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            if tool != .styles {
                                isCustomizingStylePad = false
                            }
                            selectedTool = tool
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tool.iconName)
                                .font(theme.typography.iconMedium)

                            Text(tool.title)
                                .font(theme.typography.micro)
                                .fontWeight(isSelected ? .semibold : .medium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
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
                }
            }
            .padding(4)
            .luminaGlassCapsule(interactive: true)
        }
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
