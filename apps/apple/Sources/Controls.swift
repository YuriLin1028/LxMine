import SwiftUI
import ImageIO

private struct GlassSurface<S:Shape>: ViewModifier {
    let shape:S
    let interactive:Bool
    func body(content:Content) -> some View {
        if #available(macOS 26, iOS 26, *) {
            let glass = Glass.regular
            content.glassEffect(interactive ? glass.interactive():glass,in:shape)
        } else {
            content.background(.regularMaterial,in:shape)
        }
    }
}

// Android Dock.kt uses GlassTone.UltraThin. Keep refraction, contrast handling
// and the interactive press response in the system's own rendering pass.
// The navigation pill, player and pressed thumb use the same native glass.
private struct DockGlass:ViewModifier {
    let lens:Bool
    let active:Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    private var rim:some View {
        let dark = scheme == .dark
        let ink:Color = dark || lens ? .white:.black
        return Capsule().strokeBorder(LinearGradient(colors:[
            ink.opacity(lens ? 0.95:dark ? 0.56:0.30),ink.opacity(lens ? 0.30:dark ? 0.18:0.14),
            ink.opacity(lens ? 0.72:dark ? 0.38:0.25)
        ],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
    func body(content:Content) -> some View {
        if #available(macOS 26,iOS 26,*) {
            // SwiftUI scales the tint internally. On the light page the direct
            // Android alpha left only a single brightness level at the rim.
            let tint:Color = scheme == .dark ? .white.opacity(0.06):.black.opacity(0.24)
            let glass:Glass = reduced || contrast == .increased ? .regular:.clear.tint(tint)
            content.overlay { rim.opacity(active ? 1:0) }
                .glassEffect(active ? glass.interactive():.identity,in:Capsule())
        } else {
            content.background { if active { Capsule().fill(.ultraThinMaterial) } }.overlay { rim.opacity(active ? 1:0) }
        }
    }
}

extension View {
    func dockGlass(lens:Bool = false,active:Bool = true) -> some View { modifier(DockGlass(lens:lens,active:active)) }
    @ViewBuilder func glassGroup() -> some View {
        if #available(macOS 26, iOS 26, *) {
            GlassEffectContainer(spacing:0) { self }
        } else { self }
    }

    @ViewBuilder func compactMenu() -> some View {
        #if os(macOS)
        menuStyle(.borderlessButton)
        #else
        self
        #endif
    }

    @ViewBuilder func surface<S: Shape>(_ shape: S,interactive:Bool = false) -> some View {
        modifier(GlassSurface(shape:shape,interactive:interactive))
    }

    @ViewBuilder func roundButton(_ size: CGFloat) -> some View {
        if #available(macOS 26, iOS 26, *) {
            buttonStyle(.plain).frame(width:size,height:size).contentShape(Circle())
                .glassEffect(.regular.interactive(),in:Circle())
        } else {
            buttonStyle(.borderless).frame(width: size, height: size).background(.regularMaterial, in: Circle())
        }
    }
}

// Harmony text_primary remains readable over either tinted glass or a clear fallback.
extension ColorScheme {
    var playbackInk: Color {
        self == .dark ? Color(white: 0.957) : Color(red: 0.09, green: 0.094, blue: 0.102)
    }
}

struct Ball: View {
    @Environment(\.colorScheme) private var scheme
    let icon: String
    let title: String
    var diameter:CGFloat = 38
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Artwork(icon,diameter <= 36 ? 18:20).foregroundStyle(scheme.playbackInk)
                .frame(width:diameter,height:diameter).contentShape(Circle())
        }.tint(scheme.playbackInk).foregroundStyle(scheme.playbackInk).roundButton(diameter).accessibilityLabel(title).help(title)
    }
}

struct ActionIcon: View {
    @Environment(\.colorScheme) private var scheme
    let icon: String
    let title: String
    var size: CGFloat = 30
    var artworkSize: CGFloat? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Artwork(icon,artworkSize ?? (size == 24 && icon == "ic_down" ? 16:20))
                .foregroundStyle(scheme.playbackInk)
                .frame(width: size, height: size).contentShape(Rectangle())
        }.buttonStyle(.borderless).tint(scheme.playbackInk).accessibilityLabel(title).help(title)
    }
}

