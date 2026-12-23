import Foundation
import CryptoKit
import WebKit

typealias Fields = [String:Any]
enum CatalogError: Error { case offline, invalid, timeout, cancelled, noSource, missing }

enum Platform: String, CaseIterable, Identifiable {
    case lm, hw, tx, wy, kg, kw
    var id: String { rawValue }
    var label: String {
        switch self {
        case .lm: "LM"
        case .hw: "华为音乐"
        case .tx: "QQ 音乐"
        case .wy: "网易云"
        case .kg: "酷狗"
        case .kw: "酷我"
        }
    }
    static let publicIDs = ["tx","wy","kg","kw"]
}
func hashID(_ data: Data) -> String { SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined() }

extension Song {
    static func online(_ fields: Fields) -> Song? {
        guard let source = fields["source"] as? String, Platform.publicIDs.contains(source) || source == "hw",
              let id = fields["id"], !(id is NSNull), !String(describing:id).isEmpty,
              let name = fields["name"] as? String, !name.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject:fields) else { return nil }
        let length = max(0,min(86_400_000, (fields["durationMs"] as? NSNumber)?.intValue ?? 0))
        return Song(id:hashID(Data("\(source):\(id)".utf8)), name:name, singer:fields["singer"] as? String ?? "未知歌手",
                    albumName:fields["albumName"] as? String ?? "",durationMs:length,ext:"audio",
                    remote:data,source:source,coverURL:fields["coverUrl"] as? String)
    }
    var fields: Fields {
        guard let remote, let obj = try? JSONSerialization.jsonObject(with:remote) as? Fields else { return [:] }
        return obj
    }
}

struct ScriptSource: Codable, Identifiable {
    let id: String
    let name: String
    let script: String
    var enabled: Bool = true
    var selected:Bool?
    var version:String?
    var author:String?
    var description:String?
    var homepage:String?
    var qualityPrefs: [String:String]?
    var capabilities: [String:[String]]?
    static let labels = ["128k":"标准","320k":"高品质","flac":"无损","flac24bit":"Hi-Res"]
    static func supported(_ input:[String:[String]]) -> [String:[String]] {
        var result:[String:[String]] = [:]
        for pid in Platform.publicIDs + ["hw"] {
            let values = ["128k","320k","flac","flac24bit"].filter { input[pid]?.contains($0) == true }
            if !values.isEmpty { result[pid] = values }
        }
        return result
    }
    func quality(_ pid:String) -> String {
        guard let values = capabilities?[pid], let first = values.first else { return "128k" }
        if let value = qualityPrefs?[pid], values.contains(value) { return value }
        return first
    }
    var info: Fields { ["id":id,"name":name,"script":script,"version":version ?? "","author":author ?? "","description":description ?? "","homepage":homepage ?? ""] }
}

