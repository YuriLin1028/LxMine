import SwiftUI

struct Badge: View {
    let source: String
    let size: CGFloat
    private static let images: [String:CGImage] = {
        var result = [String:CGImage]()
        for platform in Platform.allCases {
            let url = Assets.root.appendingPathComponent("logo-\(platform.id).png")
            if let src = CGImageSourceCreateWithURL(url as CFURL,nil), let image = CGImageSourceCreateImageAtIndex(src,0,nil) {
                result[platform.id] = image
            }
        }
        return result
    }()
    var body: some View {
        if let image = Self.images[source] {
            Image(decorative:image,scale:1).resizable().scaledToFill().frame(width:size,height:size)
                .clipShape(.rect(cornerRadius:size/4))
        }
    }
}

struct CatalogTile: View {
    let item: Card
    let width: CGFloat
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            AsyncImage(url:URL(string:item.cover.replacingOccurrences(of:"http://",with:"https://"))) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else {
                    ZStack {
                        LinearGradient(colors:[.indigo,.cyan.opacity(0.7)],startPoint:.topLeading,endPoint:.bottomTrailing)
                        Artwork("ic_library").foregroundStyle(.white).font(.title)
                    }
                }
            }.frame(width:width,height:width).clipShape(.rect(cornerRadius:16))
                .overlay(alignment:.topTrailing) { Badge(source:item.source,size:20).clipShape(Circle()).padding(6) }
            Text(item.title).font(.system(size:13)).lineLimit(2,reservesSpace:true).frame(width:width,height:36,alignment:.leading)
                .multilineTextAlignment(.leading)
        }.frame(width:width)
    }
}

struct OnlineRows: View {
    @Environment(Player.self) var player
    let songs: [Song]
    let wide: Bool
    let add: ([Song]) -> Void
    var body: some View {
        ForEach(Array(songs.enumerated()),id:\.element.id) { index,song in
            SongRow(song:song,wide:wide,play:{ player.play(song,among:songs) }, add:{ add([song]) },remove:nil,number:index+1)
        }
    }
}

