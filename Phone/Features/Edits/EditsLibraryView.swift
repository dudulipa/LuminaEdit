import SwiftUI
import LuminaEditShared

/// Non-destructive darkroom archive with copy/paste recipe, duplicate, favorite, and instant reopen.
public struct EditsLibraryView: View {
    @Environment(ThemeManager.self) private var theme
    @Environment(PhotoLibraryService.self) private var photoService
    @Environment(ProjectRepository.self) private var repository

    let onOpenProject: (ProjectDocument) -> Void
    let onSwitchToDevice: () -> Void

    @State private var thumbnails: [UUID: UIImage] = [:]
    @State private var toastMessage: String?

    public var body: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        ZStack(alignment: .top) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: metrics.spacingMD) {
                    headerBar

                    if repository.copiedRecipe != nil {
                        copiedRecipeBanner
                    }

                    if repository.projects.isEmpty {
                        emptyArchiveState
                    } else {
                        LazyVGrid(
                            columns: [
                                GridItem(.flexible(), spacing: metrics.spacingSM),
                                GridItem(.flexible(), spacing: metrics.spacingSM)
                            ],
                            spacing: metrics.spacingMD
                        ) {
                            ForEach(repository.projects) { project in
                                projectCard(project)
                            }
                        }
                    }
                }
                .padding(.horizontal, metrics.spacingMD)
                .padding(.top, metrics.spacingSM)
                .padding(.bottom, metrics.dockHeight + 62)
            }
            .background(palette.canvas.ignoresSafeArea())

            if let toastMessage {
                LuminaTelemetryBadge(toastMessage, emphasized: true)
                    .padding(.top, metrics.spacingSM)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task(id: repository.projects) {
            await renderProjectThumbnails()
        }
    }

    private var headerBar: some View {
        let palette = theme.palette

        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Edições")
                    .font(theme.typography.screenTitle)
                    .foregroundStyle(palette.textPrimary)
                Text("\(repository.projects.count) projetos não destrutivos")
                    .font(theme.typography.telemetrySmall)
                    .foregroundStyle(palette.textTertiary)
            }
            Spacer()
        }
    }

    private var copiedRecipeBanner: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return HStack(spacing: metrics.spacingSM) {
            Image(systemName: "doc.on.clipboard")
                .font(theme.typography.label)
                .foregroundStyle(palette.accent)

            Text("Receita copiada — use ••• em outro projeto para colar.")
                .font(theme.typography.caption)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)

            Spacer(minLength: 4)

            Button("Limpar") {
                Haptics.lightTap()
                repository.copiedRecipe = nil
            }
            .font(theme.typography.captionEmphasized)
            .foregroundStyle(palette.accent)
        }
        .padding(.horizontal, metrics.spacingSM)
        .padding(.vertical, metrics.spacingXS + 2)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.radiusSM, style: .continuous)
                .strokeBorder(palette.hairlineStrong, lineWidth: metrics.hairline)
        )
    }

    private func projectCard(_ project: ProjectDocument) -> some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(alignment: .leading, spacing: metrics.spacingXS) {
            Button {
                Haptics.lightTap()
                onOpenProject(project)
            } label: {
                Color.clear
                    .frame(height: 186)
                    .frame(maxWidth: .infinity)
                    .background {
                        if let img = thumbnails[project.id] {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            palette.surfaceElevated
                        }
                    }
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        HStack {
                            if let firstTag = project.recipe.summaryTags.first {
                                LuminaTelemetryBadge(firstTag, overPhoto: true)
                            }
                            Spacer()
                            if project.isFavorite {
                                Image(systemName: "heart.fill")
                                    .font(theme.typography.badgeMicro)
                                    .foregroundStyle(palette.accent)
                                    .padding(6)
                                    .background(palette.photoScrimBottom.opacity(0.65), in: Circle())
                            }
                        }
                        .padding(8)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: metrics.hairline)
                    )
            }
            .buttonStyle(.plain)

            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.title)
                        .font(theme.typography.cardTitle)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                    Text(project.recipe.summaryTags.isEmpty ? "Original · \(project.resolutionLabel)" : project.recipe.summaryTags.prefix(2).joined(separator: " · "))
                        .font(theme.typography.telemetrySmall)
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Menu {
                    Button("Abrir no Editor", systemImage: "slider.horizontal.3") {
                        onOpenProject(project)
                    }
                    Button("Copiar Ajustes", systemImage: "doc.on.doc") {
                        repository.copiedRecipe = project.recipe
                        showToast("Ajustes copiados")
                    }
                    if repository.copiedRecipe != nil {
                        Button("Colar Ajustes", systemImage: "doc.on.clipboard") {
                            repository.pasteCopiedRecipe(to: project.id)
                            showToast("Ajustes aplicados")
                        }
                    }
                    Button("Duplicar Projeto", systemImage: "plus.square.on.square") {
                        repository.duplicateProject(project)
                        showToast("Projeto duplicado")
                    }
                    Button(project.isFavorite ? "Remover Favorito" : "Favoritar", systemImage: project.isFavorite ? "heart.slash" : "heart") {
                        repository.toggleFavorite(projectID: project.id)
                    }
                    Divider()
                    Button("Excluir", systemImage: "trash", role: .destructive) {
                        repository.deleteProject(id: project.id)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(theme.typography.label)
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(palette.surfaceElevated, in: Circle())
                }
                .accessibilityLabel("Opções do projeto \(project.title)")
            }
            .padding(.horizontal, 2)
        }
    }

    private var emptyArchiveState: some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(spacing: metrics.spacingMD) {
            Image(systemName: "film.stack")
                .font(theme.typography.emptyStateIcon)
                .foregroundStyle(palette.accent)
            Text("Seu arquivo de laboratório está vazio")
                .font(theme.typography.sectionTitle)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
            Text("Cada foto editada no LuminaEdit gera uma receita não destrutiva salva aqui para revisitar a qualquer hora.")
                .font(theme.typography.body)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
            LuminaGlassPillButton("Explorar Galeria", systemName: "photo.on.rectangle", prominent: true) {
                onSwitchToDevice()
            }
        }
        .padding(.vertical, metrics.spacingXL)
        .frame(maxWidth: .infinity)
    }

    private func showToast(_ text: String) {
        Haptics.success()
        withAnimation(.snappy(duration: 0.25)) {
            toastMessage = text
        }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeOut(duration: 0.25)) {
                if toastMessage == text {
                    toastMessage = nil
                }
            }
        }
    }

    private func renderProjectThumbnails() async {
        var next: [UUID: UIImage] = [:]
        for project in repository.projects {
            let key = "project_\(project.id)_\(project.recipe.hashValue)_420"
            if let cached = ImagePipeline.shared.cachedPreview(forKey: key) {
                next[project.id] = cached
            } else if let ci = await photoService.loadPreviewCIImage(for: project.source, maxDimension: 420),
                      let img = await ImagePipeline.shared.renderUIImageAsync(source: ci, recipe: project.recipe, maxDimension: 420, cacheKey: key) {
                next[project.id] = img
            }
        }
        thumbnails = next
    }
}
