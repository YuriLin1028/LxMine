import SwiftUI

enum SongOrder: String, CaseIterable {
    case added = "添加顺序", name = "歌名首字母", singer = "歌手名", album = "专辑名首字"
    func sort(_ songs: [Song]) -> [Song] {
        let key: KeyPath<Song,String>
        switch self {
        case .added: return songs
        case .name: key = \.name
        case .singer: key = \.singer
        case .album: key = \.albumName
        }
        return songs.sorted { $0[keyPath:key].localizedStandardCompare($1[keyPath:key]) == .orderedAscending }
    }
}

struct SongListTools: View {
    let page: CollectionPage
    let count: Int
    @Binding var order: SongOrder
    let playAll: () -> Void
    let collect: () -> Void
    let clear: () -> Void
    var batch:[Song] = []
    var wide = false
    var filter:Binding<String> = .constant("")
    @State private var finding = false
    @FocusState private var focused:Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(Player.self) private var player
    @Environment(\.openMusicPanel) private var present
    #if os(macOS)
    private func pill(_ title:String,primary:Bool = false) -> some View {
        Text(title).padding(.horizontal,wide ? 14:9).frame(height:34)
            .background(scheme.accent.opacity(primary ? 0.14:0.08),in:Capsule())
            .overlay { Capsule().strokeBorder(scheme.accent.opacity(primary ? 0.32:0.24)) }
            .foregroundStyle(scheme.accent).contentShape(Capsule())
    }
    private var desktopTools:some View {
        HStack(spacing:8) {
            if !finding || wide {
                Button(action:playAll) { pill("播放全部",primary:true) }.disabled(count == 0)
                Menu {
                    Picker("排列",selection:$order) {
                        ForEach(SongOrder.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }
                } label: { pill("排列") }.compactMenu().menuIndicator(.hidden).fixedSize()
                Button(action:collect) { pill("批量收藏") }.disabled(count == 0)
                if page == .local && count > 0 { Button("清空",action:clear).foregroundStyle(.secondary) }
                if wide && !finding { Text("本列表").foregroundStyle(scheme.muted) }
                if !finding { Text("\(count) 首").foregroundStyle(scheme.muted).minimumScaleFactor(0.7) }
            }
            Spacer(minLength:0)
            if finding {
                TextField("搜索本列表",text:filter).textFieldStyle(.plain).focused($focused)
                    .padding(.horizontal,12).frame(maxWidth:260).frame(height:34)
                    .background(.primary.opacity(0.08),in:Capsule()).onAppear { focused = true }
            }
            Button {
                withAnimation(.spring(duration:0.36)) {
                    finding.toggle()
                    if !finding { filter.wrappedValue = "" }
                }
            } label: {
                Artwork(finding ? "ic_close":"ic_search",16).frame(width:34,height:34)
                    .background(.primary.opacity(0.08),in:Circle())
                    .overlay { Circle().strokeBorder(.primary.opacity(0.14)) }
            }.accessibilityLabel(finding ? "关闭搜索":"搜索本列表")
        }.buttonStyle(.plain).font(.system(size:12)).lineLimit(1).frame(height:36)
    }
    #endif
    var body: some View {
        #if os(macOS)
        desktopTools
        #else
        HStack(spacing: 10) {
            Text("\(count) 首" + (page == .local ? "本地歌曲" : "歌曲"))
                .foregroundStyle(.secondary).minimumScaleFactor(0.75).lineLimit(1)
            Spacer(minLength: 0)
            Button("播放全部", action: playAll).disabled(count == 0)
            if !batch.isEmpty && !wide {
                Menu("批量") {
                    Button("批量收藏",action:collect)
                    Button("批量下载") { present(.downloads(batch)) }
                }.compactMenu().menuIndicator(.hidden).fixedSize()
            } else {
                if count > 0 { Button("批量收藏", action: collect) }
                if !batch.isEmpty { Button("批量下载") { present(.downloads(batch)) } }
            }
            Menu("排列") {
                Picker("排列", selection: $order) {
                    ForEach(SongOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }.compactMenu().menuIndicator(.hidden).fixedSize()
            if page == .local && count > 0 { Button("清空", action: clear).foregroundStyle(.secondary) }
        }.font(.system(size: 13)).buttonStyle(.borderless).frame(height: 52)
        #endif
    }
}

struct SongRow: View {
    @Environment(\.openMusicPanel) private var present

    @Environment(Player.self) private var player
    let song: Song
    let wide: Bool
    let play: () -> Void
    let add: () -> Void
    let remove: (() -> Void)?
    var number:Int?
    #if os(macOS)
    private let desktop = true
    #else
    private let desktop = false
    #endif
    private var actionSide:CGFloat { desktop ? (wide ? 36:30):wide ? 44 : remove == nil ? 32:30 }
    private var rowTitle:String {
        guard desktop,let number else { return song.name }
        return String(format:"%02d  ",number)+song.name
    }
    private var caption:String {
        desktop && !song.albumName.isEmpty ? song.singer+" · "+song.albumName:song.singer
    }
    var editable = false
    var playlist:UUID? = nil
    @ViewBuilder private var switchButton: some View {
        if editable && song.remote != nil {
            ActionIcon(icon:"ic_switch_platform",title:"切换歌曲平台",size:actionSide,artworkSize:desktop ? 18:20) { present(.platform(song,playlist)) }
        }
    }
    @State private var expanded = false
    private var liked: Bool { player.library.liked.contains(song.id) }
    private var time: String { clockText(Double(song.durationMs) / 1000) }
    var body: some View {
        let active = player.library.current == song.id
        VStack(spacing: 0) {
            HStack(spacing:desktop ? 2:wide ? 8:0) {
                Button(action: play) {
                    HStack(spacing: desktop && wide ? 20:8) {
                        Cover(song: song, size: 48)
                            .overlay(alignment:.topTrailing) {
                                if let src = song.source { Badge(source:src,size:16).padding(3) }
                            }
                        VStack(alignment: .leading, spacing: desktop ? 3:5) {
                            Text(rowTitle).font(.system(size: desktop ? 14:15, weight: .medium))
                                .foregroundStyle(active ? Color.accentColor : .primary)
                            Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
                        }.lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                        if desktop && wide {
                            Text(song.albumName).font(.system(size:11)).foregroundStyle(.secondary)
                                .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                        } else if wide { Text(time).font(.system(size: 11)).foregroundStyle(.secondary) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if song.remote != nil {
                    if player.music.downloading.contains(song.id) {
                        ProgressView().controlSize(.small).frame(width:actionSide)
                    } else {
                        let done = player.music.downloads.contains(song.id)
                        ActionIcon(icon:done ? "ic_download":"ic_download",title:done ? "已下载":"下载",size:actionSide,artworkSize:desktop ? 18:20) { player.download(song) }.disabled(done)
                    }
                }
                if wide { switchButton }
                ActionIcon(icon: liked ? "ic_heart_fill" : "ic_heart", title: liked ? "取消收藏" : "收藏", size:actionSide,artworkSize:desktop ? 18:20) {
                    player.retain([song]); player.toggleLike(song.id)
                }
                ActionIcon(icon: "ic_play_next", title: "下一首播放", size:actionSide,artworkSize:desktop ? 18:20) { player.retain([song]); player.playNext(song.id) }
                ActionIcon(icon: "ic_plus", title: "添加到歌单", size:actionSide,artworkSize:desktop ? 18:20, action: add)
                if let remove {
                    if wide { ActionIcon(icon: "ic_trash", title: "移除", size: 44, action: remove) }
                    else { ActionIcon(icon: "ic_down", title: "更多",size:24) {
                        withAnimation(.spring(duration: 0.35)) { expanded.toggle() }
                    }.rotationEffect(.degrees(expanded ? 180:0)) }
                }
            }.padding(.vertical,desktop ? 10:9)
            if !wide, expanded, let remove {
                HStack { Spacer(); switchButton; ActionIcon(icon: "ic_trash", title: "移除", action: remove)
                    Text(time).font(.caption).foregroundStyle(.secondary)
                }.padding(.bottom, 8)
            }
        }.padding(.leading, desktop && wide ? 16:8).padding(.trailing,desktop && wide ? 16:4)
        .background(.primary.opacity(active ? 0.06 : 0), in: .rect(cornerRadius: 12))
        .contextMenu {
            if !song.artists.isEmpty { Button("屏蔽歌手") { player.radio.hide(song,artist:true,player:player) } }
            if song.remote != nil {
                Button("歌曲评论") { present(.comments(song)) }
                if editable { Button("切换歌曲平台") { present(.platform(song,playlist)) } }
            }
            Button("下一首播放") { player.retain([song]); player.playNext(song.id) }
            Button(liked ? "取消收藏" : "收藏") { player.retain([song]); player.toggleLike(song.id) }
            Button("添加到歌单", action: add)
            if let remove { Button("移除", role: .destructive, action: remove) }
        }
    }
}

struct LibraryView: View {
    @Environment(\.colorScheme) private var scheme
    private func countText(_ page:CollectionPage,_ count:Int) -> String {
        String(count) + (page == .local ? " 首本地歌曲":" 首歌曲")
    }
    @Environment(Player.self) private var player
    let query: String
    let open: (CollectionPage) -> Void
    let add: (Song) -> Void
    let wide: Bool
    @AppStorage("lx.grid") private var grid = false
    @AppStorage("lx.seed") private var seed = 0
    @Environment(\.openMusicPanel) private var present
    var prefs = LayoutPreferences()
    var platform = Platform.lm
    var accounts:PlatformAccounts?
    var manage:(()->Void)?

    @ViewBuilder private func tiles(_ pages: [CollectionPage],_ lib:Library) -> some View {
        let order = pages
        let custom = prefs.value.shapes
        MosaicLayout(seed:seed,shapes:order.map { custom[$0.layoutKey] ?? 0 }) {
            ForEach(order,id:\.self) { page in
                let songs = page.songs(player)
                Button { open(page) } label: {
                    GeometryReader { metrics in
                        ZStack {
                            Cover(song:songs.first,size:max(metrics.size.width,metrics.size.height),icon:symbol(page),iconSize:page == .favorites ? 52:50)
                                .frame(width:metrics.size.width,height:metrics.size.height).clipped()
                            LinearGradient(stops:[.init(color:.clear,location:0.3),.init(color:Color(rgb:0x05070a).opacity(0.85),location:1)],startPoint:.top,endPoint:.bottom)
                            VStack(alignment:.leading,spacing:3) {
                                Text(countText(page,songs.count)).font(.system(size:10))
                                    .padding(.horizontal,8).padding(.vertical,3).background(.black.opacity(0.45),in:Capsule())
                                    .frame(maxWidth:.infinity,alignment:.trailing)
                                Spacer()
                                Text(page.title(lib)).font(.system(size:15,weight:.bold))
                                Text(description(page)).font(.system(size:11)).opacity(0.79)
                            }.lineLimit(1).foregroundStyle(.white).padding(12)
                        }.frame(width:metrics.size.width,height:metrics.size.height)
                            .clipShape(.rect(cornerRadius:18))
                    }
                }.buttonStyle(.plain).contextMenu { context(page,pages) }
            }
        }
    }

    var body: some View {
        let lib = player.library
        let pages = prefs.pages(lib)
        let matches = lib.songs.filter { (platform == .lm ? !query.isEmpty : $0.source == platform.id) && $0.matches(query) }
        LazyVStack(spacing: 8) {
            if platform != .lm,let accounts { AccountCard(site:platform,accounts:accounts,settings:manage) }
            if platform == .lm && grid && query.isEmpty { tiles(pages,lib) }
            else if platform == .lm {
            ForEach(pages.filter { query.isEmpty || $0.title(lib).localizedStandardContains(query) }, id: \.self) { page in
                let songs = page.songs(player)
                Button { open(page) } label: {
                    HStack(spacing: 12) {
                        Cover(song: songs.first, size: 54, icon: symbol(page),iconSize:24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(page.title(lib)).font(.system(size: 15, weight: .medium))
                            Text(countText(page,songs.count) + " · " + description(page)).font(.system(size: 12)).foregroundStyle(.secondary)
                        }.lineLimit(1)
                        Spacer()
                        Text("›").font(.system(size:18)).foregroundStyle(scheme.muted)
                    }.padding(.leading,12).padding(.trailing,14).padding(.vertical,10)
                        .background(.primary.opacity(0.045),in:.rect(cornerRadius:16))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).contextMenu { context(page,pages) }
            }
            }
            if platform != .lm && matches.isEmpty {
                Text("暂无该平台的本地曲目").font(.system(size:14)).foregroundStyle(.secondary).padding(.top,42)
            }
            if !query.isEmpty || !matches.isEmpty {
                Text("匹配歌曲（\(matches.count)）").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(matches) { song in
                    SongRow(song: song, wide: wide, play: { player.play(song, among: matches) },
                            add: { add(song) }, remove: nil)
                }
            }
        }.onAppear { if seed == 0 { seed = Int.random(in:1...0x7fffffff) } }
    }
    @ViewBuilder private func context(_ page:CollectionPage,_ pages:[CollectionPage]) -> some View {
        Button("置顶到首位") { prefs.pin(page,in:pages) }
        if grid {
            let base = Mosaic.template(pages.firstIndex(of:page) ?? 0,count:pages.count,seed:seed)
            Button("增大卡片") { prefs.change(page,"大",columns:wide ? 4:2,base:base) }
            Button("缩小卡片") { prefs.change(page,"缩",columns:wide ? 4:2,base:base) }
            Button("切换形态（变形）") { prefs.change(page,"变形",columns:wide ? 4:2,base:base) }
        }
        Button("DIY 排序与变形…") { present(.layout(wide ? 4:2)) }
        Button(grid ? "切换为常规列表模式":"切换为拼贴模式") { grid.toggle() }
    }
    private func symbol(_ page: CollectionPage) -> String {
        switch page { case .favorites: "ic_heart_fill"; case .recent: "symbol_clock"; case .local: "ic_music"; default: "ic_music" }
    }
    private func description(_ page: CollectionPage) -> String {
        switch page {
        case .favorites: "你收藏的歌曲"
        case .recent: "按最近播放时间排列"
        case .local: "智能识别设备里的音频"
        default: "LxMine 歌单"
        }
    }
}
