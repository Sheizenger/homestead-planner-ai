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
                                        Chip(title: L(entry.label), symbol: ObjectSymbols.name(forType: entry.id), isOn: false) { workspace.add(entry.id) }
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(width: 370, height: 480)
        .onAppear { isSearching = true }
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
