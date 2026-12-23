import SwiftUI

extension Song {
    var artists:[String] {
        singer.replacingOccurrences(of:"&amp;",with:"&")
            .replacingOccurrences(of:#"(?i)\b(feat|ft|featuring)\b\.?"#,with:"、",options:.regularExpression)
            .components(separatedBy:CharacterSet(charactersIn:"、/,，;&|"))
            .map { $0.trimmingCharacters(in:.whitespaces) }
            .filter { !["","未知歌手","群星","unknown","various artists","未知","本地文件"].contains($0.lowercased()) }
    }
    static func token(_ text:String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
            .replacingOccurrences(of:#"[\s\-_·.,，。!?！？'"~～:：;；]+"#,with:"",options:.regularExpression)
    }
    var matchKey:String {
        let title = name.replacingOccurrences(of:#"[(（\[【][^)）\]】]*[)）\]】]"#,with:"",options:.regularExpression)
        return Self.token(title) + "|" + Self.token(artists.first ?? singer)
    }
}

@MainActor @Observable final class Radio {
    var active = false
    var loading = false
    var artists = UserDefaults.standard.stringArray(forKey:"lx.blocked") ?? []
    var dislikes = UserDefaults.standard.stringArray(forKey:"lx.dislikes") ?? []
    private var ratings = UserDefaults.standard.dictionary(forKey:"lx.habits") as? [String:Double] ?? [:]
    private var paused:(Song,Double)?
    private var previous = [Song]()
    private var buffer = [Song]()
    private var fallback = [Song]()
    private var seen = [String]()
    private var pending:Task<Void,Never>?
    private var token = 0
    private var batch = 0
    func allowed(_ song:Song) -> Bool {
        if dislikes.contains(song.matchKey) { return false }
        let blocked = Set(artists.map(Song.token))
        return !song.artists.contains { blocked.contains(Song.token($0)) }
    }
    func hide(_ song:Song, artist:Bool, player:Player) {
        if artist, let first = song.artists.first {
            if !artists.contains(first) { artists.append(first) }
        } else if !dislikes.contains(song.matchKey) { dislikes.append(song.matchKey) }
        persist()
        if active, player.selected?.id == song.id { skip(player) }
    }
    func persist() {
        UserDefaults.standard.set(artists,forKey:"lx.blocked")
        UserDefaults.standard.set(dislikes,forKey:"lx.dislikes")
    }
    func cancelPendingEntry() {
        if !active { cancel() }
    }
    private func cancel() {
        token += 1
        pending?.cancel()
        pending = nil
        loading = false
    }
    func leave(_ p:Player) {
        cancel()
        if active, let current = p.selected { paused = (current,p.liveTime) }
        active = false
    }
    func enter(_ p:Player,initial:[Song]) {
        if !initial.isEmpty { fallback = initial }
        if active { return }
        if let (saved,position) = paused, allowed(saved), p.byID[saved.id] != nil {
            paused = nil
            start(saved,p,position:position)
        } else { skip(p) }
    }
    private func start(_ song:Song,_ p:Player,position:Double = 0) {
        active = true
        seen = Array((seen + [song.matchKey]).suffix(400))
        p.play(song,among:[song],radioPosition:position)
    }
    func skip(_ p:Player,direction:Int = 1,natural:Bool = false) {
        guard !loading else { return }
        if active, let current = p.selected {
            if direction < 0 {
                while let prior = previous.popLast() {
                    if allowed(prior) {
                        buffer.insert(current,at:0)
                        start(prior,p)
                        return
                    }
                }
                p.seek(0); return
            }
            if let artist = current.artists.first {
                let key = Song.token(artist)
                let delta = natural ? 1.0 : p.liveTime < 15 ? -0.45 : 0.1
                ratings[key] = min(5,max(-5,ratings[key,default:0] * 0.94 + delta))
                UserDefaults.standard.set(ratings,forKey:"lx.habits")
            }
            previous = Array((previous + [current]).suffix(60))
            p.pause()
        }
        buffer.removeAll { !allowed($0) }
        if let first = buffer.first {
            buffer.removeFirst()
            start(first,p)
            return
        }
        loading = true
        let ticket = token
        pending = Task {
            defer { if ticket == token { loading = false; pending = nil } }
            let seeds = (p.library.liked.prefix(24) + p.library.recent.prefix(12)).compactMap { p.byID[$0] }
                .filter { $0.remote != nil && allowed($0) }.unique()
            var rows:[Song] = []
            if !seeds.isEmpty {
                batch += 1
                let args:Fields = ["seeds":seeds.map(\.fields),"excludeKeys":seen,"dislikedKeys":dislikes,"blockedArtists":artists,
                                  "artistScores":ratings,"limit":20,"batchSeed":batch]
                let result = try? await Catalog.shared.call("roam-batch",args,seconds:22) as? Fields
                rows = (result?["items"] as? [Fields] ?? []).compactMap(Song.online)
            }
            guard !Task.isCancelled, token == ticket else { return }
            if rows.isEmpty && fallback.isEmpty {
                let home = Discovery()
                await home.refresh()
                guard !Task.isCancelled, token == ticket else { return }
                fallback = home.songs
            }
            let local = p.library.songs.filter { $0.remote == nil || p.music.downloads.contains($0.id) }.shuffled()
            let online = rows + fallback.shuffled()
            let candidates = p.music.scripts.contains(where:\.enabled) ? online + local : local + online
            var excluded = Set(seen)
            buffer = Array(candidates.filter { allowed($0) && excluded.insert($0.matchKey).inserted }.prefix(20))
            if buffer.isEmpty {
                seen = Array(seen.suffix(1))
                buffer = Array(candidates.filter { allowed($0) && !seen.contains($0.matchKey) }.prefix(20))
            }
            guard let choice = buffer.first else { p.message = "暂时没有合适的歌曲，请检查网络或调整屏蔽列表。"; return }
            buffer.removeFirst()
            start(choice,p)
        }
    }
}

struct RadioView:View {
    @Environment(Player.self) private var player
    let size:CGSize
    @Binding var wheel:Bool
    var body:some View {
        let radio = player.radio
        let song = radio.active ? player.selected:nil
        let wide = size.width >= 720
        let side = max(100,min(wide ? 360:280,size.width * (wide ? 0.36:0.65),size.height * (wide ? 0.6:0.36)))
        let layout = wide ? AnyLayout(HStackLayout(spacing:38)):AnyLayout(VStackLayout(spacing:20))
        layout {
            Cover(song:song,size:side,icon:"ic_roam")
                .onTapGesture { if song != nil { player.detail = true } else { radio.enter(player,initial:[]) } }
            VStack(alignment:wide ? .leading:.center,spacing:15) {
                let reason = song?.fields["recommendationReason"] as? String
                Text(radio.loading ? "正在计算推荐口味…" : reason ?? (radio.active ? "随心听模式 · 无限推荐":"点击立即开启随心听"))
                    .font(.caption).foregroundStyle(Color.accentColor).lineLimit(1).padding(.horizontal,12).frame(height:30).surface(Capsule())
                Text(song?.name ?? "随心听无线电台").font(.title.bold()).lineLimit(2)
                Text(song?.singer ?? "根据收藏、常听与相似歌单持续发现合拍好歌").foregroundStyle(.secondary).lineLimit(2)
                HStack(spacing:12) {
                    Ball(icon:song == nil ? "ic_play":"fullscreen",title:song == nil ? "立即开始播放":"打开播放页") {
                        if song == nil { radio.enter(player,initial:[]) } else { player.detail = true }
                    }
                    Ball(icon:"ic_next",title:"下一首") { radio.skip(player) }
                    Ball(icon:"ic_ipod",title:"iPod 转盘") {
                        if !radio.active { radio.enter(player,initial:[]) }
                        withAnimation(.spring(duration:0.36)) { wheel = true }
                    }
                    if let song {
                        Ball(icon:player.library.liked.contains(song.id) ? "ic_heart_fill":"ic_heart",title:"喜欢") { player.toggleLike(song.id) }
                        Ball(icon:"ic_dislike",title:"不感兴趣") { radio.hide(song,artist:false,player:player) }
                            .contextMenu { if !song.artists.isEmpty { Button("屏蔽歌手") { radio.hide(song,artist:true,player:player) } } }
                    }
                }
            }
        }.padding(wide ? 32:18).frame(maxWidth:1060)
            .background(.primary.opacity(0.06),in:.rect(cornerRadius:34))
            .transition(.offset(x:-28).combined(with:.opacity))
    }
}
