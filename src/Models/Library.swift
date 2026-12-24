import Foundation

struct Tile: Codable, Identifiable {
    let id: UUID
    var look: Look
    var nanoleaf: String?
    var deviceIDs: Set<String>?
    init(_ look: Look) {
        id = UUID()
        self.look = look
    }
}

struct Shelf: Codable, Identifiable {
    var id = UUID()
    var title: String
    var tiles: [Tile] = []
    var collapsed = false
    var unsectioned: Bool { title.isEmpty }
    var menuTitle: String { unsectioned ? "No Section" : title }
}

struct Library: Codable {
    private(set) var shelves: [Shelf]
    var selected: UUID?
    enum CodingKeys: CodingKey { case shelves }
    init(items: [Look]) {
        shelves = [Shelf(title: "", tiles: items.map(Tile.init))]
    }
    // An untitled shelf stores loose tiles using the existing on-disk format.
    mutating func prepareDevicePresets() {
        if shelves.count == 1 && shelves[0].title == "My presets" {
            shelves[0].title = ""
            shelves[0].collapsed = false
        }
        if !shelves.contains(where: \.unsectioned) {
            shelves.insert(Shelf(title: ""), at: 0)
        }
    }
    var items: [Look] { shelves.flatMap { $0.tiles.map(\.look) } }
    func location(_ id: UUID) -> (Int, Int)? {
        for (s, shelf) in shelves.enumerated() {
            if let n = shelf.tiles.firstIndex(where: { $0.id == id }) { return (s, n) }
        }
        return nil
    }
    func changed(_ look: Look, nanoleaf: String? = nil) -> Bool {
        guard let selected, let (s, n) = location(selected) else { return false }
        let tile = shelves[s].tiles[n]
        guard tile.nanoleaf == nanoleaf else { return true }
        return nanoleaf == nil ? tile.look != look : tile.look.brightness != look.brightness
    }
    mutating func update(_ look: Look, nanoleaf: String? = nil) {
        guard let selected, let (s, n) = location(selected) else { return }
        shelves[s].tiles[n].look = look
        shelves[s].tiles[n].nanoleaf = nanoleaf
    }
    mutating func add(_ look: Look, nanoleaf: String? = nil, to id: UUID? = nil) {
        let s = shelves.firstIndex { $0.id == id } ?? 0
        var tile = Tile(look)
        tile.nanoleaf = nanoleaf
        shelves[s].collapsed = false
        shelves[s].tiles.insert(tile, at: 0)
        selected = tile.id
    }
    mutating func remove(_ id: UUID) {
        guard let (s, n) = location(id) else { return }
        shelves[s].tiles.remove(at: n)
        if selected == id { selected = nil }
    }
    mutating func create(_ title: String) {
        guard !title.isEmpty else { return }
        shelves.insert(Shelf(title: title), at: shelves.first?.unsectioned == true ? 1 : 0)
    }
    mutating func rename(_ id: UUID, to title: String) {
        guard let i = shelves.firstIndex(where: { $0.id == id }) else { return }
        shelves[i].title = title
    }
    mutating func toggle(_ id: UUID) {
        guard let i = shelves.firstIndex(where: { $0.id == id }) else { return }
        shelves[i].collapsed.toggle()
    }
    mutating func dissolve(_ id: UUID) {
        prepareDevicePresets()
        guard let i = shelves.firstIndex(where: { $0.id == id && !$0.unsectioned }) else { return }
        let old = shelves.remove(at: i)
        shelves[0].tiles.append(contentsOf: old.tiles)
        shelves[0].collapsed = false
    }
    // A tile dropped on another takes its position. Dropping on a header appends.
    mutating func move(_ id: UUID, to shelf: UUID, tile: UUID? = nil) -> Bool {
        guard let dest = shelves.firstIndex(where: { $0.id == shelf }) else { return false }
        if let src = shelves.firstIndex(where: { $0.id == id }) {
            guard src != dest, !shelves[src].unsectioned, !shelves[dest].unsectioned else { return false }
            let item = shelves.remove(at: src)
            shelves.insert(item, at: dest)
            return true
        }
        guard let (s, n) = location(id), id != tile else { return false }
        let slot = shelves[dest].tiles.firstIndex { $0.id == tile }
        let item = shelves[s].tiles.remove(at: n)
        shelves[dest].tiles.insert(item, at: slot ?? shelves[dest].tiles.count)
        shelves[dest].collapsed = false
        return true
    }
}

extension Library {
    func tile(_ id: UUID) -> Tile? {
        guard let (s, n) = location(id) else { return nil }
        return shelves[s].tiles[n]
    }

    mutating func assign(_ ids: Set<String>, to id: UUID) {
        guard !ids.isEmpty, let (s, n) = location(id) else { return }
        shelves[s].tiles[n].deviceIDs = ids
    }

    func visible(for ids: Set<String>, editing: Bool) -> [Shelf] {
        return shelves.compactMap { section in
            var result = section
            result.tiles = section.tiles.filter { !($0.deviceIDs ?? []).isDisjoint(with: ids) }
            // Keep empty drop targets available without exposing another device's sections.
            if !result.tiles.isEmpty || (editing && section.tiles.isEmpty) { return result }
            return nil
        }
    }
}
