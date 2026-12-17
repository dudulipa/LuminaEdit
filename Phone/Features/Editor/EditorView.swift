import SwiftUI
import UIKit
import LuminaEditShared

/// Ergonomic one-handed darkroom editor with live 60/120fps Metal viewport, Undo/Redo,
/// hold-for-Before/After, Adjustments, Photographic Styles 3 2D Pad, Universal Presets, Crop, and Export.
public struct EditorView: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var project: ProjectDocument
    @State private var recipe: EditRecipe
    @State private var history: RecipeHistory
    @State private var selectedTool: EditorToolTab
    @State private var sourceCIImage: CIImage?
    @State private var isComparingOriginal = false
    @State private var showExportSheet = false

    private let openExportOnAppear: Bool
    private let onDismiss: () -> Void
    @Namespace private var toolRailNamespace

    public init(
        project: ProjectDocument,
        initialTool: EditorToolTab = .adjustments,
        openExportOnAppear: Bool = false,
        onDismiss: @escaping () -> Void
    ) {
        self._project = State(initialValue: project)
        self._recipe = State(initialValue: project.recipe)
        self._history = State(initialValue: RecipeHistory(initial: project.recipe))
        self._selectedTool = State(initialValue: initialTool)
        self.openExportOnAppear = openExportOnAppear
        self.onDismiss = onDismiss
    }

    /// Recipe passed to `MetalCanvasView`: while in Crop mode we keep full uncropped bounds visible
    /// under the interactive viewfinder mask so the user can freely expand or pan the crop frame.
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

            // Center GPU Photo Viewport (60/120fps Metal)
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

                // Minimalist viewfinder status pills overlaid cleanly at top of canvas
                VStack {
                    if isComparingOriginal {
                        LuminaTelemetryBadge("ORIGINAL", emphasized: true, overPhoto: true)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                    } else if let firstTag = recipe.summaryTags.first {
                        LuminaTelemetryBadge(recipe.summaryTags.prefix(2).joined(separator: " · "), overPhoto: true)
                    }
                    Spacer()
                }
                .padding(.top, metrics.spacingXS)
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.16), value: isComparingOriginal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, metrics.spacingXS)
            .background(palette.canvasViewport)

            // Bottom One-Handed Ergonomic Thumb Zone
            bottomToolWorkspace
        }
        .background(palette.canvasViewport.ignoresSafeArea())
        .sheet(isPresented: $showExportSheet) {
            ExportSheet(project: project, sourceImage: sourceCIImage, recipe: recipe)
                .environment(theme)
                .environment(photoService)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .task {
            if let loaded = await photoService.loadFullResolutionCIImage(for: project.source) {
                sourceCIImage = loaded
            } else {
                sourceCIImage = MockDataSource.shared.ciImage(for: "alpine_dusk")
            }

            if openExportOnAppear {
                showExportSheet = true
            }
        }
    }

    // MARK: - Top Floating Liquid Glass Bar

    private var topFloatingChrome: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return LuminaGlassGroup(spacing: metrics.spacingXS) {
            HStack(spacing: metrics.spacingXS) {
                // Dismiss & Save
                LuminaGlassIconOrb(systemName: "chevron.left", accessibilityLabel: "Voltar e salvar") {
                    persistCurrentProject()
                    onDismiss()
                }

                // Unified Undo / Redo Glass Capsule
                HStack(spacing: 0) {
                    Button {
                        Haptics.lightTap()
                        recipe = history.undo()
                        persistCurrentProject()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(theme.typography.label)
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
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                            .font(theme.typography.label)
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
                }

                // Prominent Tungsten Export Pill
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

    // MARK: - Bottom Ergonomic Thumb Tray + Tool Switcher

    private var bottomToolWorkspace: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(spacing: metrics.spacingSM) {
            // Active Tool Controls Tray
            Group {
                switch selectedTool {
                case .adjustments:
                    AdjustmentsSheet(recipe: $recipe, onCommit: commitRecipeChange)

                case .styles:
                    StylesPad2DView(recipe: $recipe, onCommit: commitRecipeChange)

                case .presets:
                    PresetsSheet(sourceImage: sourceCIImage, recipe: $recipe, onCommit: commitRecipeChange)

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
            .padding(.top, metrics.spacingSM)

            // Floating Liquid Glass Tool Switcher Rail
            HStack(spacing: 4) {
                ForEach(EditorToolTab.allCases) { tool in
                    let isSelected = (selectedTool == tool)
                    Button {
                        Haptics.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            selectedTool = tool
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tool.iconName)
                                .font(theme.typography.label)
                            Text(tool.title)
                                .font(theme.typography.micro)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(isSelected ? palette.accent : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(palette.accentSoft)
                                    .overlay(
                                        Capsule().strokeBorder(palette.accent.opacity(0.35), lineWidth: metrics.hairline)
                                    )
                                    .matchedGeometryEffect(id: "editorToolPill", in: toolRailNamespace)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tool.title)
                }
            }
            .padding(4)
            .luminaGlassCapsule(interactive: true)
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
            .fill(palette.canvas)
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: metrics.radiusLG,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: metrics.radiusLG,
                    style: .continuous
                )
                .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func trayHeight(for tool: EditorToolTab) -> CGFloat {
        switch tool {
        case .adjustments: return 236
        case .styles: return 262
        case .presets: return 226
        case .crop: return 208
        }
    }

    // MARK: - History & Persistence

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
}
