import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { huks } from '@kit.UniversalKeystoreKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { buffer } from '@kit.ArkTS';
import { Song } from '../model/Song';

export const DEFAULT_HUAWEI_API_HOST: string = 'https://api-drcn.music.dbankcloud.cn';
export const DEFAULT_HUAWEI_OAUTH_AUTHORIZE_URL: string = 'https://oauth-login.platform.hicloud.com/oauth2/v3/authorize';
export const DEFAULT_HUAWEI_OAUTH_TOKEN_URL: string = 'https://oauth-login.cloud.huawei.com/oauth2/v3/token';
export const DEFAULT_HUAWEI_CLIENT_ID: string = '101444301';
export const DEFAULT_HUAWEI_REDIRECT_URI: string = 'hms://redirect_url';
export const DEFAULT_HUAWEI_SCOPES: string = 'openid profile';
export const DEFAULT_HUAWEI_DIGEST_USERNAME: string = 'app-music-baseline';
export const HUAWEI_MUSIC_USER_AGENT: string = 'model=HBN-AL00,brand=HUAWEI,rom=0,emui=0,os=12,apilevel=31,manufacturer=HUAWEI,useBrandCust=false,harmonyApiLevel=0,huaweiOsBrand=';

export interface HuaweiMusicConfig {
  clientId: string;
  clientSecret: string;
  redirectUri: string;
  scopes: string;
  oauthAuthorizeUrl: string;
  oauthTokenUrl: string;
  apiHost: string;
  digestUsername: string;
  digestSecret: string;
  digestMode: string;
  syncFavorites: boolean;
  syncPlaylists: boolean;
  syncRecent: boolean;
  autoSyncOnLogin: boolean;
  mergeFavorites: boolean;
  mergeRecent: boolean;
}

export interface HuaweiMembership {
  isVip: boolean;
  planName: string;
  expireMs: number;
  expireText: string;
  summaryText: string;
  updatedAt: number;
}

export interface HuaweiSyncStats {
  favoriteCount: number;
  ownedPlaylistCount: number;
  savedPlaylistCount: number;
  recentCount: number;
  syncedLists: number;
  syncedTracks: number;
  lastSyncAt: number;
  warnings: string[];
}

export interface HuaweiSavedCredential {
  account: string;
  password: string;
  autoRelogin: boolean;
  updatedAt: number;
}

export interface HuaweiStatusSnapshot {
  configured: boolean;
  digestConfigured: boolean;
  loggedIn: boolean;
  authPending: boolean;
  syncing: boolean;
  config: HuaweiMusicConfig;
  snsUserId: string;
  displayName: string;
  membership: HuaweiMembership | null;
  syncStats: HuaweiSyncStats | null;
  favoriteCount: number;
  recentCount: number;
  hasSavedCredential: boolean;
  savedAccountMasked: string;
  autoReloginEnabled: boolean;
  sessionUpdatedAt: number;
  lastError: string;
}

export interface HuaweiSyncedPlaylistData {
  portableId: string;
  remoteId: string;
  hwKind: string;
  name: string;
  coverUrl: string;
  tracks: Song[];
}

export interface HuaweiSyncResult {
  status: HuaweiStatusSnapshot;
  playlists: HuaweiSyncedPlaylistData[];
}

export interface HuaweiSearchEntity {
  id: string;
  source: string;
  kind: string;
  name: string;
  artist: string;
  cover: string;
  count: number;
}

export interface HuaweiSearchSongsResult {
  items: Song[];
  total: number;
  hasMore: boolean;
}

export interface HuaweiSearchEntitiesResult {
  items: HuaweiSearchEntity[];
  total: number;
  hasMore: boolean;
}

export interface HuaweiFeedPlaylistItem {
  id: string;
  name: string;
  cover: string;
  count: number;
  playCount: number;
  source: string;
  kind: string;
}

export interface HuaweiHomeFeedSlice {
  recommend: HuaweiFeedPlaylistItem[];
  hot: HuaweiFeedPlaylistItem[];
  charts: HuaweiFeedPlaylistItem[];
  newSongs: Song[];
}

interface EndpointSpec {
  method: string;
  path: string;
  session: boolean;
}

interface QueryPair {
  key: string;
  value: string;
}

interface CachedPlaylistMeta {
  id: string;
  hwKind: string;
  name: string;
  cover: string;
  count: number;
}

interface PersistedOAuth {
  accessToken: string;
  refreshToken: string;
  expiresAt: number;
  idToken: string;
}

interface PersistedSession {
  token: string;
  snsUserID: string;
  updatedAt?: number;
}

interface PersistedAccount {
  displayName: string;
}

interface PersistedVaultEnvelope {
  v: number;
  mode: string;
  iv: string;
  tag: string;
  data: string;
  maskedAccount: string;
  autoRelogin: boolean;
  updatedAt: number;
}

interface PersistedHuaweiState {
  config?: Partial<HuaweiMusicConfig>;
  oauth?: Partial<PersistedOAuth>;
  session?: Partial<PersistedSession>;
  account?: Partial<PersistedAccount>;
  membership?: HuaweiMembership | null;
  syncStats?: HuaweiSyncStats | null;
  cachedFavorites?: Song[];
  localAddedFavorites?: Song[];
  localRemovedFavKeys?: string[];
  cachedRecent?: Song[];
  cachedPlaylistsMeta?: CachedPlaylistMeta[];
  manuallyLoggedOut?: boolean;
}

interface HttpCallResult {
  status: number;
  body: string;
}

interface FavoritesPageResult {
  items: Record<string, Object>[];
  hasMore: boolean;
}

interface PlaylistTracksFetchResult {
  name: string;
  cover: string;
  tracks: Song[];
}

interface FavoriteExistsResult {
  exist: boolean;
  checked: boolean;
}

export interface HuaweiBidirectionalFavResult {
  added: boolean;
  cloudSynced: boolean;
  note: string;
}

export interface HuaweiCreatePlaylistResult {
  playlist: HuaweiSyncedPlaylistData | null;
  cloudSynced: boolean;
  note: string;
}

export interface HuaweiCloudOpResult {
  cloudSynced: boolean;
  note: string;
}

export interface HuaweiPlayUrlResult {
  url: string;
  isVip: boolean;
}

const ENDPOINTS: Record<string, EndpointSpec> = {
  'search': { method: 'POST', path: '/music-search-service/v10/service/fuzzysearch', session: false },
  'song-detail': { method: 'GET', path: '/music-metacontent-service/v1/service/song/detail/bysongcode', session: false },
  'artist-detail': { method: 'GET', path: '/music-metacontent-service/v1/service/artist/detail/byartistcode', session: false },
  'artist-songs': { method: 'GET', path: '/music-metacontent-service/v1/service/song/simple/byartistcode', session: false },
  'album-detail': { method: 'GET', path: '/music-metacontent-service/v1/service/album/detail/byalbumcode', session: false },
  'favorites': { method: 'POST', path: '/music-userbehavior-service/v3/service/favorite/simple/all', session: true },
  'favorites-v5': { method: 'POST', path: '/music-userbehavior-service/v5/service/favorite/simple/all', session: true },
  'favorite-exists': { method: 'GET', path: '/music-userbehavior-service/v1/service/favorite/simple/exist', session: true },
  'favorite-create': { method: 'POST', path: '/music-userbehavior-service/v1/service/favorite/create', session: true },
  'favorite-delete': { method: 'POST', path: '/music-userbehavior-service/v1/service/favorite/delete', session: true },
  'recent': { method: 'GET', path: '/music-userbehavior-service/v1/service/recentlyplayed/query', session: true },
  'owned-playlist': { method: 'POST', path: '/music-userbehavior-service/v4/service/playlist/detail/all', session: true },
  'owned-playlist-v1': { method: 'GET', path: '/music-userbehavior-service/v1/service/playlist/detail/all', session: true },
  'playlist-create': { method: 'POST', path: '/music-userbehavior-service/v1/service/playlist/create', session: true },
  'playlist-delete': { method: 'POST', path: '/music-userbehavior-service/v1/service/playlist/delete', session: true },
  'playlist-song-create': { method: 'POST', path: '/music-userbehavior-service/v1/service/playlist/song/create', session: true },
  'playlist-song-delete': { method: 'POST', path: '/music-userbehavior-service/v1/service/playlist/song/delete', session: true },
  'saved-playlist': { method: 'GET', path: '/music-operation-service/v3/service/musiclist/detail/bymusiclistid', session: true },
  'play-song': { method: 'POST', path: '/music-play-service/v3/service/file/bycontentcode', session: true },
  'subscription': { method: 'GET', path: '/music-order-service/v4/service/subscription/detail', session: true },
  'music-session': { method: 'POST', path: '/music-odpapp-service/v5/service/userinfo/loginex', session: false },
};

const PAGE_LIMIT: number = 50;
const MAX_RESPONSE_BYTES: number = 16 * 1024 * 1024;
const HUKS_VAULT_ALIAS: string = 'lxmine_hw_vault_v1';
const HUKS_VAULT_AAD: string = 'lxmine-hw-vault-aad-v1';
const SESSION_PROACTIVE_REFRESH_MS: number = 10 * 60 * 1000;
const OAUTH_REFRESH_LEAD_MS: number = 10 * 60 * 1000;
const SILENT_RELOGIN_COOLDOWN_MS: number = 3 * 60 * 1000;
const HUAWEI_AUTH_EXPIRED_CODES: Set<string> = new Set<string>([
  '401', '403', '000401', '000403',
  '1101', '1102', '1107', '1203',
  '001001', '001002', '001003',
  '100001', '100002', '100003', '100005', '100006', '100007',
  '100101', '100102', '300001', '990000', '990006',
]);

