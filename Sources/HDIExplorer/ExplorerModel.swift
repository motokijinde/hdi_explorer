import AppKit
import HDIKit
import SwiftUI

@MainActor
final class ExplorerModel: ObservableObject {
    @Published private(set) var volume: FATVolume?
    @Published private(set) var path: [(name: String, dir: DirRef)] = []
    @Published private(set) var entries: [DirEntry] = []
    @Published var selection = Set<DirEntry.ID>()

    var pathText: String { "A:\\" + path.map(\.name).joined(separator: "\\") }
    var freeText: String {
        let free = volume?.freeBytes.formatted() ?? "0"
        return L("空き \(free) バイト", "\(free) bytes free")
    }
    var partitions: [Partition] { volume?.image.partitions ?? [] }
    private var currentDir: DirRef { path.last?.dir ?? .root }

    init(volume: FATVolume) {
        self.volume = volume
        reload()
    }

    // MARK: - 移動

    func selectPartition(_ p: Partition) {
        guard let image = volume?.image, p != volume?.partition else { return }
        do {
            volume = try FATVolume(image: image, partition: p)
            path = []
            reload()
        } catch {
            showError(error)
        }
    }

    func enter(_ id: DirEntry.ID) {
        guard let e = entries.first(where: { $0.id == id }), e.isDirectory else { return }
        path.append((e.name, .cluster(e.firstCluster)))
        reload()
    }

    func goUp() {
        guard !path.isEmpty else { return }
        path.removeLast()
        reload()
    }

    private func reload() {
        entries = (volume?.list(currentDir) ?? []).sorted {
            $0.isDirectory != $1.isDirectory ? $0.isDirectory : $0.name < $1.name
        }
        selection = []
    }

    // MARK: - 追加・書き出し・削除

    func handleDrop(_ urls: [URL]) {
        add(urls)
    }

    func addPanel() {
        let panel = NSOpenPanel()
        panel.message = L("ディスクイメージに追加するファイルを選んでください", "Choose files to add to the disk image")
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    private static let fileKeys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .contentModificationDateKey]

    private func add(_ urls: [URL]) {
        guard let volume else { return }
        var errors: [String] = []
        var changed = false
        for url in urls where !url.lastPathComponent.hasPrefix(".") {
            let name = url.lastPathComponent
            do {
                let values = try url.resourceValues(forKeys: Self.fileKeys)
                let date = values.contentModificationDate ?? Date()
                let existing = volume.entry(named: name, in: currentDir)
                if values.isDirectory == true {
                    if let existing {
                        guard existing.isDirectory else {
                            errors.append(L("「\(existing.name)」という名前のファイルが既にあるため、フォルダを追加できません",
                                          "Cannot add the folder because a file named \"\(existing.name)\" already exists"))
                            continue
                        }
                        guard confirm(L("フォルダ「\(existing.name)」は既にあります。中身を追加しますか？",
                                        "The folder \"\(existing.name)\" already exists. Add the contents to it?"),
                                      info: L("同じ名前のファイルは上書きされます（読み取り専用・システムのファイルは上書きしません）",
                                              "Files with the same name will be overwritten (read-only and system files will not be overwritten)"),
                                      ok: L("追加", "Add"), icon: "folder") else { continue }
                    }
                    // フォルダの中で1つでも失敗したら、そのフォルダの追加はまるごと取り消す
                    var skipped: [String] = []
                    try volume.transaction {
                        let dir: DirRef
                        if let existing {
                            dir = .cluster(existing.firstCluster)
                        } else {
                            dir = try volume.createDirectory(name: name, date: date, in: currentDir,
                                                             attributes: Self.storedAttributes(url) ?? 0)
                        }
                        try importFolder(url, into: dir, volume: volume, path: name, skipped: &skipped)
                    }
                    errors += skipped.map { L("「\($0)」は読み取り専用またはシステムのため、上書きしませんでした",
                                              "\"\($0)\" was not overwritten because it is read-only or a system file") }
                } else if values.isRegularFile == true {
                    if let existing {
                        guard !existing.isDirectory else {
                            errors.append(L("「\(existing.name)」という名前のフォルダが既にあるため、ファイルを追加できません",
                                          "Cannot add the file because a folder named \"\(existing.name)\" already exists"))
                            continue
                        }
                        if Self.isProtected(existing) {
                            guard confirm(L("「\(existing.name)」は\(Self.protectionText(existing))です。本当に上書きしますか？",
                                            "\"\(existing.name)\" is a \(Self.protectionText(existing)). Do you really want to overwrite it?"),
                                          info: Self.protectionWarning, ok: L("上書き", "Overwrite"), icon: "exclamationmark.triangle") else { continue }
                        } else {
                            guard confirm(L("「\(existing.name)」は既にあります。上書きしますか？",
                                            "\"\(existing.name)\" already exists. Overwrite it?"),
                                          ok: L("上書き", "Overwrite"), icon: "doc.on.doc") else { continue }
                        }
                    }
                    try volume.addFile(name: name, data: Data(contentsOf: url), date: date,
                                       to: currentDir, overwrite: existing != nil,
                                       attributes: Self.storedAttributes(url) ?? 0x20)
                } else {
                    errors.append(L("「\(name)」はファイルでもフォルダでもないため追加できません",
                                      "Cannot add \"\(name)\" because it is neither a file nor a folder"))
                    continue
                }
                changed = true
            } catch {
                errors.append(L("「\(name)」を追加できませんでした：\(error.localizedDescription)",
                                  "Could not add \"\(name)\": \(error.localizedDescription)"))
            }
        }
        if changed { save() }
        reload()
        if !errors.isEmpty { showMessage(errors.joined(separator: "\n")) }
    }

