#if os(macOS)
import SwiftUI

struct AppAction:Identifiable {
    let id:String
    let name:String
    let detail:String
    let key:String
    static let all:[Self] = [
        Self(id:"playPause",name:"播放 / 暂停",detail:"切换当前音乐播放状态",key:"Space"),
        Self(id:"prevTrack",name:"上一首",detail:"切换到播放队列上一曲",key:"Ctrl+Left"),
        Self(id:"nextTrack",name:"下一首",detail:"切换到播放队列下一曲",key:"Ctrl+Right"),
        Self(id:"volUp",name:"调高音量",detail:"将播放音量提高 5%",key:"Alt+Up"),
        Self(id:"volDown",name:"调低音量",detail:"将播放音量降低 5%",key:"Alt+Down"),
        Self(id:"mute",name:"静音 / 取消静音",detail:"快速静音或恢复播放音量",key:"Alt+M"),
        Self(id:"toggleLike",name:"收藏 / 取消收藏",detail:"收藏或取消收藏当前歌曲",key:"Ctrl+L"),
        Self(id:"openDetail",name:"展开 / 收起播放页",detail:"在播放详情舞台与主页间切换",key:"Ctrl+D"),
        Self(id:"toggleImmersive",name:"切换沉浸模式",detail:"播放页隐藏或恢复控件（全屏纯享）",key:"F11"),
        Self(id:"openSearch",name:"快速搜索",detail:"打开全平台聚合搜索栏",key:"Ctrl+F"),
        Self(id:"toggleDesktopLyrics",name:"桌面歌词开关",detail:"Mac 悬浮桌面歌词显隐",key:"Ctrl+Shift+L"),
        Self(id:"lockDesktopLyrics",name:"锁定 / 解锁桌面歌词",detail:"切换Mac 桌面歌词鼠标穿透锁定",key:"Ctrl+Shift+K"),
        Self(id:"toggleWallpaper",name:"壁纸模式开关",detail:"开启或退出Mac 独立壁纸舞台",key:"Ctrl+Shift+W"),
        Self(id:"cycleMode",name:"切换播放顺序",detail:"在列表循环 / 单曲 / 随机 / 顺序间切换",key:"Ctrl+R"),
    ]
}

@Observable @MainActor final class AppKeys {
    private let defaults:UserDefaults
    private var mapping:[String:String]
    var enabled:Bool { didSet { defaults.set(!enabled,forKey:"lx.keys.off") } }
    var editing:String?
    var conflict:String?
    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        mapping = defaults.dictionary(forKey:"lx.keys") as? [String:String] ?? [:]
        enabled = !defaults.bool(forKey:"lx.keys.off")
    }
    func key(_ action:AppAction) -> String { mapping[action.id] ?? action.key }
    func assign(_ input:String) {
        guard let id = editing else { return }
        if input == "Esc" { cancel(); return }
        let combo = input == "Backspace" ? "":input
        if !combo.isEmpty,let duplicate = AppAction.all.first(where:{ $0.id != id && key($0) == combo }) {
            conflict = "键位「\(combo)」已被「\(duplicate.name)」占用，请换其他按键"
            return
        }
        mapping[id] = combo
        defaults.set(mapping,forKey:"lx.keys")
        cancel()
    }
    func cancel() { editing = nil; conflict = nil }
    func reset() { cancel(); mapping = [:]; defaults.removeObject(forKey:"lx.keys") }
    static func combo(_ event:NSEvent) -> String? {
        let flags = event.modifierFlags
        var names:[String] = []
        if flags.contains(.control) { names.append("Ctrl") }
        if flags.contains(.option) { names.append("Alt") }
        if flags.contains(.shift) { names.append("Shift") }
        if flags.contains(.command) { names.append("Cmd") }
        let special:[UInt16:String] = [49:"Space",123:"Left",124:"Right",125:"Down",126:"Up",53:"Esc",51:"Backspace",36:"Return",122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",101:"F9",109:"F10",103:"F11",111:"F12"]
        if let value = special[event.keyCode] { names.append(value) }
        else if let value = event.charactersIgnoringModifiers?.uppercased(),value.count == 1,
                let char = value.first,char.isASCII && (char.isLetter || char.isNumber || "-=,./".contains(char)) {
            names.append(value)
        } else { return nil }
        return names.joined(separator:"+")
    }
}

struct KeyCommands:NSViewRepresentable {
    let keys:AppKeys
    let active:Bool
    let perform:(String)->Void
    final class CommandsView:NSView {
        var handler:((NSEvent)->Bool)?
        override func hitTest(_ point:NSPoint) -> NSView? { nil }
        override func performKeyEquivalent(with event:NSEvent) -> Bool {
            guard let w = window, event.window === w,w.isKeyWindow,w.attachedSheet == nil,
                  !(w.firstResponder is NSTextView),!isHiddenOrHasHiddenAncestor else { return false }
            return handler?(event) ?? false
        }
    }
    func makeNSView(context:Context) -> CommandsView { CommandsView() }
    func updateNSView(_ view:CommandsView,context:Context) {
        view.handler = { event in
            guard active, let key = AppKeys.combo(event) else { return false }
            if keys.editing != nil { if !event.isARepeat { keys.assign(key) }; return true }
            guard keys.enabled,let hit = AppAction.all.first(where:{ keys.key($0) == key }) else { return false }
            if !event.isARepeat || hit.id == "volUp" || hit.id == "volDown" { perform(hit.id) }
            return true
        }
    }
}

struct KeyPreferences:View {
    @Environment(Player.self) var player
    private func copy(_ title:String,_ detail:String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title).font(.system(size:16))
            Text(detail).font(.system(size:12)).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        @Bindable var keys = player.keys
        VStack(alignment:.leading,spacing:10) {
            Text("键盘快捷键（Mac）").font(.system(size:14,weight:.medium)).foregroundStyle(.secondary).padding(.leading,4)
            VStack(spacing:1) {
                HStack(spacing:12) {
                    copy("启用键盘快捷键","关闭后暂停响应窗口内快捷键，输入搜索框时自动避让")
                    Toggle("启用键盘快捷键",isOn:$keys.enabled).labelsHidden()
                }.padding(18)
                HStack(spacing:12) {
                    copy("自定义按键","点击右侧按键胶囊后直接按下新的组合键，按 Esc 取消，按 Backspace 清空")
                    Button("恢复默认") { keys.reset() }.roundSourceAction()
                }.padding(18)
                if let error = keys.conflict { Text(error).foregroundStyle(.red).padding(.horizontal,18) }
                ForEach(AppAction.all) { item in
                    HStack(spacing:8) {
                        copy(item.name,item.detail)
                        let key = keys.key(item)
                        Button(keys.editing == item.id ? "请按键…":key.isEmpty ? "未设置":key) {
                            keys.conflict = nil
                            keys.editing = item.id
                        }.roundSourceAction()
                    }.padding(.horizontal,18).padding(.vertical,12)
                }
            }.background(.primary.opacity(0.05),in:.rect(cornerRadius:20))
        }.onDisappear { keys.cancel() }
    }
}
#endif
