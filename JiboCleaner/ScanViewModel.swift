import SwiftUI
import Foundation
import UIKit

// MARK: - 扫描视图模型（全盘 · 前台/后台 · 暂停/继续）

@MainActor
final class ScanViewModel: ObservableObject {
    @Published var scanning = false
    @Published var paused = false
    @Published var progress = ScanProgress()
    @Published var result: ScanResult?
    @Published var errorText: String?
    @Published var lastFreed: Int64 = 0
    @Published var toast: String?
    @Published private(set) var selectedPaths: Set<String> = []
    /// 进度环用的单调百分比（0…0.95），扫描完成时置 1
    @Published private(set) var barFraction: Double = 0
    /// 当前是否持有后台执行权（切到后台后 iOS 给的那段）
    @Published private(set) var hasBackgroundTime = false
    /// 扫描档位（极速 / 全盘）
    @Published var mode: ScanMode = .full
    /// 回收站镜像
    @Published private(set) var trashEntries: [TrashEntry] = []
    @Published private(set) var trashBytes: Int64 = 0
    /// 最近一次「移入回收站」的批次，用于撤销
    @Published private(set) var lastBatch: [TrashEntry] = []
    /// 剩余时间文案
    @Published private(set) var etaText: String = ""

    private var task: Task<Void, Never>?
    private var engine: ScanEngine?
    private var backgroundToken: UIBackgroundTaskIdentifier = .invalid
    private var observers: [NSObjectProtocol] = []
    /// 每次扫描递增；旧扫描的回调据此丢弃，避免停止后又被旧结果覆盖
    private var generation = 0
    private var startedAt: Date?

    var selectedCount: Int { selectedPaths.count }
    var selectedSize: Int64 {
        guard let r = result else { return 0 }
        return r.items.filter { selectedPaths.contains($0.path) }.reduce(0) { $0 + $1.size }
    }
    var selectedItems: [ScanItem] {
        guard let r = result else { return [] }
        return r.items.filter { selectedPaths.contains($0.path) }
    }

    init() {
        TrashStore.shared.purgeOld(days: 7)
        trashEntries = TrashStore.shared.entries
        trashBytes = TrashStore.shared.totalBytes
    }