final class PublicTransport: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = PublicTransport()
    lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpMaximumConnectionsPerHost = 5
        config.timeoutIntervalForResource = 45
        return URLSession(configuration:config,delegate:self,delegateQueue:nil)
    }()
    static func allowed(_ url: URL) -> Bool {
        guard url.scheme == "https", let h = url.host?.lowercased(), h.contains("."), url.user == nil,
              url.password == nil, url.port == nil || url.port == 443 else { return false }
        return !h.hasSuffix(".local") && !h.hasSuffix(".localhost") && !h.contains(":") &&
            h.split(separator:".").last?.allSatisfy(\.isNumber) == false
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, Self.allowed(url) else { completionHandler(nil); return }
        var next = request
        if task.originalRequest?.url?.host != url.host { next.setValue(nil,forHTTPHeaderField:"Authorization"); next.setValue(nil,forHTTPHeaderField:"Cookie") }
        completionHandler(next)
    }

    func send(_ obj: Fields) async throws -> Fields {
        guard let raw = obj["url"] as? String, var c = URLComponents(string:raw) else { throw CatalogError.invalid }
        if c.scheme == "http" { c.scheme = "https" }
        guard let url = c.url, Self.allowed(url) else { throw CatalogError.invalid }
        var req = URLRequest(url:url)
        let method = (obj["method"] as? String ?? "GET").uppercased()
        guard ["GET","POST","HEAD"].contains(method) else { throw CatalogError.invalid }
        req.httpMethod = method
        req.timeoutInterval = max(2,min(30,(obj["timeout"] as? Double ?? 10000)/1000))
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",forHTTPHeaderField:"User-Agent")
        for (key,value) in obj["headers"] as? Fields ?? [:] {
            if ["host","connection","content-length","accept-encoding","proxy-authorization"].contains(key.lowercased()) { continue }
            req.setValue(String(describing:value),forHTTPHeaderField:key)
        }
        if let form = obj["form"] as? Fields {
            var parts = URLComponents()
            parts.queryItems = form.map { URLQueryItem(name:$0.key,value:String(describing:$0.value)) }
            req.httpBody = parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B").data(using:.utf8)
            req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        } else if let body = obj["body"] as? String { req.httpBody = Data(body.utf8) }
        else if let body = obj["body"], JSONSerialization.isValidJSONObject(body) {
            req.httpBody = try JSONSerialization.data(withJSONObject:body)
        }
        let (bytes,response) = try await session.bytes(for:req)
        guard let http = response as? HTTPURLResponse else { throw CatalogError.invalid }
        let headers = http.allHeaderFields.reduce(into:[String:String]()) { output, item in
            let key = String(describing:item.key).lowercased()
            if key != "set-cookie" { output[key] = String(describing:item.value) }
        }
        var body:Any = ""
        if obj["probeOnly"] as? Bool == true || method == "HEAD" || http.mimeType?.hasPrefix("audio/") == true {
            bytes.task.cancel()
        } else {
            var data = Data()
            for try await byte in bytes {
                if data.count >= 8*1024*1024 { bytes.task.cancel(); throw CatalogError.invalid }
                data.append(byte)
            }
            body = (try? JSONSerialization.jsonObject(with:data)) ?? String(decoding:data,as:UTF8.self)
        }
        return ["response":["statusCode":http.statusCode,"headers":headers,"body":body] as Fields]
    }
}

