import Testing
import Foundation
import HomesteadEngine
@testable import HomesteadCore

struct SitePlanTests {
    private func plan(_ template: PlanTemplate) throws -> (Plot, Variant) {
        let model = ProjectModel(document: template.document(named: ""))
        let id = model.generateVariant(mode: template.mode, seed: template.seed)
        return (model.document.plot, try #require(model.variant(id)))
    }

    @Test(arguments: PlanTemplate.allCases) func everythingIsOnThePage(_ template: PlanTemplate) throws {
        let (plot, variant) = try plan(template)
        for subject in [SitePlan.Subject.layout, .services] {
            let drawing = SitePlan(plot: plot, variant: variant, subject: subject)
            #expect(SitePlan.scales.contains(drawing.scale))
            #expect(drawing.items.count == variant.objects.count)
            #expect(Set(drawing.items.map(\.number)).count == drawing.items.count)
            for mark in drawing.marks {
                let points = switch mark { case let .area(p, _, _, _): p; case let .line(p, _, _, _): p; case let .text(_, at, _, _, _): [at] }
                #expect(points.allSatisfy { $0.x > -2 && $0.y > -2 && $0.x < drawing.size.width + 2 && $0.y < drawing.size.height + 2 }, "\(template.rawValue) \(mark)")
            }
        }
        if let folder = ProcessInfo.processInfo.environment["DUMP"] {
            for subject in [SitePlan.Subject.layout, .services] {
                try SitePlan(plot: plot, variant: variant, subject: subject).svg().write(toFile: "\(folder)/\(template.rawValue)-\(subject).svg", atomically: true, encoding: .utf8)
            }
            try DXF.text(plot: plot, variant: variant).write(toFile: "\(folder)/\(template.rawValue).dxf", atomically: true, encoding: .utf8)
        }
    }

    /// A millimetre on the paper is what the scale says it is.
    @Test func itIsToScale() throws {
        let (plot, variant) = try plan(.family)
        let drawing = SitePlan(plot: plot, variant: variant)
        let outline = drawing.marks.compactMap { mark -> [Point]? in if case let .area(points, nil, .boundary, 1.6) = mark { points } else { nil } }.first
        let ring = try #require(outline)
        for (i, (a, b)) in zip(plot.boundary, plot.boundary.dropFirst()).enumerated() {
            let paper = distance(ring[i], ring[i + 1]) / 72 * 0.0254
            #expect(abs(paper * drawing.scale - distance(a, b)) < 0.001)
        }
    }

    @Test func everySideIsMeasured() throws {
        let boundary = PlotShape.lShape(width: 40, height: 30, notchWidth: 15, notchHeight: 10, corner: .ne)
        let model = ProjectModel(document: .blank(name: "", widthM: 40, heightM: 30))
        model.updatePlotBoundary(boundary)
        let variant = try #require(model.variant(model.generateVariant(mode: .beautyBalanced, seed: 1)))
        let texts = SitePlan(plot: model.document.plot, variant: variant).marks.compactMap { mark -> String? in if case let .text(text, _, _, _, _) = mark { text } else { nil } }
        for length in ["40.0", "30.0", "15.0", "10.0", "25.0", "20.0"] { #expect(texts.contains(length), "\(length) is not written") }
    }

    /// Pairs of a code and a value from end to end, and nothing but Latin.
    @Test func theDrawingFileReads() throws {
        let (plot, variant) = try plan(.riverside)
        let text = DXF.text(plot: plot, variant: variant, label: { _ in "Баня" })
        let lines = text.components(separatedBy: "\r\n").dropLast()
        #expect(lines.count % 2 == 0)
        #expect(stride(from: 0, to: lines.count, by: 2).allSatisfy { Int(lines[$0]) != nil })
        #expect(text.unicodeScalars.allSatisfy { $0.value < 128 })
        #expect(text.contains("\\U+0411\\U+0430\\U+043D\\U+044F"))
        #expect(lines.last == "EOF")
        #expect(lines.filter { $0 == "POLYLINE" }.count == lines.filter { $0 == "SEQEND" }.count)
    }
}
