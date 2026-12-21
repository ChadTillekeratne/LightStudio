import Foundation

@main struct Checks {
    static func main() throws {
        let a = Look(brightness: 17)
        let b = Look(rgb: true, brightness: 22)
        let c = Look(scene: Scene())
        var lib = Library(items: [a, b, c, a])
        let main = lib.shelves[0].id
        let ids = lib.shelves[0].tiles.map(\.id)
        lib.selected = ids[0]
        precondition(lib.move(ids[0], to: main, tile: ids[2]))
        precondition(lib.items == [b, c, a, a])
        precondition(lib.move(ids[0], to: main, tile: ids[1]))
        precondition(lib.items == [a, b, c, a])
        lib.create("Custom")
        let dest = lib.shelves[0].id
        lib.toggle(dest)
        precondition(lib.move(ids[0], to: dest))
        precondition(!lib.shelves[0].collapsed && lib.selected == ids[0])
        lib.update(b)
        precondition(lib.shelves[0].tiles[0].look == b && lib.items.last == a)
        precondition(lib.move(ids[2], to: dest, tile: ids[0]))
        precondition(lib.shelves[0].tiles.map(\.look) == [c, b])
        precondition(lib.move(dest, to: main))
        precondition(lib.shelves.last?.id == dest)
        lib.rename(dest, to: "Effects")
        lib.toggle(dest)
        let data = try JSONEncoder().encode(lib)
        var loaded = try JSONDecoder().decode(Library.self, from: data)
        precondition(
            loaded.selected == nil && loaded.shelves.last?.title == "Effects"
                && loaded.shelves.last!.collapsed)
        loaded.dissolve(dest)
        precondition(loaded.items == [b, a, c, b] && loaded.shelves.count == 1)
        loaded.dissolve(main)
        precondition(loaded.shelves.count == 1)
        precondition(!loaded.move(UUID(), to: main))
        print("Ordering, duplicates, selection, persistence and section removal passed")
    }
}
