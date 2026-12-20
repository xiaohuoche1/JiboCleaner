import Foundation

// MARK: - 分类

enum ItemKind: String, CaseIterable, Identifiable, Hashable {
    case ipa      = "IPA / TIPA 安装包"
    case deb      = "DEB 插件包"
    case orphan   = "孤儿容器"
    case zombie   = "残留插件配置"
    case apt      = "dpkg 缓存"
    case appCache = "App 缓存"
    case sysCache = "系统缓存"
    case log      = "日志 / 崩溃"
    case temp     = "临时文件"
    case junk     = "垃圾文件"
    case dup      = "重复文件"
    case empty    = "空文件"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .ipa: return "shippingbox.fill"
        case .deb: return "puzzlepiece.extension.fill"
        case .orphan: return "person.crop.circle.badge.questionmark"
        case .zombie: return "bandage.fill"
        case .apt: return "tray.full.fill"
        case .appCache: return "internaldrive.fill"
        case .sysCache: return "gearshape.2.fill"
        case .log: return "doc.text.fill"
        case .temp: return "clock.arrow.circlepath"
        case .junk: return "trash.fill"
        case .dup: return "doc.on.doc.fill"
        case .empty: return "square.dashed"
        }
    }

    var tint: String {
        switch self {
        case .ipa: return "3B82F6"
        case .deb: return "A855F7"
        case .orphan: return "F97316"
        case .zombie: return "EAB308"
        case .apt: return "06B6D4"
        case .appCache: return "F59E0B"
        case .sysCache: return "0EA5E9"
        case .log: return "EF4444"
        case .temp: return "14B8A6"
        case .junk: return "6B7280"
        case .dup: return "EC4899"
        case .empty: return "9CA3AF"
        }
    }

    /// 只有能重建、且删了不影响排障的类别默认勾选。ipa / deb / 缓存 / 重复文件默认不勾。
    var defaultSelected: Bool {
        switch self {
        case .temp, .junk, .empty, .orphan, .zombie, .apt: return true
        case .ipa, .deb, .appCache, .sysCache, .log, .dup: return false
        }
    }

    var note: String {
        switch self {
        case .ipa: return "IPA/TIPA App 安装包，删了要重新找。只列不选。"
        case .deb: return "已装/备用的插件包，删了要从源重下。只列不选。"
        case .orphan: return "App 已卸载，数据容器还留着，整只删掉即可回收空间。"
        case .zombie: return "插件 dylib 已不存在，只剩过滤器 plist 留在 DynamicLibraries 里。"
        case .apt: return "apt 下载的 deb 缓存与软件源索引，源里随时能重下。"
        case .appCache: return "App 的 Library/Caches，删了 App 会自己重建。"
        case .sysCache: return "系统与用户缓存目录，重启后重建。"
        case .log: return "日志、崩溃报告 .ips/.crash，删了无法回溯。默认不勾。"
        case .temp: return "tmp/ 下的临时文件，进程退出即失效。"
        case .junk: return ".DS_Store、.pyc、.o、.orig 等编译与编辑器残留。"
        case .dup: return "内容完全相同的多份副本，同组只保留最新一份。"
        case .empty: return "0 字节文件。"
        }
    }
}

struct ScanItem: Identifiable, Hashable {
    let id = UUID()
    let path: String
    let size: Int64
    let kind: ItemKind
    let mtime: Date
    var groupKey: String = ""
    var displayName: String = ""
    var subtitle: String = ""
    /// 解析出的版本号（仅 ipa / deb），用于「同包多版本」按版本判新旧
    var versionString: String = ""
    var url: URL { URL(fileURLWithPath: path) }
    static func == (a: ScanItem, b: ScanItem) -> Bool { a.path == b.path && a.size == b.size }
    func hash(into h: inout Hasher) { h.combine(path); h.combine(size) }
}

struct ItemGroup: Identifiable, Hashable {
    let id = UUID()
    let kind: ItemKind
    let key: String
    var title: String
    var items: [ScanItem]
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    /// 按版本号判最新，同版本再比 mtime。只按 mtime 会把重下过的旧版误当最新。
    var newest: ScanItem? {
        guard let first = items.first else { return nil }
        return items.dropFirst().reduce(first) { best, cur in
            VersionCompare.newer(cur, than: best) ? cur : best
        }
    }

