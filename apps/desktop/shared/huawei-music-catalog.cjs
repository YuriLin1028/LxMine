'use strict';

const crypto = require('node:crypto');

const DEFAULT_API_HOST = 'https://api-drcn.music.dbankcloud.cn';
const DEFAULT_OAUTH_AUTHORIZE_URL = 'https://oauth-login.platform.hicloud.com/oauth2/v3/authorize';
const DEFAULT_OAUTH_TOKEN_URL = 'https://oauth-login.cloud.huawei.com/oauth2/v3/token';
const DEFAULT_HUAWEI_CLIENT_ID = '101444301';
const DEFAULT_HUAWEI_REDIRECT_URI = 'hms://redirect_url';
const DEFAULT_DESKTOP_REDIRECT_URI = 'hms://redirect_url';
const DEFAULT_MOBILE_REDIRECT_URI = 'hms://redirect_url';
const DEFAULT_DIGEST_USERNAME = 'app-music-baseline';
const HUAWEI_MUSIC_USER_AGENT = 'model=HBN-AL00,brand=HUAWEI,rom=0,emui=0,os=12,apilevel=31,manufacturer=HUAWEI,useBrandCust=false,harmonyApiLevel=0,huaweiOsBrand=';
const DEFAULT_OAUTH_SCOPES = 'openid profile';
const MAX_RESPONSE_BYTES = 16 * 1024 * 1024;

