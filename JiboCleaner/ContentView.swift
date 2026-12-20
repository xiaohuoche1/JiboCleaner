import SwiftUI
import UIKit

// MARK: - 主题（深空青绿）
enum Theme {
    static let bg      = Color(red: 0.016, green: 0.043, blue: 0.078)
    static let bgTop   = Color(red: 0.031, green: 0.098, blue: 0.129)
    static let card    = Color(red: 0.055, green: 0.102, blue: 0.157)
    static let cardUp  = Color(red: 0.086, green: 0.149, blue: 0.216)
    static let line    = Color.white.opacity(0.07)
    static let accent  = Color(red: 0.122, green: 0.741, blue: 0.651)
    static let accent2 = Color(red: 0.220, green: 0.741, blue: 0.973)
    static let sub     = Color.white.opacity(0.55)
    static let danger  = Color(red: 0.937, green: 0.325, blue: 0.314)
    static let gold    = Color(red: 1.0, green: 0.816, blue: 0.400)
    static let track   = Color.white.opacity(0.08)

    static var ringGradient: AngularGradient {
        AngularGradient(colors: [accent, accent2, accent],
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270))
    }
    static var textGradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .leading, endPoint: .trailing)
    }
    static var hGradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .leading, endPoint: .trailing)
    }
    static var background: LinearGradient {
        LinearGradient(colors: [bgTop, bg], startPoint: .top, endPoint: .bottom)
    }
}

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
                Theme.background.ignoresSafeArea()

                Group {
                    if vm.scanning {
                        scanningView
                    } else if vm.result == nil {
                        idleView
                    } else {
                        resultView
                    }
                }

                hiddenLinks
            }
            .navigationBarTitle("季伯清道夫", displayMode: .inline)
            .navigationBarItems(trailing: trailingButton)
        }
        .navigationViewStyle(.stack)
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .onAppear { vm.bindLifecycle() }
        .alert("确认删除", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除 \(vm.selectedCount) 项", role: .destructive) { vm.deleteSelected() }
        } message: {
            Text("将永久删除 \(ByteFmt.string(vm.selectedSize)) 的文件。\n\n系统区、越狱核心、dpkg 数据库一律受保护，不参与删除。")
        }
    }

    // MARK: 导航
    private var hiddenLinks: some View {
        Group {
            NavigationLink(isActive: $kindActive) {
                if let k = goKind {
                    ItemListView(kind: k, vm: vm)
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

    private func openKind(_ k: ItemKind) { goKind = k; kindActive = true }
    private func openGroup(_ g: ItemGroup) { goGroup = g; groupActive = true }

    @ViewBuilder
    private var trailingButton: some View {
        if vm.result != nil && !vm.scanning {
            Button { vm.rescan() } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(Theme.accent)
            }
        } else {
            EmptyView()
        }
    }

    // MARK: 空闲态
    private var idleView: some View {
        VStack(spacing: 26) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.12))
                    .frame(width: 132, height: 132)
                Circle()
                    .stroke(Theme.accent.opacity(0.35), lineWidth: 1)
                    .frame(width: 132, height: 132)
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 54, weight: .thin))
                    .foregroundStyle(Theme.textGradient)
            }

            VStack(spacing: 10) {
                Text("全盘扫一遍")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                Text("ipa、deb、孤儿容器、残留插件、dpkg 缓存、\nApp 缓存、日志、重复文件。切后台继续，超时自动暂停。")
                    .font(.subheadline)
                    .foregroundStyle(Theme.sub)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            HStack(spacing: 8) {
                chip("全盘权限", "lock.open.fill")
                chip("可暂停续扫", "pause.circle.fill")
                chip("多版本识别", "square.stack.3d.up.fill")
            }

            Button { vm.scan() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                    Text("开始扫描")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(Color(red: 0.01, green: 0.06, blue: 0.08))
                .frame(maxWidth: 260)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Theme.hGradient)
                )
            }
            .padding(.top, 4)

            if let err = vm.errorText {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(Theme.danger)
                    .padding(.horizontal)
            }

            Spacer()
            Spacer()
        }
        .padding()
    }

    private func chip(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10))
            Text(text).font(.system(size: 11))
        }
        .foregroundStyle(Theme.sub)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
    }

    // MARK: 扫描中 / 暂停中
    private var scanningView: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 8)

            ZStack {
                Circle()
                    .stroke(Theme.track, lineWidth: 14)
                Circle()
                    .trim(from: 0, to: max(0.006, vm.barFraction))
                    .stroke(Theme.ringGradient,
                            style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.35), value: vm.barFraction)
                Circle()
                    .fill(Theme.card.opacity(0.55))
                    .padding(20)
                VStack(spacing: 4) {
                    Text("\(Int((vm.barFraction * 100).rounded()))%")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textGradient)
                    Text("已遍历 \(vm.progress.visitedDirs) 目录")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                    if vm.paused {
                        Text("已暂停")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.gold)
                            .padding(.top, 2)
                    }
                }
            }
            .frame(width: 216, height: 216)

            VStack(spacing: 8) {
                Text(vm.progress.phase)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text("已发现 \(vm.progress.scanned) 项 · \(ByteFmt.string(vm.progress.foundBytes))")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent)
                Text("待扫 \(vm.progress.queued) 目录")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                Text(vm.progress.currentPath)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.sub.opacity(0.8))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }

            livePills

            if vm.hasBackgroundTime {
                Text("后台执行权已持有：离开 App 仍会继续，系统收权时自动暂停")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.gold)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }

            Spacer(minLength: 6)

            HStack(spacing: 12) {
                Button { vm.togglePause() } label: {
                    Text(vm.paused ? "继续" : "暂停")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Theme.accent.opacity(0.55), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button { vm.cancel() } label: {
                    Text("停止")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.danger.opacity(0.85))
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
    }

    private var topKinds: [ItemKind] {
        vm.progress.counts.sorted { $0.value > $1.value }.prefix(4).map { $0.key }
    }

    @ViewBuilder
    private var livePills: some View {
        if !topKinds.isEmpty {
            HStack(spacing: 7) {
                ForEach(topKinds, id: \.self) { k in
                    HStack(spacing: 4) {
                        Text(k.shortName)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.sub)
                        Text("\(vm.progress.counts[k] ?? 0)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(hex: k.tint))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.card))
                    .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                }
            }
        }
    }

    // MARK: 结果
    private var resultView: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let r = vm.result, !r.complete {
                    incompleteBanner
                }
                summaryCard
                kindSection
                if let gs = vm.result?.groups, !gs.isEmpty {
                    versionSection(groups: gs)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 110)
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
    }

    private var incompleteBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14))
                .foregroundStyle(Theme.gold)
            VStack(alignment: .leading, spacing: 3) {
                Text("本次结果不完整")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text("扫描被停止或后台超时中断，部分目录没走完。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Spacer()
            Button("重扫") { vm.rescan() }
                .font(.system(size: 12))
                .foregroundStyle(Theme.accent)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
    }

    // MARK: 概览卡
    private var summaryCard: some View {
        VStack(spacing: 8) {
            Text(ByteFmt.string(vm.result?.totalSize ?? 0))
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textGradient)
            Text("可清理 \(vm.result?.items.count ?? 0) 项")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)

            if vm.selectedCount > 0 {
                VStack(spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.track)
                            Capsule()
                                .fill(Theme.hGradient)
                                .frame(width: max(4, geo.size.width * selectedRatio))
                        }
                    }
                    .frame(height: 6)
                    .padding(.horizontal, 22)

                    Text("已选 \(vm.selectedCount) 项 · \(ByteFmt.string(vm.selectedSize))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
    }

    private var selectedRatio: Double {
        let total = Double(vm.result?.totalSize ?? 0)
        guard total > 0 else { return 0 }
        return min(1, Double(vm.selectedSize) / total)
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
                    if kind != ItemKind.allCases.last {
                        Divider().background(Theme.line).padding(.leading, 62)
                    }
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
    }

    // MARK: 多版本包
    private func versionSection(groups: [ItemGroup]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 12))
                Text("同包多版本")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 4)

            ForEach(groups) { g in
                Button { openGroup(g) } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(g.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(g.items.count) 个版本 · 最新 v\(g.newest?.versionString ?? "?")")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.sub)
                        }
                        Spacer()
                        Text(ByteFmt.string(g.totalSize))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.accent)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.sub.opacity(0.6))
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if g.id != groups.last?.id {
                    Divider().background(Theme.line).padding(.leading, 14)
                }
            }
            .padding(.bottom, 6)
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
    }

    // MARK: 底部操作条
    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button { vm.selectDefaults() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.rays")
                        .font(.system(size: 13))
                    Text("智能勾选")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.accent.opacity(0.5), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Button { showDeleteConfirm = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                        .font(.system(size: 13))
                    Text("清理")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(vm.selectedCount == 0 ? Theme.card : Theme.danger)
                )
            }
            .buttonStyle(.plain)
            .disabled(vm.selectedCount == 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            if let t = vm.toast {
                Text(t)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(red: 0.01, green: 0.06, blue: 0.08))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Theme.accent))
                    .offset(y: -42)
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
                    .font(.system(size: 20))
                    .foregroundStyle(selected ? Theme.accent : Theme.sub.opacity(0.6))
            }
            .buttonStyle(.plain)

            Button(action: open) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(hex: kind.tint).opacity(0.16))
                            .frame(width: 34, height: 34)
                        Image(systemName: kind.icon)
                            .font(.system(size: 15))
                            .foregroundStyle(Color(hex: kind.tint))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.rawValue)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                        Text("\(count) 项")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.sub)
                    }

                    Spacer()

                    Text(ByteFmt.string(size))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.sub.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
    }
}

// MARK: - 分类简称（扫描页胶囊）
extension ItemKind {
    var shortName: String {
        switch self {
        case .ipa: return "IPA"
        case .deb: return "DEB"
        case .orphan: return "孤儿容器"
        case .zombie: return "残留插件"
        case .apt: return "dpkg"
        case .appCache: return "App 缓存"
        case .sysCache: return "系统缓存"
        case .log: return "日志"
        case .temp: return "临时"
        case .junk: return "垃圾"
        case .dup: return "重复"
        case .empty: return "空文件"
        }
    }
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
        if h.count == 3 {
            var doubled = ""
            for c in h { doubled.append(c); doubled.append(c) }
            h = doubled
        }
        var v: UInt64 = 0
        Foundation.Scanner(string: h).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
