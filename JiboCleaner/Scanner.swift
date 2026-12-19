import Foundation

final class Scanner {

    // MARK: - 规则表
    private static let junkNames: Set<String> = [
        ".DS_Store", "Thumbs.db", "desktop.ini", ".localized", "._.DS_Store",
    ]

    private static let junkExts: Set<String> = [
        "pyc", "pyo",
        "o", "obj", "d", "lo", "gcno", "gcda",
        "orig", "rej", "bak", "swp", "swo",
        "tmp", "temp", "part", "partial", "crdownload", "download",
        "log", "core", "dump", "ips", "crash", "diag",
    ]

    private static let cacheDirNames: Set<String> = [
        "Caches", "cache", "caches", "tmp", "Temp", "temp",
        "CodeCache", "GPUCache", "ShaderCache", "CachedData",
        "image_cache", "ImageCache", "SDWebImageCache",
        "Kingfisher", "YYCache", "AFNetworking",
    ]

    private static let protectSegments: [String] = [
        "/jibo_repo/live", "/live-files/", "/jibo_repo/pending/",
        "/var/jb/", "/Library/MobileSubstrate/", "/usr/lib/",
        "/System/", "/bin/", "/sbin/",
    ]

    private let fm = FileManager.default

    // MARK: - 主入口
    func scan(config: ScanConfig,
              progress: @escaping (ScanProgress) -> Void) throws -> ScanResult {

        var result = ScanResult()
        var seen = Set<String>()
        var found: [ScanItem] = []

        for root in config.roots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue else { continue }
            let baseBytes = found.reduce(Int64(0)) { $0 + $1.size }
            progress(ScanProgress(phase: "扫描 " + shortName(root), scanned: 0,
                                  currentPath: root, foundBytes: baseBytes))
            walk(root: root, depth: 0, config: config, seen: &seen,
                 found: &found, progress: progress)
        }

        let allBytes = found.reduce(Int64(0)) { $0 + $1.size }
        progress(ScanProgress(phase: "归组", scanned: found.count,
                              currentPath: "", foundBytes: allBytes))

        result.items = found.sorted { $0.size > $1.size }
        result.byKind = Dictionary(grouping: found, by: { $0.kind })
        result.totalSize = allBytes

