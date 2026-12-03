import AppKit

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.mainMenu = makeMainMenu()
        app.run()
    }

    /// 前回ドラッグで持ち出したときの一時ファイルを片付ける
    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.removeItem(at: ExplorerModel.dragFolder)
    }

    /// 書類を開かずに起動したときや、窓がない状態で Dock のアイコンを押したときは「開く」パネルを出す
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        NSDocumentController.shared.openDocument(nil)
        return true
    }

    // MARK: - メニュー

    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let app = NSMenu()
        app.addItem(withTitle: "HDI Explorer について", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "HDI Explorer を隠す", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = app.addItem(withTitle: "ほかを隠す", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "すべてを表示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "HDI Explorer を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add(app, title: "HDI Explorer", to: main)

        let file = NSMenu(title: "ファイル")
        file.addItem(withTitle: "開く…", action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")
        // 「メニューを消去」を含むサブメニューに、最近使った項目が自動で並ぶ
        let recent = NSMenu(title: "最近使った項目を開く")
        recent.addItem(withTitle: "メニューを消去", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        file.setSubmenu(recent, for: file.addItem(withTitle: "最近使った項目を開く", action: nil, keyEquivalent: ""))
        file.addItem(.separator())
        file.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        add(file, title: "ファイル", to: main)

        let edit = NSMenu(title: "編集")
        edit.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        add(edit, title: "編集", to: main)

        let window = NSMenu(title: "ウインドウ")
        window.addItem(withTitle: "しまう", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "拡大／縮小", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: "すべてを手前に移動", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        add(window, title: "ウインドウ", to: main)
        NSApplication.shared.windowsMenu = window

        return main
    }

    private static func add(_ menu: NSMenu, title: String, to main: NSMenu) {
        main.setSubmenu(menu, for: main.addItem(withTitle: title, action: nil, keyEquivalent: ""))
    }
}
