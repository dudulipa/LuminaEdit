import XCTest
@testable import LuminaEditShared

final class EditRecipeCodableTests: XCTestCase {
    private let codec = RecipeStoreCodec()

    /// A value this build does not know (from a newer or older build) must not make the whole projects file unreadable.
    func testUnknownAspectRatioAndSourceKindDoNotFailProjectsFile() throws {
        let json = """
        {
          "schemaVersion": 1,
          "savedAt": "2026-12-19T12:00:00Z",
          "payload": [
            {
              "id": "7D4C2E2A-8F5B-4B1A-9C55-3E1D2F6A7B10",
              "title": "Praia",
              "source": { "kind": "iCloudShared", "value": "abc" },
              "recipe": { "schemaVersion": 3, "exposure": 0.4, "aspectRatio": "twentyOneByNine" }
            },
            {
              "id": "1B2C3D4E-5F60-4718-8293-A4B5C6D7E8F9",
              "title": "Montanha",
              "source": { "kind": "photoLibrary", "value": "XYZ/L0/001" },
              "recipe": { "schemaVersion": 3, "styleID": "amber" }
            }
          ]
        }
        """
        let projects = try codec.decodeEnvelope([ProjectDocument].self, from: Data(json.utf8))
        XCTAssertEqual(projects.count, 2)
        XCTAssertEqual(projects[0].recipe.aspectRatio, .original)
        XCTAssertEqual(projects[0].recipe.exposure, 0.4, accuracy: 0.0001)
        XCTAssertEqual(projects[1].source, .photoLibrary(localIdentifier: "XYZ/L0/001"))
        XCTAssertEqual(projects[1].recipe.styleID, .amber)
    }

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
            grainIntensity: 62.0,
            grainSize: 52.0,
            styleID: .dramatic,
            styleTone: -38.0,
            styleColor: 9.5,
            stylePalette: 100.0,
            textureMode: .film,
            textureIntensity: 50.0,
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

