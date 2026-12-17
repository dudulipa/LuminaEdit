import XCTest
@testable import LuminaEditShared

final class EditRecipeCodableTests: XCTestCase {
    private let codec = RecipeStoreCodec()

    func testFullRoundTripRecipePresetAndProject() throws {
        let recipe = EditRecipe(
            exposure: 0.65,
            contrast: 0.22,
            highlights: -0.35,
            shadows: 0.28,
            whites: 0.12,
            blacks: -0.15,
            temperature: 0.18,
            tint: -0.06,
            vibrance: 0.24,
            saturation: -0.08,
            sharpness: 0.40,
            vignette: -0.25,
            textureMode: .silverHalide,
            grainAmount: 0.35,
            grainSize: 0.52,
            styleID: .cinema,
            styleTone: -0.22,
            styleColor: 0.15,
            stylePalette: 0.80,
            appliedPresetID: UUID(),
            presetIntensity: 0.85,
            lutTitle: "Kodak 2383",
            lutFileName: "kodak2383.cube",
            straightenAngle: -2.5,
            quarterTurns: 1,
            flipHorizontal: true,
            flipVertical: false,
            aspectRatio: .fourByFive,
            cropRect: NormalizedRect(x: 0.1, y: 0.05, width: 0.8, height: 0.9)
        )

        let encoded = try codec.encodeRecipe(recipe)
        let decoded = try codec.decodeRecipe(from: encoded)
        XCTAssertEqual(decoded, recipe)

        let preset = PresetItem(name: "Studio Cinema", category: "Cinema", sourceKind: .cubeLUT, recipe: recipe, lutFileName: "kodak2383.cube", lutDimension: 33)
        let presetData = try codec.encodeEnvelope([preset])
        let decodedPresets = try codec.decodeEnvelope([PresetItem].self, from: presetData)
        XCTAssertEqual(decodedPresets.count, 1)
        XCTAssertEqual(decodedPresets.first?.name, "Studio Cinema")
        XCTAssertEqual(decodedPresets.first?.recipe, recipe)

        let project = ProjectDocument(title: "Sunset Ridge", source: .photoLibrary(localIdentifier: "LOCAL-123"), recipe: recipe, pixelWidth: 4032, pixelHeight: 3024, isFavorite: true)
        let projectData = try codec.encodeEnvelope([project])
        let decodedProjects = try codec.decodeEnvelope([ProjectDocument].self, from: projectData)
        XCTAssertEqual(decodedProjects.count, 1)
        XCTAssertEqual(decodedProjects.first?.source, .photoLibrary(localIdentifier: "LOCAL-123"))
        XCTAssertEqual(decodedProjects.first?.recipe, recipe)
    }

    func testBackwardCompatibilityWithPartialAndLegacyJSON() throws {
        // Simulates an older sideload install whose JSON only stored a subset of fields
        let partialJSON = """
        {
          "exposure": 0.75,
          "styleID": "amber",
          "futureUnknownField": "should-be-ignored"
        }
        """.data(using: .utf8)!

        let decoded = try codec.decodeRecipe(from: partialJSON)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.exposure, 0.75, accuracy: 0.0001)
        XCTAssertEqual(decoded.styleID, .amber)
        XCTAssertEqual(decoded.contrast, 0.0, accuracy: 0.0001)
        XCTAssertEqual(decoded.grainSize, 0.35, accuracy: 0.0001)
        XCTAssertEqual(decoded.cropRect, .full)
        XCTAssertEqual(decoded.aspectRatio, .original)

        // Empty JSON object must also decode cleanly without crashing
        let emptyDecoded = try codec.decodeRecipe(from: Data("{}".utf8))
        XCTAssertEqual(emptyDecoded, .neutral)
    }

    func testRecipeHistoryUndoRedoAndDeduplication() {
        var history = RecipeHistory(initial: .neutral, maxDepth: 3)
        XCTAssertFalse(history.canUndo)
        XCTAssertFalse(history.canRedo)

        var r1 = EditRecipe.neutral
        r1.exposure = 0.5
        history.commit(r1)
        history.commit(r1) // Duplicate commit should be ignored
        XCTAssertEqual(history.undoStack.count, 1)

        var r2 = r1
        r2.contrast = 0.3
        history.commit(r2)

        XCTAssertEqual(history.undo(), r1)
        XCTAssertTrue(history.canRedo)
        XCTAssertEqual(history.redo(), r2)
        XCTAssertFalse(history.canRedo)
    }

    func testClampingAndPhotographicStylesCatalog() {
        var extreme = EditRecipe.neutral
        extreme.exposure = 9.0
        extreme.contrast = -4.0
        extreme.straightenAngle = 90.0
        extreme.cropRect = NormalizedRect(x: -0.5, y: 0.95, width: 0.01, height: 2.0)

        let safe = extreme.clamped()
        XCTAssertEqual(safe.exposure, 3.0)
        XCTAssertEqual(safe.contrast, -1.0)
        XCTAssertEqual(safe.straightenAngle, 45.0)
        XCTAssertGreaterThanOrEqual(safe.cropRect.width, 0.08)
        XCTAssertLessThanOrEqual(safe.cropRect.x + safe.cropRect.width, 1.0001)

        // Photographic Styles 3 must have exactly 16 styles (8 Undertones + 8 Moods)
        XCTAssertEqual(PhotographicStyleID.allCases.count, 16)
        XCTAssertEqual(PhotographicStyleID.undertones.count, 8)
        XCTAssertEqual(PhotographicStyleID.moods.count, 8)
        for style in PhotographicStyleID.allCases {
            XCTAssertEqual(style.profile.meshPalette.count, 9, "Style \(style.rawValue) must provide 3x3 MeshGradient colors")
        }
    }
}
