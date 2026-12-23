import SwiftUI
import UniformTypeIdentifiers
enum MainTab: String, CaseIterable {
    case home = "首页", roam = "随心听", library = "曲库", settings = "设置"
    var symbol: String {
        switch self { case .home:"ic_home"; case .roam:"ic_roam"; case .library:"ic_library"; case .settings:"ic_settings" }
    }
}

struct MainDock: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(Player.self) var player
    let tab: MainTab
    let size:CGSize
    let secondary:Bool
    let switchTo: (MainTab)->Void
    let queue: ()->Void
    let search: ()->Void
    @Binding var compact: Bool
    private var motion:Animation {
        #if os(macOS)
        .timingCurve(0.2,1.16,0.3,1,duration:0.46)
        #else
        .spring(duration:0.46,bounce:0.14)
        #endif
    }
    var body:some View {
        let m = DockMetrics(size:size,secondary:secondary,detail:player.detail,compact:compact)
        ZStack(alignment:.topLeading) {
            PlaybackDock(m:m,queue:queue,search:search).offset(x:m.barX)
            LiquidNavigation(tab:tab,width:m.expanded,switchTo:switchTo,
                fold:m.collapsed ? 1:0,ball:m.ball,expand:{ compact = false })
                .offset(x:m.navX,y:m.navY+(m.centered ? 10:0))
                .opacity(m.centered ? 0:1)
                .allowsHitTesting(!m.centered).accessibilityHidden(m.centered)
        }.frame(width:size.width,height:m.height,alignment:.topLeading)
            .padding(.bottom,m.bottom)
            .animation(motion,value:m.collapsed)
            .transaction { if resizing { $0.animation = nil; $0.disablesAnimations = true } }
            .onAppear { previousSize = size; if !m.desktop && size.height < 500 { compact = true } }
            .onChange(of:size) { _,s in
                previousSize = s
                if !m.desktop && s.height < 500 { compact = true }
            }
    }
    @State private var previousSize = CGSize.zero
    private var resizing:Bool { previousSize != size }
}

struct ImportList: View {
    @Environment(Player.self) var player
    @Binding var open: Bool
    @State private var input = ""
    @State private var source = "wy"
    @Environment(FileSelection.self) private var files
    @State private var active = false
    var body: some View {
        VStack(spacing:18) {
            HStack { Text("导入歌单").font(.title2.bold()); Spacer(); Button("关闭") { open = false }.buttonStyle(.borderless) }
            Picker("平台",selection:$source) {
                ForEach(Platform.publicIDs,id:\.self) { code in Text(Platform(rawValue:code)?.label ?? code).tag(code) }
            }
            TextField("歌单链接或 ID",text:$input).textFieldStyle(.roundedBorder)
            HStack {
                Button("选择歌单文件") { files.pick(.playlist) { urls in read(urls) } }
                Spacer()
                if active { ProgressView() }
                Button("导入") { active = true }.disabled(active || input.isEmpty)
            }
        }.padding(20).frame(maxWidth:580).surface(RoundedRectangle(cornerRadius:26)).padding(16)
        .task(id:active) { if active { await player.importLists(input,source:source); open = false } }
    }
    private func read(_ urls:[URL]) {
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let text = try? String(contentsOf:url,encoding:.utf8) { input = text; active = true }
            else { player.message = "无法读取歌单文件。" }
    }
}

struct DirectionMonitor: ViewModifier {
    let active: Bool
    let feed: Discovery
    func body(content:Content) -> some View {
        track(content).scrollBounceBehavior(.always,axes:.vertical)
    }
    @ViewBuilder private func track(_ content:Content) -> some View {
        if #available(macOS 15, iOS 18, *) {
            content.onScrollPhaseChange { _,phase in
                if active { feed.scrolling = phase != .idle }
            }.onDisappear { feed.scrolling = false }
        } else { content }
    }
}
