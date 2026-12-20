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

    private var task: Task<Void, Never>?
    private var engine: ScanEngine?
    private var backgroundToken: UIBackgroundTaskIdentifier = .invalid
    private var observers: [NSObjectProtocol] = []
    /// 每次扫描递增；旧扫描的回调据此丢弃，避免停止后又被旧结果覆盖
    private var generation = 0

    var selectedCount: Int { selectedPaths.count }
    var selectedSize: Int64 {
        guard let r = result else { return 0 }
        return r.items.filter { selectedPaths.contains($0.path) }.reduce(0) { $0 + $1.size }
    }
    var selectedItems: [ScanItem] {
        guard let r = result else { return [] }
        return r.items.filter { selectedPaths.contains($0.path) }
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

        let engine = ScanEngine(config: .default)
        self.engine = engine

        task = Task.detached(priority: .userInitiated) { [weak self] in
            let r = engine.run { p in
                Task { @MainActor [weak self] in
                    guard let self, self.scanning, self.generation == gen else { return }
                    self.progress = p
                    // 单调不回退，避免队列增长时进度条来回跳
                    let target = min(0.95, p.rawFraction)
                    if target > self.barFraction { self.barFraction = target }
                }
            }
            let wasCancelled = engine.isCancelledNow
            let wasPaused = engine.isPausedNow
            await MainActor.run { [weak self] in
                guard let self, self.generation == gen else { return }
                var out = r
                out.complete = !wasCancelled && !wasPaused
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
                .filter { $0.kind.defaultSelected && ScanEngine.isDeletable($0) }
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
    func deleteSelected() {
        let victims = selectedItems.filter { ScanEngine.isDeletable($0) }
        guard !victims.isEmpty else {
            toast = "没有可删除的项目"
            clearToastLater()
            return
        }
        let fm = FileManager.default
        var freed: Int64 = 0
        var failed: [String] = []
        for it in victims {
            // 删除前再校验一次，防止扫描后到删除前路径被替换成受保护区
            guard ScanEngine.isDeletable(it) else {
                failed.append(it.url.lastPathComponent)
                continue
            }
            do {
                try fm.removeItem(atPath: it.path)
                freed += it.size
            } catch {
                failed.append(it.url.lastPathComponent)
            }
        }
        lastFreed = freed
        toast = failed.isEmpty
            ? "已删除 \(victims.count) 项，释放 \(ByteFmt.string(freed))"
            : "已删 \(victims.count - failed.count) 项，\(failed.count) 项失败"
        clearToastLater()

        if let r = result {
            let gone = Set(victims.map { $0.path })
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
