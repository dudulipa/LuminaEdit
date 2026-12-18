import XCTest
@testable import LuminaEditShared

final class EditRecipeCodableTests: XCTestCase {
    private let codec = RecipeStoreCodec()

    func testFullRoundTripRecipeAndProject() throws {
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

        let project = ProjectDocument(
            title: "Sunset Ridge",
            source: .photoLibrary(localIdentifier: "LOCAL-123"),
            recipe: recipe,
            pixelWidth: 4284,
            pixelHeight: 5712,
            isFavorite: true
        )
        let projectData = try codec.encodeEnvelope([project])
        let decodedProjects = try codec.decodeEnvelope([ProjectDocument].self, from: projectData)
        XCTAssertEqual(decodedProjects.count, 1)
        XCTAssertEqual(decodedProjects.first?.source, .photoLibrary(localIdentifier: "LOCAL-123"))
        XCTAssertEqual(decodedProjects.first?.recipe, recipe)
    }

    func testBackwardCompatibilityWithLegacyPresetAndLUTJSON() throws {
        // Simulates an existing on-device JSON saved before Presets/LUT removal (xtool over-the-top update).
        let legacyWithLUTJSON = """
        {
          "schemaVersion": 1,
          "exposure": 0.75,
          "contrast": 0.18,
          "styleID": "gold",
          "styleTone": 0.12,
          "styleColor": 0.20,
          "stylePalette": 0.72,
          "appliedPresetID": "C3000001-0000-4000-8000-000000000001",
          "presetIntensity": 0.85,
          "lutTitle": "Kodak 2383 Warm",
          "lutFileName": "kodak2383.cube",
          "lutId": "legacy-lut-001",
          "presetId": "legacy-preset-001",
          "futureUnknownField": "should-be-ignored"
        }
        """.data(using: .utf8)!

        let decoded = try codec.decodeRecipe(from: legacyWithLUTJSON)
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.exposure, 0.75, accuracy: 0.0001)
        XCTAssertEqual(decoded.contrast, 0.18, accuracy: 0.0001)
        XCTAssertEqual(decoded.styleID, .gold)
        XCTAssertEqual(decoded.styleTone, 0.12, accuracy: 0.0001)
        XCTAssertEqual(decoded.styleColor, 0.20, accuracy: 0.0001)
        XCTAssertEqual(decoded.stylePalette, 0.72, accuracy: 0.0001)
        XCTAssertEqual(decoded.grainSize, 0.35, accuracy: 0.0001)
        XCTAssertEqual(decoded.cropRect, .full)
        XCTAssertEqual(decoded.aspectRatio, .original)

        // Legacy ProjectDocument envelope containing old preset/LUT keys inside its recipe must also decode cleanly.
        let legacyProjectEnvelope = """
        {
          "schemaVersion": 1,
          "savedAt": "2026-01-10T12:00:00Z",
          "payload": [
            {
              "id": "B2000001-0000-4000-8000-000000000099",
              "title": "Foto Antiga com LUT",
              "source": { "kind": "photoLibrary", "value": "ASSET-42" },
              "recipe": {
                "exposure": -0.30,
                "appliedPresetID": "C3000001-0000-4000-8000-000000000001",
                "lutFileName": "old.cube",
                "lutTitle": "Old Cinema",
                "presetId": "p1"
              },
              "pixelWidth": 4284,
              "pixelHeight": 5712
            }
          ]
        }
        """.data(using: .utf8)!

        let projects = try codec.decodeEnvelope([ProjectDocument].self, from: legacyProjectEnvelope)
        XCTAssertEqual(projects.count, 1)
        XCTAssertEqual(projects[0].title, "Foto Antiga com LUT")
        XCTAssertEqual(projects[0].recipe.exposure, -0.30, accuracy: 0.0001)
        XCTAssertEqual(projects[0].resolutionLabel, "4284 × 5712")

