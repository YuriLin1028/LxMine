import SwiftUI
import WebKit
import UniformTypeIdentifiers
import AVFoundation
import Accelerate

enum Assets {
    static let root = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("AppleResources")
    static func stage(_ file: String) -> URL { root.appendingPathComponent("mine-stage").appendingPathComponent(file) }
    struct Preset: Decodable, Identifiable { let id: String; let label: String }
    struct Manifest: Decodable { let presets: [Preset] }
    static let modes = (try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: stage("manifest.json"))).presets) ?? []
    static func mode(_ value: String, for song: Song) -> String {
        guard value == "smart-auto" else { return value }
        let visual = modes.filter { $0.id.hasPrefix("mine-") || $0.id.hasPrefix("folia-") }
        guard !visual.isEmpty else { return "off" }
        return visual[(Int(song.id.prefix(4), radix:16) ?? 0) % visual.count].id
    }
}

// Serve only shipped files from a dedicated, read-only origin. Module imports in Folia need MIME types.
final class StageFiles: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let root = Assets.stage("").resolvingSymlinksInPath()
        guard let url = task.request.url, url.host == "stage" else { task.didFailWithError(URLError(.badURL)); return }
        let file = root.appendingPathComponent(url.path).standardizedFileURL.resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        let mime = file.pathExtension == "js" ? "text/javascript" : (UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream")
        let headers = ["Content-Type":mime, "Access-Control-Allow-Origin":"*", "Content-Length":String(data.count)]
        guard let response = HTTPURLResponse(url:url,statusCode:200,httpVersion:"HTTP/1.1",headerFields:headers) else { task.didFailWithError(URLError(.badServerResponse)); return }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

actor AudioAnalysis {
    private var file: AVAudioFile?
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: 2048, isHalfWindow: false)
    private let fft = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)
    struct Sample: Sendable { let rate: Double; let wave, bins: String }
    func sample(_ url: URL, seconds: Double) -> Sample? {
        if file?.url != url { file = try? AVAudioFile(forReading: url) }
        guard let f = file, let fft, let buffer = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 2048) else { return nil }
        let rate = f.processingFormat.sampleRate
        f.framePosition = min(f.length, max(0, Int64(rate * seconds)))
        do { try f.read(into: buffer, frameCount: 2048) } catch { return nil }
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return nil }
        var signal = [Float](repeating: 0, count: 2048)
        for i in 0..<Int(buffer.frameLength) { signal[i] = samples[i].isFinite ? samples[i] : 0 }
        let wave = Data(signal.map { UInt8(min(255, max(0, $0 * 127 + 128))) })
        let weighted = vDSP.multiply(signal,window)
        var real = [Float](repeating:0,count:1024), imag = real, a = real, b = real
        for i in 0..<1024 { real[i] = weighted[2*i]; imag[i] = weighted[2*i+1] }
        let bins = real.withUnsafeMutableBufferPointer { r in imag.withUnsafeMutableBufferPointer { j in
            a.withUnsafeMutableBufferPointer { re in b.withUnsafeMutableBufferPointer { im in
                let input = DSPSplitComplex(realp:r.baseAddress!, imagp:j.baseAddress!)
                var output = DSPSplitComplex(realp:re.baseAddress!, imagp:im.baseAddress!)
                fft.forward(input: input, output: &output)
                return Data((0..<1024).map { i in
                    let value = hypotf(re[i],im[i])/2048
                    return UInt8(max(0,min(255,(20*log10f(max(0.000001,value))+90)*3.5)))
                })
            }}
        }}
        return Sample(rate:rate,wave:wave.base64EncodedString(),bins:bins.base64EncodedString())
    }
}

#if os(macOS)
typealias PlatformWebView = NSViewRepresentable
#else
typealias PlatformWebView = UIViewRepresentable
#endif

struct Stage: PlatformWebView {
    @Environment(Player.self) var player
    @Environment(\.colorScheme) private var scheme
    @AppStorage("lx.mode") private var mode = "off"
    @AppStorage("lx.lyricScale") private var scale = 1.0
    @AppStorage("lx.lyricOffset") private var offset = 0.0
    @AppStorage("lx.spacing") private var spacing = 1.0
    let song: Song
    var immersive = false

