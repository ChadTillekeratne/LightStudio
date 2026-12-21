import Foundation

struct Tile: Codable, Identifiable {
    let id: UUID
    var look: Look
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
}

struct Library: Codable {
    private(set) var shelves: [Shelf]
    var selected: UUID?
    enum CodingKeys: CodingKey { case shelves }
    init(items: [Look]) {
        shelves = [Shelf(title: "My presets", tiles: items.map(Tile.init))]
    }
    var items: [Look] { shelves.flatMap { $0.tiles.map(\.look) } }
    func location(_ id: UUID) -> (Int, Int)? {
        for (s, shelf) in shelves.enumerated() {
            if let n = shelf.tiles.firstIndex(where: { $0.id == id }) { return (s, n) }
        }
        return nil
    }
    func changed(_ look: Look) -> Bool {
        guard let selected, let (s, n) = location(selected) else { return false }
        return shelves[s].tiles[n].look != look
    }
    mutating func update(_ look: Look) {
        guard let selected, let (s, n) = location(selected) else { return }
        shelves[s].tiles[n].look = look
    }
    mutating func add(_ look: Look, to id: UUID? = nil) {
        let s = shelves.firstIndex { $0.id == id } ?? 0
        let tile = Tile(look)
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
        shelves.insert(Shelf(title: title), at: 0)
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
        guard shelves.count > 1, let i = shelves.firstIndex(where: { $0.id == id }) else { return }
        let old = shelves.remove(at: i)
        shelves[0].tiles.append(contentsOf: old.tiles)
        shelves[0].collapsed = false
    }
    // A tile dropped on another takes its position. Dropping on a header appends.
    mutating func move(_ id: UUID, to shelf: UUID, tile: UUID? = nil) -> Bool {
        guard let dest = shelves.firstIndex(where: { $0.id == shelf }) else { return false }
        if let src = shelves.firstIndex(where: { $0.id == id }) {
            guard src != dest else { return false }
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
