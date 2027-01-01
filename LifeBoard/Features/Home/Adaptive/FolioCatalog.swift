import SwiftUI
import Combine

/// Pins are additive to the legacy dashboard. No migration writes back to Smart.
/// Keep the widget's semantic choices separate from this installation's geometry.
struct FolioTile: Equatable, Identifiable {
    var id: String
    var size: String
    var form: String
    var days: Int = 7
    var label: String { FolioCatalog.labels[id] ?? id.capitalized }
}

struct FolioPreset: Identifiable {
    let id: String
    let title: String
    let context: String
    let stackFirst: Bool
    let tiles: [FolioTile]
}

enum FolioCatalog {
    static let labels = ["sidekick":"Sidekick","focus":"Focus","water":"Water","habits":"Habits","steps":"Steps","sleep":"Sleep","mood":"Mood","energy":"Energy","reading":"Reading","tasks":"Tasks","minutes":"Exercise","distance":"Distance","calm":"Meditation","routine":"Routine","weight":"Weight","daylight":"Daylight","screen":"Screen time","stand":"Stand hours","pages":"Pages read","writing":"Journal","coffee":"Caffeine","meetings":"Meetings","friends":"Social time","pulse":"Resting pulse","plants":"Plant care"]
    static let forms = ["sidekick":["chat","catch","feeling","brief"],"focus":["clock","bars","line","calendar"],"water":["drops","ring","bars","calendar"],"habits":["checks","calendar","ring","bars"],"steps":["line","bars","ring","calendar"],"sleep":["night","line","ring","bars"],"mood":["mirror","faces","calendar","line"],"energy":["cells","bars","line"],"reading":["clock","calendar","bars","line"],"tasks":["checks","bars","ring","calendar"],"minutes":["ring","bars","calendar","line"],"distance":["line","bars","ring"],"calm":["clock","ring","calendar","bars"],"routine":["checks","ring","calendar","bars"],"weight":["line","bars"],"daylight":["sunrise","bars","ring","calendar"],"screen":["bars","line","calendar"],"stand":["cells","ring","calendar","bars"],"pages":["books","calendar","bars","ring"],"writing":["calendar","bars","line"],"coffee":["bars","line","calendar"],"meetings":["bars","calendar","line"],"friends":["clock","bars","calendar","ring"],"pulse":["line","bars"],"plants":["checks","ring","bars","calendar"]]
    static let styles = ["chat":"Ask","catch":"Capture","feeling":"Mood","brief":"Briefing","mirror":"Sidekick","clock":"Dial","drops":"Drops","checks":"Checks","line":"Trend","bars":"Bars","faces":"Faces","cells":"Segments","ring":"Ring","calendar":"Heatmap","night":"Nights","sunrise":"Sun arc","books":"Books"]
    static let sizes = ["small","tile","wide","large"]
    static let contexts = ["H01":"Morning","H05":"Packed day","H06":"In focus","H07":"Welcome back","H08":"Clear day","H09":"Evening","H10":"First visit"]
    static let presets: [FolioPreset] = [
        FolioPreset(id: "sunrise", title: "First light", context: "H01", stackFirst: false, tiles: [
            FolioTile(id: "sidekick", size: "tile", form: "brief"),
            FolioTile(id: "daylight", size: "small", form: "sunrise"),
            FolioTile(id: "water", size: "small", form: "drops")
        ]),
        FolioPreset(id: "pocket", title: "Pocket planner", context: "H01", stackFirst: false, tiles: [
            FolioTile(id: "focus", size: "small", form: "clock"),
            FolioTile(id: "tasks", size: "small", form: "checks"),
            FolioTile(id: "habits", size: "wide", form: "checks")
        ]),
        FolioPreset(id: "ritual", title: "Morning ritual", context: "H01", stackFirst: true, tiles: [
            FolioTile(id: "routine", size: "tile", form: "checks"),
            FolioTile(id: "coffee", size: "tile", form: "bars"),
            FolioTile(id: "plants", size: "wide", form: "checks"),
            FolioTile(id: "water", size: "small", form: "drops"),
            FolioTile(id: "daylight", size: "small", form: "sunrise")
        ]),
        FolioPreset(id: "agenda", title: "Back to back", context: "H05", stackFirst: false, tiles: [
            FolioTile(id: "meetings", size: "wide", form: "bars"),
            FolioTile(id: "energy", size: "small", form: "cells"),
            FolioTile(id: "sidekick", size: "small", form: "catch")
        ]),
        FolioPreset(id: "margin", title: "Breathing room", context: "H05", stackFirst: true, tiles: [
            FolioTile(id: "tasks", size: "large", form: "calendar"),
            FolioTile(id: "focus", size: "small", form: "clock"),
            FolioTile(id: "stand", size: "small", form: "cells")
        ]),
        FolioPreset(id: "studio", title: "Deep work", context: "H06", stackFirst: true, tiles: [
            FolioTile(id: "stand", size: "small", form: "cells"),
            FolioTile(id: "water", size: "small", form: "drops")
        ]),
        FolioPreset(id: "return", title: "Ease back in", context: "H07", stackFirst: false, tiles: [
            FolioTile(id: "calm", size: "tile", form: "clock"),
            FolioTile(id: "sidekick", size: "tile", form: "chat")
        ]),
        FolioPreset(id: "trail", title: "Out for a walk", context: "H08", stackFirst: false, tiles: [
            FolioTile(id: "steps", size: "large", form: "line"),
            FolioTile(id: "distance", size: "small", form: "line"),
            FolioTile(id: "minutes", size: "small", form: "ring"),
            FolioTile(id: "pulse", size: "wide", form: "line")
        ]),
        FolioPreset(id: "library", title: "Reading nook", context: "H08", stackFirst: false, tiles: [
            FolioTile(id: "pages", size: "tile", form: "books"),
            FolioTile(id: "reading", size: "tile", form: "clock")
        ]),
        FolioPreset(id: "dusk", title: "Afterglow", context: "H09", stackFirst: false, tiles: [
            FolioTile(id: "mood", size: "tile", form: "mirror"),
            FolioTile(id: "sleep", size: "tile", form: "night"),
            FolioTile(id: "writing", size: "wide", form: "calendar")
        ]),
        FolioPreset(id: "night", title: "Last light", context: "H09", stackFirst: true, tiles: [
            FolioTile(id: "sidekick", size: "wide", form: "feeling"),
            FolioTile(id: "screen", size: "small", form: "bars"),
            FolioTile(id: "friends", size: "small", form: "clock"),
            FolioTile(id: "sleep", size: "large", form: "night")
        ]),
        FolioPreset(id: "hello", title: "First hello", context: "H10", stackFirst: false, tiles: [
            FolioTile(id: "sidekick", size: "wide", form: "chat")
        ])
    ]