export function isHuaweiPreviewResponse(doc: Record<string, Object> | null, url: string = ''): boolean {
  const u = (url || '').trim();
  if (u && (/\/preview\//i.test(u) || /-64k-ftd-p\.(mp3|m4a)/i.test(u) || /-p\.(mp3|m4a|flac)(\?|$)/i.test(u))) {
    return true;
  }
  if (doc) {
    if (doc['isAudition'] === true || asNumber(doc['auditionFlag'], 0) === 1) return true;
    const flagStr = asString(doc['auditionFlag']).trim().toLowerCase();
    if (flagStr === 'true' || flagStr === '1') return true;
    // 华为 bycontentcode 实测协议：type === '1' 为完整音频（即使同时附带 auditionTime/auditionEnd 高潮试听区间元数据），
    // type === '2' 才表示试听片段；仅当未返回 type 且存在 auditionTime/auditionEnd 时兜底判为试听。
    const docType = asString(doc['type']).trim().toLowerCase();
    if (docType === '2') return true;
    if (docType === '1' || docType.indexOf('flac') >= 0 || docType.indexOf('mp3') >= 0 || docType.indexOf('mpeg') >= 0) {
      return false;
    }
    if (asNumber(doc['auditionTime'], 0) > 0 || asNumber(doc['auditionEnd'], 0) > 0) return true;
  }
  return false;
}

export function isHuaweiAuthExpiredError(status: number, code: string = '', desc: string = ''): boolean {
  if (status === 401 || status === 403) return true;
  if (code && HUAWEI_AUTH_EXPIRED_CODES.has(code.trim())) return true;
  const text = (desc || '').toLowerCase();
  if (text && /token|session|expire|invalid.?auth|unauth|not.?login|login.?again|relogin|失效|过期|未登录|重新登录|登录态|认证失败|鉴权失败|会话/.test(text)) {
    return true;
  }
  return false;
}

export function maskHuaweiAccount(raw: string): string {
  const s = (raw || '').trim();
  if (!s) return '';
  const at = s.indexOf('@');
  if (at > 0 && at < s.length - 1) {
    const local = s.substring(0, at);
    const domain = s.substring(at + 1);
    const masked = local.length <= 2 ? `${local.charAt(0)}***` : `${local.charAt(0)}***${local.charAt(local.length - 1)}`;
    return `${masked}@${domain}`;
  }
  if (/^\+?\d{7,}$/.test(s)) {
    return `${s.substring(0, 3)}****${s.substring(s.length - 4)}`;
  }
  if (s.length <= 2) return `${s.charAt(0)}*`;
  return `${s.substring(0, 2)}***${s.substring(s.length - 2)}`;
}

export function buildHuaweiAutofillJs(account: string, password: string): string {
  const accJson = JSON.stringify(account);
  const pwdJson = JSON.stringify(password);
  return `(function(){
    try {
      var account = ${accJson};
      var password = ${pwdJson};
      var txt = (document.body && document.body.innerText || '').slice(0, 6000);
      var hasVis = function(sel) {
        var list = document.querySelectorAll(sel);
        for (var i = 0; i < list.length; i++) {
          var el = list[i], r = el.getBoundingClientRect(), st = window.getComputedStyle(el);
          if (r.width > 12 && r.height > 12 && st.visibility !== 'hidden' && st.display !== 'none' && Number(st.opacity || 1) > 0.05) return true;
        }
        return false;
      };
      if (/账号或密码错误|密码错误|密码不正确|帐号或密码错误/.test(txt)) return 'invalid';
      var strictSels = [
        'iframe[src*="captcha"]','iframe[src*="geetest"]','[class*="sliderVerify"]','[class*="captchaBox"]',
        'input[name*="authCode"]','input[name*="smsCode"]','input[placeholder*="短信验证码"]','input[placeholder*="邮箱验证码"]','input[placeholder*="图形验证码"]'
      ];
      for (var s = 0; s < strictSels.length; s++) { if (hasVis(strictSels[s])) return 'challenge'; }
      var isVis = function(el) {
        if (!el || el.disabled || el.readOnly) return false;
        var r = el.getBoundingClientRect(), st = window.getComputedStyle(el);
        return r.width > 32 && r.height > 14 && st.visibility !== 'hidden' && st.display !== 'none' && Number(st.opacity || 1) > 0.05;
      };
      var pwdEl = document.querySelector('input[ht="input_pwdlogin_pwd"]');
      if (!isVis(pwdEl)) {
        var pwds = Array.prototype.slice.call(document.querySelectorAll('input[type="password"]')).filter(isVis);
        pwdEl = pwds.length ? pwds[0] : null;
      }
      var explicitChallengeRe = /请完成安全验证|需要安全验证|拖动滑块|拼图验证|图形验证|双重验证|二次验证|验证您的身份|身份验证|请输入短信验证码|请输入邮箱验证码|请输入图形验证码/;
      if (!pwdEl) {
        var tabs = Array.prototype.slice.call(document.querySelectorAll('a,button,span,div,[role="tab"]'));
        for (var t = 0; t < tabs.length; t++) {
          var label = (tabs[t].textContent || '').trim();
          if (label.length >= 2 && label.length <= 14 && /密码登录|账号密码|帐号密码/.test(label) && !window.__lxHwSwitchedTab) {
            window.__lxHwSwitchedTab = true;
            tabs[t].click();
            return 'switching';
          }
        }
        if (explicitChallengeRe.test(txt)) return 'challenge';
        return 'waiting';
      }
      if (window.__lxHwAutofillSubmitted) {
        if (explicitChallengeRe.test(txt)) return 'challenge';
        return 'submitted';
      }
      var acctEl = document.querySelector('input[ht="input_pwdlogin_account"]');
      if (!isVis(acctEl)) {
        var accts = Array.prototype.slice.call(document.querySelectorAll('input[type="text"],input[type="tel"],input[type="email"],input:not([type])')).filter(function(el){
          if (!isVis(el)) return false;
          var m = ((el.name||'')+' '+(el.id||'')+' '+(el.placeholder||'')+' '+(el.getAttribute('ht')||'')).toLowerCase();
          return !/captcha|verify|code|search/.test(m);
        });
        acctEl = accts.length ? accts[0] : null;
      }
      if (!acctEl) return 'waiting';
      var setVal = function(el, v) {
        var d = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
        if (d && d.set) d.set.call(el, v); else el.value = v;
        el.dispatchEvent(new Event('input', { bubbles: true }));
        el.dispatchEvent(new Event('change', { bubbles: true }));
        el.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true, key: 'a' }));
      };
      if (acctEl.value !== account) { acctEl.focus(); setVal(acctEl, account); }
      if (pwdEl.value !== password) { pwdEl.focus(); setVal(pwdEl, password); }
      var btns = Array.prototype.slice.call(document.querySelectorAll('.hwid-login-btn,button,input[type="submit"],[role="button"],.hwid-btn,.hwid-btn-primary')).filter(function(el){
        var r = el.getBoundingClientRect(), st = window.getComputedStyle(el);
        return r.width > 36 && r.height > 20 && st.visibility !== 'hidden' && st.display !== 'none';
      });
      var sub = null;
      for (var b = 0; b < btns.length; b++) {
        var bt = (btns[b].textContent || btns[b].value || '').trim();
        var cls = String(btns[b].className || '') + ' ' + String(btns[b].getAttribute('ht') || '');
        if (/取消|注册|忘记|扫码|短信|验证码/.test(bt)) continue;
        if (/^登录$|^登\\s*录$|sign\\s*in|log\\s*in/i.test(bt) || /hwid-login-btn|btn-primary|login_btn|submit/i.test(cls)) { sub = btns[b]; break; }
      }
      if (!sub) return 'filled';
      if (sub.disabled || /disabled/i.test(String(sub.className || ''))) {
        try { pwdEl.blur(); } catch(_) {}
        return 'waiting';
      }
      window.__lxHwAutofillSubmitted = true;
      setTimeout(function(){ try { sub.click(); } catch(_){} }, 160);
      return 'submitting';
    } catch(e) { return 'error'; }
  })()`;
}

export function defaultHuaweiConfig(): HuaweiMusicConfig {
  return {
    clientId: DEFAULT_HUAWEI_CLIENT_ID,
    clientSecret: '',
    redirectUri: DEFAULT_HUAWEI_REDIRECT_URI,
    scopes: DEFAULT_HUAWEI_SCOPES,
    oauthAuthorizeUrl: DEFAULT_HUAWEI_OAUTH_AUTHORIZE_URL,
    oauthTokenUrl: DEFAULT_HUAWEI_OAUTH_TOKEN_URL,
    apiHost: DEFAULT_HUAWEI_API_HOST,
    digestUsername: DEFAULT_HUAWEI_DIGEST_USERNAME,
    digestSecret: '',
    digestMode: 'baseline',
    syncFavorites: true,
    syncPlaylists: true,
    syncRecent: true,
    autoSyncOnLogin: true,
    mergeFavorites: false,
    mergeRecent: false,
  };
}

export function normalizeHuaweiConfig(raw?: Partial<HuaweiMusicConfig>): HuaweiMusicConfig {
  const base = defaultHuaweiConfig();
  if (!raw) return base;
  const modeRaw = (raw.digestMode ?? base.digestMode).trim().toLowerCase();
  const mode = (modeRaw === 'wsse-sha256' || modeRaw === 'hmac-sha256') ? modeRaw : 'baseline';
  const rawClient = (raw.clientId ?? '').trim();
  const effectiveClient = (!rawClient || rawClient === '6917621881923326327') ? DEFAULT_HUAWEI_CLIENT_ID : rawClient;
  const rawRedirect = (raw.redirectUri ?? base.redirectUri).trim();
  const lowerRedir = rawRedirect.toLowerCase();
  const effectiveRedirect = (!rawRedirect || lowerRedir === 'lxmine://huawei-auth' || lowerRedir === 'http://127.0.0.1:43881/callback')
    ? DEFAULT_HUAWEI_REDIRECT_URI
    : rawRedirect;
  const rawAuthUrl = (raw.oauthAuthorizeUrl ?? base.oauthAuthorizeUrl).trim().replace(/\/+$/, '');
  const effectiveAuthUrl = (!rawAuthUrl || rawAuthUrl.toLowerCase() === 'https://oauth-login.cloud.huawei.com/oauth2/v3/authorize')
    ? DEFAULT_HUAWEI_OAUTH_AUTHORIZE_URL
    : rawAuthUrl;
  return {
    clientId: effectiveClient,
    clientSecret: (raw.clientSecret ?? base.clientSecret).trim(),
    redirectUri: effectiveRedirect,
    scopes: (raw.scopes ?? base.scopes).trim() || DEFAULT_HUAWEI_SCOPES,
    oauthAuthorizeUrl: effectiveAuthUrl,
    oauthTokenUrl: (raw.oauthTokenUrl ?? base.oauthTokenUrl).trim().replace(/\/+$/, '') || DEFAULT_HUAWEI_OAUTH_TOKEN_URL,
    apiHost: (raw.apiHost ?? base.apiHost).trim().replace(/\/+$/, '') || DEFAULT_HUAWEI_API_HOST,
    digestUsername: (raw.digestUsername ?? '').trim() || DEFAULT_HUAWEI_DIGEST_USERNAME,
    digestSecret: (raw.digestSecret ?? base.digestSecret).trim(),
    digestMode: mode,
    syncFavorites: raw.syncFavorites !== false,
    syncPlaylists: raw.syncPlaylists !== false,
    syncRecent: raw.syncRecent !== false,
    autoSyncOnLogin: raw.autoSyncOnLogin !== false,
    mergeFavorites: raw.mergeFavorites === true,
    mergeRecent: raw.mergeRecent === true,
  };
}

function asRecord(value: Object | undefined | null): Record<string, Object> | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  return value as Record<string, Object>;
}

function asString(value: Object | undefined | null): string {
  if (value === undefined || value === null) return '';
  if (typeof value === 'string') return value.trim();
  if (typeof value === 'number' || typeof value === 'boolean') return String(value);
  return '';
}

function asNumber(value: Object | undefined | null, fallback: number = 0): number {
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  if (typeof value === 'string') {
    const n = Number(value);
    if (Number.isFinite(n)) return n;
  }
  return fallback;
}

function firstText(values: string[]): string {
  for (const v of values) {
    const trimmed = v.trim();
    if (trimmed.length > 0) return trimmed;
  }
  return '';
}

function randomBytes(length: number): Uint8Array {
  try {
    const rand = cryptoFramework.createRandom();
    return rand.generateRandomSync(length).data;
  } catch (_) {
    const arr = new Uint8Array(length);
    for (let i = 0; i < length; i += 1) arr[i] = Math.floor(Math.random() * 256);
    return arr;
  }
}

function bytesToHex(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i += 1) {
    out += bytes[i].toString(16).padStart(2, '0');
  }
  return out;
}

