import AppKit
import CrawlerKit

/// Spider icon in the menu bar with the most-used switches.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private unowned let app: AppController

    init(app: AppController) {
        self.app = app
        super.init()
        item.button?.image = StatusMenu.icon()
        item.button?.toolTip = "crawler"
        menu.delegate = self
        item.menu = menu
    }

    func remove() { NSStatusBar.system.removeStatusItem(item) }

    static func icon() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let c = CGPoint(x: 9, y: 9.5)
            for side in [-1.0, 1.0] {
                for (i, a) in [-0.9, -0.3, 0.3, 0.9].enumerated() {
                    let p = NSBezierPath()
                    p.lineWidth = 1.2
                    p.lineCapStyle = .round
                    p.move(to: CGPoint(x: c.x + side * 2, y: c.y + Double(i - 2) * 0.8))
                    p.line(to: CGPoint(x: c.x + side * 5, y: c.y + a * 4 - 1.5))
                    p.line(to: CGPoint(x: c.x + side * 8, y: c.y + a * 7.5))
                    p.stroke()
                }
            }
            NSBezierPath(rect: CGRect(x: c.x - 2.5, y: c.y - 5.5, width: 5, height: 4)).fill()
            NSBezierPath(ovalIn: CGRect(x: c.x - 3, y: c.y - 1, width: 6, height: 7)).fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let c = app.config

        let title = NSMenuItem(title: "crawler \(crawlerVersion)", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())

        for m in Mode.allCases {
            let it = NSMenuItem(title: "\(m.rawValue.capitalized)  —  \(m.blurb)", action: #selector(setMode(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = m.rawValue
            it.state = c.mode == m ? .on : .off
            menu.addItem(it)
        }
        menu.addItem(.separator())
        menu.addItem(toggle("Sound", "sound", c.sound))
        menu.addItem(toggle("Highlight words", "highlights", c.highlights))
        menu.addItem(toggle("Silk threads", "threads", c.threads))
        menu.addItem(toggle("Afterimages", "ghosts", c.ghosts))
        menu.addItem(.separator())
        menu.addItem(action("Summon to cursor", #selector(summon)))
        menu.addItem(action("Scatter", #selector(scatter)))
        menu.addItem(action(c.visible ? "Hide" : "Show", #selector(toggleVisible)))
        menu.addItem(.separator())
        menu.addItem(action("Quit crawler", #selector(quit), key: "q"))
    }

    private func toggle(_ title: String, _ key: String, _ on: Bool) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: #selector(flip(_:)), keyEquivalent: "")
        it.target = self
        it.representedObject = key
        it.state = on ? .on : .off
        return it
    }

    private func action(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        it.target = self
        return it
    }

    @objc private func setMode(_ sender: NSMenuItem) {
        app.change { try? $0.set("mode", sender.representedObject as! String) }
    }
    @objc private func flip(_ sender: NSMenuItem) {
        app.change { try? $0.set(sender.representedObject as! String, "toggle") }
    }
    @objc private func toggleVisible() { app.change { $0.visible.toggle() } }
    @objc private func summon() { app.run(.summon) }
    @objc private func scatter() { app.run(.scatter) }
    @objc private func quit() { app.run(.quit) }
}