    static func suggestions(context: String, pins: Set<String>, interests: Set<String>, unavailable: Set<String>) -> [FolioPreset] {
        if context != "H10" && pins.isEmpty && interests.isEmpty { return [presets[0], presets[1], presets[5]] }
        func score(_ layout: FolioPreset) -> Int {
            let keys = Set(layout.tiles.map(\.id))
            var pts = layout.context == context ? 4 : 0
            if !keys.isDisjoint(with: interests) { pts += 2 }
            return pts + min(2, keys.intersection(pins).count) - min(2, keys.intersection(unavailable).count)
        }
        let sorted = presets.sorted { score($0) > score($1) }
        var result = [FolioPreset]()
        for layout in sorted {
            if result.count == 2 && result.allSatisfy({ $0.context == layout.context }) { continue }
            result.append(layout)
            if result.count == 3 { break }
        }
        return result
    }
}

struct FolioPlacement: Equatable {
    var tile: FolioTile
    var x: Int
    var y: Int
    var w: Int
    var h: Int

    static func pack(_ tiles: [FolioTile], columns: Int) -> [Self] {
        let width = max(columns, 1)
        var used = Set<Int>()
        return tiles.map { tile in
            let w = min(width, ["wide", "large"].contains(tile.size) ? 2 : 1)
            let h = ["tile", "large"].contains(tile.size) ? 2 : 1
            var pos = 0
            while true {
                let cells = (0..<h).flatMap { row in (0..<w).map { pos + row * width + $0 } }
                if pos % width + w <= width && used.isDisjoint(with: cells) {
                    used.formUnion(cells)
                    return Self(tile: tile, x: pos % width, y: pos / width, w: w, h: h)
                }
                pos += 1
            }
        }
    }
}
