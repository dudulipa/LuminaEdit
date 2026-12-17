import SwiftUI
import LuminaEditShared

/// Full-resolution non-destructive export sheet supporting HEIC, JPEG, and PNG with live telemetry.
public struct ExportSheet: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(\.dismiss) private var dismiss

    let project: ProjectDocument
    let sourceImage: CIImage?
    let recipe: EditRecipe

    @State private var configuration = ExportConfiguration(format: .heic, quality: 0.92)
    @State private var previewImage: UIImage?
    @State private var isExporting = false
    @State private var exportedSuccess = false
    @State private var errorMessage: String?
    @State private var shareFileURL: URL?

    public init(project: ProjectDocument, sourceImage: CIImage?, recipe: EditRecipe) {
        self.project = project
        self.sourceImage = sourceImage
        self.recipe = recipe
    }

    private var outputDocument: ProjectDocument {
        var copy = project
        copy.recipe = recipe
        return copy
    }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: metrics.spacingLG) {
                    // Rendered output preview + telemetry card
                    HStack(spacing: metrics.spacingMD) {
                        Group {
                            if let previewImage {
                                Image(uiImage: previewImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } else {
                                Rectangle().fill(palette.surfaceElevated)
                            }
                        }
                        .frame(width: 96, height: 118)
                        .clipShape(RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                                .strokeBorder(palette.hairlineStrong, lineWidth: metrics.hairline)
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text(project.title)
                                .font(theme.typography.sectionTitle)
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(2)

                            Text("\(outputDocument.resolutionLabel) · Display P3")
                                .font(theme.typography.telemetry)
                                .foregroundStyle(palette.accent)

                            Text("Renderização total a partir do original não destrutivo.")
                                .font(theme.typography.caption)
                                .foregroundStyle(palette.textSecondary)

                            if !recipe.summaryTags.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 4) {
                                        ForEach(recipe.summaryTags, id: \.self) { tag in
                                            LuminaTelemetryBadge(tag)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(metrics.spacingMD)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
                    )

                    // Format Selector (HEIC / JPEG / PNG)
                    VStack(alignment: .leading, spacing: metrics.spacingSM) {
                        LuminaSectionHeader("Formato de Saída", subtitle: configuration.format.subtitle)

                        HStack(spacing: metrics.spacingXS) {
                            ForEach(ExportFormat.allCases) { format in
                                let selected = (configuration.format == format)
                                Button {
                                    Haptics.selection()
                                    configuration.format = format
                                    shareFileURL = nil
                                } label: {
                                    VStack(spacing: 3) {
                                        Text(format.displayName)
                                            .font(theme.typography.telemetry)
                                        Text(format == .png ? "Lossless" : (format == .heic ? "10-bit" : "8-bit"))
                                            .font(theme.typography.micro)
                                            .opacity(0.75)
                                    }
                                    .foregroundStyle(selected ? palette.accent : palette.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(
                                        RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                                            .fill(selected ? palette.accentSoft : palette.surface)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                                            .strokeBorder(selected ? palette.accent : palette.hairline, lineWidth: selected ? 1.2 : metrics.hairline)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Quality Slider (HEIC / JPEG)
                    if configuration.format.supportsQualitySlider {
                        VStack(alignment: .leading, spacing: metrics.spacingXS) {
                            HapticSlider(
                                title: "Qualidade de Compressão",
                                value: $configuration.quality,
                                range: 0.50...1.0,
                                defaultValue: 0.92,
                                unitSuffix: "%",
                                displayMultiplier: 100.0,
                                decimals: 0
                            )
                        }
                        .padding(metrics.spacingMD)
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous)
                                .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
                        )
                    }

                    // Status feedback
                    if exportedSuccess {
                        HStack(spacing: metrics.spacingXS) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Foto exportada em resolução total para a Fototeca.")
                                .font(theme.typography.label)
                        }
                        .foregroundStyle(palette.positive)
                        .padding(metrics.spacingSM)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.positive.opacity(0.12), in: RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous))
                    } else if let errorMessage {
                        HStack(spacing: metrics.spacingXS) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(errorMessage)
                                .font(theme.typography.caption)
                        }
                        .foregroundStyle(palette.destructive)
                        .padding(metrics.spacingSM)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.destructive.opacity(0.12), in: RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous))
                    }

                    // Primary Actions
                    VStack(spacing: metrics.spacingSM) {
                        Button {
                            Task { await performSaveToPhotos() }
                        } label: {
                            HStack(spacing: metrics.spacingXS) {
                                if isExporting {
                                    ProgressView()
                                        .tint(palette.textOnAccent)
                                } else {
                                    Image(systemName: exportedSuccess ? "checkmark" : "square.and.arrow.down")
                                }
                                Text(isExporting ? "Renderizando em GPU…" : (exportedSuccess ? "Salvo na Fototeca" : "Salvar na Fototeca"))
                                    .font(theme.typography.bodyEmphasized)
                            }
                            .foregroundStyle(palette.textOnAccent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(palette.accent, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isExporting)

                        if let shareFileURL {
                            ShareLink(item: shareFileURL) {
                                HStack(spacing: metrics.spacingXS) {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("Compartilhar Arquivo .\(configuration.format.fileExtension)")
                                        .font(theme.typography.label)
                                }
                                .foregroundStyle(palette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                                .background(palette.surfaceElevated, in: Capsule())
                                .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: metrics.hairline))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(metrics.spacingMD)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("Exportar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fechar") {
                        dismiss()
                    }
                    .foregroundStyle(palette.accent)
                }
            }
        }
        .task {
            let ci = sourceImage ?? MockDataSource.shared.ciImage(for: "alpine_dusk")
            previewImage = ImagePipeline.shared.renderUIImage(source: ci, recipe: recipe, maxDimension: 360)
            prepareShareFileIfPossible(from: ci)
        }
    }

    private func prepareShareFileIfPossible(from ci: CIImage) {
        if let data = ImagePipeline.shared.exportData(source: ci, recipe: recipe, configuration: configuration) {
            let safeName = project.title.replacingOccurrences(of: " ", with: "_")
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(safeName)_LuminaEdit")
                .appendingPathExtension(configuration.format.fileExtension)
            if (try? data.write(to: url, options: .atomic)) != nil {
                shareFileURL = url
            }
        }
    }

    private func performSaveToPhotos() async {
        guard !isExporting else { return }
        isExporting = true
        errorMessage = nil
        defer { isExporting = false }

        let ci = sourceImage ?? MockDataSource.shared.ciImage(for: "alpine_dusk")
        guard let data = ImagePipeline.shared.exportData(source: ci, recipe: recipe, configuration: configuration) else {
            errorMessage = "Não foi possível codificar a imagem em \(configuration.format.displayName)."
            return
        }

        do {
            try await photoService.saveExportedImageData(data, format: configuration.format)
            Haptics.success()
            exportedSuccess = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
