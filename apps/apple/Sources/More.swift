import SwiftUI

@MainActor @Observable final class SleepTimer {
    static let presets = [0,-1,10,30,45,60,90]
    private(set) var minutes = 0
    private var end: Date?
    private var task:Task<Void,Never>?
    var finishSong = UserDefaults.standard.bool(forKey:"lx.sleepFinish") {
        didSet { UserDefaults.standard.set(finishSong,forKey:"lx.sleepFinish") }
    }
    func label(_ value:Int) -> String {
        switch value { case 0:"关闭"; case -1:"本首播完"; default:"\(value) 分钟" }
    }
    func status(at date:Date) -> String {
        if minutes == -1 { return "将在本首歌曲播放完成后自动暂停" }
        guard let end else { return "当前未开启定时关闭" }
        return "倒计时剩余：" + clockText(max(0,end.timeIntervalSince(date)))
    }
    func schedule(_ value:Int,player:Player) {
        guard Self.presets.contains(value) else { return }
        task?.cancel()
        minutes = value
        end = nil
        guard minutes > 0 else { task = nil; return }
        let seconds = value*60
        end = Date().addingTimeInterval(Double(seconds))
        task = Task { [weak player,weak self] in
            do { try await Task.sleep(for:.seconds(seconds)) } catch { return }
            guard let self,let player else { return }
            self.expire(player)
        }
    }
    func expire(_ player:Player) {
        guard minutes > 0 else { return }
        if finishSong && player.playing { schedule(-1,player:player) }
        else { schedule(0,player:player); player.pause() }
    }
}

struct TimerPanel:View {
    @Environment(Player.self) var player
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        @Bindable var timer = player.sleep
        VStack(alignment:.leading,spacing:14) {
            TimelineView(.periodic(from:.now,by:1)) { time in
                Text(timer.status(at:time.date)).font(.system(size:12))
                    .foregroundStyle(timer.minutes == 0 ? scheme.muted:scheme.accent)
            }
            WrapLayout {
                ForEach(SleepTimer.presets,id:\.self) { value in
                    let active = timer.minutes == value
                    Button {
                        timer.schedule(value,player:player)
                    } label: {
                        Text(timer.label(value)).font(.system(size:13,weight:active ? .medium:.regular))
                            .foregroundStyle(active ? Color(rgb:0x081018):scheme.playbackInk)
                            .padding(.horizontal,14).frame(height:34)
                            .background(active ? scheme.accent:.primary.opacity(0.08),in:Capsule())
                    }.buttonStyle(.plain)
                }
            }
            Toggle(isOn:$timer.finishSong) {
                VStack(alignment:.leading,spacing:3) {
                    Text("倒计时结束后播完整首").font(.system(size:14))
                    Text("开启后等待当前歌曲自然播放完毕再暂停").font(.system(size:11)).foregroundStyle(scheme.muted)
                }
            }.toggleStyle(.switch)
        }
    }
}

struct MorePanel:View {
    @Environment(\.relatedMusic) private var related
    @Environment(Player.self) var player
    @Environment(\.colorScheme) private var scheme
    let push:(Panel)->Void
    let close:()->Void
    private func row(_ icon:String,_ title:String,_ subtitle:String = "",trailing:String = "",action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack(spacing:14) {
                Artwork(icon)
                VStack(alignment:.leading,spacing:3) {
                    Text(title).font(.system(size:15,weight:.medium)).foregroundStyle(icon == "ic_heart_fill" ? Color(rgb:0xFF4D5A):scheme.playbackInk)
                    if !subtitle.isEmpty { Text(subtitle).font(.system(size:11)).foregroundStyle(scheme.muted) }
                }.lineLimit(1)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing).font(.system(size:12)).foregroundStyle(scheme.muted).lineLimit(1)
                    Text("›").foregroundStyle(scheme.muted)
                }
            }.padding(.horizontal,14).padding(.vertical,13).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func details(_ song:Song) -> some View {
        let liked = player.library.liked.contains(song.id)
        return Group {
            HStack(spacing:12) {
                Cover(song:song,size:46)
                VStack(alignment:.leading,spacing:3) {
                    Text(song.name).font(.system(size:15,weight:.medium))
                    Text(song.singer+(song.albumName.isEmpty ? "":" · "+song.albumName)).font(.system(size:12)).foregroundStyle(scheme.muted)
                }.lineLimit(1)
                Spacer()
            }.padding(.horizontal,10).padding(.top,4).padding(.bottom,10)
            VStack(spacing:2) {
            row("ic_plus","添加至歌单") { push(.add([song.id])) }
            if song.remote != nil {
                row("ic_switch_platform","切换歌曲平台","搜索并切换到其他平台的同名高音质版本") { push(.platform(song,nil)) }
            }
            row("ic_comment_official","评论") { push(.comments(song)) }
            row(liked ? "ic_heart_fill":"ic_heart",liked ? "已收藏":"收藏") { player.toggleLike(song.id) }
            row("ic_download","下载歌曲",song.remote == nil ? "当前已是本地音频":"按当前音质下载保存") { player.download(song) }
                .disabled(song.remote == nil || player.music.downloads.contains(song.id))
            TrackQuality(song:song)
            row("ic_sparkle","音效","16 种风格预设 · 5 段均衡器 · 空间环绕与混响",trailing:player.effects.summary) { push(.effects) }
            if let artist = song.artists.first {
                row("ic_search","查看艺人："+artist) { related(song,"artist") }
            }
            if !song.albumName.isEmpty {
                row("ic_library","查看专辑："+song.albumName) { related(song,"album") }
            }
            row("ic_close","不感兴趣","减少相似推荐并立即切至下一首") {
                let wasRadio = player.radio.active
                player.radio.hide(song,artist:false,player:player)
                if !wasRadio { player.step(1) }
                close()
            }
            if let artist = song.artists.first {
                row("ic_close","屏蔽歌手：" + artist,"推荐与随心听不再出现该歌手的作品") {
                    player.radio.hide(song,artist:true,player:player)
                    close()
                }
            }
            row("ic_sparkle","相似歌曲","发现与当前曲目同风格的好歌") { related(song,"similar") }
            row("ic_repeat","定时关闭",trailing:player.sleep.label(player.sleep.minutes)) { push(.timer) }
            }.background(.primary.opacity(0.055),in:.rect(cornerRadius:20))
        }
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:2) {
                if let song = player.selected { details(song) }
                else { row("ic_repeat","定时关闭",trailing:player.sleep.label(player.sleep.minutes)) { push(.timer) } }
                #if os(macOS)
                HStack {
                    Text("音量").font(.system(size:13,weight:.medium))
                    Slider(value:Binding(get:{player.library.volume},set:player.setVolume),in:0...1,onEditingChanged:{ if !$0 { player.save() } })
                        .accessibilityLabel("音量")
                    Text("\(Int((player.library.volume*100).rounded()))%").font(.system(size:12)).foregroundStyle(scheme.accent).frame(width:36)
                    ActionIcon(icon:"refresh",title:"重置音量") { player.setVolume(1); player.save() }
                }.padding(.horizontal,14)
                #endif
            }
        }.scrollIndicators(.never)
    }
}
