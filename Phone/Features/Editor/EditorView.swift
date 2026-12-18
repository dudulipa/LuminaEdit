import SwiftUI
import UIKit
import LuminaEditShared

/// Ergonomic one-handed photo editor with 60/120fps Metal viewport, true iOS 26 Liquid Glass chrome,
/// 3-tab dock (Estilos, Ajustes, Corte), hold-to-compare, and compact zero-OOM Export sheet.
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
    @State private var sourceCIImage: CIImage?
    @State private var isComparingOriginal = false
    @State private var showExportSheet = false
    @State private var transientHUDText: String?
    @State private var hudDismissTask: Task<Void, Never>?

    private let openExportOnAppear: Bool
    private let onDismiss: () -> Void
    @Namespace private var toolRailNamespace

    public init(
        project: ProjectDocument,
        initialTool: EditorToolTab = .styles,
        openStylePadOnAppear: Bool = false,
        initialStyleSection: StyleCustomizeSection = .palette,
        openExportOnAppear: Bool = false,
        onDismiss: @escaping () -> Void
    ) {
        self._project = State(initialValue: project)
        self._recipe = State(initialValue: project.recipe)
        self._history = State(initialValue: RecipeHistory(initial: project.recipe))
        self._selectedTool = State(initialValue: initialTool)
        self._isCustomizingStylePad = State(initialValue: openStylePadOnAppear)
        self._styleCustomizeSection = State(initialValue: initialStyleSection)
        self.openExportOnAppear = openExportOnAppear
        self.onDismiss = onDismiss
    }

    /// While in Crop mode, show full uncropped bounds beneath the interactive crop mask.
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
            topFloatingChrome
                .padding(.horizontal, metrics.spacingMD)
                .padding(.top, metrics.spacingXS)
                .padding(.bottom, metrics.spacingXS)

            // Center GPU Photo Viewport (60/120fps Metal) — unobstructed when idle
            ZStack {
                if let sourceCIImage {
                    MetalCanvasView(
                        sourceImage: sourceCIImage,
                        recipe: viewportRecipe,
                        applyGeometry: true,
                        backgroundColor: UIColor(palette.canvasViewport),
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
                } else {
                    ProgressView()
                        .tint(palette.accent)
                }

                // Transient HUD only when actively comparing original or triggering quick actions
                VStack {
                    if isComparingOriginal {
                        LuminaTelemetryBadge("ORIGINAL", emphasized: false, overPhoto: true)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    } else if let transientHUDText {
                        LuminaTelemetryBadge(transientHUDText, emphasized: false, overPhoto: true)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }
                    Spacer()
                }
                .padding(.top, metrics.spacingXS)
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.18), value: isComparingOriginal)
                .animation(.easeInOut(duration: 0.18), value: transientHUDText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, metrics.spacingXS)
            .background(palette.canvasViewport)

            // Compact Bottom Thumb Workspace
            bottomToolWorkspace
        }
        .background(palette.canvasViewport.ignoresSafeArea())
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(project: project, sourceImage: sourceCIImage, recipe: recipe)
                .environment(theme)
                .environment(photoService)
                .presentationDetents([.height(300)])
                .presentationDragIndicator(.visible)
        }
        .task {
            if let loaded = await photoService.loadFullResolutionCIImage(for: project.source) {
                sourceCIImage = loaded
            } else {
                sourceCIImage = MockDataSource.shared.ciImage(for: "alpine_dusk")
            }

            if openExportOnAppear {
                try? await Task.sleep(for: .milliseconds(700))
                showExportSheet = true
            }
        }
        .onDisappear {
            hudDismissTask?.cancel()
        }
    }

    // MARK: - Top Floating Liquid Glass Bar

    private var topFloatingChrome: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return LuminaGlassGroup(spacing: metrics.spacingXS) {
            HStack(spacing: metrics.spacingXS) {
                // Back & Save
                LuminaGlassIconOrb(systemName: "chevron.left", accessibilityLabel: "Voltar e salvar") {
                    persistCurrentProject()
                    onDismiss()
                }

                // Unified Undo / Redo Liquid Glass Capsule
                HStack(spacing: 0) {
                    Button {
                        Haptics.lightTap()
                        recipe = history.undo()
                        persistCurrentProject()
                        showTransientHUD("Desfeito")
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(history.canUndo ? palette.textPrimary : palette.textTertiary)
                            .frame(width: 40, height: metrics.touchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!history.canUndo)
                    .accessibilityLabel("Desfazer")

                    Rectangle()
                        .fill(palette.hairline)
                        .frame(width: metrics.hairline, height: 18)

                    Button {
                        Haptics.lightTap()
                        recipe = history.redo()
                        persistCurrentProject()
                        showTransientHUD("Refeito")
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(history.canRedo ? palette.textPrimary : palette.textTertiary)
                            .frame(width: 40, height: metrics.touchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!history.canRedo)
                    .accessibilityLabel("Refazer")
                }
                .luminaGlassCapsule(interactive: true)

                Spacer(minLength: 4)

                // Quick Reset Orb
                LuminaGlassIconOrb(
                    systemName: "arrow.counterclockwise",
                    accessibilityLabel: "Redefinir ajustes",
                    isDisabled: recipe.isIdentity
                ) {
                    recipe = .neutral
                    commitRecipeChange()
                    showTransientHUD("Ajustes redefinidos")
                }

                // Clean Export Pill
                if dynamicTypeSize.isAccessibilitySize {
                    LuminaGlassIconOrb(systemName: "square.and.arrow.up", accessibilityLabel: "Exportar", isActive: true) {
                        persistCurrentProject()
                        showExportSheet = true
                    }
                } else {
                    LuminaGlassPillButton("Exportar", systemName: "square.and.arrow.up", prominent: true) {
                        persistCurrentProject()
                        showExportSheet = true
                    }
                }
            }
        }
    }

    // MARK: - Bottom Ergonomic Thumb Tray + 3-Tab Liquid Glass Dock

    private var bottomToolWorkspace: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(spacing: 10) {
            // Active Tool Controls Tray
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
            .frame(height: trayHeight(for: selectedTool))
            .padding(.horizontal, metrics.spacingMD)
            .padding(.top, 10)
            .animation(.spring(response: 0.34, dampingFraction: 0.84), value: selectedTool)
            .animation(.spring(response: 0.34, dampingFraction: 0.84), value: isCustomizingStylePad)

            // 3-Tab Native Liquid Glass Dock (Estilos · Ajustes · Corte)
            LuminaGlassGroup(spacing: 8) {
                HStack(spacing: 6) {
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
                                Circle()
                                    .fill(isSelected ? palette.accent : Color.clear)
                                    .frame(width: 4, height: 4)

                                Image(systemName: tool.iconName)
                                    .font(.system(size: 14.5, weight: isSelected ? .semibold : .medium))

                                Text(tool.title)
                                    .font(theme.typography.micro)
                                    .fontWeight(isSelected ? .semibold : .medium)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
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
            .padding(.horizontal, metrics.spacingMD)
            .padding(.bottom, metrics.spacingSM)
        }
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: metrics.radiusLG,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: metrics.radiusLG,
                style: .continuous
            )
            .fill(palette.canvas.opacity(0.96))
            .overlay(alignment: .top) {
                UnevenRoundedRectangle(
                    topLeadingRadius: metrics.radiusLG,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: metrics.radiusLG,
                    style: .continuous
                )
                .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
            }
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func trayHeight(for tool: EditorToolTab) -> CGFloat {
        switch tool {
        case .styles:
            return isCustomizingStylePad ? 308 : 178
        case .adjustments:
            return 222
        case .crop:
            return 194
        }
    }

    // MARK: - History, Persistence & Transient HUD

    private func commitRecipeChange() {
        let clamped = recipe.clamped()
        recipe = clamped
        history.commit(clamped)
        persistCurrentProject()
    }

    private func persistCurrentProject() {
        project.recipe = recipe.clamped()
        repository.saveProject(project)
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