    func testBackwardCompatibilityWithLegacyV1AndV2PresetLUTAndMissingTextureFields() throws {
        // Legacy v1 JSON saved before Presets removal & Texture fields (tone/color in -1...1, palette in 0...1)
        let legacyV1JSON = """
        {
          "schemaVersion": 1,
          "exposure": 0.75,
          "contrast": 0.18,
          "styleID": "cinema",
          "styleTone": -0.40,
          "styleColor": 0.20,
          "stylePalette": 0.72,
          "textureMode": "fineFilm",
          "grainSize": 0.45,
          "appliedPresetID": "C3000001-0000-4000-8000-000000000001",
          "presetIntensity": 0.85,
          "lutTitle": "Kodak 2383 Warm",
          "lutFileName": "kodak2383.cube",
          "lutId": "legacy-lut-001",
          "presetId": "legacy-preset-001",
          "futureUnknownField": "should-be-ignored"
        }
        """.data(using: .utf8)!

        let decodedV1 = try codec.decodeRecipe(from: legacyV1JSON)
        XCTAssertEqual(decodedV1.schemaVersion, EditRecipe.currentSchemaVersion)
        XCTAssertEqual(decodedV1.exposure, 0.75, accuracy: 0.0001)
        XCTAssertEqual(decodedV1.styleID, .dramatic)
        XCTAssertEqual(decodedV1.styleTone, -20.0, accuracy: 0.01)
        XCTAssertEqual(decodedV1.styleColor, 10.0, accuracy: 0.01)
        XCTAssertEqual(decodedV1.stylePalette, 72.0, accuracy: 0.01)
        XCTAssertEqual(decodedV1.textureMode, .film)
        XCTAssertEqual(decodedV1.textureIntensity, PhotoTextureMode.film.defaultIntensity, accuracy: 0.01)
        XCTAssertTrue(decodedV1.isGrainEnabled)
        XCTAssertEqual(decodedV1.grainSize, 45.0, accuracy: 0.01)

        // Legacy v2 JSON (-100...100 tone/color scale) migrates cleanly into v3 (-50...50)
        let legacyV2JSON = """
        {
          "schemaVersion": 2,
          "styleID": "gold",
          "styleTone": 20.0,
          "styleColor": 10.0,
          "stylePalette": 85.0,
          "textureMode": "softSkin",
          "textureIntensity": 30.0,
          "isGrainEnabled": false,
          "grainSize": 0.50
        }
        """.data(using: .utf8)!

        let decodedV2 = try codec.decodeRecipe(from: legacyV2JSON)
        XCTAssertEqual(decodedV2.schemaVersion, EditRecipe.currentSchemaVersion)
        XCTAssertEqual(decodedV2.styleID, .gold)
        XCTAssertEqual(decodedV2.styleTone, 10.0, accuracy: 0.01)
        XCTAssertEqual(decodedV2.styleColor, 5.0, accuracy: 0.01)
        XCTAssertEqual(decodedV2.stylePalette, 85.0, accuracy: 0.01)
        XCTAssertEqual(decodedV2.textureMode, .softSkin)
        XCTAssertEqual(decodedV2.textureIntensity, 30.0, accuracy: 0.01)
        XCTAssertEqual(decodedV2.grainSize, 50.0, accuracy: 0.01)

        // Legacy "luminousBW" migrates cleanly to .mutedBW with styleColor locked at 0
        let legacyBWJSON = """
        {
          "styleID": "luminousBW",
          "styleTone": 0.40,
          "styleColor": 0.45,
          "textureMode": "none"
        }
        """.data(using: .utf8)!
        let decodedBW = try codec.decodeRecipe(from: legacyBWJSON)
        XCTAssertEqual(decodedBW.styleID, .mutedBW)
        XCTAssertEqual(decodedBW.styleColor, 0.0, accuracy: 0.0001)
        XCTAssertEqual(decodedBW.textureMode, .standard)
        XCTAssertFalse(decodedBW.isGrainEnabled)

        // Empty JSON object decodes cleanly to neutral without crashing
        let emptyDecoded = try codec.decodeRecipe(from: Data("{}".utf8))
        XCTAssertEqual(emptyDecoded, .neutral)
    }