function bytesToBase64Url(bytes: Uint8Array): string {
  return buffer.from(bytes).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

async function sha256Bytes(text: string): Promise<Uint8Array> {
  const md = cryptoFramework.createMd('SHA256');
  const raw = new Uint8Array(buffer.from(text, 'utf-8').buffer);
  await md.update({ data: raw });
  const digest = await md.digest();
  return digest.data;
}

async function hmacSha256Hex(secret: string, message: string): Promise<string> {
  const keyBlob: cryptoFramework.DataBlob = { data: new Uint8Array(buffer.from(secret, 'utf-8').buffer) };
  const symGen = cryptoFramework.createSymKeyGenerator('HMAC');
  const symKey = await symGen.convertKey(keyBlob);
  const mac = cryptoFramework.createMac('SHA256');
  await mac.init(symKey);
  await mac.update({ data: new Uint8Array(buffer.from(message, 'utf-8').buffer) });
  const res = await mac.doFinal();
  return bytesToHex(res.data);
}

function escDigest(value: string): string {
  return value.replace(/\\/g, '\\\\').replace(/"/g, '\\"');
}

function formatUtcRfc3339(): string {
  return new Date().toISOString().replace(/\.\d{3}Z$/, 'Z');
}

function upgradeHttps(raw: string): string {
  const s = raw.trim();
  if (!s) return '';
  if (s.startsWith('//')) return `https:${s}`;
  if (s.toLowerCase().startsWith('http://')) return `https://${s.substring(7)}`;
  return s.toLowerCase().startsWith('https://') ? s : '';
}

function pickPicture(pic: Record<string, Object> | null): string {
  if (!pic) return '';
  return upgradeHttps(firstText([
    asString(pic['bigImgURL']),
    asString(pic['middleImgURL']),
    asString(pic['smallImgURL']),
    asString(pic['bigImgUrl']),
    asString(pic['middleImgUrl']),
    asString(pic['smallImgUrl']),
    asString(pic['bImg']),
    asString(pic['mImg']),
    asString(pic['sImg']),
    asString(pic['url']),
  ]));
}

function extractCoverUrl(obj: Record<string, Object> | null): string {
  if (!obj) return '';
  const albumPair = asRecord(obj['albumNamePair']);
  const contentEx = asRecord(obj['contentExInfo']);
  const songInfo = asRecord(obj['songInfo']);
  const songSimple = asRecord(obj['songSimpleInfo']);
  const playListInfo = asRecord(obj['playListInfo']);
  return firstText([
    pickPicture(asRecord(obj['picture'])),
    pickPicture(asRecord(obj['pic'])),
    upgradeHttps(firstText([asString(obj['coverUrl']), asString(obj['cover']), asString(obj['picUrl']), asString(obj['imgUrl']), asString(obj['bImg']), asString(obj['mImg']), asString(obj['sImg'])])),
    pickPicture(playListInfo ? asRecord(playListInfo['picture']) : null),
    pickPicture(playListInfo ? asRecord(playListInfo['pic']) : null),
    pickPicture(albumPair ? asRecord(albumPair['picture']) : null),
    pickPicture(contentEx ? asRecord(contentEx['picture']) : null),
    pickPicture(songInfo ? asRecord(songInfo['picture']) : null),
    pickPicture(songSimple ? asRecord(songSimple['picture']) : null),
  ]);
}

function extractArtists(obj: Record<string, Object> | null): string {
  if (!obj) return '';
  const fields: string[] = ['artistNamePairs', 'artists', 'arts', 'singerList', 'singers'];
  for (const field of fields) {
    const raw = obj[field];
    if (!Array.isArray(raw) || raw.length === 0) continue;
    const names: string[] = [];
    for (let i = 0; i < raw.length; i += 1) {
      const entry = raw[i] as Object;
      if (typeof entry === 'string') {
        const s = entry.trim();
        if (s) names.push(s);
      } else {
        const rec = asRecord(entry);
        if (rec) {
          const n = firstText([asString(rec['name']), asString(rec['artistName']), asString(rec['singerName']), asString(rec['NM'])]);
          if (n) names.push(n);
        }
      }
    }
    if (names.length > 0) return names.join(' / ');
  }
  return firstText([asString(obj['singerName']), asString(obj['artistName']), asString(obj['artNM']), asString(obj['singer']), asString(obj['artist'])]);
}

function parseExInfoRecord(raw: Object | undefined | null): Record<string, Object> | null {
  if (!raw) return null;
  if (typeof raw === 'string') {
    const s = raw.trim();
    if (s.startsWith('{')) {
      try { return asRecord(JSON.parse(s) as Object); } catch (_) { return null; }
    }
    return null;
  }
  return asRecord(raw);
}

function normalizeSong(raw: Record<string, Object> | null): Song | null {
  if (!raw) return null;
  const inner = asRecord(raw['songSimpleInfo']) ?? asRecord(raw['songInfo']) ?? raw;
  const ex = parseExInfoRecord(raw['contentExInfo']) ?? parseExInfoRecord(inner['contentExInfo']);
  const id = firstText([
    asString(inner['songCode']), asString(inner['songID']), asString(inner['songId']),
    asString(inner['ID']), asString(raw['ID']),
    asString(raw['contentID']), asString(raw['contentId']), asString(inner['id']), asString(raw['id']),
  ]);
  const name = firstText([
    asString(inner['songName']), asString(inner['name']), asString(inner['title']),
    asString(inner['NM']), asString(raw['NM']),
    asString(raw['contentName']), ex ? asString(ex['songName']) : '', ex ? asString(ex['name']) : '',
  ]);
  if (!id || !name) return null;
  const singer = firstText([extractArtists(inner), extractArtists(ex), extractArtists(raw), '未知歌手']);
  const albumPair = asRecord(inner['albumNamePair']);
  const albumObj = asRecord(inner['album']);
  const albumName = firstText([
    albumPair ? asString(albumPair['name']) : '',
    asString(inner['albumName']),
    asString(inner['albNM']),
    asString(raw['albNM']),
    albumObj ? asString(albumObj['albumName']) : '',
    ex ? asString(ex['albumName']) : '',
    asString(raw['albumName']),
  ]);
  const albumId = firstText([
    albumPair ? asString(albumPair['code']) : '',
    albumPair ? asString(albumPair['id']) : '',
    asString(inner['albumCode']),
    asString(inner['albumId']),
    asString(inner['alID']),
    asString(raw['alID']),
  ]);
  const durRaw = asNumber(
    inner['durationMs'],
    asNumber(inner['duration'], asNumber(inner['songLength'], asNumber(inner['dur'], asNumber(inner['len'], ex ? asNumber(ex['duration'], 0) : 0))))
  );
  const durationMs = (durRaw > 0 && durRaw < 10000) ? Math.round(durRaw * 1000) : Math.max(0, Math.round(durRaw));
  const coverUrl = firstText([extractCoverUrl(inner), extractCoverUrl(raw), extractCoverUrl(ex)]);
  return {
    source: 'hw',
    id,
    name,
    singer,
    albumName,
    albumId,
    durationMs,
    qualitys: ['128k', '320k', 'flac'],
    coverUrl,
  };
}

function formatDateYmd(ms: number): string {
  const d = new Date(ms);
  if (Number.isNaN(d.getTime())) return '';
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function parseValidDateUtcMs(raw: string): number {
  const s = raw.trim();
  if (/^\d{14}$/.test(s)) {
    const y = Number(s.substring(0, 4));
    const mo = Number(s.substring(4, 6)) - 1;
    const d = Number(s.substring(6, 8));
    const h = Number(s.substring(8, 10));
    const mi = Number(s.substring(10, 12));
    const sec = Number(s.substring(12, 14));
    const ms = Date.UTC(y, mo, d, h, mi, sec);
    return Number.isFinite(ms) ? ms : 0;
  }
  const n = Number(s);
  if (!Number.isFinite(n) || n <= 0) return 0;
  return n < 1000000000000 ? n * 1000 : n;
}

function parseSubscription(doc: Record<string, Object>): HuaweiMembership {
  const listRaw = doc['domainSubInfos'];
  const now = Date.now();
  let bestActive = false;
  let bestTier = 0;
  let bestName = '非会员 / 免费用户';
  let bestExpire = 0;
  let bestExpireText = '';
  if (Array.isArray(listRaw)) {
    for (let i = 0; i < listRaw.length; i += 1) {
      const entry = asRecord(listRaw[i] as Object);
      if (!entry) continue;
      const domainType = asString(entry['domainType']);
      const subInfos = entry['subInfos'];
      if (Array.isArray(subInfos) && subInfos.length > 0) {
        for (let j = 0; j < subInfos.length; j += 1) {
          const sub = asRecord(subInfos[j] as Object);
          if (!sub) continue;
          const prod = asRecord(sub['productInfo']) ?? sub;
          const pType = asString(prod['productType']);
          const isSplit = asString(prod['isSplitProduct']) === '1';
          const validStr = firstText([asString(sub['validDate']), asString(sub['endTime']), asString(prod['validDate'])]);
          const expireMs = parseValidDateUtcMs(validStr);
          if (expireMs > 0 && expireMs <= now) continue;
          let tier = 0;
          let fallbackLabel = '';
          if (pType === '30') { tier = 3; fallbackLabel = '华为音乐超钻会员'; }
          else if (pType === '6' || domainType === '6') { tier = 2; fallbackLabel = '华为音乐超级音乐会员'; }
          else if (pType === '1' || isSplit || domainType === '1') { tier = 1; fallbackLabel = '华为音乐会员'; }
          if (tier <= 0) continue;
          const explicitName = firstText([asString(prod['productName']), asString(sub['productName']), fallbackLabel]);
          if (!bestActive || tier > bestTier || (tier === bestTier && expireMs >= bestExpire)) {
            bestActive = true;
            bestTier = tier;
            bestName = explicitName;
            bestExpire = expireMs;
            bestExpireText = expireMs > 0 ? formatDateYmd(expireMs) : validStr;
          }
        }
      }
      const name = firstText([
        asString(entry['productName']), asString(entry['packageName']),
        asString(entry['vipName']), asString(entry['domainName']),
        domainType === '6' ? '华为音乐超级音乐 VIP' : '华为音乐 VIP',
      ]);
      const expireNum = asNumber(entry['endTime'], asNumber(entry['expireTime'], asNumber(entry['validEndTime'], 0)));
      const expireMs = (expireNum > 0 && expireNum < 1000000000000) ? expireNum * 1000 : expireNum;
      const statusStr = firstText([asString(entry['subStatus']), asString(entry['status']), asString(entry['isVip'])]).toLowerCase();
      const explicitActive = statusStr === 'true' || statusStr === '1' || statusStr === 'active' || statusStr === 'valid' || statusStr === 'normal';
      const explicitInactive = statusStr === 'false' || statusStr === '0' || statusStr === 'expired' || statusStr === 'inactive' || statusStr === 'none';
      const active = explicitActive ? (expireMs <= 0 || expireMs > now) : (!explicitInactive && expireMs > now);
      const tier = domainType === '6' ? 2 : 1;
      if (active && (!bestActive || tier > bestTier || (tier === bestTier && expireMs >= bestExpire))) {
        bestActive = true;
        bestTier = tier;
        bestName = name;
        bestExpire = expireMs;
        bestExpireText = expireMs > 0 ? formatDateYmd(expireMs) : asString(entry['expirationDate']);
      }
    }
  }
  const summaryText = bestActive
    ? `${bestName}${bestExpireText ? `（至 ${bestExpireText}）` : ''}`
    : '非会员（可正常同步歌单与收藏）';
  return {
    isVip: bestActive,
    planName: bestName,
    expireMs: bestExpire,
    expireText: bestExpireText,
    summaryText,
    updatedAt: now,
  };
}

function decodeJwtDisplayName(jwt: string): string {
  const parts = jwt.split('.');
  if (parts.length < 2) return '';
  try {
    const padded = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const padLen = (4 - (padded.length % 4)) % 4;
    const text = buffer.from(padded + '='.repeat(padLen), 'base64').toString('utf-8');
    const payload = asRecord(JSON.parse(text) as Object);
    if (!payload) return '';
    return firstText([asString(payload['display_name']), asString(payload['name']), asString(payload['nickname']), asString(payload['sub'])]);
  } catch (_) {
    return '';
  }
}

function parseQueryMap(raw: string): Map<string, string> {
  const map = new Map<string, string>();
  const qIndex = raw.indexOf('?');
  const hIndex = raw.indexOf('#');
  const queryPart = qIndex >= 0 ? raw.substring(qIndex + 1, hIndex > qIndex ? hIndex : raw.length) : raw;
  const hashPart = hIndex >= 0 ? raw.substring(hIndex + 1) : '';
  const chunks = (queryPart + (hashPart ? `&${hashPart}` : '')).split('&');
  for (const chunk of chunks) {
    const eq = chunk.indexOf('=');
    if (eq <= 0) continue;
    const k = chunk.substring(0, eq).trim();
    const v = chunk.substring(eq + 1).trim();
    if (!k) continue;
    try {
      if (!map.has(k)) map.set(k, decodeURIComponent(v.replace(/\+/g, ' ')));
    } catch (_) {
      if (!map.has(k)) map.set(k, v);
    }
  }
  return map;
}

class HuaweiMusicController {
  private prefs: preferences.Preferences | null = null;
  private config: HuaweiMusicConfig = defaultHuaweiConfig();
  private oauthAccessToken: string = '';
  private oauthRefreshToken: string = '';
  private oauthExpiresAt: number = 0;
  private oauthIdToken: string = '';
  private sessionToken: string = '';
  private sessionUpdatedAt: number = 0;
  private snsUserId: string = '';
  private displayName: string = '';
  private membership: HuaweiMembership | null = null;
  private syncStats: HuaweiSyncStats | null = null;
  private cachedFavorites: Song[] = [];
  private localAddedFavorites: Song[] = [];
  private localRemovedFavKeys: Set<string> = new Set<string>();
  private cachedRecent: Song[] = [];
  private cachedPlaylistsMeta: CachedPlaylistMeta[] = [];
  private manuallyLoggedOut: boolean = false;
  private hasSavedCredential: boolean = false;
  private savedAccountMasked: string = '';
  private autoReloginEnabled: boolean = false;
  private lastSilentReloginAt: number = 0;
  private refreshPromise: Promise<void> | null = null;
  private blockedCdnHosts: Map<string, number> = new Map<string, number>();
  private lastError: string = '';
  private syncing: boolean = false;
  private pendingState: string = '';
  private pendingVerifier: string = '';
  private pendingRedirectUri: string = '';
  silentReloginHandler: (() => Promise<boolean>) | null = null;

  async init(context: common.UIAbilityContext): Promise<void> {
    if (!this.prefs) {
      this.prefs = await preferences.getPreferences(context, 'lxmine-huawei');
    }
    const raw = await this.prefs.get('state', '');
    if (typeof raw === 'string' && raw.trim().length > 0) {
      try {
        const parsed = JSON.parse(raw) as PersistedHuaweiState;
        this.config = normalizeHuaweiConfig(parsed.config);
        if (parsed.oauth) {
          this.oauthAccessToken = parsed.oauth.accessToken ?? '';
          this.oauthRefreshToken = parsed.oauth.refreshToken ?? '';
          this.oauthExpiresAt = parsed.oauth.expiresAt ?? 0;
          this.oauthIdToken = parsed.oauth.idToken ?? '';
        }
        if (parsed.session) {
          this.sessionToken = parsed.session.token ?? '';
          this.snsUserId = parsed.session.snsUserID ?? '';
          this.sessionUpdatedAt = parsed.session.updatedAt ?? 0;
        }
        if (parsed.account) {
          this.displayName = parsed.account.displayName ?? '';
        }
        this.membership = parsed.membership ?? null;
        this.syncStats = parsed.syncStats ?? null;
        this.cachedFavorites = Array.isArray(parsed.cachedFavorites) ? parsed.cachedFavorites : [];
        this.localAddedFavorites = Array.isArray(parsed.localAddedFavorites) ? parsed.localAddedFavorites : [];
        this.localRemovedFavKeys = new Set<string>(Array.isArray(parsed.localRemovedFavKeys) ? parsed.localRemovedFavKeys : []);
        this.cachedRecent = Array.isArray(parsed.cachedRecent) ? parsed.cachedRecent : [];
        this.cachedPlaylistsMeta = Array.isArray(parsed.cachedPlaylistsMeta) ? parsed.cachedPlaylistsMeta : [];
        this.manuallyLoggedOut = parsed.manuallyLoggedOut === true;
      } catch (_) {}
    }
    await this.loadVaultSummary();
  }

  private async ensureHuksVaultKey(): Promise<void> {
    const emptyOpts: huks.HuksOptions = { properties: [] };
    let exists = false;
    try {
      exists = await huks.hasKeyItem(HUKS_VAULT_ALIAS, emptyOpts);
    } catch (_) {
      exists = false;
    }
    if (exists) return;
    const genProps: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT | huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
    ];
    await huks.generateKeyItem(HUKS_VAULT_ALIAS, { properties: genProps });
  }

  private async loadVaultSummary(): Promise<void> {
    if (!this.prefs) return;
    try {
      const raw = await this.prefs.get('vault_v1', '');
      if (typeof raw !== 'string' || !raw.trim()) {
        this.hasSavedCredential = false;
        this.savedAccountMasked = '';
        this.autoReloginEnabled = false;
        return;
      }
      const env = JSON.parse(raw) as PersistedVaultEnvelope;
      this.hasSavedCredential = Boolean(env && env.data && env.maskedAccount);
      this.savedAccountMasked = env?.maskedAccount ?? '';
      this.autoReloginEnabled = env?.autoRelogin === true;
    } catch (_) {
      this.hasSavedCredential = false;
      this.savedAccountMasked = '';
      this.autoReloginEnabled = false;
    }
  }

  async readSavedCredential(): Promise<HuaweiSavedCredential | null> {
    if (!this.prefs) return null;
    try {
      const raw = await this.prefs.get('vault_v1', '');
      if (typeof raw !== 'string' || !raw.trim()) return null;
      const env = JSON.parse(raw) as PersistedVaultEnvelope;
      if (!env || !env.data || !env.iv || !env.tag) return null;
      const ivBytes = new Uint8Array(buffer.from(env.iv, 'base64').buffer);
      const tagBytes = new Uint8Array(buffer.from(env.tag, 'base64').buffer);
      const cipherBytes = new Uint8Array(buffer.from(env.data, 'base64').buffer);
      const aadBytes = new Uint8Array(buffer.from(HUKS_VAULT_AAD, 'utf-8').buffer);
      const decProps: huks.HuksParam[] = [
        { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
        { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
        { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT },
        { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
        { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
        { tag: huks.HuksTag.HUKS_TAG_NONCE, value: ivBytes },
        { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: aadBytes },
        { tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: tagBytes },
      ];
      const session = await huks.initSession(HUKS_VAULT_ALIAS, { properties: decProps });
      const finished = await huks.finishSession(session.handle, { properties: decProps, inData: cipherBytes });
      if (!finished.outData || finished.outData.length === 0) return null;
      const plain = buffer.from(finished.outData).toString('utf-8');
      const obj = JSON.parse(plain) as HuaweiSavedCredential;
      if (!obj || !obj.account || !obj.password) return null;
      return {
        account: obj.account.trim(),
        password: obj.password,
        autoRelogin: obj.autoRelogin !== false,
        updatedAt: obj.updatedAt ?? env.updatedAt ?? 0,
      };
    } catch (_) {
      return null;
    }
  }

  async savePasswordCredential(account: string, password: string, autoRelogin: boolean): Promise<HuaweiStatusSnapshot> {
    if (!this.prefs) throw new Error('无法访问本机安全存储');
    const existing = await this.readSavedCredential();
    const useAccount = account.trim() || (existing ? existing.account : '');
    const usePassword = password || (existing ? existing.password : '');
    if (!useAccount || !usePassword) {
      throw new Error('请输入完整的华为账号与密码');
    }
    await this.ensureHuksVaultKey();
    const now = Date.now();
    const payloadObj: HuaweiSavedCredential = {
      account: useAccount,
      password: usePassword,
      autoRelogin,
      updatedAt: now,
    };
    const plainBytes = new Uint8Array(buffer.from(JSON.stringify(payloadObj), 'utf-8').buffer);
    const ivBytes = randomBytes(12);
    const aadBytes = new Uint8Array(buffer.from(HUKS_VAULT_AAD, 'utf-8').buffer);
    const encProps: huks.HuksParam[] = [
      { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
      { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
      { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT },
      { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
      { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
      { tag: huks.HuksTag.HUKS_TAG_NONCE, value: ivBytes },
      { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: aadBytes },
    ];
    const session = await huks.initSession(HUKS_VAULT_ALIAS, { properties: encProps });
    const finished = await huks.finishSession(session.handle, { properties: encProps, inData: plainBytes });
    const out = finished.outData;
    if (!out || out.length <= 16) throw new Error('本机密钥库加密失败');
    const cipherPart = out.slice(0, out.length - 16);
    const tagPart = out.slice(out.length - 16);
    const masked = maskHuaweiAccount(useAccount);
    const envelope: PersistedVaultEnvelope = {
      v: 1,
      mode: 'huks-aes-256-gcm',
      iv: buffer.from(ivBytes).toString('base64'),
      tag: buffer.from(tagPart).toString('base64'),
      data: buffer.from(cipherPart).toString('base64'),
      maskedAccount: masked,
      autoRelogin,
      updatedAt: now,
    };
    await this.prefs.put('vault_v1', JSON.stringify(envelope));
    await this.prefs.flush();
    this.hasSavedCredential = true;
    this.savedAccountMasked = masked;
    this.autoReloginEnabled = autoRelogin;
    return this.status();
  }

  async clearPasswordCredential(): Promise<HuaweiStatusSnapshot> {
    if (this.prefs) {
      try {
        await this.prefs.delete('vault_v1');
        await this.prefs.flush();
      } catch (_) {}
    }
    this.hasSavedCredential = false;
    this.savedAccountMasked = '';
    this.autoReloginEnabled = false;
    return this.status();
  }

  async markLastError(message: string): Promise<void> {
    this.lastError = message;
    await this.persist();
  }

  private async persist(): Promise<void> {
    if (!this.prefs) return;
    try {
      const payload: PersistedHuaweiState = {
        config: this.config,
        oauth: {
          accessToken: this.oauthAccessToken,
          refreshToken: this.oauthRefreshToken,
          expiresAt: this.oauthExpiresAt,
          idToken: this.oauthIdToken,
        },
        session: {
          token: this.sessionToken,
          snsUserID: this.snsUserId,
          updatedAt: this.sessionUpdatedAt,
        },
        account: {
          displayName: this.displayName,
        },
        membership: this.membership,
        syncStats: this.syncStats,
        cachedFavorites: this.cachedFavorites.slice(0, 2000),
        localAddedFavorites: this.localAddedFavorites.slice(0, 1000),
        localRemovedFavKeys: Array.from(this.localRemovedFavKeys),
        cachedRecent: this.cachedRecent.slice(0, 500),
        cachedPlaylistsMeta: this.cachedPlaylistsMeta.slice(0, 100),
        manuallyLoggedOut: this.manuallyLoggedOut,
      };
      await this.prefs.put('state', JSON.stringify(payload));
      await this.prefs.flush();
    } catch (_) {}
  }

  isDigestConfigured(): boolean { return this.config.digestUsername.length > 0; }
  isLoggedIn(): boolean { return this.sessionToken.length > 0; }
  isVipEntitled(now: number = Date.now()): boolean {
    if (!this.sessionToken || !this.membership || !this.membership.isVip) return false;
    return this.membership.expireMs <= 0 || this.membership.expireMs > now;
  }
  currentConfig(): HuaweiMusicConfig { return normalizeHuaweiConfig(this.config); }

  effectiveFavorites(): Song[] {
    const seen = new Set<string>();
    const out: Song[] = [];
    const all: Song[] = this.localAddedFavorites.concat(this.cachedFavorites);
    for (const s of all) {
      const key = `${s.source ?? 'hw'}:${s.id}`;
      if (this.localRemovedFavKeys.has(key) || seen.has(key)) continue;
      seen.add(key);
      out.push(s);
    }
    return out;
  }

  effectiveRecent(): Song[] { return this.cachedRecent.slice(); }

  status(): HuaweiStatusSnapshot {
    return {
      configured: this.config.clientId.length > 0,
      digestConfigured: this.config.digestUsername.length > 0,
      loggedIn: this.sessionToken.length > 0,
      authPending: this.pendingState.length > 0,
      syncing: this.syncing,
      config: normalizeHuaweiConfig(this.config),
      snsUserId: this.snsUserId,
      displayName: this.displayName,
      membership: this.sessionToken.length > 0 ? this.membership : null,
      syncStats: this.syncStats,
      favoriteCount: this.effectiveFavorites().length,
      recentCount: this.cachedRecent.length,
      hasSavedCredential: this.hasSavedCredential,
      savedAccountMasked: this.savedAccountMasked,
      autoReloginEnabled: this.autoReloginEnabled,
      sessionUpdatedAt: this.sessionUpdatedAt,
      lastError: this.lastError,
    };
  }

  async saveConfig(next: HuaweiMusicConfig): Promise<HuaweiStatusSnapshot> {
    this.config = normalizeHuaweiConfig(next);
    this.lastError = '';
    await this.persist();
    return this.status();
  }

  async prepareBrowserAuthUrl(): Promise<string> {
    if (!this.config.clientId) {
      throw new Error('华为账号登录配置暂不可用，请重启应用后重试');
    }
    const verifier = bytesToBase64Url(randomBytes(32));
    const challenge = bytesToBase64Url(await sha256Bytes(verifier));
    const state = bytesToHex(randomBytes(24));
    this.pendingState = state;
    this.pendingVerifier = verifier;
    this.pendingRedirectUri = this.config.redirectUri;
    this.lastError = '';
    const params: QueryPair[] = [
      { key: 'response_type', value: 'code' },
      { key: 'client_id', value: this.config.clientId },
      { key: 'redirect_uri', value: this.config.redirectUri },
      { key: 'scope', value: this.config.scopes },
      { key: 'access_type', value: 'offline' },
      { key: 'countryCode', value: 'cn' },
      { key: 'ui_locales', value: 'zh-cn' },
      { key: 'display', value: 'page' },
      { key: 'state', value: state },
      { key: 'code_challenge', value: challenge },
      { key: 'code_challenge_method', value: 'S256' },
    ];
    const qs = params.map((p: QueryPair) => `${encodeURIComponent(p.key)}=${encodeURIComponent(p.value)}`).join('&');
    return `${this.config.oauthAuthorizeUrl}?${qs}`;
  }

  cancelBrowserLogin(): HuaweiStatusSnapshot {
    this.pendingState = '';
    this.pendingVerifier = '';
    this.pendingRedirectUri = '';
    return this.status();
  }

  async completeAuthInput(rawInput: string): Promise<HuaweiStatusSnapshot> {
    const trimmed = rawInput.trim();
    if (!trimmed) throw new Error('请输入回调链接或 HMS OAuth Access Token');
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://') || trimmed.startsWith('hms://') ||
        trimmed.startsWith('lxmine://') || trimmed.includes('code=') || trimmed.includes('access_token=')) {
      const map = parseQueryMap(trimmed);
      const err = map.get('error') ?? '';
      if (err) {
        const desc = map.get('error_description') ?? '';
        this.cancelBrowserLogin();
        this.lastError = `华为账号授权失败：${err}${desc ? `（${desc}）` : ''}`;
        throw new Error(this.lastError);
      }
      const code = map.get('code') ?? '';
      const gotState = map.get('state') ?? '';
      if (code) {
        if (this.pendingState && gotState && gotState !== this.pendingState) {
          throw new Error('授权状态 state 校验失败，请重新发起浏览器登录');
        }
        const verifier = this.pendingVerifier;
        const redirectUri = this.pendingRedirectUri || this.config.redirectUri;
        this.cancelBrowserLogin();
        await this.exchangeAuthCode(code, verifier, redirectUri);
        return this.status();
      }
      const tok = map.get('access_token') ?? '';
      if (tok) {
        this.cancelBrowserLogin();
        await this.applyAccessToken(tok, '', '', 3600);
        return this.status();
      }
    }
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        const obj = asRecord(JSON.parse(trimmed) as Object);
        const tok = obj ? firstText([asString(obj['access_token']), asString(obj['accessToken'])]) : '';
        if (tok && obj) {
          this.cancelBrowserLogin();
          await this.applyAccessToken(
            tok,
            firstText([asString(obj['refresh_token']), asString(obj['refreshToken'])]),
            firstText([asString(obj['id_token']), asString(obj['idToken'])]),
            Math.max(60, asNumber(obj['expires_in'], 3600))
          );
          return this.status();
        }
      } catch (_) {}
    }
    this.cancelBrowserLogin();
    await this.applyAccessToken(trimmed, '', '', 3600);
    return this.status();
  }

  private async exchangeAuthCode(code: string, verifier: string, redirectUri: string): Promise<void> {
    if (!this.config.clientId) throw new Error('缺少华为开发者 Client ID');
    const pairs: QueryPair[] = [
      { key: 'grant_type', value: 'authorization_code' },
      { key: 'code', value: code },
      { key: 'client_id', value: this.config.clientId },
      { key: 'redirect_uri', value: redirectUri },
    ];
    if (this.config.clientSecret) pairs.push({ key: 'client_secret', value: this.config.clientSecret });
    if (verifier) pairs.push({ key: 'code_verifier', value: verifier });
    const form = pairs.map((p: QueryPair) => `${encodeURIComponent(p.key)}=${encodeURIComponent(p.value)}`).join('&');
    const res = await this.executeHttp(
      this.config.oauthTokenUrl,
      http.RequestMethod.POST,
      { 'Content-Type': 'application/x-www-form-urlencoded', 'Accept': 'application/json' },
      form
    );
    let doc: Record<string, Object> | null = null;
    try { doc = asRecord(JSON.parse(res.body) as Object); } catch (_) {}
    const accessToken = doc ? asString(doc['access_token']) : '';
    if (res.status < 200 || res.status >= 300 || !accessToken) {
      const err = doc ? asString(doc['error']) : `HTTP ${res.status}`;
      const desc = doc ? asString(doc['error_description']) : '';
      this.lastError = `换取华为账号访问令牌失败（${err || `HTTP ${res.status}`}${desc ? `：${desc}` : ''}）`;
      throw new Error(this.lastError);
    }
    await this.applyAccessToken(
      accessToken,
      doc ? (asString(doc['refresh_token']) || this.oauthRefreshToken) : this.oauthRefreshToken,
      doc ? asString(doc['id_token']) : '',
      Math.max(60, doc ? asNumber(doc['expires_in'], 3600) : 3600)
    );
  }

  private async applyAccessToken(accessToken: string, refreshToken: string, idToken: string, expiresInSec: number): Promise<void> {
    this.oauthAccessToken = accessToken;
    if (refreshToken) this.oauthRefreshToken = refreshToken;
    this.oauthExpiresAt = Date.now() + expiresInSec * 1000;
    if (idToken) {
      this.oauthIdToken = idToken;
      const name = decodeJwtDisplayName(idToken);
      if (name) this.displayName = name;
    }
    let doc: Record<string, Object>;
    try {
      doc = await this.callApi('music-session', [], JSON.stringify({ accessToken }), true, false);
    } catch (error) {
      if (!this.config.digestUsername) {
        this.lastError = '已完成华为账号授权，但当前个人开发者应用未开放华为音乐云端歌单接口（仅限企业合作应用）；播放将自动使用已登录的其他平台会员或已导入音源并发竞速';
        throw new Error(this.lastError);
      }
      throw error instanceof Error ? error : new Error(String(error));
    }
    const userInfo = asRecord(doc['userInfo']);
    const tok = firstText([asString(doc['token']), userInfo ? asString(userInfo['token']) : '']);
    const uid = firstText([asString(doc['snsUserID']), asString(doc['snsUserId']), userInfo ? asString(userInfo['snsUserID']) : '']);
    if (!tok) {
      this.lastError = '华为音乐会话接口未返回有效凭证，请稍后重试';
      throw new Error(this.lastError);
    }
    this.sessionToken = tok;
    this.sessionUpdatedAt = Date.now();
    this.manuallyLoggedOut = false;
    this.snsUserId = uid;
    this.lastError = '';
    await this.persist();
  }

  private async tryStageCSilentRelogin(): Promise<boolean> {
    if (this.manuallyLoggedOut || !this.silentReloginHandler) return false;
    const now = Date.now();
    if (now - this.lastSilentReloginAt < SILENT_RELOGIN_COOLDOWN_MS) return false;
    this.lastSilentReloginAt = now;
    try {
      const ok = await this.silentReloginHandler();
      return Boolean(ok && this.sessionToken);
    } catch (_) {
      return false;
    }
  }

  async keepAliveTick(): Promise<boolean> {
    if (this.manuallyLoggedOut) return false;
    const now = Date.now();
    if (this.sessionToken) {
      const age = this.sessionUpdatedAt > 0 ? now - this.sessionUpdatedAt : SESSION_PROACTIVE_REFRESH_MS + 1;
      const oauthNear = this.oauthExpiresAt > 0 && this.oauthExpiresAt <= now + OAUTH_REFRESH_LEAD_MS;
      if (age >= SESSION_PROACTIVE_REFRESH_MS || oauthNear) {
        try {
          await this.refreshSessionIfNeeded(true);
          return true;
        } catch (_) {
          return false;
        }
      }
      return false;
    }
    if (this.hasSavedCredential && this.autoReloginEnabled) {
      return await this.tryStageCSilentRelogin();
    }
    return false;
  }

  needsSessionRefresh(): boolean {
    if (this.manuallyLoggedOut) return false;
    if (this.refreshPromise !== null) return true;
    const now = Date.now();
    if (this.sessionToken) {
      const age = this.sessionUpdatedAt > 0 ? now - this.sessionUpdatedAt : SESSION_PROACTIVE_REFRESH_MS + 1;
      const oauthNear = this.oauthExpiresAt > 0 && this.oauthExpiresAt <= now + OAUTH_REFRESH_LEAD_MS;
      return age >= SESSION_PROACTIVE_REFRESH_MS || oauthNear;
    }
    return this.hasSavedCredential && this.autoReloginEnabled;
  }

  private async refreshSessionIfNeeded(force: boolean = false): Promise<void> {
    const now = Date.now();
    const sessionFresh = Boolean(this.sessionToken) &&
      (this.sessionUpdatedAt <= 0 || now - this.sessionUpdatedAt < SESSION_PROACTIVE_REFRESH_MS);
    const oauthFresh = this.oauthExpiresAt <= 0 || this.oauthExpiresAt > now + OAUTH_REFRESH_LEAD_MS;
    if (!force && sessionFresh && oauthFresh) return;
    if (this.refreshPromise !== null) {
      await this.refreshPromise;
      return;
    }
    this.refreshPromise = this.doRefreshSession(force);
    try {
      await this.refreshPromise;
    } finally {
      this.refreshPromise = null;
    }
  }

  private async doRefreshSession(force: boolean): Promise<void> {

    // Stage A: refresh_token 刷新 OAuth access_token 并重建音乐会话
    if (this.oauthRefreshToken && this.config.clientId) {
      try {
        const pairs: QueryPair[] = [
          { key: 'grant_type', value: 'refresh_token' },
          { key: 'refresh_token', value: this.oauthRefreshToken },
          { key: 'client_id', value: this.config.clientId },
        ];
        if (this.config.clientSecret) pairs.push({ key: 'client_secret', value: this.config.clientSecret });
        const form = pairs.map((p: QueryPair) => `${encodeURIComponent(p.key)}=${encodeURIComponent(p.value)}`).join('&');
        const res = await this.executeHttp(
          this.config.oauthTokenUrl,
          http.RequestMethod.POST,
          { 'Content-Type': 'application/x-www-form-urlencoded', 'Accept': 'application/json' },
          form
        );
        let doc: Record<string, Object> | null = null;
        try { doc = asRecord(JSON.parse(res.body) as Object); } catch (_) {}
        const newAccess = doc ? asString(doc['access_token']) : '';
        if (res.status >= 200 && res.status < 300 && newAccess) {
          await this.applyAccessToken(
            newAccess,
            doc ? (asString(doc['refresh_token']) || this.oauthRefreshToken) : this.oauthRefreshToken,
            doc ? (asString(doc['id_token']) || this.oauthIdToken) : this.oauthIdToken,
            Math.max(60, doc ? asNumber(doc['expires_in'], 3600) : 3600)
          );
          return;
        }
      } catch (_) {}
    }

    // Stage B: 直接用现有 access_token 重建短时音乐会话 token（保留原始 OAuth 过期时间，避免误判长期有效）
    if (this.oauthAccessToken) {
      try {
        const remainSec = this.oauthExpiresAt > Date.now()
          ? Math.max(60, Math.floor((this.oauthExpiresAt - Date.now()) / 1000))
          : 600;
        await this.applyAccessToken(this.oauthAccessToken, this.oauthRefreshToken, this.oauthIdToken, remainSec);
        return;
      } catch (_) {}
    }

    // Stage C: 后台持久 Cookie SSO / HUKS 加密密码自动续登
    if ((this.autoReloginEnabled || Boolean(this.sessionToken)) && await this.tryStageCSilentRelogin()) {
      return;
    }

    if (!force && this.sessionToken) return;
    if (!this.sessionToken) throw new Error('请先登录华为账号');
    throw new Error('华为账号登录态已失效，请重新登录或使用「密码登录器」续登');
  }

  async buildBaselineDigestHeader(method: string, path: string, body: string, withSession: boolean): Promise<string> {
    const effUser = this.config.digestUsername || DEFAULT_HUAWEI_DIGEST_USERNAME;
    const nonce = bytesToHex(randomBytes(24));
    const created = formatUtcRfc3339();
    const useQuoted = Boolean(this.config.digestSecret) && (this.config.digestMode === 'wsse-sha256' || this.config.digestMode === 'hmac-sha256');
    const parts: string[] = useQuoted
      ? [
        `username="${escDigest(effUser)}"`,
        `nonce="${escDigest(nonce)}"`,
        `created="${escDigest(created)}"`,
      ]
      : [
        `username=${effUser}`,
        `nonce=${nonce}`,
        `created=${created}`,
      ];
    if (withSession && this.sessionToken) {
      parts.push(useQuoted ? `token="${escDigest(this.sessionToken)}"` : `token=${this.sessionToken}`);
    }
    if (this.config.digestSecret && this.config.digestMode === 'wsse-sha256') {
      const digest = buffer.from(await sha256Bytes(`${nonce}${created}${this.config.digestSecret}`)).toString('base64');
      parts.push(`digest="${escDigest(digest)}"`);
    } else if (this.config.digestSecret && this.config.digestMode === 'hmac-sha256') {
      const bodyHash = bytesToHex(await sha256Bytes(body));
      const canonical = `${method.toUpperCase()}\n${path}\n${nonce}\n${created}\n${bodyHash}`;
      const digest = await hmacSha256Hex(this.config.digestSecret, canonical);
      parts.push(`digest="${escDigest(digest)}"`);
    }
    return `Digest ${parts.join(', ')}`;
  }

  private async executeHttp(
    url: string,
    method: http.RequestMethod,
    headers: Record<string, string>,
    body?: string,
    timeoutMs: number = 15000
  ): Promise<HttpCallResult> {
    const client = http.createHttp();
    try {
      const opts: http.HttpRequestOptions = {
        method,
        header: headers,
        extraData: method === http.RequestMethod.POST ? (body ?? '') : undefined,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        maxLimit: MAX_RESPONSE_BYTES,
      };
      const res = await client.request(url, opts);
      const text = typeof res.result === 'string' ? res.result : JSON.stringify(res.result ?? '');
      return { status: res.responseCode, body: text };
    } finally {
      client.destroy();
    }
  }

  private async callApi(
    operation: string,
    query: QueryPair[] = [],
    body: string = '',
    allowAnonymous: boolean = false,
    retryOnExpire: boolean = true
  ): Promise<Record<string, Object>> {
    const spec = ENDPOINTS[operation];
    if (!spec) throw new Error(`不支持的华为音乐接口：${operation}`);
    if (spec.session && !allowAnonymous && !this.sessionToken) {
      throw new Error('请先登录华为账号后再访问该接口');
    }
    const qs = query.map((p: QueryPair) => `${encodeURIComponent(p.key)}=${encodeURIComponent(p.value)}`).join('&');
    const url = qs ? `${this.config.apiHost}${spec.path}?${qs}` : `${this.config.apiHost}${spec.path}`;
    const auth = await this.buildBaselineDigestHeader(spec.method, spec.path, body, spec.session);
    const headers: Record<string, string> = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'User-Agent': HUAWEI_MUSIC_USER_AGENT,
      'Authorization': auth,
    };
    const reqTimeout = (operation === 'play-song' || operation === 'search') ? 5500 : 15000;
    const res = await this.executeHttp(
      url,
      spec.method === 'POST' ? http.RequestMethod.POST : http.RequestMethod.GET,
      headers,
      spec.method === 'POST' ? body : undefined,
      reqTimeout
    );
    if (res.status >= 300 && res.status < 400) {
      throw new Error(`华为音乐接口 ${operation} 返回重定向（HTTP ${res.status}），已拒绝转发凭据`);
    }
    let doc: Record<string, Object> | null = null;
    try { doc = asRecord(JSON.parse(res.body) as Object); } catch (_) {}
    const resultObj = doc ? asRecord(doc['result']) : null;
    const code = resultObj ? asString(resultObj['resultCode']) : '';
    const desc = resultObj ? firstText([asString(resultObj['resultMessage']), asString(resultObj['resultDesc']), asString(resultObj['resultMsg'])]) : '';
    const hasErr = Boolean(doc && doc['error'] !== undefined && doc['error'] !== null);
    if (res.status < 200 || res.status >= 300 || hasErr || code !== '000000' || !doc) {
      if (isHuaweiAuthExpiredError(res.status, code, desc) && spec.session && retryOnExpire) {
        await this.refreshSessionIfNeeded(true);
        return this.callApi(operation, query, body, allowAnonymous, false);
      }
      throw new Error(`华为音乐接口 ${operation} 调用失败：HTTP ${res.status}${code ? `（结果码 ${code}）` : ''}${desc ? `：${desc}` : ''}`);
    }
    return doc;
  }

  async refreshMembership(): Promise<HuaweiMembership> {
    await this.refreshSessionIfNeeded(false);
    const doc = await this.callApi('subscription', [{ key: 'domainTypes', value: '1' }, { key: 'domainTypes', value: '6' }]);
    this.membership = parseSubscription(doc);
    this.lastError = '';
    await this.persist();
    return this.membership;
  }

  private async fetchFavoritesPage(contentTypes: number[], start: number, limit: number): Promise<FavoritesPageResult> {
    let doc: Record<string, Object>;
    try {
      doc = await this.callApi('favorites', [], JSON.stringify({ targetSnsUserID: this.snsUserId, contentTypes, start, limit }));
    } catch (_) {
      doc = await this.callApi('favorites-v5', [], JSON.stringify({ favoriteQueryInfos: [], contentTypes, start, limit }));
    }
    const rawArr = Array.isArray(doc['favoriteInfos']) ? doc['favoriteInfos'] as Object[]
      : (Array.isArray(doc['favoriteV5Infos']) ? doc['favoriteV5Infos'] as Object[] : []);
    const items: Record<string, Object>[] = [];
    for (const item of rawArr) {
      const rec = asRecord(item);
      if (rec) items.push(rec);
    }
    return { items, hasMore: doc['hasNextPage'] === true || items.length >= limit };
  }

  private async fetchOwnedPlaylist(playListId: string): Promise<PlaylistTracksFetchResult> {
    const tracks: Song[] = [];
    const seen = new Set<string>();
    let name = '';
    let cover = '';
    let totalCount = 0;
    const parseDoc = (doc: Record<string, Object>): Object[] => {
      const info = asRecord(doc['playListInfoEx']) ?? asRecord(doc['playListInfo']) ?? doc;
      const meta = asRecord(info['playListInfo']) ?? info;
      if (!name) name = firstText([asString(meta['playListName']), asString(meta['name']), asString(info['playListName']), asString(info['name'])]);
      if (!cover) cover = firstText([extractCoverUrl(meta), extractCoverUrl(info)]);
      const tc = asNumber(meta['totalCount'], asNumber(info['totalCount'], 0));
      if (tc > totalCount) totalCount = tc;
      if (Array.isArray(info['playListSongInfoList'])) return info['playListSongInfoList'] as Object[];
      if (Array.isArray(info['songSimpleInfos'])) return info['songSimpleInfos'] as Object[];
      if (Array.isArray(info['miniSongSimpleInfos'])) return info['miniSongSimpleInfos'] as Object[];
      return [];
    };
    for (let page = 0; page < 20; page += 1) {
      const start = page * PAGE_LIMIT;
      let rawArr: Object[] = [];
      let usedV1 = false;
      try {
        const doc = await this.callApi('owned-playlist', [], JSON.stringify({ playListID: playListId, start, limit: PAGE_LIMIT }));
        rawArr = parseDoc(doc);
      } catch (_) {
        usedV1 = true;
        const doc = await this.callApi('owned-playlist-v1', [
          { key: 'playListID', value: playListId },
          { key: 'start', value: String(start) },
          { key: 'limit', value: String(PAGE_LIMIT) },
        ]);
        rawArr = parseDoc(doc);
      }
      if (rawArr.length === 0) break;
      let pageParsed = 0;
      let added = 0;
      for (const entry of rawArr) {
        const s = normalizeSong(asRecord(entry));
        if (!s) continue;
        pageParsed += 1;
        if (seen.has(s.id)) continue;
        seen.add(s.id);
        tracks.push(s);
        added += 1;
      }
      // v4 响应含非标准字段时自动回退 v1 接口
      if (!usedV1 && pageParsed === 0) {
        try {
          const docV1 = await this.callApi('owned-playlist-v1', [
            { key: 'playListID', value: playListId },
            { key: 'start', value: String(start) },
            { key: 'limit', value: String(PAGE_LIMIT) },
          ]);
          const arrV1 = parseDoc(docV1);
          for (const entry of arrV1) {
            const s = normalizeSong(asRecord(entry));
            if (!s || seen.has(s.id)) continue;
            seen.add(s.id);
            tracks.push(s);
            added += 1;
          }
          rawArr = arrV1;
        } catch (_) {}
      }
      if (totalCount > 0 && tracks.length >= totalCount) break;
      if (rawArr.length < PAGE_LIMIT || added === 0) break;
    }
    return { name, cover, tracks };
  }

  private async fetchSavedPlaylist(musicListId: string): Promise<PlaylistTracksFetchResult> {
    const tracks: Song[] = [];
    const seen = new Set<string>();
    let name = '';
    let cover = '';
    for (let page = 0; page < 20; page += 1) {
      const start = page * PAGE_LIMIT;
      const doc = await this.callApi('saved-playlist', [
        { key: 'musicListID', value: musicListId },
        { key: 'start', value: String(start) },
        { key: 'limit', value: String(PAGE_LIMIT) },
      ]);
      const info = asRecord(doc['miniMusicListInfoEx']);
      if (!info) break;
      if (!name) name = firstText([asString(info['musicListName']), asString(info['name'])]);
      if (!cover) cover = extractCoverUrl(info);
      const rawArr = Array.isArray(info['miniSongSimpleInfos']) ? info['miniSongSimpleInfos'] as Object[]
        : (Array.isArray(info['songSimpleInfos']) ? info['songSimpleInfos'] as Object[] : []);
      if (rawArr.length === 0) break;
      let added = 0;
      for (const entry of rawArr) {
        const s = normalizeSong(asRecord(entry));
        if (!s || seen.has(s.id)) continue;
        seen.add(s.id);
        tracks.push(s);
        added += 1;
      }
      if (rawArr.length < PAGE_LIMIT || added === 0) break;
    }
    return { name, cover, tracks };
  }

  async syncLibrary(): Promise<HuaweiSyncResult> {
    this.syncing = true;
    try {
      await this.refreshSessionIfNeeded(false);
      const cfg = this.config;
      const warnings: string[] = [];
      try {
        const subDoc = await this.callApi('subscription', [{ key: 'domainTypes', value: '1' }, { key: 'domainTypes', value: '6' }]);
        this.membership = parseSubscription(subDoc);
      } catch (e) {
        warnings.push(`会员信息刷新失败：${(e as Error).message}`);
      }

      const syncedPlaylists: HuaweiSyncedPlaylistData[] = [];
      const playlistMeta: CachedPlaylistMeta[] = [];
      let favoriteCount = 0;
      let ownedCount = 0;
      let savedCount = 0;
      let recentCount = 0;

      if (cfg.syncFavorites) {
        const favs: Song[] = [];
        const seen = new Set<string>();
        for (let page = 0; page < 20; page += 1) {
          const res = await this.fetchFavoritesPage([1], page * PAGE_LIMIT, PAGE_LIMIT);
          if (res.items.length === 0) break;
          let added = 0;
          for (const raw of res.items) {
            const s = normalizeSong(raw);
            if (!s || seen.has(s.id)) continue;
            seen.add(s.id);
            favs.push(s);
            added += 1;
          }
          if (!res.hasMore || added === 0) break;
        }
        favoriteCount = favs.length;
        this.cachedFavorites = favs;
        this.localRemovedFavKeys = new Set<string>();
      }

      if (cfg.syncPlaylists) {
        interface PlEntry { id: string; name: string; kind: string; cover: string; }
        const entries: PlEntry[] = [];
        const seen = new Set<string>();
        for (let page = 0; page < 10; page += 1) {
          const res = await this.fetchFavoritesPage([4, 5, 7], page * PAGE_LIMIT, PAGE_LIMIT);
          if (res.items.length === 0) break;
          let added = 0;
          for (const raw of res.items) {
            const contentType = asNumber(raw['contentType'], asNumber(raw['type'], 0));
            const ex = asRecord(raw['contentExInfo']);
            const id = firstText([
              asString(raw['playListID']), asString(raw['playlistId']),
              asString(raw['musicListID']), asString(raw['musicListId']),
              asString(raw['contentID']), asString(raw['contentId']),
              ex ? asString(ex['playListID']) : '', ex ? asString(ex['musicListID']) : '',
            ]);
            if (!id) continue;
            const kind = (contentType === 5 || contentType === 7 || asString(raw['playListID']).length > 0 || (ex !== null && asString(ex['playListID']).length > 0)) ? 'owned' : 'saved';
            const key = `${kind}:${id}`;
            if (seen.has(key)) continue;
            seen.add(key);
            const name = firstText([
              asString(raw['playListName']), asString(raw['musicListName']), asString(raw['contentName']),
              ex ? asString(ex['playListName']) : '', ex ? asString(ex['musicListName']) : '', asString(raw['name']),
            ]) || (kind === 'owned' ? `自建歌单 ${id}` : `收藏歌单 ${id}`);
            const cover = firstText([extractCoverUrl(raw), extractCoverUrl(ex)]);
            entries.push({ id, name, kind, cover });
            added += 1;
          }
          if (!res.hasMore || added === 0) break;
        }
        for (const entry of entries) {
          try {
            const detail = entry.kind === 'owned'
              ? await this.fetchOwnedPlaylist(entry.id)
              : await this.fetchSavedPlaylist(entry.id);
            if (detail.tracks.length === 0 && entry.kind !== 'owned') continue;
            if (entry.kind === 'owned') ownedCount += 1;
            else savedCount += 1;
            const finalName = detail.name || entry.name;
            const finalCover = firstText([detail.cover, entry.cover, detail.tracks.length > 0 ? detail.tracks[0].coverUrl : '']);
            const displayName = finalName.replace(/^华为音乐\s*[·・]\s*/, '').trim() || finalName;
            const hwKind = entry.kind === 'owned' ? 'owned-playlist' : 'saved-playlist';
            syncedPlaylists.push({
              portableId: `huawei-${entry.kind}-${entry.id}`,
              remoteId: entry.id,
              hwKind,
              name: displayName,
              coverUrl: finalCover,
              tracks: detail.tracks,
            });
            playlistMeta.push({ id: entry.id, hwKind, name: finalName, cover: finalCover, count: detail.tracks.length });
          } catch (e) {
            warnings.push(`歌单「${entry.name}」同步失败：${(e as Error).message}`);
          }
        }
        this.cachedPlaylistsMeta = playlistMeta;
      }

      if (cfg.syncRecent) {
        try {
          const doc = await this.callApi('recent', [{ key: 'contentType', value: '1' }]);
          const rawArr = Array.isArray(doc['contentSimpleInfos']) ? doc['contentSimpleInfos'] as Object[] : [];
          const list: Song[] = [];
          const seen = new Set<string>();
          for (const item of rawArr) {
            const s = normalizeSong(asRecord(item));
            if (!s || seen.has(s.id)) continue;
            seen.add(s.id);
            list.push(s);
          }
          recentCount = list.length;
          this.cachedRecent = list;
        } catch (e) {
          warnings.push(`最近播放同步失败：${(e as Error).message}`);
        }
      }

      let playlistTracksCount = 0;
      for (const pl of syncedPlaylists) playlistTracksCount += pl.tracks.length;
      this.syncStats = {
        favoriteCount,
        ownedPlaylistCount: ownedCount,
        savedPlaylistCount: savedCount,
        recentCount,
        syncedLists: syncedPlaylists.length + (favoriteCount > 0 && !cfg.mergeFavorites ? 1 : 0) + (recentCount > 0 && !cfg.mergeRecent ? 1 : 0),
        syncedTracks: playlistTracksCount + favoriteCount + recentCount,
        lastSyncAt: Date.now(),
        warnings,
      };
      this.lastError = '';
      await this.persist();
      return { status: this.status(), playlists: syncedPlaylists };
    } finally {
      this.syncing = false;
    }
  }

  async toggleLocalFavorite(song: Song, forceWant?: boolean): Promise<boolean> {
    const key = `${song.source ?? 'hw'}:${song.id}`;
    const eff = this.effectiveFavorites();
    const exists = eff.some((t: Song) => `${t.source ?? 'hw'}:${t.id}` === key);
    const want = forceWant !== undefined ? forceWant : !exists;
    if (!want) {
      this.localAddedFavorites = this.localAddedFavorites.filter((t: Song) => `${t.source ?? 'hw'}:${t.id}` !== key);
      this.localRemovedFavKeys.add(key);
      await this.persist();
      return false;
    }
    this.localRemovedFavKeys.delete(key);
    this.localAddedFavorites = [song, ...this.localAddedFavorites.filter((t: Song) => `${t.source ?? 'hw'}:${t.id}` !== key)];
    await this.persist();
    return true;
  }

  private async resolveHuaweiSongCode(song: Song): Promise<string> {
    if ((song.source ?? '').toLowerCase() === 'hw' && song.id) return song.id;
    const q = `${song.name || ''} ${song.singer || ''}`.trim();
    if (!q) return '';
    try {
      const res = await this.searchSongs(q, 1, 8);
      const tName = (song.name || '').trim().toLowerCase();
      const tArtist = (song.singer || '').trim().toLowerCase().split(/[/、,]/)[0].trim();
      const tDur = song.durationMs || 0;
      const durOk = (h: Song): boolean => tDur <= 0 || !h.durationMs || Math.abs(h.durationMs - tDur) <= 8000;
      for (let i = 0; i < res.items.length; i += 1) {
        const h = res.items[i];
        const hn = (h.name || '').trim().toLowerCase();
        const ha = (h.singer || '').trim().toLowerCase();
        if ((hn === tName || hn.includes(tName) || tName.includes(hn)) && (!tArtist || ha.includes(tArtist)) && durOk(h)) {
          return h.id;
        }
      }
      for (let i = 0; i < res.items.length; i += 1) {
        const h = res.items[i];
        const hn = (h.name || '').trim().toLowerCase();
        const ha = (h.singer || '').trim().toLowerCase();
        if ((hn === tName || hn.includes(tName) || tName.includes(hn)) && (!tArtist || ha.includes(tArtist))) {
          return h.id;
        }
      }
      for (let i = 0; i < res.items.length; i += 1) {
        const h = res.items[i];
        const hn = (h.name || '').trim().toLowerCase();
        if ((hn === tName || hn.includes(tName) || tName.includes(hn)) && durOk(h)) {
          return h.id;
        }
      }
      if (!tArtist) {
        for (let i = 0; i < res.items.length; i += 1) {
          const h = res.items[i];
          const hn = (h.name || '').trim().toLowerCase();
          if (hn === tName || hn.includes(tName) || tName.includes(hn)) return h.id;
        }
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  async toggleFavoriteBidirectional(song: Song, forceWant?: boolean): Promise<HuaweiBidirectionalFavResult> {
    const added = await this.toggleLocalFavorite(song, forceWant);
    if (!this.isLoggedIn()) return { added, cloudSynced: false, note: '未登录华为账号' };
    const code = await this.resolveHuaweiSongCode(song);
    if (!code) return { added, cloudSynced: false, note: '未在华为曲库匹配到同名歌曲，已保存本机' };
    try {
      await this.refreshSessionIfNeeded(false);
      if (added) {
        await this.callApi('favorite-create', [], JSON.stringify({ contentType: 1, contentID: code }));
      } else {
        await this.callApi('favorite-delete', [], JSON.stringify({ contentType: 1, contentIDs: [code] }));
      }
      return { added, cloudSynced: true, note: '' };
    } catch (_) {
      return { added, cloudSynced: false, note: '云端写入未成功，已保存在本机' };
    }
  }

  async createOwnedPlaylist(name: string): Promise<HuaweiCreatePlaylistResult> {
    const clean = name.trim();
    if (!clean) return { playlist: null, cloudSynced: false, note: '歌单名称不能为空' };
    if (!this.isLoggedIn()) return { playlist: null, cloudSynced: false, note: '请先登录华为音乐账号' };
    try {
      await this.refreshSessionIfNeeded(false);
      const doc = await this.callApi('playlist-create', [], JSON.stringify({ playListName: clean }));
      const infoObj = asRecord(doc['playListInfo']);
      const pid = firstText([
        asString(doc['playListID']),
        asString(doc['playlistId']),
        infoObj ? asString(infoObj['playListID']) : '',
      ]);
      const finalId = pid || `local-${Date.now()}`;
      const pl: HuaweiSyncedPlaylistData = {
        portableId: `huawei-owned-${finalId}`,
        remoteId: finalId,
        hwKind: 'owned-playlist',
        name: clean.startsWith('华为音乐') ? clean : `华为音乐 · ${clean}`,
        coverUrl: '',
        tracks: [],
      };
      return { playlist: pl, cloudSynced: pid.length > 0, note: pid.length > 0 ? '' : '云端未返回 ID，已创建本机歌单' };
    } catch (e) {
      return { playlist: null, cloudSynced: false, note: (e as Error).message || '创建华为云端歌单失败' };
    }
  }

  async deleteOwnedPlaylist(playListId: string): Promise<HuaweiCloudOpResult> {
    if (!playListId || playListId.startsWith('local-') || !this.isLoggedIn()) return { cloudSynced: false, note: '' };
    try {
      await this.refreshSessionIfNeeded(false);
      await this.callApi('playlist-delete', [], JSON.stringify({ playListIDs: [playListId] }));
      return { cloudSynced: true, note: '' };
    } catch (e) {
      return { cloudSynced: false, note: (e as Error).message || '云端删除未成功' };
    }
  }

  async changeOwnedPlaylistSong(playListId: string, song: Song, add: boolean): Promise<HuaweiCloudOpResult> {
    if (!playListId || playListId.startsWith('local-') || !this.isLoggedIn()) return { cloudSynced: false, note: '' };
    const code = await this.resolveHuaweiSongCode(song);
    if (!code) return { cloudSynced: false, note: '未在华为曲库匹配到同名歌曲' };
    try {
      await this.refreshSessionIfNeeded(false);
      await this.callApi(
        add ? 'playlist-song-create' : 'playlist-song-delete',
        [],
        JSON.stringify({ playListID: playListId, songCodes: [code] })
      );
      return { cloudSynced: true, note: '' };
    } catch (e) {
      return { cloudSynced: false, note: (e as Error).message || '云端同步失败' };
    }
  }

  private extractUrlHost(rawUrl: string): string {
    const m = /^https?:\/\/([^/?#]+)/i.exec((rawUrl || '').trim());
    return m && m[1] ? m[1].toLowerCase() : '';
  }

  private async probeHuaweiAudioUrl(targetUrl: string): Promise<boolean> {
    const host = this.extractUrlHost(targetUrl);
    if (host) {
      const until = this.blockedCdnHosts.get(host) ?? 0;
      if (until > Date.now()) return false;
    }
    const client = http.createHttp();
    return new Promise<boolean>((resolve) => {
      let settled = false;
      const finish = (ok: boolean): void => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        try { client.destroy(); } catch (_) {}
        resolve(ok);
      };
      const timer = setTimeout(() => finish(true), 2200);
      let badType = false;
      let isAudioType = false;
      let huge200 = false;
      client.on('headersReceive', (raw: Object) => {
        const hdr = raw as Record<string, Object> | undefined;
        let ct = '';
        let cl = 0;
        let hasCr = false;
        if (hdr) {
          const keys = Object.keys(hdr);
          for (let i = 0; i < keys.length; i += 1) {
            const lk = keys[i].toLowerCase();
            if (lk === 'content-type') ct = String(hdr[keys[i]] ?? '').toLowerCase();
            else if (lk === 'content-length') cl = Number(hdr[keys[i]]) || 0;
            else if (lk === 'content-range') hasCr = true;
          }
        }
        badType = ct.length > 0 && (ct.indexOf('application/json') >= 0 || ct.indexOf('text/html') >= 0 || ct.indexOf('application/xml') >= 0 || ct.indexOf('text/plain') >= 0);
        isAudioType = ct.indexOf('audio/') >= 0 || ct.indexOf('octet-stream') >= 0 || ct.indexOf('flac') >= 0 || ct.indexOf('mpeg') >= 0 || ct.indexOf('mp4') >= 0;
        huge200 = !hasCr && cl > 65536;
        if (badType) {
          if (host) this.blockedCdnHosts.set(host, Date.now() + 5 * 60 * 1000);
          finish(false);
          return;
        }
        // 仅当服务器忽略 Range 返回整首大文件且 Content-Type 明确为音频流时提前结束，避免误放行 404/403
        if (huge200 && isAudioType) {
          finish(true);
        }
      });
      const opts: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: { 'Range': 'bytes=0-1', 'User-Agent': HUAWEI_MUSIC_USER_AGENT },
        connectTimeout: 2000,
        readTimeout: 2000,
      };
      client.requestInStream(targetUrl, opts).then((st: number) => {
        if (st >= 400 || badType) {
          if (host && (st === 403 || st === 404 || badType)) {
            this.blockedCdnHosts.set(host, Date.now() + 5 * 60 * 1000);
          }
          finish(false);
        } else {
          finish(true);
        }
      }).catch(() => finish(true));
    });
  }

  async resolvePlaybackUrl(song: Song, quality: string, excludeUrls: string[] = []): Promise<HuaweiPlayUrlResult | null> {
    const t0 = Date.now();
    if (!this.isLoggedIn()) return null;
    const code = await this.resolveHuaweiSongCode(song);
    if (!code) {
      hilog.info(0x0000, 'LxMine', '[OfficialPlay] hw no_code song=%{public}s ms=%{public}d', song.id, Date.now() - t0);
      return null;
    }
    try {
      await this.refreshSessionIfNeeded(false);
    } catch (_) {}
    const isVip = this.isVipEntitled();
    const qLow = (quality || '').trim().toLowerCase();
    const tierOrder: string[] = qLow === 'spatial'
      ? (isVip ? ['6', '5', '3', '2', '1'] : ['1'])
      : (qLow === 'flac24bit' || qLow === 'hires' || qLow === 'jymaster')
        ? (isVip ? ['5', '3', '2', '1'] : ['1'])
        : (qLow === 'flac' || qLow === 'lossless')
          ? (isVip ? ['3', '2', '1'] : ['1'])
          : (qLow === '320k' || qLow === 'exhigh' || qLow === 'hq')
            ? (isVip ? ['2', '1'] : ['1'])
            : ['1'];
    const extractPlayUrls = (doc: Record<string, Object>): string[] => {
      const out: string[] = [];
      const addUrl = (raw: string): void => {
        let u = (raw || '').trim();
        if (u.startsWith('//')) u = `https:${u}`;
        if ((u.startsWith('https://') || u.startsWith('http://')) && out.indexOf(u) < 0) {
          out.push(u);
        }
      };
      addUrl(asString(doc['fileURL']));
      addUrl(asString(doc['fileUrl']));
      const bakA = Array.isArray(doc['bakFileURls']) ? doc['bakFileURls'] as Object[] : [];
      for (let k = 0; k < bakA.length; k += 1) addUrl(asString(bakA[k]));
      const bakB = Array.isArray(doc['bakFileUrls']) ? doc['bakFileUrls'] as Object[] : [];
      for (let k = 0; k < bakB.length; k += 1) addUrl(asString(bakB[k]));
      addUrl(asString(doc['playURL']));
      addUrl(asString(doc['playUrl']));
      addUrl(asString(doc['url']));
      const songFile = asRecord(doc['songFile']);
      if (songFile) {
        addUrl(asString(songFile['fileURL']));
        addUrl(asString(songFile['playURL']));
        addUrl(asString(songFile['url']));
      }
      const arr = Array.isArray(doc['playFileInfos']) ? doc['playFileInfos'] as Object[] : [];
      if (arr.length > 0) {
        const firstInfo = asRecord(arr[0]);
        if (firstInfo) {
          addUrl(asString(firstInfo['fileURL']));
          addUrl(asString(firstInfo['playURL']));
          addUrl(asString(firstInfo['url']));
        }
      }
      return out;
    };

    for (let attempt = 0; attempt < 2; attempt += 1) {
      let sawVipOrPreview = false;
      let noCopyright = false;
      for (let i = 0; i < tierOrder.length; i += 1) {
        const qCode = tierOrder[i];
        // 华为 CDN 会在 dbankcdn.cn 与 tingmall.com 间调度，若命中 404 Geo-Block，缓存受限主机并快速重拉切换可用节点。
        for (let cdnTry = 0; cdnTry < 5; cdnTry += 1) {
          try {
            const doc = await this.callApi('play-song', [], JSON.stringify({
              contentCode: code,
              contentType: '1',
              qualityType: qCode,
            }));
            const urls = extractPlayUrls(doc).filter((u: string) => excludeUrls.indexOf(u) < 0);
            if (urls.length === 0) break;
            if (isHuaweiPreviewResponse(doc, urls[0])) {
              sawVipOrPreview = true;
              if (attempt === 0 && isVip) cdnTry = 99;
              break;
            }
            let reachable = '';
            for (let j = 0; j < urls.length; j += 1) {
              if (await this.probeHuaweiAudioUrl(urls[j])) {
                reachable = urls[j];
                break;
              }
            }
            if (!reachable) continue;
            hilog.info(0x0000, 'LxMine', '[OfficialPlay] hw ok code=%{public}s q=%{public}s host=%{public}s ms=%{public}d', code, qCode, this.extractUrlHost(reachable), Date.now() - t0);
            return { url: reachable, isVip };
          } catch (err) {
            const msg = err instanceof Error ? err.message : String(err);
            hilog.info(0x0000, 'LxMine', '[OfficialPlay] hw err code=%{public}s q=%{public}s msg=%{public}s ms=%{public}d', code, qCode, msg.slice(0, 90), Date.now() - t0);
            if (msg.indexOf('142400') >= 0 || msg.indexOf('142409') >= 0 || msg.indexOf('142411') >= 0 || /only\s+.*vip|membership|会员|付费/i.test(msg)) {
              sawVipOrPreview = true;
              if (attempt === 0 && isVip && qCode !== '5' && qCode !== '6') cdnTry = 99;
              break;
            }
            if (msg.indexOf('200001') >= 0 || msg.indexOf('200002') >= 0 || /无版权|no copyright|copyright expired|copyright issue|content not exist|已下架|content is offline|\boffline\b/i.test(msg)) {
              noCopyright = true;
              sawVipOrPreview = false;
              break;
            }
            if (/登录态已失效|请先登录|尚未登录/.test(msg)) {
              noCopyright = true;
              sawVipOrPreview = false;
              break;
            }
            break;
          }
        }
        if (noCopyright) break;
        if (attempt === 0 && isVip && sawVipOrPreview && qCode !== '5' && qCode !== '6') break;
      }
      if (attempt === 0 && isVip && sawVipOrPreview) {
        try {
          await this.refreshSessionIfNeeded(true);
          continue;
        } catch (_) {
          break;
        }
      }
      break;
    }
    return null;
  }

  async favoriteExists(songCode: string): Promise<FavoriteExistsResult> {
    if (!songCode || !this.sessionToken) return { exist: false, checked: false };
    try {
      const doc = await this.callApi('favorite-exists', [{ key: 'contentType', value: '1' }, { key: 'contentID', value: songCode }]);
      const raw = asString(doc['exist']).toLowerCase();
      return { exist: raw === 'true' || raw === '1', checked: true };
    } catch (_) {
      return { exist: false, checked: false };
    }
  }

  async searchSongs(keyword: string, page: number = 1, limit: number = 40): Promise<HuaweiSearchSongsResult> {
    const q = keyword.trim();
    if (!q || !this.isDigestConfigured()) return { items: [], total: 0, hasMore: false };
    const safeLimit = Math.min(50, Math.max(1, limit));
    const start = (Math.max(1, page) - 1) * safeLimit;
    const doc = await this.callApi('search', [], JSON.stringify({
      queryWord: q,
      contentType: '1',
      correct: '1',
      start: String(start),
      limit: String(safeLimit),
    }), true);
    const rawArr = Array.isArray(doc['songSimpleInfos']) ? doc['songSimpleInfos'] as Object[] : [];
    const items: Song[] = [];
    for (const item of rawArr) {
      const s = normalizeSong(asRecord(item));
      if (s) items.push(s);
    }
    const hasMore = doc['hasNextPage'] === true;
    return { items, total: hasMore ? start + items.length + safeLimit : start + items.length, hasMore };
  }

  async searchEntities(kind: string, keyword: string, page: number = 1, limit: number = 30): Promise<HuaweiSearchEntitiesResult> {
    const q = keyword.trim();
    if (!q || !this.isDigestConfigured() || (kind !== 'album' && kind !== 'artist')) {
      return { items: [], total: 0, hasMore: false };
    }
    const contentType = kind === 'album' ? '2' : '3';
    const safeLimit = Math.min(50, Math.max(1, limit));
    const start = (Math.max(1, page) - 1) * safeLimit;
    const doc = await this.callApi('search', [], JSON.stringify({
      queryWord: q,
      contentType,
      correct: '1',
      start: String(start),
      limit: String(safeLimit),
    }), true);
    const items: HuaweiSearchEntity[] = [];
    if (kind === 'album') {
      const rawArr = Array.isArray(doc['albumSimpleInfos']) ? doc['albumSimpleInfos'] as Object[] : [];
      for (const entry of rawArr) {
        const o = asRecord(entry);
        if (!o) continue;
        const id = firstText([asString(o['albumCode']), asString(o['albumID']), asString(o['id'])]);
        const name = firstText([asString(o['albumName']), asString(o['name'])]);
        if (!id || !name) continue;
        items.push({ id, source: 'hw', kind: 'album', name, artist: extractArtists(o) || '未知歌手', cover: extractCoverUrl(o), count: asNumber(o['songNum'], asNumber(o['songCount'], 0)) });
      }
    } else {
      const rawArr = Array.isArray(doc['artistSimpleInfos']) ? doc['artistSimpleInfos'] as Object[] : [];
      for (const entry of rawArr) {
        const o = asRecord(entry);
        if (!o) continue;
        const id = firstText([asString(o['artistCode']), asString(o['artistID']), asString(o['id'])]);
        const name = firstText([asString(o['artistName']), asString(o['singerName']), asString(o['name'])]);
        if (!id || !name) continue;
        items.push({ id, source: 'hw', kind: 'artist', name, artist: asString(o['area']) || '华为音乐歌手', cover: extractCoverUrl(o), count: asNumber(o['songNum'], asNumber(o['songCount'], 0)) });
      }
    }
    const hasMore = doc['hasNextPage'] === true;
    return { items, total: hasMore ? start + items.length + safeLimit : start + items.length, hasMore };
  }

  async entityTracks(id: string, kind: string): Promise<Song[]> {
    if (kind === 'owned-playlist') return (await this.fetchOwnedPlaylist(id)).tracks;
    if (kind === 'saved-playlist') return (await this.fetchSavedPlaylist(id)).tracks;
    if (kind === 'hw-favorites') return this.effectiveFavorites();
    if (kind === 'hw-recent') return this.effectiveRecent();
    if (kind === 'artist') {
      try {
        await this.callApi('artist-detail', [
          { key: 'artistCode', value: id }, { key: 'songNum', value: '3' }, { key: 'albumNum', value: '20' },
        ], '', true);
      } catch (_) {}
      const tracks: Song[] = [];
      const seen = new Set<string>();
      for (let page = 0; page < 4; page += 1) {
        const start = page * PAGE_LIMIT;
        const doc = await this.callApi('artist-songs', [
          { key: 'artistCode', value: id }, { key: 'start', value: String(start) }, { key: 'limit', value: String(PAGE_LIMIT) },
        ], '', true);
        const rawArr = Array.isArray(doc['songSimpleInfos']) ? doc['songSimpleInfos'] as Object[] : [];
        if (rawArr.length === 0) break;
        let added = 0;
        for (const item of rawArr) {
          const s = normalizeSong(asRecord(item));
          if (!s || seen.has(s.id)) continue;
          seen.add(s.id);
          tracks.push(s);
          added += 1;
        }
        if (rawArr.length < PAGE_LIMIT || added === 0) break;
      }
      return tracks;
    }
    const tracks: Song[] = [];
    const seen = new Set<string>();
    for (let page = 0; page < 5; page += 1) {
      const start = page * PAGE_LIMIT;
      const doc = await this.callApi('album-detail', [
        { key: 'albumCode', value: id }, { key: 'start', value: String(start) }, { key: 'limit', value: String(PAGE_LIMIT) },
      ], '', true);
      const info = asRecord(doc['albumInfoEx']);
      const rawArr = info && Array.isArray(info['songSimpleInfos']) ? info['songSimpleInfos'] as Object[] : [];
      if (rawArr.length === 0) break;
      let added = 0;
      for (const item of rawArr) {
        const s = normalizeSong(asRecord(item));
        if (!s || seen.has(s.id)) continue;
        seen.add(s.id);
        tracks.push(s);
        added += 1;
      }
      if (rawArr.length < PAGE_LIMIT || added === 0) break;
    }
    return tracks;
  }

  async songDetailCover(songCode: string): Promise<string> {
    if (!songCode || !this.isDigestConfigured()) return '';
    try {
      const doc = await this.callApi('song-detail', [{ key: 'songCode', value: songCode }], '', true);
      return extractCoverUrl(asRecord(doc['songInfo']) ?? doc);
    } catch (_) {
      return '';
    }
  }

  async buildHomeFeedSlice(): Promise<HuaweiHomeFeedSlice | null> {
    const favs = this.effectiveFavorites();
    const recent = this.cachedRecent;
    const canQuery = this.isDigestConfigured();
    if (!canQuery && favs.length === 0 && recent.length === 0 && this.cachedPlaylistsMeta.length === 0) return null;

    const recommend: HuaweiFeedPlaylistItem[] = [];
    for (const meta of this.cachedPlaylistsMeta) {
      recommend.push({
        id: meta.id,
        name: meta.name,
        cover: meta.cover,
        count: meta.count,
        playCount: 0,
        source: 'hw',
        kind: meta.hwKind || 'owned-playlist',
      });
    }
    const hot: HuaweiFeedPlaylistItem[] = [];
    const charts: HuaweiFeedPlaylistItem[] = [];
    const newSongs: Song[] = [];
    const seenSongs = new Set<string>();
    const pushSong = (s: Song): void => {
      if (seenSongs.has(s.id)) return;
      seenSongs.add(s.id);
      newSongs.push(s);
    };
    recent.slice(0, 12).forEach(pushSong);
    favs.slice(0, 18).forEach(pushSong);

    if (favs.length > 0) {
      const favCover = favs.find((s: Song) => s.coverUrl.length > 0)?.coverUrl ?? '';
      charts.push({ id: 'hw-favorites', name: '华为音乐收藏热听', cover: favCover, count: favs.length, playCount: 0, source: 'hw', kind: 'hw-favorites' });
    }
    if (recent.length > 0) {
      const recCover = recent.find((s: Song) => s.coverUrl.length > 0)?.coverUrl ?? '';
      charts.push({ id: 'hw-recent', name: '华为音乐最近常听', cover: recCover, count: recent.length, playCount: 0, source: 'hw', kind: 'hw-recent' });
    }
    if (canQuery) {
      const seedQuery = (recent[0] && recent[0].singer) || (favs[0] && favs[0].singer) || '流行';
      try {
        const songRes = await this.searchSongs(seedQuery, 1, 20);
        songRes.items.forEach(pushSong);
      } catch (_) {}
      try {
        const albRes = await this.searchEntities('album', seedQuery, 1, 12);
        for (const alb of albRes.items) {
          const item: HuaweiFeedPlaylistItem = { id: alb.id, name: alb.name, cover: alb.cover, count: alb.count, playCount: 0, source: 'hw', kind: 'album' };
          hot.push(item);
          if (recommend.length < 8) recommend.push(item);
        }
      } catch (_) {}
    }
    return { recommend, hot, charts, newSongs };
  }

  async logout(clearSavedCredential: boolean = false): Promise<HuaweiStatusSnapshot> {
    this.cancelBrowserLogin();
    this.manuallyLoggedOut = true;
    this.oauthAccessToken = '';
    this.oauthRefreshToken = '';
    this.oauthExpiresAt = 0;
    this.oauthIdToken = '';
    this.sessionToken = '';
    this.sessionUpdatedAt = 0;
    this.snsUserId = '';
    this.displayName = '';
    this.membership = null;
    this.cachedFavorites = [];
    this.localAddedFavorites = [];
    this.localRemovedFavKeys = new Set<string>();
    this.cachedRecent = [];
    this.cachedPlaylistsMeta = [];
    this.lastError = '';
    if (clearSavedCredential) {
      await this.clearPasswordCredential();
    }
    await this.persist();
    return this.status();
  }
}

export const huaweiMusic = new HuaweiMusicController();
