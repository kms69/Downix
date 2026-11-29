import Foundation

/// Keeps the app's own yt-dlp fresh and makes sure a JavaScript runtime exists.
/// YouTube needs one for yt-dlp's challenge solver; childEnvironment() already puts
/// the managed tools folder first on PATH, so yt-dlp finds a managed Deno by itself.
extension ExternalToolRunner {
    private static let refreshKey = "managedYtDlpLastRefresh"
    private static let refreshInterval: TimeInterval = 12 * 3600

    /// Call at launch, off the main thread.
    static func ensureManagedToolsFresh() {
        let fm = FileManager.default
        let ytdlp = managedToolsDirectory.appendingPathComponent("yt-dlp").path
        let last = UserDefaults.standard.object(forKey: refreshKey) as? Date ?? .distantPast
        if !fm.isExecutableFile(atPath: ytdlp) || !fm.isExecutableFile(atPath: onedirExecutable.path) || Date().timeIntervalSince(last) > refreshInterval {
            YtDlpLog.log("yt-dlp: refreshing managed copy at launch")
            if downloadYtDlpBlocking() {
                UserDefaults.standard.set(Date(), forKey: refreshKey)
            }
        }
        ensureJavaScriptRuntime()
    }

    /// Installs Deno into the managed folder unless a working one is already available.
    static func ensureJavaScriptRuntime() {
        let fm = FileManager.default
        if let existing = findBinary(names: ["deno"]), probe(existing, ["--version"]) { return }

        let dir = managedToolsDirectory
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("deno")
        #if arch(arm64)
        let asset = "deno-aarch64-apple-darwin.zip"
        #else
        let asset = "deno-x86_64-apple-darwin.zip"
        #endif
        guard let url = URL(string: "https://github.com/denoland/deno/releases/latest/download/\(asset)") else { return }

        let sem = DispatchSemaphore(value: 0)
        var zipURL: URL?
        let job = ProxySession.makeSession().downloadTask(with: url) { tmp, resp, _ in
            defer { sem.signal() }
            guard let tmp, (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
            let keep = fm.temporaryDirectory.appendingPathComponent("downix-deno-\(UUID().uuidString).zip")
            if (try? fm.moveItem(at: tmp, to: keep)) != nil { zipURL = keep }
        }
        job.resume()
        sem.wait()
        guard let zip = zipURL else { YtDlpLog.log("deno: download failed"); return }
        defer { try? fm.removeItem(at: zip) }

        let work = fm.temporaryDirectory.appendingPathComponent("downix-deno-\(UUID().uuidString)")
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        guard probe("/usr/bin/unzip", ["-o", "-q", zip.path, "-d", work.path], timeout: 60) else {
            YtDlpLog.log("deno: unzip failed"); return
        }
        let extracted = work.appendingPathComponent("deno")
        guard fm.fileExists(atPath: extracted.path) else { YtDlpLog.log("deno: binary missing in zip"); return }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: extracted.path)
        guard probe(extracted.path, ["--version"]) else {
            YtDlpLog.log("deno: downloaded copy does not run on this Mac"); return
        }
        try? fm.removeItem(at: target)
        if (try? fm.moveItem(at: extracted, to: target)) != nil {
            YtDlpLog.log("deno: installed managed copy")
        }
    }

    static func probe(_ path: String, _ args: [String], timeout: TimeInterval = 20) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning { p.terminate(); return false }
        return p.terminationStatus == 0
    }
}
