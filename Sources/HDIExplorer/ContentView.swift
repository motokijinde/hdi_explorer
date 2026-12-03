import AppKit
import HDIKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: ExplorerModel

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.pathText).font(.system(.body, design: .monospaced))
                if let label = model.volume?.volumeLabel {
                    Label(label, systemImage: "tag").foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.freeText).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider()
            fileTable
        }
        .frame(minWidth: 640, minHeight: 400)
        .toolbar { toolbar }
        .dropDestination(for: URL.self) { urls, _ in
            model.handleDrop(urls)
            return true
        }
    }

    private var fileTable: some View {
        Table(of: DirEntry.self, selection: $model.selection) {
            TableColumn("名前") { e in
                Label(e.name, systemImage: e.isDirectory ? "folder" : "doc")
                    // 隠し・システムは薄く表示
                    .foregroundStyle(e.isHidden || e.isSystem ? .secondary : .primary)
            }
            TableColumn("属性") { e in
                Text(e.attrText).font(.system(.body, design: .monospaced))
            }
            .width(50)
            TableColumn("サイズ") { e in
                Text(e.isDirectory ? "" : e.size.formatted())
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(100)
            TableColumn("更新日時") { e in
                Text(e.date.map { Self.dateFormatter.string(from: $0) } ?? "")
            }
            .width(140)
        } rows: {
            ForEach(model.entries) { e in
                // ドラッグで持ち出す（Finder にドロップすると書き出し、別のディスクの窓にドロップすると追加）
                TableRow(e).itemProvider { model.dragProvider(for: e) }
            }
        }
        .contextMenu(forSelectionType: DirEntry.ID.self) { ids in
            if ids.isEmpty {
                // 何もないところを右クリックしたとき
                Button("新規フォルダ…") { model.newFolder() }
                Button("追加…") { model.addPanel() }
            } else {
                Button("書き出す…") { model.export(ids) }
                Button("属性…") { model.editAttributes(ids) }
                Button("削除…") { model.delete(ids) }
            }
        } primaryAction: { ids in
            if ids.count == 1, let id = ids.first { model.enter(id) }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button { NSDocumentController.shared.openDocument(nil) } label: { Label("開く", systemImage: "folder") }
            Button { model.goUp() } label: { Label("上へ", systemImage: "arrow.up") }
                .disabled(model.path.isEmpty)
            if model.partitions.count > 1, let current = model.volume?.partition {
                Picker("区画", selection: Binding(get: { current }, set: { model.selectPartition($0) })) {
                    ForEach(model.partitions) { Text($0.name).tag($0) }
                }
            }
            Button { model.newFolder() } label: { Label("新規フォルダ", systemImage: "folder.badge.plus") }
            Button { model.addPanel() } label: { Label("追加", systemImage: "plus") }
            Button { model.export(model.selection) } label: { Label("書き出す", systemImage: "square.and.arrow.up") }
                .disabled(model.selection.isEmpty)
            Button { model.delete(model.selection) } label: { Label("削除", systemImage: "trash") }
                .disabled(model.selection.isEmpty)
        }
    }
}