struct PageHeader<Actions: View>: View {
    let title: String
    let subtitle: String
    var back: (() -> Void)?
    @ViewBuilder let actions: () -> Actions
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let back { Ball(icon: "ic_back", title: "返回", action: back) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 28, weight: .bold)).minimumScaleFactor(0.6)
                if !subtitle.isEmpty { Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary) }
            }.lineLimit(1).padding(.top,2).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { actions() }.fixedSize()
        }.padding(.top, 6).padding(.bottom, 12)
    }
}

struct Cover: View {
    @Environment(Player.self) private var player
    let song: Song?
    let size: CGFloat
    var icon = "ic_music"
    var iconSize:CGFloat = 20
    @State private var image: CGImage?
    @State private var imageID: String?
    private static let pairs: [(UInt32, UInt32)] = [
        (0x1E3A8A,0x38BDF8), (0x0F6F5C,0x3FA796), (0x312E81,0x818CF8),
        (0x164E63,0x22D3EE), (0x4C1D95,0xA78BFA), (0x0C4A6E,0x60A5FA)
    ]
    private func rgb(_ n: UInt32) -> Color {
        Color(red: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255)
    }
    var body: some View {
        let hash = (song?.name ?? icon).utf16.reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) }
        let pair:(UInt32,UInt32) = icon == "ic_heart_fill" ? (0x5E1D28,0xB8334A):icon == "ic_roam" ? (0x1B2A4A,0x0F172A):Self.pairs[Int(hash) % Self.pairs.count]
        ZStack {
            LinearGradient(colors: [rgb(pair.0),rgb(pair.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let remote = song?.coverURL, let url = URL(string:remote), url.scheme == "https" {
                AsyncImage(url:url) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() }
                    else { Artwork(icon,min(size,iconSize)).foregroundStyle(.white) }
                }
            } else if let image, imageID == song?.id {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else { Artwork(icon,min(size,iconSize)).foregroundStyle(.white) }
        }.frame(width: size, height: size).clipShape(.rect(cornerRadius: size == 48 ? 10:size == 84 ? 12:min(22,size * 0.23)))
        .task(id: song?.id) {
            guard let id = song?.id else { image = nil; return }
            let url = player.disk.artwork(id)
            let pixels = size > 100 ? 768 : 150
            let decoded = await Task.detached(priority: .utility) { () -> CGImage? in
                guard FileManager.default.fileExists(atPath: url.path),
                      let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(src, 0,
                    [kCGImageSourceCreateThumbnailFromImageAlways: true,
                     kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
            }.value
            if !Task.isCancelled { imageID = id; image = decoded }
        }.accessibilityHidden(true)
    }
}

func clockText(_ seconds: Double) -> String {
    let t = max(0, Int(seconds))
    return String(format: "%d:%02d", t / 60, t % 60)
}

enum CollectionPage: Hashable {
    case local, favorites, recent, playlist(UUID), queue, downloads
    func title(_ lib: Library) -> String {
        switch self {
        case .downloads: "下载"
        case .local: "本地音乐"
        case .favorites: "我的收藏"
        case .recent: "最近播放"
        case .playlist(let key): lib.lists.first { $0.id == key }?.name ?? "歌单"
        case .queue: "播放队列"
        }
    }
    @MainActor func songs(_ player: Player) -> [Song] {
        let lib = player.library
        let ids: [String]
        switch self {
        case .downloads: return lib.songs.filter { player.music.downloads.contains($0.id) }
        case .local: return lib.songs.filter { $0.remote == nil }
        case .favorites: ids = lib.liked
        case .recent: ids = lib.recent
        case .playlist(let key): ids = lib.lists.first { $0.id == key }?.ids ?? []
        case .queue: ids = lib.queue
        }
        return ids.compactMap { player.byID[$0] }
    }
}