        // Empty JSON object must also decode cleanly without crashing.
        let emptyDecoded = try codec.decodeRecipe(from: Data("{}".utf8))
        XCTAssertEqual(emptyDecoded, .neutral)
    }

    func testExportExtentValidationAndSafeDownscale() {
        let validSource = FiniteExtentRect(x: 0, y: 0, width: 4284, height: 5712)
        let infiniteCandidate = FiniteExtentRect(x: -.infinity, y: -.infinity, width: .infinity, height: .infinity)
        let emptyCandidate = FiniteExtentRect(x: 0, y: 0, width: 0, height: 0)

        // Infinite and empty filter outputs must fall back to the finite source bounds.
        let resolvedFromInf = ExportExtentValidator.resolveFiniteExtent(candidate: infiniteCandidate, fallback: validSource)
        XCTAssertEqual(resolvedFromInf, validSource)

        let resolvedFromEmpty = ExportExtentValidator.resolveFiniteExtent(candidate: emptyCandidate, fallback: validSource)
        XCTAssertEqual(resolvedFromEmpty, validSource)

        // Fractional candidate resolves cleanly to finite integral bounds.
        let fractional = FiniteExtentRect(x: 0.2, y: 0.8, width: 1200.3, height: 1500.4)
        let resolvedFractional = ExportExtentValidator.resolveFiniteExtent(candidate: fractional, fallback: validSource)
        XCTAssertEqual(resolvedFractional, FiniteExtentRect(x: 0, y: 0, width: 1201, height: 1501))

        // Both invalid -> nil (caller must abort safely instead of crashing).
        XCTAssertNil(ExportExtentValidator.resolveFiniteExtent(candidate: infiniteCandidate, fallback: emptyCandidate))

        // 24MP (4284 x 5712) stays at full 1.0 resolution under 48MP / 12000px cap.
        let scale24MP = ExportExtentValidator.safeScaleFactor(width: 4284, height: 5712, maxEdge: 12000, maxPixels: 48_000_000)
        XCTAssertEqual(scale24MP, 1.0, accuracy: 0.0001)

        // 63MP photo proportionally downscales into <= 48MP.
        let scale63MP = ExportExtentValidator.safeScaleFactor(width: 9000, height: 7000, maxEdge: 12000, maxPixels: 48_000_000)
        XCTAssertLessThan(scale63MP, 1.0)
        XCTAssertLessThanOrEqual((9000 * scale63MP) * (7000 * scale63MP), 48_000_100)

        // Panorama exceeding GPU maxEdge scales down cleanly to maxEdge.
        let scalePano = ExportExtentValidator.safeScaleFactor(width: 16000, height: 2000, maxEdge: 12000, maxPixels: 48_000_000)
        XCTAssertEqual(scalePano, 0.75, accuracy: 0.0001)
    }

    func testStylePad2DCoordinateAndLensMath() {
        // Center drag triggers magnetic detent at (0, 0).
        let center = StylePad2DMath.coordinates(x: 89, y: 87, width: 176, height: 176, detentRadius: 0.08)
        XCTAssertTrue(center.snappedToCenter)
        XCTAssertEqual(center.color, 0.0, accuracy: 0.0001)
        XCTAssertEqual(center.tone, 0.0, accuracy: 0.0001)

        // Top-right corner -> (+1, +1); bottom-left corner -> (-1, -1).
        let topRight = StylePad2DMath.coordinates(x: 200, y: -20, width: 176, height: 176)
        XCTAssertFalse(topRight.snappedToCenter)
        XCTAssertEqual(topRight.color, 1.0, accuracy: 0.0001)
        XCTAssertEqual(topRight.tone, 1.0, accuracy: 0.0001)

        let bottomLeft = StylePad2DMath.coordinates(x: -10, y: 200, width: 176, height: 176)
        XCTAssertEqual(bottomLeft.color, -1.0, accuracy: 0.0001)
        XCTAssertEqual(bottomLeft.tone, -1.0, accuracy: 0.0001)

        // Round-trip mapping into normalized UI coordinates.
        let norm = StylePad2DMath.normalizedPoint(color: 0.5, tone: -0.5)
        XCTAssertEqual(norm.nx, 0.75, accuracy: 0.0001)
        XCTAssertEqual(norm.ny, 0.75, accuracy: 0.0001)

        // Proximity lens falloff is 1.0 at finger center, monotonically decreasing, and 0 beyond radius.
        let atZero = StylePad2DMath.lensInfluence(distance: 0, radius: 60)
        let atQuarter = StylePad2DMath.lensInfluence(distance: 15, radius: 60)
        let atHalf = StylePad2DMath.lensInfluence(distance: 30, radius: 60)
        let atEdge = StylePad2DMath.lensInfluence(distance: 60, radius: 60)
        let beyond = StylePad2DMath.lensInfluence(distance: 90, radius: 60)
        XCTAssertEqual(atZero, 1.0, accuracy: 0.0001)
        XCTAssertGreaterThan(atZero, atQuarter)
        XCTAssertGreaterThan(atQuarter, atHalf)
        XCTAssertGreaterThan(atHalf, atEdge)
        XCTAssertEqual(atEdge, 0.0, accuracy: 0.0001)
        XCTAssertEqual(beyond, 0.0, accuracy: 0.0001)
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

    func testClampingAndPhotographicStylesCarouselOrder() {
        var extreme = EditRecipe.neutral
        extreme.exposure = 9.0
        extreme.contrast = -.infinity
        extreme.saturation = .nan
        extreme.straightenAngle = 90.0
        extreme.cropRect = NormalizedRect(x: -0.5, y: 0.95, width: 0.01, height: 2.0)

        let safe = extreme.clamped()
        XCTAssertEqual(safe.exposure, 3.0)
        XCTAssertEqual(safe.contrast, 0.0)
        XCTAssertEqual(safe.saturation, 0.0)
        XCTAssertEqual(safe.straightenAngle, 45.0)
        XCTAssertGreaterThanOrEqual(safe.cropRect.width, 0.08)
        XCTAssertLessThanOrEqual(safe.cropRect.x + safe.cropRect.width, 1.0001)

        // Photographic Styles must have 16 styles ordered: 7 non-standard Undertones | Standard | 8 Moods.
        let order = PhotographicStyleID.carouselOrder
        XCTAssertEqual(order.count, 16)
        XCTAssertEqual(PhotographicStyleID.nonStandardUndertones.count, 7)
        XCTAssertEqual(order[7], .standard)
        XCTAssertEqual(PhotographicStyleID.moods.count, 8)
        for style in order {
            XCTAssertEqual(style.profile.meshPalette.count, 9, "Style \(style.rawValue) must provide 3x3 MeshGradient colors")
        }
    }
}
