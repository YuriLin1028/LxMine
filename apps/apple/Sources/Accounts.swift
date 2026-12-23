import SwiftUI
import WebKit

extension Platform {
    var fullName:String {
        switch self {
        case .lm: "LxMine"
        case .wy: "网易云音乐"
        case .kg: "酷狗音乐"
        case .kw: "酷我音乐"
        default: label
        }
    }
    var unavailableReason:String { self == .hw ? "未安装华为音乐接入模块" : "本机曲库无需登录" }
    var officialPage:URL? {
        let address:String
        switch self {
        case .lm, .hw: return nil
        case .tx: address = "https://y.qq.com/n/ryqq/profile"
        case .wy: address = "https://music.163.com/#/login"
        case .kg: address = "https://www.kugou.com/"
        case .kw: address = "https://www.kuwo.cn/"
        }
        return URL(string:address)
    }
    // Fixed identifiers keep each site's storage separate across restarts
    // and independent of the order in which tabs appear.
    var webPartition:UUID? {
        let suffix:String
        switch self {
        case .lm, .hw: return nil
        case .tx: suffix = "02"
        case .wy: suffix = "03"
        case .kg: suffix = "04"
        case .kw: suffix = "05"
        }
        return UUID(uuidString:"AA1579F2-38AE-4894-B529-46216FAB16"+suffix)
    }
}

@MainActor @Observable final class PlatformAccounts {
    private let makeStore:@MainActor (UUID) -> WKWebsiteDataStore
    init(makeStore:@escaping @MainActor (UUID) -> WKWebsiteDataStore = { WKWebsiteDataStore(forIdentifier:$0) }) {
        self.makeStore = makeStore
    }
    private var sites:[Platform:WKWebsiteDataStore] = [:]
    private(set) var confirmed = Set<Platform>()
    private(set) var clearing = Set<Platform>()
    func store(_ site:Platform) -> WKWebsiteDataStore {
        if let cached = sites[site] { return cached }
        guard let id = site.webPartition else { return .nonPersistent() }
        let partition = makeStore(id)
        sites[site] = partition
        return partition
    }
    func confirm(_ site:Platform,_ active:Bool) {
        guard site.webPartition != nil && !clearing.contains(site) else { return }
        if active { confirmed.insert(site) } else { confirmed.remove(site) }
    }
    func signOut(_ site:Platform) async {
        guard site.webPartition != nil && clearing.insert(site).inserted else { return }
        await store(site).removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast)
        confirmed.remove(site)
        clearing.remove(site)
    }
}

// The fixed row is a sibling of the vertical scroll view on both routes.
struct PlatformStrip:View {
    @Environment(\.colorScheme) private var scheme
    let accounts:PlatformAccounts
    let sites:[Platform]
    @Binding var selection:Platform
    let edge:CGFloat
    let width:CGFloat

    private func minimum(_ site:Platform) -> CGFloat {
        #if os(macOS)
        let label = site.fullName.reduce(CGFloat.zero) { $0 + ($1.isASCII ? 8:14) }
        return label+56+(accounts.confirmed.contains(site) ? 12:0)
        #else
        return max(92,CGFloat(site.fullName.count)*14+48)
        #endif
    }
    var body:some View {
        let extra = max(0,width-2*edge-sites.map(minimum).reduce(0,+)-CGFloat(sites.count-1)*10)
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing:10) {
                    ForEach(sites) { item in
                        let selected = item == selection
                        let ink:Color = scheme == .dark ? Color(rgb:0x081018):.white
                        Button {
                            guard !selected else { return }
                            withAnimation(.spring(duration:0.4,bounce:0.1)) {
                                selection = item
                                proxy.scrollTo(item,anchor:.center)
                            }
                        } label: {
                            HStack(spacing:6) {
                                Badge(source:item.id,size:18)
                                Text(item.fullName).font(.system(size:14)).lineLimit(1).fixedSize()
                                if accounts.confirmed.contains(item) {
                                    Circle().fill(selected ? ink:scheme.accent).frame(width:6,height:6)
                                }
                            }.foregroundStyle(selected ? ink:scheme.playbackInk)
                                .frame(width:minimum(item)+extra/CGFloat(sites.count),height:40)
                                .contentShape(Capsule())
                                .background {
                                    if selected { Capsule().fill(scheme.accent) }
                                    else if #available(macOS 26,iOS 26,*) {
                                        Color.clear.glassEffect(.clear.interactive(),in:Capsule())
                                    } else { Capsule().fill(.ultraThinMaterial) }
                                }
                        }.buttonStyle(.plain).id(item)
                            .accessibilityAddTraits(selected ? .isSelected:[])
                    }
                }.padding(.horizontal,edge).padding(.vertical,16)
            }.scrollIndicators(.never).frame(height:72)
                .onAppear { proxy.scrollTo(selection,anchor:.center) }
                .onChange(of:width) { _,_ in proxy.scrollTo(selection,anchor:.center) }
        }
    }
}

