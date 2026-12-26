//
//  Theme.swift
//  Homestead
//

import SwiftUI
import AppKit
import HomesteadEngine

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }

    /// One colour by day and another by night.
    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

enum Theme {
    static let accent = Color(light: 0x2f8f5b, dark: 0x5cc98d)

    /// Magnitude: one hue, for every bar and meter.
    static let bar = Color(light: 0x257de0, dark: 0x338ced)
    static let track = Color.primary.opacity(0.08)

    /// What the ground is used for. The order is the one the palette was
    /// checked in for colour-blind readers, neighbour against neighbour, so it
    /// is also the order they are drawn in; open ground is grey because it is
    /// the background to the rest.
    static let water = Color(light: 0x257de0, dark: 0x338ced)
    static let buildings = Color(light: 0xf47230, dark: 0xe76624)
    static let growing = Color(light: 0x00b894, dark: 0x00a888)
    static let animals = Color(light: 0xf2a600, dark: 0xd28e05)
    static let paved = Color(light: 0xee7fac, dark: 0xe24d8b)
    static let open = Color.primary.opacity(0.16)

    /// The same colours the pipes have in the 3D view.
    static func service(_ kind: ServiceKind) -> Color {
        switch kind {
        case .water: return Color(hex: 0x3b8df0)
        case .garden: return Color(hex: 0x12b89a)
        case .sewer: return Color(hex: 0xf07a35)
        case .power: return Color(hex: 0xf5b81c)
        }
    }
}

extension WarningSeverity {
    var symbol: String {
        switch self {
        case .info: return "info.circle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        }
    }

    var colour: Color {
        switch self {
        case .info: return .blue
        case .caution: return .orange
        case .critical: return .red
        }
    }

    var title: String {
        switch self {
        case .info: return L("Worth knowing")
        case .caution: return L("Take care")
        case .critical: return L("Must fix")
        }
    }
}

extension PlanningMode {
    var title: String {
        switch self {
        case .productionMax: return L("Biggest harvest")
        case .minimumMaintenance: return L("Least work")
        case .beautyBalanced: return L("Balanced")
        case .safetyFirst: return L("Safety first")
        }
    }

    var symbol: String {
        switch self {
        case .productionMax: return "basket.fill"
        case .minimumMaintenance: return "leaf.fill"
        case .beautyBalanced: return "scale.3d"
        case .safetyFirst: return "shield.fill"
        }
    }
}
