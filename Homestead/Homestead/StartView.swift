//
//  StartView.swift
//  Homestead
//

import SwiftUI
import HomesteadEngine
import HomesteadCore

/// What a new plan opens on: say it in your own words, or take a ready-made
/// one and change it.
struct StartView: View {
    @Bindable var workspace: Workspace
    @State private var reading = BriefText.Reading()
    @State private var kept: [PlanLibrary.Entry] = []
    @FocusState private var isWriting: Bool

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 8) {
                        Image(systemName: "house.and.flag.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(Theme.accent)
                            .padding(.bottom, 4)
                        Text(L("What would you like to build?"))
                            .font(.system(size: 28, weight: .semibold))
                        Text(L("Describe the place, or fill in the form on the left."))
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .trailing, spacing: 10) {
                        TextField(L("A family of 4, a garden and berries, a dozen hens, a sauna and a garage…"), text: $workspace.words, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.title3)
                            .lineLimit(3...6)
                            .focused($isWriting)
                            .onSubmit(begin)
                            .accessibilityIdentifier("description")
                        HStack(alignment: .bottom, spacing: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                if !reading.findings.isEmpty { Understood(points: reading.findings) }
                                if let hint { Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Button(L("Make a plan"), systemImage: "sparkles", action: begin)
                                .buttonStyle(.borderedProminent)
                                .controlSize(.large)
                                .fixedSize()
                                .disabled(isBlank)
                                .accessibilityIdentifier("make-plan")
                        }
                    }
                    .padding(16)
                    .background(.background.secondary, in: .rect(cornerRadius: 16))
                    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.separator) }

                    HStack(spacing: 6) {
                        Image(systemName: "thermometer.snowflake").foregroundStyle(.secondary)
                        Text(L("Winters and building rules of")).foregroundStyle(.secondary)
                        TownMenu(title: workspace.model.document.plot.site.map { L($0.name) } ?? L("Not chosen")) { workspace.choose($0) }
                    }
                    .font(.callout)
                    .padding(.vertical, -12)

                    HStack(spacing: 12) {
                        land(L("Found a plot?"), L("Paste the listing, a map link or the coordinates: the plan goes on the real ground, hills and neighbours and all."), "mappin.and.ellipse") { workspace.chooseLand(on: .map) }
                        land(L("Any shape"), L("Draw the outline corner by corner, by the lengths in the papers."), "skew") { workspace.chooseLand(on: .paper) }
                    }

                    if !kept.isEmpty { KeptPlans(workspace: workspace, entries: $kept) }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("Or start from one of these"))
                            .font(.headline)
                        HStack(spacing: 12) {
                            ForEach(PlanTemplate.allCases) { template in
                                Button { workspace.start(from: template) } label: { card(template) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: 660)
                .padding(32)
                // In the middle of a tall window, and scrolled in a short one.
                .frame(maxWidth: .infinity, minHeight: space.size.height)
            }
        }
        .background(.background)
        .onAppear { isWriting = true }
        .onChange(of: workspace.words, initial: true) { reading = BriefText.read(workspace.words, metresPerUnit: 1 / Format.lengthFactor) }
        .task { if let library = workspace.store.library { kept = await KeptPlans.read(library) } }
    }

    private func land(_ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Theme.accent).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.background.secondary, in: .rect(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator) }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private func card(_ template: PlanTemplate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(1.5, contentMode: .fit)
                .overlay { Image("start-" + template.rawValue).resizable().scaledToFill() }
                .clipShape(.rect(cornerRadius: 9))
                .accessibilityHidden(true)
            Text(L(template.title)).font(.headline)
            Text(L(template.summary))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
        .background(.background.secondary, in: .rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator) }
        .contentShape(.rect(cornerRadius: 14))
    }

    private var isBlank: Bool { workspace.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// What to say next: the one thing a plan depends on most and nobody
    /// mentions, or that nothing was understood yet.
    private var hint: String? {
        if isBlank { return L("You can name the size of the plot, the town, a river, the house, the beds and the animals.") }
        if reading.isEmpty { return workspace.words.count > 12 ? L("Nothing recognised yet. Name what you want: a greenhouse, goats, a sauna…") : nil }
        let plot = workspace.model.document.plot
        guard reading.land.area == nil, reading.land.width == nil, plot.site?.latitude == nil else { return nil }
        return L("The plot is taken as %@. Say otherwise: “10 ares”, “25 by 40 m”.", Format.acreage(Polygon.area(plot.boundary)))
    }

    private func begin() {
        guard !isBlank else { return }
        workspace.begin()
    }
}
