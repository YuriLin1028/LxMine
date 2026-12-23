import SwiftUI

struct HomeBanner:View {
    @Environment(\.colorScheme) private var scheme
    let item:Card
    let width:CGFloat
    let height:CGFloat
    let playing:Bool
    let open:()->Void
    let play:()->Void
    private var note:String {
        let count = item.value["count"] as? Int ?? 0
        if item.value["id"] as? String == "daily-30" {
            let date = Calendar.current.dateComponents([.month,.day],from:.now)
            return "\(date.month ?? 1)月\(date.day ?? 1)日 · 融合推荐 \(count) 首"
        }
        var parts:[String] = []
        if let plays = item.value["playCount"] as? Int, plays > 0 {
            let text = plays >= 10000 ? String(format:"%.1f万",Double(plays)/10000):String(plays)
            parts.append(text+"次播放")
        }
        if count > 0 { parts.append("\(count) 首") }
        return parts.isEmpty ? "打开播放":parts.joined(separator:" · ")
    }
    var body:some View {
        ZStack(alignment:.bottomLeading) {
            Button(action:open) {
                AsyncImage(url:URL(string:item.cover.replacingOccurrences(of:"http://",with:"https://"))) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Color(rgb:0x17191C) }
                }.frame(width:width,height:height).clipped()
                    .overlay {
                        LinearGradient(stops:[.init(color:.black.opacity(0.133),location:0.3),
                                              .init(color:Color(rgb:0x05070A).opacity(0.8),location:1)],startPoint:.top,endPoint:.bottom)
                    }
            }.buttonStyle(.plain).accessibilityLabel(item.title)
            HStack(spacing:8) {
                VStack(alignment:.leading,spacing:4) {
                    Text(item.title).font(.system(size:18,weight:.bold)).foregroundStyle(Color(rgb:0xF4F4F4))
                    Text(note).font(.system(size:11)).foregroundStyle(.white.opacity(0.7))
                }.lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).allowsHitTesting(false)
                Button(action:play) {
                    Artwork(playing ? "ic_pause":"ic_play",24).foregroundStyle(scheme.accent)
                        .frame(width:34,height:34).contentShape(Circle())
                }.buttonStyle(.plain).accessibilityLabel(playing ? "暂停":"播放")
            }.padding(14)
        }.frame(width:width,height:height).clipShape(.rect(cornerRadius:20))
            .overlay(alignment:.topTrailing) { Badge(source:item.source,size:22).clipShape(Circle()).padding(12) }
    }
}

struct HomeChips:View {
    @Environment(\.colorScheme) private var scheme
    let width:CGFloat
    let edge:CGFloat
    let current:String
    let items:[(String,String)]
    let choose:(String)->Void
    private let icons = ["forYou":"ic_heart","newSongs":"chip_music","recommend":"chip_library","charts":"chip_queue","hot":"chip_play","categories":"chip_more"]
    var body: some View {
        let avail = width-2*edge-CGFloat(items.count-1)*10
        let stretched = avail / CGFloat(max(1,items.count))
        ScrollView(.horizontal) {
            HStack(spacing:10) {
                ForEach(items,id:\.0) { key,label in
                    let active = key == current
                    let icon = (icons[key] ?? "ic_music") + (active && key != "forYou" ? "_on":"")
                    let selectedInk:Color = scheme == .dark ? Color(rgb:0x081018):.white
                    Button { choose(key) } label: {
                        HStack(spacing:5) {
                            Artwork(icon,16)
                            Text(label).font(.system(size:14,weight:active ? .medium:.regular)).lineLimit(1)
                        }.foregroundStyle(active ? selectedInk:scheme.playbackInk)
                            .frame(width:stretched >= 104 ? stretched:max(98,CGFloat(label.count)*14+48),height:40)
                            .background(active ? scheme.accent:.clear,in:Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain).surface(Capsule(),interactive:true)
                }
            }.glassGroup().padding(.horizontal,edge).padding(.vertical,16)
        }.frame(height:72).scrollIndicators(.never).padding(.vertical,-16)
    }
}

struct HomeAnchors: PreferenceKey {
    static var defaultValue:[String:CGFloat] = [:]
    static func reduce(value:inout [String:CGFloat],nextValue:()->[String:CGFloat]) {
        value.merge(nextValue(),uniquingKeysWith:{_,b in b})
    }
}
extension View {
    func homeAnchor(_ name:String) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key:HomeAnchors.self,value:[name:proxy.frame(in:.named("browser")).minY])
            }
        }
    }
}