    func testOfficial16PhotographicStylesExactOrderNamesBadgesAndDefaults() {
        let expectedOrder: [PhotographicStyleID] = [
            // 1...6 SUBTONS
            .coolRose, .neutral, .bright, .roseGold, .gold, .amber,
            // 7 PADRÃO
            .standard,
            // 8...16 AMBIENTE
            .natural, .vibrant, .luminous, .dramatic, .quiet, .cozy, .ethereal, .mutedBW, .starkBW
        ]
        XCTAssertEqual(PhotographicStyleID.carouselOrder, expectedOrder)
        XCTAssertEqual(PhotographicStyleID.allCases.count, 16)
        XCTAssertEqual(PhotographicStyleID.undertones.count, 6)
        XCTAssertEqual(PhotographicStyleID.moods.count, 9)

        let expectedNames: [String] = [
            "ROSA FRIO", "NEUTRO", "LUMINOSO", "OURO ROSA", "DOURADO", "ÂMBAR",
            "PADRÃO",
            "NATURAL", "VIBRANTE", "LUMINOSO", "DRAMÁTICO", "DISCRETO", "ACONCHEGANTE", "ETÉREO", "P&B SUAVE", "P&B INTENSO"
        ]
        XCTAssertEqual(PhotographicStyleID.carouselOrder.map(\.profile.uppercaseLabel), expectedNames)

        // Family badge taxonomy: SUBTONS (0..<6), nil (6), AMBIENTE (7..<16)
        for (idx, style) in PhotographicStyleID.carouselOrder.enumerated() {
            if idx < 6 {
                XCTAssertEqual(style.familyBadgeTitle, "SUBTONS", "Expected SUBTONS for \(style)")
            } else if idx == 6 {
                XCTAssertNil(style.familyBadgeTitle, "Expected nil badge for PADRÃO")
            } else {
                XCTAssertEqual(style.familyBadgeTitle, "AMBIENTE", "Expected AMBIENTE for \(style)")
            }
        }

        // Monochrome flag strictly true ONLY for mutedBW & starkBW
        let monoStyles = PhotographicStyleID.allCases.filter { $0.profile.isMonochrome }
        XCTAssertEqual(Set(monoStyles), Set([.mutedBW, .starkBW]))

        // Verify key calibrated defaults, paired textures, MakerApple IDs & cast names
        let gold = PhotographicStyleID.gold.profile
        XCTAssertEqual(gold.castName, "GoldWarm")
        XCTAssertEqual(gold.makerAppleID, 14)
        XCTAssertEqual(gold.defaultNormalizedTone, 0.20, accuracy: 0.001)
        XCTAssertEqual(gold.defaultNormalizedColor, 0.10, accuracy: 0.001)
        XCTAssertEqual(gold.defaultPaletteIntensity, 85.0, accuracy: 0.01)
        XCTAssertEqual(gold.defaultTextureMode, .softSkin)
        XCTAssertEqual(gold.defaultTextureIntensity, 30.0, accuracy: 0.01)
        XCTAssertFalse(gold.defaultGrainEnabled)

        let dramatic = PhotographicStyleID.dramatic.profile
        XCTAssertEqual(dramatic.castName, "UrbanCool")
        XCTAssertEqual(dramatic.makerAppleID, 11)
        XCTAssertEqual(dramatic.defaultNormalizedTone, -0.76, accuracy: 0.001)
        XCTAssertEqual(dramatic.defaultNormalizedColor, 0.19, accuracy: 0.001)
        XCTAssertEqual(dramatic.defaultTextureMode, .film)
        XCTAssertEqual(dramatic.defaultTextureIntensity, 50.0, accuracy: 0.01)
        XCTAssertTrue(dramatic.defaultGrainEnabled)

        let stark = PhotographicStyleID.starkBW.profile
        XCTAssertEqual(stark.castName, "StarkBW")
        XCTAssertEqual(stark.makerAppleID, 13)
        XCTAssertEqual(stark.defaultNormalizedTone, -1.00, accuracy: 0.001)
        XCTAssertEqual(stark.defaultColor, 0.0, accuracy: 0.001)
        XCTAssertEqual(stark.defaultPaletteIntensity, 50.0, accuracy: 0.01)
        XCTAssertEqual(stark.defaultTextureMode, .film)
        XCTAssertTrue(stark.defaultGrainEnabled)

        // Default texture, intensity and grain of every style, in carousel order
        let expectedTextures: [(PhotoTextureMode, Double, Bool)] = [
            (.softSkin, 30, false), (.standard, 0, false), (.softSkin, 25, false), (.glow, 30, false), (.softSkin, 30, false), (.glow, 35, false),
            (.standard, 0, false),
            (.standard, 0, false), (.glow, 30, false), (.glow, 40, false), (.film, 50, true), (.film, 45, true), (.film, 40, true), (.film, 35, true),
            (.glow, 35, false), (.film, 50, true)
        ]
        for (style, expected) in zip(PhotographicStyleID.carouselOrder, expectedTextures) {
            XCTAssertEqual(style.profile.defaultTextureMode, expected.0, "\(style)")
            XCTAssertEqual(style.profile.defaultTextureIntensity, expected.1, accuracy: 0.01, "\(style)")
            XCTAssertEqual(style.profile.defaultGrainEnabled, expected.2, "\(style)")
        }

        // All 16 MakerApple IDs 1...16 map uniquely
        let allIDs = Set(PhotographicStyleID.allCases.map(\.profile.makerAppleID))
        XCTAssertEqual(allIDs, Set(1...16))
        for rawID in 1...16 {
            XCTAssertNotNil(PhotographicStyleID.from(makerAppleID: rawID))
        }
    }

