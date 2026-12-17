import SwiftUI
import LuminaEditShared

public enum RootTab: String, CaseIterable, Identifiable, Sendable {
    case home
    case device
    case edits

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Início"
        case .device: return "Galeria"
        case .edits: return "Edições"
        }
    }

    public var iconName: String {
        switch self {
        case .home: return "sparkles.rectangle.stack"
        case .device: return "photo.on.rectangle"
        case .edits: return "slider.horizontal.below.square.filled.and.square"
        }
    }
}

public enum EditorToolTab: String, CaseIterable, Identifiable, Sendable {
    case adjustments
    case styles
    case presets
    case crop

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .adjustments: return "Ajustes"
        case .styles: return "Estilos"
        case .presets: return "Presets"
        case .crop: return "Corte"
        }
    }

    public var iconName: String {
        switch self {
        case .adjustments: return "dial.medium"
        case .styles: return "circle.grid.2x2"
        case .presets: return "camera.filters"
        case .crop: return "crop.rotate"
        }
    }
}

public enum MockEditorScenario: String, Sendable {
    case adjustments
    case stylesPad
    case presets
    case crop
    case export
}

public struct LaunchConfiguration: Sendable {
    public let useMockData: Bool
    public let initialTab: RootTab
    public let openEditorOnLaunch: Bool
    public let themeOverride: AppThemeMode?
    public let mockScenario: MockEditorScenario?

    public static func fromProcessArguments(_ args: [String] = ProcessInfo.processInfo.arguments) -> LaunchConfiguration {
        let useMock = args.contains("-useMockData")

        func value(after flag: String) -> String? {
            guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
            return args[idx + 1]
        }

        let tabArg = value(after: "-initialTab")?.lowercased()
        let openEditor = (tabArg == "editor")
        let initialTab: RootTab
        switch tabArg {
        case "device": initialTab = .device
        case "edits": initialTab = .edits
        default: initialTab = .home
        }

        let themeOverride = value(after: "-appTheme").flatMap { AppThemeMode(launchArgument: $0) }

        let scenario: MockEditorScenario?
        switch value(after: "-mockScenario")?.lowercased() {
        case "adjustments": scenario = .adjustments
        case "stylespad", "styles": scenario = .stylesPad
        case "presets": scenario = .presets
        case "crop": scenario = .crop
        case "export": scenario = .export
        default: scenario = nil
        }

        return LaunchConfiguration(
            useMockData: useMock,
            initialTab: initialTab,
            openEditorOnLaunch: openEditor || scenario != nil,
            themeOverride: themeOverride,
            mockScenario: scenario
        )
    }
}

@main
struct LuminaEditApp: App {
    private let config: LaunchConfiguration
    @State private var themeManager: ThemeManager
    @State private var photoService: PhotoLibraryService
    @State private var repository: ProjectRepository

    init() {
        let cfg = LaunchConfiguration.fromProcessArguments()
        self.config = cfg
        self._themeManager = State(initialValue: ThemeManager(overrideMode: cfg.themeOverride))
        self._photoService = State(initialValue: PhotoLibraryService(useMockData: cfg.useMockData))
        self._repository = State(initialValue: ProjectRepository(useMockData: cfg.useMockData))
    }

    var body: some Scene {
        WindowGroup {
            MainTabShell(launchConfig: config)
                .environment(themeManager)
                .environment(photoService)
                .environment(repository)
                .preferredColorScheme(themeManager.palette.preferredColorScheme)
                .tint(themeManager.palette.accent)
        }
    }
}
