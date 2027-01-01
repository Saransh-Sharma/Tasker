import SwiftUI
import Combine
import UIKit

/// The two ledgers intentionally have disjoint field sets. KVS receives only
/// widget preferences. An installation owns its placement and footprint.
@MainActor final class FolioPins: ObservableObject {
    static let shared = FolioPins()
    static let base = "shared"
    private struct Preference: Codable, Equatable {
        var enabled: Bool?
        var form: String?
        var days: Int?
        var revision: Int = 0
        var writer = ""
    }
    private struct Geometry: Codable, Equatable {
        var sizes = [String:String]()
        var positions = [String:Int]()
        var stackFirst: Bool?
    }
    private struct Record: Codable, Equatable {
        var prefs = [String:Preference]()
        var layout = [String:Geometry]()
        var chosen: Set<String> = []
    }
    @Published private var record: Record
    private var undo: Record?
    @Published private(set) var receipt: String?
    @Published private(set) var generation = 0
    private let defaults: UserDefaults
    private var storageKey: String
    private let cloud: NSUbiquitousKeyValueStore?
    private var account: String?
    private let resolveAccount: @MainActor () -> String?
    private let installationKey: String
    private let initial: Record

    private static func accountScope() -> String? {
        guard let token = FileManager.default.ubiquityIdentityToken,
              let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
        else { return nil }
        return data.base64EncodedString()
    }

    private var canShare: Bool {
        guard !accountChanged, let account else { return false }
        return account == resolveAccount()
    }

    // Local tracker identifiers only have meaning inside the current store.
    private static func sharedPreferences(_ preferences: [String:Preference]) -> [String:Preference] {
        preferences.filter { key, _ in
            guard let split = key.firstIndex(of: ".") else { return false }
            let scope = String(key[..<split])
            let signal = String(key[key.index(after: split)...])
            return (scope == base || FolioCatalog.contexts[scope] != nil) && FolioCatalog.labels[signal] != nil
        }
    }
    private var observer: AnyCancellable?
    private var accountObserver: AnyCancellable?
    private var activationObserver: AnyCancellable?
    private var accountChanged = false
    private let remoteKey = "lifeboard.folio.preferences.v1"
    private var writer = UUID().uuidString

    private static func key(_ installation: String, account: String?) -> String {
        installation + (account.map { ".account." + $0 } ?? "")
    }

