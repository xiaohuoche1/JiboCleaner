import SwiftUI

@main
struct JiboCleanerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear { Self.warmUp() }
        }
    }

    /// 预热：打印关键目录可达性，方便排查沙盒问题
    static func warmUp() {
        let fm = FileManager.default
        let probes = [
            "/var/mobile/Containers/Data/Application",
            "/var/mobile/Library/Caches",
            "/var/mobile/Media",
        ]
        for p in probes {
            var isDir: ObjCBool = false
            let ok = fm.fileExists(atPath: p, isDirectory: &isDir)
            NSLog("[JiboCleaner] probe %@ exists=%d dir=%d", p, ok ? 1 : 0, isDir.boolValue ? 1 : 0)
        }
    }
}