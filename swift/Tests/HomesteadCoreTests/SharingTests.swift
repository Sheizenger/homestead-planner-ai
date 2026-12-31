import Testing
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
@testable import HomesteadEngine
@testable import HomesteadCore

/// What leaves the app, and what is kept in it for later.
@MainActor struct SharingTests {
    private let model: ProjectModel
    private let id: Variant.ID

    init() {
        model = ProjectModel(document: PlanTemplate.farm.document(named: "Farm </script><b>&\"x\""))
        id = model.generateVariant(mode: .beautyBalanced, seed: 1)
        model.setActiveVariant(id)
    }

    private func style(_ currency: CurrencyCode = .rub) -> PlanTables.Style {
        .init(word: { $0 }, length: (1, "m"), area: (1, "m²"), currency: currency, fence: { $0.fenceType.rawValue }, path: { $0.group.rawValue }, months: (1...12).map { "M\($0)" })
    }

    @Test func theSpreadsheetSaysWhatTheAppSays() throws {
        let region = try #require(CostData.costRegions.first)
        let data = try #require(PlanTables.spreadsheet(of: model, plan: id, region: region, style: style(.usd)))
        #expect(Unzip.isArchive(data))
        let sheets = Unzip.files(in: data, kinds: ["xml"]).map { String(decoding: $0, as: UTF8.self) }
        // Every part of it is well-formed.
        for sheet in sheets { #expect(XMLParser(data: Data(sheet.utf8)).parse(), Comment(rawValue: String(sheet.prefix(200)))) }
        let cost = try #require(model.costEstimate(for: id, region: region))
        let total = try #require(sheets.first { $0.contains("To build, USD") }?.firstMatch(of: /SUM\(B2:B\d+\)<\/f><v>([\d.]+)</))
        #expect(abs((Double(total.1) ?? 0) - cost.constructionTotalUsd) <= Double(cost.rows.count), "rounded row by row")
        let things = try #require(sheets.first { $0.contains("To the boundary, m") })
        #expect(things.components(separatedBy: "<row ").count == model.variant(id)!.objects.count + 2)
        // Written out for a look with another program, when asked.
        if let path = ProcessInfo.processInfo.environment["SHEET"] { try data.write(to: URL(fileURLWithPath: path)) }
    }

    @Test func anArchiveIsReadBackAsItWas() {
        #expect(Zip.checksum(Array("123456789".utf8)) == 0xCBF4_3926)
        let data = Zip.stored([("a.xml", Array("one".utf8)), ("dir/б.xml", Array("два".utf8))])
        #expect(Unzip.files(in: data, kinds: ["xml"]).map { String(decoding: $0, as: UTF8.self) } == ["one", "два"])
    }

    @Test func theJobsComeRoundEveryYear() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-07-01T12:00:00Z"))
        let jobs = model.jobs(for: id)
        let text = Calendars.file(jobs: jobs, plan: id.self, now: now, title: { "Работа, \($0.title); и ещё немного слов, чтобы строка вышла длинной" }, until: { "until \($0) \($1)" })
        #expect(!jobs.isEmpty && text.components(separatedBy: "BEGIN:VEVENT").count == jobs.count + 1)
        let lines = text.components(separatedBy: "\r\n")
        #expect(lines.allSatisfy { $0.utf8.count <= 75 } && !text.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
        #expect(text.contains("Работа\\, "))
        for match in text.matches(of: /DTSTART;VALUE=DATE:(\d{8})/) { #expect(String(match.1) >= "20260701" && String(match.1) < "20270701") }
        #expect(Set(text.matches(of: /UID:(\S+)/).map { String($0.1) }).count == jobs.count)
        #expect(Calendars.date(of: 0) == (0, 1) && Calendars.date(of: 364) == (11, 31) && Calendars.date(of: 59) == (2, 1) && Calendars.date(of: -1) == (11, 31))
    }

    @Test func aPageHoldsAllOfItAndNoNameBreaksIt() throws {
        let viewer = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Homestead/Homestead/SceneViewer.html")
        let page = try String(contentsOf: viewer, encoding: .utf8)
        model.updateSite(Place.all[0].site, climate: Place.all[0].climate, rules: Place.all[0].rules)
        let variant = try #require(model.variant(id))
        let plan = ViewerPlan(plot: model.document.plot, variant: variant)
        let made = try #require(PlanPage.html(viewer: page, plan: plan, options: "{ \"editable\": false }", about: .init(title: model.document.name, facts: [["Food", "50 %"]], note: "Note"), language: "ru"))
        #expect(made.contains("<html lang=\"ru\">") && made.contains("<title>Farm &lt;/script&gt;"))
        #expect(made.components(separatedBy: "</script>").count == page.components(separatedBy: "</script>").count + 1)
        if let exact = plan.latitude, exact != exact.rounded() { #expect(!made.contains("\(exact)")) }
        if let path = ProcessInfo.processInfo.environment["PAGE"] { try made.write(toFile: path, atomically: true, encoding: .utf8) }
    }

    // MARK: - Kept

    private func library() throws -> PlanLibrary { try #require(PlanLibrary(folder: FileManager.default.temporaryDirectory.appendingPathComponent("kept-\(UUID())"))) }
    private func age(_ library: PlanLibrary, _ id: UUID, to date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: library.folder.appendingPathComponent(id.uuidString + ".homestead.json").path)
    }

    @Test func aBreakKeepsWhatWasThereBefore() throws {
        let library = try library(), begun = Date(timeIntervalSince1970: 1_800_000_000)
        defer { try? FileManager.default.removeItem(at: library.folder) }
        var document = model.document
        document.createdAt = begun
        func save(_ name: String, minutes: Double) throws {
            document.name = name
            try library.save(document, now: begun.addingTimeInterval(minutes * 60))
            try age(library, document.id, to: begun.addingTimeInterval(minutes * 60))
        }
        try save("One", minutes: 0); try save("Two", minutes: 1); try save("Three", minutes: 20)
        #expect(library.versions(of: document.id).isEmpty, "work goes on")
        try save("Four", minutes: 60)
        #expect(library.versions(of: document.id).compactMap { library.document($0)?.name } == ["Three"])
        // Without a break: one an hour.
        for minute in stride(from: 70.0, through: 240, by: 10) { try save("At \(minute)", minutes: minute) }
        #expect((3...5).contains(library.versions(of: document.id).count))
        // Of days gone by, the last of each, and no more than a month of them.
        for day in 1...60 { for part in [0.0, 200, 400] { try save("Day \(day) \(part)", minutes: Double(day) * 1_440 + part) } }
        let kept = library.versions(of: document.id)
        #expect(kept.count <= PlanLibrary.mostVersions + 3 && kept.count >= 25)
        #expect(kept.map(\.date) == kept.map(\.date).sorted(by: >))
        #expect(library.entries().count == 1, "they are not plans of their own")
    }

    @Test func aSpoiltFileGoesBackToItsLastGoodVersion() throws {
        let library = try library(), begun = Date(timeIntervalSince1970: 1_800_000_000)
        defer { try? FileManager.default.removeItem(at: library.folder) }
        var document = model.document
        document.createdAt = begun; document.name = "Good"
        try library.save(document, now: begun)
        try age(library, document.id, to: begun)
        document.name = "Later"
        try library.save(document, now: begun.addingTimeInterval(7_200))
        let file = library.folder.appendingPathComponent(document.id.uuidString + ".homestead.json")
        try Data("{ \"schemaVersion\": 1, \"na".utf8).write(to: file)
        #expect(library.entries().isEmpty && library.unreadable().count == 1)
        #expect(library.repair() == [document.id])
        #expect(library.entries().map(\.name) == ["Good"] && library.unreadable().isEmpty)
        #expect(FileManager.default.fileExists(atPath: library.folder.appendingPathComponent(document.id.uuidString + ".damaged").path))
        // What a later version wrote is not spoilt, and not touched.
        try Data("{ \"schemaVersion\": 99 }".utf8).write(to: file)
        #expect(library.repair().isEmpty && library.unreadable().count == 1)
        #expect(throws: PlanDocumentCodec.NewerVersion.self) { try PlanDocumentCodec.decode(Data(contentsOf: file)) }
    }

    @Test func whatWasDeletedCanBeHadBackForAMonth() throws {
        let library = try library(), now = Date()
        defer { try? FileManager.default.removeItem(at: library.folder) }
        let first = model.document
        var second = first
        second.id = UUID(); second.name = "Second"
        try library.save(first); try library.save(second)
        try library.delete(first.id, now: now)
        #expect(library.entries().map(\.name) == ["Second"] && library.deleted().map(\.id) == [first.id])
        try library.restore(first.id)
        #expect(library.entries().count == 2 && library.deleted().isEmpty)
        try library.delete(first.id, now: now)
        try library.delete(second.id, now: now.addingTimeInterval(31 * 86_400))
        #expect(library.deleted().map(\.id) == [second.id])
    }

    @Test func goingBackIsOneStep() throws {
        let name = "back-\(UUID())", folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = PlanStore(keptIn: .init(folder: folder, defaults: try #require(UserDefaults(suiteName: name))), starting: .blank(name: "Blank", widthM: 40, heightM: 30))
        store.replace(with: model.document)
        #expect(store.writeDraft())
        let library = try #require(store.library)
        try age(library, model.document.id, to: Date().addingTimeInterval(-7_200))
        store.edit("rename") { store.model.renameDocument(to: "Renamed") }
        #expect(store.writeDraft())
        let version = try #require(store.earlierVersions.first)
        #expect(store.goBack(to: version, naming: "back") && store.model.document.name == model.document.name)
        store.undo()
        #expect(store.model.document.name == "Renamed")
    }
}
