import SwiftUI
import Security
#if os(iOS)
import UIKit
#endif

enum SyncFormat {
    static let wire = "lxlia-lansync/1"

    static func endpoint(_ input: String) -> URL? {
        let parts = input.trimmingCharacters(in:.whitespacesAndNewlines).split(separator:":",omittingEmptySubsequences:false)
        guard parts.count == 2, let port = UInt16(parts[1]), port > 0 else { return nil }
        let fields = parts[0].split(separator:".",omittingEmptySubsequences:false)
        let ip = fields.compactMap { UInt8($0) }
        guard fields.count == 4, ip.count == 4, ip.last != 255, ip.last != 0,
              ip[0] == 10 || (ip[0] == 192 && ip[1] == 168) || (ip[0] == 172 && (16...31).contains(ip[1])) else { return nil }
        return URL(string:"http://" + ip.map(String.init).joined(separator:".") + ":\(port)/lxlia-sync/")
    }

    static func portable(_ list:Playlist, favorite:Bool, byID:[String:Song]) -> Fields {
        let songs = list.ids.compactMap { id -> Fields? in
            guard let song = byID[id],song.remote != nil else { return nil }
            let fields = song.fields
            let keys:Set<String> = ["name","singer","albumName","id","albumId","source","coverUrl","durationMs","hash","hashes","strMediaMid","songId","qualitys","mixSongId"]
            return fields.filter { keys.contains($0.key) }
        }
        let portable = favorite ? "lxmine-favorite" : list.portableID ?? list.id.uuidString
        return ["kind":"lx","name":list.name,"id":portable,"isFavorite":favorite,"songs":songs]
    }
}

private final class NoRedirect: NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) { completionHandler(nil) }
}

private enum TrustStore {
    static func query(_ key:String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"LxMine-LAN-v1",kSecAttrAccount as String:key]
    }
    static func read(_ key:String) -> String? {
        var q = query(key); q[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data:data,encoding:.utf8)
    }
    static func save(_ token:String, for key:String) throws {
        let q = query(key)
        let attrs = [kSecValueData as String:Data(token.utf8),kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly] as [String:Any]
        let status = SecItemAdd(q.merging(attrs){_,b in b} as CFDictionary,nil)
        if status == errSecDuplicateItem {
            guard SecItemUpdate(q as CFDictionary, attrs as CFDictionary) == errSecSuccess else { throw CatalogError.invalid }
        } else if status != errSecSuccess { throw CatalogError.invalid }
    }
}