        // ipa / deb 按包分组，找出多版本
        var groups: [ItemGroup] = []
        for kind in [ItemKind.ipa, .deb] {
            let items = result.byKind[kind] ?? []
            let g = Dictionary(grouping: items, by: { $0.groupKey.isEmpty ? $0.path : $0.groupKey })
            for (key, list) in g where list.count > 1 {
                groups.append(ItemGroup(kind: kind, key: key,
                                        title: list.first?.displayName ?? key,
                                        items: list.sorted { $0.mtime > $1.mtime }))
            }
        }
        result.groups = groups.sorted { $0.totalSize > $1.totalSize }
        return result
    }

    // MARK: - 递归遍历
    private func walk(root: String, depth: Int, config: ScanConfig,
                      seen: inout Set<String>,
                      found: inout [ScanItem],
                      progress: (ScanProgress) -> Void) {

        guard depth <= config.maxDepth else { return }
        guard let entries = try? fm.contentsOfDirectory(atPath: root) else { return }

        for name in entries {
            let path = root == "/" ? "/" + name : root + "/" + name
            guard !seen.contains(path) else { continue }
            seen.insert(path)

            let lowPath = path.lowercased()
            if Scanner.protectSegments.contains(where: { lowPath.contains($0) }) { continue }

            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                // 缓存目录整体计一次
                if Scanner.cacheDirNames.contains(name),
                   let item = makeCacheItem(path: path, name: name),
                   config.kinds.contains(item.kind) {
                    found.append(item)
                    if found.count % 40 == 0 {
                        let b = found.reduce(Int64(0)) { $0 + $1.size }
                        progress(ScanProgress(phase: "扫描中", scanned: found.count,
                                              currentPath: path, foundBytes: b))
                    }
                    continue
                }
                walk(root: path, depth: depth + 1, config: config, seen: &seen,
                     found: &found, progress: progress)
            } else {
                if let item = classify(path: path, name: name),
                   config.kinds.contains(item.kind), item.size >= config.minSize {
                    found.append(item)
                    if found.count % 200 == 0 {
                        let b = found.reduce(Int64(0)) { $0 + $1.size }
                        progress(ScanProgress(phase: "扫描中", scanned: found.count,
                                              currentPath: path, foundBytes: b))
                    }
                }
            }
        }
    }

    // MARK: - 单个文件分类
    private func classify(path: String, name: String) -> ScanItem? {
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return nil }
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = (attrs[.modificationDate] as? Date) ?? Date()
        let low = name.lowercased()
        let ext = (low as NSString).pathExtension

        // ---- ipa ----
        if low.hasSuffix(".ipa") {
            var bid: String?
            var ver: String?
            if let r = IPAParser.parse(URL(fileURLWithPath: path)) {
                bid = r.bundleId
                ver = r.version
            }
            let key = (bid ?? path) + "@" + (ver ?? "?")
            return ScanItem(path: path, size: size, kind: .ipa, mtime: mtime,
                            groupKey: key,
                            displayName: bid ?? (name as NSString).deletingPathExtension,
                            subtitle: "v" + (ver ?? "?"),
                            selected: false)
        }

        // ---- deb ----
        if low.hasSuffix(".deb") {
            var pkg: String?
            var ver: String?
            var arch: String?
            if let r = DEBParser.control(URL(fileURLWithPath: path)) {
                pkg = r.package
                ver = r.version
                arch = r.arch
            }
            if pkg == nil {
                let r = DEBParser.fromFilename(name)
                pkg = r.0
                ver = r.1
                arch = r.2
            }
            let scheme = (low.contains("roothide") || path.contains("隐根")) ? "roothide" : "rootless"
            let a = arch ?? (low.contains("arm64e") ? "iphoneos-arm64e" : "iphoneos-arm64")
            let key = (pkg ?? path) + "|" + scheme + "|" + a
            return ScanItem(path: path, size: size, kind: .deb, mtime: mtime,
                            groupKey: key,
                            displayName: pkg ?? (name as NSString).deletingPathExtension,
                            subtitle: "v" + (ver ?? "?") + " · " + scheme,
                            selected: false)
        }

        // ---- 日志 / 崩溃 ----
        if ["ips", "crash", "diag", "log", "stackshot"].contains(ext) {
            return ScanItem(path: path, size: size, kind: .log, mtime: mtime,
                            displayName: name, subtitle: ext.uppercased())
        }

        // ---- 垃圾 ----
        if Scanner.junkNames.contains(name) {
            return ScanItem(path: path, size: size, kind: .junk, mtime: mtime,
                            displayName: name, subtitle: "系统垃圾")
        }
        if Scanner.junkExts.contains(ext) {
            let compileExts = ["o", "obj", "d", "lo", "gcno", "gcda", "pyc", "pyo"]
            let kind: ItemKind = compileExts.contains(ext) ? .junk : .temp
            return ScanItem(path: path, size: size, kind: kind, mtime: mtime,
                            displayName: name, subtitle: "." + ext)
        }
        if name.hasSuffix("~") || low.hasSuffix(".tmp") {
            return ScanItem(path: path, size: size, kind: .temp, mtime: mtime,
                            displayName: name, subtitle: "临时")
        }
        if size == 0 {
            return ScanItem(path: path, size: 0, kind: .empty, mtime: mtime,
                            displayName: name, subtitle: "0 字节")
        }
        if name == "core" || low.hasPrefix("core.") {
            return ScanItem(path: path, size: size, kind: .log, mtime: mtime,
                            displayName: name, subtitle: "core dump")
        }
        return nil
    }

    // MARK: - 整个缓存目录
    private func makeCacheItem(path: String, name: String) -> ScanItem? {
        guard let size = dirSize(path), size > 0 else { return nil }
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return nil }
        let mtime = (attrs[.modificationDate] as? Date) ?? Date()

        let low = path.lowercased()
        let isSys = low.contains("/var/mobile/library/caches")
            || low.contains("/var/mobile/library/logs")
            || low.contains("/var/mobile/library/saved application state")
            || low.hasPrefix("/tmp") || low.hasPrefix("/var/tmp")
        let kind: ItemKind = isSys ? .sysCache : .appCache

        var owner = ""
        if let r = path.range(of: "/Containers/Data/Application/") {
            let rest = path[r.upperBound...]
            if let slash = rest.firstIndex(of: "/") {
                let uuid = String(rest[..<slash])
                owner = appName(forContainer: uuid) ?? String(uuid.prefix(8))
            }
        }

        let title = owner.isEmpty ? name : owner + " / " + name
        return ScanItem(path: path, size: size, kind: kind, mtime: mtime,
                        displayName: title,
                        subtitle: isSys ? "系统缓存" : "App 缓存")
    }

    /// 目录总大小（递归上限 8000 项，防卡死）
    func dirSize(_ path: String) -> Int64? {
        let url = URL(fileURLWithPath: path)
        guard let e = fm.enumerator(at: url,
                                    includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                    options: [.skipsHiddenFiles],
                                    errorHandler: nil) else {
            var single: Int64 = 0
            let names = (try? fm.contentsOfDirectory(atPath: path)) ?? []
            for f in names {
                let p = path + "/" + f
                if let a = try? fm.attributesOfItem(atPath: p),
                   let num = a[.size] as? NSNumber {
                    single += num.int64Value
                }
            }
            return single
        }
        var total: Int64 = 0
        var n = 0
        for case let f as URL in e {
            n += 1
            if n > 8000 { break }
            if let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
               v.isRegularFile == true, let sz = v.fileSize {
                total += Int64(sz)
            }
        }
        return total
    }

    /// UUID → App 标识
    private func appName(forContainer uuid: String) -> String? {
        let meta = "/var/mobile/Containers/Data/Application/" + uuid
            + "/.com.apple.mobile_container_manager.metadata.plist"
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: meta)),
              let pl = try? PropertyListSerialization.propertyList(
                from: d, options: [], format: nil) as? [String: Any],
              let bid = pl["MCMMetadataIdentifier"] as? String else { return nil }
        let parts = bid.split(separator: ".")
        return parts.last.map(String.init)
    }

    private func shortName(_ p: String) -> String {
        let c = p.components(separatedBy: "/").filter { !$0.isEmpty }
        return c.suffix(2).joined(separator: "/")
    }
}