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
} from '../services/PlatformAccountsService';
import { buildHuaweiAutofillJs } from '../services/HuaweiMusicService';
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
  @Prop autofillAccount: string = '';
  @Prop autofillPassword: string = '';
  @Prop relogin: boolean = false;
  onHuaweiCallback: (url: string) => void = () => {};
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
  private autofillTimer: number = -1;
  private autofillTicks: number = 0;
  private initialCookieSig: string = '';
  private frozenUrl: string = '';

  aboutToAppear(): void {
    this.disposed = false;
    this.captured = false;
    this.renderCrashed = false;
    this.frozenUrl = this.entryUrl || this.defaultEntryUrl();
    this.hintText = this.platform === 'hw'
      ? (this.autofillAccount
        ? '密码登录器已就绪，正在华为官方页面自动填充登录；如遇图形/短信安全验证请直接在下方完成。'
        : '请在下方官方页面登录华为账号，授权完成后将自动捕获凭证并同步会员与歌单。')
      : '登录完成后将自动捕获本机凭证并同步会员、喜欢与歌单。';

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
    } else if (this.autofillAccount && this.autofillPassword) {
      this.autofillTicks = 0;
      this.autofillTimer = setInterval(() => {
        this.autofillTicks += 1;
        if (this.disposed || this.captured || this.autofillTicks > 20) {
          if (this.autofillTimer >= 0) {
            clearInterval(this.autofillTimer);
            this.autofillTimer = -1;
          }
          return;
        }
        this.runHuaweiAutofillOnce();
      }, 800);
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
    if (this.autofillTimer >= 0) {
      clearInterval(this.autofillTimer);
      this.autofillTimer = -1;
    }
  }

  private defaultEntryUrl(): string {
    if (this.platform === 'hw') return 'https://oauth-login.platform.hicloud.com/';
    if (this.platform === 'tx') return 'https://y.qq.com/n/ryqq/profile';
    if (this.platform === 'kg') return 'https://www.kugou.com/';
    if (this.platform === 'kw') return 'https://www.kuwo.cn/';
    return 'https://music.163.com/#/login';
  }

  private cookieDomainsFor(p: string): string[] {
    if (p === 'tx') return ['https://y.qq.com', 'https://u.y.qq.com', 'https://c.y.qq.com'];
    if (p === 'kg') return ['https://www.kugou.com', 'https://m.kugou.com', 'https://vip.kugou.com'];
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

  private handleHuaweiIntercept(url: string): boolean {
    if (this.platform !== 'hw' || this.captured || this.disposed || !url) return false;
    const isRedirect = url.startsWith('hms://') || url.startsWith('lxmine://')
      || (url.indexOf('redirect_url') >= 0 && (url.indexOf('code=') >= 0 || url.indexOf('access_token=') >= 0 || url.indexOf('error=') >= 0));
    if (!isRedirect) return false;
    this.captured = true;
    this.clearTimers();
    this.onHuaweiCallback(url);
    return true;
  }

  private runHuaweiAutofillOnce(): void {
    if (this.platform !== 'hw' || !this.autofillAccount || !this.autofillPassword || this.captured || this.disposed) return;
    try {
      const curUrl = this.controller.getUrl() || '';
      if (!curUrl || (curUrl.indexOf('huawei.') < 0 && curUrl.indexOf('hicloud.') < 0)) return;
      this.controller.runJavaScript(buildHuaweiAutofillJs(this.autofillAccount, this.autofillPassword))
        .then((res: string) => {
          if (this.disposed) return;
          const clean = (res || '').replace(/^"+|"+$/g, '');
          if (clean === 'challenge') {
            this.hintText = '华为账号触发安全验证，请直接在下方官方页面完成验证后自动续登。';
          } else if (clean === 'invalid') {
            this.hintText = '华为账号或密码不正确，请核对后在页面输入或更新密码登录器。';
          }
        })
        .catch(() => {});
    } catch (_) {}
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
            Web({ src: this.frozenUrl, controller: this.controller })
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .width('100%')
              .height('100%')
              .borderRadius(18)
              .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
                if (this.platform === 'hw') {
                  return this.handleHuaweiIntercept(event.data.getRequestUrl());
                }
                return false;
              })
              .onPageEnd(() => {
                if (this.disposed || this.captured) return;
                if (this.platform === 'hw') {
                  this.runHuaweiAutofillOnce();
                } else {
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
