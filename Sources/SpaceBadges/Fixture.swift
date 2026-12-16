import Foundation

// Synthetic only. No input from the system, no production fallback to generated geometry.
struct Fixture {
    let screen = Screen(id: 42, primary: CGRect(x: 0, y: 0, width: 1720, height: 1000), only: true)
    let names = ["Sora", "Mori", "Taki", "Kumo", "Nami", "Akari", "Tsuki", "Kaze", "Yama", "Hoshi", "Hana"]
    var apps: [Candidate] {
        names.enumerated().map {
            Candidate(
                pid: Int32($0.offset + 1), app: AppIdentity(bundle: "test.\($0.offset)", name: $0.element))
        }
    }
    func row() -> Sample {
        let matcher = Resolver(apps: apps, labels: Labels(fullscreen: ["全画面「%@」"], desktop: ["作業机%@"]))
        var tiles: [Tile] = []
        var x: CGFloat = 22
        for index in 0...12 {
            let hovered = index == 1
            let w: CGFloat = index == 12 ? 36 : (hovered ? 163 : 122)
            let h: CGFloat = index == 12 ? 36 : (hovered ? 105 : 82)
            let r = CGRect(x: x, y: 74 - h / 2, width: w, height: h)
            let attr: TileAttributes
            switch index {
            case 0: attr = TileAttributes(title: "作業机1")
            case 12: attr = TileAttributes(add: true)
            default: attr = TileAttributes(title: names[index - 1], detail: "全画面「\(names[index-1])」")
            }
            tiles.append(Tile(id: index, rect: r, match: matcher.resolve(attr)))
            x += w + 10
        }
        return Sample.classify(tiles, screen: screen, display: screen.id, frame: nil)
    }
}
