import SwiftUI
import WebKit
import ScreenCaptureKit

@available(macOS 14.4, *)
@MainActor func capture(_ window:NSWindow, _ name:String) async throws {
    let source = try await SCShareableContent.currentProcess
    guard let own = source.windows.first(where:{Int($0.windowID)==window.windowNumber}) else { throw CatalogError.missing }
    let filter = SCContentFilter(desktopIndependentWindow:own)
    let config = SCStreamConfiguration()
    config.width = Int(own.frame.width * 2); config.height = Int(own.frame.height * 2)
    config.showsCursor = false; config.ignoreShadowsSingleWindow = true
    let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
    try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:name))
}

@main struct WebCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await runChecks(); print("PASS web checks complete"); exit(0) }
            catch { print("FAIL",error); exit(1) }
        }
        app.run()
        exit(1)
    }
    @MainActor static func runChecks() async throws {
        let app = NSApplication.shared
        let p:Player = Player(root:FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at:p.disk.root) }
        var failed = false
        let files = try FileManager.default.contentsOfDirectory(at:Assets.root.appendingPathComponent("icons"),includingPropertiesForKeys:nil)
        let expected = Set(files.map { $0.deletingPathExtension().lastPathComponent })
        print("original SVG",Artwork.loaded.count)
        if Artwork.loaded != expected || !expected.isSuperset(of:MainTab.allCases.map(\.symbol)) {
            print("failed icons",expected.subtracting(Artwork.loaded)); failed = true
        }
        do {
            let ok = try await Catalog.shared.call("health",[:]) as? Bool
            print("runtime",ok == true)
            if ok != true { failed = true }
            let raw = #"{"name":"验证","songs":[{"id":"1","name":"测试","source":"wy","singer":"验证"}]}"#
            let data = try await Catalog.shared.call("import",["input":raw,"source":"wy"]) as? [Fields]
            let count = (data?.first?["songs"] as? [Fields])?.count
            print("import",count ?? 0)
            if count != 1 { failed = true }
            let fixture = "lx.on(lx.EVENT_NAMES.request,()=>Promise.reject());lx.send(lx.EVENT_NAMES.inited,{sources:{wy:{actions:['musicUrl'],qualitys:['128k','flac']}}});"
            let declared = try await Catalog.sources.call("capabilities",["id":"fixture","script":fixture]) as? [String:[String]]
            print("capabilities",declared?["wy"] ?? [])
            if declared?["wy"] != ["128k","flac"] { failed = true }
            Catalog.sources.reset()
        } catch { print("catalog failed",error); failed = true }
        let key:String = "lx.mode"
        let song = Song(id:String(repeating:"a",count:64),name:"舞台测试",singer:"测试",albumName:"",durationMs:120000,ext:"wav")
        p.lines = Lyrics.parse("[00:00.00]第一句\n[00:02.00]第二句")
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:640,height:420),styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        window.title = "LxMine 窗口验证"
        window.ignoresMouseEvents = true
        func send(_ kind:NSEvent.EventType,_ point:NSPoint) async throws {
            if kind == .leftMouseDown && (!app.isActive || !window.isKeyWindow) {
                // A background window consumes the first press for activation.
                app.activate(ignoringOtherApps:true)
                window.makeKeyAndOrderFront(nil)
                for _ in 0..<15 where !app.isActive || !window.isKeyWindow {
                    try await Task.sleep(for:.milliseconds(75))
                }
                guard app.isActive && window.isKeyWindow else { throw CatalogError.missing }
            }
            guard let event = NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                context:nil,eventNumber:1,clickCount:1,pressure:kind == .leftMouseUp ? 0:1) else {
                throw CatalogError.missing
            }
            window.sendEvent(event)
            try await Task.sleep(for:.milliseconds(75))
        }
        func click(_ point:NSPoint) async throws {
            try await send(.leftMouseDown,point)
            try await send(.leftMouseUp,point)
        }
        func findWeb(_ view: NSView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            for child in view.subviews { if let web = findWeb(child) { return web } }
            return nil
        }
        for mode in ["off","mine-1","folia-monet","off"] {
            UserDefaults.standard.set(mode, forKey:key)
            let content = NSHostingView(rootView:Stage(song:song).environment(p))
            window.contentView = content; window.orderBack(nil)
            var ok = false
            for _ in 0..<40 {
                try await Task.sleep(for:.milliseconds(200))
                guard let web = findWeb(content) else { continue }
                let js = "typeof window.lxmineStage?.metadata==='function' && typeof window.lxmineStage?.clock==='function'"
                if let loaded = try? await web.evaluateJavaScript(js) as? Bool, loaded, UserDefaults.standard.string(forKey:key) == mode {
                    ok = true; break
                }
            }
            print(mode,ok)
            if !ok { failed = true }
            window.contentView = nil
        }
        if CommandLine.arguments.contains("--menu") {
            @MainActor final class Selection {
                var id = "folia-cappella"
                var titles:[String] = []
                var checked:[String] = []
                var nested = false
            }
            let test = Selection()
            let binding = Binding(get:{ test.id },set:{ test.id = $0 })
            let menuView = NSHostingView(rootView:EffectMenu(mode:binding).frame(width:260,height:160))
            window.setContentSize(.init(width:260,height:160))
            window.contentView = menuView
            app.activate(ignoringOtherApps:true)
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for:.milliseconds(750))
            let token = NotificationCenter.default.addObserver(forName:NSMenu.didBeginTrackingNotification,
                object:nil,queue:.main) { note in
                MainActor.assumeIsolated {
                    guard let menu = note.object as? NSMenu else { return }
                    let timer = Timer(timeInterval:0.35,repeats:false) { _ in
                        MainActor.assumeIsolated {
                            let items = menu.items.filter { !$0.isSeparatorItem && !$0.isHidden }
                            test.titles = items.map(\.title)
                            test.nested = items.contains { $0.submenu != nil }
                            test.checked = items.filter { $0.state == .on }.map(\.title)
                            menu.cancelTracking()
                            if let i = menu.items.firstIndex(where: { $0.title == "关闭动效" }) {
                                menu.performActionForItem(at:i)
                            }
                        }
                    }
                    RunLoop.main.add(timer,forMode:.eventTracking)
                    RunLoop.main.add(timer,forMode:.common)
                }
            }
            defer { NotificationCenter.default.removeObserver(token) }
            try await click(.init(x:130,y:80))
            try await Task.sleep(for:.milliseconds(670))
            print("effect menu",test.titles.count,"submenus",test.nested,"checked",test.checked,"after",test.id)
            guard test.titles == Assets.modes.map(\.label),!test.nested,
                  test.checked == ["Folia · Cappella"],test.id == "off" else {
                print("FAIL menu",test.titles)
                throw CatalogError.invalid
            }
            print("PASS effect menu opens directly in manifest order")
            if #available(macOS 14.4,*) {
                for width in [390,540,980] {
                    window.contentView = NSHostingView(rootView:RootView(searching:true).environment(p)
                        .environment(\.colorScheme,.light).frame(width:CGFloat(width),height:710))
                    window.setContentSize(.init(width:CGFloat(width),height:710))
                    window.appearance = NSAppearance(named:.aqua)
                    window.makeKeyAndOrderFront(nil)
                    try await Task.sleep(for:.milliseconds(900))
                    try await capture(window,"page-search-"+String(width)+".png")
                }
            }
            window.contentView = nil
        }
        // A stale navigation route must not instantiate a browser for an offline provider.
        do {
            let accounts = PlatformAccounts { _ in fatalError("unexpected website data store") }
            let host = NSHostingView(rootView:OfficialLogin(site:.hw).environment(accounts)
                .frame(width:540,height:400))
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            guard findWeb(host) == nil else { throw CatalogError.invalid }
            window.contentView = nil
            print("PASS offline account has no web view")
        }
        if CommandLine.arguments.contains("--sites") {
            // Use ephemeral isolated data stores. No personal sessions or login attempts.
            let accounts = PlatformAccounts { _ in .nonPersistent() }
            guard Set(Platform.allCases.compactMap(\.webPartition)).count == 4,
                  accounts.store(.tx) !== accounts.store(.wy),
                  accounts.store(.tx) === accounts.store(.tx) else { throw CatalogError.invalid }
            print("PASS four web partitions")
            for site in Platform.allCases where site.officialPage != nil {
                let host = NSHostingView(rootView:OfficialLogin(site:site).environment(accounts)
                    .frame(width:540,height:600))
                window.setContentSize(.init(width:540,height:600))
                window.contentView = host
                window.orderFrontRegardless()
                var loaded = false
                for _ in 0..<80 {
                    try await Task.sleep(for:.milliseconds(350))
                    guard let web = findWeb(host),web.url?.scheme == "https" else { continue }
                    let count = try? await web.evaluateJavaScript("document.readyState !== 'loading' && document.body ? document.body.childElementCount : 0") as? Int
                    loaded = (count ?? 0) > 0
                    if loaded { break }
                }
                print("official page",site.id,loaded ? "loaded":"unconfirmed")
                window.contentView = nil
            }
        }
        if #available(macOS 26,*), CommandLine.arguments.contains("--dock") || CommandLine.arguments.contains("--public") {
            app.activate(ignoringOtherApps:true)
            let shades = [0.09,0.5,0.89]
            func sample(_ name:String,_ x:Int) throws -> Int {
                let data = try Data(contentsOf:URL(fileURLWithPath:name))
                guard let image = NSBitmapImageRep(data:data) else { throw CatalogError.missing }
                let y = image.pixelsHigh-110
                let samples = (-4...4).compactMap { dy in
                    image.colorAt(x:2*x,y:y+dy)?.usingColorSpace(.sRGB).map { Int($0.redComponent*255) }
                }
                guard samples.count == 9 else { throw CatalogError.missing }
                return samples.sorted()[4]
            }
            for (index,shade) in shades.enumerated() {
                let dark = index < 2
                let nav = LiquidNavigation(tab:.home,width:342,switchTo:{ _ in })
                    .padding(.horizontal,24).frame(width:390,height:110)
                    .background(Color(white:shade)).environment(\.colorScheme,dark ? .dark:.light)
                window.appearance = NSAppearance(named:dark ? .darkAqua:.aqua)
                window.setContentSize(.init(width:390,height:110))
                window.contentView = NSHostingView(rootView:nav)
                window.makeKeyAndOrderFront(nil)
                try await Task.sleep(for:.milliseconds(650))
                let name = "glass-gray-\(index)"
                let idle = name+"-rest.png", down = name+"-press.png"
                try await capture(window,idle)
                try await send(.leftMouseDown,.init(x:154,y:55))
                try await Task.sleep(for:.milliseconds(580))
                try await capture(window,down)
                try await send(.leftMouseUp,.init(x:154,y:55))
                try await Task.sleep(for:.milliseconds(450))
                let outer = try sample(idle,130),frost = try sample(idle,48)
                let running = try sample(down,130),track = try sample(down,298)
                let releasedSlot = try sample(down,48)
                // An unchanged window must fail even if the untapped area
                // already had the target brightness.
                let changed = try Data(contentsOf:URL(fileURLWithPath:idle)) != Data(contentsOf:URL(fileURLWithPath:down))
                let ok = changed && frost > outer && releasedSlot < frost && abs(running-track) <= 10 && abs(running-outer) <= 10
                print(ok ? "PASS":"FAIL","gray",shade,"outer",outer,"frost",frost,"press",running,"track",track,"previous",releasedSlot,"changed",changed)
                if !ok { failed = true }
                window.contentView = nil
            }
        }
        if CommandLine.arguments.contains("--public") {
            do {
                let result = try await Catalog.shared.call("searchMusic",["query":"晴天","source":"wy","page":1,"limit":5]) as? Fields
                print("public-result-count",(result?["items"] as? [Fields])?.count ?? 0)
                if let first = (result?["items"] as? [Fields])?.first, let online = Song.online(first) {
                    let comments = try? await CommentPage.read(online)
                    print("comments", comments?.hot.count ?? 0,comments?.latest.count ?? 0)
                    let lyrics = try? await Catalog.shared.call("song-assets",online.fields) as? Fields
                    print("lyrics",Lyrics.parse(lyrics?["lyric"] as? String ?? "").count)
                }
                let feed = Discovery()
                await feed.refresh()
                print("home",feed.songs.count,feed.sections.mapValues { $0.count })
                if let card = feed.sections["charts"]?.first {
                    feed.open(card)
                    for _ in 0..<80 where feed.opening { try await Task.sleep(for:.milliseconds(200)) }
                    print("chart",feed.tracks.count)
                    feed.close()
                }
                for width in [390,960,980,800] {
                    let height = width == 980 ? 700:width == 800 ? 1100:720
                    let content = NSHostingView(rootView: RootView().environment(p)
                        .environment(\.colorScheme,width != 960 ? .light:.dark).frame(width:CGFloat(width),height:CGFloat(height)))
                    window.appearance = NSAppearance(named:width != 960 ? .aqua:.darkAqua)
                    window.setContentSize(NSSize(width:width,height:height))
                    window.contentView = content
                    app.activate(ignoringOtherApps:true)
                    window.makeKeyAndOrderFront(nil)
                    window.orderFrontRegardless()
                    try await Task.sleep(for:.seconds(5))
                    if #available(macOS 14.4, *) {
                        try await capture(window,"home-\(width).png")
                        print("composited-window",width)
                        if width == 980 {
                            func markers(_ v:NSView) -> [RowMarker.Anchor] {
                                if let a = v as? RowMarker.Anchor { return [a] }
                                return v.subviews.flatMap { markers($0) }
                            }
                            let rows = markers(content).sorted { $0.convert($0.bounds,to:nil).midY > $1.convert($1.bounds,to:nil).midY }
                            guard let row = rows.first,let clip = row.enclosingScrollView?.contentView else {
                                print("FAIL home row",rows.count)
                                throw CatalogError.missing
                            }
                            let y = row.convert(row.bounds,to:nil).midY
                            let x = clip.bounds.minX
                            for direction in [1,-1] {
                                try await click(NSPoint(x:direction == 1 ? 922:58,y:y))
                                try await Task.sleep(for:.milliseconds(700))
                                let moved = clip.bounds.minX-x
                                print("banner shift",direction,moved,clip.bounds.width,rows.count)
                                if abs(moved-(direction == 1 ? 588:0)) > 1 { failed = true }
                                if direction == 1 { try await capture(window,"home-next.png") }
                            }
                        }
                    }
                    window.contentView = nil
                }
            } catch { print("public or window check failed",error); failed = true }
        }
        if #available(macOS 14.4, *), CommandLine.arguments.contains("--public") || CommandLine.arguments.contains("--pages") {
            let defaults = UserDefaults.standard
            let oldGrid = defaults.object(forKey:"lx.grid"), oldSeed = defaults.object(forKey:"lx.seed")
            defer {
                defaults.set(oldGrid,forKey:"lx.grid")
                defaults.set(oldSeed,forKey:"lx.seed")
            }
            p.retain([song])
            p.create("测试歌单",songs:[song.id])
            p.toggleLike(song.id)
            p.playNext(song.id)
            defaults.set(207,forKey:"lx.seed")
            window.appearance = NSAppearance(named:.darkAqua)
            func snapshot<V:View>(_ view:V,_ name:String,_ width:CGFloat,_ height:CGFloat) async throws {
                print("start",name)
                let host = NSHostingView(rootView:view.environment(p).environment(\.colorScheme,.dark)
                    .frame(width:width,height:height).background(Color(rgb:0x151619)))
                window.setContentSize(.init(width:width,height:height))
                window.contentView = host
                window.orderFrontRegardless()
                try await Task.sleep(for:.milliseconds(850))
                try await capture(window,name+".png")
                print("composited-window",name)
                window.contentView = nil
            }
            for grid in [false,true] {
                defaults.set(grid,forKey:"lx.grid")
                try await snapshot(RootView(tab:.library),grid ? "library-mosaic":"library-list",960,620)
            }
            let reference = MainDock(tab:.home,size:.init(width:960,height:720),secondary:false,
                switchTo:{_ in},queue:{},search:{},compact:.constant(false))
            try await snapshot(reference.frame(width:960,height:720,alignment:.bottom),"dock-neutral-960",960,720)
            let more = FixedPanel(panel:.constant(.more),page:.more)
            try await snapshot(more,"more",650,620)
            let dock = MainDock(tab:.library,size:.init(width:390,height:600),secondary:false,switchTo:{_ in},queue:{},search:{},compact:.constant(true))
            try await snapshot(dock.frame(width:390,height:100,alignment:.bottom),"dock-collapsed",390,100)
            try await snapshot(DialView(close:{}),"dial",390,610)
            try await snapshot(DialView(close:{}),"dial-wide",960,620)
            let files = FileSelection()
            let settings = RootView(tab:.settings,setting:.sources,files:files)
            let host = NSHostingView(rootView:settings.environment(p).environment(\.colorScheme,.dark)
                .frame(width:540,height:680))
            window.setContentSize(.init(width:540,height:680))
            window.contentView = host
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for:.milliseconds(850))
            try await capture(window,"sources-empty.png")
            // Local AppKit events in the test NSWindow, at the center of the first action.
            for round in 1...2 {
                let point = NSPoint(x:148,y:host.bounds.height-120)
                try await click(point)
                try await Task.sleep(for:.milliseconds(850))
                guard let dialog = files.panel,dialog.isVisible,dialog.allowsMultipleSelection,
                      dialog.canChooseFiles,!dialog.canChooseDirectories,dialog.allowedContentTypes.contains(.javaScript),
                      dialog.allowedContentTypes.contains(.plainText),window.attachedSheet === dialog else {
                    print("FAIL source chooser",round)
                    failed = true
                    files.panel?.cancel(nil)
                    break
                }
                print("PASS native source chooser",round)
                dialog.cancel(nil)
                for _ in 0..<25 where files.showing || files.panel != nil || window.attachedSheet != nil {
                    try await Task.sleep(for:.milliseconds(100))
                }
                try await Task.sleep(for:.milliseconds(350))
                if files.showing || files.panel != nil || !p.music.scripts.isEmpty { failed = true }
            }
            window.contentView = nil
            let narrow = NSHostingView(rootView:RootView(tab:.settings).environment(p).environment(\.colorScheme,.dark)
                .frame(width:390,height:720))
            window.setContentSize(.init(width:390,height:720))
            window.contentView = narrow
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for:.milliseconds(700))
            func receiver(_ v:NSView) -> WheelInput.Receiver? {
                if let r = v as? WheelInput.Receiver { return r }
                for child in v.subviews { if let r = receiver(child) { return r } }
                return nil
            }
            guard let input = receiver(narrow),input.window === window,input.bounds.width > 320 else {
                print("FAIL narrow scroll receiver")
                throw CatalogError.missing
            }
            for (dy,name) in [(-40,"scroll-fold"),(40,"scroll-open")] {
                input.sample(.init(width:0,height:dy),precise:true,at:dy < 0 ? 1:2)
                try await Task.sleep(for:.milliseconds(65))
                try await capture(window,name+"-mid.png")
                try await Task.sleep(for:.milliseconds(785))
                try await capture(window,name+".png")
                print("composited-window",name)
            }
            input.sample(.init(width:0,height:-40),precise:true,at:2.3)
            try await Task.sleep(for:.milliseconds(630))
            try await click(.init(x:51,y:50))
            try await Task.sleep(for:.milliseconds(630))
            try await capture(window,"scroll-ball-open.png")
            try await send(.leftMouseDown,.init(x:140,y:104))
            try await Task.sleep(for:.milliseconds(560))
            try await capture(window,"scroll-player-press.png")
            try await send(.leftMouseDragged,.init(x:140,y:198))
            try await send(.leftMouseUp,.init(x:140,y:198))
            try await Task.sleep(for:.milliseconds(500))
            try await capture(window,"scroll-player-release.png")
            input.sample(.init(width:0,height:40),precise:true,at:3)
            try await Task.sleep(for:.milliseconds(500))
            try await send(.leftMouseDown,.init(x:237,y:42))
            try await Task.sleep(for:.milliseconds(450))
            try await capture(window,"scroll-press.png")
            try await send(.leftMouseDragged,.init(x:112,y:42))
            try await Task.sleep(for:.milliseconds(400))
            try await capture(window,"scroll-drag.png")
            try await send(.leftMouseUp,.init(x:71,y:42))
            try await Task.sleep(for:.milliseconds(650))
            try await capture(window,"scroll-release.png")
            let states = try ["open","press","drag","release"].map {
                try Data(contentsOf:URL(fileURLWithPath:"scroll-\($0).png"))
            }
            guard Set(states).count == 4 else { print("FAIL inactive navigation screenshots"); throw CatalogError.missing }
            print("PASS four navigation states in settings")
            window.contentView = nil
            let pinned = NSHostingView(rootView:RootView(tab:.library).environment(p).environment(\.colorScheme,.dark)
                .frame(width:540,height:480))
            window.setContentSize(.init(width:540,height:480))
            window.contentView = pinned
            window.orderFrontRegardless()
            try await Task.sleep(for:.milliseconds(700))
            try await capture(window,"page-library-top.png")
            func verticalList(_ parent:NSView) -> NSScrollView? {
                if let list = parent as? NSScrollView,let doc = list.documentView,
                   doc.frame.height > list.contentSize.height+80,list.frame.height > 300 { return list }
                for child in parent.subviews { if let v = verticalList(child) { return v } }
                return nil
            }
            if let list = verticalList(pinned) {
                let clip = list.contentView
                let original = clip.bounds.minY
                clip.scroll(to:.init(x:0,y:original+(clip.isFlipped ? 146:-146)))
                list.reflectScrolledClipView(clip)
                try await Task.sleep(for:.milliseconds(460))
                print("library vertical shift",clip.bounds.minY-original)
                try await capture(window,"page-library-scroll.png")
            } else { print("unconfirmed library scroll") }
            window.contentView = nil
            try await snapshot(ImportList(open:.constant(true)).modifier(PickerHost(files:files)),"panel-import",540,620)
            p.lines = []
            p.detail = true
            try await snapshot(RootView(tab:.library),"page-player",540,710)
            p.detail = false
            for (name,view) in [
                ("settings",RootView(tab:.settings)),("keys",RootView(tab:.settings,setting:.shortcuts)),("playback",RootView(tab:.settings,setting:.playback)),
                ("lyrics",RootView(tab:.settings,setting:.lyrics)),("appearance",RootView(tab:.settings,setting:.appearance)),
                ("general",RootView(tab:.settings,setting:.general)),("about",RootView(tab:.settings,setting:.about)),
                ("sync",RootView(tab:.settings,setting:.sync)),("roam",RootView(tab:.roam)),
                ("accounts",RootView(tab:.settings,setting:.accounts)),("library-platform",RootView(tab:.library,site:.tx)),
                ("library",RootView(tab:.library)),("local",RootView(tab:.library,collection:.local)),
                ("downloads",RootView(tab:.library,collection:.downloads)),("search",RootView(searching:true))
            ] {
                try await snapshot(view,"page-"+name,540,710)
            }
            for (name,page) in [("effects",Panel.effects),("layout",Panel.layout(2)),("source",Panel.source),("add",.add([song.id])),("queue",.queue),
                                ("sort",.sort),("create",.create([])),("timer",.timer)] {
                try await snapshot(FixedPanel(panel:.constant(page),page:page).modifier(PickerHost(files:files)),"panel-"+name,540,670)
            }
            let named = "/*\n * @name 导入测试\n * @version 1.0\n */"
            _ = try p.music.paste(named)
            try await snapshot(RootView(tab:.settings,setting:.sources),"sources-added",540,680)
            var selection:MainTab = .home
            struct NavigationTestView:View {
                @State private var tab = MainTab.home
                let select:(MainTab)->Void
                var body:some View {
                    LiquidNavigation(tab:tab,width:342,switchTo:{ tab = $0; select($0) })
                }
            }
            let nav = NavigationTestView(select:{ selection = $0 })
                .padding(.horizontal,24).frame(width:390,height:110)
                .background(LinearGradient(colors:[.indigo,.pink,.orange,.cyan],startPoint:.leading,endPoint:.trailing))
                .environment(\.colorScheme,.dark)
            window.setContentSize(.init(width:390,height:110))
            window.contentView = NSHostingView(rootView:nav)
            window.makeKeyAndOrderFront(nil)
            try await Task.sleep(for:.milliseconds(500))
            try await capture(window,"glass-rest.png")
            try await send(.leftMouseDown,.init(x:154,y:55))
            try await Task.sleep(for:.milliseconds(450))
            try await capture(window,"glass-press.png")
            try await send(.leftMouseDragged,.init(x:240,y:55))
            try await Task.sleep(for:.milliseconds(400))
            try await capture(window,"glass-drag.png")
            guard selection == .home else { print("FAIL early tab switch"); throw CatalogError.missing }
            try await send(.leftMouseUp,.init(x:240,y:55))
            guard selection == .library else { print("FAIL drag release"); throw CatalogError.missing }
            print("PASS navigation commits on release")
            try await Task.sleep(for:.milliseconds(650))
            try await capture(window,"glass-release.png")
            try await send(.leftMouseDown,.init(x:320,y:55))
            try await send(.leftMouseDragged,.init(x:325,y:94))
            try await send(.leftMouseUp,.init(x:325,y:94))
            guard selection == .library else { print("FAIL vertical cancel"); throw CatalogError.missing }
            print("PASS navigation cancels vertically")
            window.contentView = nil
            for dark in [true,false] {
                for compact in [false,true] {
                    let input = MainDock(tab:.library,size:.init(width:390,height:720),secondary:false,
                        switchTo:{_ in},queue:{},search:{},compact:.constant(compact))
                    let behind = HStack(spacing:0) {
                        ForEach(0..<6,id:\.self) { i in
                            Color(rgb:[0x4F46A5,0xB72B52,0x26889F,0xEDB451,0x3D8A68,0xB84969][i])
                        }
                    }
                    let composite = behind.overlay(alignment:.bottom) { input }
                        .environment(\.colorScheme,dark ? .dark:.light)
                    window.appearance = NSAppearance(named:dark ? .darkAqua:.aqua)
                    try await snapshot(composite,"glass-"+(dark ? "dark":"light")+(compact ? "-folded":""),390,164)
                }
            }
        }
        Catalog.shared.reset()
        UserDefaults.standard.removeObject(forKey:key)
        if failed { exit(1) }
    }
}