@MainActor @Observable final class LocalPeer {
    let identity:String
    var code = ""
    var busy = false
    var peerName = ""
    var peerID = ""
    var paired = false
    private var host:URL?
    private var device:Fields {
        #if os(macOS)
        let platform = "macos"
        #else
        let platform = UIDevice.current.userInterfaceIdiom == .pad ? "ipados" : "ios"
        #endif
        return ["id":identity,"name":"LxMine · " + platform,"platform":platform]
    }
    init() {
        if let saved = UserDefaults.standard.string(forKey:"lx.deviceID"),!saved.isEmpty {
            identity = saved
        } else {
            identity = UUID().uuidString
            UserDefaults.standard.set(identity,forKey:"lx.deviceID")
        }
    }
    private func send(_ base:URL, _ path:String, _ payload:Fields? = nil) async throws -> Fields {
        var req = URLRequest(url:base.appendingPathComponent(path))
        req.timeoutInterval = path == "pair" ? 65:20
        if let payload {
            req.httpMethod = "POST"
            req.setValue("application/json; charset=utf-8",forHTTPHeaderField:"Content-Type")
            var data = payload
            data["protocol"] = SyncFormat.wire; data["version"] = 1; data["device"] = device
            req.httpBody = try JSONSerialization.data(withJSONObject:data)
        }
        let client = URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
        defer { client.invalidateAndCancel() }
        let (bytes,response) = try await client.bytes(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CatalogError.offline }
        var data = Data()
        for try await byte in bytes {
            if data.count > 12_000_000 { throw CatalogError.invalid }
            data.append(byte)
        }
        guard let obj = try JSONSerialization.jsonObject(with:data) as? Fields,
              path == "ping" ? (obj["protocol"] as? String == SyncFormat.wire) : (obj[path == "unpair" ? "ok" : "accepted"] as? Bool == true)
        else { throw CatalogError.invalid }
        return obj
    }
    func reset() { paired = false; peerID = ""; peerName = ""; host = nil }
    func run(_ action:String, address:String, player:Player) async {
        guard !busy, let base = SyncFormat.endpoint(address) else { player.message = "请输入局域网 IPv4 地址与端口。"; return }
        busy = true
        defer { busy = false; code = "" }
        do {
            let info = try await send(base,"ping")
            guard let id = info["id"] as? String, !id.isEmpty, id.count <= 128, id != identity else { throw CatalogError.invalid }
            let storeKey = identity+"."+id
            if action == "ping" {
                peerID = id; peerName = String((info["name"] as? String ?? "LxMine").prefix(64)); host = base
                paired = TrustStore.read(storeKey) != nil
                return
            }
            guard id == peerID && base == host else { reset(); throw CatalogError.invalid }
            if action == "pair" {
                code = String(Int.random(in:100000...999999))
                let token = (0..<16).map { _ in String(format:"%02x",UInt8.random(in:0...255)) }.joined()
                let result = try await send(base,"pair",["type":"pair","token":token,"code":code])
                guard (result["device"] as? Fields)?["id"] as? String == id else { throw CatalogError.invalid }
                try TrustStore.save(token,for:storeKey)
                paired = true
                return
            }
            guard paired, let token = TrustStore.read(storeKey) else { throw CatalogError.invalid }
            if action == "unpair" {
                _ = try await send(base,"unpair",["type":"unpair","trustToken":token])
                SecItemDelete(TrustStore.query(storeKey) as CFDictionary)
                reset()
            } else if action == "sync" {
                let favorite = Playlist(name:"我的收藏",ids:player.library.liked)
                var lists = [SyncFormat.portable(favorite,favorite:true,byID:player.byID)]
                lists += player.library.lists.map { SyncFormat.portable($0,favorite:false,byID:player.byID) }
                let result = try await send(base,"auto-playlists",["playlists":lists,"trustToken":token,"createdAt":Int(Date().timeIntervalSince1970*1000)])
                guard let remote = result["playlists"] as? [Fields] else { throw CatalogError.invalid }
                try player.mergePlaylists(remote)
                player.message = "已合并双方歌单和收藏。"
            } else if action == "claim" {
                let snapshot = try await send(base,"handoff-claim",["type":"handoff-claim","pausePeer":false,"trustToken":token])
                guard let fields = snapshot["song"] as? Fields, let song = Song.online(fields) else { throw CatalogError.invalid }
                let queue = (snapshot["queue"] as? [Fields] ?? []).compactMap(Song.online).unique()
                try await player.handoff(song: song, queue: queue) {
                    let key = (song.source ?? "") + ":" + String(describing:fields["id"] ?? "")
                    let now = try await self.send(base,"handoff-claim",["type":"handoff-claim","pausePeer":true,"trustToken":token,"songKey":key])
                    guard let live = now["song"] as? Fields, Song.online(live)?.id == song.id else { throw CatalogError.invalid }
                    return (now["positionMs"] as? Double ?? 0)/1000
                }
            }
        } catch {
            if !Task.isCancelled { player.message = "连接未完成。请核对设备地址、配对授权、自动同步开关和本机可用音源。" }
        }
    }
}

struct SyncView: View {
    @Environment(Player.self) var player
    @State private var peer = LocalPeer()
    @State private var address = ""
    private func action(_ name:String,_ op:String) -> some View {
        Button(name) { Task { await peer.run(op,address:address,player:player) } }.disabled(peer.busy)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("IP 直连").font(.headline)
            Text("仅在可信局域网内使用。填写对方局域网同步页面显示的地址和端口。").foregroundStyle(.secondary)
            TextField("例如 192.168.1.20:51234",text:$address).textFieldStyle(.roundedBorder).disabled(peer.busy)
                .onChange(of:address) { _,_ in peer.reset() }
            action("连接","ping")
            if !peer.peerID.isEmpty {
                Text(peer.peerName).font(.headline)
                if peer.paired {
                    Text("合并双方在线歌曲的歌单与收藏，不发送本地音频、账号或音源脚本。").font(.caption).foregroundStyle(.secondary)
                    action("同步歌单与收藏","sync")
                    action("跨设备接续播放","claim")
                    action("解除配对","unpair")
                } else { action("配对","pair") }
            }
            if !peer.code.isEmpty {
                Text("请在对方设备核对验证码").foregroundStyle(.secondary)
                Text(peer.code).font(.largeTitle.monospacedDigit())
            }
            if peer.busy { ProgressView() }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(18).background(.primary.opacity(0.05),in:.rect(cornerRadius:20))
    }
}