    var olderItems: [ScanItem] {
        guard let n = newest else { return [] }
        return items.filter { $0.path != n.path }
            .sorted { VersionCompare.newer($0, than: $1) }
    }
}

// MARK: - 版本比较（dpkg 风格，兼容 1.2.3 这种 CFBundle 版本）

enum VersionCompare {
    static func newer(_ a: ScanItem, than b: ScanItem) -> Bool {
        let c = compare(a.versionString, b.versionString)
        if c != 0 { return c > 0 }
        return a.mtime > b.mtime
    }

    static func compare(_ x: String, _ y: String) -> Int {
        let xe = splitEpoch(x)
        let ye = splitEpoch(y)
        if xe.0 != ye.0 { return xe.0 < ye.0 ? -1 : 1 }
        let a = chunks(xe.1)
        let b = chunks(ye.1)
        let n = max(a.count, b.count)
        var i = 0
        while i < n {
            let l = i < a.count ? a[i] : ""
            let r = i < b.count ? b[i] : ""
            if l != r {
                let c = cmpChunk(l, r)
                if c != 0 { return c }
            }
            i += 1
        }
        return 0
    }

    private static func splitEpoch(_ s: String) -> (Int, String) {
        if let i = s.firstIndex(of: ":"), let e = Int(s[s.startIndex..<i]) {
            return (e, String(s[s.index(after: i)...]))
        }
        return (0, s)
    }

    /// 切成「数字块 / 文本块」，分隔符 -._+ 丢弃，~ 单独成块（预发布，最小）
    private static func chunks(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        var curDigit = false
        for ch in s {
            if ch == "~" {
                if !cur.isEmpty { out.append(cur); cur = "" }
                out.append("~")
                continue
            }
            if ch == "-" || ch == "." || ch == "_" || ch == "+" {
                if !cur.isEmpty { out.append(cur); cur = "" }
                continue
            }
            let isDigit = ch.isNumber
            if !cur.isEmpty && isDigit != curDigit {
                out.append(cur)
                cur = ""
            }
            cur.append(ch)
            curDigit = isDigit
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private static func cmpChunk(_ a: String, _ b: String) -> Int {
        if a == "~" || b == "~" {
            if a == b { return 0 }
            return a == "~" ? -1 : 1
        }
        let ad = a.first?.isNumber ?? false
        let bd = b.first?.isNumber ?? false
        if ad && bd {
            let ai = String(a.drop { $0 == "0" })
            let bi = String(b.drop { $0 == "0" })
            if ai.count != bi.count { return ai.count < bi.count ? -1 : 1 }
            if ai == bi { return 0 }
            return ai < bi ? -1 : 1
        }
        if ad != bd { return ad ? 1 : -1 }
        if a == b { return 0 }
        return a < b ? -1 : 1
    }
}

struct ScanConfig {
    var roots: [String]
    var kinds: Set<ItemKind>
    var minSize: Int64 = 0
    var maxDepth: Int = 24
    var detectDuplicates: Bool = true

    static var `default`: ScanConfig {
        ScanConfig(roots: ["/"], kinds: Set(ItemKind.allCases), maxDepth: 24)
    }
}

struct ScanResult {
    var groups: [ItemGroup] = []
    var items: [ScanItem] = []
    var byKind: [ItemKind: [ScanItem]] = [:]
    var totalSize: Int64 = 0
    /// 本次扫描是否完整走完（false = 被停止或后台超时中断，结果不完整）
    var complete: Bool = true
    func items(for kind: ItemKind) -> [ScanItem] { byKind[kind] ?? [] }
    func size(for kind: ItemKind) -> Int64 { items(for: kind).reduce(0) { $0 + $1.size } }
}

struct ScanProgress {
    var phase: String = ""
    var scanned: Int = 0
    var currentPath: String = ""
    var foundBytes: Int64 = 0
    var visitedDirs: Int = 0
    var queued: Int = 0
    var isPaused: Bool = false
    /// 各分类实时数量，扫描页胶囊用
    var counts: [ItemKind: Int] = [:]
    /// 引擎给出的整体进度（0…1，已含阶段权重）
    var fraction: Double = 0

    /// 已遍历 / (已遍历 + 待扫)：进度环估算值
    var rawFraction: Double {
        let total = Double(visitedDirs + queued)
        guard total > 0 else { return 0 }
        return min(1, Double(visitedDirs) / total)
    }
}