    // MARK: 生命周期绑定
    func bindLifecycle() {
        guard observers.isEmpty else { return }
        let c = NotificationCenter.default
        observers.append(
            c.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleForeground() }
            }
        )
        observers.append(
            c.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handleBackground() }
            }
        )
    }

    private func handleBackground() {
        guard scanning, let engine else { return }
        requestBackgroundTime(engine: engine)
        progress.phase = "后台扫描中"
    }

    private func handleForeground() {
        endBackgroundTime()
        guard scanning, let engine else { return }
        if engine.isCancelledNow { return }
        engine.resume()
        paused = false
        progress.isPaused = false
    }

    /// 申请后台执行时间：让扫描在 App 被切走后仍能跑完这段时间。
    private func requestBackgroundTime(engine: ScanEngine) {
        guard backgroundToken == .invalid else { return }
        hasBackgroundTime = true
        backgroundToken = UIApplication.shared.beginBackgroundTask(withName: "JiboCleanerScan") { [weak self] in
            Task { @MainActor in
                engine.pause()
                self?.paused = true
                self?.progress.isPaused = true
                self?.progress.phase = "已暂停（回到前台继续）"
                self?.hasBackgroundTime = false
                self?.endBackgroundTime()
            }
        }
    }

    private func endBackgroundTime() {
        guard backgroundToken != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundToken)
        backgroundToken = .invalid
        hasBackgroundTime = false
    }

    // MARK: 扫描控制
    func scan() {
        scan(mode: mode)
    }

    func scan(mode selected: ScanMode) {
        guard !scanning else { return }
        generation += 1
        let gen = generation
        scanning = true
        paused = false
        errorText = nil
        result = nil
        selectedPaths = []
        progress = ScanProgress()
        barFraction = 0

        mode = selected
        startedAt = Date()
        etaText = ""
        lastBatch = []
        let engine = ScanEngine(config: selected.config)
        self.engine = engine

        task = Task.detached(priority: .userInitiated) { [weak self] in
            let r = engine.run { p in
                Task { @MainActor [weak self] in
                    guard let self, self.scanning, self.generation == gen else { return }
                    self.progress = p
                    self.updateETA(p)
                    // 单调不回退，避免队列增长时进度条来回跳
                    let target = min(0.97, p.fraction)
                    if target > self.barFraction { self.barFraction = target }
                }
            }
            let wasCancelled = engine.isCancelledNow
            let wasPaused = engine.isPausedNow
            await MainActor.run { [weak self] in
                guard let self, self.generation == gen else { return }
                var out = r
                out.complete = !wasCancelled && !wasPaused
                out.modeTitle = selected.title
                out.elapsed = Date().timeIntervalSince(self.startedAt ?? Date())
                self.refreshTrash()
                self.result = out
                self.scanning = false
                self.paused = false
                self.engine = nil
                self.task = nil
                self.endBackgroundTime()
                self.barFraction = 1
                if wasCancelled {
                    self.toast = "扫描已停止，结果不完整"
                } else if wasPaused {
                    self.toast = "扫描已暂停，继续可接着扫"
                } else {
                    self.toast = "扫描完成 · \(out.items.count) 项"
                }
                self.selectDefaults()
            }
        }
    }

    /// 停止：只让引擎尽快收尾，已扫到的结果照常落地（complete=false → 界面标「结果不完整」）。
    /// 不要在这里 ++generation，否则 run() 的收尾回调被丢弃，停下来等于白扫。
    func cancel() {
        guard scanning else { return }
        engine?.cancel()
        endBackgroundTime()
        paused = false
        progress.isPaused = false
        progress.phase = "正在停止"
    }

    /// 重扫：旧扫描直接作废，不落结果
    /// 回到首页：清掉本次结果与勾选，保留回收站
    func reset() {
        if scanning {
            generation += 1
            engine?.cancel()
            endBackgroundTime()
            task?.cancel()
            task = nil
            engine = nil
        }
        scanning = false
        paused = false
        result = nil
        selectedPaths = []
        lastBatch = []
        progress = ScanProgress()
        barFraction = 0
        etaText = ""
        errorText = nil
    }

    func rescan() {
        if scanning {
            generation += 1
            engine?.cancel()
            endBackgroundTime()
            task?.cancel()
            task = nil
            engine = nil
            scanning = false
            paused = false
        }
        scan()
    }

    func pause() {
        guard scanning, let engine else { return }
        engine.pause()
        paused = true
        progress.isPaused = true
        progress.phase = "已暂停"
    }

    func resume() {
        guard scanning, let engine else { return }
        engine.resume()
        paused = false
        progress.isPaused = false
        progress.phase = "全盘扫描"
    }

    func togglePause() {
        if paused { resume() } else { pause() }
    }

    // MARK: 勾选
    func selectDefaults() {
        guard let r = result else { return }
        selectedPaths = Set(
            r.items
                // 0 字节的空文件勾了也腾不出空间，只会让「已选 N 项 · 0 B」看起来像 bug
                .filter { $0.kind.defaultSelected && $0.size > 0 && ScanEngine.isDeletable($0) }
                .map { $0.path }
        )
    }

    func isSelected(_ item: ScanItem) -> Bool { selectedPaths.contains(item.path) }

    func toggle(_ item: ScanItem) {
        guard ScanEngine.isDeletable(item) else {
            toast = "该路径受保护，不进清理列表"
            clearToastLater()
            return
        }
        if selectedPaths.contains(item.path) {
            selectedPaths.remove(item.path)
        } else {
            selectedPaths.insert(item.path)
        }
    }

    func kindFullySelected(_ kind: ItemKind) -> Bool {
        guard let r = result else { return false }
        let items = r.items(for: kind).filter { ScanEngine.isDeletable($0) }
        guard !items.isEmpty else { return false }
        return items.allSatisfy { selectedPaths.contains($0.path) }
    }

    func toggleKind(_ kind: ItemKind) {
        guard let r = result else { return }
        let items = r.items(for: kind)
        if kindFullySelected(kind) {
            items.forEach { selectedPaths.remove($0.path) }
        } else {
            items.filter { ScanEngine.isDeletable($0) }.forEach { selectedPaths.insert($0.path) }
        }
    }

    func select(_ items: [ScanItem]) {
        items.filter { ScanEngine.isDeletable($0) }.forEach { selectedPaths.insert($0.path) }
    }

    func deselect(_ items: [ScanItem]) { items.forEach { selectedPaths.remove($0.path) } }

    // MARK: 删除
    private func updateETA(_ p: ScanProgress) {
        guard let t0 = startedAt, p.fraction > 0.03, p.fraction < 0.995 else {
            etaText = ""
            return
        }
        let elapsed = Date().timeIntervalSince(t0)
        let remain = elapsed * (1 - p.fraction) / p.fraction
        guard remain.isFinite, remain > 3 else {
            etaText = ""
            return
        }
        etaText = remain < 60
            ? "约剩 \(Int(remain.rounded())) 秒"
            : "约剩 \(Int((remain / 60).rounded())) 分钟"
    }

    func refreshTrash() {
        TrashStore.shared.reload()
        trashEntries = TrashStore.shared.entries
        trashBytes = TrashStore.shared.totalBytes
    }

    func undoLastDelete() {
        guard !lastBatch.isEmpty else { return }
        var ok = 0
        for e in lastBatch where TrashStore.shared.restore(e) { ok += 1 }
        lastBatch = []
        refreshTrash()
        toast = "已恢复 \(ok) 项，重扫一次即可重新看到"
        clearToastLater()
    }

    func emptyTrash() {
        let freed = TrashStore.shared.empty()
        lastBatch = []
        refreshTrash()
        toast = "回收站已清空，释放 \(ByteFmt.string(freed))"
        clearToastLater()
    }

    func restore(_ entry: TrashEntry) {
        let ok = TrashStore.shared.restore(entry)
        refreshTrash()
        toast = ok ? "已恢复 \(entry.name)" : "恢复失败：\(entry.name)"
        clearToastLater()
    }

    func deleteSelected() {
        let victims = selectedItems.filter { ScanEngine.isDeletable($0) }
        guard !victims.isEmpty else {
            toast = "没有可删除的项目"
            clearToastLater()
            return
        }
        // 删除前再过滤一遍受保护项，然后整体移入回收站（同卷 move，秒级完成，可撤销）
        let safe = victims.filter { ScanEngine.isDeletable($0) }
        let res = TrashStore.shared.move(safe)
        let freed = res.bytes
        let failed = res.failed
        lastBatch = res.moved
        refreshTrash()

        lastFreed = freed
        toast = failed.isEmpty
            ? "已移入回收站 \(res.moved.count) 项 · \(ByteFmt.string(freed))，可撤销"
            : "已移入 \(res.moved.count) 项，\(failed.count) 项失败"
        clearToastLater()

        if let r = result {
            let gone = Set(res.moved.map { $0.original })
            let still = r.items.filter { !gone.contains($0.path) }
            var nr = ScanResult()
            nr.items = still
            nr.byKind = Dictionary(grouping: still, by: { $0.kind })
            nr.totalSize = still.reduce(0) { $0 + $1.size }
            nr.complete = r.complete
            nr.groups = r.groups.compactMap { g in
                let remain = g.items.filter { !gone.contains($0.path) }
                guard remain.count > 1 else { return nil }
                var ng = g
                ng.items = remain
                return ng
            }
            result = nr
        }
        selectedPaths = []
    }

    func reveal(_ item: ScanItem) {
        UIPasteboard.general.string = item.path
        toast = "路径已复制"
        clearToastLater()
    }

    func clearToastLater(_ seconds: Double = 3) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if toast != nil { toast = nil }
        }
    }
}
