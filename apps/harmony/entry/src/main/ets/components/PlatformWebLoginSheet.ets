import { webview } from '@kit.ArkWeb';
import { uiMaterial } from '@kit.ArkUI';
import {
  platformDisplayName,
  parseCookieHeader,
  qqUinFromMap,
  qqPlaybackKeyFromMap,
  kugouUserIdFromMap,
  kugouTokenFromMap,
  kuwoUserIdFromMap,
  kuwoTokenFromMap,
  clearPlatformWebSessionAsync,
} from '../services/PlatformAccountsService';
import { musicButtonPress } from './MaterialControls';
import { TEXT, MUTED, ACCENT, ON_ACCENT } from './Theme';

/**
 * 音乐平台官方网页登录独立页（严格独立组件 + 独立 WebviewController）：
 * - 每次打开均创建全新 WebviewController，彻底杜绝跨平台复用旧 controller 触发 onRenderExited 闪退/自闭；
 * - 所有输入均为打开时快照的只读 @Prop，不受宿主后台同步（accountsStatus / huaweiStatus / playlists / 播控进度）刷新影响，零抖动零抽搐；
 * - 重新登录时记录初始 Cookie 签名，杜绝旧 Cookie 瞬时误捕获关闭登录页；
 * - 渲染进程回收时展示页内重试按钮而非强行踢出页面。
 */
@Component
export struct PlatformWebLoginSheet {
  @Prop platform: string = 'wy';
  @Prop sessionId: number = 0;
  @Prop entryUrl: string = '';
  @Prop relogin: boolean = false;
  onCookieCaptured: (platform: string, cookieHeader: string) => void = () => {};
  onNotify: (msg: string) => void = () => {};
  onClose: () => void = () => {};

  @State private hintText: string = '';
  @State private renderCrashed: boolean = false;
  @State private webReloadSeq: number = 0;
  private controller: webview.WebviewController = new webview.WebviewController();
  private captured: boolean = false;
  private disposed: boolean = false;
  private cookieCheckInFlight: boolean = false;
  private initCookieTimer: number = -1;
  private pollTimer: number = -1;
  private initialCookieSig: string = '';
  private frozenUrl: string = '';

