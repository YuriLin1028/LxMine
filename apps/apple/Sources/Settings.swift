import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, Identifiable {
    case accounts = "音乐平台账号", sources = "音源", playback = "播放与音效", appearance = "外观与背景", lyrics = "歌词设置"
    case general = "通用与交互", about = "关于 LxMine", downloads = "下载管理", sync = "局域网同步"
    #if os(macOS)
    case shortcuts = "快捷键管理"
    #endif
    var id: String { rawValue }
}

struct SettingsView: View {
    @Environment(Player.self) private var player
    let current: SettingsPage?
    let open: (SettingsPage) -> Void
    @AppStorage("lx.color") var color = "跟随系统"
    @AppStorage("lx.mode") var mode = "off"
    @AppStorage("lx.lyricScale") var scale = 1.0
    @AppStorage("lx.lyricOffset") var offset = 0.0
    @AppStorage("lx.spacing") var spacing = 1.0
    @AppStorage("lx.hideTranslation") var hideTranslation = false
    @AppStorage("lx.showRoma") var roma = false
    @AppStorage("lx.desktop") var desktop = false
    @AppStorage("lx.lock") var lock = false
    @AppStorage("lx.fontSize") var font = 30.0
    @AppStorage("lx.lineCount") var count = 2
    @AppStorage("lx.ink") var ink = "白色"
    @AppStorage("lx.wallpaper") var wallpaper = false
    @AppStorage("lx.hiddenSections") private var hiddenSections = ""
    @Environment(\.openMusicPanel) private var present
    @Environment(FileSelection.self) private var files

