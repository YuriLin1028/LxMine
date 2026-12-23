#if os(macOS)
import SwiftUI
import AppKit

private struct FloatingLines: View {
    @Environment(Player.self) private var player
    @AppStorage("lx.fontSize") private var size = 30.0
    @AppStorage("lx.lineCount") private var count = 2
    @AppStorage("lx.ink") private var ink = "白色"
    @AppStorage("lx.lyricOffset") private var offset = 0.0
    @AppStorage("lx.lock") private var locked = false
    private var color:Color { ["天蓝":Color.cyan,"粉色":.pink,"黄色":.yellow][ink] ?? .white }
    var body: some View {
        TimelineView(.periodic(from:.now,by:player.playing ? 0.2:1)) { _ in
            let ms = Int(player.liveTime*1000 + offset)
            let index = Lyrics.index(player.lines,at:ms)
            VStack(spacing:5) {
                if let index {
                    ForEach(index..<min(player.lines.count,index+count),id:\.self) { i in
                        Text(player.lines[i].text).foregroundStyle(i == index ? color:.white.opacity(0.8))
                    }
                } else { Text(player.selected?.name ?? "尚未播放").foregroundStyle(color) }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).lineLimit(1).minimumScaleFactor(0.6)
                .font(.system(size:size,weight:.bold)).shadow(color:.black,radius:3)
                .background(.black.opacity(locked ? 0:0.32),in:.rect(cornerRadius:18))
        }
    }
}
@MainActor final class DesktopWindows {
    static let shared = DesktopWindows()
    private var floating:NSPanel?
    private var wall:NSWindow?
    private var lastID: String?
    func update(_ p: Player, lyrics:Bool, lock:Bool, wallpaper:Bool) {
        if lyrics && floating == nil {
            let rect = NSScreen.main?.visibleFrame ?? .zero
            let panel = NSPanel(contentRect:NSRect(x:rect.midX-340,y:rect.minY+60,width:680,height:140),
                                styleMask:[.nonactivatingPanel,.borderless,.resizable],backing:.buffered,defer:false)
            panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
            panel.hidesOnDeactivate = false; panel.isMovableByWindowBackground = true
            panel.level = .floating; panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            panel.minSize = NSSize(width:180,height:50)
            panel.contentView = NSHostingView(rootView:FloatingLines().environment(p))
            panel.setFrameAutosaveName("LxMine.floating")
            panel.orderFrontRegardless()
            floating = panel
        }
        floating?.ignoresMouseEvents = lock
        if !lyrics { floating?.orderOut(nil); floating = nil }
        guard wallpaper, let song = p.selected, let frame = NSScreen.main?.frame else {
            wall?.orderOut(nil); wall = nil; lastID = nil; return
        }
        if wall == nil {
            let w = NSWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
            w.level = NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.desktopWindow))+1)
            w.collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle]
            w.ignoresMouseEvents = true
            wall = w
        }
        if lastID != song.id {
            lastID = song.id
            wall?.contentView = NSHostingView(rootView:Stage(song:song,immersive:true).environment(p))
            wall?.orderFrontRegardless()
        }
    }
}
#endif
