import SwiftUI
import PhotosUI
import LuminaEditShared

private enum DeviceGalleryFilter: String, CaseIterable, Identifiable {
    case all = "Todas"
    case favorites = "Favoritas"
    case recent = "Recentes"

    var id: String { rawValue }
}

/// Edge-to-edge photographic contact sheet backed by PhotoKit and native `PhotosPicker`.
public struct DeviceGalleryView: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository

    let onOpenProject: (ProjectDocument) -> Void

    @State private var selectedFilter: DeviceGalleryFilter = .all
    @State private var pickerItem: PhotosPickerItem?

    private var filteredItems: [DevicePhotoItem] {
        switch selectedFilter {
        case .all:
            return photoService.items
        case .favorites:
            return photoService.items.filter(\.isFavorite)
        case .recent:
            return Array(photoService.items.prefix(24))
        }
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(spacing: 0) {
            galleryHeader
                .padding(.horizontal, metrics.spacingMD)
                .padding(.top, metrics.spacingSM)
                .padding(.bottom, metrics.spacingSM)

            if photoService.authorizationStatus == .denied || photoService.authorizationStatus == .restricted {
                permissionDeniedView
            } else if photoService.authorizationStatus == .notDetermined && !photoService.useMockData {
                requestAccessView
            } else if filteredItems.isEmpty {
                emptyFilterView
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    let columns = [
                        GridItem(.flexible(), spacing: metrics.gridGap),
                        GridItem(.flexible(), spacing: metrics.gridGap),
                        GridItem(.flexible(), spacing: metrics.gridGap)
                    ]

                    LazyVGrid(columns: columns, spacing: metrics.gridGap) {
                        ForEach(filteredItems) { item in
                            DeviceThumbnailCell(item: item) {
                                Haptics.lightTap()
                                let doc = repository.openOrCreateProject(
                                    title: item.title,
                                    source: item.source,
                                    pixelWidth: item.pixelWidth,
                                    pixelHeight: item.pixelHeight
                                )
                                onOpenProject(doc)
                            }
                        }
                    }
                    .padding(.bottom, metrics.dockHeight + metrics.spacingXL + 24)
                }
            }
        }
        .background(palette.canvas.ignoresSafeArea())
        .task {
            await photoService.requestAccessAndLoad()
        }
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let doc = repository.importPickedImageData(data, suggestedTitle: "Foto Selecionada") {
                    onOpenProject(doc)
                }
                pickerItem = nil
            }
        }
    }

    private var galleryHeader: some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let typography = theme.typography

        return VStack(alignment: .leading, spacing: metrics.spacingSM) {
            HStack(alignment: .center, spacing: metrics.spacingSM) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Galeria")
                        .font(typography.screenTitle)
                        .foregroundStyle(palette.textPrimary)

                    Text("\(filteredItems.count) fotografias")
                        .font(typography.telemetrySmall)
                        .foregroundStyle(palette.textTertiary)
                }

                Spacer(minLength: metrics.spacingXS)

                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 6) {
                        Image(systemName: "photo.badge.plus")
                            .font(typography.captionEmphasized)
                        Text("Seletor")
                            .font(typography.captionEmphasized)
                    }
                    .foregroundStyle(palette.textPrimary)
                    .padding(.horizontal, metrics.spacingSM)
                    .frame(minHeight: 36)
                    .luminaGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
            }

            // Compact filter rail
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: metrics.spacingXS) {
                    ForEach(DeviceGalleryFilter.allCases) { filter in
                        let active = (selectedFilter == filter)
                        Button {
                            Haptics.selection()
                            withAnimation(.snappy(duration: 0.22)) {
                                selectedFilter = filter
                            }
                        } label: {
                            Text(filter.rawValue)
                                .font(theme.typography.captionEmphasized)
                                .foregroundStyle(active ? palette.accent : palette.textSecondary)
                                .padding(.horizontal, metrics.spacingSM)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule().fill(active ? palette.accentSoft : palette.surfaceElevated)
                                )
                                .overlay(
                                    Capsule().strokeBorder(active ? palette.accent.opacity(0.35) : palette.hairline, lineWidth: metrics.hairline)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var requestAccessView: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(spacing: metrics.spacingMD) {
            Spacer()
            Image(systemName: "photo.stack")
                .font(theme.typography.emptyStateIcon)
                .foregroundStyle(palette.accent)
            Text("Acesse suas fotos no iPhone")
                .font(theme.typography.sectionTitle)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            Text("As edições são 100% não destrutivas e ficam salvas localmente sem alterar seus originais.")
                .font(theme.typography.body)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, metrics.spacingLG)

            LuminaGlassPillButton("Permitir Fototeca", systemName: "checkmark.shield", prominent: true) {
                Task { await photoService.requestAccessAndLoad() }
            }
            Spacer()
        }
        .padding(.bottom, metrics.dockHeight + metrics.spacingLG)
    }

    private var permissionDeniedView: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(spacing: metrics.spacingMD) {
            Spacer()
            Image(systemName: "lock.rectangle.on.rectangle")
                .font(theme.typography.emptyStateIcon)
                .foregroundStyle(palette.textSecondary)
            Text("Acesso à Fototeca limitado")
                .font(theme.typography.sectionTitle)
                .foregroundStyle(palette.textPrimary)
            Text("Você ainda pode abrir qualquer imagem usando o botão Seletor no topo ou liberar acesso nos Ajustes do iOS.")
                .font(theme.typography.body)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, metrics.spacingLG)
            Spacer()
        }
        .padding(.bottom, metrics.dockHeight + metrics.spacingLG)
    }

    private var emptyFilterView: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(spacing: metrics.spacingSM) {
            Spacer()
            Text("Nenhuma foto neste filtro")
                .font(theme.typography.sectionTitle)
                .foregroundStyle(palette.textPrimary)
            Text("Tente alternar para Todas ou use o Seletor do sistema.")
                .font(theme.typography.body)
                .foregroundStyle(palette.textSecondary)
            Spacer()
        }
        .padding(.bottom, metrics.dockHeight + metrics.spacingLG)
    }
}

private struct DeviceThumbnailCell: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService

    let item: DevicePhotoItem
    let onTap: () -> Void

    @State private var thumbnail: UIImage?

    var body: some View {
        let palette = theme.palette

        Button(action: onTap) {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    if let thumbnail {
                        Image(uiImage: thumbnail)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    } else {
                        Rectangle()
                            .fill(palette.surfaceElevated)
                    }

                    if item.isFavorite {
                        Image(systemName: "heart.fill")
                            .font(theme.typography.badgeMicro)
                            .foregroundStyle(palette.textOnPhoto)
                            .padding(6)
                            .shadow(color: palette.shadowSoft, radius: 3)
                    }
                }
            }
            .aspectRatio(1.0, contentMode: .fit)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: item.id) {
            thumbnail = await photoService.loadThumbnail(for: item, targetSize: CGSize(width: 360, height: 360))
        }
        .accessibilityLabel(item.title)
    }
}
