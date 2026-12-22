'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const https = require('node:https');
const { toMineTrack } = require('../shared/lxmine-track.cjs');
const { platformCandidates } = require('./lx/playlist.cjs');
const {
  normalizeQQVipPayload,
  resolveQQVipFromProbes,
  qqVipEntitlementRights,
} = require('../qq-vip-api');
const kugouApi = require('../kugou-api');

let ncmApi = null;
function getNcmApi() {
  if (!ncmApi) ncmApi = require('NeteaseCloudMusicApi');
  return ncmApi;
}

const ACCOUNTS_FILE_NAME = '.lxmine-platform-accounts.json';
const PLATFORMS = ['tx', 'wy', 'kg', 'kw'];
const PLATFORM_LABELS = {
  hw: '华为音乐',
  tx: 'QQ 音乐',
  wy: '网易云音乐',
  kg: '酷狗音乐',
  kw: '酷我音乐',
};
const CHROME_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
const PREVIEW_URL_RE = /(?:free_?trial|try_?listen|audition|shiting|\/yp\/p_\d+_\d+\/|preview_?(?:30|45|60)|(?:30|45|60)s_?trial|trial_?play|\/trial\/|[?&](?:free|try|trial|preview)=1(?:&|$))/i;

const QQ_HEADERS = {
  Referer: 'https://y.qq.com/',
  Origin: 'https://y.qq.com',
  'User-Agent': CHROME_UA,
};

const KUWO_HEADERS = {
  Referer: 'https://www.kuwo.cn/',
  Origin: 'https://www.kuwo.cn',
  'User-Agent': CHROME_UA,
};

const { qualityForBucket, inferActualQualityFromStream } = require('../shared/quality-catalog.cjs');

const QQ_QUALITY_TEMPLATES = [
  { key: 'master', level: 'master', label: '臻品母带', prefix: 'AI00', ext: '.flac', vipOnly: true, svipOnly: true },
  { key: 'flac24bit', level: 'flac24bit', label: 'Hi-Res', prefix: 'RS01', ext: '.flac', vipOnly: true, svipOnly: true },
  { key: 'flac', level: 'flac', label: 'SQ 无损', prefix: 'F000', ext: '.flac', vipOnly: true, svipOnly: false },
  { key: '320k', level: '320k', label: 'HQ 高品质', prefix: 'M800', ext: '.mp3', vipOnly: true, svipOnly: false },
  { key: '128k', level: '128k', label: '标准品质', prefix: 'M500', ext: '.mp3', vipOnly: false, svipOnly: false },
  { key: '128k', level: '128k', label: '标准品质', prefix: 'C400', ext: '.m4a', vipOnly: false, svipOnly: false },
];

const NETEASE_EAPI_KEY = Buffer.from('e82ckenh8dichen8', 'utf8');
function neteaseEapiEncryptHex(apiPath, payloadJson) {
  const digest = crypto.createHash('md5').update(`nobody${apiPath}use${payloadJson}md5forencrypt`).digest('hex');
  const text = `${apiPath}-36cd479b6b5-${payloadJson}-36cd479b6b5-${digest}`;
  const cipher = crypto.createCipheriv('aes-128-ecb', NETEASE_EAPI_KEY, null);
  return Buffer.concat([cipher.update(text, 'utf8'), cipher.final()]).toString('hex').toUpperCase();
}

function computeKuwoSecret(cookieVal, keyName = 'Hm_Iuvt_cdb524f42f23cer9b268564v7y735ewrq2324') {
  const val = String(cookieVal || '').trim();
  const key = String(keyName || '').trim();
  if (!val || !key) return '';
  let t = '';
  for (let i = 0; i < key.length; i += 1) t += key.charCodeAt(i).toString();
  const r = Math.floor(t.length / 5);
  const o = parseInt(
    t.charAt(r) + t.charAt(2 * r) + t.charAt(3 * r) + t.charAt(4 * r) + t.charAt(5 * r),
    10
  );
  if (!Number.isFinite(o) || o < 2) return '';
  const l = Math.ceil(key.length / 2);
  const c = 2147483647;
  const d = Math.round(1e9 * Math.random()) % 1e8;
  t += String(d);
  while (t.length > 10) {
    t = String(parseInt(t.substring(0, 10), 10) + parseInt(t.substring(10), 10));
  }
  let state = (o * Number(t) + l) % c;
  let out = '';
  for (let i = 0; i < val.length; i += 1) {
    const h = val.charCodeAt(i) ^ Math.floor((state / c) * 255);
    out += h < 16 ? `0${h.toString(16)}` : h.toString(16);
    state = (o * state + l) % c;
  }
  return out + d.toString(16).padStart(8, '0');
}

const NETEASE_QUALITY_CHAIN = [
  { key: 'jymaster', level: 'jymaster', br: 999000, svipOnly: true },
  { key: 'sky', level: 'sky', br: 999000, svipOnly: true },
  { key: 'jyeffect', level: 'jyeffect', br: 999000, svipOnly: true },
  { key: 'flac24bit', level: 'hires', br: 999000, vipOnly: true },
  { key: 'flac', level: 'lossless', br: 999000, vipOnly: true },
  { key: '320k', level: 'exhigh', br: 320000, vipOnly: false },
  { key: '128k', level: 'standard', br: 128000, vipOnly: false },
];

function cleanText(value, fallback = '', maxLen = 256) {
  const s = String(value == null ? '' : value).trim();
  return s ? s.slice(0, maxLen) : fallback;
}

function parseCookieString(raw) {
  const out = {};
  String(raw || '').split(/\r?\n/).forEach((line) => {
    line.split(';').forEach((part) => {
      const idx = part.indexOf('=');
      if (idx <= 0) return;
      const k = part.slice(0, idx).trim();
      const v = part.slice(idx + 1).trim();
      if (!k || /^(?:path|domain|expires|max-age|samesite|secure|httponly)$/i.test(k)) return;
      if (v) out[k] = v;
    });
  });
  return out;
}

function normalizeCookieHeader(raw) {
  const obj = parseCookieString(raw);
  return Object.entries(obj).map(([k, v]) => `${k}=${v}`).join('; ');
}

function qqCookieUin(obj) {
  const raw = obj.uin || obj.p_uin || obj.o_uin || obj.wxuin || obj.music_uin || obj.euin || '';
  return String(raw || '').replace(/^[oO]0*/, '').replace(/\D/g, '');
}

function qqCookiePlaybackKey(obj) {
  return String(obj.qm_keyst || obj.qqmusic_key || obj.music_key || '').trim();
}

function qqCookieMusicKey(obj) {
  return String(obj.qm_keyst || obj.qqmusic_key || obj.music_key || obj.p_skey || obj.skey || obj.wxrefresh_token || '').trim();
}

function qqGtk(obj) {
  const key = String(obj.qm_keyst || obj.qqmusic_key || obj.p_skey || obj.skey || '').trim();
  let hash = 5381;
  for (let i = 0; i < key.length; i += 1) {
    hash += (hash << 5) + key.charCodeAt(i);
  }
  return String(hash & 0x7fffffff);
}

function kuwoCookieUid(obj) {
  return String(obj.userid || obj.uid || obj.kw_uid || '').replace(/\D/g, '').trim();
}

function kuwoCookieSid(obj) {
  return String(obj.websid || obj.sid || obj.kw_sid || obj.token || '').trim();
}

function defaultSyncOptions() {
  return {
    syncFavorites: true,
    syncPlaylists: true,
    syncRecent: true,
    autoSyncOnLogin: true,
  };
}

function normalizeSyncOptions(raw = {}) {
  const src = raw && typeof raw === 'object' ? raw : {};
  return {
    syncFavorites: src.syncFavorites !== false,
    syncPlaylists: src.syncPlaylists !== false,
    syncRecent: src.syncRecent !== false,
    autoSyncOnLogin: src.autoSyncOnLogin !== false,
  };
}

function requestText(targetUrl, opts = {}, body = null) {
  return new Promise((resolve, reject) => {
    let parsed;
    try {
      parsed = new URL(targetUrl);
    } catch (e) {
      reject(e);
      return;
    }
    const lib = parsed.protocol === 'https:' ? https : http;
    let settled = false;
    let timer = null;
    const finish = (err, val) => {
      if (settled) return;
      settled = true;
      if (timer) clearTimeout(timer);
      if (err) reject(err);
      else resolve(val);
    };
    const req = lib.request(parsed, {
      method: opts.method || 'GET',
      headers: opts.headers || {},
    }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => {
        const text = Buffer.concat(chunks).toString('utf8');
        if (res.statusCode >= 400) {
          const err = new Error(`HTTP ${res.statusCode}`);
          err.statusCode = res.statusCode;
          err.body = text;
          finish(err);
          return;
        }
        finish(null, { statusCode: res.statusCode, headers: res.headers || {}, text });
      });
      res.on('error', (err) => finish(err));
      res.on('aborted', () => finish(new Error('RESPONSE_ABORTED')));
    });
    const timeoutMs = Math.max(400, Number(opts.timeoutMs) || 8000);
    timer = setTimeout(() => req.destroy(new Error('REQUEST_TIMEOUT')), timeoutMs);
    if (typeof timer.unref === 'function') timer.unref();
    req.on('error', (err) => finish(err));
    if (body) req.write(body);
    req.end();
  });
}

function parseJsonSafe(text) {
  const trimmed = String(text || '').trim().replace(/^[a-zA-Z0-9_$]+\(([\s\S]*)\)\s*;?$/, '$1');
  return JSON.parse(trimmed);
}

/**
 * Lightweight HTTP Range probe verifying an account-returned audio URL is genuinely
 * reachable audio and not an HTML error or 30s/60s preview clip.
 */
async function probePlayableAudioUrl(url, expectedDurationMs = 0, excludeUrlSet = null) {
  if (typeof url !== 'string' || !/^https?:\/\//i.test(url)) return { ok: false, reason: 'invalid_url' };
  if (excludeUrlSet && excludeUrlSet.has(url)) return { ok: false, reason: 'excluded_url' };
  const durMs = Math.max(0, Number(expectedDurationMs) || 0);
  if (durMs >= 45000 && PREVIEW_URL_RE.test(url)) return { ok: false, reason: 'preview_url' };

  const headers = { Range: 'bytes=0-1', 'User-Agent': CHROME_UA };
  try {
    const host = new URL(url).hostname.toLowerCase();
    if (host.includes('163.com') || host.includes('126.net')) headers.Referer = 'https://music.163.com/';
    else if (host.includes('qq.com') || host.includes('qqmusic')) headers.Referer = 'https://y.qq.com/';
    else if (host.includes('kugou.com')) headers.Referer = 'https://www.kugou.com/';
    else if (host.includes('kuwo.cn') || host.includes('kwcdn')) headers.Referer = 'https://www.kuwo.cn/';
  } catch (_) {}

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 2800);
    if (typeof timer.unref === 'function') timer.unref();
    let resp;
    try {
      resp = await fetch(url, { method: 'GET', headers, redirect: 'follow', signal: controller.signal });
      if (resp.status === 403 || resp.status === 405 || resp.status === 416) {
        try { await resp.body?.cancel?.(); } catch (_) {}
        const headHeaders = { ...headers };
        delete headHeaders.Range;
        resp = await fetch(url, { method: 'HEAD', headers: headHeaders, redirect: 'follow', signal: controller.signal });
      }
    } finally {
      clearTimeout(timer);
    }
    if (!resp || resp.status >= 400) {
      try { await resp?.body?.cancel?.(); } catch (_) {}
      return { ok: false, reason: `http_${resp ? resp.status : 0}` };
    }
    const ct = String(resp.headers?.get?.('content-type') || '').toLowerCase();
    if (ct && (ct.includes('text/html') || ct.includes('application/json') || ct.includes('text/plain') || ct.includes('application/xml'))) {
      try { await resp.body?.cancel?.(); } catch (_) {}
      return { ok: false, reason: 'non_audio' };
    }
    let totalBytes = 0;
    const cr = String(resp.headers?.get?.('content-range') || '');
    const m = cr.match(/\/(\d+)\s*$/);
    if (m) totalBytes = Number(m[1]) || 0;
    else if (resp.status === 200) totalBytes = Number(resp.headers?.get?.('content-length') || 0) || 0;
    try { await resp.body?.cancel?.(); } catch (_) {}
    if (totalBytes > 0 && totalBytes < 24000) return { ok: false, reason: 'empty_audio' };
    if (durMs >= 45000 && totalBytes > 0) {
      const lowerUrl = url.toLowerCase();
      const isLossless = /\.flac(?:$|\?)|\.ape(?:$|\?)|\.wav(?:$|\?)/.test(lowerUrl) || ct.includes('flac') || ct.includes('wav');
      const durSec = durMs / 1000;
      const minExpected = isLossless
        ? Math.floor(durSec * 45000)
        : Math.floor(durSec * 9500);
      if (totalBytes < minExpected) return { ok: false, reason: 'preview_short' };
    }
    return { ok: true, totalBytes, contentType: ct };
  } catch (_) {
    // Network timeout on range probe shouldn't drop a valid official URL blindly.
    return { ok: true, totalBytes: 0 };
  }
}

function defaultAccountRecord(provider) {
  return {
    provider,
    name: PLATFORM_LABELS[provider] || provider,
    loggedIn: false,
    cookie: '',
    userId: '',
    nickname: '',
    avatar: '',
    vipLevel: 'none',
    isVip: false,
    isSvip: false,
    vipType: 0,
    membershipKnown: false,
    membershipVerified: false,
    vipLabel: '未登录',
    expiresAt: 0,
    playbackReady: false,
    syncedLists: 0,
    syncedTracks: 0,
    lastSyncAt: 0,
    lastCheckedAt: 0,
    lastError: '',
    syncOptions: defaultSyncOptions(),
    favoritePlaylistId: '',
  };
}

function publicAccountView(record) {
  const base = defaultAccountRecord(record.provider);
  const merged = Object.assign(base, record || {});
  merged.syncOptions = normalizeSyncOptions(merged.syncOptions);
  const out = { ...merged };
  delete out.cookie; // Never leak raw session cookie to renderer
  out.hasCookie = Boolean(merged.cookie);
  const expired = out.expiresAt > 0 && out.expiresAt <= Date.now();
  if (!out.loggedIn || !out.membershipVerified || expired || !out.isVip) {
    if (out.loggedIn && (out.isVip || out.isSvip)) out.vipLabel = expired ? '会员已过期' : '会员待核实';
    out.isVip = out.isSvip = false;
    out.vipLevel = 'none';
  }
  return out;
}