  aboutToAppear(): void {
    this.disposed = false;
    this.captured = false;
    this.renderCrashed = false;
    this.frozenUrl = this.entryUrl || this.defaultEntryUrl();
    this.hintText = '登录完成后将自动同步会员、喜欢与歌单。';

    if (this.platform !== 'hw') {
      // 严禁在 aboutToAppear 同步调用 WebCookieManager.fetchCookieSync，防止冷启动 ArkWeb 引擎初始化期主线程锁死卡死！
      this.initCookieTimer = setTimeout(() => {
        this.initCookieTimer = -1;
        if (this.disposed || this.captured) return;
        this.readCookieHeaderIfReadyAsync().then((existing: string) => {
          if (!this.disposed && !this.captured && !this.initialCookieSig) {
            this.initialCookieSig = existing;
          }
        }).catch(() => {});
      }, 650);
      this.pollTimer = setInterval(() => {
        if (this.disposed || this.captured) {
          this.clearTimers();
          return;
        }
        this.tryCaptureCookies(false).catch(() => {});
      }, 1800);
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearTimers();
  }

  private clearTimers(): void {
    if (this.initCookieTimer >= 0) {
      clearTimeout(this.initCookieTimer);
      this.initCookieTimer = -1;
    }
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private defaultEntryUrl(): string {
    if (this.platform === 'hw') return 'about:blank';
    if (this.platform === 'tx') return 'https://y.qq.com/n/ryqq/profile';
    if (this.platform === 'kg') return 'https://www.kugou.com/';
    if (this.platform === 'kw') return 'https://www.kuwo.cn/';
    return 'https://music.163.com/#/login';
  }

  private cookieDomainsFor(p: string): string[] {
    if (p === 'tx') return ['https://y.qq.com', 'https://u.y.qq.com', 'https://c.y.qq.com'];
    if (p === 'kg') return ['https://www.kugou.com', 'https://m.kugou.com', 'https://vip.kugou.com', 'https://login.kugou.com', 'https://user.kugou.com', 'https://kugou.com'];
    if (p === 'kw') return ['https://www.kuwo.cn', 'https://m.kuwo.cn'];
    return ['https://music.163.com', 'https://interface3.music.163.com'];
  }

  private async fetchCookieWithTimeout(url: string): Promise<string> {
    try {
      return await Promise.race([
        webview.WebCookieManager.fetchCookie(url),
        new Promise<string>((resolve) => setTimeout(() => resolve(''), 2500))
      ]);
    } catch (_) {
      return '';
    }
  }

  private async readCookieHeaderIfReadyAsync(): Promise<string> {
    if (this.platform === 'hw' || this.disposed) return '';
    const urls = this.cookieDomainsFor(this.platform);
    const merged: Record<string, string> = {};
    for (let i = 0; i < urls.length; i += 1) {
      if (this.disposed) return '';
      try {
        const raw = await this.fetchCookieWithTimeout(urls[i]);
        if (!raw) continue;
        const parsed = parseCookieHeader(raw);
        const ks = Object.keys(parsed);
        for (let j = 0; j < ks.length; j += 1) merged[ks[j]] = parsed[ks[j]];
      } catch (_) {}
    }
    const ready = this.platform === 'wy'
      ? Boolean(merged['MUSIC_U'])
      : (this.platform === 'tx'
        ? Boolean(qqUinFromMap(merged) && qqPlaybackKeyFromMap(merged))
        : (this.platform === 'kg'
          ? Boolean(kugouUserIdFromMap(merged) && kugouTokenFromMap(merged))
          : Boolean(kuwoUserIdFromMap(merged) || kuwoTokenFromMap(merged))));
    if (!ready) return '';
    const ks = Object.keys(merged).sort();
    const pairs: string[] = [];
    for (let i = 0; i < ks.length; i += 1) pairs.push(`${ks[i]}=${merged[ks[i]]}`);
    return pairs.join('; ');
  }

  private async tryCaptureCookies(manual: boolean): Promise<boolean> {
    if (this.captured || this.disposed || this.platform === 'hw') return false;
    if (this.cookieCheckInFlight) return false;
    this.cookieCheckInFlight = true;
    try {
      const header = await this.readCookieHeaderIfReadyAsync();
      if (!header || this.captured || this.disposed) return false;
      // 若用户点击「重新网页登录」且进入前浏览器 Cookie 池里已残留旧登录态，自动轮询等待 Cookie 实际变化后再捕获；
      // 用户也可随时手动点击右上角「读取凭证」立即采用当前登录态。
      if (!manual && this.relogin && this.initialCookieSig && header === this.initialCookieSig) {
        return false;
      }
      this.captured = true;
      this.clearTimers();
      this.onCookieCaptured(this.platform, header);
      return true;
    } finally {
      this.cookieCheckInFlight = false;
    }
  }

  private reloadAfterCrash(): void {
    this.controller = new webview.WebviewController();
    this.renderCrashed = false;
    this.webReloadSeq += 1;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(`${platformDisplayName(this.platform)}官方网页登录`)
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(TEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.hintText)
            .fontSize(12)
            .fontColor(MUTED)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)

        if (this.platform !== 'hw') {
          Button('读取凭证')
            .attributeModifier(musicButtonPress)
            .buttonStyle(ButtonStyleMode.TEXTUAL)
            .backgroundColor(Color.Transparent)
            .systemMaterial(uiMaterial.Material.empty)
            .fontColor(ACCENT)
            .onClick(() => {
              this.tryCaptureCookies(true).then((ok: boolean) => {
                if (!ok && !this.disposed && !this.captured) {
                  this.onNotify('尚未检测到完整登录凭证，请先在网页内完成登录');
                }
              }).catch(() => {});
            })
        }
        Button('关闭')
          .attributeModifier(musicButtonPress)
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .backgroundColor(Color.Transparent)
          .systemMaterial(uiMaterial.Material.empty)
          .fontColor(MUTED)
          .onClick(() => {
            this.clearTimers();
            this.onClose();
          })
      }.width('100%').padding({ left: 20, right: 16, top: 18, bottom: 4 })

      if (this.renderCrashed) {
        Column({ space: 12 }) {
          Text('登录页面渲染进程已回收')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(TEXT)
          Text('后台任务并发较多时系统可能暂时回收网页进程，点击下方按钮即可无缝重新加载，无需退回重试。')
            .fontSize(12)
            .fontColor(MUTED)
            .textAlign(TextAlign.Center)
            .padding({ left: 24, right: 24 })
          Button('重新加载登录页')
            .attributeModifier(musicButtonPress)
            .height(40)
            .padding({ left: 20, right: 20 })
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(ON_ACCENT)
            .backgroundColor(ACCENT)
            .borderRadius(20)
            .onClick(() => this.reloadAfterCrash())
        }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
      } else {
        Stack() {
          ForEach([this.webReloadSeq], (_seq: number) => {
            Web({ src: 'about:blank', controller: this.controller })
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .multiWindowAccess(true)
              .allowWindowOpenMethod(true)
              .width('100%')
              .height('100%')
              .borderRadius(18)
              .onControllerAttached(() => {
                if (this.disposed) return;
                if (this.platform !== 'hw') {
                  try {
                    this.controller.setCustomUserAgent('Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36');
                  } catch (_) {}
                }
                try { this.controller.removeCache(true); } catch (_) {}
                clearPlatformWebSessionAsync(this.platform).finally(() => {
                  if (this.disposed || this.captured) return;
                  try {
                    this.controller.loadUrl(this.frozenUrl);
                  } catch (_) {}
                });
              })
              .onWindowNew((event) => {
                if (!this.disposed && event && event.targetUrl && (event.targetUrl.startsWith('http://') || event.targetUrl.startsWith('https://'))) {
                  try { this.controller.loadUrl(event.targetUrl); } catch (_) {}
                }
                try { event.handler.setWebController(null); } catch (_) {}
              })
              .onPageEnd(() => {
                if (this.disposed || this.captured) return;
              if (this.platform !== 'hw') {
                  this.tryCaptureCookies(false).catch(() => {});
                }
              })
              .onRenderExited(() => {
                if (this.disposed || this.captured) return;
                this.renderCrashed = true;
              })
          }, (seq: number) => `web-login:${this.sessionId}:${this.platform}:${seq}`)
        }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, bottom: 20 })
      }
    }
      .width('100%')
      .height('100%')
      .id('platform-web-login-sheet')
  }
}
