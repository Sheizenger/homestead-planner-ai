//
//  PaletteView.swift
//  Homestead
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

/// Everything there is to add, found by typing.
struct PaletteView: View {
    let workspace: Workspace
    @State private var query = ""
    @FocusState private var isSearching: Bool

    private var groups: [(category: ObjectCategory, entries: [ObjectLibrary.Entry])] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = ObjectPalette.search("").filter {
            needle.isEmpty || L($0.label).localizedCaseInsensitiveContains(needle) || $0.label.localizedCaseInsensitiveContains(needle)
        }
        var order: [ObjectCategory] = []
        for entry in found where !order.contains(entry.category) { order.append(entry.category) }
        return order.map { category in (category, found.filter { $0.category == category }) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField(L("Search"), text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($isSearching)
                .accessibilityIdentifier("palette-search")
                .onSubmit { if let first = groups.first?.entries.first { workspace.add(first.id) } }
                .padding(12)
            Divider()
            if groups.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(groups, id: \.category) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(Categories.title(group.category))
                                    .font(.caption).fontWeight(.semibold)
                                    .foregroundStyle(.secondary)
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                                    ForEach(group.entries, id: \.id) { entry in
                                        item(entry)
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Text(L("Click to add, or drag it to its place on the plan"))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(.bar)
        }
        .frame(width: 370, height: 480)
        .onAppear { isSearching = true }
    }

    /// Not a button: a button keeps the mouse to itself, and nothing could be
    /// dragged by it.
    private func item(_ entry: ObjectLibrary.Entry) -> some View {
        Chip.Face(title: L(entry.label), symbol: ObjectSymbols.name(forType: entry.id), isOn: false)
            .help(L(entry.label))
            .onTapGesture { workspace.add(entry.id) }
            .draggable(tag(entry)) {
                Label(L(entry.label), systemImage: ObjectSymbols.name(forType: entry.id))
                    .padding(8).background(.regularMaterial, in: .rect(cornerRadius: 8))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L(entry.label))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { workspace.add(entry.id) }
            .accessibilityIdentifier("palette-" + entry.id)
    }

    /// Asked for as the drag begins, which is when the plan has to know.
    private func tag(_ entry: ObjectLibrary.Entry) -> String {
        workspace.scene.expect(entry.defaultSize)
        return "homestead:" + entry.id
    }
}

enum Categories {
    static func title(_ category: ObjectCategory) -> String {
        switch category {
        case .residential: return L("Home")
        case .access, .path: return L("Paths")
        case .foodAnnual: return L("Beds and fields")
        case .foodPerennial: return L("Orchard and berries")
        case .greenhouse: return L("Under glass")
        case .animal: return L("Animals")
        case .utility: return L("Systems")
        case .water: return L("Water")
        case .energy: return L("Power")
        case .storage: return L("Storage")
        case .leisure: return L("Leisure")
        case .futureExpansion: return L("Kept free")
        case .fence: return L("Fencing")
        }
    }
}
