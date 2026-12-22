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

        Group {
            if photoService.authorizationStatus == .denied || photoService.authorizationStatus == .restricted {
                emptyState(
                    "Sem acesso à Fototeca",
                    icon: "lock",
                    message: "Você ainda pode abrir qualquer imagem pelo Seletor ou liberar o acesso nos Ajustes do iPhone."
                ) {
                    LuminaGlassPillButton("Abrir Ajustes", systemName: "gear", prominent: true) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            } else if photoService.authorizationStatus == .notDetermined && !photoService.useMockData {
                emptyState(
                    "Suas fotos, aqui",
                    icon: "photo.stack",
                    message: "As edições ficam salvas no aparelho e nunca alteram seus originais."
                ) {
                    LuminaGlassPillButton("Permitir Fototeca", prominent: true) {
                        Task { await photoService.requestAccessAndLoad() }
                    }
                }
            } else if filteredItems.isEmpty {
                emptyState(
                    selectedFilter == .favorites ? "Nenhuma favorita" : "Nenhuma foto",
                    icon: selectedFilter == .favorites ? "heart" : "photo",
                    message: "Troque o filtro ou use o Seletor do sistema."
                ) { EmptyView() }
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: metrics.gridGap), count: 3),
                        spacing: metrics.gridGap
                    ) {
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
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaBar(edge: .top, spacing: 0) {
            galleryHeader
                .padding(.horizontal, metrics.spacingMD)
                .padding(.vertical, metrics.spacingXS)
        }
        .background(palette.canvas.ignoresSafeArea())
        .task {
            await photoService.requestAccessAndLoad()
        }
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let doc = await PhotoIngestionService.importPickerItem(newItem, into: repository, suggestedTitle: "Foto Selecionada") {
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
                        .accessibilityAddTraits(.isHeader)

                    Text("\(filteredItems.count) fotos")
                        .font(typography.telemetrySmall)
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer(minLength: metrics.spacingXS)

                PhotosPicker(selection: $pickerItem, matching: .images, preferredItemEncoding: .current, photoLibrary: .shared()) {
                    Label("Seletor", systemImage: "photo.badge.plus")
                        .font(typography.label)
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, metrics.spacingMD)
                        .frame(minHeight: metrics.touchTarget)
                        .contentShape(Capsule())
                        .luminaGlassCapsule(interactive: true)
                }
                .buttonStyle(.plain)
            }

            LuminaSegmentedControl(items: DeviceGalleryFilter.allCases, selection: $selectedFilter, title: \.rawValue)
        }
    }

    private func emptyState(
        _ title: String,
        icon: String,
        message: String,
        @ViewBuilder action: () -> some View
    ) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            Text(message)
        } actions: {
            action()
        }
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