    func testFilmGrainRuleAndCombinedDisplayTitles() {
        var recipe = EditRecipe.neutral
        XCTAssertEqual(recipe.combinedDisplayTitle, "PADRÃO")

        // Selecting DOURADO auto-pairs PELE SUAVE (30) with grain OFF
        recipe.applyStyle(.gold)
        XCTAssertEqual(recipe.textureMode, .softSkin)
        XCTAssertEqual(recipe.textureIntensity, 30.0, accuracy: 0.01)
        XCTAssertFalse(recipe.isGrainEnabled)
        XCTAssertEqual(recipe.combinedDisplayTitle, "DOURADO + PELE SUAVE")

        // Selecting DRAMÁTICO auto-pairs FILME (50) and turns GRANULAR ON automatically
        recipe.applyStyle(.dramatic)
        XCTAssertEqual(recipe.textureMode, .film)
        XCTAssertEqual(recipe.textureIntensity, 50.0, accuracy: 0.01)
        XCTAssertTrue(recipe.isGrainEnabled)
        XCTAssertEqual(recipe.combinedDisplayTitle, "DRAMÁTICO + FILME")

        // User can toggle GRANULAR off independently while keeping FILME active
        recipe.isGrainEnabled = false
        XCTAssertEqual(recipe.textureMode, .film)
        XCTAssertFalse(recipe.isGrainEnabled)
        XCTAssertEqual(recipe.combinedDisplayTitle, "DRAMÁTICO + FILME")

        // Tapping FILME again re-enables GRANULAR automatically
        recipe.applyTextureMode(.film)
        XCTAssertTrue(recipe.isGrainEnabled)

        // Standard texture + independent GRANULAR ON -> "DOURADO + GRANULAR"
        recipe.applyStyle(.gold)
        recipe.applyTextureMode(.standard)
        recipe.isGrainEnabled = true
        XCTAssertEqual(recipe.textureIntensity, 0.0)
        XCTAssertEqual(recipe.combinedDisplayTitle, "DOURADO + GRANULAR")

        // P&B Suave auto-pairs BRILHO (35) and locks color to 0
        recipe.applyStyle(.mutedBW)
        XCTAssertEqual(recipe.combinedDisplayTitle, "P&B SUAVE + BRILHO")
        recipe.styleColor = 35.0
        XCTAssertEqual(recipe.clamped().styleColor, 0.0, accuracy: 0.0001)
    }

