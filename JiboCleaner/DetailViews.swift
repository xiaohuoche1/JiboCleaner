import SwiftUI

// MARK: - 某分类下的全部文件
struct ItemListView: View {
    let kind: ItemKind
    let items: [ScanItem]
    @ObservedObject var vm: ScanViewModel

    @State private var query = ""
    @State private var sortBySize = true

    private var filtered: [ScanItem] {
        var list = items
        if !query.isEmpty {
            let q = query.lowercased()
            list = list.filter {
                $0.path.lowercased().contains(q)
                    || $0.displayName.lowercased().contains(q)
            }
        }
        return list.sorted {
            sortBySize ? $0.size > $1.size : $0.mtime > $1.mtime
        }
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 0) {
                searchField
                List {
                    Section {
                        HStack {
                            Text("\(items.count) 项")
                            Spacer()
                            Text(ByteFmt.string(items.reduce(Int64(0)) { $0 + $1.size }))
                                .foregroundStyle(Theme.accent)
                        }
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .listRowBackground(Theme.card)

                        if !kind.note.isEmpty {
                            Text(kind.note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .listRowBackground(Theme.card)
                        }
                    }

                    Section {
                        ForEach(filtered) { item in
                            ItemRow(item: item,
                                    selected: vm.isSelected(item),
                                    toggle: { vm.toggle(item) },
                                    reveal: { vm.reveal(item) })
                                .listRowBackground(Theme.card)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationBarTitle(kind.rawValue, displayMode: .inline)
        .navigationBarItems(trailing: menuButton)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜路径或包名", text: $query)
                .textFieldStyle(PlainTextFieldStyle())
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.card)
        .cornerRadius(10)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var menuButton: some View {
        Menu {
            Button {
                sortBySize.toggle()
            } label: {
                HStack {
                    Image(systemName: sortBySize ? "clock" : "arrow.up.arrow.down")
                    Text(sortBySize ? "按时间排" : "按体积排")
                }
            }
            Button("全选") { vm.select(filtered) }
            Button("全不选") { vm.deselect(filtered) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
    }
}

// MARK: - 单行
struct ItemRow: View {
    let item: ScanItem
    let selected: Bool
    let toggle: () -> Void
    let reveal: () -> Void

    private var dateStr: String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        return f.string(from: item.mtime)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                }
                Text(item.path)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 3) {
                Text(ByteFmt.string(item.size))
                    .font(.caption)
                    .fontWeight(.semibold)
                Text(dateStr)
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }

            Button(action: reveal) {
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

// MARK: - 同包多版本
struct GroupView: View {
    let group: ItemGroup
    @ObservedObject var vm: ScanViewModel

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            List {
                Section {
                    if let n = group.newest {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 5) {
                                Image(systemName: "star.fill")
                                Text("最新版本")
                            }
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.yellow)
                            Text(n.subtitle)
                                .font(.subheadline)
                            Text(n.path)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .listRowBackground(Theme.card)
                    }
                }

                Section {
                    ForEach(group.olderItems) { item in
                        ItemRow(item: item,
                                selected: vm.isSelected(item),
                                toggle: { vm.toggle(item) },
                                reveal: { vm.reveal(item) })
                            .listRowBackground(Theme.card)
                    }
                } header: {
                    Text("旧版本 \(group.olderItems.count) 个")
                } footer: {
                    Text("只勾选确定要删的旧版本。点右上角「全选旧版」只影响下面这一组。")
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationBarTitle(group.title, displayMode: .inline)
        .navigationBarItems(trailing: Button("全选旧版") {
            vm.select(group.olderItems)
        }.font(.caption))
    }
}