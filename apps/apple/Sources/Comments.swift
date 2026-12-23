import SwiftUI

struct Comment: Identifiable, Decodable {
    let id:String
    let nick:String
    let avatar:String?
    let content:String
    let liked:Int
    let location:String
    let time:Double
}
struct CommentPage: Decodable {
    let platform:String
    let hot:[Comment]
    let latest:[Comment]
    let total:Int

    @MainActor static func read(_ song:Song) async throws -> CommentPage {
        guard song.remote != nil else { throw CatalogError.invalid }
        let raw = try await Catalog.shared.call("comments",song.fields)
        let data = try JSONSerialization.data(withJSONObject:raw)
        return try JSONDecoder().decode(Self.self,from:data)
    }
}

struct Comments: View {
    @Environment(\.colorScheme) private var scheme
    let song:Song
    @State private var page:CommentPage?
    @State private var failed = false
    @ViewBuilder private func group(_ label:String,_ rows:[Comment]) -> some View {
        if !rows.isEmpty {
            Text(label).font(.headline)
            ForEach(rows) { row in
                HStack(alignment:.top,spacing:12) {
                    let url = URL(string:(row.avatar ?? "").replacingOccurrences(of:"http://",with:"https://"))
                    AsyncImage(url:url.flatMap { PublicTransport.allowed($0) ? $0:nil }) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { Text(String(row.nick.prefix(1))).font(.system(size:15)).foregroundStyle(scheme.accent) }
                    }.frame(width:40,height:40).background(.primary.opacity(0.08)).clipShape(Circle())
                    VStack(alignment:.leading,spacing:6) {
                        HStack(spacing:8) {
                            Text(row.nick).font(.system(size:13)).foregroundStyle(scheme.accent)
                            Spacer()
                            if row.time > 0 { Text(Date(timeIntervalSince1970:row.time/1000),style:.relative).font(.system(size:10)).foregroundStyle(scheme.muted) }
                        }.lineLimit(1)
                        Text(row.content).font(.system(size:14)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        HStack(spacing:6) {
                            Text(row.location)
                            Spacer()
                            Artwork("ic_heart",12)
                            Text(row.liked > 0 ? String(row.liked):"赞")
                        }.font(.system(size:10)).foregroundStyle(scheme.muted)
                    }
                }.padding(.vertical,12)
            }
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16) {
                Text(song.name + " · " + song.singer).font(.headline)
                if let page {
                    Text(page.platform + " · " + String(page.total) + " 条评论").foregroundStyle(.secondary)
                    group("热门评论",page.hot)
                    group("最新评论",page.latest)
                    if page.latest.isEmpty && page.hot.isEmpty { Text("暂无评论") }
                } else if failed { Text("暂时无法获取歌曲评论，请稍后重试。") }
                else { ProgressView() }
            }
        }.scrollIndicators(.never).task(id:song.id) {
            failed = false; page = nil
            do {
                let result = try await CommentPage.read(song)
                if !Task.isCancelled { page = result }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

struct PlatformChoices: View {
    let song:Song
    let select:(Song)->Void
    @State private var loading = true
    @State private var matches:[Song] = []
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:10) {
                if loading { ProgressView() }
                else if matches.isEmpty { Text("暂时没有找到其他平台的匹配歌曲。") }
                ForEach(matches) { option in
                    Button { select(option) } label: {
                        HStack {
                            Badge(source:option.source ?? "",size:24)
                            VStack(alignment:.leading) {
                                Text(option.name)
                                Text(option.singer + " · " + option.albumName).font(.caption).foregroundStyle(.secondary)
                            }.lineLimit(1)
                            Spacer()
                            Text(clockText(Double(option.durationMs)/1000))
                        }.padding(.vertical,6).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }.scrollIndicators(.never).task(id:song.id) {
            let platforms = Platform.publicIDs.filter { $0 != song.source }
            let rows = try? await Catalog.shared.call("platform-candidates",["song":song.fields,"sources":platforms]) as? [Fields]
            if Task.isCancelled { return }
            matches = (rows ?? []).compactMap(Song.online).filter { $0.source != song.source }.unique()
            loading = false
        }
    }
}
