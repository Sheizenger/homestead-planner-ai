import Testing
@testable import HomesteadEngine

struct ShadeTests {
    private func plot(turn: Double = 0, latitude: Double? = 55) -> Plot {
        var plot = Plot(boundary: [Point(x: 0, y: 0), Point(x: 60, y: 0), Point(x: 60, y: 60), Point(x: 0, y: 60)], northAngleDeg: turn)
        plot.site = Site(name: "", latitude: latitude, freezing: 0)
        return plot
    }
    private let house = Transform(x: 30, y: 30, width: 10, height: 8)
    private func share(_ dx: Double, _ dy: Double, _ plot: Plot) -> Double {
        Shade.share(of: Transform(x: 30 + dx, y: 30 + dy, width: 6, height: 4), behind: house, height: 6, sun: Shade.Sun(plot))
    }

    /// Up the page is north, and the sun is in the south.
    @Test func shadowsFallNorth() {
        #expect(share(0, -7, plot()) > 0.9)
        #expect(share(0, 7, plot()) == 0)
        #expect(share(12, 0, plot()) == 0)
        #expect(share(0, -30, plot()) == 0)
    }

    /// With north to the right, the shadow is to the right.
    @Test func thePageMayBeTurned() {
        #expect(share(9, 0, plot(turn: 90)) > 0.9)
        #expect(share(-9, 0, plot(turn: 90)) < 1e-9)
        #expect(share(0, -7, plot(turn: 180)) < 1e-9)
    }

    @Test func southOfTheEquatorItIsTheOtherWay() {
        #expect(share(0, 7, plot(latitude: -34)) > 0.5)
        #expect(share(0, -7, plot(latitude: -34)) == 0)
    }

    /// Hardly anything that wants sun is planted where the house takes it.
    @Test func bedsAreOutOfTheShadow() {
        var shaded = 0.0, all = 0.0
        for turn in [0.0, 90, 180] {
            for seed in 0..<4 {
                let plot = plot(turn: turn), inputs = { var i = StructuredInputs(householdSize: 4, crops: ["vegetable", "potato", "berries"]); i.houseFloors = 2; return i }()
                let layout = Generate.variant(plot: plot, brief: Brief(structuredInputs: inputs), mode: .beautyBalanced, seed: seed)
                guard let house = layout.objects.first(where: { ObjectLibrary.houseTypeIDs.contains($0.typeId) }) else { Issue.record("no house"); return }
                for bed in layout.objects where bed.category == .foodAnnual {
                    shaded += Shade.share(of: bed.transform, behind: house.transform, height: 8.5, sun: Shade.Sun(plot)) * bed.footprintAreaM2
                    all += bed.footprintAreaM2
                }
            }
        }
        #expect(all > 0 && shaded / all < 0.02, "\(shaded / all)")
    }
}