function accountEntitledVip(record, now = Date.now()) {
  if (!record || !record.loggedIn || !record.playbackReady) return false;
  if (!record.membershipVerified || !record.isVip) return false;
  const exp = Number(record.expiresAt) || 0;
  if (exp > 0 && exp <= now) return false;
  return true;
}

function accountEntitledSvip(record, now = Date.now()) {
  return accountEntitledVip(record, now) && record.isSvip === true;
}

function activeNeteaseVipPkg(pkg, now = Date.now()) {
  if (!pkg || typeof pkg !== 'object') return { active: false, expiresAt: 0 };
  const expire = Number(pkg.expireTime || pkg.expire_time || pkg.expire || pkg.endTime || 0) || 0;
  if (expire > 0 && expire <= now) return { active: false, expiresAt: expire };
  if (expire > now) return { active: true, expiresAt: expire };
  // 网易云普通账号也会返回静态 vipCode (如 100/220) + expireTime: 0，绝不可凭 vipCode 误判为会员
  const rights = pkg.rights === true || pkg.isRights === true;
  const level = Number(pkg.vipLevel || pkg.vip_level || pkg.level || 0) || 0;
  const active = Boolean(rights && level > 0);
  return { active, expiresAt: 0 };
}

function normalizeNeteaseMembership(profile = {}, account = {}, vipExtra = null, now = Date.now()) {
  const vipData = (vipExtra && (vipExtra.data || vipExtra)) || {};
  const hasVipData = Boolean(vipExtra && typeof vipExtra === 'object' && Object.keys(vipData).length > 0);
  const redplus = activeNeteaseVipPkg(vipData.redplus || vipData.redPlus, now);
  const associator = activeNeteaseVipPkg(vipData.associator, now);
  const musicPackage = activeNeteaseVipPkg(vipData.musicPackage || vipData.music_package, now);
  const vipType = Number(profile.vipType || account.vipType || vipData.redVipLevel || 0) || 0;
  const isSvip = redplus.active;
  const isVip = isSvip || associator.active || musicPackage.active || (!hasVipData && vipType >= 10);
  const expiresAt = Math.max(redplus.expiresAt, associator.expiresAt, musicPackage.expiresAt, 0);
  const vipLevel = isSvip ? 'svip' : (isVip ? 'vip' : 'none');
  const vipLabel = isSvip ? '黑胶 SVIP' : (isVip ? '黑胶 VIP' : '普通账号');
  return {
    vipType,
    vipLevel,
    isVip,
    isSvip,
    expiresAt,
    membershipKnown: true,
    membershipVerified: hasVipData,
    vipLabel,
  };
}

class PlatformAccountsService {
  constructor(options = {}) {
    this.userDataPath = options.userDataPath || process.cwd();
    this.library = options.library || null;
    this.onChange = typeof options.onChange === 'function' ? options.onChange : () => {};
    this.storePath = path.join(this.userDataPath, ACCOUNTS_FILE_NAME);
    this.state = {
      version: 2,
      settings: {
        accountVipPriority: true,
        mergeFavorites: false,
        mergeRecent: false,
        scrobbleEnabled: true,
        mergeDuplicateSongs: true,
        preferredPlayPlatform: '',
      },
      accounts: {
        tx: defaultAccountRecord('tx'),
        wy: defaultAccountRecord('wy'),
        kg: defaultAccountRecord('kg'),
        kw: defaultAccountRecord('kw'),
      },
      cachedFavorites: {
        tx: [],
        wy: [],
        kg: [],
        kw: [],
      },
      cachedRecent: {
        tx: [],
        wy: [],
        kg: [],
        kw: [],
      },
    };
    this.urlCache = new Map();
    this.activeLoginWindows = new Map();
    this._load();
  }

  _load() {
    try {
      if (!fs.existsSync(this.storePath)) return;
      const raw = JSON.parse(fs.readFileSync(this.storePath, 'utf8'));
      if (!raw || typeof raw !== 'object') return;
      if (raw.settings && typeof raw.settings === 'object') {
        this.state.settings.accountVipPriority = raw.settings.accountVipPriority !== false;
        this.state.settings.mergeFavorites = raw.settings.mergeFavorites === true;
        this.state.settings.mergeRecent = raw.settings.mergeRecent === true;
        this.state.settings.scrobbleEnabled = raw.settings.scrobbleEnabled !== false;
        this.state.settings.mergeDuplicateSongs = raw.settings.mergeDuplicateSongs !== false;
        const rawPref = String(raw.settings.preferredPlayPlatform || '').trim().toLowerCase();
        this.state.settings.preferredPlayPlatform = ['hw', 'tx', 'wy', 'kg', 'kw'].includes(rawPref) ? rawPref : '';
      }
      for (const p of PLATFORMS) {
        if (raw.accounts && raw.accounts[p]) {
          this.state.accounts[p] = Object.assign(defaultAccountRecord(p), raw.accounts[p], {
            provider: p,
            name: PLATFORM_LABELS[p],
            syncOptions: normalizeSyncOptions(raw.accounts[p].syncOptions),
          });
        }
        if (raw.cachedFavorites && Array.isArray(raw.cachedFavorites[p])) {
          this.state.cachedFavorites[p] = raw.cachedFavorites[p];
        }
        if (raw.cachedRecent && Array.isArray(raw.cachedRecent[p])) {
          this.state.cachedRecent[p] = raw.cachedRecent[p];
        }
      }
    } catch (_) {}
  }

