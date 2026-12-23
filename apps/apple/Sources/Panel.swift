import SwiftUI

enum Panel: Equatable {
    case login(Platform), effects, layout(Int), source, timer, downloads([Song]), more, queue, add([String]), create([String]), sort, comments(Song), platform(Song,UUID?)
}

private struct OpenPanelKey: EnvironmentKey {
    static let defaultValue: (Panel) -> Void = { _ in }
}
extension EnvironmentValues {
    var openMusicPanel: (Panel) -> Void {
        get { self[OpenPanelKey.self] }
        set { self[OpenPanelKey.self] = newValue }
    }
}

struct FixedPanel: View {
    @Environment(Player.self) private var player
    @Binding var panel: Panel?
    @State private var choosing = false
    @State private var name = ""
    @State private var returnToMore = false
    @State private var returnToQueue = false
    @State private var previousIDs: [String]?
    let page: Panel

    private var title: String {
        switch page { case .login(let site): site.fullName+"网页登录"; case .effects: "音效"; case .layout: "曲库布局 DIY"; case .source: "添加音源"; case .timer: "定时关闭"; case .downloads: "批量下载"; case .more: "更多"; case .queue: "播放队列"; case .add: "添加到歌单"; case .create: "新建歌单"; case .sort: "播放队列排序"; case .comments: "歌曲评论"; case .platform: "切换歌曲平台" }
    }
    private func close() {
        if returnToMore && page != .more { panel = .more; returnToMore = false }
        else if returnToQueue && page != .queue { panel = .queue; returnToQueue = false }
        else { panel = nil }
        previousIDs = nil
        choosing = false
    }
    private func back() {
        if let ids = previousIDs { panel = .add(ids); previousIDs = nil }
        else if choosing { choosing = false }
        else { close() }
    }
    var body: some View {
        VStack(spacing: 12) {
            if page != .source && pageKey != 8 {
            HStack(spacing: 12) {
                if choosing || previousIDs != nil || returnToMore || (returnToQueue && page != .queue) {
                    Ball(icon: "ic_back", title: "返回", action: back)
                }
                VStack(alignment:.leading,spacing:2) {
                    Text(title).font(.system(size:page == .effects || page == .more || page == .timer ? 24:20,weight:.bold))
                    if page == .effects { Text(player.effects.summary).font(.system(size:12)).foregroundStyle(Color.accentColor) }
                }
                Spacer()
                if page == .queue && !player.radio.active {
                    Ball(icon:"ic_order_seq",title:"播放队列排序") { returnToQueue = true; panel = .sort }
                }
                Button(page == .timer || page == .more || page == .effects ? "完成":"关闭", action: close).buttonStyle(.borderless)
            }
            }
            Group {
                switch page {
                case .login(let site): OfficialLogin(site:site)
                case .effects: EffectsView()
                case .layout(let columns): LibraryEditor(columns:columns,close:close)
                case .source: PasteSource(close:close)
                case .downloads(let songs): BatchDownload(songs:songs,close:close)
                case .timer: TimerPanel()
                case .more: MorePanel(push:{ next in returnToMore = true; panel = next },close:close)
                case .comments(let song): Comments(song:song)
                case .platform(let song,let list):
                    PlatformChoices(song:song) { option in player.replace(song,with:option,in:list); close() }
                case .sort:
                    ForEach(SongOrder.allCases.filter { $0 != .added },id:\.self) { order in
                        Button(order.rawValue) { player.sortQueue(order); close() }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                case .queue:
                    let songs = CollectionPage.queue.songs(player)
                    ScrollView {
                        LazyVStack {
                            ForEach(songs) { song in
                                SongRow(song: song, wide: false, play: { player.play(song, among: songs) },
                                    add: { returnToQueue = true; panel = .add([song.id]) },
                                    remove: { player.dequeue(song.id); if player.selected == nil { close() } }, editable:true)
                            }
                        }
                    }.scrollIndicators(.never).environment(\.openMusicPanel) { next in returnToQueue = true; panel = next }
                case .add(let ids):
                    if choosing {
                        ScrollView {
                            LazyVStack(alignment: .leading) {
                                ForEach(player.library.lists) { list in
                                    Button {
                                        player.edit(list.id, ids: ids)
                                        close()
                                    } label: {
                                        HStack {
                                            Cover(song: list.ids.first.flatMap { player.byID[$0] }, size: 42)
                                            Text(list.name)
                                            Spacer()
                                            Text("\(list.ids.count) 首歌曲").foregroundStyle(.secondary)
                                        }.padding(.vertical, 5).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                                Button("新建歌单") { name = ""; previousIDs = ids; panel = .create(ids) }
                                    .buttonStyle(.borderless).padding(.vertical)
                            }
                        }.scrollIndicators(.never)
                        .transition(.offset(x: 36).combined(with: .opacity))
                    } else {
                        Button { choosing = true } label: {
                            HStack {
                                Artwork("ic_library")
                                Text("LxMine"); Spacer(); Artwork("ic_down",16).rotationEffect(.degrees(-90))
                            }.padding(.vertical, 12).contentShape(Rectangle())
                        }.buttonStyle(.plain).transition(.offset(x: -36).combined(with: .opacity))
                    }
                case .create(let ids):
                    TextField("歌单名称", text: $name).textFieldStyle(.roundedBorder)
                    Button("完成") {
                        player.create(name, songs: ids)
                        close()
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.id(pageKey).transition(.offset(x: page == .queue ? -32 : 32).combined(with: .opacity))
        }.animation(.spring(duration: 0.42, bounce: 0.1), value: pageKey)
            .animation(.spring(duration: 0.4, bounce: 0.1), value: choosing)
            .padding(20).frame(maxWidth: 580, maxHeight: pageKey == 10 ? 740:page == .queue || page == .more || pageKey >= 4 || (choosing && previousIDs == nil) ? 540 : nil).surface(RoundedRectangle(cornerRadius: 28))
            .padding(.horizontal, 14).padding(.vertical, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { close() } }
            .onExitPanel(perform: back)
    }
    private var pageKey: Int {
        switch page { case .login: 10; case .effects: 9; case .layout: 8; case .source: -2; case .timer: 7; case .downloads: 6; case .more: -1; case .queue: 0; case .add: 1; case .create: 2; case .sort: 3; case .comments: 4; case .platform: 5 }
    }
}

extension View {
    @ViewBuilder func onExitPanel(perform: @escaping () -> Void) -> some View {
        #if os(macOS)
        onExitCommand(perform: perform)
        #else
        accessibilityAction(.escape, perform)
        #endif
    }
}
