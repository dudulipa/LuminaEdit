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
            ScrollView {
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
            }
            .scrollIndicators(.hidden)
            .contentMargins(.vertical, metrics.spacingSM, for: .scrollContent)
            .background(palette.canvas.ignoresSafeArea())

            if let toastMessage {
                LuminaPhotoBadge(toastMessage)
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
                    .accessibilityAddTraits(.isHeader)
                Text(repository.projects.count == 1 ? "1 edição" : "\(repository.projects.count) edições")
                    .font(theme.typography.telemetrySmall)
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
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
                .foregroundStyle(palette.textSecondary)

            Text("Ajustes copiados. Cole pelo menu ••• de outra edição.")
                .font(theme.typography.caption)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)

            Spacer(minLength: 4)

            Button("Limpar") {
                Haptics.lightTap()
                repository.copiedRecipe = nil
            }
            .font(theme.typography.captionEmphasized)
            .foregroundStyle(palette.textPrimary)
        }
        .padding(.horizontal, metrics.spacingSM)
        .padding(.vertical, metrics.spacingXS + 2)
        .luminaGlassCard(cornerRadius: metrics.radiusMD)
    }

    private func projectCard(_ project: ProjectDocument) -> some View {
        let palette = theme.palette
        let metrics = theme.metrics

        return VStack(alignment: .leading, spacing: metrics.spacingXS) {
            Button {
                Haptics.lightTap()
                onOpenProject(project)
            } label: {
                palette.surfaceElevated
                    .frame(height: metrics.projectCardHeight)
                    .overlay {
                        if let img = thumbnails[project.id] {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .transition(.opacity)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: metrics.radiusMD, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        if project.isFavorite {
                            Image(systemName: "heart.fill")
                                .font(theme.typography.iconSmall)
                                .foregroundStyle(palette.textOnPhoto)
                                .shadow(color: palette.shadowSoft, radius: 3)
                                .padding(metrics.spacingSM)
                                .accessibilityLabel("Favorita")
                        }
                    }
            }
            .buttonStyle(.plain)

            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(project.title)
                        .font(theme.typography.cardTitle)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                    Text(project.recipe.summaryTags.first ?? "Original")
                        .font(theme.typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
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
                        .frame(width: metrics.touchTarget, height: metrics.touchTarget, alignment: .topTrailing)
                        .padding(.top, 2)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Opções do projeto \(project.title)")
            }
            .padding(.horizontal, 2)
        }
    }

    private var emptyArchiveState: some View {
        ContentUnavailableView {
            Label("Nenhuma edição ainda", systemImage: "square.stack")
        } description: {
            Text("Cada foto editada fica salva aqui para você retomar quando quiser. O original nunca muda.")
        } actions: {
            LuminaGlassPillButton("Abrir Galeria", systemName: "photo.on.rectangle", prominent: true, action: onSwitchToDevice)
        }
        .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height * 0.7 }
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
            guard !Task.isCancelled else { return }
            next[project.id] = await photoService.projectPreview(project, maxDimension: 640)
        }
        thumbnails = next
    }
}
