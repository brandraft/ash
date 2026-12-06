// Renders icon/*.svg into Resources/Ash.icns and docs/icon.png.
// icon/Ash.svg is the artwork; Ash-32.svg and Ash-16.svg are the same drawing
// hand-fitted to the pixel grid for the smallest sizes.
// Run: swift scripts/make-icon.swift
import AppKit
import WebKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Ash.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

// (svg, pixel size, output file)
var jobs: ArraySlice<(String, Int, URL)> = [
    ("Ash-16", 16, iconset.appendingPathComponent("icon_16x16.png")),
    ("Ash-32", 32, iconset.appendingPathComponent("icon_16x16@2x.png")),
    ("Ash-32", 32, iconset.appendingPathComponent("icon_32x32.png")),
    ("Ash", 64, iconset.appendingPathComponent("icon_32x32@2x.png")),
    ("Ash", 128, iconset.appendingPathComponent("icon_128x128.png")),
    ("Ash", 256, iconset.appendingPathComponent("icon_128x128@2x.png")),
    ("Ash", 256, iconset.appendingPathComponent("icon_256x256.png")),
    ("Ash", 512, iconset.appendingPathComponent("icon_256x256@2x.png")),
    ("Ash", 512, iconset.appendingPathComponent("icon_512x512.png")),
    ("Ash", 1024, iconset.appendingPathComponent("icon_512x512@2x.png")),
    ("Ash", 512, root.appendingPathComponent("docs/icon.png")),
][...]

/// WebKit draws the SVGs (masks and filters included) on a transparent background.
@MainActor
final class Renderer: NSObject, WKNavigationDelegate {
    var web = WKWebView()
    var current: (String, Int, URL)?

    func next() {
        guard let job = jobs.popFirst() else { return finish() }
        current = job
        let svg = try! Data(contentsOf: root.appendingPathComponent("icon/\(job.0).svg"))
        let html = "<html><body style='margin:0;background:transparent;overflow:hidden'><img style='display:block' src='data:image/svg+xml;base64,\(svg.base64EncodedString())' width='\(job.1)' height='\(job.1)'></body></html>"
        // A fresh view per size: resizing one view leaves a light fringe at small sizes.
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: job.1, height: job.1))
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
        web.loadHTMLString(html, baseURL: nil)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { self.snapshot() } }
        }
    }

    func snapshot() {
        let (_, px, out) = current!
        let config = WKSnapshotConfiguration()
        config.rect = NSRect(x: 0, y: 0, width: px, height: px)
        config.snapshotWidth = NSNumber(value: px)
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
        task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        task.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/Ash.icns").path]
        try! task.run()
        task.waitUntilExit()
        print("wrote Resources/Ash.icns and docs/icon.png")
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
