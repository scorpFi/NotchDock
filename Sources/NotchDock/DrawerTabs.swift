import SwiftUI

enum DrawerTab: Hashable, Identifiable {
    case tool(NotchModule)
    case scratchpad(UUID)

    init?(id: String) {
        if let module = NotchModule(rawValue: id) { self = .tool(module) }
        else if let noteID = UUID(uuidString: id) { self = .scratchpad(noteID) }
        else { return nil }
    }

    var id: String {
        switch self {
        case .tool(let module): module.rawValue
        case .scratchpad(let id): id.uuidString
        }
    }

    var module: NotchModule? {
        if case .tool(let module) = self { return module }
        return nil
    }

    func title(in notes: [QuickNote]) -> String {
        switch self {
        case .tool(let module): return module.title
        case .scratchpad(let id):
            guard let note = notes.first(where: { $0.id == id }) else { return "Scratchpad" }
            return String(note.displayTitle.prefix(64))
        }
    }

    var tint: Color { module?.tint ?? .mint }
    func width(in space: CGFloat) -> CGFloat { module == nil ? max(0, min(76, space - 28)) : 30 }
}

@MainActor
final class DrawerTabs: ObservableObject {
    private let defaults: UserDefaults
    private let key = "drawerTabs.v1"
    @Published private(set) var pinned: [DrawerTab] {
        didSet { defaults.set(pinned.map(\.id), forKey: key) }
    }
    @Published var selected: DrawerTab
    @Published var start: DrawerTab {
        didSet { defaults.set(start.id, forKey: "startTab") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.stringArray(forKey: key) ?? ["calendar", "reminders", "notes"]
        var seen: Set<DrawerTab> = [.tool(.today)]
        let valid = saved.compactMap(DrawerTab.init(id:)).filter { seen.insert($0).inserted }
        pinned = valid
        let launch = defaults.string(forKey: "startTab").flatMap(DrawerTab.init(id:))
        let initial = launch.flatMap { $0.module != nil || valid.contains($0) ? $0 : nil } ?? .tool(.today)
        selected = initial
        start = initial
        if defaults.string(forKey: "startTab") != initial.id { defaults.set(initial.id, forKey: "startTab") }
    }

    func add(_ tab: DrawerTab) {
        guard tab != .tool(.today), !pinned.contains(tab) else { return }
        pinned.append(tab)
    }

    func remove(_ tab: DrawerTab) {
        guard pinned.contains(tab) else { return }
        if selected == tab { selected = .tool(.today) }
        if start == tab { start = .tool(.today) }
        pinned.removeAll { $0 == tab }
    }

    func reconcile(noteIDs: Set<UUID>) {
        let valid = pinned.filter { tab in
            if case .scratchpad(let id) = tab { return noteIDs.contains(id) }
            return true
        }
        guard valid.count != pinned.count else { return }
        if selected.module == nil && !valid.contains(selected) { selected = .tool(.today) }
        if start.module == nil && !valid.contains(start) { start = .tool(.today) }
        pinned = valid
    }

    // Keep the original quick tools on the right where there is room.
    func trailing(in width: CGFloat) -> [DrawerTab] {
        let capacity = max(0, Int((width - 144) / 30))
        return Array([DrawerTab.tool(.calendar), .tool(.reminders), .tool(.notes)]
            .filter { pinned.contains($0) }.prefix(capacity))
    }

    // Reserve room for the overflow menu and keep the active tab in view.
    func visible(in width: CGFloat, excluding trailing: [DrawerTab] = []) -> [DrawerTab] {
        let leading = pinned.filter { !trailing.contains($0) }
        if leading.reduce(0, { $0 + $1.width(in: width) }) <= width { return leading }
        var remaining = width - 28
        if leading.contains(selected) { remaining -= selected.width(in: width) }
        return leading.filter { tab in
            if tab == selected { return true }
            guard tab.width(in: width) <= remaining else { return false }
            remaining -= tab.width(in: width)
            return true
        }
    }
}