    private func entry(_ target:SettingsPage,_ note:String,title:String? = nil,label:String = "›") -> some View {
        Button { open(target) } label: {
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:5) {
                    Text(title ?? target.rawValue).font(.system(size:16)).lineLimit(2)
                    Text(note).font(.system(size:12)).foregroundStyle(.secondary).lineLimit(3)
                }.frame(maxWidth:.infinity,alignment:.leading)
                Text(label).font(.system(size:14)).foregroundStyle(.secondary).lineLimit(1)
            }.padding(18).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func info(_ title:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.system(size:16))
            if title == "GitHub 项目地址",let url = URL(string:value) {
                Link(value,destination:url).font(.system(size:14)).lineLimit(1).minimumScaleFactor(0.7)
            } else {
                Text(value).font(.system(size:14)).lineSpacing(5).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(18)
    }
    private func section<Content: View>(_ title:String, @ViewBuilder _ content:()->Content) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text(title).font(.system(size:14,weight:.medium)).foregroundStyle(.secondary).padding(.leading,4)
            VStack(alignment:.leading,spacing:current == nil ? 1:10) { content() }
                .padding(current == nil ? 0:16).frame(maxWidth:.infinity,alignment:.leading)
                .background(.primary.opacity(0.05),in:.rect(cornerRadius:20))
        }
    }
    private var modeLabel: String { Assets.modes.first { $0.id == mode }?.label ?? "关闭动效" }
    private var main: some View {
        Group {
            section("账号与音源") {
                entry(.accounts,"华为音乐、QQ 音乐、网易云音乐、酷狗音乐、酷我音乐")
                entry(.sources,"\(player.music.scripts.count) 个音源 · 当前使用",title:player.music.active?.name ?? "未添加音源")
            }
            section("个性化与播放") {
                entry(.playback,player.library.mode.rawValue+" · "+player.effects.summary)
                entry(.appearance,color+" · "+modeLabel)
                entry(.lyrics,"字号 \(Int(scale * 100))% · 偏移 \(Int(offset)) 毫秒")
            }
            section("系统与互联") {
                entry(.downloads,"\(player.music.downloads.count) 首已完成",label:"查看")
                entry(.sync,"设备信任圈 · 跨设备接续播放")
                #if os(macOS)
                entry(.general,"启动行为、推荐刷新与桌面歌词")
                entry(.shortcuts,player.keys.enabled ? "已启用 PC 键盘快捷键，点击自定义键位":"快捷键已关闭")
                #else
                entry(.general,"启动行为、推荐刷新与不感兴趣管理")
                #endif
            }
            section("关于") { entry(.about,"软件介绍与开发者信息",title:"LxMine",label:version) }
        }
    }

    private var version:String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4.3" }
    private func chooseLyrics() {
        guard let song = player.selected else { return }
        files.pick(.lyrics) { urls in
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                try player.disk.writeLyric(url,id:song.id)
                if song.id == player.selected?.id { reload() }
            } catch { player.message = "无法读取歌词，请选择带时间标签的 UTF-8 歌词文件。" }
        }
    }
    private var qualitySettings:some View {
        section("分源音质设置") {
            ForEach(player.music.scripts) { item in
                HStack {
                    Text(item.name).font(.system(size:16))
                    Spacer()
                    ActionIcon(icon:"refresh",title:"刷新音质") {
                        Task {
                            do { try await player.music.refreshCapabilities(item) }
                            catch { player.message = "无法读取该音源声明的音质，请检查音源和网络。" }
                        }
                    }.disabled(!item.enabled)
                }
                if item.enabled {
                    ForEach(Platform.allCases) { platform in
                        if let levels = item.capabilities?[platform.id], !levels.isEmpty {
                            Picker(platform.label,selection:Binding(get:{item.quality(platform.id)},set:{ value in
                                do { try player.music.preference(item.id,platform:platform.id,quality:value) }
                                catch { player.message = "无法保存音质，请刷新当前音源。" }
                            })) {
                                ForEach(levels,id:\.self) { Text(ScriptSource.labels[$0] ?? $0).tag($0) }
                            }
                        }
                    }
                }
            }
        }
    }
    private var lyricSettings: some View {
        section("歌词显示") {
            Toggle("显示翻译",isOn:Binding(get:{!hideTranslation},set:{hideTranslation = !$0; reload()}))
            Toggle("显示罗马音",isOn:Binding(get:{roma},set:{roma = $0; reload()}))
            Text("歌词大小 \(Int(scale*100))%")
            Slider(value:$scale,in:0.65...1.8,step:0.05)
            Text("行距 \(Int(spacing*100))%")
            Slider(value:$spacing,in:0.85...1.8,step:0.05)
            Text("偏移 \(Int(offset)) 毫秒")
            Slider(value:$offset,in:-5000...5000,step:50)
            Button("为当前歌曲导入歌词") { chooseLyrics() }.disabled(player.selected == nil)
            Button("恢复默认") { scale = 1; spacing = 1; offset = 0 }
        }
    }
    private func reload() { if let song = player.selected { player.loadLyrics(song) } }
    @ViewBuilder private var details: some View {
        switch current {
        case nil: main
        case .accounts: EmptyView() // Pinned platform selection lives in RootView.
        case .sources: SourcesView()
        case .appearance:
            section("外观与背景") {
                Picker("主题",selection:$color) { ForEach(["跟随系统","浅色","深色"],id:\.self) { Text($0).tag($0) } }
                Picker("选择动效",selection:$mode) { ForEach(Assets.modes) { Text($0.label).tag($0.id) } }
                #if os(macOS)
                Toggle("壁纸模式",isOn:$wallpaper)
                #endif
            }
        case .sync: SyncView()
        case .lyrics: lyricSettings
        case .general:
            section("首页板块显示") {
                ForEach(Home.groups,id:\.0) { key,name in
                    Toggle(name,isOn:Binding(get:{ !hiddenSections.split(separator:",").contains(Substring(key)) },set:{ visible in
                        var hidden = Set(hiddenSections.split(separator:",").map(String.init))
                        if visible { hidden.remove(key) } else { hidden.insert(key) }
                        hiddenSections = hidden.sorted().joined(separator:",")
                    }))
                }
            }
            section("屏蔽歌手") {
                ForEach(player.radio.artists,id:\.self) { name in
                    HStack {
                        Text(name)
                        Spacer()
                        Button("取消屏蔽") { player.radio.artists.removeAll { $0 == name }; player.radio.persist() }
                    }
                }
                Button("清空不感兴趣列表") { player.radio.dislikes = []; player.radio.persist() }
                    .disabled(player.radio.dislikes.isEmpty)
            }
            #if os(macOS)
            section("桌面歌词") {
                Toggle("桌面歌词",isOn:$desktop)
                Toggle("锁定并穿透",isOn:$lock)
                Picker("行数",selection:$count) { ForEach(1...4,id:\.self) { Text("\($0) 行").tag($0) } }
                Picker("颜色",selection:$ink) { ForEach(["白色","天蓝","粉色","黄色"],id:\.self) { Text($0).tag($0) } }
                Text("字号 \(Int(font))")
                Slider(value:$font,in:16...72,step:1)
            }
            #endif
        case .playback:
            if !player.music.scripts.isEmpty { qualitySettings }
            section("播放选项") {
                Button { present(.effects) } label: {
                    HStack { Text("音效"); Spacer(); Text(player.effects.summary); Text("›") }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Toggle("启动时继续播放上次内容",isOn:Binding(get:{player.library.resume},set:{player.setResume($0)}))
                #if os(macOS)
                HStack {
                    Text("播放音量")
                    Slider(value:Binding(get:{player.library.volume},set:player.setVolume),in:0...1,onEditingChanged:{ if !$0 { player.save() } })
                    Text("\(Int((player.library.volume*100).rounded()))%").monospacedDigit()
                }
                #endif
                Picker("播放模式",selection:Binding(get:{player.library.mode},set:player.setMode)) {
                    ForEach(PlayMode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
            }
        #if os(macOS)
        case .shortcuts: KeyPreferences()
        #endif
        case .about:
            VStack(spacing:1) {
                info("LxMine","LxMine 是一款跨设备音乐播放器，支持 Windows、Android 和 HarmonyOS。你可以在同一个曲库里管理本地音乐，以及来自华为音乐、QQ 音乐、网易云音乐、酷狗音乐和酷我音乐的收藏与歌单。\n\n在几个平台收藏了同一首歌？你可以把重复的收藏合并起来，选择常用的平台播放。录音室版和现场版各有味道，也可以分开保留，随时切换。\n\n听到喜欢的那一句，点一下歌词就能重听。你可以安静地看逐字歌词，也可以打开随音乐变化的 3D 舞台。电脑和手机连在同一局域网时，轻点手机上的接续提示，就能从电脑刚刚播到的地方继续听。")
                info("开发者","咩霸01")
                info("GitHub 项目地址","https://github.com/YuriLin1028/LxMine")
                info("QQ 群","569560804")
                info("抖音","@咩霸01")
                info("抖音号","mieba01")
            }.background(.primary.opacity(0.05),in:.rect(cornerRadius:20))
        default: EmptyView()
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:22) { details }
            .toggleStyle(.switch)
    }
}
