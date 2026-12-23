import SwiftUI

struct Rotation {
    private var last:Double?
    private var carry = 0.0
    private(set) var angle = 0.0
    private(set) var steps = 0
    mutating func sample(_ value:Double) {
        defer { last = value }
        guard let last else { return }
        let delta = atan2(sin(value-last),cos(value-last))
        angle += delta
        carry += delta*180 / .pi
        let ticks = Int(carry/12)
        steps += ticks
        carry -= Double(ticks*12)
    }
    var direction:Int { abs(steps) >= 3 ? (steps > 0 ? 1:-1):0 }
    func position(from initial:Double,duration:Double) -> Double {
        min(duration,max(0,initial+Double(steps)*2))
    }
}

struct DialView:View {
    @Environment(Player.self) private var player
    @Environment(\.colorScheme) private var scheme
    let close:()->Void
    private var locked:Bool { player.dialLocked }
    @State private var mode = 0
    @State private var rotation = Rotation()
    @State private var start:Double?
    @State private var id:String?
    @State private var rejected = false
    @State private var moved = false
    @GestureState private var tracking = false
    private var light:Bool { scheme == .light }
    private func reset() {
        start = nil; id = nil; moved = false; rejected = false; rotation = Rotation()
    }
    private func cancel() { reset(); rejected = tracking }
    private func change() { if !locked { cancel(); mode = (mode+1)%3 } }
    private var preview:Double {
        guard mode == 1, let start, tracking else { return player.elapsed }
        return rotation.position(from:start,duration:player.duration)
    }
    private var hint:String {
        if locked { return "已锁定" }
        if rotation.steps == 0 { return ["转动调音量 · 长按中键切换","转动快进快退 · 松手定位","逆转上一首 · 顺转下一首"][mode] }
        if mode == 0 { return "音量 \(Int((player.library.volume*100).rounded()))%" }
        if mode == 1 { return player.duration > 0 ? "定位到 " + clockText(preview):"等待歌曲加载" }
        return rotation.direction == 0 ? "再转一点切歌":rotation.direction > 0 ? "松手播放下一首":"松手播放上一首"
    }
    private func gesture(_ side:CGFloat,_ center:CGFloat) -> some Gesture {
        DragGesture(minimumDistance:0)
            .updating($tracking) { _,state,_ in state = true }
            .onChanged { v in
                guard !locked,!rejected, let current = player.selected else { return }
                let x = v.location.x-side/2, y = v.location.y-side/2
                if start == nil {
                    let radius = hypot(v.startLocation.x-side/2,v.startLocation.y-side/2)
                    guard radius >= center/2,radius <= side/2+3 else { rejected = true; return }
                    start = player.liveTime
                    id = current.id
                    rotation.sample(atan2(v.startLocation.y-side/2,v.startLocation.x-side/2))
                }
                guard hypot(x,y) >= center/2,id == current.id else { rejected = true; return }
                moved = moved || hypot(v.translation.width,v.translation.height) >= 7
                let before = rotation.steps
                rotation.sample(atan2(y,x))
                let delta = rotation.steps-before
                if delta != 0, mode == 0 {
                    player.setVolume(min(1,max(0,player.library.volume+Float(delta)*0.02)))
                }
            }.onEnded { v in
                defer { reset() }
                guard !locked,!rejected,let start,id == player.selected?.id,let song = player.selected else { return }
                if !moved && rotation.steps == 0 {
                    let x = v.location.x-side/2, y = v.location.y-side/2
                    let r = side/2-36
                    if hypot(x-r,y) <= 26 { player.step(1) }
                    else if hypot(x+r,y) <= 26 { player.step(-1) }
                    else if hypot(x,y+r) <= 26 { player.toggleLike(song.id) }
                    else if hypot(x,y-r) <= 26 { player.radio.hide(song,artist:false,player:player) }
                } else if mode == 2 {
                    if rotation.direction != 0 { player.step(rotation.direction) }
                } else {
                    if mode == 1 && rotation.steps != 0 { player.seek(rotation.position(from:start,duration:player.duration)) }
                    player.save()
                }
            }
    }
    private var display:some View {
        VStack(spacing:12) {
            HStack {
                Button("转盘 · " + ["音量","进度","切歌"][mode],action:change)
                    .buttonStyle(.plain).font(.system(size:11,weight:.bold)).foregroundStyle(scheme.accent)
                Spacer()
                Text(player.resolving ? "缓冲中…":player.playing ? "正在播放":"已暂停")
                    .font(.system(size:11,weight:.medium)).foregroundStyle(scheme.muted)
            }.frame(height:28)
            Divider()
            HStack(spacing:14) {
                Cover(song:player.selected,size:84,icon:"ic_roam",iconSize:30)
                VStack(alignment:.leading,spacing:4) {
                    Text(player.selected?.name ?? "随心听无线电台").font(.system(size:16,weight:.bold)).lineLimit(2)
                    Text(player.selected?.singer ?? "无限随机发现合拍好歌").font(.system(size:13)).foregroundStyle(scheme.muted)
                    Text(hint).font(.system(size:11)).foregroundStyle(scheme.accent).minimumScaleFactor(0.78)
                }.lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack(spacing:8) {
                Text(clockText(preview))
                Slider(value:Binding(get:{preview},set:player.seek),in:0...max(1,player.duration),onEditingChanged:{ if !$0 { player.save() } })
                    .accessibilityLabel("播放进度")
                Text(clockText(player.duration))
            }.font(.system(size:11)).monospacedDigit()
        }.padding(.horizontal,16).padding(.top,14).padding(.bottom,13)
            .background(Color(rgb:light ? 0xFCFDFF:0x0D111A),in:.rect(cornerRadius:20))
            .overlay { RoundedRectangle(cornerRadius:20).strokeBorder(.primary.opacity(0.14),lineWidth:1.4) }
            .disabled(locked)
    }
    private func wheel(side:CGFloat,center:CGFloat) -> some View {
        let r = side/2-36
        let liked = player.selected.map { player.library.liked.contains($0.id) } ?? false
        return ZStack {
            ZStack {
                Circle().fill(LinearGradient(colors:[Color(rgb:light ? 0xFFFFFF:0x2E3545),Color(rgb:light ? 0xE9EEF6:0x1B202B)],startPoint:.topLeading,endPoint:.bottomTrailing))
                Artwork(liked ? "ic_heart_fill":"ic_heart",22).offset(y:-r)
                Artwork("ic_next",22).offset(x:r)
                Artwork("ic_dislike",22).offset(y:r)
                Artwork("ic_previous",22).offset(x:-r)
            }.frame(width:side,height:side).contentShape(Circle()).gesture(gesture(side,center))
            Artwork(player.playing ? "ic_pause":"ic_play",28).foregroundStyle(Color(rgb:0x081018))
                .frame(width:center,height:center)
                .background(LinearGradient(colors:[scheme.accent,Color(rgb:0x52B8F5)],startPoint:.topLeading,endPoint:.bottomTrailing),in:Circle())
                .contentShape(Circle())
                .gesture(LongPressGesture(minimumDuration:0.48).exclusively(before:TapGesture()).onEnded { value in
                    guard !locked else { return }
                    switch value {
                    case .first: change()
                    case .second: if player.radio.active { player.toggle() } else { player.radio.enter(player,initial:[]) }
                    }
                }).accessibilityLabel("播放或暂停，长按切换模式")
        }
    }
    var body:some View {
        GeometryReader { bounds in
            let horizontal = bounds.size.width >= 700 && bounds.size.width > bounds.size.height
            let layout = horizontal ? AnyLayout(HStackLayout(spacing:28)):AnyLayout(VStackLayout(spacing:26))
            ZStack(alignment:.top) {
                LinearGradient(colors:light ? [Color(rgb:0xF4F6FA),Color(rgb:0xE4E9F2),Color(rgb:0xD5DCE8)]:[Color(rgb:0x202634),Color(rgb:0x0E1118),Color(rgb:0x07090E)],startPoint:.top,endPoint:.bottom)
                    .ignoresSafeArea()
                ScrollView {
                    layout {
                        display
                        wheel(side:horizontal ? 216:234,center:horizontal ? 78:84)
                    }.padding(.horizontal,horizontal ? 26:22).padding(.vertical,horizontal ? 22:24)
                        .frame(maxWidth:horizontal ? 760:400)
                        .background(LinearGradient(colors:[Color(rgb:light ? 0xF9FBFE:0x2C3240),Color(rgb:light ? 0xE4E9F2:0x181C26)],startPoint:.topLeading,endPoint:.bottomTrailing),in:.rect(cornerRadius:34))
                        .frame(maxWidth:.infinity,minHeight:max(0,bounds.size.height-68))
                        .padding(.horizontal,20)
                }.scrollIndicators(.never).padding(.top,52).padding(.bottom,16)
                HStack {
                    Ball(icon:"ic_back",title:"退出极简模式",action:close).disabled(locked).opacity(locked ? 0.42:1)
                    Spacer()
                    Ball(icon:locked ? "ic_lock":"ic_unlock",title:locked ? "解锁":"锁定") { cancel(); player.dialLocked.toggle() }
                }.padding(.horizontal,bounds.size.width >= 700 ? 32:20).padding(.top,6)
            }
        }.onChange(of:tracking) { _,active in if !active { reset() } }
            .onChange(of:player.library.current) { _,_ in cancel() }
            .onDisappear { player.dialLocked = false }
            .onExitPanel { if !locked { close() } }
    }
}
