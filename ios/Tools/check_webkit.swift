// Test-only WKWebView host for scripts/check_web_fonts.py. No app target links this file.
import AppKit
import Foundation
import WebKit

@MainActor
final class FontProbe: NSObject, WKNavigationDelegate {
    private let view: WKWebView
    private let input: [String: Any]

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1600, height: 1120), configuration: config)
        guard let request = try? JSONSerialization.jsonObject(with: FileHandle.standardInput.readDataToEndOfFile()) as? [String: Any] else {
            FileHandle.standardError.write(Data("Expected a font comparison\n".utf8))
            exit(1)
        }
        input = request
        super.init()
        view.navigationDelegate = self
    }

    func start() {
        let html = """
            <!doctype html><html lang="ar" dir="rtl"><head>
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; font-src data: blob:; style-src 'unsafe-inline'">
            </head><body></body></html>
            """
        view.loadHTMLString(html, baseURL: nil)
        DispatchQueue.main.asyncAfter(deadline: .now()+120) { self.fail("No result before the time limit") }
    }

    func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message+"\n").utf8))
        exit(1)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard navigationAction.request.url?.absoluteString == "about:blank" else {
            decisionHandler(.cancel)
            fail("Unexpected navigation")
        }
        decisionHandler(.allow)
    }

    func rowImage(_ font: String, _ samples: [String], script: String) async throws -> Data {
        _ = try await view.callAsyncJavaScript("await (" + script + ")([font, samples]); return true",
            arguments: ["font": font, "samples": samples], contentWorld: .page)
        let options = WKSnapshotConfiguration()
        options.rect = CGRect(x: 0, y: 0, width: 1600, height: 140*samples.count)
        let picture = try await view.takeSnapshot(configuration: options)
        guard let bytes = picture.tiffRepresentation, let bitmap = NSBitmapImageRep(data: bytes),
              let ptr = bitmap.bitmapData else { fail("Missing raster") }
        guard bitmap.pixelsHigh > 0, bitmap.pixelsHigh.isMultiple(of: samples.count),
              bitmap.bytesPerRow > 0 else { fail("Non-integral rows") }
        return Data(bytes: ptr, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                guard let script = input["check"] as? String, let parameters = input["parameters"] as? [String:Any]
                    else { fail("Missing arguments") }
                let result = try await view.callAsyncJavaScript("return await (" + script + ")(parameters)",
                    arguments: ["parameters": parameters], contentWorld: .page)
                guard var report = result as? [String:Any],
                      let pairs = parameters["examples"] as? [[String]], !pairs.isEmpty,
                      pairs.allSatisfy({ $0.count == 2 }) else { fail("No result") }
                for kind in ["dom", "editor"] {
                    guard let dom = input[kind] as? String else { fail("Missing layout script") }
                    var failed = [Int]()
                    for start in stride(from: 0, to: pairs.count, by: 8) {
                        let batch = pairs[start..<min(pairs.count, start+8)]
                        let bare = batch.map { $0[0] }
                        let marked = batch.map { $0[1] }
                        let proof = try await rowImage("Enhanced", bare, script: dom)
                        let target = try await rowImage("Original", marked, script: dom)
                        let control = try await rowImage("Original", bare, script: dom)
                        guard proof.count == target.count, control.count == target.count else { fail("Raster size") }
                        let bytes = proof.count / batch.count
                        for j in 0..<batch.count {
                            let segment = j * bytes ..< (j+1) * bytes
                            if control[segment] == target[segment] { fail("Ineffective layout control") }
                            if proof[segment] != target[segment] { failed.append(start+j+1) }
                        }
                    }
                    report[kind + "_failures"] = failed
                }
                report["engine"] = "WKWebView"
                report["version"] = ProcessInfo.processInfo.operatingSystemVersionString
                FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: report))
                exit(0)
            } catch { fail(error.localizedDescription) }
        }
    }
}

@main
struct Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let test = FontProbe()
        test.start()
        withExtendedLifetime(test) { app.run() }
    }
}