    func testMakerApple84ParserAndSignedInt64StarkBWNegativeOne() {
        // Critical edge case: Stark B&W (`_4 = 13`) stores `_1 = -1`, which unsigned 64-bit readers
        // often surface as `UInt64.max` (`18446744073709551615`). Must decode as signed Int64 `-1`, NEVER overflow!
        let starkUnsignedDict: [String: Any] = [
            "84": [
                "_1": UInt64.max, // 18446744073709551615 -> signed Int64(-1)
                "_2": Int64(0),
                "_3": 0.5,
                "_4": 13
            ]
        ]

        let parsedStark = AppleStyleMetadataParser.parseMakerAppleDictionary(starkUnsignedDict)
        XCTAssertNotNil(parsedStark)
        XCTAssertEqual(parsedStark?.source, .makerApple84)
        XCTAssertEqual(parsedStark?.styleID, .starkBW)
        XCTAssertEqual(parsedStark?.castName, "StarkBW")
        XCTAssertEqual(parsedStark?.signedToneRaw, -1)
        XCTAssertEqual(parsedStark?.tone ?? 0, -1.0, accuracy: 0.001)
        XCTAssertEqual(parsedStark?.diagnosticBadgeText, "Capturada com P&B Intenso")

        // Also test NSNumber wrapping UInt64.max (as returned by ImageIO CGImageSourceCopyPropertiesAtIndex)
        let starkNSNumberDict: [String: Any] = [
            "84": [
                "_1": NSNumber(value: UInt64.max),
                "_2": NSNumber(value: 0),
                "_3": NSNumber(value: 50),
                "_4": NSNumber(value: 13)
            ]
        ]
        let parsedNSNumber = AppleStyleMetadataParser.parseMakerAppleDictionary(starkNSNumberDict)
        XCTAssertEqual(parsedNSNumber?.signedToneRaw, -1)
        XCTAssertEqual(parsedNSNumber?.styleID, .starkBW)

        // Test GoldWarm (`_4 = 14`)
        let goldDict: [String: Any] = [
            "84": [
                "_1": 20,
                "_2": 10,
                "_3": 85,
                "_4": 14
            ]
        ]
        let parsedGold = AppleStyleMetadataParser.parseMakerAppleDictionary(goldDict)
        XCTAssertEqual(parsedGold?.styleID, .gold)
        XCTAssertEqual(parsedGold?.diagnosticBadgeText, "Capturada com Dourado")

        // Test PHAsset SemanticStyle adjustment payload parsing
        let adjustmentPayload: [String: Any] = [
            "adjustments": [
                [
                    "identifier": "SemanticStyle",
                    "data": [
                        "cast": "Long Gray",
                        "tone": 0.40,
                        "color": 0.0,
                        "intensity": 0.50
                    ]
                ]
            ]
        ]
        let parsedAdj = AppleStyleMetadataParser.parseAdjustmentPayload(adjustmentPayload)
        XCTAssertEqual(parsedAdj?.source, .adjustmentData)
        XCTAssertEqual(parsedAdj?.styleID, .mutedBW)
        XCTAssertEqual(parsedAdj?.diagnosticBadgeText, "Capturada com P&B Suave")
    }

    /// A damaged or hand-edited file must not trap the Double -> Int64 conversion.
    func testMakerAppleOutOfRangeNumbersNeverCrash() {
        for raw in ["1e300", "-1e300", NSNumber(value: 1e300), NSNumber(value: Double.infinity), NSNumber(value: Double.nan)] as [Any] {
            _ = AppleStyleMetadataParser.parseMakerAppleDictionary(["84": ["_1": raw, "_2": 0, "_3": 50, "_4": 13]])
        }
        // UInt64.max stored as a double is 2^64
        let rounded = AppleStyleMetadataParser.parseMakerAppleDictionary(["84": ["_1": NSNumber(value: 18_446_744_073_709_551_616.0), "_4": 13]])
        XCTAssertEqual(rounded?.signedToneRaw, -1)
    }

    /// One damaged project must not hide the others.
    func testDamagedProjectIsSkippedAndTheOthersSurvive() throws {
        let json = """
        {"schemaVersion": 1, "savedAt": "2026-12-19T12:00:00Z", "payload": [
          {"id": 42, "title": ["wrong type"]},
          {"id": "1B2C3D4E-5F60-4718-8293-A4B5C6D7E8F9", "title": "Montanha",
           "source": {"kind": "photoLibrary", "value": "XYZ"}, "recipe": {"schemaVersion": 3, "styleID": "amber"}}
        ]}
        """
        let decoded = try codec.decodeEnvelope([LossyElement<ProjectDocument>].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded.compactMap(\.value).map(\.title), ["Montanha"])
    }

