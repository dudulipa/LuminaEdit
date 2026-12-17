import SwiftUI
import UniformTypeIdentifiers
import LuminaEditShared

private enum PresetFilterTab: String, CaseIterable, Identifiable {
    case all = "Todos"
    case builtIn = "Nativos"
    case custom = "Meus"
    case imported = "LUT / XMP"

    var id: String { rawValue }
}

/// Universal Presets manager supporting native curated looks, custom user recipes, `.cube` 3D LUTs, and `.xmp` Lightroom presets.
public struct PresetsSheet: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(ProjectRepository.self) private var repository

    let sourceImage: CIImage?
    @Binding var recipe: EditRecipe
    let onCommit: () -> Void

    @State private var selectedFilter: PresetFilterTab = .all
    @State private var baseRecipeBeforePreset: EditRecipe?
    @State private var selectedPreset: PresetItem?
    @State private var presetThumbnails: [UUID: UIImage] = [:]

    @State private var showFileImporter = false
    @State private var showSavePresetAlert = false
    @State private var newPresetName = ""
    @State private var statusBanner: (text: String, isError: Bool)?

    public init(sourceImage: CIImage?, recipe: Binding<EditRecipe>, onCommit: @escaping () -> Void) {
        self.sourceImage = sourceImage
        self._recipe = recipe
        self.onCommit = onCommit
    }

    private var filteredPresets: [PresetItem] {
        switch selectedFilter {
        case .all:
            return repository.allPresets
        case .builtIn:
            return PresetItem.builtInPresets
        case .custom:
            return repository.customPresets.filter { $0.sourceKind == .custom }
        case .imported:
            return repository.customPresets.filter { $0.sourceKind == .cubeLUT || $0.sourceKind == .xmp }
        }
    }

    private var importContentTypes: [UTType] {
        var types: [UTType] = [.plainText, .xml, .data]
        if let cube = UTType(filenameExtension: "cube") {
            types.insert(cube, at: 0)
        }
        if let xmp = UTType(filenameExtension: "xmp") {
            types.insert(xmp, at: 0)
        }
        return types
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(spacing: metrics.spacingSM) {
            // Top bar: filter chips + Save & Import actions
            HStack(spacing: metrics.spacingXS) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(PresetFilterTab.allCases) { tab in
                            let active = (selectedFilter == tab)
                            Button {
                                Haptics.selection()
                                selectedFilter = tab
                            } label: {
                                Text(tab.rawValue)
                                    .font(theme.typography.captionEmphasized)
                                    .foregroundStyle(active ? palette.textPrimary : palette.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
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

                Button {
                    Haptics.lightTap()
                    newPresetName = ""
                    showSavePresetAlert = true
                } label: {
                    Image(systemName: "plus.circle")
                        .font(theme.typography.bodyEmphasized)
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(palette.surfaceElevated, in: Circle())
                        .overlay(Circle().strokeBorder(palette.hairline, lineWidth: metrics.hairline))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Salvar receita atual como preset")

                Button {
                    Haptics.lightTap()
                    showFileImporter = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.down")
                            .font(theme.typography.captionEmphasized)
                        Text(".cube/.xmp")
                            .font(theme.typography.telemetrySmall)
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(palette.accentSoft, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.accent.opacity(0.35), lineWidth: metrics.hairline))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Importar preset .cube ou .xmp")
            }

            if let banner = statusBanner {
                HStack(spacing: 6) {
                    Image(systemName: banner.isError ? "exclamationmark.triangle" : "checkmark.circle")
                        .font(theme.typography.captionEmphasized)
                    Text(banner.text)
                        .font(theme.typography.caption)
                        .lineLimit(2)
                    Spacer()
                }
                .foregroundStyle(banner.isError ? palette.destructive : palette.positive)
                .padding(.horizontal, metrics.spacingSM)
                .padding(.vertical, 6)
                .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: metrics.radiusXS, style: .continuous))
            }

            // Preset filmstrip with live thumbnails
            if filteredPresets.isEmpty {
                VStack(spacing: 6) {
                    Text("Nenhum preset nesta categoria")
                        .font(theme.typography.label)
                        .foregroundStyle(palette.textSecondary)
                    Text("Salve sua edição atual ou importe arquivos .cube / .xmp do app Arquivos.")
                        .font(theme.typography.caption)
                        .foregroundStyle(palette.textTertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, metrics.spacingMD)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: metrics.spacingSM) {
                        ForEach(filteredPresets) { preset in
                            presetTile(preset)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            // Intensity slider for active preset
            if let activePreset = selectedPreset ?? repository.allPresets.first(where: { $0.id == recipe.appliedPresetID }) {
                HapticSlider(
                    title: "Intensidade · \(activePreset.name)",
                    value: Binding(
                        get: { recipe.presetIntensity },
                        set: { newIntensity in
                            let base = baseRecipeBeforePreset ?? .neutral
                            var target = activePreset.recipe
                            target.appliedPresetID = activePreset.id
                            recipe = base.blended(with: target, intensity: newIntensity)
                        }
                    ),
                    range: 0.0...1.0,
                    defaultValue: 1.0,
                    unitSuffix: "%",
                    onCommit: onCommit
                )
            }
        }
        .alert("Salvar Novo Preset", isPresented: $showSavePresetAlert) {
            TextField("Nome do preset", text: $newPresetName)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar") {
                let saved = repository.saveCustomPreset(name: newPresetName, recipe: recipe)
                selectedPreset = saved
                showStatus("Preset \"\(saved.name)\" salvo localmente.", isError: false)
            }
        } message: {
            Text("Os ajustes de luz, cor, estilo e textura atuais serão salvos para reutilizar em qualquer foto.")
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: importContentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                do {
                    let imported = try repository.importPresetFile(from: url)
                    applyPreset(imported)
                    showStatus("Importado: \(imported.name) (\(imported.sourceKind.badgeLabel))", isError: false)
                } catch {
                    showStatus(error.localizedDescription, isError: true)
                }
            case .failure(let error):
                showStatus(error.localizedDescription, isError: true)
            }
        }
        .task(id: repository.allPresets.count) {
            await renderThumbnails()
        }
    }

    private func presetTile(_ preset: PresetItem) -> some View {
        let palette = theme.palette
        let metrics = theme.metrics
        let isSelected = (recipe.appliedPresetID == preset.id)

        return Button {
            Haptics.selection()
            applyPreset(preset)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Color.clear
                    .frame(width: 84, height: 84)
                    .background {
                        if let thumb = presetThumbnails[preset.id] {
                            Image(uiImage: thumb)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            palette.surfaceElevated
                        }
                    }
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        Text(preset.sourceKind.badgeLabel)
                            .font(theme.typography.badgeMicro)
                            .foregroundStyle(palette.textOnPhoto)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(palette.photoScrimBottom.opacity(0.75), in: Capsule())
                            .padding(6)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                            .strokeBorder(isSelected ? palette.accent : palette.hairline, lineWidth: isSelected ? 2.0 : metrics.hairline)
                    )

                Text(preset.name)
                    .font(theme.typography.captionEmphasized)
                    .foregroundStyle(isSelected ? palette.accent : palette.textPrimary)
                    .lineLimit(1)
            }
            .frame(width: 84, alignment: .leading)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if preset.sourceKind != .builtIn {
                Button("Excluir Preset", systemImage: "trash", role: .destructive) {
                    repository.deleteCustomPreset(id: preset.id)
                    if selectedPreset?.id == preset.id {
                        selectedPreset = nil
                    }
                }
            }
        }
    }

    private func applyPreset(_ preset: PresetItem) {
        if baseRecipeBeforePreset == nil {
            baseRecipeBeforePreset = recipe
        }
        selectedPreset = preset
        let base = baseRecipeBeforePreset ?? .neutral
        var target = preset.recipe
        target.appliedPresetID = preset.id
        recipe = base.blended(with: target, intensity: 1.0)
        onCommit()
    }

    private func showStatus(_ text: String, isError: Bool) {
        if isError {
            Haptics.detent()
        } else {
            Haptics.success()
        }
        withAnimation(.snappy(duration: 0.22)) {
            statusBanner = (text, isError)
        }
    }

    private func renderThumbnails() async {
        let seedCI = sourceImage ?? MockDataSource.shared.ciImage(for: "alpine_dusk")
        let proxy = ImagePipeline.shared.makePreviewProxy(from: seedCI, maxLongEdge: 220)
        var rendered: [UUID: UIImage] = [:]
        for preset in repository.allPresets {
            if let img = ImagePipeline.shared.renderUIImage(
                source: proxy,
                recipe: preset.recipe,
                maxDimension: 200
            ) {
                rendered[preset.id] = img
            }
        }
        presetThumbnails = rendered
    }
}
