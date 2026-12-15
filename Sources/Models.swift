import AppKit
import SwiftUI

// MARK: - Data

struct KTask: Identifiable, Hashable {
    let id: String
    let projectId: String
    let projectName: String
    let title: String
    let due: Date?
    let isAllDay: Bool
    let priority: Int   // TickTick: 0 none, 1 low, 3 medium, 5 high
}

struct KEvent: Identifiable, Hashable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: NSColor
    let location: String?
}

enum PetMood: String, CaseIterable {
    case idle, happy, alert, sleepy, thinking
}

struct KayaPose {
    var t: Double
    var mood: PetMood
    var hop: Double = 0      // 0 = not hopping, (0,1) = hop progress
    var badge: Int = 0
    var character: PetCharacter = .kaya
    var heat: Double = 0         // Spark/Bolt: 0 = nothing due soon … 1 = due in about 30 minutes
    var overdue: Bool = false    // Spark/Bolt turn red
    var sparkColor: UInt32 = CharacterColors.spark
    var boltShell: UInt32 = CharacterColors.boltShell
    var boltLights: UInt32 = CharacterColors.boltLights
}

// MARK: - Palette

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

enum K {
    static let fur      = Color(hex: 0xF0703F)
    static let furShade = Color(hex: 0xD65A2C)
    static let cream    = Color(hex: 0xFFF4E6)
    static let paper    = Color(hex: 0xFFFBF4)
    static let ink      = Color(hex: 0x1E1F2E)
    static let blush    = Color(hex: 0xFF8FA3)
    static let teal     = Color(hex: 0x23A89A)
    static let gold     = Color(hex: 0xFFC24B)
    static let coral    = Color(hex: 0xF0503F)

    static func priority(_ p: Int) -> Color {
        switch p {
        case 5: return Color(hex: 0xE5484D)
        case 3: return Color(hex: 0xF5A524)
        case 1: return Color(hex: 0x3E7BFA)
        default: return ink.opacity(0.35)
        }
    }
}

// MARK: - Small helpers

enum Fmt {
    static func time(_ d: Date) -> String {
        d.formatted(date: .omitted, time: .shortened)
    }
    static func plural(_ n: Int, _ word: String) -> String {
        n == 1 ? "1 \(word)" : "\(n) \(word)s"
    }
    /// A "brief day" starts at 4am, so working past midnight doesn't count as the next morning.
    static func briefKey(_ now: Date = Date()) -> String {
        let shifted = now.addingTimeInterval(-4 * 3600)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: shifted)
    }
}