struct Home: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(Player.self) var player
    let feed: Discovery
    let geometry:HomeGeometry
    private var width:CGFloat { geometry.size.width }
    let proxy: ScrollViewProxy
    let add: ([Song]) -> Void
    @AppStorage("lx.hiddenSections") private var hiddenSections = ""
    static let groups = [("forYou","猜你喜欢"),("newSongs","新歌速递"),("recommend","推荐歌单"),("charts","排行榜"),("hot","热门歌单"),("categories","歌单分类")]
    @State private var chosen = ""
    @State private var songFilter = ""
    @State private var order = SongOrder.added
    @State private var bannerJob:Task<Void,Never>?
    @Binding var smallSearch:Bool
    @State private var seedSongs: [Song] = []
    var wide: Bool { width >= 700 }
    private var visible: [(String,String)] {
        Self.groups.filter { pair in
            if hiddenSections.split(separator:",").contains(Substring(pair.0)) { return false }
            return switch pair.0 {
            case "forYou": !seedSongs.isEmpty
            case "newSongs": !feed.songs.isEmpty
            default: !(feed.sections[pair.0] ?? []).isEmpty
            }
        }
    }
    private func open(_ item:Card) { withAnimation(.spring(duration:0.4)) { feed.open(item) } }
    private func showSongs(_ songs:[Song],_ name:String) {
        withAnimation(.spring(duration:0.4)) {
            feed.close()
            feed.detail = Card(value:["name":name,"id":name])
            feed.tracks = songs
        }
    }
    private func play(_ item:Card,daily:[Song] = []) {
        bannerJob?.cancel()
        if player.bannerID == item.id, player.selected != nil { player.toggle(); return }
        bannerJob = Task {
            let loader = Discovery()
            if daily.isEmpty { loader.open(item) }
            while loader.opening && !Task.isCancelled { try? await Task.sleep(for:.milliseconds(120)) }
            if Task.isCancelled { loader.close(); return }
            let songs = daily.isEmpty ? loader.tracks:daily
            guard let first = songs.first else { player.message = "暂时无法获取歌曲，请稍后重试"; return }
            player.play(first,among:songs)
            player.bannerID = item.id
        }
    }
    private var banners:some View {
        HomeRow(edge:geometry.edge) {
            LazyHStack(spacing:geometry.bannerSpacing) {
                if !feed.songs.isEmpty {
                    let songs = feed.daily.filter(player.radio.allowed)
                    let daily = Card(value:["id":"daily-30","name":"每日三十首","count":songs.count,"cover":songs.first?.coverURL ?? ""])
                    HomeBanner(item:daily,width:geometry.bannerWidth,height:geometry.bannerHeight,playing:player.playing && player.bannerID == daily.id,
                               open:{showSongs(songs,daily.title)},play:{play(daily,daily:songs)})
                }
                ForEach(Array((feed.sections["charts"] ?? []).prefix(5))) { item in
                    HomeBanner(item:item,width:geometry.bannerWidth,height:geometry.bannerHeight,playing:player.playing && player.bannerID == item.id,
                               open:{open(item)},play:{play(item)})
                }
            }
        }.frame(height:geometry.bannerHeight)
    }
    private func row(_ items:[Card]) -> some View {
        HomeRow(edge:geometry.edge) {
            LazyHStack(alignment:.top,spacing:geometry.cardGap) {
                ForEach(items) { item in
                    Button { open(item) } label: { CatalogTile(item:item,width:DockMetrics.Layout.current == .windows ? 164:148) }.buttonStyle(.plain)
                }
            }
        }.frame(height:216)
    }
    private func sectionHeading(_ key:String,_ label:String,_ tracks:[Song]) -> some View {
        HStack(spacing:10) {
            #if os(macOS)
            Text(label).font(.system(size:22,weight:.semibold))
            if key == "newSongs" || key == "forYou" {
                Text(key == "newSongs" ? "全平台一起看":"根据你的听歌口味推荐")
                    .font(.system(size:12)).foregroundStyle(scheme.muted).lineLimit(1)
            }
            #else
            VStack(alignment:.leading,spacing:2) {
                Text(label).font(.system(size:21,weight:.bold))
                if key == "newSongs" || key == "forYou" {
                    Text(key == "newSongs" ? "四平台新声同步汇聚":"根据你的听歌口味推荐")
                        .font(.system(size:11)).foregroundStyle(scheme.muted)
                }
            }
            #endif
            Spacer()
            Ball(icon:"ic_more",title:label + "，更多",diameter:36) {
                if key == "newSongs" || key == "forYou" { showSongs(tracks,label) }
                else {
                    withAnimation(.spring(duration:0.4)) {
                        feed.close()
                        feed.detail = Card(value:["name":label,"id":key])
                        feed.categoryItems = feed.sections[key] ?? []
                    }
                }
            }
        }.padding(.horizontal,geometry.edge)
    }
    @ViewBuilder private func section(_ key:String,_ label:String) -> some View {
        let songs = order.sort((key == "forYou" ? seedSongs:feed.songs).filter(player.radio.allowed).filter { key != "newSongs" || $0.matches(songFilter) })
        VStack(alignment:.leading,spacing:key == "newSongs" ? 10:12) {
            sectionHeading(key,label,songs)
            if key == "newSongs" {
                SongListTools(page:.queue,count:songs.count,order:$order,playAll:{
                    if let first = songs.first { player.play(first,among:songs) }
                },collect:{add(songs)},clear:{},batch:songs,wide:wide,filter:$songFilter).padding(.horizontal,geometry.edge)
                VStack(spacing:2) {
                    OnlineRows(songs:Array(songs.prefix(10)),wide:wide,add:add)
                }.padding(.horizontal,geometry.edge)
            } else if key == "forYou" {
                HomeRow(edge:geometry.edge) {
                    LazyHStack(spacing:geometry.cardGap) {
                        ForEach(songs) { song in
                            Button { player.play(song,among:songs) } label: {
                                VStack(alignment:.leading,spacing:8) {
                                    Cover(song:song,size:140).overlay(alignment:.topTrailing) {
                                        Badge(source:song.source ?? "",size:20).clipShape(Circle()).padding(6)
                                    }
                                    Text(song.name).font(.system(size:13))
                                    Text(song.singer).font(.system(size:10)).foregroundStyle(scheme.muted)
                                }.frame(width:140,height:190,alignment:.leading).lineLimit(1)
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(height:194)
            } else { row(feed.sections[key] ?? []) }
        }.homeAnchor(key).padding(.top,132).id(key).padding(.top,-132)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:24) {
            if !visible.isEmpty || !feed.songs.isEmpty {
                banners.padding(.bottom,geometry.bannerGap-24)
                let chips = Self.groups.filter { !hiddenSections.split(separator:",").contains(Substring($0.0)) }
                if !chips.isEmpty { Color.clear.frame(height:40) }
                ForEach(visible,id:\.0) { key,label in section(key,label) }
            } else {
                VStack(spacing:14) {
                    if feed.loading || !feed.loaded { ProgressView("正在加载推荐…") }
                    else {
                        Text("暂时无法加载推荐").foregroundStyle(.secondary)
                        Button("重新加载") { Task { await feed.refresh() } }
                    }
                }.frame(maxWidth:.infinity).padding(.top,60)
            }
        }
        .homeAnchor("origin")
        .overlayPreferenceValue(HomeAnchors.self) { values in
            let y = values["origin"] ?? 150
            let chips = Self.groups.filter { !hiddenSections.split(separator:",").contains(Substring($0.0)) }
            if !chips.isEmpty && (!visible.isEmpty || !feed.songs.isEmpty) {
                HomeChips(width:width,edge:geometry.chipEdge,current:chosen,items:chips) { key in
                    if visible.contains(where:{ $0.0 == key }) {
                        withAnimation(.spring(duration:0.42)) { proxy.scrollTo(key,anchor:.top) }
                    } else if key == "forYou" { showSongs([], "猜你喜欢") }
                }.frame(maxHeight:.infinity,alignment:.top)
                    .offset(y:max(geometry.bannerHeight+geometry.bannerGap,74-y))
            }
        }
        .onPreferenceChange(HomeAnchors.self) { values in
            let y = values["origin"] ?? 150
            if y < geometry.top-56 { smallSearch = true } else if y >= geometry.top-4 { smallSearch = false }
            let section = Self.groups.last { values[$0.0] != nil && (values[$0.0] ?? 9999) <= 134 }?.0 ?? ""
            if chosen != section { chosen = section }
        }
        .onDisappear { bannerJob?.cancel() }
        .task {
            if !feed.loaded { await feed.refresh() }
            let seeds = player.library.recent.prefix(8).compactMap { player.byID[$0]?.fields }.filter { !$0.isEmpty }
            guard !seeds.isEmpty, !Task.isCancelled else { return }
            let result = try? await Catalog.shared.call("personalized-mix",["seeds":seeds,"limit":30,"blockedArtists":player.radio.artists,"dislikedKeys":player.radio.dislikes])
            let rows = (result as? [Fields]) ?? ((result as? Fields)?["items"] as? [Fields]) ?? []
            if !Task.isCancelled { seedSongs = rows.compactMap(Song.online).unique() }
        }
    }
}

extension Discovery {
    var daily: [Song] {
        let day = Int(Date().timeIntervalSince1970 / 86400)
        return songs.map { (hashID(Data("\(day)\($0.id)".utf8)),$0) }.sorted { $0.0 < $1.0 }.prefix(30).map { $0.1 }
    }
}

#if os(macOS)
struct SearchChip:View {
    @Environment(\.colorScheme) private var scheme
    let label:String
    let selected:Bool
    let action:()->Void
    var body:some View {
        let ink:Color = scheme == .dark ? Color(rgb:0x081018):.white
        Button(action:action) {
            Text(label).font(.system(size:12,weight:selected ? .semibold:.regular))
                .lineLimit(1).fixedSize().padding(.horizontal,14).frame(height:32)
                .foregroundStyle(selected ? ink:scheme.muted)
                .background(selected ? scheme.accent:Color.primary.opacity(0.075),in:Capsule())
                .overlay { Capsule().strokeBorder(Color.primary.opacity(selected ? 0:0.14)) }
                .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }
}

struct DesktopSearchHeader:View {
    @Binding var query:String
    @Binding var platform:String
    @Binding var kind:String
    @FocusState.Binding var focused:Bool
    let back:()->Void
    let submit:(String)->Void
    private var platforms:some View {
        ForEach(["all"]+Platform.publicIDs,id:\.self) { key in
            SearchChip(label:Platform(rawValue:key)?.fullName ?? "聚合",selected:key == platform) {
                withAnimation(.spring(duration:0.34)) { platform = key }
            }
        }
    }
    private var types:some View {
        ForEach(["music","songlist","artist","album","lyric","podcast"],id:\.self) { key in
            let name = ["music":"综合","songlist":"歌单","artist":"歌手","album":"专辑","lyric":"歌词","podcast":"播客"][key] ?? key
            SearchChip(label:name,selected:key == kind) {
                withAnimation(.spring(duration:0.34)) { kind = key }
            }
        }
    }
    var body:some View {
        VStack(spacing:16) {
            HStack(spacing:14) {
                Button(action:back) { Artwork("ic_back",20).frame(width:42,height:42) }
                    .roundButton(42).accessibilityLabel("返回")
                HStack(spacing:10) {
                    Artwork("ic_search",20).foregroundStyle(.secondary)
                    TextField("歌曲、歌手、歌词",text:$query).font(.system(size:14)).textFieldStyle(.plain)
                        .focused($focused).onSubmit { submit(query) }.onAppear { focused = true }
                    if !query.isEmpty {
                        Button { query = ""; focused = true } label: { Artwork("ic_close",18) }
                            .buttonStyle(.plain).accessibilityLabel("清空")
                    }
                    Button("搜索") { submit(query) }.font(.system(size:14)).foregroundStyle(Color.accentColor)
                        .buttonStyle(.plain).padding(.horizontal,10)
                }.padding(.horizontal,14).frame(height:42).surface(Capsule())
            }
            ViewThatFits(in:.horizontal) {
                HStack(spacing:8) { platforms; Spacer(minLength:0); types }
                VStack(spacing:8) {
                    WrapLayout(gap:8) { platforms }
                    HStack { Spacer(minLength:0); HStack(spacing:8) { types }.fixedSize() }
                }
                VStack(spacing:8) {
                    WrapLayout(gap:8) { platforms }
                    WrapLayout(gap:8) { types }
                }
            }
        }.padding(.top,6).padding(.bottom,16)
    }
}
#endif

struct SearchResults: View {
    @Environment(\.colorScheme) private var scheme
    let feed: Discovery
    let query: String
    let wide: Bool
    let choose: (String) -> Void
    let add: ([Song]) -> Void
    @Binding var platform: String
    @Binding var kind: String
    @AppStorage("lx.history") private var history = Data()
    @State private var editing = false
    @State private var marked: Set<String> = []
    var entries: [String] { (try? JSONDecoder().decode([String].self,from:history)) ?? [] }
    private func remove(_ values:Set<String>) {
        history = (try? JSONEncoder().encode(entries.filter { !values.contains($0) })) ?? Data()
        marked = []
    }
    var body: some View {
        LazyVStack(alignment:.leading,spacing:10) {
            #if !os(macOS)
            HStack {
                Picker("平台",selection:$platform) {
                    Text("聚合").tag("all")
                    ForEach(Platform.publicIDs,id:\.self) { id in Text(Platform(rawValue:id)?.label ?? id).tag(id) }
                }
                Picker("类型",selection:$kind) {
                    ForEach(["music","songlist","artist","album","lyric","podcast"],id:\.self) { key in
                        Text(["music":"单曲","songlist":"歌单","artist":"歌手","album":"专辑","lyric":"歌词","podcast":"播客"][key] ?? key).tag(key)
                    }
                }
            }.pickerStyle(.menu)
            #endif
            if query.isEmpty {
                if !entries.isEmpty {
                    HStack(spacing:8) {
                        Text("搜索历史").font(.system(size:14,weight:.medium)); Spacer()
                        if editing {
                            Button(marked.count == entries.count ? "取消全选":"全选") {
                                marked = marked.count == entries.count ? []:Set(entries)
                            }
                            Button(marked.isEmpty ? "删除所选":"删除所选（\(marked.count)）") { remove(marked) }
                                .disabled(marked.isEmpty).foregroundStyle(Color(rgb:0xFF6B7A))
                            Button("清空") { remove(Set(entries)); editing = false }.foregroundStyle(Color(rgb:0xFF6B7A))
                        }
                        Button(editing ? "完成":"管理") { editing.toggle(); marked = [] }
                    }.buttonStyle(.borderless).font(.system(size:12))
                    WrapLayout {
                        ForEach(entries,id:\.self) { value in
                            let active = editing && marked.contains(value)
                            HStack(spacing:6) {
                                Button {
                                    if editing { if !marked.insert(value).inserted { marked.remove(value) } }
                                    else { choose(value) }
                                } label: {
                                    Text(value).font(.system(size:13)).lineLimit(1).frame(height:36)
                                }
                                if editing {
                                    Button { remove([value]) } label: {
                                        Text("×").font(.system(size:14,weight:.medium)).frame(width:18,height:18)
                                            .background(.primary.opacity(0.05),in:Circle())
                                    }.accessibilityLabel("删除搜索记录：" + value)
                                }
                            }.buttonStyle(.plain).padding(.leading,14).padding(.trailing,editing ? 9:14)
                                .foregroundStyle(active ? (scheme == .dark ? Color(rgb:0x081018):.white):scheme.muted)
                                .background(active ? scheme.accent:Color.primary.opacity(0.05),in:Capsule())
                                .onLongPressGesture { if !editing { editing = true; marked = [value] } }
                                .contextMenu { Button("删除") { remove([value]) } }
                        }
                    }.animation(.spring(duration:0.36),value:editing)
                }
                #if os(macOS)
                if entries.isEmpty {
                    Text("搜索历史").font(.system(size:13,weight:.medium)).foregroundStyle(scheme.muted)
                    Text("搜索历史会出现在这里").font(.system(size:13)).foregroundStyle(scheme.muted)
                        .padding(.vertical,18)
                }
                Text("推荐搜索").font(.system(size:13,weight:.medium)).foregroundStyle(scheme.muted).padding(.top,16)
                WrapLayout(gap:8) {
                    ForEach(["华语流行","周杰伦","林俊杰","邓紫棋","陈奕迅","薛之谦","经典老歌","纯音乐","粤语","轻音乐"],id:\.self) { word in
                        SearchChip(label:word,selected:false) { choose(word) }
                    }
                }
                #endif
            } else {
                OnlineRows(songs:feed.searchSongs,wide:wide,add:add)
                ForEach(feed.entities) { item in
                    Button { withAnimation(.spring(duration:0.42)) { feed.open(item) } } label: {
                        HStack {
                            Badge(source:item.source,size:26); Text(item.title); Spacer(); Artwork("ic_down",16).rotationEffect(.degrees(-90))
                        }.frame(minHeight:50).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                if feed.searching { ProgressView().frame(maxWidth:.infinity) }
                else if feed.entities.isEmpty && feed.searchSongs.isEmpty {
                    Text(feed.searchFailed ? "暂时无法获取结果，请检查网络或切换平台" : "没有找到匹配的结果").foregroundStyle(.secondary)
                }
            }
        }
    }
}