    func makeCoordinator() -> Bridge { Bridge() }
    func make(_ context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(StageFiles(), forURLScheme: "lxstage")
        let js = """
        window.__lxmineNative={ready(){webkit.messageHandlers.stage.postMessage('ready')},
        seek(ms){webkit.messageHandlers.stage.postMessage(ms)},visualReady(){},degraded(){webkit.messageHandlers.stage.postMessage('failed')}};
        """
        config.userContentController.addUserScript(.init(source:js,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        config.userContentController.add(context.coordinator, name:"stage")
        let view = WKWebView(frame:.zero, configuration:config)
        view.navigationDelegate = context.coordinator
        #if os(iOS)
        view.scrollView.isScrollEnabled = false
        view.isOpaque = false
        #endif
        context.coordinator.view = view
        return view
    }
    func update(_ view: WKWebView, _ context: Context) {
        let bridge = context.coordinator
        bridge.player = player
        let selected = Assets.mode(mode, for:song)
        let page = selected == "off" ? "plain-stage.html" : selected.hasPrefix("folia-") ? "folia-stage/index.html" : "harmony-stage.html"
        let key = "\(song.id)|\(selected)|\(scheme)|\(scale)|\(spacing)|\(offset)|\(player.lyricRevision)|\(immersive)"
        if bridge.key != key {
            bridge.key = key
            let lines = player.lines
            let encoded = (try? JSONEncoder().encode(lines)) ?? Data()
            let cover = (try? Data(contentsOf:player.disk.artwork(song.id))).map { "data:image/jpeg;base64," + $0.base64EncodedString() } ?? song.coverURL ?? ""
            bridge.meta = ["id":song.id,"mode":selected,"name":song.name,"singer":song.singer,
                "lines":(try? JSONSerialization.jsonObject(with:encoded)) ?? [],"duration":song.durationMs,
                "cover":cover,"audioUrl":"","nativeSpectrum":true,"appearance":scheme == .dark ? "dark":"light",
                "lyricOffset":offset,"lyricScale":scale,"lyricLineSpacing":spacing,"lyricMaxLines":7,
                "topInset":immersive ? 0:62, "bottomInset":immersive ? 0:115]
            bridge.dirty = true
        }
        if bridge.page != page {
            bridge.page = page
            bridge.ready = false
            view.load(URLRequest(url:URL(string:"lxstage://stage/" + page)!))
        }
        bridge.sync(position:player.elapsed,playing:player.playing)
    }
    #if os(macOS)
    func makeNSView(context: Context) -> WKWebView { make(context) }
    func updateNSView(_ view: WKWebView, context: Context) { update(view,context) }
    static func dismantleNSView(_ view: WKWebView, coordinator: Bridge) { coordinator.detach() }
    #else
    func makeUIView(context: Context) -> WKWebView { make(context) }
    func updateUIView(_ view: WKWebView, context: Context) { update(view,context) }
    static func dismantleUIView(_ view: WKWebView, coordinator: Bridge) { coordinator.detach() }
    #endif

    @MainActor final class Bridge: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var view: WKWebView?
        weak var player: Player?
        var key = "", page = ""
        var meta = [String:Any]()
        var dirty = true, ready = false
        var task: Task<Void,Never>?
        func detach() {
            task?.cancel()
            view?.configuration.userContentController.removeScriptMessageHandler(forName:"stage")
            view?.evaluateJavaScript("window.lxmineStage?.presentation({visible:false,detail:false})")
            view?.stopLoading()
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.request.url?.scheme == "lxstage" || action.request.url?.scheme == "about" ? .allow:.cancel)
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            ready = false; dirty = true; webView.reload()
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let player else { return }
            if let ms = message.body as? Double, ms.isFinite { player.seek(ms/1000); return }
            if message.body as? String == "failed" {
                UserDefaults.standard.set("off",forKey:"lx.mode")
                return
            }
            ready = true; dirty = true
            sync(position:player.elapsed, playing:player.playing)
        }
        func sync(position: Double, playing: Bool) {
            guard ready, let view else { return }
            let clock: [String:Any] = ["positionMs":Int(position*1000),"playing":playing]
            let payload = dirty ? meta.merging(clock) { _, b in b } : [:]
            dirty = false
            view.callAsyncJavaScript("""
            const s=window.lxmineStage;if(!s)return;
            if(data.id){s.metadata(data);s.presentation({visible:true,detail:true})} s.clock(clock);
            """,arguments:["data":payload,"clock":clock],in:nil,in:.page,completionHandler:nil)
            if !playing || page == "plain-stage.html" { task?.cancel(); task = nil; return }
            guard task == nil else { return }
            task = Task { [weak player, weak view] in
                let analysis = AudioAnalysis()
                while !Task.isCancelled, let p = player, let active = p.selected, let v = view {
                    if let sample = await analysis.sample(p.playbackURL(active),seconds:p.liveTime), !Task.isCancelled {
                        let data:[String:Any] = ["frequency":sample.bins,"waveform":sample.wave,"sampleRate":sample.rate]
                        v.callAsyncJavaScript("window.lxmineStage?.spectrum?.(data)",arguments:["data":data],in:nil,in:.page,completionHandler:nil)
                    }
                    try? await Task.sleep(for:.milliseconds(42))
                }
            }
        }
    }
}
