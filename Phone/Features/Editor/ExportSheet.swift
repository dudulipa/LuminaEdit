import SwiftUI
import UIKit
import LuminaEditShared

/// Clean, compact iOS 26 Liquid Glass Export Sheet (`HEIC | JPEG`) backed by `ExportService`
/// with memory-bounded tiled 48MP rendering, HDR gain map & matte preservation, and direct-to-Photos saving.
public struct ExportSheet: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(\.dismiss) private var dismiss

    let project: ProjectDocument
    let payload: IngestedPhotoPayload?
    let recipe: EditRecipe

    @State private var selectedFormat: ExportFormat = .heic
    @State private var previewImage: UIImage?
    @State private var isSaving = false
    @State private var isPreparingShare = false
    @State private var savedSuccess = false
    @State private var errorMessage: String?
    @State private var showPermissionAlert = false
    @State private var shareActivityURL: ShareableFileItem?
    @State private var cachedShareFileURL: URL?
    @State private var cachedShareFormat: ExportFormat?
    @Namespace private var formatNamespace

    private let fixedExportQuality: Double = 0.94

    public init(project: ProjectDocument, payload: IngestedPhotoPayload?, recipe: EditRecipe) {
        self.project = project
        self.payload = payload
        self.recipe = recipe
    }

    private var outputDocument: ProjectDocument {
        var copy = project
        copy.recipe = recipe
        return copy
    }

    /// Never falls back to a sample photo: saving must only ever write the user's own picture.
    private var isPhotoReady: Bool { payload != nil }

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        VStack(spacing: metrics.spacingMD) {
            // Compact header: thumbnail + final resolution & format + close orb
            HStack(spacing: metrics.spacingSM) {
                Group {
                    if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        Rectangle().fill(palette.surfaceElevated)
                    }
                }
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                        .strokeBorder(palette.hairlineStrong, lineWidth: metrics.hairline)
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(project.title)
                        .font(theme.typography.cardTitle)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(outputDocument.resolutionLabel)
                            .font(theme.typography.telemetry)
                            .monospacedDigit()
                            .foregroundStyle(palette.textSecondary)

                        Text("·")
                            .foregroundStyle(palette.textTertiary)

                        Text(selectedFormat.displayName)
                            .font(theme.typography.captionEmphasized)
                            .foregroundStyle(palette.textSecondary)

                        if payload?.isHDR == true {
                            Text("· HDR")
                                .font(theme.typography.captionEmphasized)
                                .foregroundStyle(palette.accent)
                        }
                    }
                }

                Spacer(minLength: metrics.spacingXS)

                Button {
                    Haptics.lightTap()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(theme.typography.iconSmall)
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                        .luminaGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fechar exportação")
            }

            // Segmented Liquid Glass format selector: HEIC | JPEG
            HStack(spacing: metrics.spacingXXS) {
                ForEach(ExportFormat.allCases) { format in
                    let isSelected = (selectedFormat == format)
                    Button {
                        guard selectedFormat != format else { return }
                        Haptics.selection()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            selectedFormat = format
                            savedSuccess = false
                            errorMessage = nil
                        }
                    } label: {
                        Text(format.displayName)
                            .font(theme.typography.label)
                            .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(palette.segmentedSelectedFill)
                                        .shadow(color: palette.shadowSoft.opacity(0.35), radius: 2, y: 1)
                                        .matchedGeometryEffect(id: "exportFormatPill", in: formatNamespace)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving || isPreparingShare)
                }
            }
            .padding(3)
            .luminaGlassCapsule(interactive: true)

            if let errorMessage {
                Text(errorMessage)
                    .font(theme.typography.caption)
                    .foregroundStyle(palette.destructive)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Primary 1-tap Save to Photos + Secondary Share action
            VStack(spacing: 10) {
                Button {
                    Task { await performSaveToPhotos() }
                } label: {
                    HStack(spacing: metrics.spacingXS) {
                        if isSaving {
                            ProgressView()
                                .tint(palette.confirmPillText)
                        } else if savedSuccess {
                            Image(systemName: "checkmark.circle.fill")
                                .font(theme.typography.iconOrb)
                                .transition(.scale.combined(with: .opacity))
                        } else {
                            Image(systemName: "square.and.arrow.down")
                                .font(theme.typography.iconMedium)
                        }

                        Text(
                            isSaving
                                ? "Salvando…"
                                : (savedSuccess ? "Salvo na Fototeca" : "Salvar na Fototeca")
                        )
                        .font(theme.typography.bodyEmphasized)
                    }
                    .foregroundStyle(savedSuccess ? palette.textOnPhoto : palette.confirmPillText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        Capsule().fill(savedSuccess ? palette.positive : palette.confirmPillFill)
                    )
                    .animation(.spring(response: 0.34, dampingFraction: 0.82), value: savedSuccess)
                }
                .buttonStyle(.plain)
                .disabled(isSaving || isPreparingShare || !isPhotoReady)

                Button {
                    Task { await performShareSheet() }
                } label: {
                    HStack(spacing: metrics.spacingXS) {
                        if isPreparingShare {
                            ProgressView()
                                .tint(palette.textPrimary)
                        } else {
                            Image(systemName: "square.and.arrow.up")
                                .font(theme.typography.iconMedium)
                        }
                        Text(isPreparingShare ? "Preparando arquivo…" : "Compartilhar…")
                            .font(theme.typography.bodyEmphasized)
                    }
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .contentShape(Capsule())
                    .luminaGlassCapsule(interactive: !(isSaving || isPreparingShare) && isPhotoReady)
                }
                .buttonStyle(.plain)
                .disabled(isSaving || isPreparingShare || !isPhotoReady)
            }
        }
        .padding(.horizontal, metrics.spacingMD + 2)
        .padding(.top, 22)
        .padding(.bottom, metrics.spacingMD)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task(id: isPhotoReady) {
            guard let activePayload = payload else { return }
            previewImage = await ImagePipeline.shared.renderUIImageAsync(
                source: activePayload.ciImage,
                recipe: recipe,
                maxDimension: 220
            )
        }
        .onDisappear {
            cleanupCachedShareFile()
        }
        .sheet(item: $shareActivityURL) { item in
            NativeActivityShareView(activityItems: [item.url])
                .ignoresSafeArea()
        }
        .alert("Acesso à Fototeca", isPresented: $showPermissionAlert) {
            Button("Abrir Ajustes") {
                if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(settingsURL)
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Permita o acesso à Fototeca nos Ajustes do iPhone para salvar suas fotos editadas.")
        }
    }

    // MARK: - Actions (@MainActor)

    @MainActor
    private func performSaveToPhotos() async {
        guard !isSaving, !isPreparingShare else { return }
        isSaving = true
        errorMessage = nil
        savedSuccess = false

        defer {
            isSaving = false
        }

        guard let activePayload = payload else { return }
        let format = selectedFormat

        do {
            let tempURL = try await ExportService.exportToTemporaryFileAsync(
                payload: activePayload,
                recipe: recipe,
                cacheKey: project.id.uuidString,
                format: format,
                quality: fixedExportQuality,
                filePrefix: project.title
            )
            defer {
                try? FileManager.default.removeItem(at: tempURL)
            }

            try await photoService.saveExportedImageFile(at: tempURL)
            Haptics.success()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                savedSuccess = true
            }
        } catch let photoError as PhotoLibraryExportError {
            if photoError == .permissionDenied {
                showPermissionAlert = true
            } else {
                errorMessage = photoError.localizedDescription
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func performShareSheet() async {
        guard !isSaving, !isPreparingShare else { return }
        errorMessage = nil

        if let existingURL = cachedShareFileURL,
           cachedShareFormat == selectedFormat,
           FileManager.default.fileExists(atPath: existingURL.path) {
            shareActivityURL = ShareableFileItem(url: existingURL)
            return
        }

        isPreparingShare = true
        defer { isPreparingShare = false }

        cleanupCachedShareFile()

        guard let activePayload = payload else { return }
        let format = selectedFormat

        do {
            let tempURL = try await ExportService.exportToTemporaryFileAsync(
                payload: activePayload,
                recipe: recipe,
                cacheKey: project.id.uuidString,
                format: format,
                quality: fixedExportQuality,
                filePrefix: project.title
            )
            cachedShareFileURL = tempURL
            cachedShareFormat = format
            shareActivityURL = ShareableFileItem(url: tempURL)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func cleanupCachedShareFile() {
        if let url = cachedShareFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        cachedShareFileURL = nil
        cachedShareFormat = nil
    }
}

private struct ShareableFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct NativeActivityShareView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
