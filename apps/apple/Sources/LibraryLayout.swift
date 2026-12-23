import SwiftUI

extension CollectionPage {
    var layoutKey:String {
        switch self {
        case .favorites: "__favorite__"
        case .recent: "__recent__"
        case .local: "__local__"
        case .playlist(let id): "pl:"+id.uuidString
        case .downloads: "downloads"
        case .queue: "queue"
        }
    }
}

struct TileSettings:Codable,Equatable {
    var order:[String] = []
    var shapes:[String:Int] = [:]
    static let codes = [11,21,12,13,31,22,41,23,32]
    static let labels = ["小方格 (1×1)","宽横条 (2×1)","高竖卡 (1×2)","修长竖卡 (1×3)","超宽横幅 (3×1)","大方格 (2×2)","通栏横幅 (4×1)","高大海报 (2×3)","大横幅 (3×2)"]
    static func next(_ code:Int,_ action:String,columns:Int) -> Int {
        let allowed = codes.filter { $0 / 10 <= columns }
        let i = allowed.firstIndex(of:code) ?? 0
        func area(_ v:Int) -> Int { v/10*(v%10) }
        let current = area(allowed[i])
        switch action {
        case "大": return allowed.dropFirst(i+1).first { area($0) > current } ?? allowed[min(i+1,allowed.count-1)]
        case "缩": return allowed.prefix(i).reversed().first { area($0) < current } ?? allowed[max(0,i-1)]
        default: return allowed[(i+1)%allowed.count]
        }
    }
    func resolved(_ pages:[CollectionPage],seed:Int) -> [CollectionPage] {
        if order.isEmpty { return Mosaic.order(pages,seed:seed) }
        let existing = Dictionary(uniqueKeysWithValues:pages.map { ($0.layoutKey,$0) })
        var used = Set<String>()
        let manual = order.compactMap { key in used.insert(key).inserted ? existing[key]:nil }
        return manual + pages.filter { !used.contains($0.layoutKey) }
    }
}

struct LayoutPreferences:DynamicProperty {
    @AppStorage("lx.layout") private var data = Data()
    @AppStorage("lx.grid") var grid = false
    @AppStorage("lx.seed") var seed = 0
    var value:TileSettings {
        get { (try? JSONDecoder().decode(TileSettings.self,from:data)) ?? TileSettings() }
        nonmutating set { if let encoded = try? JSONEncoder().encode(newValue) { data = encoded } }
    }
    func pages(_ lib:Library) -> [CollectionPage] {
        let all:[CollectionPage] = [.favorites,.recent] + lib.lists.map { .playlist($0.id) } + [.local]
        return value.resolved(all,seed:seed)
    }
    func pin(_ page:CollectionPage,in order:[CollectionPage]) {
        value.order = ([page] + order.filter { $0 != page }).map(\.layoutKey)
    }
    func change(_ page:CollectionPage,_ action:String,columns:Int,base:Int = 11) {
        let key = page.layoutKey
        value.shapes[key] = TileSettings.next(value.shapes[key] ?? base,action,columns:columns)
    }
    func shuffle() {
        value = TileSettings()
        seed = Int.random(in:1...0x7fffffff)
    }
    func reset() { grid = false; value = TileSettings() }
}

struct LibraryEditor:View {
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var scheme
    private var prefs = LayoutPreferences()
    let columns:Int
    let close:()->Void
    init(columns:Int,close:@escaping ()->Void) { self.columns = columns; self.close = close }
    private func pill(_ name:String,primary:Bool = false,small:Bool = false,action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(name).font(.system(size:small ? 11:12,weight:primary ? .medium:.regular))
                .lineLimit(1).minimumScaleFactor(0.74)
                .padding(.horizontal,small ? 8:12).frame(height:small ? 26:32)
                .foregroundStyle(primary ? (scheme == .dark ? Color(rgb:0x081018):.white):scheme.playbackInk)
                .background(primary ? scheme.accent:Color.clear,in:Capsule())
        }.buttonStyle(.plain).surface(Capsule(),interactive:true)
    }
    var body:some View {
        let pages = prefs.pages(player.library)
        VStack(spacing:12) {
            HStack {
                VStack(alignment:.leading,spacing:3) {
                    Text("曲库布局 DIY").font(.system(size:20,weight:.bold))
                    Text("长按歌单上下拖动排序（边缘自动滚屏），可自由增大、缩小或变形")
                        .font(.system(size:11)).foregroundStyle(scheme.muted)
                }
                Spacer()
                Button("完成",action:close).buttonStyle(.borderless)
            }
            HStack(spacing:8) {
                pill(prefs.grid ? "拼贴模式 · 点此切列表":"列表模式 · 点此切拼贴") { withAnimation(.spring(duration:0.4)) { prefs.grid.toggle() } }
                pill("随机洗牌") { prefs.shuffle(); close() }
                pill("恢复默认") { prefs.reset(); close() }
            }.frame(maxWidth:.infinity,alignment:.leading)
            List {
                ForEach(Array(pages.enumerated()),id:\.element) { index,page in
                    row(page,index:index,pages:pages)
                        .listRowInsets(EdgeInsets(top:3,leading:0,bottom:3,trailing:0))
                        .listRowSeparator(.hidden).listRowBackground(Color.clear)
                }.onMove { indices,destination in
                    var result = pages
                    result.move(fromOffsets:indices,toOffset:destination)
                    prefs.value.order = result.map(\.layoutKey)
                }
            }.listStyle(.plain).scrollContentBackground(.hidden).scrollIndicators(.never)
        }
    }
    private func row(_ page:CollectionPage,index:Int,pages:[CollectionPage]) -> some View {
        let code = prefs.value.shapes[page.layoutKey] ?? 11
        let shape = TileSettings.labels[TileSettings.codes.firstIndex(of:code) ?? 0]
        let count = String(page.songs(player).count) + (page == .local ? " 首本地歌曲":" 首歌曲")
        return HStack(spacing:8) {
            Text("≡").font(.system(size:18)).foregroundStyle(scheme.muted).frame(width:24)
            Text("\(index+1)").font(.system(size:11)).foregroundStyle(scheme.muted).frame(width:22)
            VStack(alignment:.leading,spacing:2) {
                Text(page.title(player.library)).font(.system(size:14,weight:.medium))
                Text(count+(prefs.grid ? " · "+shape:"")).font(.system(size:11)).foregroundStyle(scheme.muted)
            }.lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
            if index > 0 { pill("置顶",small:true) { prefs.pin(page,in:pages) } }
            if prefs.grid {
                ForEach(["缩","大","变形"],id:\.self) { item in
                    pill(item,primary:item == "变形",small:true) { prefs.change(page,item,columns:columns) }
                }
            }
        }.padding(.horizontal,10).padding(.vertical,9)
            .background(.primary.opacity(0.055),in:.rect(cornerRadius:14))
    }
}