// 对齐「华为音乐完整接入方案-2.0.13」endpoints.json（全部 baseline 读写、会话、播放与会员接口）。
const HUAWEI_MUSIC_ENDPOINTS = Object.freeze({
  search: {
    name: '搜索歌曲、专辑或歌手',
    method: 'POST',
    path: '/music-search-service/v10/service/fuzzysearch',
    authorization: 'baseline',
    session: false,
    effect: 'read',
  },
  'search-playlists': {
    name: '搜索平台公开歌单',
    method: 'POST',
    path: '/music-search-service/v10/service/fuzzysearch',
    authorization: 'baseline',
    session: false,
    effect: 'read',
  },
  'song-detail': {
    name: '歌曲详情与音质元数据',
    method: 'GET',
    path: '/music-metacontent-service/v1/service/song/detail/bysongcode',
    authorization: 'baseline',
    session: false,
    effect: 'read',
  },
  'artist-detail': {
    name: '歌手资料',
    method: 'GET',
    path: '/music-metacontent-service/v1/service/artist/detail/byartistcode',
    authorization: 'baseline',
    session: false,
    effect: 'read',
  },
  'artist-songs': {
    name: '歌手歌曲',
    method: 'GET',
    path: '/music-metacontent-service/v1/service/song/simple/byartistcode',
    authorization: 'baseline',
    session: false,
    effect: 'read',
  },
  'album-detail': {
    name: '专辑详情及曲目',
    method: 'GET',
    path: '/music-metacontent-service/v1/service/album/detail/byalbumcode',
    authorization: 'baseline',
    session: false,
    effect: 'read',
  },
  favorites: {
    name: '收藏或歌单列表',
    method: 'POST',
    path: '/music-userbehavior-service/v3/service/favorite/simple/all',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  collections: {
    name: '账号歌单与榜单集合',
    method: 'POST',
    path: '/music-userbehavior-service/v3/service/favorite/simple/all',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'favorites-v5': {
    name: '收藏列表及云端排序数据',
    method: 'POST',
    path: '/music-userbehavior-service/v5/service/favorite/simple/all',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'favorite-exists': {
    name: '歌曲收藏状态',
    method: 'GET',
    path: '/music-userbehavior-service/v1/service/favorite/simple/exist',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'favorite-create': {
    name: '收藏歌曲',
    method: 'POST',
    path: '/music-userbehavior-service/v1/service/favorite/create',
    authorization: 'baseline',
    session: true,
    effect: 'write',
  },
  'favorite-delete': {
    name: '取消收藏歌曲',
    method: 'POST',
    path: '/music-userbehavior-service/v1/service/favorite/delete',
    authorization: 'baseline',
    session: true,
    effect: 'write',
  },
  recent: {
    name: '最近播放',
    method: 'GET',
    path: '/music-userbehavior-service/v1/service/recentlyplayed/query',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'owned-playlist': {
    name: '自建歌单曲目',
    method: 'POST',
    path: '/music-userbehavior-service/v4/service/playlist/detail/all',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'owned-playlist-v1': {
    name: '自建歌单曲目旧版',
    method: 'GET',
    path: '/music-userbehavior-service/v1/service/playlist/detail/all',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'saved-playlist': {
    name: '收藏歌单曲目',
    method: 'GET',
    path: '/music-operation-service/v3/service/musiclist/detail/bymusiclistid',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'playlist-create': {
    name: '新建自建歌单',
    method: 'POST',
    path: '/music-userbehavior-service/v1/service/playlist/create',
    authorization: 'baseline',
    session: true,
    effect: 'write',
  },
  'playlist-delete': {
    name: '删除自建歌单',
    method: 'POST',
    path: '/music-userbehavior-service/v1/service/playlist/delete',
    authorization: 'baseline',
    session: true,
    effect: 'write',
  },
  'playlist-song-create': {
    name: '向自建歌单添加歌曲',
    method: 'POST',
    path: '/music-userbehavior-service/v1/service/playlist/song/create',
    authorization: 'baseline',
    session: true,
    effect: 'write',
  },
  'playlist-song-delete': {
    name: '从自建歌单移除歌曲',
    method: 'POST',
    path: '/music-userbehavior-service/v1/service/playlist/song/delete',
    authorization: 'baseline',
    session: true,
    effect: 'write',
  },
  'similar-songs': {
    name: '相似歌曲',
    method: 'POST',
    path: '/music-recommend-service/v2/service/recommend/querysimilar',
    authorization: 'baseline',
    session: false,
    effect: 'read',
  },
  'play-song': {
    name: '解析歌曲音频',
    method: 'POST',
    path: '/music-play-service/v3/service/file/bycontentcode',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'song-dislike': {
    name: '推荐歌曲不感兴趣',
    method: 'POST',
    path: '/music-userbehavior-service/v1/service/dislike/create',
    authorization: 'baseline',
    session: true,
    effect: 'write',
  },
  subscription: {
    name: '音乐会员订阅信息',
    method: 'GET',
    path: '/music-order-service/v4/service/subscription/detail',
    authorization: 'baseline',
    session: true,
    effect: 'read',
  },
  'music-session': {
    name: '音乐会话交换',
    method: 'POST',
    path: '/music-odpapp-service/v5/service/userinfo/loginex',
    authorization: 'baseline',
    session: false,
    effect: 'session',
  },
});

const VALID_DIGEST_MODES = new Set(['baseline', 'wsse-sha256', 'hmac-sha256']);

function cleanText(value, fallback = '', maxLen = 1024) {
  const s = String(value == null ? '' : value).replace(/\0/g, '').trim();
  return (s || String(fallback || '')).slice(0, maxLen);
}

function normalizeUrl(value, fallback) {
  const raw = cleanText(value, fallback, 512).replace(/\/+$/, '');
  if (!raw) return fallback;
  try {
    const parsed = new URL(raw);
    if (parsed.protocol !== 'https:' && parsed.protocol !== 'http:') return fallback;
    return parsed.toString().replace(/\/+$/, '');
  } catch (_) {
    return fallback;
  }
}

function normalizeRedirectUri(value, fallback = DEFAULT_DESKTOP_REDIRECT_URI) {
  const raw = cleanText(value, fallback, 512);
  if (!raw) return fallback;
  try {
    const parsed = new URL(raw);
    if (parsed.protocol === 'hms:' || parsed.protocol === 'http:' || parsed.protocol === 'https:' || parsed.protocol === 'lxmine:') {
      return raw;
    }
    return fallback;
  } catch (_) {
    return fallback;
  }
}

function normalizeScopes(value) {
  const list = Array.isArray(value)
    ? value
    : String(value == null ? DEFAULT_OAUTH_SCOPES : value).split(/[\s,;]+/);
  const unique = [];
  const seen = new Set();
  for (const item of list) {
    const token = cleanText(item, '', 160);
    if (!token || seen.has(token)) continue;
    seen.add(token);
    unique.push(token);
  }
  return unique.length ? unique.join(' ') : DEFAULT_OAUTH_SCOPES;
}

function defaultHuaweiConfig(defaultRedirectUri = DEFAULT_DESKTOP_REDIRECT_URI) {
  return {
    clientId: DEFAULT_HUAWEI_CLIENT_ID,
    clientSecret: '',
    redirectUri: defaultRedirectUri,
    scopes: DEFAULT_OAUTH_SCOPES,
    oauthAuthorizeUrl: DEFAULT_OAUTH_AUTHORIZE_URL,
    oauthTokenUrl: DEFAULT_OAUTH_TOKEN_URL,
    apiHost: DEFAULT_API_HOST,
    digestUsername: DEFAULT_DIGEST_USERNAME,
    digestSecret: '',
    digestMode: 'baseline',
    customHeaders: {},
    syncFavorites: true,
    syncPlaylists: true,
    syncRecent: true,
    autoSyncOnLogin: true,
    mergeFavorites: false,
    mergeRecent: false,
  };
}

function normalizeCustomHeaders(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
  const out = {};
  for (const [k, v] of Object.entries(raw)) {
    const key = cleanText(k, '', 80);
    const val = cleanText(v, '', 512);
    if (!key || !val) continue;
    if (/^(authorization|host|content-length|cookie)$/i.test(key)) continue;
    out[key] = val;
  }
  return out;
}

function normalizeHuaweiConfig(raw = {}, fallbackRedirectUri = DEFAULT_DESKTOP_REDIRECT_URI) {
  const base = defaultHuaweiConfig(fallbackRedirectUri);
  const src = raw && typeof raw === 'object' ? raw : {};
  const nestedOauth = src.oauth && typeof src.oauth === 'object' ? src.oauth : {};
  const nestedDigest = src.digest && typeof src.digest === 'object' ? src.digest : {};
  const digestModeRaw = cleanText(src.digestMode ?? nestedDigest.mode, base.digestMode, 32).toLowerCase();
  const rawClientId = cleanText(src.clientId ?? src.client_id ?? nestedOauth.clientId ?? nestedOauth.client_id, '', 256);
  const effectiveClientId = (!rawClientId || rawClientId === '6917621881923326327') ? base.clientId : rawClientId;
  const rawRedirect = cleanText(src.redirectUri ?? src.redirect_uri ?? nestedOauth.redirectUri ?? nestedOauth.redirect_uri, '', 512);
  const effectiveRedirect = (!rawRedirect || rawRedirect === 'http://127.0.0.1:43881/callback' || rawRedirect === 'lxmine://huawei-auth')
    ? base.redirectUri
    : normalizeRedirectUri(rawRedirect, base.redirectUri);
  const rawAuthorize = cleanText(src.oauthAuthorizeUrl ?? nestedOauth.authorizeUrl, '', 512);
  const effectiveAuthorize = (!rawAuthorize || rawAuthorize === 'https://oauth-login.cloud.huawei.com/oauth2/v3/authorize')
    ? base.oauthAuthorizeUrl
    : normalizeUrl(rawAuthorize, base.oauthAuthorizeUrl);
  return {
    clientId: effectiveClientId,
    clientSecret: cleanText(src.clientSecret ?? src.client_secret ?? nestedOauth.clientSecret ?? nestedOauth.client_secret, '', 512),
    redirectUri: effectiveRedirect,
    scopes: normalizeScopes(src.scopes ?? src.scope ?? nestedOauth.scopes ?? nestedOauth.scope ?? base.scopes),
    oauthAuthorizeUrl: effectiveAuthorize,
    oauthTokenUrl: normalizeUrl(src.oauthTokenUrl ?? nestedOauth.tokenUrl, base.oauthTokenUrl),
    apiHost: normalizeUrl(src.apiHost ?? src.host, base.apiHost),
    digestUsername: cleanText(src.digestUsername ?? src.username ?? nestedDigest.username, base.digestUsername, 256),
    digestSecret: cleanText(src.digestSecret ?? nestedDigest.secret, '', 512),
    digestMode: VALID_DIGEST_MODES.has(digestModeRaw) ? digestModeRaw : 'baseline',
    customHeaders: normalizeCustomHeaders(src.customHeaders ?? nestedDigest.headers),
    syncFavorites: src.syncFavorites !== false,
    syncPlaylists: src.syncPlaylists !== false,
    syncRecent: src.syncRecent !== false,
    autoSyncOnLogin: src.autoSyncOnLogin !== false,
    mergeFavorites: src.mergeFavorites === true,
    mergeRecent: src.mergeRecent === true,
  };
}

function publicHuaweiConfig(config) {
  const norm = normalizeHuaweiConfig(config);
  return {
    clientId: norm.clientId,
    hasClientSecret: Boolean(norm.clientSecret),
    redirectUri: norm.redirectUri,
    scopes: norm.scopes,
    oauthAuthorizeUrl: norm.oauthAuthorizeUrl,
    oauthTokenUrl: norm.oauthTokenUrl,
    apiHost: norm.apiHost,
    digestUsername: norm.digestUsername,
    hasDigestSecret: Boolean(norm.digestSecret),
    digestMode: norm.digestMode,
    customHeadersCount: Object.keys(norm.customHeaders || {}).length,
    syncFavorites: norm.syncFavorites,
    syncPlaylists: norm.syncPlaylists,
    syncRecent: norm.syncRecent,
    autoSyncOnLogin: norm.autoSyncOnLogin,
    mergeFavorites: norm.mergeFavorites,
    mergeRecent: norm.mergeRecent,
  };
}

function base64UrlEncode(buf) {
  return Buffer.from(buf).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function generatePkcePair() {
  const verifier = base64UrlEncode(crypto.randomBytes(32));
  const challenge = base64UrlEncode(crypto.createHash('sha256').update(verifier).digest());
  return { verifier, challenge, method: 'S256' };
}

function generateOAuthState() {
  return crypto.randomBytes(24).toString('hex');
}

function buildAuthorizationUrl(config, { state, codeChallenge } = {}) {
  const norm = normalizeHuaweiConfig(config);
  if (!norm.clientId) throw new Error('请先配置华为开发者 Client ID');
  const url = new URL(norm.oauthAuthorizeUrl);
  url.searchParams.set('response_type', 'code');
  url.searchParams.set('client_id', norm.clientId);
  url.searchParams.set('redirect_uri', norm.redirectUri);
  url.searchParams.set('scope', norm.scopes);
  url.searchParams.set('access_type', 'offline');
  url.searchParams.set('countryCode', 'cn');
  url.searchParams.set('ui_locales', 'zh-cn');
  if (state) url.searchParams.set('state', String(state));
  if (codeChallenge) {
    url.searchParams.set('code_challenge', String(codeChallenge));
    url.searchParams.set('code_challenge_method', 'S256');
  }
  return url.toString();
}

function parseCallbackInput(rawInput) {
  const text = cleanText(rawInput, '', 8192);
  if (!text) return { kind: 'empty' };
  if (/^(https?|hms|lxmine):\/\//i.test(text) || text.startsWith('?') || text.includes('code=') || text.includes('access_token=')) {
    let params = null;
    try {
      const parsed = new URL(text.startsWith('?') ? 'http://localhost/' + text : text);
      params = new URLSearchParams(parsed.search);
      if (parsed.hash && parsed.hash.length > 1) {
        const hashParams = new URLSearchParams(parsed.hash.replace(/^#/, ''));
        for (const [k, v] of hashParams.entries()) {
          if (!params.has(k)) params.set(k, v);
        }
      }
    } catch (_) {
      params = new URLSearchParams(text.replace(/^[?#]/, ''));
    }
    const error = cleanText(params.get('error'), '', 120);
    const errorDesc = cleanText(params.get('error_description'), '', 240);
    if (error) return { kind: 'error', error, errorDescription: errorDesc };
    const code = cleanText(params.get('code'), '', 2048);
    const state = cleanText(params.get('state'), '', 256);
    if (code) return { kind: 'code', code, state };
    const accessToken = cleanText(params.get('access_token') || params.get('accessToken'), '', 4096);
    if (accessToken) return { kind: 'token', accessToken };
  }
  // 兼容直接粘贴 JSON 令牌响应或裸 HMS OAuth accessToken。
  if (text.startsWith('{') && text.endsWith('}')) {
    try {
      const parsed = JSON.parse(text);
      const accessToken = cleanText(parsed.access_token || parsed.accessToken, '', 4096);
      const refreshToken = cleanText(parsed.refresh_token || parsed.refreshToken, '', 4096);
      const idToken = cleanText(parsed.id_token || parsed.idToken, '', 8192);
      if (accessToken) {
        return {
          kind: 'token',
          accessToken,
          refreshToken,
          idToken,
          expiresIn: Number(parsed.expires_in || parsed.expiresIn || 0) || 0,
        };
      }
    } catch (_) {}
  }
  return { kind: 'token', accessToken: text };
}

function decodeIdTokenProfile(idToken) {
  const token = cleanText(idToken, '', 16384);
  const parts = token.split('.');
  if (parts.length < 2) return {};
  try {
    const padded = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const json = Buffer.from(padded + '='.repeat((4 - (padded.length % 4)) % 4), 'base64').toString('utf8');
    const payload = JSON.parse(json);
    if (!payload || typeof payload !== 'object') return {};
    return {
      sub: cleanText(payload.sub, '', 128),
      displayName: cleanText(payload.display_name || payload.name || payload.nickname || payload.preferred_username, '', 120),
      avatarUrl: cleanText(payload.picture || payload.avatar || '', '', 512),
    };
  } catch (_) {
    return {};
  }
}

function formatUtcRfc3339(date = new Date()) {
  const d = date instanceof Date ? date : new Date(date);
  return d.toISOString().replace(/\.\d{3}Z$/, 'Z');
}

function escapeDigestParam(value) {
  return String(value == null ? '' : value).replace(/\\/g, '\\\\').replace(/"/g, '\\"');
}

// 对齐「华为音乐完整接入方案-2.0.13」http.go / authorization.go：
// Digest username=app-music-baseline, nonce=<48位hex>, created=<UTC RFC3339>[, token=<session>]
function buildBaselineDigestHeader({
  username = DEFAULT_DIGEST_USERNAME,
  token = '',
  secret = '',
  mode = 'baseline',
  nonce,
  created,
  method = 'GET',
  path = '/',
  body = '',
} = {}) {
  const safeUser = cleanText(username, DEFAULT_DIGEST_USERNAME, 256).replace(/[\r\n,]/g, '');
  const safeNonce = cleanText(nonce, '', 128).replace(/[\r\n,]/g, '') || crypto.randomBytes(24).toString('hex');
  const safeCreated = cleanText(created, '', 64).replace(/[\r\n,]/g, '') || formatUtcRfc3339();
  const safeToken = cleanText(token, '', 4096).replace(/[\r\n,]/g, '');
  const parts = [
    `username=${safeUser}`,
    `nonce=${safeNonce}`,
    `created=${safeCreated}`,
  ];
  const safeSecret = cleanText(secret, '', 512);
  const normalizedMode = VALID_DIGEST_MODES.has(mode) ? mode : 'baseline';
  if (safeSecret && normalizedMode === 'wsse-sha256') {
    const digest = crypto.createHash('sha256').update(`${safeNonce}${safeCreated}${safeSecret}`, 'utf8').digest('base64');
    parts.push(`digest=${digest}`);
  } else if (safeSecret && normalizedMode === 'hmac-sha256') {
    const bodyHash = crypto.createHash('sha256').update(typeof body === 'string' ? body : (body || '')).digest('hex');
    const canonical = `${String(method || 'GET').toUpperCase()}\n${String(path || '/')}\n${safeNonce}\n${safeCreated}\n${bodyHash}`;
    const digest = crypto.createHmac('sha256', safeSecret).update(canonical, 'utf8').digest('hex');
    parts.push(`digest=${digest}`);
  }
  if (safeToken) {
    parts.push(`token=${safeToken}`);
  }
  return `Digest ${parts.join(', ')}`;
}

function buildQueryString(query) {
  if (!query || typeof query !== 'object') return '';
  const pairs = [];
  for (const [key, rawVal] of Object.entries(query)) {
    if (rawVal == null) continue;
    if (Array.isArray(rawVal)) {
      for (const item of rawVal) {
        if (item == null) continue;
        pairs.push(`${encodeURIComponent(key)}=${encodeURIComponent(String(item))}`);
      }
    } else {
      pairs.push(`${encodeURIComponent(key)}=${encodeURIComponent(String(rawVal))}`);
    }
  }
  return pairs.join('&');
}

class HuaweiApiError extends Error {
  constructor(operation, httpStatus, resultCode, detail = '') {
    const codePart = resultCode ? `（结果码 ${resultCode}）` : '';
    const detailPart = detail ? `：${detail}` : '';
    super(`华为音乐接口 ${operation} 调用失败：HTTP ${httpStatus}${codePart}${detailPart}`);
    this.name = 'HuaweiApiError';
    this.operation = operation;
    this.httpStatus = Number(httpStatus) || 0;
    this.resultCode = String(resultCode || '');
    this.detail = String(detail || '');
  }
}

const HUAWEI_AUTH_EXPIRED_CODES = new Set([
  '401', '403', '000401', '000403',
  '1101', '1102', '1107', '1203',
  '001001', '001002', '001003',
  '100001', '100002', '100003', '100005', '100006', '100007',
  '100101', '100102', '300001', '990000', '990006',
]);

function isHuaweiAuthExpiredError(httpStatus, resultCode = '', detail = '') {
  const status = Number(httpStatus) || 0;
  if (status === 401 || status === 403) return true;
  const code = String(resultCode == null ? '' : resultCode).trim();
  if (code && HUAWEI_AUTH_EXPIRED_CODES.has(code)) return true;
  const text = String(detail || '').toLowerCase();
  if (text && /token|session|expire|invalid.?auth|unauth|not.?login|login.?again|relogin|失效|过期|未登录|重新登录|登录态|认证失败|鉴权失败|会话/.test(text)) {
    return true;
  }
  return false;
}

function maskHuaweiAccount(raw) {
  const s = cleanText(raw, '', 160);
  if (!s) return '';
  const at = s.indexOf('@');
  if (at > 0 && at < s.length - 1) {
    const local = s.slice(0, at);
    const domain = s.slice(at + 1);
    const maskedLocal = local.length <= 2
      ? `${local[0]}***`
      : `${local[0]}***${local.slice(-1)}`;
    return `${maskedLocal}@${domain}`;
  }
  if (/^\+?\d{7,}$/.test(s)) {
    return `${s.slice(0, 3)}****${s.slice(-4)}`;
  }
  if (s.length <= 2) return `${s[0]}*`;
  return `${s.slice(0, 2)}***${s.slice(-2)}`;
}

function parseHuaweiApiResponse(status, rawText, operation) {
  let doc = null;
  if (typeof rawText === 'string' && rawText.trim()) {
    try {
      const parsed = JSON.parse(rawText);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) doc = parsed;
    } catch (_) {
      doc = null;
    }
  }
  let code = '';
  let detail = '';
  if (doc && doc.result && typeof doc.result === 'object') {
    if (doc.result.resultCode != null) code = String(doc.result.resultCode);
    detail = cleanText(doc.result.resultMessage || doc.result.resultDesc || doc.result.resultMsg || doc.result.message || '', '', 160);
  }
  const hasErrorObj = Boolean(doc && doc.error != null);
  if (status < 200 || status >= 300 || hasErrorObj || code !== '000000') {
    throw new HuaweiApiError(operation, status, code, detail);
  }
  return doc;
}

function isHuaweiPreviewPlayback(doc, fileUrl = '') {
  const u = String(fileUrl || '').trim();
  if (u && (/\/preview\//i.test(u) || /-64k-ftd-p\.(mp3|m4a)/i.test(u) || /-p\.(mp3|m4a|flac)(\?|$)/i.test(u))) {
    return true;
  }
  if (doc && typeof doc === 'object') {
    if (doc.isAudition === true || Number(doc.auditionFlag) === 1) return true;
    const auditionStr = String(doc.auditionFlag ?? '').trim().toLowerCase();
    if (auditionStr === 'true' || auditionStr === '1') return true;
    // 华为 bycontentcode 实测协议：type === '1' 为完整音频（即便同时附带 auditionTime/auditionEnd 高潮试听区间元数据），
    // type === '2' 才表示试听片段；仅当未返回 type 且存在 auditionTime/auditionEnd 时兜底判为试听。
    const docType = String(doc.type ?? '').trim().toLowerCase();
    if (docType === '2') return true;
    if (docType === '1' || docType.includes('flac') || docType.includes('mp3') || docType.includes('mpeg')) return false;
    if (Number(doc.auditionTime) > 0 || Number(doc.auditionEnd) > 0) return true;
  }
  return false;
}

function upgradeHttpsUrl(value) {
  const url = cleanText(value, '', 1024);
  if (!url) return '';
  if (url.startsWith('//')) return 'https:' + url;
  if (/^http:\/\//i.test(url)) return url.replace(/^http:\/\//i, 'https://');
  return /^https:\/\//i.test(url) ? url : '';
}

function pickPictureUrl(picture) {
  if (!picture) return '';
  if (typeof picture === 'string') return upgradeHttpsUrl(picture);
  if (typeof picture !== 'object') return '';
  return upgradeHttpsUrl(
    picture.bigImgURL ||
    picture.middleImgURL ||
    picture.smallImgURL ||
    picture.bigImgUrl ||
    picture.middleImgUrl ||
    picture.smallImgUrl ||
    picture.bImg ||
    picture.mImg ||
    picture.sImg ||
    picture.url ||
    ''
  );
}

function parseObjectOrJsonString(value) {
  if (!value) return {};
  if (typeof value === 'object' && !Array.isArray(value)) return value;
  if (typeof value === 'string') {
    const s = value.trim();
    if (s.startsWith('{') && s.endsWith('}')) {
      try {
        const parsed = JSON.parse(s);
        if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) return parsed;
      } catch (_) {}
    }
  }
  return {};
}

// 严格对齐 README.md 封面元数据说明：picture.{big,middle,small}ImgURL、coverUrl、cover、albumNamePair.picture、contentExInfo.picture。
function extractCoverUrl(item) {
  if (!item || typeof item !== 'object') return '';
  const contentEx = parseObjectOrJsonString(item.contentExInfo);
  const candidates = [
    pickPictureUrl(item.picture),
    pickPictureUrl(item.pic),
    upgradeHttpsUrl(item.coverUrl || item.cover || item.picUrl || item.imgUrl || item.imageUrl),
    pickPictureUrl(item.albumNamePair && item.albumNamePair.picture),
    pickPictureUrl(contentEx.picture),
    pickPictureUrl(contentEx.pic),
    pickPictureUrl(item.songInfo && (item.songInfo.picture || item.songInfo.pic)),
    pickPictureUrl(item.songSimpleInfo && (item.songSimpleInfo.picture || item.songSimpleInfo.pic)),
    pickPictureUrl(item.album && (item.album.picture || item.album.pic)),
  ];
  return candidates.find(Boolean) || '';
}

function extractArtists(item) {
  if (!item || typeof item !== 'object') return '';
  const arrays = [item.artistNamePairs, item.artists, item.arts, item.singerList, item.singers];
  for (const list of arrays) {
    if (!Array.isArray(list) || !list.length) continue;
    const names = list
      .map((entry) => (typeof entry === 'string' ? entry : (entry && (entry.name || entry.NM || entry.artistName || entry.singerName || entry.title))))
      .map((n) => cleanText(n, '', 120))
      .filter(Boolean);
    if (names.length) return names.join(' / ');
  }
  return cleanText(item.singerName || item.artistName || item.artNM || item.singer || item.artist || '', '', 200);
}

function normalizeDurationMs(rawDuration) {
  const num = Number(rawDuration);
  if (!Number.isFinite(num) || num <= 0) return 0;
  return num < 10000 ? Math.round(num * 1000) : Math.round(num);
}

function normalizeHuaweiSong(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const inner = (raw.songSimpleInfo && typeof raw.songSimpleInfo === 'object')
    ? raw.songSimpleInfo
    : ((raw.songInfo && typeof raw.songInfo === 'object') ? raw.songInfo : raw);
  const contentEx = parseObjectOrJsonString(raw.contentExInfo || inner.contentExInfo);
  const id = cleanText(
    inner.songCode || inner.songID || inner.songId || inner.ID || raw.contentID || raw.contentId || raw.ID || contentEx.songCode || contentEx.contentCode || inner.id || raw.id,
    '',
    128
  );
  const name = cleanText(
    inner.songName || inner.NM || inner.name || inner.title || raw.contentName || raw.NM || contentEx.songName || contentEx.name,
    '',
    256
  );
  if (!id || !name) return null;
  const singer = extractArtists(inner) || extractArtists(contentEx) || cleanText(contentEx.artistNames, '', 200) || extractArtists(raw) || '未知歌手';
  const albumPair = inner.albumNamePair && typeof inner.albumNamePair === 'object' ? inner.albumNamePair : {};
  const albumName = cleanText(
    albumPair.name || inner.albumName || inner.albNM || (inner.album && inner.album.albumName) || contentEx.albumName || raw.albumName || raw.albNM || '',
    '',
    256
  );
  const albumId = cleanText(
    albumPair.code || albumPair.id || inner.albumCode || inner.albumId || inner.albumID || inner.alID || contentEx.albumCode || raw.albumID || raw.alID || '',
    '',
    128
  );
  const durationMs = normalizeDurationMs(
    inner.durationMs ?? inner.duration ?? inner.songLength ?? contentEx.duration ?? contentEx.playTime ?? raw.duration
  );
  const coverUrl = extractCoverUrl(inner) || extractCoverUrl(raw) || extractCoverUrl(contentEx);
  return {
    source: 'hw',
    id,
    name,
    singer,
    albumName,
    albumId,
    durationMs,
    qualitys: ['128k', '320k', 'flac', 'flac24bit'],
    coverUrl,
  };
}

function normalizeHuaweiPlaylistEntry(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const contentType = Number(raw.contentType ?? raw.type ?? 0);
  const ex = parseObjectOrJsonString(raw.contentExInfo);
  const id = cleanText(
    raw.playListID || raw.playlistId || raw.musicListID || raw.musicListId || raw.contentID || raw.contentId || ex.playListID || ex.musicListID || raw.id,
    '',
    128
  );
  const name = cleanText(
    raw.playListName || raw.playlistName || raw.musicListName || raw.contentName || ex.playListName || ex.musicListName || ex.name || raw.name || raw.title,
    '',
    120
  );
  if (!id) return null;
  const kind = (contentType === 5 || Boolean(raw.playListID || ex.playListID)) ? 'owned' : 'saved';
  const coverUrl = extractCoverUrl(raw) || extractCoverUrl(ex);
  const trackCount = Math.max(0, Number(raw.totalCount ?? raw.songCount ?? raw.songNum ?? ex.songCount ?? ex.songNum ?? raw.count ?? 0) || 0);
  return {
    id,
    name: name || (kind === 'owned' ? `自建歌单 ${id}` : `收藏歌单 ${id}`),
    kind,
    contentType: contentType || (kind === 'owned' ? 5 : 4),
    coverUrl,
    trackCount,
  };
}

function formatExpireDate(value) {
  if (value == null || value === '') return '';
  const num = Number(value);
  if (Number.isFinite(num) && num > 0) {
    const ms = num < 1e12 ? num * 1000 : num;
    const d = new Date(ms);
    if (!Number.isNaN(d.getTime())) {
      const y = d.getFullYear();
      const m = String(d.getMonth() + 1).padStart(2, '0');
      const day = String(d.getDate()).padStart(2, '0');
      return `${y}-${m}-${day}`;
    }
  }
  const text = cleanText(value, '', 64);
  const parsed = new Date(text);
  if (!Number.isNaN(parsed.getTime())) {
    const y = parsed.getFullYear();
    const m = String(parsed.getMonth() + 1).padStart(2, '0');
    const day = String(parsed.getDate()).padStart(2, '0');
    return `${y}-${m}-${day}`;
  }
  return text;
}

function parseHuaweiValidDateMs(raw) {
  const s = cleanText(raw, '', 32);
  if (/^\d{14}/.test(s)) {
    const y = Number(s.slice(0, 4));
    const mo = Number(s.slice(4, 6)) - 1;
    const d = Number(s.slice(6, 8));
    const h = Number(s.slice(8, 10));
    const mi = Number(s.slice(10, 12));
    const sec = Number(s.slice(12, 14));
    const ms = Date.UTC(y, mo, d, h, mi, sec);
    return Number.isFinite(ms) ? ms : 0;
  }
  const num = Number(raw);
  if (Number.isFinite(num) && num > 0) return num < 1e12 ? num * 1000 : num;
  if (s) {
    const parsed = Date.parse(s);
    if (!Number.isNaN(parsed)) return parsed;
  }
  return 0;
}

function normalizeSubscription(doc) {
  const list = Array.isArray(doc && doc.domainSubInfos) ? doc.domainSubInfos : [];
  const now = Date.now();
  const productMap = {
    '30': { title: '超钻会员', rank: 30 },
    '6': { title: '超级音乐会员', rank: 20 },
    '1': { title: '音乐会员', rank: 10 },
  };
  const domains = [];
  for (const entry of list) {
    if (!entry || typeof entry !== 'object') continue;
    const domainType = cleanText(entry.domainType ?? entry.type ?? '', '', 32);
    // 对齐 2.0.13 entitlements.go：优先解析 domainSubInfos[].subInfos[].productInfo
    if (Array.isArray(entry.subInfos) && entry.subInfos.length) {
      for (const sub of entry.subInfos) {
        if (!sub || typeof sub !== 'object') continue;
        const info = sub.productInfo && typeof sub.productInfo === 'object' ? sub.productInfo : {};
        const typeId = cleanText(info.productType ?? sub.productType ?? '', '', 32);
        const mapped = productMap[typeId];
        if (!mapped && domainType !== '1' && domainType !== '6') continue;
        let title = mapped ? mapped.title : cleanText(info.productName || sub.productName || '华为音乐会员', '华为音乐会员', 120);
        let rank = mapped ? mapped.rank : 10;
        if (typeId === '6' && String(sub.isSplitProduct || '') === '1') {
          const desc = cleanText(info.productDesc || '', '', 200);
          if (desc.includes('超钻子套餐')) { title = '超钻会员'; rank = 30; }
        }
        const expireMs = parseHuaweiValidDateMs(sub.validDate ?? sub.endTime ?? sub.expireTime);
        const active = expireMs <= 0 || expireMs > now;
        domains.push({
          domainType,
          name: title,
          rank,
          active,
          expireMs,
          expireText: expireMs > 0 ? formatExpireDate(expireMs) : '',
          autoRenew: Boolean(sub.autoRenew || sub.isAutoRenew),
        });
      }
      continue;
    }
    const name = cleanText(
      entry.productName || entry.packageName || entry.vipName || entry.domainName || entry.subName || (domainType === '6' ? '超级音乐会员' : '华为音乐会员'),
      '华为音乐会员',
      120
    );
    const expireRaw = entry.endTime ?? entry.expireTime ?? entry.expirationDate ?? entry.validEndTime ?? entry.invalidTime ?? '';
    const expireMs = parseHuaweiValidDateMs(expireRaw);
    const rawStatus = entry.subStatus ?? entry.status ?? entry.state ?? entry.isVip ?? entry.vipFlag;
    const explicitActive = rawStatus === true || rawStatus === 1 || rawStatus === '1' || /^active|valid|normal|true$/i.test(String(rawStatus || ''));
    const explicitInactive = rawStatus === false || rawStatus === 0 || rawStatus === '0' || /^expired|inactive|none|false$/i.test(String(rawStatus || ''));
    const active = explicitActive ? (expireMs <= 0 || expireMs > now) : (!explicitInactive && expireMs > now);
    domains.push({
      domainType,
      name,
      rank: /超钻/.test(name) ? 30 : (/超级/.test(name) || domainType === '6' ? 20 : 10),
      active,
      expireMs,
      expireText: expireMs > 0 ? formatExpireDate(expireMs) : formatExpireDate(expireRaw),
      autoRenew: Boolean(entry.autoRenew || entry.isAutoRenew),
    });
  }
  const activeDomains = domains.filter((d) => d.active);
  const primary = activeDomains.sort((a, b) => (b.rank - a.rank) || (b.expireMs - a.expireMs))[0] || domains[0] || null;
  const isVip = activeDomains.length > 0;
  const isSvip = Boolean(isVip && primary && primary.rank >= 20);
  const planName = isVip ? (primary && primary.name) || '华为音乐 VIP' : '普通账号';
  const expireText = isVip && primary ? primary.expireText : '';
  const summaryText = isVip
    ? `${planName}${expireText ? `（至 ${expireText}）` : ''}`
    : '普通账号（可同步歌单与收藏，播放自动并发竞速）';
  return {
    isVip,
    isSvip,
    planName,
    expireMs: primary ? primary.expireMs : 0,
    expireText,
    summaryText,
    domains,
    updatedAt: now,
  };
}

function normalizeHuaweiArtist(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const id = cleanText(raw.artistCode || raw.artistID || raw.artistId || raw.id, '', 128);
  const name = cleanText(raw.artistName || raw.singerName || raw.name, '', 160);
  if (!id || !name) return null;
  return {
    id,
    name,
    kind: 'artist',
    source: 'hw',
    provider: 'huawei',
    cover: extractCoverUrl(raw),
    artist: cleanText(raw.introduction || raw.area || '华为音乐歌手', '', 120),
    count: Math.max(0, Number(raw.songNum ?? raw.songCount ?? raw.musicSize ?? 0) || 0),
  };
}

function normalizeHuaweiAlbum(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const id = cleanText(raw.albumCode || raw.albumID || raw.albumId || raw.id, '', 128);
  const name = cleanText(raw.albumName || raw.name || raw.title, '', 200);
  if (!id || !name) return null;
  return {
    id,
    name,
    kind: 'album',
    source: 'hw',
    provider: 'huawei',
    cover: extractCoverUrl(raw),
    artist: extractArtists(raw) || '未知歌手',
    count: Math.max(0, Number(raw.songNum ?? raw.songCount ?? raw.size ?? 0) || 0),
  };
}

module.exports = {
  DEFAULT_API_HOST,
  DEFAULT_OAUTH_AUTHORIZE_URL,
  DEFAULT_OAUTH_TOKEN_URL,
  DEFAULT_HUAWEI_CLIENT_ID,
  DEFAULT_HUAWEI_REDIRECT_URI,
  DEFAULT_DESKTOP_REDIRECT_URI,
  DEFAULT_MOBILE_REDIRECT_URI,
  DEFAULT_DIGEST_USERNAME,
  HUAWEI_MUSIC_USER_AGENT,
  DEFAULT_OAUTH_SCOPES,
  MAX_RESPONSE_BYTES,
  HUAWEI_MUSIC_ENDPOINTS,
  HuaweiApiError,
  isHuaweiAuthExpiredError,
  isHuaweiPreviewPlayback,
  maskHuaweiAccount,
  defaultHuaweiConfig,
  normalizeHuaweiConfig,
  publicHuaweiConfig,
  generatePkcePair,
  generateOAuthState,
  buildAuthorizationUrl,
  parseCallbackInput,
  decodeIdTokenProfile,
  formatUtcRfc3339,
  buildBaselineDigestHeader,
  buildQueryString,
  parseHuaweiApiResponse,
  extractCoverUrl,
  normalizeHuaweiSong,
  normalizeHuaweiPlaylistEntry,
  normalizeHuaweiArtist,
  normalizeHuaweiAlbum,
  normalizeSubscription,
};
