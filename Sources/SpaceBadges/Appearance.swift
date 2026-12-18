import AppKit

struct Appearance: Codable, Equatable {
    enum Content: String, Codable, CaseIterable {
        case both = "アイコンと名前"
        case icon = "アイコンのみ"
        case name = "名前のみ"
    }
    enum Size: String, Codable, CaseIterable {
        case small = "小"
        case standard = "標準"
        case large = "大"
        var icon: CGFloat {
            switch self {
            case .small: return 24
            case .standard: return 32
            case .large: return 40
            }
        }
        var font: CGFloat {
            switch self {
            case .small: return 10.5
            case .standard: return 11.5
            case .large: return 13
            }
        }
    }
    enum Background: String, Codable, CaseIterable {
        case light = "薄め（60%）"
        case standard = "標準（85%）"
        case solid = "不透明（100%）"
        var alpha: CGFloat {
            switch self {
            case .light: return 0.60
            case .standard: return 0.85
            case .solid: return 1
            }
        }
    }

    var content = Content.both
    var size = Size.standard
    var background = Background.standard
    var titles = false

    static let key = "BadgeAppearance"
    static func load(from defaults: UserDefaults = .standard) -> Appearance {
        guard let data = defaults.data(forKey: key),
            let result = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return result
    }
    func save(to defaults: UserDefaults = .standard) {
        if self == Self() {
            defaults.removeObject(forKey: Self.key)
        } else if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }
}

extension Agent {
    func addAppearanceMenu() {
        let root = NSMenuItem(title: "バッジの設定", action: nil, keyEquivalent: "")
        menu.addItem(root)
        let options = NSMenu(title: root.title)
        options.autoenablesItems = false
        root.submenu = options
        func choices<T: RawRepresentable & CaseIterable & Equatable>(
            _ label: String, _ key: WritableKeyPath<Appearance, T>
        ) where T.RawValue == String {
            let parent = options.addItem(withTitle: label, action: nil, keyEquivalent: "")
            let group = NSMenu(title: label)
            group.autoenablesItems = false
            parent.submenu = group
            for value in T.allCases {
                let entry = group.addItem(
                    withTitle: value.rawValue, action: #selector(changeSetting(_:)), keyEquivalent: "")
                entry.target = self
                actions.append((entry, { $0[keyPath: key] == value }, { $0[keyPath: key] = value }))
            }
        }
        choices("表示形式", \.content)
        choices("サイズ", \.size)
        choices("背景の濃さ", \.background)
        let titles = options.addItem(
            withTitle: "同じアプリのときだけウインドウ名を表示", action: #selector(changeSetting(_:)), keyEquivalent: "")
        titles.target = self
        titles.toolTip = "識別できた全画面ウインドウの短いタイトルを表示します。アイコンのみでは表示しません。"
        actions.append((titles, { $0.titles }, { $0.titles.toggle() }))
        options.addItem(.separator())
        let reset = options.addItem(
            withTitle: "初期値に戻す", action: #selector(changeSetting(_:)), keyEquivalent: "")
        reset.target = self
        actions.append((reset, { _ in false }, { $0 = Appearance() }))
        reflectSettings()
    }

    func reflectSettings() {
        for (item, selected, _) in actions { item.state = selected(appearance) ? .on : .off }
    }

    @objc func changeSetting(_ sender: NSMenuItem) {
        guard let action = actions.first(where: { $0.0 === sender }) else { return }
        action.2(&appearance)
        if !testing && !replay { appearance.save() }
        reflectSettings()
        invalidate()
        updateMenu()
        schedule(0.01)
    }
}
