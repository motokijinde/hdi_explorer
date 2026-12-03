import AppKit
import HDIKit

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
        app.addItem(withTitle: L("HDI Explorer について", "About HDI Explorer"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: L("HDI Explorer を隠す", "Hide HDI Explorer"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = app.addItem(withTitle: L("ほかを隠す", "Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: L("すべてを表示", "Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: L("HDI Explorer を終了", "Quit HDI Explorer"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add(app, title: "HDI Explorer", to: main)

        let file = NSMenu(title: L("ファイル", "File"))
        file.addItem(withTitle: L("開く…", "Open…"), action: #selector(NSDocumentController.openDocument(_:)), keyEquivalent: "o")
        // 「メニューを消去」を含むサブメニューに、最近使った項目が自動で並ぶ
        let recent = NSMenu(title: L("最近使った項目を開く", "Open Recent"))
        recent.addItem(withTitle: L("メニューを消去", "Clear Menu"), action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
        file.setSubmenu(recent, for: file.addItem(withTitle: L("最近使った項目を開く", "Open Recent"), action: nil, keyEquivalent: ""))
        file.addItem(.separator())
        file.addItem(withTitle: L("閉じる", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        add(file, title: L("ファイル", "File"), to: main)

        let edit = NSMenu(title: L("編集", "Edit"))
        edit.addItem(withTitle: L("カット", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("コピー", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("ペースト", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("すべてを選択", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        add(edit, title: L("編集", "Edit"), to: main)

        let window = NSMenu(title: L("ウインドウ", "Window"))
        window.addItem(withTitle: L("しまう", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: L("拡大／縮小", "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: L("すべてを手前に移動", "Bring All to Front"), action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        add(window, title: L("ウインドウ", "Window"), to: main)
        NSApplication.shared.windowsMenu = window

        return main
    }

    private static func add(_ menu: NSMenu, title: String, to main: NSMenu) {
        main.setSubmenu(menu, for: main.addItem(withTitle: title, action: nil, keyEquivalent: ""))
    }
}
