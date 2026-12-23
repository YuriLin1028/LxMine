import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var scheme
    @State private var page: CollectionPage?
    @State private var tab = MainTab.home
    @State private var accounts = PlatformAccounts()
    @State private var librarySite:Platform
    @State private var accountSite:Platform
    @State private var setting: SettingsPage?
    @State private var feed = Discovery()
    @State private var kind = "music"
    @State private var platform = "all"
    @State private var importing = false
    @State private var wheel = false
    @State private var editingName = false
    @State private var deleting = false
    @State private var name = ""
    @State private var immersive = false
    @State private var compact = false
    @State private var smallSearch = false
    private var homeRoot:Bool { tab == .home && !secondary && !searching }
    @AppStorage("lx.color") private var color = "跟随系统"
    @AppStorage("lx.history") private var history = Data()
    @AppStorage("lx.grid") private var grid = false
    private var layout = LayoutPreferences()
    @AppStorage("lx.desktop") private var desktop = false
    @AppStorage("lx.lock") private var lock = false
    @AppStorage("lx.wallpaper") private var wallpaper = false
    @State private var query = ""
    @State private var searching = false
    @State private var searchHeight:CGFloat = 152
    @State private var panel: Panel?
    @State private var files:FileSelection
    @State private var clear = false
    @State private var songFilter = ""
    @State private var order = SongOrder.added
    @FocusState private var focused: Bool

    init(tab:MainTab = .home,setting:SettingsPage? = nil,collection:CollectionPage? = nil,
         searching:Bool = false,compact:Bool = false,files:FileSelection? = nil,site:Platform = .lm) {
        _librarySite = State(initialValue:site)
        _accountSite = State(initialValue:site == .lm ? .hw:site)
        _tab = State(initialValue:tab)
        _setting = State(initialValue:setting)
        _page = State(initialValue:collection)
        _searching = State(initialValue:searching)
        _compact = State(initialValue:compact)
        _files = State(initialValue:files ?? FileSelection())
    }

    #if os(macOS)
    @State private var previousVolume:Float = 1
    private func shortcut(_ key:String) {
        switch key {
        case "playPause": player.toggle()
        case "prevTrack": player.step(-1)
        case "nextTrack": player.step(1)
        case "volUp","volDown":
            player.setVolume(min(1,max(0,player.library.volume+(key == "volUp" ? 0.05:-0.05))))
            player.save()
        case "mute":
            if player.library.volume > 0 { previousVolume = player.library.volume; player.setVolume(0) }
            else { player.setVolume(previousVolume) }
            player.save()
        case "toggleLike": if let song = player.selected { player.toggleLike(song.id) }
        case "openDetail": if player.selected != nil { withAnimation(.spring(duration:0.4)) { player.detail.toggle() } }
        case "toggleImmersive": if player.detail { withAnimation { immersive.toggle() } }
        case "openSearch": player.detail = false; show(.home); searching = true
        case "toggleDesktopLyrics": desktop.toggle()
        case "lockDesktopLyrics": lock.toggle()
        case "toggleWallpaper": wallpaper.toggle()
        case "cycleMode":
            let modes = PlayMode.allCases
            player.setMode(modes[((modes.firstIndex(of:player.library.mode) ?? 0)+1)%modes.count])
        default: break
        }
    }
    #endif
    private var background: Color {
        scheme == .dark ? Color(red: 0.082, green: 0.086, blue: 0.098) : Color(red: 0.863, green: 0.878, blue: 0.898)
    }
    private var title: String {
        if let page { return page.title(player.library) }
        if let item = feed.detail { return item.title }
        if let setting { return setting.rawValue }
        return tab == .home ? "LxMine" : tab.rawValue
    }
    private var subtitle: String {
        if page == .downloads { return player.music.downloads.isEmpty ? "":"\(player.music.downloads.count) 个下载" }
        if setting == .accounts { return "华为音乐、QQ 音乐、网易云音乐、酷狗音乐、酷我音乐" }
        if setting == .sources { return "\(player.music.scripts.count) 个音源" }
        if let page { return "\(page.songs(player).count) 首歌曲" }
        if feed.detail != nil { return feed.opening ? "" : "\(feed.tracks.count) 首歌曲" }
        return tab == .library ? "\(player.library.lists.count + 1) 个歌单" : ""
    }
    @State private var returnToPlayer = false
    private func related(_ song:Song,_ type:String) {
        panel = nil
        returnToPlayer = player.detail
        player.detail = false
        show(.home)
        if type == "similar" {
            feed.similar(song,blocked:player.radio.artists,excluded:player.radio.dislikes)
        } else {
            kind = type
            platform = "all"
            query = type == "artist" ? song.artists.first ?? song.singer:song.albumName
            searching = true
        }
    }
    private var secondary: Bool { page != nil || setting != nil || feed.detail != nil }
    private func back() {
        if returnToPlayer && (!searching || feed.detail == nil) {
            returnToPlayer = false
            feed.close()
            feed.cancelSearch()
            searching = false
            query = ""
            if player.selected != nil { withAnimation(.spring(duration:0.4)) { player.detail = true } }
            return
        }
        if feed.detail != nil { withAnimation(.spring(duration:0.4)) { feed.close() }; return }
        if searching { searching = false; query = ""; feed.cancelSearch(); return }
        if page != nil { navigate(nil) } else { withAnimation(.spring(duration:0.4)) { setting = nil } }
    }
    private func show(_ target: MainTab) {
        feed.cancelSearch(); feed.close()
        if target == .roam { player.radio.enter(player,initial:feed.songs) }
        else { player.radio.cancelPendingEntry() }
        searching = false; query = ""; compact = false
        withAnimation(.spring(duration:0.38)) { page = nil; setting = nil; tab = target }
    }
    private func collect(_ songs:[Song]) {
        player.retain(songs)
        panel = .add(songs.map(\.id))
    }
    private func submit(_ q:String) {
        let value = q.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        var entries = (try? JSONDecoder().decode([String].self,from:history)) ?? []
        entries.removeAll { $0 == value }
        entries.insert(value,at:0)
        history = (try? JSONEncoder().encode(Array(entries.prefix(80)))) ?? Data()
        if query == value { feed.search(value,source:platform,kind:kind) }
        else { query = value }
        focused = false
    }
    private func navigate(_ target: CollectionPage?) {
        searching = false
        query = ""
        order = .added
        withAnimation(.spring(duration: 0.41, bounce: 0.1)) { page = target }
    }
    private func pick(folder: Bool) {
        files.pick(folder ? .directory:.audio) { urls in Task { await player.add(urls) } }
    }

    @ViewBuilder private func heading(_ edge: CGFloat,short:Bool,geometry:HomeGeometry) -> some View {
        let inline = homeRoot && geometry.desktop
        let compactSearch = (short || smallSearch) && !searching
        Group {
            if homeRoot || (tab == .home && searching && feed.detail == nil) {
                ZStack(alignment:.topTrailing) {
                    PageHeader(title:searching ? "搜索":"LxMine",subtitle:"",back:searching ? back:nil) { EmptyView() }
                        .onTapGesture(count:2) { if !searching { Task { await feed.refresh() } } }
                    HStack(spacing:compactSearch ? 0:8) {
                        Artwork("ic_search",18).opacity(0.72)
                        if searching {
                            TextField("歌曲、歌手、歌词",text:$query).textFieldStyle(.plain).font(.system(size:15))
                                .focused($focused).onAppear { focused = true }.onSubmit { submit(query) }
                            Button("搜索") { submit(query) }.buttonStyle(.plain).font(.system(size:13))
                        } else if !compactSearch {
                            Text("歌曲、歌手、歌词").font(.system(size:15)).foregroundStyle(scheme.muted)
                            Spacer()
                            if !inline { Text("搜索").font(.system(size:13)).foregroundStyle(scheme.muted) }
                        }
                    }.padding(.horizontal,compactSearch ? 10:14)
                        .frame(maxWidth:compactSearch ? 38:inline ? 340:.infinity,minHeight:inline ? 42:38,maxHeight:inline ? 42:38)
                        .contentShape(Capsule()).surface(Capsule())
                        .onTapGesture { if !searching { searching = true } }
                        .padding(.top,compactSearch || inline ? 6:64)
                }.animation(.spring(duration:0.42,bounce:0.1),value:compactSearch)
            } else if searching && feed.detail == nil {
                HStack {
                    Artwork("ic_search")
                    TextField("搜索", text: $query).textFieldStyle(.plain).focused($focused).onSubmit { if tab == .home { submit(query) } }
                    ActionIcon(icon: "ic_close", title: "关闭搜索") { back() }
                }.padding(.horizontal, 14).frame(height: 40).surface(Capsule()).padding(.top, 6)
                    .onAppear { focused = true }
            } else {
                PageHeader(title:title,subtitle:subtitle,back:secondary ? back : nil) {
                    if setting == nil && tab != .settings && tab != .roam && feed.detail == nil && page != .local {
                        Ball(icon: "ic_search", title: "搜索") { searching = true }
                    }
                    if page == .local {
                        Ball(icon: "ic_sparkle", title: "智能识别文件夹里的音频") { pick(folder: true) }.disabled(player.busy)
                        Ball(icon: "ic_import", title: "导入本地音频") { pick(folder: false) }.disabled(player.busy)
                        Ball(icon:"ic_search",title:"搜索") { searching = true }
                    } else if case .playlist(let id) = page {
                        Menu {
                            Button("重命名歌单") { name = page?.title(player.library) ?? ""; editingName = true }
                            Button("删除整个歌单", role:.destructive) { deleting = true }
                        } label: { Artwork("ic_more").frame(width:38,height:38).contentShape(Circle()) }
                        .id(id).menuIndicator(.hidden).roundButton(38)
                    } else if page == nil && setting == nil && tab == .library {
                        Menu {
                            Button(grid ? "切换为常规列表模式":"切换为拼贴模式") { withAnimation(.spring(duration:0.4)) { grid.toggle() } }
                            Button("DIY 排序与变形…") { panel = .layout(edge == 32 ? 4:2) }
                            Button("随机排列") { withAnimation(.spring(duration:0.4)) { layout.shuffle() } }
                            Button("恢复默认布局") { withAnimation(.spring(duration:0.4)) { layout.reset() } }
                        } label: { Artwork("refresh").frame(width:38,height:38).contentShape(Circle()) }
                        .menuIndicator(.hidden).roundButton(38)
                        Ball(icon:"ic_download",title:"下载管理") { navigate(.downloads) }
                        Ball(icon:"ic_import",title:"导入歌单") { importing = true }
                        Ball(icon: "ic_plus", title: "新建歌单") { panel = .create([]) }
                    }
                }
            }
        }.padding(.horizontal, edge).frame(height: tab == .home && !secondary && !compactSearch && !inline ? 138:74, alignment: .top)
            .background {
                Rectangle().fill(.regularMaterial).mask(LinearGradient(stops: [
                    .init(color: .black, location: 0), .init(color: .black.opacity(0.9), location: 0.55),
                    .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea(edges: .top)
            }
            .animation(.spring(duration: 0.36), value: searching)
    }

    private func remove(_ song: Song, from page: CollectionPage) -> (() -> Void)? {
        switch page {
        case .downloads: return { player.removeDownload(song) }
        case .local: return { player.remove([song.id]) }
        case .playlist(let id): return { player.edit(id, ids: [song.id], remove: true) }
        default: return nil
        }
    }
    @ViewBuilder private func songList(_ page: CollectionPage, wide: Bool) -> some View {
        let tracks = page.songs(player)
        let songs = order.sort(tracks.filter { $0.matches(query) && $0.matches(songFilter) })
        LazyVStack(spacing: 2) {
            SongListTools(page: page, count: songs.count, order: $order, playAll: {
                if let first = songs.first { player.play(first, among: songs) }
            }, collect: { panel = .add(songs.map(\.id)) }, clear: { clear = true },wide:wide,filter:$songFilter)
            if player.busy && page == .local { ProgressView("正在读取本地音乐…") }
            let list:UUID? = { if case .playlist(let id) = page { return id }; return nil }()
            ForEach(Array(songs.enumerated()),id:\.element.id) { index,song in
                SongRow(song: song, wide: wide, play: { player.play(song, among: songs) },
                    add: { panel = .add([song.id]) }, remove: remove(song, from: page),number:index+1,editable:list != nil,playlist:list)
            }
            if songs.isEmpty && !player.busy {
                VStack(spacing: 8) {
                    if !query.isEmpty {
                        Text("没有匹配的歌曲")
                        Text("换个歌名、歌手或专辑试试").font(.system(size: 12))
                    } else if page == .local {
                        Text("还没有本地音乐")
                        Text("点击右上角「智能识别」或「导入」添加设备里的音频").font(.system(size: 12))
                    } else { Text("暂无歌曲") }
                }.multilineTextAlignment(.center).font(.system(size: 14)).foregroundStyle(.secondary).padding(.top, 44)
            }
        }
    }

    private func browser(_ size: CGSize) -> some View {
        let wide = size.width >= 700
        let geometry = HomeGeometry(size:size)
        let isLibrary = tab == .library && !secondary
        let isAccounts = setting == .accounts && page == nil
        let pinned = isLibrary || isAccounts
        let dock = DockMetrics(size:size,secondary:secondary,detail:false,compact:false)
        let desktopSearch = dock.desktop && tab == .home && searching && !secondary
        let edge:CGFloat = desktopSearch ? geometry.edge:pinned && dock.desktop ? dock.edge:homeRoot && geometry.desktop ? geometry.edge:wide ? 32:20
        let stripY:CGFloat = dock.desktop ? (isLibrary && !dock.split ? 124:76):88
        let top:CGFloat = desktopSearch ? searchHeight+8:pinned ? stripY+(dock.desktop ? 58:50):homeRoot ? geometry.top:tab == .home && searching && !secondary ? 118:82
        let selected = isAccounts ? accountSite:librarySite
        return ZStack(alignment: .top) {
            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        if let page { songList(page,wide:wide) }
                        else if feed.detail != nil { catalogDetail(wide) }
                        else if tab == .home && searching {
                            SearchResults(feed:feed,query:query,wide:wide,choose:submit,add:collect,platform:$platform,kind:$kind)
                        } else if tab == .home {
                            Home(feed:feed,geometry:geometry,proxy:proxy,add:collect,smallSearch:$smallSearch)
                        } else if tab == .roam {
                            RadioView(size:size,wheel:$wheel)
                        } else if isAccounts {
                            AccountCard(site:accountSite,accounts:accounts)
                        } else if tab == .settings {
                            SettingsView(current:setting) { value in
                                if value == .downloads { navigate(.downloads) }
                                else { withAnimation(.spring(duration:0.4)) { setting = value } }
                            }
                        } else {
                            LibraryView(query:query,open:{ navigate($0) },add:{ collect([$0]) },wide:wide,
                                        platform:librarySite,accounts:accounts,manage:{
                                withAnimation(.spring(duration:0.4)) {
                                    if searching { query = ""; searching = false }
                                    accountSite = librarySite
                                    setting = .accounts
                                }
                            })
                        }
                    }.id(pinned ? selected.id:"content")
                        .transition(.asymmetric(insertion:.offset(x:24).combined(with:.opacity),removal:.offset(x:-24).combined(with:.opacity)))
                        .padding(.horizontal,homeRoot ? 0:edge).padding(.top,top).padding(.bottom,180)
                }.coordinateSpace(name:"browser").scrollIndicators(.never)
                    .modifier(DirectionMonitor(active:tab == .home && !secondary && !searching,feed:feed))
                    .id("\(tab.rawValue)|\(String(describing:page))|\(setting?.id ?? "")|\(feed.detail?.id ?? "")|\(searching)")
                    .transition(.offset(x:secondary ? 36 : -18,y:secondary ? 0:16).combined(with:.opacity))
            }
            #if os(macOS)
            if desktopSearch {
                DesktopSearchHeader(query:$query,platform:$platform,kind:$kind,focused:$focused,back:back,submit:submit)
                    .padding(.horizontal,edge)
                    .onGeometryChange(for:CGFloat.self,of:{ $0.size.height }) { searchHeight = $0 }
                    .background {
                        Rectangle().fill(.regularMaterial).mask(LinearGradient(colors:[.black,.black,.clear],startPoint:.top,endPoint:.bottom))
                            .ignoresSafeArea(edges:.top)
                    }
            } else { heading(edge,short:size.height < 500,geometry:geometry) }
            #else
            heading(edge,short:size.height < 500,geometry:geometry)
            #endif
            if pinned {
                PlatformStrip(accounts:accounts,sites:isLibrary ? Platform.allCases:Array(Platform.allCases.dropFirst()),
                              selection:isLibrary ? $librarySite:$accountSite,edge:edge,width:size.width)
                    .id(isAccounts).padding(.top,stripY-16)
            }
        }
        .onExitPanel { if !player.detail && panel == nil { back() } }
    }

    @ViewBuilder private func catalogDetail(_ wide:Bool) -> some View {
        LazyVStack(spacing:4) {
            if feed.opening { ProgressView("正在加载…") }
            else if !feed.categoryItems.isEmpty {
                ForEach(feed.categoryItems) { item in
                    Button { withAnimation(.spring(duration:0.4)) { feed.open(item) } } label: {
                        HStack { Badge(source:item.source,size:28); Text(item.title); Spacer(); Artwork("ic_down",16).rotationEffect(.degrees(-90)) }.frame(height:50)
                    }.buttonStyle(.plain)
                }
            } else if feed.tracks.isEmpty { Text("暂时无法获取歌曲，请稍后重试").foregroundStyle(.secondary) }
            else {
                let songs = order.sort(feed.tracks.filter { $0.matches(songFilter) })
                SongListTools(page:.queue,count:songs.count,order:$order,playAll:{
                    if let first = songs.first { player.play(first,among:songs) }
                },collect:{ collect(songs) },clear:{},wide:wide,filter:$songFilter)
                OnlineRows(songs:songs,wide:wide,add:collect)
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                background.ignoresSafeArea()
                ZStack(alignment: .bottom) {
                    browser(proxy.size)
                        .modifier(DockInput(compact:$compact,enabled:!secondary && !searching && !player.detail && !wheel && panel == nil && !importing && !DockMetrics(size:proxy.size,secondary:false,detail:false,compact:false).split))
                        .opacity(player.detail ? 0 : 1).allowsHitTesting(!player.detail)
                        .accessibilityHidden(player.detail)
                    if player.detail, let song = player.selected {
                        PlayerDetail(song: song, size: proxy.size, immersive:$immersive)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                            .onExitPanel { if immersive { immersive = false } else { player.detail = false } }
                    }
                    MainDock(tab:tab,size:proxy.size,secondary:secondary || searching,switchTo:show,queue:{panel = .queue},
                             search:{ show(.home); searching = true },compact:$compact)
                        .opacity(immersive ? 0:1).allowsHitTesting(!immersive).accessibilityHidden(immersive)
                        .frame(maxWidth: .infinity)
                }
                    .disabled(panel != nil || importing || wheel).accessibilityHidden(panel != nil || importing || wheel)
                    .opacity(wheel ? 0:1)
                if wheel {
                    DialView { withAnimation(.spring(duration:0.36)) { wheel = false } }
                        .transition(.scale(scale:0.97).combined(with:.opacity))
                }
                if importing { ImportList(open:$importing) }
                if let panel {
                    FixedPanel(panel: $panel, page: panel)
                }
            }
        }
        .onChange(of:page) { _,_ in songFilter = "" }
        .onChange(of:feed.detail?.id) { _,_ in songFilter = "" }
        .environment(accounts)
        .environment(\.openMusicPanel) { next in panel = next }
        .environment(\.relatedMusic,related)
        .tint(scheme.accent)
        .preferredColorScheme(color == "深色" ? .dark : color == "浅色" ? .light : nil)
        .onChange(of:player.detail) { _,active in if !active { immersive = false } }
        .task(id:"\(query)|\(platform)|\(kind)|\(searching)") {
            if tab == .home && searching {
                feed.cancelSearch()
                try? await Task.sleep(for:.milliseconds(360))
                if !Task.isCancelled { feed.search(query,source:platform,kind:kind) }
            }
        }
        #if os(macOS)
        .background {
            KeyCommands(keys:player.keys,active:panel == nil && !importing && !wheel && !files.showing && !focused,perform:shortcut)
        }
        .onChange(of:"\(desktop)|\(lock)|\(wallpaper)|\(player.library.current ?? "")",initial:true) { _,_ in
            DesktopWindows.shared.update(player,lyrics:desktop,lock:lock,wallpaper:wallpaper)
        }
        #endif
        .alert("重命名歌单",isPresented:$editingName) {
            TextField("歌单名称",text:$name)
            Button("取消",role:.cancel) {}
            Button("完成") { if case .playlist(let id) = page { player.rename(id,name) } }
        }
        .alert("删除整个歌单",isPresented:$deleting) {
            Button("取消",role:.cancel) {}
            Button("删除",role:.destructive) { if case .playlist(let id) = page { player.deleteList(id); navigate(nil) } }
        }
        .onChange(of: player.selected == nil) { _, empty in if empty { player.detail = false } }
        .modifier(PickerHost(files:files))
        .onAppear { files.failure = { [weak player] in player?.message = $0 } }
        .alert("清空本地音乐列表", isPresented: $clear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { player.remove(Set(CollectionPage.local.songs(player).map(\.id))) }
        } message: { Text("将移除全部本地歌曲及其歌单记录，不会删除原始音频文件。") }
        .alert("LxMine", isPresented: Binding(get: { player.message != nil }, set: { if !$0 { player.message = nil } })) {
            Button("好") { player.message = nil }
        } message: { Text(player.message ?? "") }
        .task(id: player.playing) {
            while player.playing && !Task.isCancelled {
                player.tick()
                try? await Task.sleep(for: player.detail || wheel ? .milliseconds(200) : .seconds(1))
            }
        }
    }
}
