import SwiftUI
import PhotosUI
import LuminaEditShared

/// Curated editorial studio Home screen — quiet darkroom hierarchy, zero visual clutter.
public struct HomeView: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository

    let onOpenProject: (ProjectDocument, EditorToolTab) -> Void
    let onSwitchToDevice: () -> Void

    @State private var pickerItem: PhotosPickerItem?
    @State private var heroPreviewImage: UIImage?
    @State private var stylePreviews: [PhotographicStyleID: UIImage] = [:]
    @State private var recentThumbnails: [UUID: UIImage] = [:]

    private let featuredStyles: [PhotographicStyleID] = [
        .amber, .cinema, .gold, .roseGold, .dramatic, .quiet, .starkBW, .ethereal
    ]

    private var heroProject: ProjectDocument? {
        repository.projects.first
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: metrics.spacingLG) {
                studioTopBar

                featuredStudioFrame

                photographicStylesStrip

                recentContactSheet
            }
            .padding(.horizontal, metrics.spacingMD)
            .padding(.top, metrics.spacingSM)
            .padding(.bottom, metrics.dockHeight + metrics.spacingXL + 24)
        }
        .background(palette.canvas.ignoresSafeArea())
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let doc = repository.importPickedImageData(data, suggestedTitle: "Foto Importada") {
                    onOpenProject(doc, .adjustments)
                }
                pickerItem = nil
            }
        }
        .task(id: repository.projects.first?.updatedAt) {
            await loadVisualPreviews()
        }
    }

    // MARK: - Studio Header

    private var studioTopBar: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return HStack(alignment: .center, spacing: metrics.spacingSM) {
            HStack(spacing: 7) {
                Text("Lumina")
                    .font(theme.typography.wordmark)
                    .foregroundStyle(palette.textPrimary)

                Circle()
                    .fill(palette.accent)
                    .frame(width: 6, height: 6)
                    .offset(y: -4)
            }

            Spacer(minLength: metrics.spacingXS)

            Button {
                Haptics.lightTap()
                withAnimation(.easeInOut(duration: 0.22)) {
                    theme.cycleTheme()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: theme.mode.iconName)
                        .font(theme.typography.captionEmphasized)
                    Text(theme.mode.displayName)
                        .font(theme.typography.captionEmphasized)
                        .lineLimit(1)
                }
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, metrics.spacingSM)
                .frame(minHeight: 36)
                .luminaGlassCapsule(interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Alternar tema visual")
        }
    }

    // MARK: - Featured Studio Hero Card

    private var featuredStudioFrame: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return ZStack(alignment: .bottomLeading) {
            Group {
                if let heroPreviewImage {
                    Image(uiImage: heroPreviewImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(palette.surfaceElevated)
                }
            }
            .frame(height: 310)
            .frame(maxWidth: .infinity)
            .clipped()

            // Quiet photographic legibility scrim (no artificial neon)
            LinearGradient(
                colors: [
                    Color.clear,
                    palette.photoScrimTop.opacity(0.45),
                    palette.photoScrimBottom.opacity(0.92)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Top viewfinder telemetry row
            VStack {
                HStack {
                    if let hero = heroProject {
                        LuminaTelemetryBadge(hero.resolutionLabel, overPhoto: true)
                    } else {
                        LuminaTelemetryBadge("RAW · P3", overPhoto: true)
                    }
                    Spacer()
                    if let style = heroProject?.recipe.styleID, style != .standard {
                        LuminaTelemetryBadge(style.profile.shortName.uppercased(), overPhoto: true)
                    }
                }
                Spacer()
            }
            .padding(metrics.spacingMD)

            // Bottom editorial caption + ergonomic actions
            VStack(alignment: .leading, spacing: metrics.spacingSM) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(heroProject != nil ? "ÚLTIMA SESSÃO" : "LABORATÓRIO NÃO DESTRUTIVO")
                        .font(theme.typography.telemetrySmall)
                        .tracking(1.1)
                        .foregroundStyle(palette.textOnPhotoSecondary)

                    Text(heroProject?.title ?? "Revele sua próxima foto")
                        .font(theme.typography.heroTitle)
                        .foregroundStyle(palette.textOnPhoto)
                        .lineLimit(2)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: metrics.spacingXS) {
                        heroActionButtons
                    }
                    VStack(alignment: .leading, spacing: metrics.spacingXS) {
                        heroActionButtons
                    }
                }
            }
            .padding(metrics.spacingMD)
        }
        .clipShape(RoundedRectangle(cornerRadius: metrics.radiusLG, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.radiusLG, style: .continuous)
                .strokeBorder(palette.hairlineStrong, lineWidth: metrics.hairline)
        )
    }

    @ViewBuilder
    private var heroActionButtons: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let typography = theme.typography

        if let hero = heroProject {
            LuminaGlassPillButton("Continuar", systemName: "slider.horizontal.3", prominent: true) {
                onOpenProject(hero, .adjustments)
            }
        } else {
            LuminaGlassPillButton("Abrir Galeria", systemName: "photo.on.rectangle", prominent: true) {
                onSwitchToDevice()
            }
        }

        PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
            HStack(spacing: metrics.spacingXS) {
                Image(systemName: "plus.viewfinder")
                    .font(typography.label)
                Text("Importar Foto")
                    .font(typography.label)
                    .lineLimit(1)
            }
            .foregroundStyle(palette.textOnPhoto)
            .padding(.horizontal, metrics.spacingMD)
            .frame(minHeight: metrics.touchTarget)
            .luminaGlassCapsule(interactive: true)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Photographic Styles 3 Filmstrip

    private var photographicStylesStrip: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(alignment: .leading, spacing: metrics.spacingSM) {
            LuminaSectionHeader("Estilos Fotográficos", subtitle: "16 perfis ópticos · Pad 2D Tom × Cor") {
                LuminaTelemetryBadge("3.0")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: metrics.spacingSM) {
                    ForEach(featuredStyles) { style in
                        Button {
                            Haptics.lightTap()
                            openWithStyle(style)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Color.clear
                                    .frame(width: 108, height: 132)
                                    .background {
                                        if let img = stylePreviews[style] {
                                            Image(uiImage: img)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                        } else {
                                            palette.surfaceElevated
                                        }
                                    }
                                    .clipped()
                                    .overlay(alignment: .bottomLeading) {
                                        HStack(spacing: 3) {
                                            ForEach([1, 4, 7], id: \.self) { idx in
                                                Circle()
                                                    .fill(style.profile.meshPalette[idx].swiftUIColor)
                                                    .frame(width: 6, height: 6)
                                                    .overlay(Circle().strokeBorder(palette.overlayStroke, lineWidth: 0.5))
                                            }
                                        }
                                        .padding(7)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                                            .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
                                    )

                                Text(style.profile.shortName)
                                    .font(theme.typography.captionEmphasized)
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)

                                Text(style.category.displayName)
                                    .font(theme.typography.micro)
                                    .foregroundStyle(palette.textTertiary)
                                    .lineLimit(1)
                            }
                            .frame(width: 108, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Recent Projects Contact Sheet

    private var recentContactSheet: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let recents = Array(repository.projects.prefix(4))

        return VStack(alignment: .leading, spacing: metrics.spacingSM) {
            LuminaSectionHeader("Edições Recentes", subtitle: "Receitas não destrutivas salvas no aparelho") {
                Text("\(repository.projects.count)")
                    .font(theme.typography.telemetry)
                    .foregroundStyle(palette.textTertiary)
            }

            if recents.isEmpty {
                VStack(alignment: .leading, spacing: metrics.spacingSM) {
                    Text("Nenhuma edição salva ainda")
                        .font(theme.typography.cardTitle)
                        .foregroundStyle(palette.textPrimary)
                    Text("Escolha uma imagem na Galeria para começar a editar com controle total de luz, cor e grão.")
                        .font(theme.typography.body)
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.spacingMD)
                .background(palette.surface, in: RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
                )
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: metrics.spacingSM),
                        GridItem(.flexible(), spacing: metrics.spacingSM)
                    ],
                    spacing: metrics.spacingSM
                ) {
                    ForEach(recents) { project in
                        Button {
                            Haptics.lightTap()
                            onOpenProject(project, .adjustments)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Color.clear
                                    .frame(height: 158)
                                    .frame(maxWidth: .infinity)
                                    .background {
                                        if let thumb = recentThumbnails[project.id] {
                                            Image(uiImage: thumb)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                        } else {
                                            palette.surfaceElevated
                                        }
                                    }
                                    .clipped()
                                    .overlay(alignment: .topTrailing) {
                                        if let primaryTag = project.recipe.summaryTags.first {
                                            LuminaTelemetryBadge(primaryTag, overPhoto: true)
                                                .padding(8)
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                                            .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(project.title)
                                        .font(theme.typography.cardTitle)
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)

                                    Text(project.resolutionLabel)
                                        .font(theme.typography.telemetrySmall)
                                        .foregroundStyle(palette.textTertiary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func openWithStyle(_ style: PhotographicStyleID) {
        if var existing = heroProject {
            let profile = style.profile
            existing.recipe.styleID = style
            existing.recipe.styleTone = profile.defaultTone
            existing.recipe.styleColor = profile.defaultColor
            existing.recipe.stylePalette = profile.defaultPalette
            onOpenProject(existing, .styles)
        } else {
            let doc = repository.openOrCreateProject(
                title: "Estudo · \(style.profile.displayName)",
                source: .mockAsset(id: "alpine_dusk"),
                initialStyle: style
            )
            onOpenProject(doc, .styles)
        }
    }

    private func loadVisualPreviews() async {
        // 1. Hero image
        let heroSource = heroProject?.source ?? .mockAsset(id: "alpine_dusk")
        let heroRecipe = heroProject?.recipe ?? EditRecipe.neutral
        let heroCI = await photoService.loadFullResolutionCIImage(for: heroSource)
            ?? MockDataSource.shared.ciImage(for: "alpine_dusk")

        heroPreviewImage = ImagePipeline.shared.renderUIImage(
            source: heroCI,
            recipe: heroRecipe,
            maxDimension: 900
        )

        // 2. Photographic Style strip previews (fast proxy)
        let styleSeedCI = MockDataSource.shared.ciImage(for: "studio_amber")
        var renderedStyles: [PhotographicStyleID: UIImage] = [:]
        for style in featuredStyles {
            let p = style.profile
            var recipe = EditRecipe.neutral
            recipe.styleID = style
            recipe.styleTone = p.defaultTone
            recipe.styleColor = p.defaultColor
            recipe.stylePalette = p.defaultPalette
            if let img = ImagePipeline.shared.renderUIImage(
                source: styleSeedCI,
                recipe: recipe,
                maxDimension: 260,
                cacheKey: "home_style_\(style.rawValue)"
            ) {
                renderedStyles[style] = img
            }
        }
        stylePreviews = renderedStyles

        // 3. Recent project thumbnails
        var thumbs: [UUID: UIImage] = [:]
        for project in repository.projects.prefix(4) {
            if let ci = await photoService.loadFullResolutionCIImage(for: project.source),
               let img = ImagePipeline.shared.renderUIImage(
                source: ci,
                recipe: project.recipe,
                maxDimension: 420
               ) {
                thumbs[project.id] = img
            }
        }
        recentThumbnails = thumbs
    }
}
