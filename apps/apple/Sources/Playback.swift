import SwiftUI

struct PlaybackDock: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openMusicPanel) private var present
    @Environment(Player.self) private var player
    let m: DockMetrics
    let queue: () -> Void
    let search: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction:Transaction(animation:NavigationSpring.velocity))
    private var contact:CGSize?
    private var thin:Bool { m.desktop ? !m.split && !m.detail:m.barHeight == 44 }
    private var icon:CGFloat { m.desktop ? (thin ? 18:21):20 }
    private var unavailable:Bool { player.selected == nil || player.resolving }
    private var controls:some View {
        HStack(spacing:m.gap) {
            ActionIcon(icon:player.library.mode.icon,title:"播放顺序 · " + player.library.mode.rawValue,size:m.side,artworkSize:icon) {
                let all = PlayMode.allCases
                let index = all.firstIndex(of:player.library.mode) ?? 0
                player.setMode(all[(index+1)%all.count])
            }
            ActionIcon(icon:"ic_previous",title:"上一首",size:m.side,artworkSize:icon) { player.step(-1) }.disabled(unavailable)
            ActionIcon(icon:player.playing ? "ic_pause":"ic_play",title:player.playing ? "暂停":"播放",size:m.play,artworkSize:m.desktop ? 24:20) { player.toggle() }.disabled(unavailable)
            ActionIcon(icon:"ic_next",title:"下一首",size:m.side,artworkSize:icon) { player.step(1) }.disabled(unavailable)
            ActionIcon(icon:"ic_queue",title:"播放队列",size:m.side,artworkSize:icon,action:queue)
            ActionIcon(icon:"ic_more",title:"更多播放操作",size:m.side,artworkSize:icon) { present(.more) }
        }
    }
    private var metadata:some View {
        Button {
            if player.selected == nil { search() } else { withAnimation(.spring(duration:0.42)) { player.detail = true } }
        } label: {
            HStack(spacing:m.desktop ? (thin ? 6:12):m.barWidth < 305 ? 2:4) {
                ZStack {
                    if let song = player.selected { Cover(song:song,size:m.cover-(m.desktop ? 6:8)).clipShape(Circle()) }
                    else { Artwork("ic_music",16) }
                    Circle().strokeBorder(scheme == .dark ? Color.white.opacity(0.33):.black.opacity(0.2),lineWidth:3)
                    Circle().inset(by:1.5).trim(from:0,to:min(1,player.elapsed/max(player.duration,1)))
                        .stroke(scheme.accent,lineWidth:3).rotationEffect(.degrees(-90))
                }.frame(width:m.cover,height:m.cover)
                VStack(alignment:.leading,spacing:2) {
                    Text(player.selected?.name ?? "尚未播放").font(.system(size:m.desktop && !thin ? 14:13,weight:.medium))
                    Text(player.resolving ? "正在准备…":player.selected?.singer ?? "选择歌曲，开始聆听")
                        .font(.system(size:m.desktop ? 11:10)).foregroundStyle(scheme.muted)
                }.lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth:.infinity,alignment:.leading)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(scheme.playbackInk)
    }
    var body: some View {
        let press = PlaybackPress(size:.init(width:m.barWidth,height:m.barHeight),
                                  translation:reduceMotion ? nil:contact)
        VStack(spacing:0) {
            if player.detail {
                HStack(spacing:10) {
                    Text(clockText(player.elapsed)).frame(width:38)
                    Slider(value:Binding(get:{player.elapsed},set:player.seek), in:0...max(1,player.duration),
                           onEditingChanged:{ if !$0 { player.save() } }).accessibilityLabel("播放进度")
                    Text(clockText(player.duration)).frame(width:38)
                }.frame(height:34).monospacedDigit().font(.system(size:11,weight:.medium))
            }
            HStack(spacing:m.desktop ? 6:m.barWidth < 305 ? 2:4) {
                metadata
                controls.fixedSize()
            }.padding(.leading,m.desktop ? (thin ? 4:6):m.barWidth < 305 ? 4:6)
                .padding(.trailing,m.desktop ? (thin ? 8:14):m.barWidth < 305 ? 4:6)
                .frame(width:m.barWidth,height:m.barHeight).contentShape(Capsule()).dockGlass()
                .scaleEffect(x:press.scale.width,y:press.scale.height)
                .offset(press.offset)
                .animation(NavigationSpring.velocity,value:contact != nil)
                .simultaneousGesture(DragGesture(minimumDistance:0,coordinateSpace:.global)
                    .updating($contact) { value,state,_ in state = value.translation })
        }.frame(width:m.barWidth)
    }
}

// Keep the presets at the first level. Each native menu item reflects the
// same stored selection and clicking the selected row leaves it selected.
struct EffectMenu:View {
    @Binding var mode:String
    var body:some View {
        Menu {
            ForEach(Assets.modes) { item in
                Toggle(item.label,isOn:Binding(get:{ mode == item.id },set:{ _ in mode = item.id }))
            }
        } label: {
            Artwork("ic_style_wand").frame(width:38,height:38).contentShape(Circle())
        }
        .menuOrder(.fixed).menuIndicator(.hidden).roundButton(38).accessibilityLabel("选择动效")
    }
}

struct PlayerDetail: View {
    @Environment(Player.self) private var player
    @AppStorage("lx.mode") private var mode = "off"
    let song: Song
    let size: CGSize
    @Binding var immersive: Bool
    var body: some View {
        ZStack {
            if mode != "off" || !player.lines.isEmpty {
                Stage(song:song,immersive:immersive).ignoresSafeArea()
            } else {
                let landscape = size.width > size.height
                let side = max(60,min(390,size.width * (landscape ? 0.38 : 0.74),size.height - (landscape ? 200:300)))
                let layout = landscape ? AnyLayout(HStackLayout(spacing:32)) : AnyLayout(VStackLayout(spacing:24))
                layout {
                    Cover(song:song,size:side)
                    VStack(spacing:6) {
                        Text(song.name).font(.title2.bold()).lineLimit(2).multilineTextAlignment(.center)
                        Text(song.singer).foregroundStyle(.secondary).lineLimit(1)
                    }
                }.padding(.horizontal,24).padding(.bottom,45)
            }
            if !immersive {
                HStack {
                    Ball(icon:"ic_back",title:"返回") { withAnimation(.spring(duration:0.4)) { player.detail = false } }
                    if player.radio.active {
                        HStack(spacing:6) {
                            Circle().fill(Color.accentColor).frame(width:7,height:7)
                            if size.width >= 332 { Text(size.width < 364 ? "随心听":"随心听模式").font(.caption) }
                        }.padding(.horizontal,10).frame(height:32).surface(Capsule()).accessibilityLabel("随心听模式")
                    }
                    Spacer()
                    EffectMenu(mode:$mode)
                    Ball(icon:"fullscreen",title:"沉浸模式") { withAnimation { immersive = true } }
                }.padding(.top,6).padding(.horizontal,size.width >= 620 ? 32:20)
                    .frame(maxHeight:.infinity,alignment:.top)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
            .simultaneousGesture(MagnifyGesture().onEnded { v in
                if v.magnification > 1.1 || v.magnification < 0.9 { withAnimation { immersive = v.magnification > 1 } }
            })
            .overlay { if immersive { Color.clear.contentShape(Rectangle()).onTapGesture { withAnimation { immersive = false } } } }
    }
}
