import Foundation

/// Installs yt-dlp's unpacked (onedir) macOS build. The single-file build unpacks
/// Python.framework on every start, which makes macOS show
/// "Python.framework is damaged". The onedir build keeps it in place.
/// bin/yt-dlp is a tiny launcher script so the rest of the app is unchanged.
extension ExternalToolRunner {
    static var onedirExecutable: URL {
        managedToolsDirectory.appendingPathComponent("yt-dlp-dir/yt-dlp_macos")
    }

    static func downloadYtDlpBlocking() -> Bool {
        let fm = FileManager.default
        guard let url = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos.zip") else { return false }
        let dir = managedToolsDirectory
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let sem = DispatchSemaphore(value: 0)
        var zipURL: URL?
        let job = ProxySession.makeSession().downloadTask(with: url) { tmp, resp, _ in
            defer { sem.signal() }
            guard let tmp, (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
            let keep = fm.temporaryDirectory.appendingPathComponent("downix-ytdlp-\(UUID().uuidString).zip")
            if (try? fm.moveItem(at: tmp, to: keep)) != nil { zipURL = keep }
        }
        job.resume()
        sem.wait()
        guard let zip = zipURL else { YtDlpLog.log("yt-dlp update: download failed"); return false }
        defer { try? fm.removeItem(at: zip) }

        let fresh = dir.appendingPathComponent("yt-dlp-dir.new")
        try? fm.removeItem(at: fresh)
        try? fm.createDirectory(at: fresh, withIntermediateDirectories: true)
        guard probe("/usr/bin/unzip", ["-o", "-q", zip.path, "-d", fresh.path], timeout: 180) else {
            YtDlpLog.log("yt-dlp update: unzip failed")
            try? fm.removeItem(at: fresh)
            return false
        }
        _ = probe("/usr/bin/xattr", ["-dr", "com.apple.quarantine", fresh.path])

        let exe = fresh.appendingPathComponent("yt-dlp_macos")
        guard probe(exe.path, ["--version"], timeout: 90) else {
            YtDlpLog.log("yt-dlp update: the new copy does not run on this Mac; keeping the old one")
            try? fm.removeItem(at: fresh)
            return false
        }

        let target = dir.appendingPathComponent("yt-dlp-dir")
        try? fm.removeItem(at: target)
        guard (try? fm.moveItem(at: fresh, to: target)) != nil else { return false }

        let launcher = dir.appendingPathComponent("yt-dlp")
        let script = "#!/bin/sh\nexec \"$(dirname \"$0\")/yt-dlp-dir/yt-dlp_macos\" \"$@\"\n"
        try? fm.removeItem(at: launcher)
        guard (try? script.write(to: launcher, atomically: true, encoding: .utf8)) != nil else { return false }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        YtDlpLog.log("yt-dlp: onedir copy installed")
        return true
    }
}