struct AccountCard:View {
    let site:Platform
    let accounts:PlatformAccounts
    var settings:(()->Void)? = nil
    @Environment(\.openMusicPanel) private var present
    @Environment(\.colorScheme) private var scheme
    private var active:Bool { accounts.confirmed.contains(site) }
    private var label:String {
        if active { return site.fullName+"已登录" }
        return site.fullName+"未登录"
    }
    private var intro:some View {
        HStack(spacing:12) {
            Badge(source:site.id,size:36)
            VStack(alignment:.leading,spacing:3) {
                Text(label).font(.system(size:14.5,weight:.semibold))
                Text(site.officialPage == nil ? site.unavailableReason :
                     active ? "仅在本机保留网页登录状态。":"请在官方页面登录本人\(site.fullName)账号。")
                    .font(.system(size:12)).foregroundStyle(scheme.muted).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    @ViewBuilder private var actions:some View {
        if site.officialPage != nil { loginActions }
    }
    private var loginActions:some View {
        HStack(spacing:8) {
            Button { present(.login(site)) } label: {
                Text(active ? "重新网页登录":settings == nil ? "官方网页登录":"网页登录")
                    .padding(.horizontal,16).frame(height:38).background(scheme.accent,in:Capsule())
                    .foregroundStyle(scheme == .dark ? Color(rgb:0x081018):.white)
            }
            if let settings {
                Button(action:settings) {
                    Text(active ? "账号管理":"前往设置").padding(.horizontal,16).frame(height:38).surface(Capsule(),interactive:true)
                }
            } else {
                Button { Task { await accounts.signOut(site) } } label: {
                    Text("退出登录").padding(.horizontal,16).frame(height:38).surface(Capsule(),interactive:true)
                }
            }
        }.font(.system(size:13.5)).buttonStyle(.plain).fixedSize()
            .disabled(accounts.clearing.contains(site))
    }
    var body:some View {
        ViewThatFits(in:.horizontal) {
            HStack(spacing:12) { intro.fixedSize(); Spacer(minLength:0); actions }
            VStack(alignment:.leading,spacing:12) { intro; actions }.frame(maxWidth:.infinity,alignment:.leading)
        }.padding(.vertical,14).padding(.horizontal,16)
            .background(.primary.opacity(0.048),in:.rect(cornerRadius:18))
            .overlay { RoundedRectangle(cornerRadius:18).strokeBorder(.primary.opacity(0.085)) }
    }
}

// No bridge to the script provider runtime, cookie export or shared browser store.
private struct OfficialPage:PlatformWebView {
    let site:Platform
    let accounts:PlatformAccounts
    @Binding var failed:Bool
    @Binding var loading:Bool
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func make(_ context:Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = accounts.store(site)
        config.defaultWebpagePreferences.preferredContentMode = .desktop
        let web = WKWebView(frame:.zero,configuration:config)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        if let url = site.officialPage { web.load(URLRequest(url:url)) }
        return web
    }
    #if os(macOS)
    func makeNSView(context:Context) -> WKWebView { make(context) }
    func updateNSView(_ view:WKWebView,context:Context) {}
    static func dismantleNSView(_ view:WKWebView,coordinator:Coordinator) { coordinator.stop(view) }
    #else
    func makeUIView(context:Context) -> WKWebView { make(context) }
    func updateUIView(_ view:WKWebView,context:Context) {}
    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) { coordinator.stop(view) }
    #endif

    @MainActor final class Coordinator:NSObject,WKNavigationDelegate,WKUIDelegate {
        let page:OfficialPage
        var observation:Task<Void,Never>?
        init(_ page:OfficialPage) { self.page = page }
        func stop(_ web:WKWebView) {
            observation?.cancel()
            web.navigationDelegate = nil
            web.uiDelegate = nil
            web.stopLoading()
        }
        func webView(_ web:WKWebView,decidePolicyFor action:WKNavigationAction,
                     decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
            let url = action.request.url
            let allowed = url?.scheme == "https" || url?.absoluteString == "about:blank" ||
                (action.targetFrame?.isMainFrame == false && ["data","blob"].contains(url?.scheme ?? ""))
            decisionHandler(allowed ? .allow:.cancel)
        }
        func webView(_ web:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,
                     for action:WKNavigationAction,windowFeatures:WKWindowFeatures) -> WKWebView? {
            if action.targetFrame == nil && action.request.url?.scheme == "https" { web.load(action.request) }
            return nil
        }
        func webView(_ web:WKWebView,didStartProvisionalNavigation navigation:WKNavigation!) {
            observation?.cancel()
            page.loading = true
        }
        func webView(_ web:WKWebView,didFinish navigation:WKNavigation!) {
            page.loading = false
            observation?.cancel()
            // Only observe the site's visible sign-out affordance. Never infer a
            // music entitlement, subscription or synchronized library from it.
            let site = page.site
            let accounts = page.accounts
            observation = Task { @MainActor [weak web] in
                while !Task.isCancelled,let view = web,let origin = view.url,
                      origin.scheme == "https",origin.host == site.officialPage?.host {
                    let script = """
                    return (() => {
                      const visible = e => e.getClientRects().length && getComputedStyle(e).visibility !== 'hidden';
                      const controls = Array.from(document.querySelectorAll('header a,header button,nav a,nav button,a[href*="logout"],.user a,.user button,#g-top a')).filter(visible);
                      const matches = exp => controls.some(e => exp.test(e.innerText.trim()));
                      return matches(/^(退出登录|安全退出|退出帐号|退出账号|登出)$/) ? 1 : matches(/^(登录|立即登录)$/) ? 0 : -1;
                    })()
                    """
                    let status:Int = await withCheckedContinuation { continuation in
                        view.callAsyncJavaScript(script,arguments:[:],in:nil,in:.defaultClient) { result in
                            continuation.resume(returning:((try? result.get()) as? Int) ?? -1)
                        }
                    }
                    guard !Task.isCancelled,view.url == origin else { return }
                    if status >= 0 { accounts.confirm(site,status == 1) }
                    try? await Task.sleep(for:.seconds(2))
                }
            }
        }
        func webView(_ web:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) {
            if (error as NSError).code != NSURLErrorCancelled { page.failed = true; page.loading = false }
        }
        func webView(_ web:WKWebView,didFail navigation:WKNavigation!,withError error:Error) {
            webView(web,didFailProvisionalNavigation:navigation,withError:error)
        }
        func webViewWebContentProcessDidTerminate(_ web:WKWebView) { page.failed = true; page.loading = false }
    }
}

struct OfficialLogin:View {
    let site:Platform
    @Environment(PlatformAccounts.self) private var accounts
    @State private var failed = false
    @State private var loading = true
    var body:some View {
        ZStack {
            if site.officialPage == nil {
                Text(site.unavailableReason)
            } else if failed {
                VStack(spacing:12) {
                    Text("无法打开官方登录页，请检查网络后重试。")
                    Button("重试") { failed = false; loading = true }
                }
            } else { OfficialPage(site:site,accounts:accounts,failed:$failed,loading:$loading) }
            if loading && site.officialPage != nil { ProgressView().allowsHitTesting(false) }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .clipShape(.rect(cornerRadius:16))
    }
}
