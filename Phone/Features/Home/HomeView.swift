import SwiftUI
import PhotosUI
import LuminaEditShared

/// Home: the last photo as a hero, its look in a few styles, and the most recent edits.
public struct HomeView: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let onOpenProject: (ProjectDocument) -> Void
    let onSwitchToDevice: () -> Void

    @State private var pickerItem: PhotosPickerItem?
    @State private var heroImage: UIImage?
    @State private var stylePreviews: [PhotographicStyleID: UIImage] = [:]
    @State private var recentThumbnails: [UUID: UIImage] = [:]

    private static let featuredStyles: [PhotographicStyleID] = [
        .gold, .vibrant, .dramatic, .roseGold, .luminous, .ethereal, .amber, .starkBW
    ]
    /// Drawn in code; shown only while there is no project yet and never opened as one.
    private static let sampleAssetID = "valley_noon"

    private var heroProject: ProjectDocument? { repository.projects.first }
    /// The hero already shows the first project.
    private var recents: [ProjectDocument] { Array(repository.projects.dropFirst().prefix(4)) }

    public var body: some View {
        let metrics = theme.metrics

        ScrollView {
            VStack(alignment: .leading, spacing: metrics.spacingXL) {
                VStack(spacing: metrics.spacingMD) {
                    topBar
                    heroCard
                }
                .padding(.horizontal, metrics.spacingMD)

                stylesSection

                recentsSection
                    .padding(.horizontal, metrics.spacingMD)
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.top, metrics.spacingXS, for: .scrollContent)
        .contentMargins(.bottom, metrics.spacingLG, for: .scrollContent)
        .background(theme.palette.canvas.ignoresSafeArea())
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let doc = await PhotoIngestionService.importPickerItem(newItem, into: repository, suggestedTitle: "Foto da Fototeca") {
                    onOpenProject(doc)
                }
                pickerItem = nil
            }
        }
        .task(id: repository.projects) {
            await loadPreviews()
        }
    }

    // MARK: - Header

    private var topBar: some View {
        let palette = theme.palette

        return HStack {
            HStack(alignment: .top, spacing: 3) {
                Text("Lumina")
                    .font(theme.typography.wordmark)
                    .tracking(-0.6)
                    .foregroundStyle(palette.textPrimary)
                Circle()
                    .fill(palette.accent)
                    .frame(width: 6, height: 6)
                    .padding(.top, 7)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Spacer()

            LuminaGlassIconOrb(systemName: theme.mode.iconName, accessibilityLabel: "Tema: \(theme.mode.displayName). Alternar") {
                withAnimation(.easeInOut(duration: 0.22)) {
                    theme.cycleTheme()
                }
            }
        }
    }

    // MARK: - Hero

    private var heroCard: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let shape = RoundedRectangle(cornerRadius: metrics.radiusXL, style: .continuous)

        return photoTile(heroImage)
            .frame(minHeight: metrics.homeHeroHeight)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: metrics.spacingSM) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(heroProject.map(\.recipe.combinedDisplayTitle) ?? "LUMINAEDIT")
                            .font(theme.typography.telemetrySmall)
                            .tracking(metrics.labelTracking)
                            .foregroundStyle(palette.textOnPhotoSecondary)
                        Text(heroProject?.title ?? "Revele sua próxima foto")
                            .font(theme.typography.heroTitle)
                            .tracking(-0.3)
                            .foregroundStyle(palette.textOnPhoto)
                            .lineLimit(2)
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: metrics.spacingXS) { heroActions }
                        VStack(alignment: .leading, spacing: metrics.spacingXS) { heroActions }
                    }
                }
                .padding(metrics.spacingLG)
                .padding(.top, metrics.homeHeroHeight * 0.2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    // Attached to the text, so it stays readable at any text size
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: palette.photoScrimBottom.opacity(0.6), location: 0.4),
                            .init(color: palette.photoScrimBottom, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(palette.hairline, lineWidth: metrics.hairline)
                    .allowsHitTesting(false)
            }
    }

    @ViewBuilder
    private var heroActions: some View {
        let metrics = theme.metrics
        let labelFont = theme.typography.label
        let labelColor = theme.palette.textOnPhoto

        if let hero = heroProject {
            LuminaGlassPillButton("Continuar", systemName: "slider.horizontal.3", prominent: true) {
                onOpenProject(hero)
            }
        } else {
            LuminaGlassPillButton("Abrir Galeria", systemName: "photo.on.rectangle", prominent: true, action: onSwitchToDevice)
        }

        PhotosPicker(selection: $pickerItem, matching: .images, preferredItemEncoding: .current, photoLibrary: .shared()) {
            Label("Importar", systemImage: "plus")
                .font(labelFont)
                .lineLimit(1)
                .foregroundStyle(labelColor)
                .padding(.horizontal, metrics.spacingMD)
                .frame(minHeight: metrics.touchTarget)
                .contentShape(Capsule())
                .luminaGlassCapsule(interactive: true)
                .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Styles

    private var stylesSection: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let shape = RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous)

        return VStack(alignment: .leading, spacing: metrics.spacingSM) {
            LuminaSectionHeader("Estilos", subtitle: heroProject == nil ? nil : "Sua última foto em outros tons")
                .padding(.horizontal, metrics.spacingMD)

            ScrollView(.horizontal) {
                HStack(spacing: metrics.spacingSM) {
                    ForEach(Self.featuredStyles) { style in
                        Button {
                            Haptics.lightTap()
                            openWithStyle(style)
                        } label: {
                            VStack(alignment: .leading, spacing: metrics.spacingXS) {
                                photoTile(stylePreviews[style])
                                    .frame(width: metrics.homeStyleCardSize.width, height: metrics.homeStyleCardSize.height)
                                    .clipShape(shape)
                                Text(style.profile.displayName)
                                    .font(theme.typography.captionEmphasized)
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                    .frame(width: metrics.homeStyleCardSize.width, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, metrics.spacingMD, for: .scrollContent)
        }
    }

    // MARK: - Recent Edits

    private var recentsSection: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let shape = RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous)

        return VStack(alignment: .leading, spacing: metrics.spacingSM) {
            LuminaSectionHeader("Edições recentes")

            if recents.isEmpty {
                Text("As fotos que você editar aparecem aqui. O original nunca é alterado.")
                    .font(theme.typography.body)
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(metrics.spacingMD)
                    .background(palette.surface, in: shape)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: metrics.spacingSM), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2), spacing: metrics.spacingMD) {
                    ForEach(recents) { project in
                        Button {
                            Haptics.lightTap()
                            onOpenProject(project)
                        } label: {
                            VStack(alignment: .leading, spacing: metrics.spacingXS) {
                                photoTile(recentThumbnails[project.id])
                                    .frame(height: metrics.projectCardHeight)
                                    .clipShape(shape)
                                Text(project.title)
                                    .font(theme.typography.cardTitle)
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// Fills whatever frame it is given without letting the photo's own size push the layout.
    private func photoTile(_ image: UIImage?) -> some View {
        theme.palette.surfaceElevated
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
    }

    // MARK: - Helpers

    private func openWithStyle(_ style: PhotographicStyleID) {
        guard var project = heroProject else {
            onSwitchToDevice()
            return
        }
        project.recipe.applyStyle(style)
        onOpenProject(project)
    }

    private func loadPreviews() async {
        let pipeline = ImagePipeline.shared
        let hero = heroProject
        if let hero {
            heroImage = await photoService.projectPreview(hero, maxDimension: 1100)
        } else {
            heroImage = await pipeline.renderUIImageAsync(
                source: MockDataSource.shared.ciImage(for: Self.sampleAssetID), recipe: .neutral, maxDimension: 1100, cacheKey: "home_sample"
            )
        }

        await loadStylePreviews(hero: hero)
        for project in recents {
            guard !Task.isCancelled else { return }
            recentThumbnails[project.id] = await photoService.projectPreview(project, maxDimension: 640)
        }
    }

    private func loadStylePreviews(hero: ProjectDocument?) async {
        let styleSource = hero?.source ?? .mockAsset(id: Self.sampleAssetID)
        guard let payload = await photoService.loadPreviewPayload(for: styleSource, maxDimension: 420), !Task.isCancelled else { return }
        var masks: SemanticMaskSet?
        if let hero {
            masks = await SemanticMaskEngine.shared.resolveMasks(for: payload, cacheKey: "preview_\(hero.id)")
        }
        let stream = ImagePipeline.shared.styleThumbnails(
            source: payload.ciImage, baseRecipe: hero?.recipe ?? .neutral, masks: masks, styles: Self.featuredStyles, thumbnailDimension: 300
        )
        for await (style, image) in stream {
            stylePreviews[style] = image
        }
    }
}