// Public catalogue and user-imported scripts run in different ephemeral web processes.
@MainActor final class Catalog: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = Catalog()
    static let sources = Catalog()
    private var view: WKWebView?
    private var loaded = false
    private var replies = [String:CheckedContinuation<Any,Error>]()
    private var requests = [String:Task<Void,Never>]()
    private var deadlines = [String:Task<Void,Never>]()
    private func prepare() throws {
        if view != nil { return }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(self,name:"lx")
        let js = """
        window.__lxNative = {
          httpRequest(id,json){webkit.messageHandlers.lx.postMessage(['http',id,json])},
          onResult(id,json){webkit.messageHandlers.lx.postMessage(['result',id,json])},
          onInited(){ }
        };
        """
        configuration.userContentController.addUserScript(.init(source:js,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        let root = Assets.root.appendingPathComponent("lx-runtime")
        for file in ["vendor/crypto-js.min","vendor/pako.min","lx-shim","lx-playlists","vendor/json5.min","lx-pagination","lx-catalogue","lx-discovery","lx-song-assets","host"] {
            let text = try String(contentsOf:root.appendingPathComponent(file+".js"),encoding:.utf8)
            configuration.userContentController.addUserScript(.init(source:text,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        }
        let web = WKWebView(frame:.zero,configuration:configuration)
        view = web
        web.navigationDelegate = self
        web.loadHTMLString("<!doctype html><meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; script-src 'unsafe-eval'\">",baseURL:nil)
    }
    func reset() {
        view?.configuration.userContentController.removeScriptMessageHandler(forName:"lx")
        view?.stopLoading()
        view = nil; loaded = false
        for request in requests.values { request.cancel() }
        requests.removeAll()
        for id in Array(replies.keys) { end(id,.failure(CatalogError.cancelled)) }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { if webView === view { reset() } }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { if webView === view { loaded = true } }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.scheme == "about" ? .allow : .cancel)
    }
    private func end(_ id: String, _ result: Result<Any,Error>) {
        deadlines.removeValue(forKey:id)?.cancel()
        replies.removeValue(forKey:id)?.resume(with:result)
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === view, message.frameInfo.isMainFrame,
              let args = message.body as? [String], args.count == 3,
              let obj = try? JSONSerialization.jsonObject(with:Data(args[2].utf8)) as? Fields else { return }
        let id = args[1]
        if args[0] == "result" {
            if obj["progress"] as? Bool == true { return }
            if obj["ok"] as? Bool == true, let value = obj["data"] { end(id,.success(value)) }
            else { end(id,.failure(CatalogError.offline)) }
        } else if args[0] == "http", requests[id] == nil {
            requests[id] = Task { [weak view] in
                let result = (try? await PublicTransport.shared.send(obj)) ?? ["error":"网络请求失败"]
                guard !Task.isCancelled, let view, view === self.view else { return }
                self.requests[id] = nil
                view.callAsyncJavaScript("window.__lxHttpResult(id,JSON.stringify(result))",arguments:["id":id,"result":result],in:nil,in:.page,completionHandler:nil)
            }
        }
    }

    func call(_ op: String, _ args: Fields, seconds: Int = 26) async throws -> Any {
        try prepare()
        for _ in 0..<200 where !loaded { try await Task.sleep(for:.milliseconds(30)) }
        guard loaded, let view else { reset(); throw CatalogError.timeout }
        try Task.checkCancellation()
        let id = UUID().uuidString
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                replies[id] = c
                deadlines[id] = Task {
                    do { try await Task.sleep(for:.seconds(seconds)) } catch { return }
                    self.end(id,.failure(CatalogError.timeout))
                }
                view.callAsyncJavaScript(Self.run,arguments:["op":op,"args":args,"id":id],in:nil,in:.page) { result in
                    if case .failure = result { self.end(id,.failure(CatalogError.invalid)) }
                }
            }
        } onCancel: { Task { @MainActor in self.end(id,.failure(CatalogError.cancelled)) } }
    }
    private static let run = #"""
    if(op==='capabilities'){
      const entry=await __lxInitPooledSource(args), data={};
      if(entry.handler) for(const [pid,s] of Object.entries(entry.info?.sources||{})){
        if(s?.actions?.includes('musicUrl') && Array.isArray(s.qualitys)) data[pid]=s.qualitys.filter(q=>typeof q==='string');
      }
      return window.__lxNative.onResult(id,JSON.stringify({ok:true,data}));
    }
    if (op==='import') return window.__lxImportPlaylist(id,args.input,args.source);
    if (op==='searchMusic') {
      const io=__lxMakeIo(10000), p=args.page, n=args.limit, key=encodeURIComponent(args.query), source=args.source;
      let rows=[];
      if(source==='wy'){
        const form=new URLSearchParams({s:args.query,type:'1',limit:n,offset:(p-1)*n}).toString(),headers={Referer:'https://music.163.com/','Content-Type':'application/x-www-form-urlencoded'};
        const result=await io.json('https://music.163.com/api/cloudsearch/pc',{method:'POST',body:form,headers}).catch(()=>null);
        rows=result?.result?.songs;
        if(!rows?.length)rows=(await io.json('https://music.163.com/api/search/get/web?'+form,{headers})).result?.songs;
      }else if(source==='tx'){
        rows=(await io.json('https://c.y.qq.com/soso/fcgi-bin/client_search_cp?w='+key+'&format=json&n='+n+'&p='+p+'&new_json=1&g_tk=5381',{headers:{Referer:'https://y.qq.com/'}})).data?.song?.list;
      }else if(source==='kg'){
        rows=(await io.json('https://songsearch.kugou.com/song_search_v2?platform=AndroidFilter&iscorrection=1&keyword='+key+'&pagesize='+n+'&PrivilegeFilter=0&page='+p)).data?.lists;
      }else if(source==='kw'){
        rows=(await io.json('https://search.kuwo.cn/r.s?client=kt&all='+key+'&pn='+(p-1)+'&rn='+n+'&ft=music&encoding=utf8&rformat=json&vermerge=1&mobi=1')).abslist;
      }
      const items=(rows||[]).flatMap(row=>{try{return [LxPlaylists.normalizeSong(row,source)]}catch{return []}});
      return window.__lxNative.onResult(id,JSON.stringify({ok:true,data:{items,hasMore:rows?.length>=n}}));
    }
    if(op==='comments'){
      const io=__lxMakeIo(9000), mid=encodeURIComponent(args.id);
      const clean=x=>String(x||'').replace(/<br\s*\/?>/gi,'\n').replace(/<[^>]+>/g,'').replace(/&#(\d+);/g,(_,n)=>String.fromCharCode(+n))
        .replace(/&quot;/g,'"').replace(/&lt;/g,'<').replace(/&gt;/g,'>').replace(/&amp;/g,'&').trim();
      let data={};
      if(args.source==='tx'){
        const headers={Referer:'https://y.qq.com/'};
        const songid=(await io.json('https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg?songmid='+mid+'&format=json',{headers})).data?.[0]?.id;
        if(!songid)throw Error();
        const r=await io.json('https://c.y.qq.com/base/fcgi-bin/fcg_global_comment_h5.fcg?g_tk=5381&loginUin=0&hostUin=0&format=json&inCharset=utf8&outCharset=GB2312&notice=0&platform=yqq.json&needNewCode=0&cid=205360772&reqtype=2&biztype=1&topid='+songid+'&cmd=8&needmusiccrit=0&pagenum=0&pagesize=40',{headers});
        if(r.code!==0)throw Error();
        const rows=l=>(l?.commentlist||[]).map(x=>({id:String(x.commentid),avatar:x.avatarurl||'',nick:x.nick||'QQ 音乐用户',content:clean(x.rootcommentcontent),liked:+x.praisenum||0,time:+x.time*1000||0,location:x.location||''}));
        data={platform:'QQ 音乐',hot:rows(r.hot_comment),latest:rows(r.comment),total:+r.comment?.commenttotal||0};
      }else{
        const headers={Referer:'https://music.163.com/'};
        let sid=mid;
        if(args.source!=='wy'){
          const q=encodeURIComponent(args.name+' '+String(args.singer||'').split(/[、&,]/)[0]);
          const hits=await io.json('https://music.163.com/api/search/get?s='+q+'&type=1&limit=5&offset=0',{headers});
          sid=hits.result?.songs?.find(x=>x.name===args.name)?.id;
          if(!sid) throw Error();
        }
        const r=await io.json('https://music.163.com/api/v1/resource/comments/R_SO_4_'+sid+'?limit=50&offset=0',{headers});
        if(!Array.isArray(r.comments))throw Error();
        const rows=l=>(l||[]).map(x=>({id:String(x.commentId),avatar:x.user?.avatarUrl||'',nick:x.user?.nickname||'网易云用户',content:clean(x.content),liked:+x.likedCount||0,time:+x.time||0,location:x.ipLocation?.location||x.location||''}));
        data={platform:args.source==='wy'?'网易云音乐':'网易云音乐 · 同名歌曲',hot:rows(r.hotComments),latest:rows(r.comments),total:+r.total||0};
      }
      for(const k of ['hot','latest'])data[k]=data[k].filter(x=>x.content).slice(0,k==='hot'?6:40);
      return window.__lxNative.onResult(id,JSON.stringify({ok:true,data}));
    }
    if(op==='health')return window.__lxNative.onResult(id,JSON.stringify({ok:true,data:typeof LxDiscovery.createDiscovery==='function' && typeof LxSongAssets.get==='function'}));
    window.__lxCatalogue(id,op,args);
    """#
}
