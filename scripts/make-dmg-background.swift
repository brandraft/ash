// Renders icon/dmg-background.svg into Resources/dmg-background.tiff, at 1x
// and 2x in one file, for the disk image window (scripts/make-dmg.sh).
// Run: swift scripts/make-dmg-background.swift
import AppKit
import WebKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let svg = try! Data(contentsOf: root.appendingPathComponent("icon/dmg-background.svg"))
let tmp = FileManager.default.temporaryDirectory
var jobs: ArraySlice<(Int, URL)> = [(1, tmp.appendingPathComponent("bg.png")), (2, tmp.appendingPathComponent("bg@2x.png"))][...]

@MainActor
final class Renderer: NSObject, WKNavigationDelegate {
    var web = WKWebView()
    var current: (Int, URL)?

    func next() {
        guard let job = jobs.popFirst() else { return finish() }
        current = job
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        web.navigationDelegate = self
        web.loadHTMLString("<html><body style='margin:0;overflow:hidden'><img style='display:block' src='data:image/svg+xml;base64,\(svg.base64EncodedString())' width='600' height='400'></body></html>", baseURL: nil)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { self.snapshot() } }
        }
    }

    func snapshot() {
        let (scale, out) = current!
        let config = WKSnapshotConfiguration()
        config.rect = NSRect(x: 0, y: 0, width: 600, height: 400)
        config.snapshotWidth = NSNumber(value: 600 * scale)
        web.takeSnapshot(with: config) { image, _ in
            MainActor.assumeIsolated {
                let rep = NSBitmapImageRep(data: image!.tiffRepresentation!)!
                try! rep.representation(using: .png, properties: [:])!.write(to: out)
                self.next()
            }
        }
    }

    func finish() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
        task.arguments = ["-cathidpicheck", tmp.appendingPathComponent("bg.png").path, tmp.appendingPathComponent("bg@2x.png").path,
                          "-out", root.appendingPathComponent("Resources/dmg-background.tiff").path]
        try! task.run()
        task.waitUntilExit()
        print("wrote Resources/dmg-background.tiff")
        exit(task.terminationStatus)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let renderer = Renderer()
    renderer.next()
    withExtendedLifetime(renderer) { app.run() }
}
