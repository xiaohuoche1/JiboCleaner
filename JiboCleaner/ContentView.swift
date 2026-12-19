import SwiftUI

// MARK: - 主视图
struct ContentView: View {
    @StateObject private var vm = ScanViewModel()
    @State private var showDeleteConfirm = false
    @State private var goKind: ItemKind?
    @State private var goGroup: ItemGroup?
    @State private var kindActive = false
    @State private var groupActive = false

    var body: some View {
        NavigationView {
            ZStack {
                Theme.bg.ignoresSafeArea()

                if vm.scanning {
                    scanningView
                } else if vm.result == nil {
                    idleView
                } else {
                    resultView
                }

                // iOS 15 兼容的编程式导航
                hiddenLinks
            }
            .navigationBarTitle("季伯清道夫", displayMode: .inline)
            .navigationBarItems(trailing: trailingButton)
        }
        .navigationViewStyle(.stack)
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .alert("确认删除", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除 \(vm.selectedCount) 项", role: .destructive) {
                vm.deleteSelected()
            }
        } message: {
            Text("将永久删除 \(ByteFmt.string(vm.selectedSize)) 的文件。\n\nipa / deb 成品包除非手动勾选，否则不会动。")
        }
    }

    // MARK: 导航
    private var hiddenLinks: some View {
        Group {
            NavigationLink(isActive: $kindActive) {
                if let k = goKind {
                    ItemListView(kind: k,
                                 items: vm.result?.items(for: k) ?? [],
                                 vm: vm)
                }
            } label: { EmptyView() }
            .hidden()

            NavigationLink(isActive: $groupActive) {
                if let g = goGroup {
                    GroupView(group: g, vm: vm)
                }
            } label: { EmptyView() }
            .hidden()
        }
    }

    private func openKind(_ k: ItemKind) {
        goKind = k
        kindActive = true
    }

    private func openGroup(_ g: ItemGroup) {
        goGroup = g
        groupActive = true
    }

    @ViewBuilder
    private var trailingButton: some View {
        if vm.result != nil && !vm.scanning {
            Button {
                vm.rescan()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
        } else {
            EmptyView()
        }
    }

    // MARK: 空闲态
    private var idleView: some View {
        VStack(spacing: 24) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 72, weight: .thin))
                .foregroundStyle(Theme.accent)

            VStack(spacing: 8) {
                Text("扫一遍整个设备")
                    .font(.title2)
                    .fontWeight(.semibold)
                Text("找出 ipa、deb、App 缓存、系统缓存、日志、\n临时文件和重复副本")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button {
                vm.scan()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text("开始扫描")
                }
                .font(.headline)
                .frame(maxWidth: 240)
                .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)

            if let err = vm.errorText {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }
        }
        .padding()
    }

    // MARK: 扫描中
    private var scanningView: some View {
        VStack(spacing: 28) {
            ZStack {
                Circle()
                    .stroke(Theme.card, lineWidth: 8)
                    .frame(width: 140, height: 140)
                ProgressView()
                    .scaleEffect(1.6)
                Image(systemName: "sparkles")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.accent)
                    .offset(y: 48)
            }

            VStack(spacing: 10) {
                Text(vm.progress.phase)
                    .font(.headline)
                Text("已发现 \(vm.progress.scanned) 项 · \(ByteFmt.string(vm.progress.foundBytes))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
                Text(vm.progress.currentPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.horizontal, 40)
            }

            Button("停止") { vm.cancel() }
                .buttonStyle(.bordered)
        }
        .padding()
    }

    // MARK: 结果
    private var resultView: some View {
        ScrollView {
            VStack(spacing: 16) {
                summaryCard
                kindSection
                if let gs = vm.result?.groups, !gs.isEmpty {
                    versionSection(groups: gs)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 100)
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
    }

    // MARK: 概览卡
    private var summaryCard: some View {
        VStack(spacing: 6) {
            Text(ByteFmt.string(vm.result?.totalSize ?? 0))
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .foregroundStyle(
                    LinearGradient(colors: [Theme.accent, .cyan],
                                   startPoint: .leading, endPoint: .trailing))
            Text("可清理 \(vm.result?.items.count ?? 0) 项")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if vm.selectedCount > 0 {
                Text("已选 \(vm.selectedCount) 项 · \(ByteFmt.string(vm.selectedSize))")
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(Theme.card)
        .cornerRadius(18)
    }

    // MARK: 分类列表
    private var kindSection: some View {
        VStack(spacing: 0) {
            ForEach(ItemKind.allCases) { kind in
                let list = vm.result?.items(for: kind) ?? []
                if !list.isEmpty {
                    KindRow(kind: kind,
                            count: list.count,
                            size: vm.result?.size(for: kind) ?? 0,
                            selected: vm.kindFullySelected(kind),
                            toggle: { vm.toggleKind(kind) },
                            open: { openKind(kind) })
                    Divider().background(Theme.line)
                }
            }
        }
        .background(Theme.card)
        .cornerRadius(18)
    }

    // MARK: 多版本包
    private func versionSection(groups: [ItemGroup]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up.fill")
                Text("同包多版本")
            }
            .font(.subheadline)
            .fontWeight(.semibold)
            .foregroundStyle(Theme.accent)

            ForEach(groups) { g in
                Button {
                    openGroup(g)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(g.title)
                                .font(.subheadline)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text("\(g.items.count) 个版本 · \(g.kind.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ByteFmt.string(g.totalSize))
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(Theme.accent)
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().background(Theme.line)
            }
        }
        .padding(14)
        .background(Theme.card)
        .cornerRadius(18)
    }

    // MARK: 底部操作条
    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                vm.selectDefaults()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.rays")
                    Text("智能勾选")
                }
                .font(.subheadline)
                .fontWeight(.medium)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
            }
            .buttonStyle(.bordered)

            Button {
                showDeleteConfirm = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                    Text("清理")
                }
                .font(.subheadline)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(vm.selectedCount == 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            if let t = vm.toast {
                Text(t)
                    .font(.caption)
                    .fontWeight(.medium)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.accent.opacity(0.9))
                    .cornerRadius(20)
                    .foregroundStyle(.black)
                    .offset(y: -38)
            }
        }
    }
}

// MARK: - 分类行
struct KindRow: View {
    let kind: ItemKind
    let count: Int
    let size: Int64
    let selected: Bool
    let toggle: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
            }
            .buttonStyle(.plain)

            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: kind.icon)
                        .font(.system(size: 15))
                        .foregroundStyle(Color(hex: kind.tint))
                        .frame(width: 30, height: 30)
                        .background(Color(hex: kind.tint).opacity(0.15))
                        .cornerRadius(8)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.rawValue)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                        Text("\(count) 项")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(ByteFmt.string(size))
                        .font(.caption)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)

                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 14)
    }
}

// MARK: - 主题
enum Theme {
    static let bg     = Color(red: 0.04, green: 0.09, blue: 0.15)
    static let card   = Color(red: 0.08, green: 0.14, blue: 0.21)
    static let line   = Color.white.opacity(0.06)
    static let accent = Color(red: 0.10, green: 0.65, blue: 0.58)
}

// MARK: - 字节格式化
enum ByteFmt {
    static func string(_ b: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return f.string(fromByteCount: b)
    }
}

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Foundation.Scanner(string: h).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}