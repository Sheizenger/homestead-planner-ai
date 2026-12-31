import Foundation
import Testing
import HomesteadEngine
@testable import HomesteadCore

struct DerivedAndViewerTests {
    private func model(_ infrastructure: [String] = ["garage", "well", "solar", "pool"], water: Waterfront? = nil) -> (ProjectModel, Variant.ID) {
        var document = PlanDocument.blank(name: "Test", widthM: 70, heightM: 55)
        document.brief.structuredInputs.infrastructure = infrastructure
        document.brief.structuredInputs.animals = [AnimalRequest(type: "goats", count: 3)]
        document.plot.waterfront = water
        let model = ProjectModel(document: document)
        return (model, model.generateVariant(mode: .beautyBalanced, seed: 7))
    }

    /// Move the pool and its fence and path used to stay where it had been.
    @Test func pathsAndFencesFollowAMovedObject() throws {
        let (m, id) = model()
        let pool = try #require(m.variant(id)!.objects.first { $0.typeId == "pool" })
        let spot = try #require(Placement.freeSpot(
            for: "pool", size: Size(width: pool.transform.width, height: pool.transform.height), near: Point(x: 5, y: 5),
            objects: m.variant(id)!.objects.filter { $0.id != pool.id }, plot: m.document.plot
        ))
        m.moveObject(pool.id, in: id, to: spot)
        let after = m.variant(id)!
        let fence = try #require(after.fences.first { $0.id == "fence-\(pool.id)" })
        let ring = Rect(bounding: fence.points)!
        #expect(distance(Point(x: ring.midX, y: ring.midY), spot.center) < 1)
        let end = try #require(after.paths.first { $0.id == "path-\(pool.id)" }?.points.last)
        #expect(distance(end, spot.center) < max(spot.width, spot.height))
        #expect(after == { var copy = after
            let derived = Derived(objects: after.objects, plot: m.document.plot, mode: after.mode)
            copy.paths = derived.paths; copy.fences = derived.fences; copy.utilityNodes = derived.utilityNodes; copy.zones = derived.zones
            return copy }())
    }

    /// The panels are on the roof. They do not stay in the air when it goes.
    @Test func rooftopPanelsGoWithTheHouse() throws {
        let (m, id) = model()
        let house = try #require(m.variant(id)!.objects.first { $0.typeId == "house" })
        let panels = try #require(m.variant(id)!.objects.first { $0.isRoofMounted })
        var moved = house.transform
        moved.x -= 3; moved.y -= 4
        m.moveObject(house.id, in: id, to: moved)
        let after = m.variant(id)!.objects.first { $0.id == panels.id }!.transform
        #expect(abs(after.x - (panels.transform.x - 3)) < 1e-9 && abs(after.y - (panels.transform.y - 4)) < 1e-9)
        m.rotateObject90(house.id, in: id)
        let plan = ViewerPlan(plot: m.document.plot, variant: m.variant(id)!)
        #expect(plan.objects.first { $0.id == panels.id }?.roofOf == house.id)
    }

    @Test func whatDidNotFitIsStillReportedAndSaysWhy() throws {
        let (m, id) = model(["dock", "garage"])
        let warning = try #require(m.warnings(for: id).first { $0.ruleId == "capacity-overflow" })
        #expect(warning.message.contains("waterfront"))
        // It survives a save, and goes away when the thing is added.
        let reopened = ProjectModel(document: try PlanDocumentCodec.decode(try PlanDocumentCodec.encode(m.document)))
        #expect(reopened.warnings(for: id).contains { $0.ruleId == "capacity-overflow" })
        m.updateWaterfront(Waterfront(type: .lake, edge: .north, widthM: 12))
        #expect(m.addObject(typeId: "dock", in: id) != nil)
        #expect(!m.warnings(for: id).contains { $0.ruleId == "capacity-overflow" })
    }

    /// A file written before the newer fields existed opens as it always did.
    @Test func anOlderFileStillOpens() throws {
        let (m, id) = model()
        var json = try #require(try JSONSerialization.jsonObject(with: PlanDocumentCodec.encode(m.document)) as? [String: Any])
        var variants = json["variants"] as! [[String: Any]]
        variants[0]["unplaced"] = nil
        variants[0]["generatedFromPlot"] = nil
        json["variants"] = variants
        let old = ProjectModel(document: try PlanDocumentCodec.decode(try JSONSerialization.data(withJSONObject: json)))
        #expect(!old.isStale(id))
        #expect(old.variant(id)?.objects == m.variant(id)?.objects)
    }

    @Test func aRiverAddedAfterwardsMakesThePlanStale() {
        let (m, id) = model()
        #expect(!m.isStale(id))
        m.updateWaterfront(Waterfront(type: .river, edge: .north, widthM: 9))
        #expect(m.isStale(id))
    }

    @Test func aDescriptionFillsInTheForm() {
        for text in [
            "A family of 7 with goats and 12 chickens, a sauna, an orchard and berries, beautiful please",
            "Семья из 7 человек, козы и 12 кур, баня, фруктовый сад и ягоды, чтобы было красиво",
        ] {
            let (m, id) = model([])
            let reading = m.fillIn(from: text)
            let inputs = m.document.brief.structuredInputs
            #expect(inputs.householdSize == 7, Comment(rawValue: text))
            #expect(Set(inputs.crops).isSuperset(of: ["orchard", "berries"]), Comment(rawValue: text))
            #expect(inputs.infrastructure == ["banya"], Comment(rawValue: "\(text): \(inputs.infrastructure)"))
            #expect(inputs.animals.first { $0.type == "poultry" }?.count == 12, Comment(rawValue: text))
            #expect(inputs.animals.first { $0.type == "goats" }?.count == 3, Comment(rawValue: text))
            #expect(reading.mode == .beautyBalanced, Comment(rawValue: text))
            #expect(m.statistics(for: id)!.food.neededKilocalories == 7 * 2_250 * 365)
        }
    }

    @Test func aDescriptionSaysWhatItLeavesOut() {
        let (m, _) = model([])
        m.fillIn(from: "no goats, без бассейна, теплица")
        let inputs = m.document.brief.structuredInputs
        #expect(!inputs.animals.contains { $0.type == "goats" })
        #expect(!inputs.infrastructure.contains("pool"))
        #expect(inputs.crops.contains("greenhouse"))
    }

    /// "колодец" is a well; "кол" is a stake. Words match from their start and
    /// nothing in the vocabulary may claim another entry's word.
    @Test func everyRussianStemNamesSomethingRealAndNothingElse() {
        let known = Set((Sizing.cropVocabulary + Sizing.animalVocabulary + Sizing.infrastructureVocabulary).map(\.key) + ["shed", "patio"])
        var covered = Set<String>()
        for (stem, key) in BriefText.russian {
            #expect(known.contains(key), Comment(rawValue: key))
            covered.insert(key)
            for (other, otherKey) in BriefText.russian where otherKey != key {
                #expect(!other.hasPrefix(stem), Comment(rawValue: "\(stem) also starts \(other)"))
            }
        }
        #expect(covered == known, Comment(rawValue: "missing: \(known.subtracting(covered))"))
    }

    /// Everything in the catalog can be added to a plan with room for it, and
    /// lands on free ground.
    @Test func everyPaletteEntryCanBeAdded() {
        let water = Waterfront(type: .river, edge: .north, widthM: 10, flowSpeedMps: 1.5)
        for entry in ObjectPalette.search("") {
            var document = PlanDocument.blank(name: "Big", widthM: 140, heightM: 110)
            document.plot.waterfront = water
            let m = ProjectModel(document: document)
            let id = m.generateVariant(mode: .beautyBalanced, seed: 3)
            guard let added = m.addObject(typeId: entry.id, in: id), let object = m.variant(id)!.objects.first(where: { $0.id == added }) else {
                Issue.record("\(entry.id) found no room on 1.5 hectares")
                continue
            }
            for other in m.variant(id)!.objects where other.id != added && !other.isRoofMounted {
                #expect(!object.transform.aabb.overlaps(other.transform.aabb), Comment(rawValue: "\(entry.id) on \(other.typeId)"))
            }
        }
    }

    // MARK: - What the renderer is told

    @Test func theViewerPlanFacesEachBuildingWhereItsPathArrives() throws {
        let (m, id) = model(water: Waterfront(type: .river, edge: .north, widthM: 9, flowSpeedMps: 1))
        let variant = m.variant(id)!
        let plan = ViewerPlan(plot: m.document.plot, variant: variant)
        #expect(plan.objects.count == variant.objects.count)
        #expect(plan.water?.bank.count ?? 0 > 2)
        let garage = try #require(plan.objects.first { $0.type == "garage" })
        let end = try #require(variant.paths.first { $0.id == "path-driveway" }?.points.last)
        let out = garage.front.direction
        let along = garage.front == .north || garage.front == .south ? garage.d : garage.w
        #expect(garage.reached)
        #expect(distance(end, Point(x: garage.x + out.x * along / 2, y: garage.y + out.y * along / 2)) < 1e-6)
        // It is JSON a browser will take: no NaN, and it comes back the same.
        let back = try JSONDecoder().decode(ViewerPlan.self, from: Data(try plan.json().utf8))
        #expect(back.objects.map(\.id) == plan.objects.map(\.id))
    }

    /// The camera is re-aimed when the land or the plan changes and not when a
    /// shed is nudged.
    @Test func editingAnObjectDoesNotMoveTheCamera() {
        let (m, id) = model()
        let before = ViewerPlan(plot: m.document.plot, variant: m.variant(id)!).frameKey
        let well = m.variant(id)!.objects.first { $0.typeId == "well" }!
        m.rotateObject90(well.id, in: id)
        #expect(ViewerPlan(plot: m.document.plot, variant: m.variant(id)!).frameKey == before)
        m.updatePlotBoundary(PlotShape.rectangle(width: 90, height: 55))
        #expect(ViewerPlan(plot: m.document.plot, variant: m.variant(id)!).frameKey != before)
    }

    /// The seasons are drawn by the temperatures of the place where they are
    /// known, and by its climate where they are not.
    @Test func theViewerKnowsHowWarmEachMonthIs() throws {
        let (m, id) = model(water: nil), variant = try #require(m.variant(id))
        var plot = m.document.plot
        plot.site = nil; plot.climateZone = .cold
        #expect(ViewerPlan(plot: plot, variant: variant).warmth[0] < -10)
        plot.site = Site(name: "", freezing: 0, warmth: [19, 17, 12, 5, -2, -7, -9, -8, -2, 7, 13, 17])
        #expect(ViewerPlan(plot: plot, variant: variant).warmth.first == 19)
    }
}