    func testCropResizeKeepsOppositeCornerAndLockedRatio() {
        let start = NormalizedRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
        for left in [true, false] {
            for top in [true, false] {
                for ratio: Double? in [nil, 1.0, 0.5, 1.6] {
                    for (dx, dy) in [(0.1, 0.05), (-0.4, -0.4), (0.9, 0.9)] {
                        let rect = CropMath.resize(start, movingLeft: left, movingTop: top, dx: dx, dy: dy, ratio: ratio)
                        let anchorX = left ? rect.x + rect.width : rect.x
                        let anchorY = top ? rect.y + rect.height : rect.y
                        XCTAssertEqual(anchorX, left ? 0.8 : 0.2, accuracy: 1e-9)
                        XCTAssertEqual(anchorY, top ? 0.8 : 0.2, accuracy: 1e-9)
                        XCTAssertGreaterThanOrEqual(min(rect.x, rect.y), -1e-9)
                        XCTAssertLessThanOrEqual(max(rect.x + rect.width, rect.y + rect.height), 1 + 1e-9)
                        if let ratio { XCTAssertEqual(rect.width / rect.height, ratio, accuracy: 1e-9) }
                    }
                }
            }
        }
        // 1:1 on a 3:4 photo uses the full width and 3/4 of the height
        let square = CropMath.centeredRect(for: .square, imageAspect: 0.75)
        XCTAssertEqual(square.width, 1, accuracy: 1e-9)
        XCTAssertEqual(square.height, 0.75, accuracy: 1e-9)
        XCTAssertEqual(CropMath.centeredRect(for: .original, imageAspect: 0.75), .full)
    }

    /// Skin of every tone scores high; neutral greys, sky and foliage score ~0.
    func testSkinLikelihoodCoversToneRange() {
        let skins = [(0.96, 0.84, 0.76), (0.87, 0.67, 0.55), (0.71, 0.49, 0.36), (0.45, 0.29, 0.20), (0.27, 0.17, 0.12)]
        for skin in skins {
            XCTAssertGreaterThan(Oklab.skinLikelihood(srgb: skin), 0.5, "\(skin)")
        }
        for other in [(0.5, 0.5, 0.5), (1.0, 1.0, 1.0), (0.0, 0.0, 0.0), (0.4, 0.6, 0.9), (0.3, 0.5, 0.2)] {
            XCTAssertLessThan(Oklab.skinLikelihood(srgb: other), 0.05, "\(other)")
        }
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
    }

    func testStylePad2DCoordinateMonochromeLockAndLensMath() {
        // Center drag triggers magnetic detent at (0, 0) on -50...50 scale
        let center = StylePad2DMath.coordinates(x: 89, y: 87, width: 176, height: 176, detentRadius: 3.5)
        XCTAssertTrue(center.snappedToCenter)
        XCTAssertEqual(center.color, 0.0, accuracy: 0.001)
        XCTAssertEqual(center.tone, 0.0, accuracy: 0.001)

        // Top-right corner -> (+50, +50); bottom-left -> (-50, -50)
        let topRight = StylePad2DMath.coordinates(x: 200, y: -20, width: 176, height: 176)
        XCTAssertEqual(topRight.color, 50.0, accuracy: 0.001)
        XCTAssertEqual(topRight.tone, 50.0, accuracy: 0.001)

        // Monochrome lock forces X (color) strictly to 0 regardless of horizontal drag
        let monoDrag = StylePad2DMath.coordinates(x: 160, y: 20, width: 176, height: 176, isMonochrome: true)
        XCTAssertEqual(monoDrag.color, 0.0, accuracy: 0.001)
        XCTAssertGreaterThan(monoDrag.tone, 25.0)

        // Round-trip mapping into normalized UI coordinates
        let norm = StylePad2DMath.normalizedPoint(color: 25.0, tone: -25.0)
        XCTAssertEqual(norm.nx, 0.75, accuracy: 0.001)
        XCTAssertEqual(norm.ny, 0.75, accuracy: 0.001)

        // Gaussian proximity lens falloff peaks at 1.0 at distance 0, decreases monotonically, hits 0 at radius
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
        XCTAssertEqual(safe.styleTone, 50.0)
        XCTAssertEqual(safe.styleColor, -50.0)
        XCTAssertEqual(safe.stylePalette, 100.0)
        XCTAssertEqual(safe.textureIntensity, 100.0)
        XCTAssertEqual(safe.saturation, 0.0)
    }
}