    init(defaults: UserDefaults = .standard, isolated: Bool = false,
         accountProvider: (@MainActor () -> String?)? = nil) {
        self.defaults = defaults
        let args = ProcessInfo.processInfo.arguments
        let test = args.contains("-UI_TESTING")
        #if targetEnvironment(simulator)
        let allowed = false
        #else
        let allowed = !test && !isolated && !args.contains("-DISABLE_CLOUD_SYNC") && !args.contains("-LIFEBOARD_DISABLE_CLOUDKIT")
        #endif
        if isolated, let accountProvider {
            resolveAccount = accountProvider
        } else {
            resolveAccount = { allowed ? Self.accountScope() : nil }
        }
        let scope = resolveAccount()
        account = scope
        cloud = allowed && scope != nil ? NSUbiquitousKeyValueStore.default : nil
        installationKey = "lifeboard.folio.installation.v1" + (test ? ".tests" : "")
        storageKey = Self.key(installationKey, account: scope)
        if test && ProcessInfo.processInfo.arguments.contains("-RESET_APP_STATE") { defaults.removeObject(forKey: storageKey) }
        var initial = Record()
        for (index, item) in ["sidekick", "focus", "water", "habits", "sleep"].enumerated() {
            initial.prefs["shared." + item] = Preference(enabled: true, form: FolioCatalog.forms[item]?.first, days: 7)
            initial.layout["shared",default: Geometry()].sizes[item] = index == 0 ? "tile" : "small"
            initial.layout["shared",default: Geometry()].positions[item] = index
        }
        self.initial = initial
        record = defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(Record.self, from: $0) } ?? initial
        if allowed {
            accountObserver = NotificationCenter.default.publisher(for: .NSUbiquityIdentityDidChange)
                .receive(on: DispatchQueue.main).sink { [weak self] _ in
                    Task { @MainActor in self?.refreshAccount() }
                }
            activationObserver = NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
                .receive(on: DispatchQueue.main).sink { [weak self] _ in
                    Task { @MainActor in self?.refreshAccount() }
                }
        }
        if let cloud {
            observer = NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud)
                .receive(on: DispatchQueue.main).sink { [weak self] _ in Task { @MainActor in self?.receive() } }
            cloud.synchronize()
            receive()
        }
    }

    // An account notification can arrive after an edit. Drop mutations based on
    // the old snapshot. Never merge an in-flight KVS payload across identities.
    // The new account uses its own local record until the next cold launch.
    @discardableResult
    func refreshAccount() -> Bool {
        let current = resolveAccount()
        guard current != account else { return false }
        accountChanged = true
        observer = nil
        account = current
        storageKey = Self.key(installationKey, account: current)
        dismiss()
        record = defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(Record.self, from: $0) } ?? initial
        generation += 1
        return true
    }

    private func receive() {
        guard !refreshAccount(), canShare, let cloud, let data = cloud.data(forKey: remoteKey),
              let other = try? JSONDecoder().decode([String:Preference].self, from: data) else { return }
        var next = record
        for (key, pref) in Self.sharedPreferences(other) {
            let local = next.prefs[key] ?? Preference()
            if (pref.revision, pref.writer) > (local.revision, local.writer) { next.prefs[key] = pref }
        }
        if next != record { store(next, message: nil, publish: false) }
        // Resend independent edits when two devices published concurrently.
        let shared = Self.sharedPreferences(next.prefs)
        if shared != Self.sharedPreferences(other), let data = try? JSONEncoder().encode(shared), canShare {
            cloud.set(data, forKey: remoteKey)
        }
    }

    private func store(_ next: Record, message: String?, publish: Bool = true) {
        guard !refreshAccount(), next != record else { return }
        var changed = next
        if publish {
            for key in Set(next.prefs.keys).union(record.prefs.keys) where next.prefs[key] != record.prefs[key] {
                var entry = next.prefs[key] ?? Preference()
                entry.revision = max(entry.revision, record.prefs[key]?.revision ?? 0) + 1
                entry.writer = writer
                changed.prefs[key] = entry
            }
        }
        guard let blob = try? JSONEncoder().encode(changed) else { return }
        defaults.set(blob, forKey: storageKey)
        if publish && canShare && changed.prefs != record.prefs, let data = try? JSONEncoder().encode(Self.sharedPreferences(changed.prefs)) {
            cloud?.set(data, forKey: remoteKey)
        }
        undo = message == nil ? nil : record
        record = changed
        receipt = message
        generation += 1
    }
    func restore() { if let undo { store(undo, message: nil) } }
    func dismiss() { receipt = nil; undo = nil }
    func contains(_ id: String) -> Bool { record.prefs["shared." + id]?.enabled == true }
    func pin(_ id: String, size: String, form: String, days: Int) {
        update(FolioTile(id: id, size: size, form: form, days: days), in: Self.base)
    }
    func unpin(_ id: String) { remove(id, in: Self.base) }
    func stackFirst(_ scope: String) -> Bool {
        record.layout[scope]?.stackFirst ?? record.layout[Self.base]?.stackFirst ?? true
    }
    func toggleStack(_ scope: String) {
        var next = record
        next.layout[scope, default: Geometry()].stackFirst = !stackFirst(scope)
        store(next, message: "Stack moved")
    }

    func visible(_ scope: String) -> [FolioTile] {
        let base = record.layout[Self.base] ?? Geometry()
        let local = record.layout[scope] ?? Geometry()
        var visible = [FolioTile]()
        // A new workspace has no signal history. Respect any later personalization.
        let firstVisit = scope == "H10"
        let ids = Set(record.prefs.keys.compactMap { key -> String? in
            guard let separator = key.firstIndex(of:".") else { return nil }
            let value = String(key[key.index(after:separator)...])
            return Self.known(value) ? value : nil
        })
        for id in ids.sorted() {
            let pref = record.prefs["shared." + id]
            let override = record.prefs[scope + "." + id]
            guard (override?.enabled ?? pref?.enabled) == true else { continue }
            if firstVisit && id != "sidekick" && (pref?.revision ?? 0) == 0
                && override?.enabled != true && !record.chosen.contains(id) { continue }
            visible.append(.init(id: id, size: local.sizes[id] ?? base.sizes[id] ?? "small",
                                form: override?.form ?? pref?.form ?? FolioCatalog.forms[id]?.first ?? "line",
                                days: override?.days ?? pref?.days ?? 7))
        }
        visible.sort { (base.positions[$0.id] ?? Int.max) < (base.positions[$1.id] ?? Int.max) }
        if scope != Self.base {
            for (id, pos) in local.positions.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
                guard let index = visible.firstIndex(where: { $0.id == id }) else { continue }
                let item = visible.remove(at: index)
                visible.insert(item, at: min(visible.count, max(0,pos)))
            }
        }
        return visible
    }

    func update(_ tile: FolioTile, in scope: String) {
        var next = record
        assign(tile, scope: scope, to: &next)
        store(next, message: "Widget saved")
    }
    private static func known(_ id: String) -> Bool {
        FolioCatalog.labels[id] != nil || (id.hasPrefix("tracker.") && UUID(uuidString: String(id.dropFirst(8))) != nil)
    }
    private func assign(_ tile: FolioTile, scope: String, to next: inout Record) {
        guard Self.known(tile.id) else { return }
        let key = scope + "." + tile.id
        var preference = next.prefs[key] ?? Preference()
        let inherited = scope == Self.base ? nil : next.prefs["shared." + tile.id]
        // First visit hides inherited defaults until the user explicitly opts in.
        preference.enabled = scope != "H10" && inherited?.enabled == true ? nil : true
        preference.form = inherited?.form == tile.form ? nil : tile.form
        preference.days = inherited?.days == tile.days ? nil : tile.days
        next.prefs[key] = preference
        next.layout[scope, default: Geometry()].sizes[tile.id] = tile.size
    }
    func remove(_ id: String, in scope: String) {
        var next = record
        next.prefs[scope+"."+id] = Preference(enabled: false)
        for key in Array(next.layout.keys) where key == scope || scope == Self.base {
            next.layout[key]?.positions[id] = nil
            next.layout[key]?.sizes[id] = nil
        }
        store(next, message: "Widget removed")
    }
    func resize(_ id: String, to size: String, in scope: String) {
        guard FolioCatalog.sizes.contains(size), visible(scope).contains(where: { $0.id == id && $0.size != size }) else { return }
        var next = record
        next.layout[scope, default: Geometry()].sizes[id] = size
        store(next, message: "Widget resized")
    }
    func move(_ id: String, to pos: Int, in scope: String) {
        var sequence = visible(scope).map(\.id)
        guard let index = sequence.firstIndex(of:id), sequence.indices.contains(pos), index != pos else { return }
        var next = record
        sequence.remove(at: index)
        sequence.insert(id, at: pos)
        for (p, key) in sequence.enumerated() where scope == Self.base || key == id || next.layout[scope]?.positions[key] != nil {
            next.layout[scope,default:Geometry()].positions[key] = p
        }
        store(next, message: "Widget moved")
    }
    func apply(_ preset: FolioPreset, to scope: String) {
        var next = record
        let remaining = visible(scope).filter { old in !preset.tiles.contains { $0.id == old.id } }
        for item in preset.tiles { assign(item, scope: scope, to: &next) }
        for (index, item) in (preset.tiles + remaining).enumerated() {
            next.layout[scope,default:Geometry()].positions[item.id] = index
        }
        next.layout[scope,default:Geometry()].stackFirst = preset.stackFirst
        next.chosen.formUnion(preset.tiles.map(\.id))
        store(next, message: preset.title + " applied")
    }
    func reset(_ scope: String, geometryOnly: Bool) {
        var next = record
        next.layout.removeValue(forKey: scope)
        if !geometryOnly && scope != Self.base {
            for key in next.prefs.keys where key.hasPrefix(scope+".") { next.prefs[key] = Preference() }
        }
        store(next, message: geometryOnly ? "Layout reset" : "Using Shared Home")
    }
    var interests: Set<String> { record.chosen }
}
