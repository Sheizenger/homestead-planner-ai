//
//  WhatsNew.swift
//  Homestead
//
//  What version this is, and what changed in it: told once after an update,
//  and under Help whenever asked for.
//

import SwiftUI
import HomesteadCore

enum Release {
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    static let changelog: Changelog? = Bundle.main.url(forResource: "Changelog", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? Changelog(data: $0) }

    static var language: String { Bundle.main.preferredLocalizations.first ?? "en" }

    private static let key = "lastSeenVersion"

    /// Whether there is something to tell, asked once at launch. Somebody new
    /// has not missed anything; versions before this was kept are 1.0.
    static func hasNews(isNewcomer: Bool) -> Bool {
        let defaults = UserDefaults.standard
        let seen = defaults.string(forKey: key) ?? (isNewcomer ? current : "1.0")
        defaults.set(current, forKey: key)
        return !(changelog?.news(since: seen, upTo: current).isEmpty ?? true)
    }
}

struct WhatsNewView: View {
    static let id = "whats-new"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ForEach(Release.changelog?.releases ?? []) { release in
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(release.title.text(in: Release.language)).font(.title2).fontWeight(.semibold)
                            Text(L("Version %@", release.version) + " · " + Self.date(release.date)).foregroundStyle(.secondary)
                        }
                        section(L("New"), "sparkles", release.added)
                        section(L("Changed"), "arrow.triangle.2.circlepath", release.changed)
                        section(L("Fixed"), "checkmark.circle", release.fixed)
                    }
                    if release.id != Release.changelog?.releases.last?.id { Divider() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(26)
            .textSelection(.enabled)
        }
        .frame(width: 520, height: 600)
    }

    @ViewBuilder private func section(_ title: String, _ symbol: String, _ notes: [Changelog.Wording]?) -> some View {
        if let notes, !notes.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Label(title, systemImage: symbol).font(.headline)
                ForEach(notes, id: \.en) { note in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text(note.text(in: Release.language)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private static func date(_ text: String) -> String {
        guard let date = try? Date(text, strategy: .iso8601.year().month().day()) else { return text }
        var style = Date.FormatStyle.dateTime.day().month(.wide).year()
        style.timeZone = TimeZone(identifier: "UTC") ?? .current
        return date.formatted(style)
    }
}

/// The steps taken since the plan was opened. A click goes back, or forward,
/// to just after that one.
struct HistoryView: View {
    let store: PlanStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("History")).font(.headline).padding(14)
            Divider()
            if store.steps.isEmpty, store.undone.isEmpty {
                Text(L("Nothing has been changed yet.")).foregroundStyle(.secondary).padding(14)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        // Latest on top: what was undone, then what stands.
                        ForEach(store.undone.reversed()) { row($0, isDone: false) }
                        ForEach(store.steps.reversed()) { row($0, isDone: true) }
                    }
                    .padding(8)
                }
            }
        }
        .frame(width: 290, height: 360, alignment: .topLeading)
    }

    private func row(_ step: EditStep, isDone: Bool) -> some View {
        let isCurrent = step.id == store.steps.last?.id
        return Button { store.go(to: step.id) } label: {
            HStack {
                Image(systemName: isCurrent ? "circle.inset.filled" : "circle")
                    .font(.caption).foregroundStyle(isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
                Text(step.name).lineLimit(1).foregroundStyle(isDone ? .primary : .secondary)
                Spacer(minLength: 8)
                Text(step.date, format: .dateTime.hour().minute()).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(isCurrent ? Theme.accent.opacity(0.14) : .clear, in: .rect(cornerRadius: 7))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