  _save() {
    try {
      fs.mkdirSync(path.dirname(this.storePath), { recursive: true });
      const tmp = `${this.storePath}.${process.pid}.${Date.now()}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(this.state, null, 2), 'utf8');
      fs.renameSync(tmp, this.storePath);
    } catch (_) {}
  }

  _emit() {
    try {
      this.onChange(this.getStatus());
    } catch (_) {}
  }

  getStatus() {
    const accounts = {};
    for (const p of PLATFORMS) {
      accounts[p] = publicAccountView(this.state.accounts[p]);
    }
    return {
      settings: { ...this.state.settings },
      accounts,
      hasAnyLoggedIn: PLATFORMS.some((p) => this.state.accounts[p].loggedIn && this.state.accounts[p].playbackReady),
      vipPlatforms: this.getVipPlatforms(),
    };
  }

  getCachedFavorites() {
    const out = {};
    for (const p of PLATFORMS) {
      out[p] = Array.isArray(this.state.cachedFavorites[p]) ? this.state.cachedFavorites[p].slice() : [];
    }
    return out;
  }

  getCachedRecent() {
    const out = {};
    for (const p of PLATFORMS) {
      out[p] = Array.isArray(this.state.cachedRecent[p]) ? this.state.cachedRecent[p].slice() : [];
    }
    return out;
  }

  getAllCachedFavoriteTracks() {
    const merged = [];
    const seen = new Set();
    for (const p of PLATFORMS) {
      if (!this.state.accounts[p].loggedIn) continue;
      for (const track of this.state.cachedFavorites[p] || []) {
        const key = `${track.lxSource || track.source || p}:${track.id || ''}`;
        if (!track.id || seen.has(key)) continue;
        seen.add(key);
        merged.push(track);
      }
    }
    return merged;
  }

  hasAnyPlaybackAccount() {
    return PLATFORMS.some((p) => {
      const rec = this.state.accounts[p];
      return Boolean(rec && rec.loggedIn && rec.playbackReady);
    });
  }

  getVipPlatforms() {
    const now = Date.now();
    return PLATFORMS.filter((p) => accountEntitledVip(this.state.accounts[p], now));
  }

  async updateSettings(patch = {}) {
    const prevMergeFav = this.state.settings.mergeFavorites;
    const prevMergeRec = this.state.settings.mergeRecent;
    if (patch.accountVipPriority !== undefined) {
      this.state.settings.accountVipPriority = patch.accountVipPriority !== false;
    }
    if (patch.mergeFavorites !== undefined) {
      this.state.settings.mergeFavorites = patch.mergeFavorites === true;
    }
    if (patch.mergeRecent !== undefined) {
      this.state.settings.mergeRecent = patch.mergeRecent === true;
    }
    if (patch.scrobbleEnabled !== undefined) {
      this.state.settings.scrobbleEnabled = patch.scrobbleEnabled !== false;
    }
    if (patch.mergeDuplicateSongs !== undefined) {
      this.state.settings.mergeDuplicateSongs = patch.mergeDuplicateSongs !== false;
    }
    if (patch.preferredPlayPlatform !== undefined) {
      const rawPref = String(patch.preferredPlayPlatform || '').trim().toLowerCase();
      this.state.settings.preferredPlayPlatform = ['hw', 'tx', 'wy', 'kg', 'kw'].includes(rawPref) ? rawPref : '';
    }
    this._save();
    if (prevMergeFav !== this.state.settings.mergeFavorites) {
      await this.reconcileFavoritesLibrary();
    }
    if (prevMergeRec !== this.state.settings.mergeRecent) {
      await this.reconcileRecentLibrary();
    }
    this._emit();
    return this.getStatus();
  }

  async updateSyncOptions(platform, patch = {}) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const cur = normalizeSyncOptions(this.state.accounts[p].syncOptions);
    this.state.accounts[p].syncOptions = normalizeSyncOptions({ ...cur, ...(patch || {}) });
    this._save();
    this._emit();
    return this.getStatus();
  }

  async reconcileFavoritesLibrary() {
    if (!this.library) return;
    const merged = this.state.settings.mergeFavorites === true;
    for (const p of PLATFORMS) {
      const rec = this.state.accounts[p];
      const portableId = `${p}:fav`;
      const favTracks = this.state.cachedFavorites[p] || [];
      if (!rec.loggedIn || merged) {
        if (typeof this.library.deleteByPortableId === 'function') {
          await this.library.deleteByPortableId(portableId).catch(() => {});
        }
      } else if (favTracks.length > 0 && typeof this.library.upsertSyncedLists === 'function') {
        await this.library.upsertSyncedLists([{
          portableId,
          name: p === 'wy' ? '我喜欢的音乐' : '我喜欢',
          tracks: favTracks,
        }]).catch(() => {});
      }
    }
  }

  async reconcileRecentLibrary() {
    if (!this.library) return;
    const merged = this.state.settings.mergeRecent === true;
    for (const p of PLATFORMS) {
      const rec = this.state.accounts[p];
      const portableId = `${p}:recent`;
      const recTracks = this.state.cachedRecent[p] || [];
      if (!rec.loggedIn || merged) {
        if (typeof this.library.deleteByPortableId === 'function') {
          await this.library.deleteByPortableId(portableId).catch(() => {});
        }
      } else if (recTracks.length > 0 && typeof this.library.upsertSyncedLists === 'function') {
        await this.library.upsertSyncedLists([{
          portableId,
          name: '最近播放',
          tracks: recTracks,
        }]).catch(() => {});
      }
    }
  }

  // ---------- NetEase QR Login ----------
  async createNeteaseQr() {
    const api = getNcmApi();
    const keyRes = await api.login_qr_key({ timestamp: Date.now() });
    const unikey = keyRes && keyRes.body && keyRes.body.data && keyRes.body.data.unikey;
    if (!unikey) throw new Error('获取网易云登录二维码失败');
    const qrRes = await api.login_qr_create({ key: unikey, qrimg: true, timestamp: Date.now() });
    const data = qrRes && qrRes.body && qrRes.body.data;
    return {
      key: String(unikey),
      url: String((data && data.qrurl) || ''),
      img: String((data && data.qrimg) || ''),
    };
  }

  async checkNeteaseQr(key) {
    const unikey = String(key || '').trim();
    if (!unikey) throw new Error('缺少二维码标识');
    const api = getNcmApi();
    let res = await api.login_qr_check({ key: unikey, noCookie: true, timestamp: Date.now() });
    let body = (res && res.body) || {};
    let code = Number(body.code || res.code || 0);
    let cookie = normalizeCookieHeader(res.cookie || body.cookie || (body.data && body.data.cookie) || '');
    if (code === 803 && !cookie) {
      try {
        const retry = await api.login_qr_check({ key: unikey, timestamp: Date.now() });
        cookie = normalizeCookieHeader(retry.cookie || (retry.body && retry.body.cookie) || '');
      } catch (_) {}
    }
    if (code === 803) {
      if (!cookie || !parseCookieString(cookie).MUSIC_U) {
        return { code: 800, status: 'expired', message: '未获取到网易云登录凭证，请重新扫码' };
      }
      await this.loginWithCookie('wy', cookie);
      return { code: 803, status: 'confirmed', account: publicAccountView(this.state.accounts.wy) };
    }
    if (code === 802) return { code: 802, status: 'scanned', nickname: body.nickname || '', avatar: body.avatarUrl || '' };
    if (code === 801) return { code: 801, status: 'waiting' };
    return { code, status: 'expired', message: body.message || '二维码已过期，请刷新' };
  }

  async _clearElectronPartition(partition) {
    try {
      const { session } = require('electron');
      if (!session || typeof session.fromPartition !== 'function') return;
      const cookieSession = session.fromPartition(partition);
      await cookieSession.clearStorageData({
        storages: ['cookies', 'filesystem', 'indexdb', 'localstorage', 'shadercache', 'websql', 'serviceworkers', 'cachestorage'],
      }).catch(() => {});
      await cookieSession.clearCache().catch(() => {});
      await cookieSession.clearAuthCache().catch(() => {});
      try {
        const allCookies = await cookieSession.cookies.get({});
        for (const item of allCookies) {
          if (!item || !item.domain || !item.name) continue;
          const dom = String(item.domain).replace(/^\./, '').toLowerCase();
          const scheme = item.secure ? 'https' : 'http';
          await cookieSession.cookies.remove(`${scheme}://${dom}${item.path || '/'}`, item.name).catch(() => {});
        }
        await cookieSession.cookies.flushStore().catch(() => {});
      } catch (_) {}
    } catch (_) {}
  }

  // ---------- Electron BrowserWindow Official Login ----------
  async startBrowserLogin(platform, ownerWindow) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const { BrowserWindow, session, shell } = require('electron');

    const partition = `persist:lxmine-${p}-login`;
    await this._clearElectronPartition(partition);
    const cookieSession = session.fromPartition(partition);

    const cfg = p === 'wy'
      ? {
          title: '网易云音乐登录',
          url: 'https://music.163.com/#/login',
          domainMatch: (d) => /(?:^|\.)(?:163\.com|music\.163\.com)$/i.test(d),
          hasAuth: (raw) => Boolean(parseCookieString(raw).MUSIC_U),
          warmupUrl: '',
        }
      : p === 'tx'
        ? {
            title: 'QQ 音乐登录',
            url: 'https://y.qq.com/n/ryqq/profile',
            domainMatch: (d) => /(?:^|\.)(?:qq\.com|y\.qq\.com)$/i.test(d),
            hasAuth: (raw) => {
              const c = parseCookieString(raw);
              return Boolean(qqCookieUin(c) && qqCookiePlaybackKey(c));
            },
            warmupUrl: 'https://y.qq.com/n/ryqq/profile',
          }
        : p === 'kg'
          ? {
              title: '酷狗音乐登录',
              url: 'https://www.kugou.com/',
              domainMatch: (d) => /(?:^|\.)kugou\.com$/i.test(d),
              hasAuth: (raw) => kugouApi.kugouCookieHasPlayback(raw),
              hasPartial: (raw) => kugouApi.kugouCookieHasLogin(raw),
              warmupUrl: 'https://www.kugou.com/newuc/user/uc/type=edit',
            }
          : {
              title: '酷我音乐登录',
              url: 'https://www.kuwo.cn/',
              domainMatch: (d) => /(?:^|\.)kuwo\.cn$/i.test(d),
              hasAuth: (raw) => {
                const c = parseCookieString(raw);
                return Boolean(kuwoCookieUid(c) && kuwoCookieSid(c));
              },
              warmupUrl: '',
            };

    const existingWin = this.activeLoginWindows.get(p);
    if (existingWin && !existingWin.isDestroyed()) {
      try { existingWin.close(); } catch (_) {}
    }

    // 若用户点击「重新网页登录」且当前平台已登录，先清理该平台隔离分区的旧 Cookie，
    // 防止新窗口打开瞬间被旧 Cookie 轮询命中而自动秒关。
    const wasLoggedIn = Boolean(this.state.accounts[p] && this.state.accounts[p].loggedIn);
    if (wasLoggedIn) {
      try {
        const oldCookies = await cookieSession.cookies.get({});
        for (const item of oldCookies) {
          if (!item || !item.domain || !item.name) continue;
          const dom = String(item.domain).replace(/^\./, '').toLowerCase();
          if (!cfg.domainMatch(dom)) continue;
          const scheme = item.secure ? 'https' : 'http';
          const cookieUrl = `${scheme}://${dom}${item.path || '/'}`;
          await cookieSession.cookies.remove(cookieUrl, item.name).catch(() => {});
        }
      } catch (_) {}
    }

    const readCookies = async () => {
      const list = await cookieSession.cookies.get({});
      const map = new Map();
      // 优先保留精确匹配主域且非空的 Cookie（如 .kugou.com 的 KuGoo 复合凭证）
      for (const item of list) {
        if (!item || !item.name || !item.value) continue;
        const dom = String(item.domain || '').replace(/^\./, '').toLowerCase();
        if (!cfg.domainMatch(dom)) continue;
        const prev = map.get(item.name);
        if (!prev || String(item.value).length >= String(prev).length) {
          map.set(item.name, item.value);
        }
      }
      return Array.from(map.entries()).map(([k, v]) => `${k}=${v}`).join('; ');
    };

    const cookieResult = await new Promise((resolve) => {
      let settled = false;
      let pollTimer = null;
      let warmupTriggered = false;
      const win = new BrowserWindow({
        width: 920,
        height: 740,
        minWidth: 720,
        minHeight: 540,
        parent: ownerWindow && !ownerWindow.isDestroyed() ? ownerWindow : undefined,
        modal: false,
        show: false,
        autoHideMenuBar: true,
        title: cfg.title,
        backgroundColor: '#121316',
        webPreferences: {
          partition,
          contextIsolation: true,
          nodeIntegration: false,
          sandbox: true,
        },
      });
      this.activeLoginWindows.set(p, win);

      const finish = (res) => {
        if (settled) return;
        settled = true;
        if (pollTimer) clearInterval(pollTimer);
        if (this.activeLoginWindows.get(p) === win) this.activeLoginWindows.delete(p);
        if (win && !win.isDestroyed()) {
          try { win.close(); } catch (_) {}
        }
        resolve(res);
      };

      const check = async () => {
        try {
          const raw = await readCookies();
          if (cfg.hasAuth(raw)) {
            finish({ ok: true, cookie: raw });
            return;
          }
          if (cfg.hasPartial && cfg.hasPartial(raw) && cfg.warmupUrl && !warmupTriggered) {
            warmupTriggered = true;
            setTimeout(() => {
              if (!settled && !win.isDestroyed()) win.loadURL(cfg.warmupUrl).catch(() => {});
            }, 900);
          }
        } catch (_) {}
      };

      win.webContents.setWindowOpenHandler(({ url }) => {
        if (/^https?:\/\//i.test(url)) {
          // 酷狗 / QQ / 微信等第三方 OAuth 登录弹窗依赖 window.opener.postMessage 回传令牌，
          // 必须允许在同一隔离分区内以子窗打开而非劫持主窗跳转。
          let host = '';
          try { host = new URL(url).hostname.toLowerCase(); } catch (_) {}
          const isOAuthPopup = /(?:^|\.)(?:qq\.com|weixin\.qq\.com|wx\.qq\.com|kugou\.com|163\.com|kuwo\.cn|weibo\.com)$/i.test(host);
          if (isOAuthPopup) {
            return {
              action: 'allow',
              overrideBrowserWindowOptions: {
                width: 640,
                height: 600,
                parent: win,
                autoHideMenuBar: true,
                backgroundColor: '#121316',
                webPreferences: {
                  partition,
                  contextIsolation: true,
                  nodeIntegration: false,
                  sandbox: true,
                },
              },
            };
          }
          win.loadURL(url).catch(() => {});
        } else {
          shell.openExternal(url).catch(() => {});
        }
        return { action: 'deny' };
      });
      win.webContents.on('did-finish-load', () => { void check(); });
      win.on('ready-to-show', () => { if (!settled && !win.isDestroyed()) win.show(); });
      win.on('closed', async () => {
        if (settled) return;
        if (pollTimer) clearInterval(pollTimer);
        if (this.activeLoginWindows.get(p) === win) this.activeLoginWindows.delete(p);
        const raw = await readCookies().catch(() => '');
        if (cfg.hasAuth(raw)) resolve({ ok: true, cookie: raw });
        else resolve({ ok: false, cancelled: true, message: `${cfg.title}窗口已关闭` });
      });

      pollTimer = setInterval(() => { void check(); }, 1100);
      win.loadURL(cfg.url).catch((err) => finish({ ok: false, error: err && err.message || '打开登录窗口失败' }));
    });

    if (!cookieResult || !cookieResult.ok || !cookieResult.cookie) {
      return { ok: false, cancelled: Boolean(cookieResult && cookieResult.cancelled), message: (cookieResult && cookieResult.message) || '未完成登录' };
    }
    const account = await this.loginWithCookie(p, cookieResult.cookie);
    return { ok: true, account, status: this.getStatus() };
  }

  // ---------- Manual / Captured Cookie Login ----------
  async loginWithCookie(platform, rawCookie) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    let normalized = '';
    if (p === 'wy') {
      normalized = normalizeCookieHeader(rawCookie);
      if (!parseCookieString(normalized).MUSIC_U) {
        throw new Error('网易云 Cookie 缺少 MUSIC_U，请确认登录后再粘贴');
      }
    } else if (p === 'tx') {
      normalized = normalizeCookieHeader(rawCookie);
      const obj = parseCookieString(normalized);
      if (!qqCookieUin(obj) || !qqCookieMusicKey(obj)) {
        throw new Error('QQ 音乐 Cookie 缺少 uin 或 qm_keyst / qqmusic_key');
      }
    } else if (p === 'kg') {
      normalized = kugouApi.normalizeKugouCookieInput(rawCookie);
      const auth = kugouApi.extractKugouAuth(normalized);
      if (!auth.loggedIn) {
        throw new Error('酷狗 Cookie 缺少 userid 或登录 token');
      }
    } else if (p === 'kw') {
      normalized = normalizeCookieHeader(rawCookie);
      const obj = parseCookieString(normalized);
      if (!kuwoCookieUid(obj) || !kuwoCookieSid(obj)) {
        throw new Error('酷我 Cookie 缺少 userid 或 websid，请确认登录后重试');
      }
    }
    this.state.accounts[p].cookie = normalized;
    this.state.accounts[p].lastError = '';
    this.urlCache.clear();
    if (p === 'kg') kugouApi.clearKugouSessionCaches();
    await this.refreshAccount(p);
    // 登录后自动同步歌单、收藏与会员状态（不阻塞登录完成）
    const rec = this.state.accounts[p];
    const syncOpts = normalizeSyncOptions(rec.syncOptions);
    if (rec.loggedIn && syncOpts.autoSyncOnLogin !== false && this.library) {
      try {
        await this.syncAccount(p, { skipRefresh: true });
      } catch (_) {}
    }
    this._save();
    this._emit();
    return publicAccountView(this.state.accounts[p]);
  }

  async logout(platform) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const prevCookie = this.state.accounts[p].cookie;
    const prevSyncOpts = normalizeSyncOptions(this.state.accounts[p].syncOptions);
    if (p === 'wy' && prevCookie) {
      try { await getNcmApi().logout({ cookie: prevCookie }); } catch (_) {}
    }
    if (p === 'kg') kugouApi.clearKugouSessionCaches();
    await this._clearElectronPartition(`persist:lxmine-${p}-login`);
    this.state.accounts[p] = Object.assign(defaultAccountRecord(p), { syncOptions: prevSyncOpts });
    this.state.cachedFavorites[p] = [];
    this.state.cachedRecent[p] = [];
    this.urlCache.clear();
    if (this.library && typeof this.library.deleteByPortablePrefix === 'function') {
      await this.library.deleteByPortablePrefix(`${p}:`).catch(() => {});
    }
    this._save();
    this._emit();
    return this.getStatus();
  }

  // ---------- Refresh Profile & Strict Account-Scoped VIP Verification ----------
  async refreshAllAccounts() {
    await Promise.allSettled(PLATFORMS.map((p) => (
      this.state.accounts[p].cookie ? this.refreshAccount(p) : Promise.resolve(null)
    )));
    return this.getStatus();
  }

  async refreshAccount(platform) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const rec = this.state.accounts[p];
    if (!rec.cookie) {
      this.state.accounts[p] = defaultAccountRecord(p);
      this._save();
      this._emit();
      return publicAccountView(this.state.accounts[p]);
    }
    try {
      if (p === 'wy') await this._refreshNetease(rec);
      else if (p === 'tx') await this._refreshQQ(rec);
      else if (p === 'kg') await this._refreshKugou(rec);
      else if (p === 'kw') await this._refreshKuwo(rec);
      rec.lastCheckedAt = Date.now();
      rec.lastError = '';
    } catch (err) {
      rec.lastError = cleanText(err && err.message, '刷新账号状态失败', 160);
    }
    this.urlCache.clear();
    this._save();
    this._emit();
    return publicAccountView(rec);
  }

  async _refreshNetease(rec) {
    const api = getNcmApi();
    let profile = null;
    let account = null;
    try {
      const st = await api.login_status({ cookie: rec.cookie, timestamp: Date.now() });
      const data = (st && st.body && (st.body.data || st.body)) || {};
      profile = data.profile || null;
      account = data.account || null;
    } catch (_) {}
    if (!profile && !account) {
      const acc = await api.user_account({ cookie: rec.cookie, timestamp: Date.now() });
      const body = (acc && acc.body) || {};
      profile = body.profile || null;
      account = body.account || null;
    }
    const userId = String((profile && profile.userId) || (account && account.id) || '').trim();
    if (!userId) {
      rec.loggedIn = false;
      rec.playbackReady = false;
      rec.isVip = false;
      rec.isSvip = false;
      rec.vipLevel = 'none';
      rec.membershipVerified = false;
      rec.vipLabel = '登录已过期';
      return;
    }
    let vipExtra = null;
    try {
      const v2 = await api.vip_info_v2({ uid: userId, cookie: rec.cookie, timestamp: Date.now() });
      vipExtra = v2 && v2.body ? v2.body : v2;
    } catch (_) {
      try {
        const v1 = await api.vip_info({ uid: userId, cookie: rec.cookie, timestamp: Date.now() });
        vipExtra = v1 && v1.body ? v1.body : v1;
      } catch (_) {}
    }
    const vip = normalizeNeteaseMembership(profile || {}, account || {}, vipExtra);
    rec.loggedIn = true;
    rec.playbackReady = Boolean(parseCookieString(rec.cookie).MUSIC_U);
    rec.userId = userId;
    rec.nickname = cleanText(profile && profile.nickname, '网易云用户', 80);
    rec.avatar = cleanText(profile && profile.avatarUrl, '', 512);
    rec.vipType = vip.vipType;
    rec.vipLevel = vip.vipLevel;
    rec.isVip = vip.isVip;
    rec.isSvip = vip.isSvip;
    rec.expiresAt = vip.expiresAt;
    rec.membershipKnown = vip.membershipKnown;
    rec.membershipVerified = vip.membershipVerified;
    rec.vipLabel = vip.vipLabel;
  }

  async _qqMusicuRequest(payload, cookie, timeoutMs = 5000) {
    const res = await requestText('https://u.y.qq.com/cgi-bin/musicu.fcg', {
      method: 'POST',
      timeoutMs,
      headers: {
        ...QQ_HEADERS,
        'Content-Type': 'application/json; charset=utf-8',
        Cookie: cookie,
      },
    }, JSON.stringify(payload));
    return parseJsonSafe(res.text);
  }

  async _refreshQQ(rec) {
    const cookieObj = parseCookieString(rec.cookie);
    const uin = qqCookieUin(cookieObj);
    const playbackKey = qqCookiePlaybackKey(cookieObj);
    const musicKey = qqCookieMusicKey(cookieObj);
    const gtk = qqGtk(cookieObj);
    const isWechat = String(cookieObj.login_type || '') === '2' || Boolean(cookieObj.wxuin || cookieObj.wxopenid);
    if (!uin || !musicKey) {
      rec.loggedIn = false;
      rec.playbackReady = false;
      rec.isVip = false;
      rec.isSvip = false;
      rec.vipLevel = 'none';
      rec.membershipVerified = false;
      rec.vipLabel = '未登录';
      return;
    }
    const comm = {
      uin: String(uin),
      format: 'json',
      ct: 24,
      cv: 0,
      g_tk: Number(gtk) || 5381,
      tmeLoginType: isWechat ? 1 : 2,
    };
    if (playbackKey) comm.authst = playbackKey;
    if (cookieObj.euin) comm.euin = String(cookieObj.euin);
    const probes = [
      {
        source: 'qq-vip-query-v2-list',
        responseKey: 'req_1',
        uin: String(uin),
        body: {
          comm,
          req_1: { module: 'userInfo.VipQueryServer', method: 'SRFVipQuery_V2', param: { uin_list: [String(uin)] } },
        },
      },
      {
        source: 'qq-vip-query-v1-list',
        responseKey: 'req_1',
        uin: String(uin),
        body: {
          comm,
          req_1: { module: 'userInfo.VipQueryServer', method: 'SRFVipQuery', param: { uin_list: [String(uin)] } },
        },
      },
      {
        source: 'qq-vip-query-v2-single',
        responseKey: 'vip',
        uin: String(uin),
        body: {
          comm,
          vip: { module: 'userInfo.VipQueryServer', method: 'SRFVipQuery_V2', param: { uin: String(uin), uin_list: [String(uin)] } },
        },
      },
      {
        source: 'qq-base-userinfo',
        responseKey: 'req_0',
        uin: String(uin),
        body: {
          comm,
          req_0: { module: 'userInfo.BaseUserInfoServer', method: 'get_userbaseinfo_v2', param: { vec_uin: [String(uin)] } },
        },
      },
    ];
    const [profileRes, vipProbe, webVipRes] = await Promise.all([
      (async () => {
        try {
          const u = new URL('https://c.y.qq.com/rsc/fcgi-bin/fcg_get_profile_homepage.fcg');
          u.searchParams.set('cid', '205360838');
          u.searchParams.set('userid', uin);
          u.searchParams.set('reqfrom', '1');
          u.searchParams.set('g_tk', gtk);
          u.searchParams.set('loginUin', uin);
          u.searchParams.set('hostUin', '0');
          u.searchParams.set('format', 'json');
          u.searchParams.set('platform', 'yqq.json');
          const r = await requestText(u.toString(), { headers: { ...QQ_HEADERS, Cookie: rec.cookie }, timeoutMs: 5500 });
          return parseJsonSafe(r.text);
        } catch (_) {
          return null;
        }
      })(),
      resolveQQVipFromProbes(probes, (probe) => this._qqMusicuRequest(probe.body, rec.cookie, 4800)).catch(() => null),
      (async () => {
        try {
          const u = new URL('https://c.y.qq.com/v8/fcg-bin/fcg_get_user_vipinfo.fcg');
          u.searchParams.set('g_tk', gtk);
          u.searchParams.set('loginUin', uin);
          u.searchParams.set('hostUin', '0');
          u.searchParams.set('format', 'json');
          u.searchParams.set('platform', 'yqq.json');
          const r = await requestText(u.toString(), { headers: { ...QQ_HEADERS, Cookie: rec.cookie }, timeoutMs: 4800 });
          return parseJsonSafe(r.text);
        } catch (_) {
          return null;
        }
      })(),
    ]);

    const data = (profileRes && (profileRes.data || profileRes.creator)) || {};
    const creator = data.creator || data.user || data || {};
    const nick = cleanText(creator.nick || creator.nickname || `QQ ${uin}`, `QQ ${uin}`, 80);
    const avatar = cleanText(creator.headpic || creator.avatar || '', '', 512);
    const profileVip = normalizeQQVipPayload({ data, creator, vipInfo: data.vipInfo || creator.vipInfo || {} }, { expectedUin: uin });
    const webVip = webVipRes ? normalizeQQVipPayload(webVipRes, { expectedUin: uin }) : null;
    const candidates = [vipProbe, webVip, profileVip].filter((v) => v && v.resolved);
    const positiveCand = candidates.find((v) => v.isSvip) || candidates.find((v) => v.isVip);
    const bestVip = positiveCand || (vipProbe && vipProbe.resolved ? vipProbe : (webVip && webVip.resolved ? webVip : profileVip));
    const rights = qqVipEntitlementRights({
      isVip: Boolean(bestVip && bestVip.isVip),
      isSvip: Boolean(bestVip && bestVip.isSvip),
      vipLevel: (bestVip && bestVip.vipLevel) || 'none',
      membershipKnown: Boolean(bestVip && bestVip.membershipKnown),
      membershipVerified: Boolean(bestVip && bestVip.resolved),
      playbackKeyReady: Boolean(playbackKey),
      expiresAt: Number(bestVip && bestVip.expiresAt) || 0,
    });

    rec.loggedIn = true;
    rec.playbackReady = Boolean(playbackKey);
    rec.userId = String(uin);
    rec.nickname = nick;
    rec.avatar = avatar;
    rec.vipType = Number(bestVip && bestVip.vipType) || 0;
    rec.vipLevel = rights.canPlaySvipTracks ? 'svip' : (rights.canPlayVipTracks ? 'vip' : 'none');
    rec.isVip = rights.canPlayVipTracks;
    rec.isSvip = rights.canPlaySvipTracks;
    rec.expiresAt = Number(bestVip && bestVip.expiresAt) || 0;
    rec.membershipKnown = Boolean(bestVip && bestVip.membershipKnown);
    rec.membershipVerified = Boolean(bestVip && bestVip.resolved);
    rec.vipLabel = rec.isSvip
      ? '超级会员 SVIP'
      : (rec.isVip ? '绿钻会员' : (rec.membershipKnown ? '普通账号' : '待同步'));
  }

  async _refreshKuwo(rec) {
    const obj = parseCookieString(rec.cookie);
    const uid = kuwoCookieUid(obj);
    const sid = kuwoCookieSid(obj);
    if (!uid || !sid) {
      rec.loggedIn = false;
      rec.playbackReady = false;
      rec.isVip = false;
      rec.isSvip = false;
      rec.vipLevel = 'none';
      rec.membershipVerified = false;
      rec.vipLabel = '未登录';
      return;
    }
    const kwHeaders = {
      ...KUWO_HEADERS,
      Cookie: rec.cookie,
      ...(obj.kw_token ? { csrf: obj.kw_token } : {}),
    };
    const [vipRes, userRes] = await Promise.all([
      (async () => {
        try {
          const r = await requestText(`https://vip1.kuwo.cn/vip/v2/user/vip?op=ui&uid=${encodeURIComponent(uid)}&sid=${encodeURIComponent(sid)}`, {
            headers: kwHeaders,
            timeoutMs: 5500,
          });
          return parseJsonSafe(r.text);
        } catch (_) {
          return null;
        }
      })(),
      (async () => {
        try {
          const r = await requestText(`https://www.kuwo.cn/api/www/user/info?uid=${encodeURIComponent(uid)}`, {
            headers: kwHeaders,
            timeoutMs: 5500,
          });
          return parseJsonSafe(r.text);
        } catch (_) {
          return null;
        }
      })(),
    ]);
    const vipData = (vipRes && (vipRes.data || vipRes)) || {};
    const userData = (userRes && (userRes.data || userRes)) || {};
    const now = Date.now();
    const parseKwExp = (v) => {
      const n = Number(v || 0);
      if (!Number.isFinite(n) || n <= 0) return 0;
      return n < 1e12 ? n * 1000 : n;
    };
    const luxExp = parseKwExp(vipData.vipLuxuryExpire || vipData.vipSvipExpire);
    const vipExp = parseKwExp(vipData.vipmExpire || vipData.vipExpire || vipData.vipOverSeasExpire);
    const luxFlag = Number(vipData.isLuxuryVip || vipData.vipLuxury || 0) > 0;
    const vipFlag = Number(vipData.isVip || vipData.vip || 0) > 0;
    const isSvip = luxExp > now || (luxExp <= 0 && luxFlag);
    const isVip = isSvip || vipExp > now || (vipExp <= 0 && vipFlag);
    const expiresAt = Math.max(luxExp, vipExp, 0);
    const cookieNick = obj.uname3 ? (() => { try { return decodeURIComponent(obj.uname3); } catch (_) { return obj.uname3; } })() : '';

    rec.loggedIn = true;
    rec.playbackReady = true;
    rec.userId = uid;
    rec.nickname = cleanText(userData.nickname || userData.uname || cookieNick || `酷我用户 ${uid}`, `酷我用户 ${uid}`, 80);
    rec.avatar = cleanText(userData.headImg || userData.pic || '', '', 512);
    rec.vipType = isSvip ? 2 : (isVip ? 1 : 0);
    rec.vipLevel = isSvip ? 'svip' : (isVip ? 'vip' : 'none');
    rec.isVip = isVip;
    rec.isSvip = isSvip;
    rec.expiresAt = expiresAt;
    rec.membershipKnown = Boolean(vipRes || userRes);
    rec.membershipVerified = Boolean(vipRes);
    rec.vipLabel = isSvip ? '酷我豪华 VIP' : (isVip ? '酷我 VIP' : (rec.membershipKnown ? '普通账号' : '已登录'));
  }

  async _refreshKugou(rec) {
    const info = await kugouApi.getKugouLoginInfo(rec.cookie);
    if (!info || !info.loggedIn) {
      rec.loggedIn = false;
      rec.playbackReady = false;
      rec.isVip = false;
      rec.isSvip = false;
      rec.vipLevel = 'none';
      rec.membershipVerified = false;
      rec.vipLabel = '登录已过期';
      return;
    }
    const rights = kugouApi._test.kugouMembershipRights(info);
    rec.loggedIn = true;
    rec.playbackReady = Boolean(info.playbackReady || info.playbackKeyReady);
    rec.userId = cleanText(info.userId || info.userid, '', 64);
    rec.nickname = cleanText(info.nickname, '酷狗用户', 80);
    rec.avatar = cleanText(info.avatar, '', 512);
    rec.vipType = Number(info.vipType) || 0;
    rec.vipLevel = rights.canPlaySvipTracks ? 'svip' : (rights.canPlayVipTracks ? 'vip' : 'none');
    rec.isVip = rights.canPlayVipTracks;
    rec.isSvip = rights.canPlaySvipTracks;
    rec.expiresAt = rights.expiresAt || 0;
    rec.membershipKnown = Boolean(info.membershipKnown);
    rec.membershipVerified = Boolean(info.membershipVerified);
    rec.vipLabel = rec.isSvip
      ? '酷狗 SVIP'
      : (rec.isVip ? '酷狗 VIP' : (rec.membershipKnown ? '普通账号' : '待同步'));
  }

  // ---------- Playlist, Favorites & Recent Sync ----------
  async syncAccount(platform, opts = {}) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const rec = this.state.accounts[p];
    if (!rec.cookie) throw new Error(`请先登录${PLATFORM_LABELS[p]}`);
    if (!opts.skipRefresh) await this.refreshAccount(p);
    if (!rec.loggedIn) throw new Error(`${PLATFORM_LABELS[p]}登录态已失效，请重新登录`);

    const syncOpts = normalizeSyncOptions(rec.syncOptions);
    const wantFav = opts.syncFavorites !== undefined ? Boolean(opts.syncFavorites) : syncOpts.syncFavorites;
    const wantLists = opts.syncPlaylists !== undefined ? Boolean(opts.syncPlaylists) : syncOpts.syncPlaylists;
    const wantRecent = opts.syncRecent !== undefined ? Boolean(opts.syncRecent) : syncOpts.syncRecent;

    let syncedLists = 0;
    let syncedTracks = 0;
    const listsToUpsert = [];
    let favTracks = wantFav ? [] : (this.state.cachedFavorites[p] || []);
    let recentTracks = wantRecent ? [] : (this.state.cachedRecent[p] || []);

    if (p === 'wy') {
      const api = getNcmApi();
      if (wantFav || wantLists) {
        const plRes = await api.user_playlist({ uid: rec.userId, limit: 60, offset: 0, cookie: rec.cookie });
        const rawLists = (plRes && plRes.body && Array.isArray(plRes.body.playlist)) ? plRes.body.playlist : [];
        for (const pl of rawLists.slice(0, 35)) {
          const pid = String(pl && pl.id || '').trim();
          if (!pid) continue;
          const isFavList = pl.specialType === 5;
          if (isFavList) rec.favoritePlaylistId = pid;
          if (isFavList && !wantFav) continue;
          if (!isFavList && !wantLists) continue;
          try {
            const tRes = await api.playlist_track_all({ id: pid, limit: 1000, offset: 0, cookie: rec.cookie });
            const songs = (tRes && tRes.body && Array.isArray(tRes.body.songs)) ? tRes.body.songs : [];
            const mapped = songs.map((s) => toMineTrack({
              id: String(s.id || ''),
              name: s.name || '',
              singer: Array.isArray(s.ar) ? s.ar.map((a) => a.name).filter(Boolean).join(' / ') : '',
              albumName: (s.al && s.al.name) || '',
              albumId: String((s.al && s.al.id) || ''),
              coverUrl: (s.al && s.al.picUrl) || '',
              durationMs: Number(s.dt || 0) || 0,
              source: 'wy',
            }, 'wy')).filter((t) => t && t.id && t.name);
            if (isFavList) {
              favTracks = mapped;
            } else {
              const owned = String((pl.creator && pl.creator.userId) || '') === String(rec.userId);
              if (mapped.length > 0 || owned) {
                listsToUpsert.push({
                  portableId: `wy:${owned ? 'owned' : 'saved'}:${pid}`,
                  name: `${pl.name || '网易云歌单'}`,
                  customCover: pl.coverImgUrl || '',
                  tracks: mapped,
                });
              }
            }
          } catch (_) {}
        }
      }
      if (wantRecent) {
        try {
          if (typeof api.record_recent_song === 'function') {
            const rRes = await api.record_recent_song({ limit: 100, cookie: rec.cookie });
            const list = (rRes && rRes.body && rRes.body.data && Array.isArray(rRes.body.data.list)) ? rRes.body.data.list : [];
            recentTracks = list.map((item) => {
              const s = (item && item.data) || item || {};
              return toMineTrack({
                id: String(s.id || ''),
                name: s.name || '',
                singer: Array.isArray(s.ar) ? s.ar.map((a) => a.name).filter(Boolean).join(' / ') : '',
                albumName: (s.al && s.al.name) || '',
                albumId: String((s.al && s.al.id) || ''),
                coverUrl: (s.al && s.al.picUrl) || '',
                durationMs: Number(s.dt || 0) || 0,
                source: 'wy',
              }, 'wy');
            }).filter((t) => t && t.id && t.name);
          }
          if (!recentTracks.length && typeof api.user_record === 'function') {
            const uRes = await api.user_record({ uid: rec.userId, type: 0, cookie: rec.cookie });
            const arr = (uRes && uRes.body && (uRes.body.allData || uRes.body.weekData)) || [];
            recentTracks = arr.slice(0, 100).map((item) => {
              const s = (item && item.song) || item || {};
              return toMineTrack({
                id: String(s.id || ''),
                name: s.name || '',
                singer: Array.isArray(s.ar) ? s.ar.map((a) => a.name).filter(Boolean).join(' / ') : '',
                albumName: (s.al && s.al.name) || '',
                albumId: String((s.al && s.al.id) || ''),
                coverUrl: (s.al && s.al.picUrl) || '',
                durationMs: Number(s.dt || 0) || 0,
                source: 'wy',
              }, 'wy');
            }).filter((t) => t && t.id && t.name);
          }
        } catch (_) {}
      }
    } else if (p === 'tx') {
      const uin = rec.userId;
      const cookieObj = parseCookieString(rec.cookie);
      const gtk = qqGtk(cookieObj);
      if (wantFav) {
        try {
          const likedBody = await this._qqMusicuRequest({
            comm: { uin, ct: 24, cv: 0, g_tk: Number(gtk) || 5381 },
            req_0: {
              module: 'music.srfDissInfo.DissInfo',
              method: 'CgiGetDiss',
              param: { disstid: 0, dirid: 201, tag: 1, song_begin: 0, song_num: 1000, userinfo: 1, orderlist: 1 },
            },
          }, rec.cookie, 8000);
          const songlist = likedBody && likedBody.req_0 && likedBody.req_0.data && Array.isArray(likedBody.req_0.data.songlist)
            ? likedBody.req_0.data.songlist : [];
          favTracks = songlist.map((s) => this._mapQQSong(s)).filter(Boolean);
        } catch (_) {}
      }

      if (wantLists) {
        const seenTids = new Set();
        const fetchQqDissTracks = async (tid) => {
          const du = new URL('https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg');
          du.searchParams.set('type', '1');
          du.searchParams.set('utf8', '1');
          du.searchParams.set('disstid', tid);
          du.searchParams.set('loginUin', uin);
          du.searchParams.set('format', 'json');
          du.searchParams.set('platform', 'yqq.json');
          const dr = await requestText(du.toString(), { headers: { ...QQ_HEADERS, Referer: 'https://y.qq.com/n/yqq/playlist', Cookie: rec.cookie }, timeoutMs: 7000 });
          const dbody = parseJsonSafe(dr.text);
          const cd = dbody && dbody.cdlist && dbody.cdlist[0];
          const tracks = (cd && Array.isArray(cd.songlist) ? cd.songlist : []).map((s) => this._mapQQSong(s)).filter(Boolean);
          return { cd, tracks };
        };
        try {
          let disslist = [];
          try {
            const u = new URL('https://c.y.qq.com/rsc/fcgi-bin/fcg_user_created_diss');
            u.searchParams.set('hostUin', '0');
            u.searchParams.set('hostuin', uin);
            u.searchParams.set('sin', '0');
            u.searchParams.set('size', '40');
            u.searchParams.set('g_tk', gtk);
            u.searchParams.set('loginUin', uin);
            u.searchParams.set('format', 'json');
            u.searchParams.set('platform', 'yqq.json');
            const r = await requestText(u.toString(), { headers: { ...QQ_HEADERS, Referer: 'https://y.qq.com/portal/profile.html', Cookie: rec.cookie }, timeoutMs: 7000 });
            const body = parseJsonSafe(r.text);
            if (body && body.data && Array.isArray(body.data.disslist)) disslist = body.data.disslist;
          } catch (_) {}
          if (!disslist.length) {
            try {
              const m = await this._qqMusicuRequest({
                comm: { uin: String(uin), ct: 24, cv: 0, g_tk: Number(gtk) || 5381 },
                pl: { module: 'music.musicasset.PlaylistBaseRead', method: 'GetPlaylistByUin', param: { uin: String(uin) } },
              }, rec.cookie, 8000);
              const vpl = m && m.pl && m.pl.data && Array.isArray(m.pl.data.v_playlist) ? m.pl.data.v_playlist : [];
              disslist = vpl.map((x) => ({ dirid: x.dirId, tid: x.tid, diss_name: x.dirName, diss_cover: x.bigpicUrl || x.picUrl }));
            } catch (_) {}
          }
          for (const pl of disslist.slice(0, 30)) {
            const dirid = Number(pl.dirid || 0);
            const tid = String(pl.tid || pl.dissid || '').trim();
            if (dirid === 201 || !tid || tid === '0' || seenTids.has(tid)) continue;
            seenTids.add(tid);
            try {
              const { cd, tracks } = await fetchQqDissTracks(tid);
              listsToUpsert.push({
                portableId: `tx:owned:${tid}:${dirid || 0}`,
                name: cleanText(pl.diss_name || (cd && cd.dissname), 'QQ 音乐歌单', 80),
                customCover: cleanText(pl.diss_cover || (cd && cd.logo), '', 512),
                tracks,
              });
            } catch (_) {}
          }
          // 同时拉取 QQ 收藏的他人歌单（兼容 5 字节前缀 + zlib 压缩响应）
          try {
            const zlib = require('node:zlib');
            const favRes = await fetch(
              `https://c.y.qq.com/fav/fcgi-bin/fcg_get_profile_order_asset.fcg?format=json&inCharset=utf8&outCharset=utf-8&cid=205360956&userid=${encodeURIComponent(uin)}&reqtype=3&sin=0&ein=30&g_tk=${encodeURIComponent(gtk)}&loginUin=${encodeURIComponent(uin)}`,
              { headers: { ...QQ_HEADERS, Referer: 'https://y.qq.com/portal/profile.html', Cookie: rec.cookie }, signal: AbortSignal.timeout(7000) }
            );
            const rawBuf = Buffer.from(await favRes.arrayBuffer());
            let favText = '';
            if (rawBuf.length > 6 && rawBuf[5] === 0x78) {
              try { favText = zlib.inflateSync(rawBuf.slice(5)).toString('utf8'); } catch (_) {}
            }
            if (!favText) favText = rawBuf.toString('utf8');
            const favDoc = parseJsonSafe(favText);
            const favList = (favDoc && favDoc.data && Array.isArray(favDoc.data.cdlist)) ? favDoc.data.cdlist : [];
            for (const pl of favList.slice(0, 20)) {
              const tid = String(pl.dissid || pl.tid || '').trim();
              if (!tid || tid === '0' || seenTids.has(tid)) continue;
              seenTids.add(tid);
              try {
                const { cd, tracks } = await fetchQqDissTracks(tid);
                if (tracks.length > 0) {
                  listsToUpsert.push({
                    portableId: `tx:saved:${tid}`,
                    name: cleanText(pl.dissname || (cd && cd.dissname), 'QQ 音乐收藏歌单', 80),
                    customCover: cleanText(pl.logo || (cd && cd.logo), '', 512),
                    tracks,
                  });
                }
              } catch (_) {}
            }
          } catch (_) {}
        } catch (_) {}
      }
    } else if (p === 'kg') {
      if (wantFav || wantLists) {
        const plRes = await kugouApi.handleKugouUserPlaylists(rec.cookie);
        const rawLists = (plRes && Array.isArray(plRes.playlists)) ? plRes.playlists : [];
        for (const pl of rawLists.slice(0, 25)) {
          const pid = String(pl && (pl.id || pl.global_collection_id || pl.listId || pl.listid) || '').trim();
          const numListId = String(pl && (pl.listId || pl.listid) || '').trim();
          if (!pid) continue;
          const isFavList = Number(numListId) === 2 || pl.specialType === 5 || /我喜欢/.test(String(pl.name || ''));
          if (isFavList) rec.favoritePlaylistId = numListId || pid;
          if (isFavList && !wantFav) continue;
          if (!isFavList && !wantLists) continue;
          try {
            const tRes = await kugouApi.handleKugouPlaylistTracks(pid, rec.cookie, { limit: 1000, offset: 0 });
            const rawTracks = (tRes && Array.isArray(tRes.tracks)) ? tRes.tracks : [];
            const mapped = rawTracks.map((s) => {
              const baseH = String(s.hash || s.id || '');
              const mergedHashes = {
                ...(s.hashes && typeof s.hashes === 'object' ? s.hashes : {}),
                ...(baseH ? { '128k': baseH } : {}),
                ...(s.hqHash ? { '320k': String(s.hqHash) } : {}),
                ...(s.sqHash ? { flac: String(s.sqHash) } : {}),
                ...(s.resHash ? { flac24bit: String(s.resHash) } : {}),
              };
              return toMineTrack({
                id: baseH,
                hash: baseH,
                hashes: Object.keys(mergedHashes).length ? mergedHashes : undefined,
                hqHash: String(s.hqHash || mergedHashes['320k'] || ''),
                sqHash: String(s.sqHash || mergedHashes.flac || ''),
                resHash: String(s.resHash || mergedHashes.flac24bit || ''),
                name: s.name || '',
                singer: s.artist || '',
                albumName: s.album || '',
                albumId: String(s.albumId || ''),
                mixSongId: String(s.mixSongId || s.albumAudioId || ''),
                coverUrl: s.cover || '',
                durationMs: Number(s.duration || 0) || 0,
                source: 'kg',
              }, 'kg');
            }).filter((t) => t && t.id && t.name);
            if (isFavList) {
              favTracks = mapped;
            } else {
              const listKey = numListId || pid;
              listsToUpsert.push({
                portableId: `kg:owned:${listKey}`,
                name: cleanText(pl.name, '酷狗歌单', 80),
                customCover: cleanText(pl.cover, '', 512),
                tracks: mapped,
              });
            }
          } catch (_) {}
        }
      }
    } else if (p === 'kw') {
      const obj = parseCookieString(rec.cookie);
      const uid = kuwoCookieUid(obj) || rec.userId;
      const sid = kuwoCookieSid(obj);
      if ((wantFav || wantLists) && uid && sid) {
        try {
          const listRes = await requestText(
            `https://nplserver.kuwo.cn/pl.svc?op=getlist&uid=${encodeURIComponent(uid)}&sid=${encodeURIComponent(sid)}&encode=utf8&keyset=pl2012&rformat=json`,
            { headers: { ...KUWO_HEADERS, Cookie: rec.cookie }, timeoutMs: 7000 }
          );
          const listDoc = parseJsonSafe(listRes.text);
          const rawLists = Array.isArray(listDoc && (listDoc.musiclist || listDoc.list || listDoc.data))
            ? (listDoc.musiclist || listDoc.list || listDoc.data)
            : [];
          for (const pl of rawLists.slice(0, 25)) {
            const pid = String(pl && (pl.id || pl.pid || pl.listid) || '').trim();
            const plName = cleanText(pl && (pl.name || pl.title), '酷我歌单', 80);
            if (!pid) continue;
            const isFavList = /我喜欢|默认收藏|红心/.test(plName) || String(pl.type || '') === '1';
            if (isFavList) rec.favoritePlaylistId = pid;
            if (isFavList && !wantFav) continue;
            if (!isFavList && !wantLists) continue;
            try {
              const trRes = await requestText(
                `https://nplserver.kuwo.cn/pl.svc?op=getlistinfo&pid=${encodeURIComponent(pid)}&pn=0&rn=1000&encode=utf8&keyset=pl2012&rformat=json`,
                { headers: { ...KUWO_HEADERS, Cookie: rec.cookie }, timeoutMs: 7000 }
              );
              const trDoc = parseJsonSafe(trRes.text);
              const songs = Array.isArray(trDoc && trDoc.musiclist) ? trDoc.musiclist : [];
              const mapped = songs.map((s) => toMineTrack({
                id: String(s.id || s.rid || '').replace(/^MUSIC_/i, ''),
                name: cleanText(s.name || s.songname, '', 160),
                singer: cleanText(s.artist || s.singer, '', 120),
                albumName: cleanText(s.album, '', 160),
                albumId: String(s.albumid || ''),
                coverUrl: cleanText(s.pic || s.albumpic, '', 512),
                durationMs: (Number(s.duration || 0) || 0) * 1000,
                source: 'kw',
              }, 'kw')).filter((t) => t && t.id && t.name);
              if (isFavList) {
                favTracks = mapped;
              } else if (mapped.length > 0) {
                listsToUpsert.push({
                  portableId: `kw:owned:${pid}`,
                  name: plName,
                  customCover: cleanText(pl.pic || (mapped[0] && mapped[0].coverUrl), '', 512),
                  tracks: mapped,
                });
              }
            } catch (_) {}
          }
        } catch (_) {}
      }
    }

    if (wantFav) this.state.cachedFavorites[p] = favTracks;
    if (wantRecent) this.state.cachedRecent[p] = recentTracks;
    if (this.library && typeof this.library.upsertSyncedLists === 'function' && listsToUpsert.length > 0) {
      await this.library.upsertSyncedLists(listsToUpsert);
    }
    await this.reconcileFavoritesLibrary();
    await this.reconcileRecentLibrary();

    syncedLists = listsToUpsert.length + (favTracks.length > 0 ? 1 : 0) + (recentTracks.length > 0 ? 1 : 0);
    syncedTracks = listsToUpsert.reduce((sum, l) => sum + l.tracks.length, 0) + favTracks.length + recentTracks.length;
    rec.syncedLists = syncedLists;
    rec.syncedTracks = syncedTracks;
    rec.lastSyncAt = Date.now();
    this._save();
    this._emit();
    return {
      ok: true,
      syncedLists,
      syncedTracks,
      favoriteCount: favTracks.length,
      recentCount: recentTracks.length,
      account: publicAccountView(rec),
      status: this.getStatus(),
    };
  }

  // ---------- Bidirectional Cloud Writes (Favorites & Playlists) ----------
  async resolvePlatformTrack(platform, song) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p || !song) return null;
    const src = song.lxSource || (song.provider === 'netease' ? 'wy' : (song.provider === 'qq' ? 'tx' : (song.provider === 'kugou' ? 'kg' : (song.provider === 'kuwo' ? 'kw' : song.source))));
    if (src === p && song.id) return song;
    try {
      const cands = await platformCandidates({
        name: song.name || song.title || '',
        singer: song.singer || song.artist || '',
        albumName: song.albumName || song.album || '',
        source: src || '',
        id: song.id || '',
        durationMs: Number(song.durationMs || song.duration || 0) || 0,
      }, [p]);
      if (Array.isArray(cands) && cands.length > 0) {
        return toMineTrack(cands[0], p);
      }
    } catch (_) {}
    return null;
  }

  async togglePlatformFavorite(platform, song, wantOverride) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const rec = this.state.accounts[p];
    if (!rec || !rec.loggedIn || !rec.cookie) throw new Error(`请先登录${PLATFORM_LABELS[p]}`);

    const list = Array.isArray(this.state.cachedFavorites[p]) ? this.state.cachedFavorites[p] : [];
    const normStr = (v) => String(v || '').toLowerCase().trim();
    const matchIdx = list.findIndex((t) => (
      (t.id && song.id && String(t.id) === String(song.id) && (t.lxSource || t.source) === (song.lxSource || song.source))
      || (normStr(t.name) === normStr(song.name) && normStr(t.artist || t.singer) === normStr(song.artist || song.singer))
    ));
    const want = typeof wantOverride === 'boolean' ? wantOverride : matchIdx < 0;

    let cloudSynced = false;
    let cloudNote = '';
    const matched = await this.resolvePlatformTrack(p, song);
    if (!matched) {
      cloudNote = `${PLATFORM_LABELS[p]}未匹配到同曲目，已保存在本地列表`;
    } else {
      try {
        if (p === 'wy') {
          const api = getNcmApi();
          const songId = String(matched.songId || matched.id || '').trim();
          if (/^\d+$/.test(songId)) {
            await api.like({ id: songId, like: want, cookie: rec.cookie, timestamp: Date.now() });
            cloudSynced = true;
          }
        } else if (p === 'tx') {
          cloudSynced = await this._qqChangeDirSong(rec, 201, matched, want);
          if (!cloudSynced) cloudNote = 'QQ 音乐云端接口受限，已保存在本地列表';
        } else if (p === 'kg') {
          const res = await kugouApi.handleKugouLikeToggle(matched, want, rec.cookie);
          cloudSynced = Boolean(res && (res.success === true || (res.success === undefined && res.ok !== false)));
        } else if (p === 'kw') {
          if (rec.favoritePlaylistId) {
            cloudSynced = await this._kuwoChangeListSong(rec, rec.favoritePlaylistId, matched, want);
          }
          if (!cloudSynced) cloudNote = '酷我云端收藏接口受限，已保存在本地列表';
        }
      } catch (err) {
        cloudNote = `${PLATFORM_LABELS[p]}云端同步提示：${cleanText(err && err.message, '请稍后重试', 80)}`;
      }
    }

    const storeTrack = matched || toMineTrack(song, p);
    if (want) {
      const filtered = list.filter((_, idx) => idx !== matchIdx);
      this.state.cachedFavorites[p] = [storeTrack, ...filtered];
    } else {
      this.state.cachedFavorites[p] = list.filter((t, idx) => idx !== matchIdx && (!matched || String(t.id) !== String(matched.id)));
    }
    this._save();
    await this.reconcileFavoritesLibrary();
    this._emit();
    return {
      ok: true,
      added: want,
      cloudSynced,
      cloudNote,
      count: this.state.cachedFavorites[p].length,
      status: this.getStatus(),
    };
  }

  async _qqChangeDirSong(rec, dirId, song, add) {
    const cookieObj = parseCookieString(rec.cookie);
    const uin = qqCookieUin(cookieObj) || rec.userId;
    const playbackKey = qqCookiePlaybackKey(cookieObj);
    const gtk = qqGtk(cookieObj);
    const mid = String(song.songmid || song.mid || song.id || '').trim();
    const numId = Number(song.songId || 0) || 0;
    if (!uin || !mid) return false;
    // Try modern musicu PlaylistDetailWrite first if numeric songId is known
    if (numId > 0) {
      try {
        const res = await this._qqMusicuRequest({
          comm: { uin: String(uin), format: 'json', ct: 24, cv: 0, g_tk: Number(gtk) || 5381, ...(playbackKey ? { authst: playbackKey } : {}) },
          req_0: {
            module: 'music.musicasset.PlaylistDetailWrite',
            method: add ? 'AddSonglist' : 'DelSonglist',
            param: {
              dirId: Number(dirId) || 201,
              v_songInfo: [{ songType: 0, songId: numId }],
            },
          },
        }, rec.cookie, 6000);
        if (res && res.req_0 && Number(res.req_0.code) === 0) return true;
      } catch (_) {}
    }
    // Fallback to classic web fcg endpoint
    try {
      const form = new URLSearchParams();
      form.set('loginUin', String(uin));
      form.set('hostUin', '0');
      form.set('format', 'json');
      form.set('inCharset', 'utf8');
      form.set('outCharset', 'utf-8');
      form.set('platform', 'yqq.post');
      form.set('g_tk', gtk);
      form.set('dirid', String(dirId || 201));
      form.set('midlist', mid);
      form.set('typelist', '13');
      if (add) {
        form.set('formsender', '4');
        form.set('r2', '0');
        form.set('r3', '1');
        form.set('utf8', '1');
      } else {
        form.set('songidlist', String(numId || ''));
        form.set('formsender', '4');
      }
      const target = add
        ? 'https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_add2songdir.fcg'
        : 'https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_delbatchsong.fcg';
      const r = await requestText(target, {
        method: 'POST',
        timeoutMs: 6000,
        headers: {
          ...QQ_HEADERS,
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          Cookie: rec.cookie,
        },
      }, form.toString());
      const doc = parseJsonSafe(r.text);
      return Boolean(doc && (Number(doc.code) === 0 || Number(doc.retcode) === 0));
    } catch (_) {
      return false;
    }
  }

  async _kuwoChangeListSong(rec, pid, song, add) {
    const obj = parseCookieString(rec.cookie);
    const uid = kuwoCookieUid(obj) || rec.userId;
    const sid = kuwoCookieSid(obj);
    const rid = String(song.id || '').replace(/^MUSIC_/i, '').trim();
    if (!uid || !sid || !pid || !rid) return false;
    try {
      const op = add ? 'addsong' : 'delsong';
      const r = await requestText(
        `https://nplserver.kuwo.cn/pl.svc?op=${op}&uid=${encodeURIComponent(uid)}&sid=${encodeURIComponent(sid)}&pid=${encodeURIComponent(pid)}&rid=${encodeURIComponent(rid)}&encode=utf8&keyset=pl2012&rformat=json`,
        { headers: { ...KUWO_HEADERS, Cookie: rec.cookie }, timeoutMs: 6000 }
      );
      const doc = parseJsonSafe(r.text);
      return Boolean(doc && (doc.result === 'ok' || Number(doc.code) === 200 || Number(doc.status) === 200));
    } catch (_) {
      return false;
    }
  }

  async createPlatformPlaylist(platform, name, songs = []) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const rec = this.state.accounts[p];
    if (!rec || !rec.loggedIn || !rec.cookie) throw new Error(`请先登录${PLATFORM_LABELS[p]}`);
    const cleanName = cleanText(name, '', 40);
    if (!cleanName) throw new Error('歌单名称不能为空');

    let remoteId = '';
    let portableId = '';
    let cloudSynced = false;
    if (p === 'wy') {
      const api = getNcmApi();
      const res = await api.playlist_create({ name: cleanName, cookie: rec.cookie, timestamp: Date.now() });
      remoteId = String((res && res.body && (res.body.id || (res.body.playlist && res.body.playlist.id))) || '').trim();
      if (remoteId) {
        portableId = `wy:owned:${remoteId}`;
        cloudSynced = true;
      }
    } else if (p === 'tx') {
      const cookieObj = parseCookieString(rec.cookie);
      const uin = qqCookieUin(cookieObj) || rec.userId;
      const gtk = qqGtk(cookieObj);
      const playbackKey = qqCookiePlaybackKey(cookieObj);
      const res = await this._qqMusicuRequest({
        comm: { uin: String(uin), format: 'json', ct: 24, cv: 0, g_tk: Number(gtk) || 5381, ...(playbackKey ? { authst: playbackKey } : {}) },
        req_0: {
          module: 'music.musicasset.PlaylistBaseWrite',
          method: 'AddPlaylist',
          param: { dirName: cleanName },
        },
      }, rec.cookie, 6000).catch(() => null);
      const dirId = res && res.req_0 && res.req_0.data && (res.req_0.data.dirId || res.req_0.data.tid);
      if (dirId) {
        remoteId = `${res.req_0.data.tid || dirId}:${dirId}`;
        portableId = `tx:owned:${remoteId}`;
        cloudSynced = true;
      }
    } else if (p === 'kw') {
      const obj = parseCookieString(rec.cookie);
      const uid = kuwoCookieUid(obj) || rec.userId;
      const sid = kuwoCookieSid(obj);
      const r = await requestText(
        `https://nplserver.kuwo.cn/pl.svc?op=newlist&uid=${encodeURIComponent(uid)}&sid=${encodeURIComponent(sid)}&name=${encodeURIComponent(cleanName)}&encode=utf8&keyset=pl2012&rformat=json`,
        { headers: { ...KUWO_HEADERS, Cookie: rec.cookie }, timeoutMs: 6000 }
      ).catch(() => null);
      const doc = r ? (() => { try { return parseJsonSafe(r.text); } catch (_) { return null; } })() : null;
      if (doc && (doc.pid || doc.id)) {
        remoteId = String(doc.pid || doc.id);
        portableId = `kw:owned:${remoteId}`;
        cloudSynced = true;
      }
    }
    if (!portableId) {
      portableId = `${p}:owned:local-${Date.now()}`;
    }
    const tracks = (Array.isArray(songs) ? songs : []).filter(Boolean).map((s) => toMineTrack(s, s.lxSource || s.source || p));
    if (this.library && typeof this.library.upsertSyncedLists === 'function') {
      await this.library.upsertSyncedLists([{ portableId, name: cleanName, customCover: '', tracks }]);
    }
    if (cloudSynced && tracks.length) {
      for (const s of tracks.slice(0, 50)) {
        await this.changePlatformPlaylistSong(p, remoteId, s, true).catch(() => {});
      }
    }
    return { ok: true, id: remoteId, portableId, name: cleanName, cloudSynced };
  }

  async deletePlatformPlaylist(platform, remoteId) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const rec = this.state.accounts[p];
    if (!rec || !rec.loggedIn || !rec.cookie) throw new Error(`请先登录${PLATFORM_LABELS[p]}`);
    const rid = String(remoteId || '').trim();
    if (!rid) return { ok: false, cloudSynced: false };
    let cloudSynced = false;
    try {
      if (p === 'wy') {
        const api = getNcmApi();
        if (typeof api.playlist_delete === 'function') {
          await api.playlist_delete({ id: rid, cookie: rec.cookie, timestamp: Date.now() });
          cloudSynced = true;
        }
      } else if (p === 'tx') {
        const parts = rid.split(':');
        const dirId = Number(parts[1] || parts[0] || 0);
        if (dirId > 0) {
          const cookieObj = parseCookieString(rec.cookie);
          const uin = qqCookieUin(cookieObj) || rec.userId;
          const gtk = qqGtk(cookieObj);
          const playbackKey = qqCookiePlaybackKey(cookieObj);
          const res = await this._qqMusicuRequest({
            comm: { uin: String(uin), format: 'json', ct: 24, cv: 0, g_tk: Number(gtk) || 5381, ...(playbackKey ? { authst: playbackKey } : {}) },
            req_0: {
              module: 'music.musicasset.PlaylistBaseWrite',
              method: 'DelPlaylist',
              param: { dirId },
            },
          }, rec.cookie, 6000);
          cloudSynced = Boolean(res && res.req_0 && Number(res.req_0.code) === 0);
        }
      } else if (p === 'kw') {
        const obj = parseCookieString(rec.cookie);
        const uid = kuwoCookieUid(obj) || rec.userId;
        const sid = kuwoCookieSid(obj);
        const r = await requestText(
          `https://nplserver.kuwo.cn/pl.svc?op=dellist&uid=${encodeURIComponent(uid)}&sid=${encodeURIComponent(sid)}&pid=${encodeURIComponent(rid)}&encode=utf8&keyset=pl2012&rformat=json`,
          { headers: { ...KUWO_HEADERS, Cookie: rec.cookie }, timeoutMs: 6000 }
        );
        const doc = parseJsonSafe(r.text);
        cloudSynced = Boolean(doc && (doc.result === 'ok' || Number(doc.code) === 200));
      }
    } catch (_) {}
    return { ok: true, cloudSynced };
  }

  async changePlatformPlaylistSong(platform, remoteId, song, add = true) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    if (!p) throw new Error('不支持的音乐平台');
    const rec = this.state.accounts[p];
    if (!rec || !rec.loggedIn || !rec.cookie) return { ok: false, cloudSynced: false, note: `未登录${PLATFORM_LABELS[p]}` };
    const rid = String(remoteId || '').trim();
    if (!rid || rid.startsWith('local-')) return { ok: false, cloudSynced: false, note: '本地歌单无需云端同步' };
    const matched = await this.resolvePlatformTrack(p, song);
    if (!matched) return { ok: false, cloudSynced: false, note: `${PLATFORM_LABELS[p]}未匹配到同曲目，已仅保存本地` };
    let cloudSynced = false;
    try {
      if (p === 'wy') {
        const api = getNcmApi();
        const songId = String(matched.songId || matched.id || '').trim();
        if (/^\d+$/.test(songId)) {
          await api.playlist_tracks({ op: add ? 'add' : 'del', pid: rid, tracks: songId, cookie: rec.cookie, timestamp: Date.now() });
          cloudSynced = true;
        }
      } else if (p === 'tx') {
        const parts = rid.split(':');
        const dirId = Number(parts[1] || parts[0] || 0);
        if (dirId > 0) cloudSynced = await this._qqChangeDirSong(rec, dirId, matched, add);
      } else if (p === 'kg') {
        const res = add
          ? await kugouApi.handleKugouAddSongToList(rid, matched, rec.cookie)
          : await kugouApi.handleKugouRemoveSongFromList(rid, matched, rec.cookie);
        cloudSynced = Boolean(res && (res.success === true || (res.success === undefined && res.ok !== false)));
      } else if (p === 'kw') {
        cloudSynced = await this._kuwoChangeListSong(rec, rid, matched, add);
      }
    } catch (err) {
      return { ok: false, cloudSynced: false, note: `${PLATFORM_LABELS[p]}云端同步失败：${cleanText(err && err.message, '请稍后重试', 80)}` };
    }
    return { ok: true, cloudSynced, note: cloudSynced ? '' : `${PLATFORM_LABELS[p]}云端写入受限，已保存本地` };
  }

  _mapQQSong(raw) {
    if (!raw || typeof raw !== 'object') return null;
    const t = raw.songmid || raw.mid || raw.name ? raw : (raw.track_info || raw.songInfo || raw.song || {});
    const mid = String(t.mid || t.songmid || raw.mid || raw.songmid || '').trim();
    const name = cleanText(t.name || t.songname || raw.songname, '', 160);
    if (!mid || !name) return null;
    const singers = Array.isArray(t.singer) ? t.singer.map((s) => s && s.name).filter(Boolean).join(' / ') : cleanText(t.singername || raw.singername, '', 120);
    const album = t.album || {};
    const albumMid = String(album.mid || t.albummid || raw.albummid || '').trim();
    const mediaMid = String((t.file && t.file.media_mid) || t.strMediaMid || t.media_mid || mid).trim();
    return toMineTrack({
      id: mid,
      songmid: mid,
      strMediaMid: mediaMid,
      songId: String(t.id || t.songid || mid),
      name,
      singer: singers,
      albumName: cleanText(album.name || album.title || t.albumname || raw.albumname, '', 160),
      albumId: albumMid,
      coverUrl: albumMid ? `https://y.qq.com/music/photo_new/T002R300x300M000${albumMid}.jpg?max_age=2592000` : '',
      durationMs: (Number(t.interval || raw.interval) || 0) * 1000,
      source: 'tx',
    }, 'tx');
  }

  // ---------- Official Account Playback URL Resolution ----------
  async resolveNativeUrl(platform, song, quality = '128k', opts = {}) {
    const p = PLATFORMS.includes(platform) ? platform : '';
    const rec = p ? this.state.accounts[p] : null;
    if (!rec || !rec.loggedIn || !rec.playbackReady || !rec.cookie) return null;

    const excludeUrlSet = new Set(Array.isArray(opts.excludeUrls) ? opts.excludeUrls.filter(Boolean) : []);
    const expectedDurationMs = Number(song && (song.durationMs || song.duration) || 0) || 0;
    const songKey = `${p}:${song && (song.songmid || song.hash || song.id) || ''}:${quality}:${rec.userId}`;
    if (!opts.forceResolve && excludeUrlSet.size === 0) {
      const cached = this.urlCache.get(songKey);
      if (cached && Date.now() < cached.expiresAt) return cached.hit;
    }

    const isVip = accountEntitledVip(rec);
    const isSvip = accountEntitledSvip(rec);
    let resolved = null;

    if (p === 'wy') {
      resolved = await this._resolveNeteaseUrl(rec, song, quality, isVip, isSvip, expectedDurationMs, excludeUrlSet);
    } else if (p === 'tx') {
      resolved = await this._resolveQQUrl(rec, song, quality, isVip, isSvip, expectedDurationMs, excludeUrlSet);
    } else if (p === 'kg') {
      resolved = await this._resolveKugouUrl(rec, song, quality, isVip, isSvip, expectedDurationMs, excludeUrlSet, Boolean(opts.forceResolve));
    } else if (p === 'kw') {
      resolved = await this._resolveKuwoUrl(rec, song, quality, isVip, isSvip, expectedDurationMs, excludeUrlSet);
    }

    if (!resolved || !resolved.url) return null;

    const label = isVip ? `${PLATFORM_LABELS[p]}会员账号` : `${PLATFORM_LABELS[p]}账号`;
    const hit = {
      url: resolved.url,
      provider: song.provider || (p === 'wy' ? 'netease' : (p === 'tx' ? 'qq' : (p === 'kw' ? 'kuwo' : 'kugou'))),
      source: p,
      level: resolved.level || quality || '128k',
      lxSource: false,
      origin: 'account',
      accountVip: isVip,
      sourceId: `account:${p}`,
      sourceName: label,
      switched: false,
    };
    this.urlCache.set(songKey, { hit, expiresAt: Date.now() + 90_000 });
    if (this.urlCache.size > 100) {
      const firstKey = this.urlCache.keys().next().value;
      if (firstKey) this.urlCache.delete(firstKey);
    }
    return hit;
  }

  async _neteaseDirectEapiUrl(apiPath, payload, cookie) {
    const withHeader = Object.assign({
      header: JSON.stringify({
        os: 'pc',
        appver: '3.0.18.203152',
        osver: 'Microsoft-Windows-10-Professional-build-19045-64bit',
        channel: 'netease',
        requestId: `${Date.now()}_${Math.floor(Math.random() * 1000)}`,
      }),
    }, payload || {});
    const jsonText = JSON.stringify(withHeader);
    const paramsHex = neteaseEapiEncryptHex(apiPath, jsonText);
    const targetUrl = `https://interface3.music.163.com${apiPath.replace(/^\/api\//, '/eapi/')}`;
    const res = await requestText(targetUrl, {
      method: 'POST',
      timeoutMs: 4200,
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': CHROME_UA,
        Referer: 'https://music.163.com/',
        Cookie: cookie,
      },
    }, `params=${paramsHex}`);
    return parseJsonSafe(res.text);
  }

  _mapNeteaseEntryLevel(entry, fallbackKey) {
    const lvl = String((entry && entry.level) || '').trim().toLowerCase();
    if (lvl === 'jymaster') return 'jymaster';
    if (lvl === 'sky') return 'sky';
    if (lvl === 'jyeffect') return 'jyeffect';
    if (lvl === 'hires') return 'flac24bit';
    if (lvl === 'lossless') return 'flac';
    if (lvl === 'exhigh') return '320k';
    if (lvl === 'standard' || lvl === 'higher') return '128k';
    const br = Number(entry && entry.br) || 0;
    const tp = String((entry && entry.type) || '').toLowerCase();
    if (tp === 'flac' || br >= 700000) return br >= 1400000 ? 'flac24bit' : 'flac';
    if (br >= 256000) return '320k';
    if (br > 0) return '128k';
    return fallbackKey || '128k';
  }

  async _resolveNeteaseUrl(rec, song, requestedQuality, isVip, isSvip, expectedDurationMs, excludeUrlSet) {
    const id = String((song && (song.songId || song.id)) || '').trim();
    if (!id || !/^\d+$/.test(id)) return null;
    const reqLow = String(requestedQuality || '').trim().toLowerCase();
    const reqKey = reqLow === 'hires' || reqLow === 'master' || reqLow === 'ultrahd' ? 'flac24bit'
      : (reqLow === 'lossless' || reqLow === 'spatial' ? 'flac'
        : (reqLow === 'hq' || reqLow === 'exhigh' ? '320k'
          : (reqLow === 'standard' ? '128k' : reqLow)));
    const reqIdx = NETEASE_QUALITY_CHAIN.findIndex((item) => item.key === reqKey || item.level === reqKey);
    const chain = NETEASE_QUALITY_CHAIN.slice(reqIdx >= 0 ? reqIdx : NETEASE_QUALITY_CHAIN.length - 2).filter((q) => {
      if (q.svipOnly && !isSvip) return false;
      if (q.vipOnly && !isVip) return false;
      return true;
    });
    let fallbackLossy = null;
    for (const q of chain) {
      try {
        let entry = null;
        const isHighTier = q.key !== '128k' && q.key !== '320k';
        const payload = {
          ids: `[${id}]`,
          level: q.level,
          encodeType: isHighTier ? 'flac' : 'aac',
          ...(q.level === 'sky' ? { immerseType: 'c51' } : {}),
        };
        try {
          const doc = await this._neteaseDirectEapiUrl(
            '/api/song/enhance/player/url/v1',
            payload,
            rec.cookie
          );
          if (doc && Number(doc.code) === 200 && Array.isArray(doc.data) && doc.data[0]) {
            entry = doc.data[0];
          }
        } catch (_) {}
        if (!entry || !entry.url) {
          try {
            const api = getNcmApi();
            const res = await api.song_url_v1({ id, level: q.level, cookie: rec.cookie });
            const alt = res && res.body && Array.isArray(res.body.data) ? res.body.data[0] : null;
            if (alt && alt.url) entry = alt;
          } catch (_) {}
        }
        if (!entry) continue;
        const fee = Number(entry.fee || 0);
        const entryCode = Number(entry.code || 0);
        // 高音质档位返回试听/404 时继续向下一档降级，仅在最低档或非会员付费曲才整体放弃
        if (entry.freeTrialInfo != null || (!entry.url && !isVip && (fee === 1 || fee === 4))) {
          if (!isVip || q.key === '128k') return fallbackLossy;
          continue;
        }
        if (!entry.url || entryCode === -110 || entryCode === 404) continue;
        const reportedLevel = this._mapNeteaseEntryLevel(entry, q.key);
        const entrySize = Number(entry.size || 0) || 0;
        const durSec = Math.max(0, Number(expectedDurationMs || entry.time || 0) / 1000);
        if (durSec >= 45 && entrySize > 0) {
          const actualLossless = reportedLevel !== '128k' && reportedLevel !== '320k';
          const minSize = actualLossless ? durSec * 45000 : durSec * 9500;
          if (entrySize < minSize) continue;
        }
        const probe = await probePlayableAudioUrl(entry.url, expectedDurationMs, excludeUrlSet);
        if (!probe.ok) continue;
        const actualLevel = inferActualQualityFromStream('wy', reportedLevel, entry.url, probe.contentType, probe.totalBytes || entrySize, expectedDurationMs || Number(entry.time || 0));
        if (isHighTier && (actualLevel === '128k' || actualLevel === '320k')) {
          if (!fallbackLossy) fallbackLossy = { url: entry.url, level: actualLevel };
          continue;
        }
        return { url: entry.url, level: actualLevel };
      } catch (_) {}
    }
    if (fallbackLossy) return fallbackLossy;
    // 兜底：所有 v1 档位均无结果时再尝试旧版 song_url
    try {
      const api = getNcmApi();
      const br = isVip ? 999000 : 320000;
      const res = await api.song_url({ id, br, cookie: rec.cookie });
      const alt = res && res.body && Array.isArray(res.body.data) ? res.body.data[0] : null;
      if (alt && alt.url && alt.freeTrialInfo == null) {
        const probe = await probePlayableAudioUrl(alt.url, expectedDurationMs, excludeUrlSet);
        if (probe.ok) {
          const rep = this._mapNeteaseEntryLevel(alt, isVip ? 'flac' : '320k');
          const actualLevel = inferActualQualityFromStream('wy', rep, alt.url, probe.contentType, probe.totalBytes || Number(alt.size || 0), expectedDurationMs || Number(alt.time || 0));
          return { url: alt.url, level: actualLevel };
        }
      }
    } catch (_) {}
    return null;
  }

  async _resolveQQUrl(rec, song, requestedQuality, isVip, isSvip, expectedDurationMs, excludeUrlSet) {
    const mid = String((song && (song.songmid || song.mid || song.id)) || '').trim();
    if (!mid) return null;
    let mediaMid = String((song && (song.strMediaMid || song.mediaMid)) || '').trim();
    const cookieObj = parseCookieString(rec.cookie);
    const uin = qqCookieUin(cookieObj) || rec.userId || '0';
    const playbackKey = qqCookiePlaybackKey(cookieObj);
    if (!uin || uin === '0' || !playbackKey) return null;

    if ((!mediaMid || mediaMid === mid) && isVip) {
      try {
        const detail = await this._qqMusicuRequest({
          comm: { uin, format: 'json', ct: 19, cv: 0, authst: playbackKey },
          req_0: {
            module: 'music.pf_song_detail_svr',
            method: 'get_song_detail_yqq',
            param: { song_mid: mid, song_type: 0 },
          },
        }, rec.cookie, 2600);
        const mMid = detail?.req_0?.data?.track_info?.file?.media_mid;
        if (mMid) mediaMid = String(mMid).trim();
      } catch (_) {}
    }
    if (!mediaMid) mediaMid = mid;

    const reqLow = String(requestedQuality || '').trim().toLowerCase();
    const reqKey = reqLow === 'hires' || reqLow === 'jymaster' || reqLow === 'ultrahd' ? 'flac24bit'
      : (reqLow === 'lossless' || reqLow === 'spatial' ? 'flac'
        : (reqLow === 'hq' || reqLow === 'exhigh' ? '320k'
          : (reqLow === 'standard' ? '128k' : reqLow)));
    const reqIdx = QQ_QUALITY_TEMPLATES.findIndex((item) => item.key === reqKey);
    const templates = QQ_QUALITY_TEMPLATES.slice(reqIdx >= 0 ? reqIdx : QQ_QUALITY_TEMPLATES.length - 2).filter((t) => {
      if (t.svipOnly && !isSvip) return false;
      if (t.vipOnly && !isVip) return false;
      return true;
    });
    const mediaIds = mediaMid && mediaMid !== mid ? [mediaMid, mid] : [mid];
    const candidates = [];
    // 外层按音质降序，确保高音质（mediaMid / mid）优先于低音质
    for (const tpl of templates) {
      for (const mId of mediaIds) {
        candidates.push({ ...tpl, filename: `${tpl.prefix}${mId}${tpl.ext}` });
      }
    }
    if (!candidates.length) return null;

    const guid = String(10000000 + Math.floor(Math.random() * 90000000));
    const json = await this._qqMusicuRequest({
      comm: { uin, format: 'json', ct: 19, cv: 0, authst: playbackKey },
      req_0: {
        module: 'vkey.GetVkeyServer',
        method: 'CgiGetVkey',
        param: {
          guid,
          songmid: candidates.map(() => mid),
          songtype: candidates.map(() => 0),
          filename: candidates.map((c) => c.filename),
          uin,
          loginflag: 1,
          platform: '20',
        },
      },
    }, rec.cookie, 4200);
    const data = json && json.req_0 && json.req_0.data;
    const infos = (data && Array.isArray(data.midurlinfo)) ? data.midurlinfo.filter((i) => i && i.purl && !i.ekey && !/\.(?:mflac|mgg|qmc)/i.test(String(i.purl || ''))) : [];
    const sips = (data && Array.isArray(data.sip) && data.sip.length) ? data.sip : ['https://ws.stream.qqmusic.qq.com/'];
    for (const info of infos) {
      const meta = candidates.find((c) => c.filename === info.filename) || {};
      for (const sip of sips.slice(0, 2)) {
        const candidateUrl = `${sip}${info.purl}`;
        const probe = await probePlayableAudioUrl(candidateUrl, expectedDurationMs, excludeUrlSet);
        if (probe.ok) {
          const purlPath = String(info.purl || '').split('?')[0].toUpperCase();
          const fn = purlPath || String(info.filename || '').toUpperCase();
          const reportedLevel = fn.includes('AI00') ? 'master'
            : (fn.includes('RS01') ? 'flac24bit'
              : (fn.includes('F000') ? 'flac'
                : (fn.includes('M800') ? '320k' : (meta.level || '128k'))));
          const actualLevel = inferActualQualityFromStream('tx', reportedLevel, candidateUrl, probe.contentType, probe.totalBytes, expectedDurationMs);
          return { url: candidateUrl, level: actualLevel };
        }
      }
    }
    return null;
  }

  async _resolveKugouUrl(rec, song, requestedQuality, isVip, isSvip, expectedDurationMs, excludeUrlSet, forceResolve = false) {
    const hash = String((song && (song.hash || (song.hashes && (song.hashes['128k'] || song.hashes[requestedQuality] || song.hashes['320k'])) || song.id)) || '').trim();
    if (!hash) return null;
    const reqLow = String(requestedQuality || '').trim().toLowerCase();
    const mappedQuality = (reqLow === 'flac24bit' || reqLow === 'hires' || reqLow === 'jymaster' || reqLow === 'master' || reqLow === 'ultrahd')
      ? (isSvip ? 'hires' : (isVip ? 'lossless' : 'standard'))
      : ((reqLow === 'flac' || reqLow === 'lossless' || reqLow === 'spatial')
        ? (isVip ? 'lossless' : 'standard')
        : ((reqLow === '320k' || reqLow === 'exhigh' || reqLow === 'hq') ? (isVip ? 'exhigh' : 'standard') : 'standard'));
    const res = await kugouApi.handleKugouSongUrl({
      hash,
      albumId: String((song && song.albumId) || ''),
      albumAudioId: String((song && (song.albumAudioId || song.mixSongId)) || ''),
      hqHash: String((song && (song.hqHash || (song.hashes && song.hashes['320k']))) || ''),
      sqHash: String((song && (song.sqHash || (song.hashes && song.hashes.flac))) || ''),
      resHash: String((song && (song.resHash || (song.hashes && song.hashes.flac24bit))) || ''),
      quality: mappedQuality,
      forceResolve: Boolean(forceResolve),
      excludeUrls: excludeUrlSet ? Array.from(excludeUrlSet) : [],
    }, rec.cookie);
    if (!res || !res.url || res.trial === true || res.playable === false) return null;
    const probe = await probePlayableAudioUrl(res.url, expectedDurationMs, excludeUrlSet);
    if (!probe.ok) return null;
    const rawLvl = String(res.level || res.quality || '').toLowerCase();
    const reportedLevel = (rawLvl.includes('hires') || rawLvl.includes('24bit') || rawLvl.includes('viper') || rawLvl.includes('jymaster')) ? 'flac24bit'
      : ((rawLvl.includes('flac') || rawLvl.includes('lossless')) ? 'flac'
        : ((rawLvl.includes('320') || rawLvl.includes('exhigh') || rawLvl.includes('hq')) ? '320k' : '128k'));
    const actualLevel = inferActualQualityFromStream('kg', reportedLevel, res.url, probe.contentType, probe.totalBytes, expectedDurationMs);
    return { url: res.url, level: actualLevel };
  }

  async _resolveKuwoUrl(rec, song, requestedQuality, isVip, isSvip, expectedDurationMs, excludeUrlSet) {
    const rid = String((song && song.id) || '').replace(/^MUSIC_/i, '').trim();
    if (!rid) return null;
    let cookieStr = rec.cookie || '';
    let obj = parseCookieString(cookieStr);
    let hmKey = Object.keys(obj).find((k) => k.startsWith('Hm_Iuvt_')) || '';
    // 若手动 Cookie 未包含酷我网页校验令牌 Hm_Iuvt_*，自动访问官网首页补齐一次（按会话缓存）。
    if (!hmKey) {
      if (this._kwHmCache && this._kwHmCache.key && this._kwHmCache.val) {
        hmKey = this._kwHmCache.key;
        obj[hmKey] = this._kwHmCache.val;
        cookieStr = `${cookieStr}; ${hmKey}=${obj[hmKey]}`;
      } else {
        try {
          const home = await requestText('https://www.kuwo.cn/', { timeoutMs: 3200, headers: KUWO_HEADERS });
          const sc = [].concat(home.headers['set-cookie'] || []);
          for (const line of sc) {
            const m = String(line).match(/(Hm_Iuvt_[A-Za-z0-9_]+)=([^;]+)/);
            if (m) {
              hmKey = m[1];
              obj[hmKey] = m[2];
              this._kwHmCache = { key: hmKey, val: m[2] };
              cookieStr = `${cookieStr}; ${hmKey}=${m[2]}`;
              break;
            }
          }
        } catch (_) {}
      }
    }
    const reqLow = String(requestedQuality || '').trim().toLowerCase();
    const brChain = (reqLow === 'flac24bit' || reqLow === 'hires' || reqLow === 'jymaster' || reqLow === 'master')
      ? (isSvip ? ['4000kflac', '2000kflac', '320kmp3', '128kmp3'] : (isVip ? ['2000kflac', '320kmp3', '128kmp3'] : ['128kmp3']))
      : (reqLow === 'flac' || reqLow === 'lossless')
        ? (isVip ? ['2000kflac', '320kmp3', '128kmp3'] : ['128kmp3'])
        : (reqLow === '320k' || reqLow === 'exhigh' || reqLow === 'hq')
          ? (isVip ? ['320kmp3', '128kmp3'] : ['128kmp3'])
          : ['128kmp3'];
    let kwExplicitRestricted = false;
    for (const br of brChain) {
      try {
        const secret = hmKey ? computeKuwoSecret(obj[hmKey], hmKey) : '';
        const u = `https://www.kuwo.cn/api/v1/www/music/playUrl?mid=${encodeURIComponent(rid)}&type=music&httpsStatus=1&br=${encodeURIComponent(br)}`;
        const r = await requestText(u, {
          timeoutMs: 3600,
          headers: {
            ...KUWO_HEADERS,
            Cookie: cookieStr,
            ...(secret ? { Secret: secret } : {}),
            ...(obj.kw_token ? { csrf: obj.kw_token } : {}),
          },
        });
        const doc = parseJsonSafe(r.text);
        const msgStr = String((doc && (doc.msg || doc.message)) || '');
        const playUrl = String(doc && doc.data && doc.data.url || '').trim();
        if (!/^https?:\/\//i.test(playUrl)) {
          if ((!isVip || br === '128kmp3') && /收费|付费|会员|版权|下架|vip/i.test(msgStr)) {
            kwExplicitRestricted = true;
            break;
          }
          continue;
        }
        const probe = await probePlayableAudioUrl(playUrl, expectedDurationMs, excludeUrlSet);
        if (probe.ok) {
          const reportedLevel = br.startsWith('4000') ? 'flac24bit' : (br.includes('flac') ? 'flac' : (br.includes('320') ? '320k' : '128k'));
          const actualLevel = inferActualQualityFromStream('kw', reportedLevel, playUrl, probe.contentType, probe.totalBytes, expectedDurationMs);
          return { url: playUrl, level: actualLevel };
        }
      } catch (_) {}
    }
    if (kwExplicitRestricted) return null;
    // 免费曲目兜底：酷我官方移动端标准流（严格剔除 type===1 / bitrate<=1 / kw-er 提示音频）。
    try {
      const mobiUrl = `https://mobi.kuwo.cn/mobi.s?f=web&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk&from=pc&type=convert_url_with_sign&br=128kmp3&rid=${encodeURIComponent(rid)}`;
      const r = await requestText(mobiUrl, {
        timeoutMs: 3800,
        headers: { 'User-Agent': 'okhttp/3.10.0', Cookie: cookieStr },
      });
      const doc = parseJsonSafe(r.text);
      const data = doc && doc.data;
      const playUrl = String(data && data.url || '').trim();
      const isErrorClip = !data || Number(data.type) === 1 || Number(data.bitrate || 0) <= 1 ||
        (data.rid != null && String(data.rid) !== String(rid)) || /\/kw-er|kw-er\./i.test(playUrl);
      if (!isErrorClip && /^https?:\/\//i.test(playUrl)) {
        const probe = await probePlayableAudioUrl(playUrl, expectedDurationMs, excludeUrlSet);
        if (probe.ok) return { url: playUrl, level: '128k' };
      }
    } catch (_) {}
    return null;
  }

  async resolveCrossPlatformUrl(targetPlatforms, song, quality = '128k', opts = {}) {
    const platforms = (Array.isArray(targetPlatforms) ? targetPlatforms : []).filter((p) => PLATFORMS.includes(p));
    if (!platforms.length) return null;
    const expectedDurationMs = Number(song && (song.durationMs || song.duration) || 0) || 0;
    let candidates = [];
    try {
      candidates = await platformCandidates({
        name: song.name || '',
        singer: song.singer || song.artist || '',
        albumName: song.albumName || song.album || '',
        source: song.lxSource || song.source || '',
        id: song.id || '',
        durationMs: expectedDurationMs,
      }, platforms);
    } catch (_) {
      return null;
    }
    const list = (Array.isArray(candidates) ? candidates : []).filter((cand) => (
      expectedDurationMs > 0
        ? (cand.durationMs > 0 && Math.abs(cand.durationMs - expectedDurationMs) <= 5500)
        : true
    ));
    const ordered = expectedDurationMs > 0
      ? list.slice().sort((a, b) => Math.abs((a.durationMs || 0) - expectedDurationMs) - Math.abs((b.durationMs || 0) - expectedDurationMs))
      : list;
    const top = ordered.slice(0, 4);
    if (!top.length) return null;

    // Race matched candidates concurrently across the user's VIP platforms!
    try {
      const qPrefs = opts && opts.qualityPrefs && typeof opts.qualityPrefs === 'object' ? opts.qualityPrefs : null;
      const winner = await Promise.any(top.map(async (cand) => {
        const candQ = qPrefs ? qualityForBucket(qPrefs, cand.source, quality) : quality;
        const hit = await this.resolveNativeUrl(cand.source, cand, candQ, opts);
        if (!hit || !hit.url) throw new Error('no_account_url');
        return {
          ...hit,
          provider: song.provider,
          switched: true,
          switchedPlatform: cand.source,
          matchedSong: toMineTrack(cand, cand.source),
        };
      }));
      return winner || null;
    } catch (_) {
      return null;
    }
  }

  async reportPlayback(song, playedMs = 0, totalMs = 0, completed = false) {
    if (!song || this.state.settings.scrobbleEnabled === false) {
      return { ok: false, skipped: true };
    }
    const durMs = Math.max(0, Number(totalMs || song.durationMs || song.duration || 0) || 0);
    const played = Math.max(0, Number(playedMs) || 0);
    if (played < (completed ? 15000 : 30000)) return { ok: false, skipped: true };
    const playedSec = Math.floor((durMs > 0 ? Math.min(played, durMs) : played) / 1000);
    const reported = [];
    const rawSrc = String(song.lxSource || song.source || song.provider || '').trim().toLowerCase();
    const plat = (rawSrc === 'netease' || rawSrc === 'cloud') ? 'wy'
      : ((rawSrc === 'qq' || rawSrc === 'qqmusic') ? 'tx' : rawSrc);
    if (plat !== 'wy' && plat !== 'tx') return { ok: false, skipped: true };
    const rec = this.state.accounts[plat];
    if (!rec || !rec.loggedIn || !rec.cookie) return { ok: false, skipped: true };
    if (plat === 'wy') {
      const id = String(song.songId || song.id || '').trim();
      if (!/^\d+$/.test(id)) return { ok: false, skipped: true };
      try {
        const api = getNcmApi();
        if (typeof api.scrobble === 'function') {
          await api.scrobble({
            id,
            sourceid: String(song.albumId || '0') || '0',
            time: playedSec,
            cookie: rec.cookie,
          });
          reported.push('wy');
        }
      } catch (_) {}
    } else if (plat === 'tx') {
      const mid = String(song.mid || song.id || '').trim();
      const sid = String(song.songId || '').trim();
      if (!mid && !sid) return { ok: false, skipped: true };
      try {
        const obj = parseCookieString(rec.cookie);
        const uin = qqCookieUin(obj) || rec.userId;
        const gtk = qqGtk(qqCookieMusicKey(obj));
        if (!uin) return { ok: false, skipped: true };
        const u = `https://stat6.y.qq.com/pc/fcgi-bin/cgi_music_webreport.fcg?songid=${encodeURIComponent(/^\d+$/.test(sid) ? sid : '0')}&songmid=${encodeURIComponent(mid)}&playtime=${playedSec}&uin=${encodeURIComponent(uin)}&loginUin=${encodeURIComponent(uin)}&g_tk=${gtk}&format=json&platform=yqq.json`;
        await requestText(u, { timeoutMs: 4500, headers: { ...QQ_HEADERS, Cookie: rec.cookie } });
        reported.push('tx');
      } catch (_) {}
    }
    return { ok: reported.length > 0, platforms: reported };
  }

  getCookie(platform) {
    const rec = this.state && this.state.accounts ? this.state.accounts[platform] : null;
    return rec && rec.loggedIn && typeof rec.cookie === 'string' ? rec.cookie : '';
  }

  createAccountResolver() {
    return {
      isLoggedIn: (platform) => {
        const rec = this.state.accounts[platform];
        return Boolean(rec && rec.loggedIn && rec.playbackReady);
      },
      isVip: (platform) => accountEntitledVip(this.state.accounts[platform]),
      vipPlatforms: () => this.getVipPlatforms(),
      resolveNative: (platform, song, quality, opts) => this.resolveNativeUrl(platform, song, quality, opts),
      resolveCrossPlatform: (platforms, song, quality, opts) => this.resolveCrossPlatformUrl(platforms, song, quality, opts),
    };
  }

  dispose() {
    for (const win of this.activeLoginWindows.values()) {
      try { if (win && !win.isDestroyed()) win.close(); } catch (_) {}
    }
    this.activeLoginWindows.clear();
  }
}

module.exports = {
  PlatformAccountsService,
  PLATFORMS,
  PLATFORM_LABELS,
  accountEntitledVip,
  accountEntitledSvip,
  normalizeNeteaseMembership,
  normalizeCookieHeader,
  parseCookieString,
};
