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
            grainAmount: 0.35,
            grainSize: 0.52,
            styleID: .dramatic,
            styleTone: -22,
            styleColor: 15,
            stylePalette: 80,
            textureMode: .film,
            textureIntensity: 68,
            isGrainEnabled: true,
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

    func testBackwardCompatibilityWithLegacyV1PresetLUTAndMissingTextureFields() throws {
        // Simulates an existing on-device v1 JSON saved before Presets removal & Styles 3 Texture fields.
        let legacyV1JSON = """
        {
          "schemaVersion": 1,
          "exposure": 0.75,
          "contrast": 0.18,
          "styleID": "cinema",
          "styleTone": -0.20,
          "styleColor": 0.15,
          "stylePalette": 0.72,
          "textureMode": "fineFilm",
          "appliedPresetID": "C3000001-0000-4000-8000-000000000001",
          "presetIntensity": 0.85,
          "lutTitle": "Kodak 2383 Warm",
          "lutFileName": "kodak2383.cube",
          "lutId": "legacy-lut-001",
          "presetId": "legacy-preset-001",
          "futureUnknownField": "should-be-ignored"
        }
        """.data(using: .utf8)!

        let decoded = try codec.decodeRecipe(from: legacyV1JSON)
        XCTAssertEqual(decoded.schemaVersion, EditRecipe.currentSchemaVersion)
        XCTAssertEqual(decoded.exposure, 0.75, accuracy: 0.0001)
        XCTAssertEqual(decoded.contrast, 0.18, accuracy: 0.0001)
        // Legacy "cinema" migrates cleanly to .dramatic; normalized v1 values migrate to -100...100 / 0...100
        XCTAssertEqual(decoded.styleID, .dramatic)
        XCTAssertEqual(decoded.styleTone, -20.0, accuracy: 0.01)
        XCTAssertEqual(decoded.styleColor, 15.0, accuracy: 0.01)
        XCTAssertEqual(decoded.stylePalette, 72.0, accuracy: 0.01)
        XCTAssertEqual(decoded.textureMode, .film)
        XCTAssertEqual(decoded.textureIntensity, PhotoTextureMode.film.defaultIntensity, accuracy: 0.01)
        XCTAssertTrue(decoded.isGrainEnabled)
        XCTAssertEqual(decoded.cropRect, .full)

        // Legacy "luminousBW" migrates cleanly to .mutedBW with styleColor locked at 0.
        let legacyBWJSON = """
        {
          "styleID": "luminousBW",
          "styleTone": 0.22,
          "styleColor": 0.45,
          "textureMode": "none"
        }
        """.data(using: .utf8)!
        let decodedBW = try codec.decodeRecipe(from: legacyBWJSON)
        XCTAssertEqual(decodedBW.styleID, .mutedBW)
        XCTAssertEqual(decodedBW.styleColor, 0.0, accuracy: 0.0001)
        XCTAssertEqual(decodedBW.textureMode, .standard)
        XCTAssertFalse(decodedBW.isGrainEnabled)

        // Legacy ProjectDocument envelope containing old preset/LUT keys inside its recipe must decode cleanly.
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

    func testOfficial16PhotographicStylesAndCombinedLabels() {
        // 16 official styles: 7 Undertones (Subtons) + 9 Moods (Atmosferas)
        XCTAssertEqual(PhotographicStyleID.allCases.count, 16)
        XCTAssertEqual(PhotographicStyleID.undertones.count, 7)
        XCTAssertEqual(PhotographicStyleID.nonStandardUndertones.count, 6)
        XCTAssertEqual(PhotographicStyleID.moods.count, 9)

        // Carousel ordering: Subtons (6) | Padrão (index 6) | Atmosferas (9)
        let order = PhotographicStyleID.carouselOrder
        XCTAssertEqual(order.count, 16)
        XCTAssertEqual(order[6], .standard)

        // Monochrome flags must be true ONLY for mutedBW and starkBW
        let monoStyles = PhotographicStyleID.allCases.filter { $0.profile.isMonochrome }
        XCTAssertEqual(Set(monoStyles), Set([.mutedBW, .starkBW]))

        for style in PhotographicStyleID.allCases {
            let p = style.profile
            XCTAssertFalse(p.displayName.isEmpty)
            XCTAssertEqual(p.uppercaseLabel, p.displayName.uppercased())
            XCTAssertEqual(p.padPalette.count, 4, "Style \(style.rawValue) must define 4 corner colors")
            XCTAssertEqual(p.meshPalette.count, 9, "Style \(style.rawValue) must synthesize 3x3 mesh colors")
            if p.isMonochrome {
                XCTAssertEqual(p.defaultColor, 0.0, "Monochrome style \(style.rawValue) must default color to 0")
            }
        }

        // Official combined badge labels
        XCTAssertEqual(
            PhotoStyleBadgeFormatter.combinedUppercaseLabel(styleID: .gold, textureMode: .standard, isGrainEnabled: false),
            "OURO"
        )
        XCTAssertEqual(
            PhotoStyleBadgeFormatter.combinedUppercaseLabel(styleID: .dramatic, textureMode: .film, isGrainEnabled: true),
            "DRAMÁTICO + FILME"
        )
        XCTAssertEqual(
            PhotoStyleBadgeFormatter.combinedUppercaseLabel(styleID: .gold, textureMode: .softSkin, isGrainEnabled: false),
            "OURO + PELE SUAVE"
        )
        XCTAssertEqual(
            PhotoStyleBadgeFormatter.combinedUppercaseLabel(styleID: .quiet, textureMode: .glow, isGrainEnabled: false),
            "SILENCIOSO + BRILHO"
        )
        XCTAssertEqual(
            PhotoStyleBadgeFormatter.combinedUppercaseLabel(styleID: .gold, textureMode: .standard, isGrainEnabled: true),
            "OURO + GRANULAÇÃO"
        )
    }

    func testFilmAutoEnablesGrainAndIndependentGrainToggle() {
        var recipe = EditRecipe.neutral
        recipe.applyStyle(.dramatic)
        XCTAssertEqual(recipe.textureMode, .standard)
        XCTAssertFalse(recipe.isGrainEnabled)
        XCTAssertEqual(recipe.combinedStyleBadgeLabel, "DRAMÁTICO")

        // Official rule: selecting .film automatically activates isGrainEnabled = true
        recipe.applyTextureMode(.film)
        XCTAssertEqual(recipe.textureMode, .film)
        XCTAssertTrue(recipe.isGrainEnabled)
        XCTAssertGreaterThan(recipe.textureIntensity, 0)
        XCTAssertEqual(recipe.combinedStyleBadgeLabel, "DRAMÁTICO + FILME")

        // User can subsequently disable Grain independently while keeping Film active
        recipe.isGrainEnabled = false
        XCTAssertEqual(recipe.textureMode, .film)
        XCTAssertFalse(recipe.isGrainEnabled)
        XCTAssertEqual(recipe.combinedStyleBadgeLabel, "DRAMÁTICO + FILME")

        // Returning texture to .standard and turning Grain on independently shows "+ GRANULAÇÃO"
        recipe.applyTextureMode(.standard)
        recipe.isGrainEnabled = true
        recipe.applyStyle(.gold)
        XCTAssertEqual(recipe.textureIntensity, 0)
        XCTAssertEqual(recipe.combinedStyleBadgeLabel, "OURO + GRANULAÇÃO")

        // Monochrome style locks styleColor to 0 even if non-zero is written
        recipe.applyStyle(.starkBW)
        recipe.styleColor = 42
        let clampedMono = recipe.clamped()
        XCTAssertEqual(clampedMono.styleColor, 0.0, accuracy: 0.0001)
    }

    func testExportExtentValidationAndSafeDownscale() {
        let validSource = FiniteExtentRect(x: 0, y: 0, width: 4284, height: 5712)
        let infiniteCandidate = FiniteExtentRect(x: -.infinity, y: -.infinity, width: .infinity, height: .infinity)
        let emptyCandidate = FiniteExtentRect(x: 0, y: 0, width: 0, height: 0)

        XCTAssertEqual(
            ExportExtentValidator.resolveFiniteExtent(candidate: infiniteCandidate, fallback: validSource),
            validSource
        )
        XCTAssertEqual(
            ExportExtentValidator.resolveFiniteExtent(candidate: emptyCandidate, fallback: validSource),
            validSource
        )
        XCTAssertNil(
            ExportExtentValidator.resolveFiniteExtent(candidate: infiniteCandidate, fallback: emptyCandidate)
        )

        let scale24MP = ExportExtentValidator.safeScaleFactor(width: 4284, height: 5712, maxEdge: 12000, maxPixels: 48_000_000)
        XCTAssertEqual(scale24MP, 1.0, accuracy: 0.0001)

        let scale63MP = ExportExtentValidator.safeScaleFactor(width: 9000, height: 7000, maxEdge: 12000, maxPixels: 48_000_000)
        XCTAssertLessThan(scale63MP, 1.0)
        XCTAssertLessThanOrEqual((9000 * scale63MP) * (7000 * scale63MP), 48_000_100)

        let scalePano = ExportExtentValidator.safeScaleFactor(width: 16000, height: 2000, maxEdge: 12000, maxPixels: 48_000_000)
        XCTAssertEqual(scalePano, 0.75, accuracy: 0.0001)
    }

    func testStylePad2DCoordinateMonochromeLockAndLensMath() {
        // Center drag triggers magnetic detent at (0, 0).
        let center = StylePad2DMath.coordinates(x: 89, y: 87, width: 176, height: 176, detentRadius: 8.0)
        XCTAssertTrue(center.snappedToCenter)
        XCTAssertEqual(center.color, 0.0, accuracy: 0.001)
        XCTAssertEqual(center.tone, 0.0, accuracy: 0.001)

        // Top-right corner -> (+100, +100); bottom-left corner -> (-100, -100).
        let topRight = StylePad2DMath.coordinates(x: 200, y: -20, width: 176, height: 176)
        XCTAssertEqual(topRight.color, 100.0, accuracy: 0.001)
        XCTAssertEqual(topRight.tone, 100.0, accuracy: 0.001)

        // Monochrome lock forces X (color) strictly to 0 regardless of horizontal drag.
        let monoDrag = StylePad2DMath.coordinates(x: 160, y: 20, width: 176, height: 176, isMonochrome: true)
        XCTAssertEqual(monoDrag.color, 0.0, accuracy: 0.001)
        XCTAssertGreaterThan(monoDrag.tone, 50.0)

        // Round-trip mapping into normalized UI coordinates.
        let norm = StylePad2DMath.normalizedPoint(color: 50.0, tone: -50.0)
        XCTAssertEqual(norm.nx, 0.75, accuracy: 0.001)
        XCTAssertEqual(norm.ny, 0.75, accuracy: 0.001)

        // Proximity lens falloff peaks at 1.0 at distance 0, monotonically decreases, and hits 0 at radius.
        let atZero = StylePad2DMath.lensInfluence(distance: 0, radius: 60)
        let atQuarter = StylePad2DMath.lensInfluence(distance: 15, radius: 60)
        let atHalf = StylePad2DMath.lensInfluence(distance: 30, radius: 60)
        let atEdge = StylePad2DMath.lensInfluence(distance: 60, radius: 60)
        XCTAssertEqual(atZero, 1.0, accuracy: 0.0001)
        XCTAssertGreaterThan(atZero, atQuarter)
        XCTAssertGreaterThan(atQuarter, atHalf)
        XCTAssertGreaterThan(atHalf, atEdge)
        XCTAssertEqual(atEdge, 0.0, accuracy: 0.0001)
    }

    func testRecipeHistoryUndoRedoAndClamping() {
        var history = RecipeHistory(initial: .neutral, maxDepth: 3)
        var r1 = EditRecipe.neutral
        r1.exposure = 0.5
        history.commit(r1)
        history.commit(r1)
        XCTAssertEqual(history.undoStack.count, 1)

        var r2 = r1
        r2.contrast = 0.3
        history.commit(r2)

        XCTAssertEqual(history.undo(), r1)
        XCTAssertEqual(history.redo(), r2)

        var extreme = EditRecipe.neutral
        extreme.exposure = 9.0
        extreme.styleTone = 250
        extreme.styleColor = -250
        extreme.stylePalette = 180
        extreme.textureMode = .glow
        extreme.textureIntensity = 150
        extreme.saturation = .nan
        let safe = extreme.clamped()
        XCTAssertEqual(safe.exposure, 3.0)
        XCTAssertEqual(safe.styleTone, 100.0)
        XCTAssertEqual(safe.styleColor, -100.0)
        XCTAssertEqual(safe.stylePalette, 100.0)
        XCTAssertEqual(safe.textureIntensity, 100.0)
        XCTAssertEqual(safe.saturation, 0.0)
    }
}