    /// Mac のフォルダの中身を、ディスクイメージのフォルダにまるごと追加する（隠しファイルは除く）
    /// 読み取り専用・システムの既存ファイルは上書きせず、skipped にパスを入れる
    private func importFolder(_ url: URL, into dir: DirRef, volume: FATVolume,
                              path: String, skipped: inout [String]) throws {
        let children = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: Array(Self.fileKeys), options: [.skipsHiddenFiles])
        for child in children {
            let name = child.lastPathComponent
            let values = try child.resourceValues(forKeys: Self.fileKeys)
            let date = values.contentModificationDate ?? Date()
            let existing = volume.entry(named: name, in: dir)
            if values.isDirectory == true {
                let sub: DirRef
                if let existing, existing.isDirectory {
                    sub = .cluster(existing.firstCluster)
                } else {
                    sub = try volume.createDirectory(name: name, date: date, in: dir,
                                                     attributes: Self.storedAttributes(child) ?? 0)
                }
                try importFolder(child, into: sub, volume: volume, path: path + "\\" + name, skipped: &skipped)
            } else if values.isRegularFile == true {
                if let existing, Self.isProtected(existing) {
                    skipped.append(path + "\\" + existing.name)
                    continue
                }
                try volume.addFile(name: name, data: Data(contentsOf: child), date: date, to: dir, overwrite: true,
                                   attributes: Self.storedAttributes(child) ?? 0x20)
            }
        }
    }

    // MARK: - 属性

    /// 消したり上書きしたりすると MS-DOS が起動できなくなるかもしれない項目
    private static func isProtected(_ e: DirEntry) -> Bool { e.isReadOnly || e.isSystem }

    private static func protectionText(_ e: DirEntry) -> String {
        Lang.isJapanese
            ? [e.isReadOnly ? "読み取り専用" : nil, e.isSystem ? "システムファイル" : nil]
                .compactMap { $0 }.joined(separator: "・")
            : [e.isReadOnly ? "read-only" : nil, e.isSystem ? "system" : nil]
                .compactMap { $0 }.joined(separator: " and ") + " file"
    }

    private static let protectionWarning = L("IO.SYS や MSDOS.SYS などのシステムファイルを変えると、MS-DOS が起動できなくなるかもしれません",
                                              "Changing system files such as IO.SYS or MSDOS.SYS may prevent MS-DOS from starting")

    /// 書き出したファイルに MS-DOS の属性を拡張属性として残しておき、追加するときに引き継ぐ
    private static let attrKey = "jp.hdiexplorer.dos-attributes"

    private static func storedAttributes(_ url: URL) -> UInt8? {
        var v: UInt8 = 0
        return getxattr(url.path, attrKey, &v, 1, 0, XATTR_NOFOLLOW) == 1 ? v & changeableAttributes : nil
    }

    private static func storeAttributes(_ attr: UInt8, at url: URL) {
        var v = attr & changeableAttributes
        setxattr(url.path, attrKey, &v, 1, 0, XATTR_NOFOLLOW)
    }

    /// 選んだ項目の属性を ATTRIB のように変える
    func editAttributes(_ ids: Set<DirEntry.ID>) {
        guard let volume else { return }
        let targets = entries.filter { ids.contains($0.id) }
        guard !targets.isEmpty else { return }
        let bits: [(UInt8, String)] = [
            (0x01, L("読み取り専用（R）", "Read-only (R)")), (0x02, L("隠しファイル（H）", "Hidden (H)")),
            (0x04, L("システム（S）", "System (S)")), (0x20, L("アーカイブ（A）", "Archive (A)")),
        ]
        let boxes = bits.map { bit, title in
            let box = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            let count = targets.filter { $0.attributes & bit != 0 }.count
            if count == 0 {
                box.state = .off
            } else if count == targets.count {
                box.state = .on
            } else {
                // 複数選んで値がばらばらのときは「そのまま」を表す中間の状態にする
                box.allowsMixedState = true
                box.state = .mixed
            }
            return box
        }
        let stack = NSStackView(views: boxes)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.setFrameSize(stack.fittingSize)

        let alert = NSAlert()
        alert.icon = Self.symbol("checklist")
        alert.messageText = targets.count == 1
            ? L("「\(targets[0].name)」の属性", "Attributes of \"\(targets[0].name)\"")
            : L("\(targets.count) 個の項目の属性", "Attributes of \(targets.count) items")
        alert.accessoryView = stack
        alert.addButton(withTitle: L("変更", "Change"))
        alert.addButton(withTitle: L("キャンセル", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        for e in targets {
            var attr = e.attributes
            for ((bit, _), box) in zip(bits, boxes) {
                if box.state == .on { attr |= bit } else if box.state == .off { attr &= ~bit }
            }
            volume.setAttributes(e, attr)
        }
        save()
        reload()
    }

    func newFolder() {
        guard let volume else { return }
        let alert = NSAlert()
        alert.icon = Self.symbol("folder.badge.plus")
        alert.messageText = L("新しいフォルダの名前", "Name of the new folder")
        alert.informativeText = L("8文字以内（拡張子を付けるなら3文字以内）", "Up to 8 characters (and up to 3 for an extension)")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = "NEWDIR"
        alert.accessoryView = field
        alert.addButton(withTitle: L("作成", "Create"))
        alert.addButton(withTitle: L("キャンセル", "Cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try volume.createDirectory(name: field.stringValue.trimmingCharacters(in: .whitespaces),
                                       date: Date(), in: currentDir)
            save()
        } catch {
            showError(error)
        }
        reload()
    }

    func rename(_ ids: Set<DirEntry.ID>) {
        guard let volume, ids.count == 1, let e = entries.first(where: { ids.contains($0.id) }) else { return }
        if Self.isProtected(e) {
            guard confirm(L("「\(e.name)」は\(Self.protectionText(e))です。本当に名前を変えますか？",
                            "\"\(e.name)\" is a \(Self.protectionText(e)). Do you really want to rename it?"),
                          info: Self.protectionWarning, ok: L("名前を変更", "Rename"), icon: "exclamationmark.triangle") else { return }
        }
        let alert = NSAlert()
        alert.icon = Self.symbol("pencil")
        alert.messageText = L("「\(e.name)」の新しい名前", "New name for \"\(e.name)\"")
        alert.informativeText = L("8文字以内（拡張子を付けるなら3文字以内）", "Up to 8 characters (and up to 3 for an extension)")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = e.name
        alert.accessoryView = field
        alert.addButton(withTitle: L("変更", "Rename"))
        alert.addButton(withTitle: L("キャンセル", "Cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try volume.rename(e, to: field.stringValue.trimmingCharacters(in: .whitespaces), in: currentDir)
            save()
        } catch {
            showError(error)
        }
        reload()
        selection = [e.id]
    }

    func export(_ ids: Set<DirEntry.ID>) {
        guard let volume else { return }
        let targets = entries.filter { ids.contains($0.id) }
        guard !targets.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.message = L("書き出し先のフォルダを選んでください", "Choose a folder to export to")
        panel.prompt = L("書き出す", "Export")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        var errors: [String] = []
        for e in targets {
            let dest = folder.appendingPathComponent(e.name)
            if FileManager.default.fileExists(atPath: dest.path) {
                errors.append(L("「\(e.name)」は書き出し先に既にあるため、書き出しませんでした",
                                "\"\(e.name)\" was not exported because it already exists in the destination"))
                continue
            }
            do {
                try exportEntry(e, to: dest, volume: volume)
            } catch {
                errors.append(L("「\(e.name)」を書き出せませんでした：\(error.localizedDescription)",
                                "Could not export \"\(e.name)\": \(error.localizedDescription)"))
            }
        }
        if !errors.isEmpty { showMessage(errors.joined(separator: "\n")) }
    }

    /// ドラッグで持ち出すときの一時フォルダ（起動時に片付ける）
    static let dragFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("HDIExplorer-drag", isDirectory: true)

    /// ドラッグし始めたら一時フォルダに書き出して、そのファイルを渡す
    func dragProvider(for e: DirEntry) -> NSItemProvider? {
        guard let volume else { return nil }
        do {
            let dir = Self.dragFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(e.name)
            try exportEntry(e, to: url, volume: volume)
            return NSItemProvider(contentsOf: url)
        } catch {
            showError(error)
            return nil
        }
    }

    /// ファイルはそのまま、フォルダは中身ごと書き出す
    private func exportEntry(_ e: DirEntry, to dest: URL, volume: FATVolume) throws {
        if e.isDirectory {
            try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
            for child in volume.list(.cluster(e.firstCluster)) {
                try exportEntry(child, to: dest.appendingPathComponent(child.name), volume: volume)
            }
        } else {
            try volume.readFile(e).write(to: dest)
        }
        Self.storeAttributes(e.attributes, at: dest)
        if let date = e.date {
            try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: dest.path)
        }
    }

    func delete(_ ids: Set<DirEntry.ID>) {
        guard let volume else { return }
        let targets = entries.filter { ids.contains($0.id) }
        guard !targets.isEmpty else { return }
        let names = targets.map { $0.isDirectory ? L("\($0.name)（フォルダの中身も含む）", "\($0.name) (including its contents)") : $0.name }
        let protected = targets.flatMap { protectedPaths($0, volume: volume, prefix: "") }
        if protected.isEmpty {
            let question = L("\(targets.count) 個の項目を削除しますか？",
                             targets.count == 1 ? "Delete 1 item?" : "Delete \(targets.count) items?")
            guard confirm(question, info: names.joined(separator: "\n"), ok: L("削除", "Delete"), icon: "trash") else { return }
        } else {
            let list = protected.prefix(10).joined(separator: "\n") + (protected.count > 10 ? L("\nほか \(protected.count - 10) 個", "\nand \(protected.count - 10) more") : "")
            guard confirm(L("読み取り専用またはシステムの項目が含まれています。本当に削除しますか？",
                            "The selection includes read-only or system items. Do you really want to delete them?"),
                          info: list + "\n\n" + Self.protectionWarning, ok: L("削除", "Delete"), icon: "exclamationmark.triangle") else { return }
        }
        do {
            for e in targets { try volume.delete(e) }
            save()
        } catch {
            showError(error)
        }
        reload()
    }

    /// フォルダの中まで見て、読み取り専用・システムの項目のパスを集める
    private func protectedPaths(_ e: DirEntry, volume: FATVolume, prefix: String) -> [String] {
        let path = prefix + e.name
        var result = Self.isProtected(e) ? [path] : []
        if e.isDirectory {
            for child in volume.list(.cluster(e.firstCluster)) {
                result += protectedPaths(child, volume: volume, prefix: path + "\\")
            }
        }
        return result
    }

    private func save() {
        do {
            try volume?.image.save()
        } catch {
            showError(error)
        }
    }

    // MARK: - ダイアログ

    /// SF Symbols の絵をダイアログ用の大きさで返す
    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 48, weight: .regular))
    }

    private func confirm(_ message: String, info: String = "", ok: String, icon: String) -> Bool {
        let alert = NSAlert()
        alert.icon = Self.symbol(icon)
        alert.messageText = message
        alert.informativeText = info
        alert.addButton(withTitle: ok)
        alert.addButton(withTitle: L("キャンセル", "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func showError(_ error: Error) { showMessage(error.localizedDescription) }

    private func showMessage(_ text: String) {
        let alert = NSAlert()
        alert.icon = Self.symbol("exclamationmark.triangle")
        alert.messageText = text
        alert.runModal()
    }
}
