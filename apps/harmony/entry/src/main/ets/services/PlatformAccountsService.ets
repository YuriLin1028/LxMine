import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { buffer } from '@kit.ArkTS';
import { Song } from '../model/Song';
import { AccountPlaybackResolver, RacePlaybackHit, isValidRaceHit, normalizeAccountPlatform } from './PlaybackRacer';
import { huaweiMusic } from './HuaweiMusicService';

export const ACCOUNT_PLATFORMS: string[] = ['tx', 'wy', 'kg', 'kw'];

export interface PlatformSyncOptions {
  syncFavorites: boolean;
  syncPlaylists: boolean;
  syncRecent: boolean;
  autoSyncOnLogin: boolean;
}

export interface PlatformAccountRecord {
  provider: string;
  name: string;
  loggedIn: boolean;
  hasCookie: boolean;
  userId: string;
  nickname: string;
  avatar: string;
  vipLevel: string;
  isVip: boolean;
  isSvip: boolean;
  vipType: number;
  membershipKnown: boolean;
  membershipVerified: boolean;
  vipLabel: string;
  expiresAt: number;
  playbackReady: boolean;
  syncedLists: number;
  syncedTracks: number;
  lastSyncAt: number;
  lastCheckedAt: number;
  lastError: string;
  syncOptions: PlatformSyncOptions;
}

export interface PlatformAccountsSettings {
  accountVipPriority: boolean;
  mergeFavorites: boolean;
  mergeRecent: boolean;
}

export interface PlatformAccountsSnapshot {
  settings: PlatformAccountsSettings;
  wy: PlatformAccountRecord;
  tx: PlatformAccountRecord;
  kg: PlatformAccountRecord;
  kw: PlatformAccountRecord;
  hasAnyLoggedIn: boolean;
  vipPlatforms: string[];
}

export interface AccountSyncedPlaylist {
  portableId: string;
  name: string;
  coverUrl: string;
  tracks: Song[];
}

export interface AccountSyncOutcome {
  account: PlatformAccountRecord;
  playlists: AccountSyncedPlaylist[];
  favorites: Song[];
  recent: Song[];
}

export interface BidirectionalFavOutcome {
  added: boolean;
  cloudSynced: boolean;
  note: string;
}

export interface BidirectionalCreatePlaylistOutcome {
  playlist: AccountSyncedPlaylist | null;
  cloudSynced: boolean;
  note: string;
}

export interface BidirectionalCloudOutcome {
  cloudSynced: boolean;
  note: string;
}

export interface NeteaseQrSession {
  key: string;
  url: string;
}

export interface NeteaseQrCheckResult {
  code: number;
  status: string; // 'waiting' | 'scanned' | 'confirmed' | 'expired'
  nickname: string;
  message: string;
}

interface HttpResp {
  statusCode: number;
  text: string;
  headers: Record<string, Object>;
}

interface PersistedAccountEntry {
  cookie: string;
  record: PlatformAccountRecord;
  favorites: Song[];
  recent?: Song[];
}

interface PersistedStore {
  version: number;
  settings: PlatformAccountsSettings;
  wy: PersistedAccountEntry;
  tx: PersistedAccountEntry;
  kg: PersistedAccountEntry;
  kw?: PersistedAccountEntry;
}

interface CachedUrlEntry {
  hit: RacePlaybackHit;
  expiresAt: number;
}

interface NeteaseQualitySpec {
  key: string;
  level: string;
  vipOnly: boolean;
  svipOnly: boolean;
}

interface QqQualitySpec {
  key: string;
  prefix: string;
  ext: string;
  vipOnly: boolean;
}

const PREF_NAME: string = 'lxmine_platform_accounts_v1';
const PREF_KEY: string = 'store_json';
const CHROME_UA: string = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';
const EAPI_KEY: string = 'e82ckenh8dichen8';
const KUGOU_H5_SALT: string = 'NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt';
const KUGOU_SIGN_KEY_SALT: string = '57ae12eb6890223e355ccfcb74edf70d';
const PREVIEW_URL_RE: RegExp = /(?:free_?trial|try_?listen|audition|shiting|\/yp\/p_\d+_\d+\/|preview_?(?:30|45|60)|(?:30|45|60)s_?trial|trial_?play|\/trial\/|[?&](?:free|try|trial|preview)=1(?:&|$))/i;

const NETEASE_QUALITIES: NeteaseQualitySpec[] = [
  { key: 'jymaster', level: 'jymaster', vipOnly: true, svipOnly: true },
  { key: 'sky', level: 'sky', vipOnly: true, svipOnly: true },
  { key: 'jyeffect', level: 'jyeffect', vipOnly: true, svipOnly: false },
  { key: 'flac24bit', level: 'hires', vipOnly: true, svipOnly: false },
  { key: 'flac', level: 'lossless', vipOnly: true, svipOnly: false },
  { key: '320k', level: 'exhigh', vipOnly: false, svipOnly: false },
  { key: '128k', level: 'standard', vipOnly: false, svipOnly: false },
];

const QQ_QUALITIES: QqQualitySpec[] = [
  { key: 'master', prefix: 'AI00', ext: '.flac', vipOnly: true },
  { key: 'flac24bit', prefix: 'RS01', ext: '.flac', vipOnly: true },
  { key: 'flac', prefix: 'F000', ext: '.flac', vipOnly: true },
  { key: '320k', prefix: 'M800', ext: '.mp3', vipOnly: true },
  { key: '128k', prefix: 'M500', ext: '.mp3', vipOnly: false },
  { key: '128k', prefix: 'C400', ext: '.m4a', vipOnly: false },
];

function computeKuwoSecret(cookieVal: string, keyName: string = 'Hm_Iuvt_cdb524f42f23cer9b268564v7y735ewrq2324'): string {
  const val = (cookieVal || '').trim();
  const key = (keyName || '').trim();
  if (!val || !key) return '';
  let t = '';
  for (let i = 0; i < key.length; i++) t += String(key.charCodeAt(i));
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
  for (let i = 0; i < val.length; i++) {
    const h = val.charCodeAt(i) ^ Math.floor((state / c) * 255);
    out += h < 16 ? `0${h.toString(16)}` : h.toString(16);
    state = (o * state + l) % c;
  }
  let ds = d.toString(16);
  while (ds.length < 8) ds = `0${ds}`;
  return out + ds;
}

export function defaultPlatformSyncOptions(): PlatformSyncOptions {
  return {
    syncFavorites: true,
    syncPlaylists: true,
    syncRecent: true,
    autoSyncOnLogin: true,
  };
}

function cloneSyncOptions(opts?: Partial<PlatformSyncOptions>): PlatformSyncOptions {
  return {
    syncFavorites: opts ? opts.syncFavorites !== false : true,
    syncPlaylists: opts ? opts.syncPlaylists !== false : true,
    syncRecent: opts ? opts.syncRecent !== false : true,
    autoSyncOnLogin: opts ? opts.autoSyncOnLogin !== false : true,
  };
}

export function platformDisplayName(platform: string): string {
  if (platform === 'hw') return '华为音乐';
  if (platform === 'tx') return 'QQ 音乐';
  if (platform === 'wy') return '网易云音乐';
  if (platform === 'kg') return '酷狗音乐';
  if (platform === 'kw') return '酷我音乐';
  return platform;
}

export function defaultPlatformAccount(provider: string): PlatformAccountRecord {
  return {
    provider,
    name: platformDisplayName(provider),
    loggedIn: false,
    hasCookie: false,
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
    syncOptions: defaultPlatformSyncOptions(),
  };
}

export function defaultPlatformAccountsSnapshot(): PlatformAccountsSnapshot {
  return {
    settings: { accountVipPriority: true, mergeFavorites: false, mergeRecent: false },
    wy: defaultPlatformAccount('wy'),
    tx: defaultPlatformAccount('tx'),
    kg: defaultPlatformAccount('kg'),
    kw: defaultPlatformAccount('kw'),
    hasAnyLoggedIn: false,
    vipPlatforms: [],
  };
}

function cloneRecord(rec: PlatformAccountRecord, hasCookie: boolean): PlatformAccountRecord {
  return {
    provider: rec.provider,
    name: rec.name,
    loggedIn: rec.loggedIn,
    hasCookie,
    userId: rec.userId,
    nickname: rec.nickname,
    avatar: rec.avatar,
    vipLevel: rec.vipLevel,
    isVip: rec.isVip,
    isSvip: rec.isSvip,
    vipType: rec.vipType,
    membershipKnown: rec.membershipKnown,
    membershipVerified: rec.membershipVerified,
    vipLabel: rec.vipLabel,
    expiresAt: rec.expiresAt,
    playbackReady: rec.playbackReady,
    syncedLists: rec.syncedLists,
    syncedTracks: rec.syncedTracks,
    lastSyncAt: rec.lastSyncAt,
    lastCheckedAt: rec.lastCheckedAt,
    lastError: rec.lastError,
    syncOptions: cloneSyncOptions(rec.syncOptions),
  };
}

export function parseCookieHeader(raw: string): Record<string, string> {
  const out: Record<string, string> = {};
  const lines = (raw || '').split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const parts = lines[i].split(';');
    for (let j = 0; j < parts.length; j++) {
      const part = parts[j];
      const idx = part.indexOf('=');
      if (idx <= 0) continue;
      const k = part.slice(0, idx).trim();
      const v = part.slice(idx + 1).trim();
      const low = k.toLowerCase();
      if (!k || !v) continue;
      if (low === 'path' || low === 'domain' || low === 'expires' || low === 'max-age' || low === 'samesite' || low === 'secure' || low === 'httponly') continue;
      out[k] = v;
    }
  }
  return out;
}

export function normalizeCookieHeader(raw: string): string {
  const map = parseCookieHeader(raw);
  const keys = Object.keys(map);
  const pairs: string[] = [];
  for (let i = 0; i < keys.length; i++) {
    pairs.push(`${keys[i]}=${map[keys[i]]}`);
  }
  return pairs.join('; ');
}

export function qqUinFromMap(map: Record<string, string>): string {
  const raw = map['uin'] || map['p_uin'] || map['o_uin'] || map['wxuin'] || map['euin'] || '';
  return raw.replace(/^[oO]0*/, '').replace(/\D/g, '');
}

export function qqPlaybackKeyFromMap(map: Record<string, string>): string {
  return (map['qm_keyst'] || map['qqmusic_key'] || '').trim();
}

export function qqMusicKeyFromMap(map: Record<string, string>): string {
  return (map['qm_keyst'] || map['qqmusic_key'] || map['p_skey'] || map['skey'] || '').trim();
}

export function kugouUserIdFromMap(map: Record<string, string>): string {
  return (map['userid'] || map['KugooID'] || map['kugoo_id'] || '').replace(/\D/g, '');
}

export function kugouTokenFromMap(map: Record<string, string>): string {
  return (map['token'] || map['t'] || '').trim();
}

export function kuwoUserIdFromMap(map: Record<string, string>): string {
  return (map['userid'] || map['uid'] || map['userId'] || map['KW_UID'] || '').replace(/\D/g, '');
}

export function kuwoTokenFromMap(map: Record<string, string>): string {
  return (map['websid'] || map['sid'] || map['token'] || map['kw_token'] || map['Secret'] || map['Hm_token'] || '').trim();
}

export function qqGtk(key: string): number {
  let hash = 5381;
  for (let i = 0; i < key.length; i++) {
    hash += (hash << 5) + key.charCodeAt(i);
    hash = hash & 0x7fffffff;
  }
  return hash & 0x7fffffff;
}

export function isAccountEntitledVip(rec: PlatformAccountRecord, now: number = Date.now()): boolean {
  if (!rec.loggedIn || !rec.playbackReady) return false;
  if (!rec.membershipVerified || !rec.isVip) return false;
  if (rec.expiresAt > 0 && rec.expiresAt <= now) return false;
  return true;
}

export function isAccountEntitledSvip(rec: PlatformAccountRecord, now: number = Date.now()): boolean {
  return isAccountEntitledVip(rec, now) && rec.isSvip;
}

function bytesToHex(bytes: Uint8Array, upper: boolean = false): string {
  const chars = upper ? '0123456789ABCDEF' : '0123456789abcdef';
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    const b = bytes[i];
    out += chars.charAt((b >> 4) & 0x0f) + chars.charAt(b & 0x0f);
  }
  return out;
}

async function md5Hex(text: string): Promise<string> {
  const md = cryptoFramework.createMd('MD5');
  const raw = new Uint8Array(buffer.from(text, 'utf-8').buffer);
  await md.update({ data: raw });
  const digest = await md.digest();
  return bytesToHex(digest.data, false);
}

async function eapiEncryptHex(apiPath: string, payloadJson: string): Promise<string> {
  const digest = await md5Hex(`nobody${apiPath}use${payloadJson}md5forencrypt`);
  const plain = `${apiPath}-36cd479b6b5-${payloadJson}-36cd479b6b5-${digest}`;
  const keyBytes = new Uint8Array(buffer.from(EAPI_KEY, 'utf-8').buffer);
  const symGen = cryptoFramework.createSymKeyGenerator('AES128');
  const symKey = await symGen.convertKey({ data: keyBytes });
  const cipher = cryptoFramework.createCipher('AES128|ECB|PKCS7');
  await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, null);
  const inputBytes = new Uint8Array(buffer.from(plain, 'utf-8').buffer);
  const encrypted = await cipher.doFinal({ data: inputBytes });
  return bytesToHex(encrypted.data, true);
}

function asObj(val: Object | undefined | null): Record<string, Object> | null {
  if (!val || typeof val !== 'object' || Array.isArray(val)) return null;
  return val as Record<string, Object>;
}

function asArr(val: Object | undefined | null): Object[] {
  return Array.isArray(val) ? (val as Object[]) : [];
}

function asStr(val: Object | undefined | null): string {
  if (val === undefined || val === null) return '';
  return String(val);
}

function asNum(val: Object | undefined | null): number {
  if (val === undefined || val === null) return 0;
  const n = Number(val);
  return Number.isFinite(n) ? n : 0;
}

function parseJsonObject(text: string): Record<string, Object> {
  try {
    const trimmed = (text || '').trim().replace(/^[a-zA-Z0-9_$]+\(([\s\S]*)\)\s*;?$/, '$1');
    const parsed: Object = JSON.parse(trimmed);
    const obj = asObj(parsed);
    return obj ?? {};
  } catch (_) {
    return {};
  }
}

export function evaluateNeteaseMembershipObj(
  profile: Record<string, Object> | null,
  account: Record<string, Object> | null,
  vipJson: Record<string, Object> | null,
  now: number = Date.now()
): PlatformAccountRecord {
  const vipData = (vipJson && asObj(vipJson['data'])) || vipJson;
  const hasVipData = vipData !== null && Object.keys(vipData).length > 0;
  const checkPkg = (pkg: Record<string, Object> | null): [boolean, number] => {
    if (!pkg) return [false, 0];
    const exp = asNum(pkg['expireTime']) || asNum(pkg['expire_time']);
    if (exp > 0 && exp <= now) return [false, exp];
    const lvl = asNum(pkg['vipLevel']) || asNum(pkg['vipCode']);
    const active = lvl > 0 || exp > now;
    return [active, active ? exp : 0];
  };
  const redplus = checkPkg(vipData ? (asObj(vipData['redplus']) || asObj(vipData['redPlus'])) : null);
  const assoc = checkPkg(vipData ? asObj(vipData['associator']) : null);
  const pkg = checkPkg(vipData ? (asObj(vipData['musicPackage']) || asObj(vipData['music_package'])) : null);
  const vipType = (profile ? asNum(profile['vipType']) : 0) || (account ? asNum(account['vipType']) : 0);
  const isSvip = redplus[0];
  const isVip = isSvip || assoc[0] || pkg[0] || (!hasVipData && vipType >= 10);
  const exp = Math.max(redplus[1], assoc[1], pkg[1], 0);
  const rec = defaultPlatformAccount('wy');
  rec.vipType = vipType;
  rec.vipLevel = isSvip ? 'svip' : (isVip ? 'vip' : 'none');
  rec.isVip = isVip;
  rec.isSvip = isSvip;
  rec.expiresAt = exp;
  rec.membershipKnown = true;
  rec.membershipVerified = hasVipData || (profile !== null && asNum(profile['userId']) > 0);
  rec.vipLabel = isSvip ? '黑胶 SVIP' : (isVip ? '黑胶 VIP' : '普通账号');
  return rec;
}

export function evaluateQQVipObj(
  vipNode: Record<string, Object> | null,
  uin: string,
  playbackReady: boolean,
  now: number = Date.now()
): PlatformAccountRecord {
  const rec = defaultPlatformAccount('tx');
  if (!vipNode || !Object.keys(vipNode).length) {
    rec.vipLabel = '待同步';
    return rec;
  }
  const dataObj = asObj(vipNode['data']) || vipNode;
  const mapObj = asObj(dataObj['map_uin_vip']) || asObj(dataObj['uin_vip_map']) || asObj(dataObj['vip_info']);
  const obj = (mapObj && (asObj(mapObj[uin]) || asObj(mapObj[`o${uin}`]))) || dataObj;
  const parseExp = (raw: Object | undefined): number => {
    const n = asNum(raw);
    if (n <= 0) return 0;
    const ms = n < 10000000000 ? n * 1000 : n;
    return ms >= 946684800000 ? ms : 0;
  };
  const vipExp = Math.max(parseExp(obj['vip_end_time']), parseExp(obj['greenvip_end_time']), parseExp(obj['musicvip_end_time']), parseExp(obj['end_time']));
  const svipExp = Math.max(parseExp(obj['svip_end_time']), parseExp(obj['super_end_time']), parseExp(obj['luxury_vip_end_time']));
  const svipFlag = asNum(obj['is_super_vip']) > 0 || asNum(obj['iSuperVip']) > 0 || asNum(obj['iNewSuperVip']) > 0 || asNum(obj['svip']) > 0 || obj['isSvip'] === true;
  const vipFlag = svipFlag || asNum(obj['is_vip']) > 0 || asNum(obj['iVipFlag']) > 0 || asNum(obj['iNewVip']) > 0 || asNum(obj['vip']) > 0 || asNum(obj['greenvip']) > 0 || obj['isVip'] === true;
  const hasKnown = obj['is_vip'] !== undefined || obj['iVipFlag'] !== undefined || obj['iNewVip'] !== undefined || obj['vip'] !== undefined || obj['is_super_vip'] !== undefined || obj['iSuperVip'] !== undefined || obj['greenvip'] !== undefined;
  const svipValid = svipFlag && playbackReady && (svipExp <= 0 || svipExp > now);
  const vipValid = (vipFlag || svipFlag) && playbackReady && (vipExp <= 0 || vipExp > now);
  rec.vipLevel = svipValid ? 'svip' : (vipValid ? 'vip' : 'none');
  rec.isVip = vipValid;
  rec.isSvip = svipValid;
  rec.expiresAt = Math.max(svipExp, vipExp);
  rec.membershipKnown = hasKnown;
  rec.membershipVerified = hasKnown;
  rec.vipLabel = svipValid ? '豪华绿钻' : (vipValid ? '绿钻会员' : (hasKnown ? '普通账号' : '待同步'));
  return rec;
}

export function evaluateKugouRoleObj(
  json: Record<string, Object> | null,
  playbackReady: boolean,
  now: number = Date.now()
): PlatformAccountRecord {
  const rec = defaultPlatformAccount('kg');
  const data = json ? asObj(json['data']) : null;
  if (!data) {
    rec.vipLabel = '待同步';
    return rec;
  }
  const hasRole = data['role'] !== undefined || data['user_type'] !== undefined || data['is_vip'] !== undefined || data['vip_type'] !== undefined;
  if (!hasRole) {
    rec.vipLabel = '待同步';
    return rec;
  }
  const role = data['role'] !== undefined ? asNum(data['role']) : asNum(data['user_type']);
  const rawExp = asNum(data['vip_end_time']) || asNum(data['end_time']);
  const exp = rawExp > 0 && rawExp < 10000000000 ? rawExp * 1000 : rawExp;
  const expCurrent = exp <= 0 || exp > now;
  const isSvip = playbackReady && expCurrent && (role === 6 || role === 11 || role === 13 || data['is_svip'] === true);
  const isVip = playbackReady && expCurrent && (isSvip || role === 1 || role === 2 || data['is_vip'] === true || asNum(data['vip_type']) > 0);
  rec.vipLevel = isSvip ? 'svip' : (isVip ? 'vip' : 'none');
  rec.isVip = isVip;
  rec.isSvip = isSvip;
  rec.expiresAt = isVip ? exp : 0;
  rec.membershipKnown = true;
  rec.membershipVerified = true;
  rec.vipLabel = isSvip ? '酷狗 SVIP' : (isVip ? '酷狗 VIP' : '普通账号');
  return rec;
}

class PlatformAccountsService {
  private pref: preferences.Preferences | null = null;
  private settings: PlatformAccountsSettings = { accountVipPriority: true, mergeFavorites: false, mergeRecent: false };
  private cookies: Map<string, string> = new Map<string, string>();
  private records: Map<string, PlatformAccountRecord> = new Map<string, PlatformAccountRecord>();
  private cachedFavorites: Map<string, Song[]> = new Map<string, Song[]>();
  private cachedRecent: Map<string, Song[]> = new Map<string, Song[]>();
  private urlCache: Map<string, CachedUrlEntry> = new Map<string, CachedUrlEntry>();
  private kwHmKey: string = '';
  private kwHmVal: string = '';

  constructor() {
    for (let i = 0; i < ACCOUNT_PLATFORMS.length; i++) {
      const p = ACCOUNT_PLATFORMS[i];
      this.records.set(p, defaultPlatformAccount(p));
      this.cachedFavorites.set(p, []);
      this.cachedRecent.set(p, []);
    }
  }

  async init(context: common.UIAbilityContext): Promise<void> {
    try {
      this.pref = await preferences.getPreferences(context, PREF_NAME);
      const raw = String(await this.pref.get(PREF_KEY, ''));
      if (raw) {
        const parsed: PersistedStore = JSON.parse(raw) as PersistedStore;
        if (parsed && parsed.settings) {
          this.settings = {
            accountVipPriority: parsed.settings.accountVipPriority !== false,
            mergeFavorites: parsed.settings.mergeFavorites === true,
            mergeRecent: parsed.settings.mergeRecent === true,
          };
        }
        this.restoreEntry('wy', parsed.wy);
        this.restoreEntry('tx', parsed.tx);
        this.restoreEntry('kg', parsed.kg);
        this.restoreEntry('kw', parsed.kw);
      }
    } catch (_) {}
  }

  getCookie(platform: string): string {
    const p = (platform || '').toLowerCase();
    const rec = this.records.get(p);
    return rec && rec.loggedIn ? (this.cookies.get(p) ?? '') : '';
  }

  private restoreEntry(p: string, entry: PersistedAccountEntry | undefined): void {
    if (!entry) return;
    if (entry.cookie) this.cookies.set(p, entry.cookie);
    if (entry.record) {
      const merged = cloneRecord(entry.record, Boolean(entry.cookie));
      merged.provider = p;
      merged.name = platformDisplayName(p);
      this.records.set(p, merged);
    }
    if (Array.isArray(entry.favorites)) {
      this.cachedFavorites.set(p, entry.favorites);
    }
    if (Array.isArray(entry.recent)) {
      this.cachedRecent.set(p, entry.recent);
    }
  }

  private save(): void {
    if (!this.pref) return;
    const makeEntry = (p: string): PersistedAccountEntry => ({
      cookie: this.cookies.get(p) ?? '',
      record: this.records.get(p) ?? defaultPlatformAccount(p),
      favorites: this.cachedFavorites.get(p) ?? [],
      recent: this.cachedRecent.get(p) ?? [],
    });
    const store: PersistedStore = {
      version: 2,
      settings: {
        accountVipPriority: this.settings.accountVipPriority,
        mergeFavorites: this.settings.mergeFavorites,
        mergeRecent: this.settings.mergeRecent,
      },
      wy: makeEntry('wy'),
      tx: makeEntry('tx'),
      kg: makeEntry('kg'),
      kw: makeEntry('kw'),
    };
    try {
      this.pref.putSync(PREF_KEY, JSON.stringify(store));
      this.pref.flush().catch(() => {});
    } catch (_) {}
  }

  status(): PlatformAccountsSnapshot {
    const now = Date.now();
    const wy = cloneRecord(this.records.get('wy') ?? defaultPlatformAccount('wy'), Boolean(this.cookies.get('wy')));
    const tx = cloneRecord(this.records.get('tx') ?? defaultPlatformAccount('tx'), Boolean(this.cookies.get('tx')));
    const kg = cloneRecord(this.records.get('kg') ?? defaultPlatformAccount('kg'), Boolean(this.cookies.get('kg')));
    const kw = cloneRecord(this.records.get('kw') ?? defaultPlatformAccount('kw'), Boolean(this.cookies.get('kw')));
    const vipPlatforms: string[] = [];
    if (isAccountEntitledVip(tx, now)) vipPlatforms.push('tx');
    if (isAccountEntitledVip(wy, now)) vipPlatforms.push('wy');
    if (isAccountEntitledVip(kg, now)) vipPlatforms.push('kg');
    if (isAccountEntitledVip(kw, now)) vipPlatforms.push('kw');
    const hasAnyLoggedIn = (wy.loggedIn && wy.playbackReady) || (tx.loggedIn && tx.playbackReady) || (kg.loggedIn && kg.playbackReady) || (kw.loggedIn && kw.playbackReady);
    return {
      settings: {
        accountVipPriority: this.settings.accountVipPriority,
        mergeFavorites: this.settings.mergeFavorites,
        mergeRecent: this.settings.mergeRecent,
      },
      wy,
      tx,
      kg,
      kw,
      hasAnyLoggedIn,
      vipPlatforms,
    };
  }

  hasAnyPlaybackAccount(): boolean {
    if (huaweiMusic.isLoggedIn()) return true;
    for (let i = 0; i < ACCOUNT_PLATFORMS.length; i++) {
      const p = ACCOUNT_PLATFORMS[i];
      const rec = this.records.get(p);
      if (rec && rec.loggedIn && rec.playbackReady && Boolean(this.cookies.get(p))) return true;
    }
    return false;
  }

  cachedFavoritesFor(platform: string): Song[] {
    return (this.cachedFavorites.get(platform) ?? []).slice();
  }

  cachedRecentFor(platform: string): Song[] {
    return (this.cachedRecent.get(platform) ?? []).slice();
  }

  allLoggedInFavorites(): Song[] {
    const seen = new Set<string>();
    const out: Song[] = [];
    for (let i = 0; i < ACCOUNT_PLATFORMS.length; i++) {
      const p = ACCOUNT_PLATFORMS[i];
      const rec = this.records.get(p);
      if (!rec || !rec.loggedIn) continue;
      const list = this.cachedFavorites.get(p) ?? [];
      for (let j = 0; j < list.length; j++) {
        const s = list[j];
        const k = `${s.source}:${s.id}`;
        if (!seen.has(k)) {
          seen.add(k);
          out.push(s);
        }
      }
    }
    return out;
  }

  allLoggedInRecent(): Song[] {
    const seen = new Set<string>();
    const out: Song[] = [];
    for (let i = 0; i < ACCOUNT_PLATFORMS.length; i++) {
      const p = ACCOUNT_PLATFORMS[i];
      const rec = this.records.get(p);
      if (!rec || !rec.loggedIn) continue;
      const list = this.cachedRecent.get(p) ?? [];
      for (let j = 0; j < list.length; j++) {
        const s = list[j];
        const k = `${s.source}:${s.id}`;
        if (!seen.has(k)) {
          seen.add(k);
          out.push(s);
        }
      }
    }
    return out;
  }

  updateSettings(accountVipPriority?: boolean, mergeFavorites?: boolean, mergeRecent?: boolean): PlatformAccountsSnapshot {
    if (accountVipPriority !== undefined) this.settings.accountVipPriority = accountVipPriority;
    if (mergeFavorites !== undefined) this.settings.mergeFavorites = mergeFavorites;
    if (mergeRecent !== undefined) this.settings.mergeRecent = mergeRecent;
    this.save();
    return this.status();
  }

  updateSyncOptions(
    platform: string,
    syncFavorites?: boolean,
    syncPlaylists?: boolean,
    syncRecent?: boolean,
    autoSyncOnLogin?: boolean
  ): PlatformAccountsSnapshot {
    const p = platform.toLowerCase();
    if (ACCOUNT_PLATFORMS.indexOf(p) < 0) return this.status();
    const prev = this.records.get(p) ?? defaultPlatformAccount(p);
    const next = cloneRecord(prev, Boolean(this.cookies.get(p)));
    if (syncFavorites !== undefined) next.syncOptions.syncFavorites = syncFavorites;
    if (syncPlaylists !== undefined) next.syncOptions.syncPlaylists = syncPlaylists;
    if (syncRecent !== undefined) next.syncOptions.syncRecent = syncRecent;
    if (autoSyncOnLogin !== undefined) next.syncOptions.autoSyncOnLogin = autoSyncOnLogin;
    this.records.set(p, next);
    this.save();
    return this.status();
  }

  private async httpRequest(
    url: string,
    method: http.RequestMethod,
    headers: Record<string, string>,
    body?: string,
    timeoutMs: number = 8000
  ): Promise<HttpResp> {
    const client = http.createHttp();
    try {
      const opts: http.HttpRequestOptions = {
        method,
        header: headers,
        connectTimeout: timeoutMs,
        readTimeout: timeoutMs,
        expectDataType: http.HttpDataType.STRING,
      };
      if (body !== undefined) opts.extraData = body;
      const res = await client.request(url, opts);
      const emptyHeaders: Record<string, Object> = {};
      const rawHeaders: Record<string, Object> = (res.header && typeof res.header === 'object') ? (res.header as Record<string, Object>) : emptyHeaders;
      return {
        statusCode: Number(res.responseCode) || 0,
        text: typeof res.result === 'string' ? res.result : String(res.result || ''),
        headers: rawHeaders,
      };
    } finally {
      client.destroy();
    }
  }

  private extractSetCookies(headers: Record<string, Object>): string {
    const keys = Object.keys(headers);
    const pieces: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() !== 'set-cookie') continue;
      const val = headers[keys[i]];
      if (Array.isArray(val)) {
        for (let j = 0; j < val.length; j++) {
          pieces.push(String(val[j]).split(';')[0]);
        }
      } else if (typeof val === 'string') {
        const split = val.split(/,(?=\s*[^;=,\s]+=)/);
        for (let j = 0; j < split.length; j++) {
          pieces.push(split[j].split(';')[0]);
        }
      }
    }
    return normalizeCookieHeader(pieces.join('; '));
  }

  private async neteaseEapiPost(apiPath: string, payloadJson: string, cookie: string = ''): Promise<HttpResp> {
    const url = `https://interface3.music.163.com${apiPath.replace('/api/', '/eapi/')}`;
    const hex = await eapiEncryptHex(apiPath, payloadJson);
    const cookieHeader = cookie ? `os=pc; appver=8.10.90; ${cookie}` : 'os=pc; appver=8.10.90';
    return this.httpRequest(
      url,
      http.RequestMethod.POST,
      {
        'User-Agent': CHROME_UA,
        'Referer': 'https://music.163.com/',
        'Content-Type': 'application/x-www-form-urlencoded',
        'Cookie': cookieHeader,
      },
      `params=${hex}`,
      7000
    );
  }

  async createNeteaseQr(): Promise<NeteaseQrSession> {
    const resp = await this.neteaseEapiPost('/api/login/qrcode/unikey', '{"type":1}');
    const obj = parseJsonObject(resp.text);
    const dataObj = asObj(obj['data']);
    const key = asStr(obj['unikey']) || (dataObj ? asStr(dataObj['unikey']) : '');
    if (!key) throw new Error('获取网易云登录二维码失败');
    return { key, url: `https://music.163.com/login?codekey=${key}` };
  }

  async checkNeteaseQr(key: string): Promise<NeteaseQrCheckResult> {
    const resp = await this.neteaseEapiPost('/api/login/qrcode/client/login', `{"key":${JSON.stringify(key)},"type":1}`);
    const obj = parseJsonObject(resp.text);
    const code = asNum(obj['code']);
    const msg = asStr(obj['message']);
    if (code === 803) {
      const ck = this.extractSetCookies(resp.headers);
      if (!parseCookieHeader(ck)['MUSIC_U']) {
        return { code: 800, status: 'expired', nickname: '', message: '未获取到网易云登录凭证，请重新扫码' };
      }
      const acc = await this.loginWithCookie('wy', ck);
      return { code: 803, status: 'confirmed', nickname: acc.nickname, message: '' };
    }
    if (code === 802) return { code: 802, status: 'scanned', nickname: asStr(obj['nickname']), message: '' };
    if (code === 801) return { code: 801, status: 'waiting', nickname: '', message: '' };
    return { code, status: 'expired', nickname: '', message: msg || '二维码已过期，请刷新' };
  }

  async loginWithCookie(platform: string, rawCookie: string): Promise<PlatformAccountRecord> {
    const p = platform.toLowerCase();
    if (ACCOUNT_PLATFORMS.indexOf(p) < 0) throw new Error('不支持的音乐平台');
    const normalized = normalizeCookieHeader(rawCookie);
    const map = parseCookieHeader(normalized);
    if (p === 'wy' && !map['MUSIC_U']) throw new Error('网易云 Cookie 缺少 MUSIC_U');
    if (p === 'tx' && (!qqUinFromMap(map) || !qqMusicKeyFromMap(map))) throw new Error('QQ 音乐 Cookie 缺少 uin 或 qm_keyst / qqmusic_key');
    if (p === 'kg' && (!kugouUserIdFromMap(map) || !kugouTokenFromMap(map))) throw new Error('酷狗 Cookie 缺少 userid 或 token');
    if (p === 'kw' && !kuwoUserIdFromMap(map) && !kuwoTokenFromMap(map)) throw new Error('酷我 Cookie 缺少 userid / websid / kw_token');
    this.cookies.set(p, normalized);
    this.urlCache.clear();
    return this.refreshAccount(p);
  }

  logout(platform: string): PlatformAccountsSnapshot {
    const p = platform.toLowerCase();
    if (ACCOUNT_PLATFORMS.indexOf(p) < 0) return this.status();
    const prevOpts = cloneSyncOptions(this.records.get(p)?.syncOptions);
    const fresh = defaultPlatformAccount(p);
    fresh.syncOptions = prevOpts;
    this.cookies.delete(p);
    this.records.set(p, fresh);
    this.cachedFavorites.set(p, []);
    this.cachedRecent.set(p, []);
    this.urlCache.clear();
    this.save();
    return this.status();
  }

  async refreshAccount(platform: string): Promise<PlatformAccountRecord> {
    const p = platform.toLowerCase();
    const rawCookie = this.cookies.get(p) ?? '';
    if (!rawCookie) {
      const prevOpts = cloneSyncOptions(this.records.get(p)?.syncOptions);
      const empty = defaultPlatformAccount(p);
      empty.syncOptions = prevOpts;
      this.records.set(p, empty);
      this.save();
      return empty;
    }
    const prev = this.records.get(p) ?? defaultPlatformAccount(p);
    let next = cloneRecord(prev, true);
    try {
      if (p === 'wy') next = await this.refreshNetease(rawCookie, prev);
      else if (p === 'tx') next = await this.refreshQQ(rawCookie, prev);
      else if (p === 'kg') next = await this.refreshKugou(rawCookie, prev);
      else if (p === 'kw') next = await this.refreshKuwo(rawCookie, prev);
      next.lastCheckedAt = Date.now();
      next.lastError = '';
    } catch (e) {
      next.lastError = ((e as Error).message || '刷新失败').slice(0, 140);
    }
    this.records.set(p, next);
    this.save();
    return next;
  }

  private async refreshNetease(cookie: string, prev: PlatformAccountRecord): Promise<PlatformAccountRecord> {
    const accResp = await this.neteaseEapiPost('/api/nuser/account/get', '{}', cookie);
    const accObj = parseJsonObject(accResp.text);
    const profile = asObj(accObj['profile']);
    const account = asObj(accObj['account']);
    const uid = (profile ? asNum(profile['userId']) : 0) || (account ? asNum(account['id']) : 0);
    const out = cloneRecord(prev, true);
    if (uid <= 0) {
      out.loggedIn = false;
      out.playbackReady = false;
      out.isVip = false;
      out.isSvip = false;
      out.vipLevel = 'none';
      out.membershipVerified = false;
      out.vipLabel = '登录已过期';
      return out;
    }
    let vipObj: Record<string, Object> | null = null;
    try {
      const vipResp = await this.neteaseEapiPost('/api/music-vip-membership/front/vip/info', '{}', cookie);
      vipObj = parseJsonObject(vipResp.text);
    } catch (_) {}
    const mem = evaluateNeteaseMembershipObj(profile, account, vipObj);
    out.loggedIn = true;
    out.playbackReady = Boolean(parseCookieHeader(cookie)['MUSIC_U']);
    out.userId = String(uid);
    out.nickname = (profile ? asStr(profile['nickname']) : '') || '网易云用户';
    out.avatar = profile ? asStr(profile['avatarUrl']) : '';
    out.vipType = mem.vipType;
    out.vipLevel = mem.vipLevel;
    out.isVip = mem.isVip;
    out.isSvip = mem.isSvip;
    out.expiresAt = mem.expiresAt;
    out.membershipKnown = mem.membershipKnown;
    out.membershipVerified = mem.membershipVerified;
    out.vipLabel = mem.vipLabel;
    return out;
  }

  private async qqMusicuPost(bodyJson: string, cookie: string): Promise<Record<string, Object>> {
    const resp = await this.httpRequest(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      http.RequestMethod.POST,
      {
        'User-Agent': CHROME_UA,
        'Referer': 'https://y.qq.com/',
        'Origin': 'https://y.qq.com',
        'Content-Type': 'application/json; charset=utf-8',
        'Cookie': cookie,
      },
      bodyJson,
      5500
    );
    return parseJsonObject(resp.text);
  }

  private async refreshQQ(cookie: string, prev: PlatformAccountRecord): Promise<PlatformAccountRecord> {
    const map = parseCookieHeader(cookie);
    const uin = qqUinFromMap(map);
    const playbackKey = qqPlaybackKeyFromMap(map);
    const musicKey = qqMusicKeyFromMap(map);
    const out = cloneRecord(prev, true);
    if (!uin || !musicKey) {
      out.loggedIn = false;
      out.playbackReady = false;
      out.isVip = false;
      out.isSvip = false;
      out.vipLevel = 'none';
      out.membershipVerified = false;
      out.vipLabel = '未登录';
      return out;
    }
    const gtk = qqGtk(playbackKey || musicKey);
    const isWx = Boolean(map['wxuin']) || map['login_type'] === '2' || map['tmeLoginType'] === '1';
    const loginType = isWx ? 1 : 2;
    let nick = `QQ ${uin}`;
    let avatar = '';
    let bestMem = defaultPlatformAccount('tx');
    bestMem.vipLabel = '待同步';
    const consider = (cand: PlatformAccountRecord): void => {
      if (!cand.membershipKnown && !cand.isVip && !cand.isSvip) return;
      const sNew = cand.isSvip ? 4 : (cand.isVip ? 3 : (cand.membershipVerified ? 1 : 0));
      const sCur = bestMem.isSvip ? 4 : (bestMem.isVip ? 3 : (bestMem.membershipVerified ? 1 : 0));
      if (sNew > sCur || (sNew === sCur && cand.expiresAt > bestMem.expiresAt)) {
        bestMem = cand;
      }
    };
    try {
      const profResp = await this.httpRequest(
        `https://c.y.qq.com/rsc/fcgi-bin/fcg_get_profile_homepage.fcg?cid=205360838&userid=${uin}&reqfrom=1&g_tk=${gtk}&loginUin=${uin}&hostUin=0&format=json&platform=yqq.json`,
        http.RequestMethod.GET,
        { 'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/', 'Cookie': cookie },
        undefined,
        5500
      );
      const pObj = parseJsonObject(profResp.text);
      const data = asObj(pObj['data']);
      const creator = data ? asObj(data['creator']) : null;
      if (creator) {
        const n = asStr(creator['nick']);
        const h = asStr(creator['headpic']);
        if (n) nick = n;
        if (h) avatar = h;
        const lv = asObj(creator['lvinfo']) || asObj(creator['vipinfo']) || creator;
        consider(evaluateQQVipObj(lv, uin, Boolean(playbackKey)));
      }
    } catch (_) {}
    try {
      const authstPart = playbackKey ? `,"authst":${JSON.stringify(playbackKey)}` : '';
      const commPart = `{"uin":${JSON.stringify(uin)},"format":"json","ct":24,"cv":0,"g_tk":${gtk},"tmeLoginType":${loginType},"platform":"yqq"${authstPart}}`;
      const body = `{"comm":${commPart},"req_0":{"module":"userInfo.VipQueryServer","method":"SRFVipQuery_V2","param":{"uin_list":[${JSON.stringify(uin)}]}},"req_1":{"module":"music.UserInfo.UserInfoServer","method":"GetUserInfo","param":{"vec_uin":[${JSON.stringify(uin)}]}},"req_2":{"module":"music.vip.VipInfoServer","method":"GetUserVipInfo","param":{"uin":${JSON.stringify(uin)}}},"req_3":{"module":"vipuserinfo.GetVipInfoServer","method":"GetVipInfo","param":{"uin":${JSON.stringify(uin)}}}}`;
      const res = await this.qqMusicuPost(body, cookie);
      const probeKeys: string[] = ['req_0', 'req_1', 'req_2', 'req_3'];
      for (let i = 0; i < probeKeys.length; i++) {
        const node = asObj(res[probeKeys[i]]);
        if (node) consider(evaluateQQVipObj(node, uin, Boolean(playbackKey)));
      }
    } catch (_) {}
    if (!bestMem.isVip) {
      try {
        const vipResp = await this.httpRequest(
          `https://c.y.qq.com/rsc/fcgi-bin/fcg_get_user_vipinfo.fcg?g_tk=${gtk}&loginUin=${uin}&hostUin=0&format=json&inCharset=utf8&outCharset=utf-8&platform=yqq.json`,
          http.RequestMethod.GET,
          { 'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/', 'Cookie': cookie },
          undefined,
          5500
        );
        consider(evaluateQQVipObj(parseJsonObject(vipResp.text), uin, Boolean(playbackKey)));
      } catch (_) {}
    }
    out.loggedIn = true;
    out.playbackReady = Boolean(playbackKey);
    out.userId = uin;
    out.nickname = nick;
    out.avatar = avatar;
    out.vipLevel = bestMem.vipLevel;
    out.isVip = bestMem.isVip;
    out.isSvip = bestMem.isSvip;
    out.expiresAt = bestMem.expiresAt;
    out.membershipKnown = bestMem.membershipKnown;
    out.membershipVerified = bestMem.membershipVerified;
    out.vipLabel = bestMem.vipLabel;
    return out;
  }

  private async refreshKuwo(cookie: string, prev: PlatformAccountRecord): Promise<PlatformAccountRecord> {
    const map = parseCookieHeader(cookie);
    const uid = kuwoUserIdFromMap(map);
    const token = kuwoTokenFromMap(map);
    const out = cloneRecord(prev, true);
    if (!uid && !token) {
      out.loggedIn = false;
      out.playbackReady = false;
      out.isVip = false;
      out.isSvip = false;
      out.vipLevel = 'none';
      out.membershipVerified = false;
      out.vipLabel = '未登录';
      return out;
    }
    let nick = uid ? `酷我用户 ${uid}` : '酷我用户';
    let avatar = '';
    let isVip = false;
    let isSvip = false;
    let expiresAt = 0;
    let verified = false;
    const csrf = map['kw_token'] || map['Secret'] || token;
    try {
      const resp = await this.httpRequest(
        `https://www.kuwo.cn/api/www/user/userInfo?uid=${uid}`,
        http.RequestMethod.GET,
        { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kuwo.cn/', 'csrf': csrf, 'Cookie': cookie },
        undefined,
        5500
      );
      const data = asObj(parseJsonObject(resp.text)['data']);
      if (data && Object.keys(data).length > 0) {
        const n = asStr(data['nickname']) || asStr(data['uname']) || asStr(data['name']);
        if (n) nick = n;
        const pic = asStr(data['headImg']) || asStr(data['avatar']);
        if (pic) avatar = pic;
        const vipLv = asNum(data['vipLevel']) || asNum(data['vip_level']) || asNum(data['isVip']);
        const svipFlag = asNum(data['isSvip']) > 0 || asNum(data['svip']) > 0 || vipLv >= 2;
        const vipFlag = svipFlag || vipLv > 0 || data['isVip'] === true;
        const expRaw = asNum(data['vipExpireTime']) || asNum(data['expireTime']);
        expiresAt = expRaw > 0 && expRaw < 10000000000 ? expRaw * 1000 : expRaw;
        const expOk = expiresAt <= 0 || expiresAt > Date.now();
        isSvip = svipFlag && expOk;
        isVip = vipFlag && expOk;
        verified = true;
      }
    } catch (_) {}
    out.loggedIn = true;
    out.playbackReady = Boolean(uid || token);
    out.userId = uid || 'kw';
    out.nickname = nick;
    out.avatar = avatar;
    out.vipLevel = isSvip ? 'svip' : (isVip ? 'vip' : 'none');
    out.isVip = isVip;
    out.isSvip = isSvip;
    out.expiresAt = isVip ? expiresAt : 0;
    out.membershipKnown = verified;
    out.membershipVerified = verified;
    out.vipLabel = isSvip ? '酷我 SVIP' : (isVip ? '酷我 VIP' : (verified ? '普通账号' : '已登录'));
    return out;
  }

  private async refreshKugou(cookie: string, prev: PlatformAccountRecord): Promise<PlatformAccountRecord> {
    const map = parseCookieHeader(cookie);
    const uid = kugouUserIdFromMap(map);
    const token = kugouTokenFromMap(map);
    const out = cloneRecord(prev, true);
    if (!uid) {
      out.loggedIn = false;
      out.playbackReady = false;
      out.isVip = false;
      out.isSvip = false;
      out.vipLevel = 'none';
      out.membershipVerified = false;
      out.vipLabel = '未登录';
      return out;
    }
    const playbackReady = Boolean(token);
    let roleObj: Record<string, Object> | null = null;
    try {
      const resp = await this.httpRequest(
        'https://vip.kugou.com/recharge/roleinfo',
        http.RequestMethod.GET,
        { 'User-Agent': CHROME_UA, 'Referer': 'https://vip.kugou.com/', 'Cookie': cookie },
        undefined,
        5500
      );
      roleObj = parseJsonObject(resp.text);
    } catch (_) {}
    const mem = evaluateKugouRoleObj(roleObj, playbackReady);
    let nick = `酷狗用户 ${uid}`;
    const kgRaw = map['KuGoo'] || '';
    const nickMatch = /NickName=([^&;]+)/.exec(kgRaw);
    if (nickMatch && nickMatch[1]) {
      try { nick = decodeURIComponent(nickMatch[1]); } catch (_) { nick = nickMatch[1]; }
    }
    out.loggedIn = true;
    out.playbackReady = playbackReady;
    out.userId = uid;
    out.nickname = nick;
    out.vipLevel = mem.vipLevel;
    out.isVip = mem.isVip;
    out.isSvip = mem.isSvip;
    out.expiresAt = mem.expiresAt;
    out.membershipKnown = mem.membershipKnown;
    out.membershipVerified = mem.membershipVerified;
    out.vipLabel = mem.vipLabel;
    return out;
  }

  async syncAccount(platform: string): Promise<AccountSyncOutcome> {
    const p = platform.toLowerCase();
    const rec = await this.refreshAccount(p);
    if (!rec.loggedIn) throw new Error(`${platformDisplayName(p)}登录态已失效，请重新登录`);
    const cookie = this.cookies.get(p) ?? '';
    const playlists: AccountSyncedPlaylist[] = [];
    let favorites: Song[] = [];
    let recent: Song[] = [];
    const opts = rec.syncOptions;

    if (p === 'wy') {
      if (opts.syncFavorites || opts.syncPlaylists) {
        const plResp = await this.neteaseEapiPost('/api/user/playlist', `{"uid":${JSON.stringify(rec.userId)},"limit":40,"offset":0,"includeVideo":true}`, cookie);
        const plObj = parseJsonObject(plResp.text);
        const arr = asArr(plObj['playlist']);
        const maxPl = Math.min(arr.length, 25);
        for (let i = 0; i < maxPl; i++) {
          const pl = asObj(arr[i]);
          if (!pl) continue;
          const pid = String(asNum(pl['id']) || '');
          if (!pid || pid === '0') continue;
          const isSpecialFav = asNum(pl['specialType']) === 5;
          if (isSpecialFav && !opts.syncFavorites) continue;
          if (!isSpecialFav && !opts.syncPlaylists) continue;
          const songs = await this.fetchNeteasePlaylistTracks(pid, cookie);
          if (isSpecialFav) {
            favorites = songs;
          } else {
            const creator = asObj(pl['creator']);
            const cid = creator ? String(asNum(creator['userId']) || '') : '';
            const kindTag = (!cid || cid === rec.userId) ? 'owned' : 'saved';
            if (songs.length > 0 || kindTag === 'owned') {
              playlists.push({
                portableId: `wy:${kindTag}:${pid}`,
                name: asStr(pl['name']) || '网易云歌单',
                coverUrl: asStr(pl['coverImgUrl']),
                tracks: songs,
              });
            }
          }
        }
      }
      if (opts.syncRecent) {
        try {
          const rResp = await this.neteaseEapiPost('/api/play-record/song/list', '{"limit":100}', cookie);
          const rData = asObj(parseJsonObject(rResp.text)['data']);
          const rArr = rData ? asArr(rData['list']) : [];
          for (let i = 0; i < rArr.length; i++) {
            const wrap = asObj(rArr[i]);
            const s = wrap ? asObj(wrap['data']) : null;
            if (!s) continue;
            const id = String(asNum(s['id']) || '');
            const name = asStr(s['name']).trim();
            if (!id || id === '0' || !name) continue;
            const ars = asArr(s['ar']);
            const sNames: string[] = [];
            for (let j = 0; j < ars.length; j++) {
              const ao = asObj(ars[j]);
              if (ao && asStr(ao['name'])) sNames.push(asStr(ao['name']).trim());
            }
            const al = asObj(s['al']);
            recent.push({
              id, name, singer: sNames.join(' / '), albumName: al ? asStr(al['name']) : '',
              albumId: al ? String(asNum(al['id']) || '') : '',
              coverUrl: al ? asStr(al['picUrl']) : '', durationMs: asNum(s['dt']),
              qualitys: ['128k', '320k', 'flac'], source: 'wy', songId: id,
            });
          }
          if (recent.length === 0 && rec.userId) {
            const rResp2 = await this.neteaseEapiPost('/api/v1/play/record', `{"uid":${JSON.stringify(rec.userId)},"type":0}`, cookie);
            const rObj2 = parseJsonObject(rResp2.text);
            const arr2 = asArr(rObj2['allData']).length > 0 ? asArr(rObj2['allData']) : asArr(rObj2['weekData']);
            for (let i = 0; i < arr2.length; i++) {
              const wrap = asObj(arr2[i]);
              const s = wrap ? asObj(wrap['song']) : null;
              if (!s) continue;
              const id = String(asNum(s['id']) || '');
              const name = asStr(s['name']).trim();
              if (!id || id === '0' || !name) continue;
              const ars = asArr(s['ar']);
              const sNames: string[] = [];
              for (let j = 0; j < ars.length; j++) {
                const ao = asObj(ars[j]);
                if (ao && asStr(ao['name'])) sNames.push(asStr(ao['name']).trim());
              }
              const al = asObj(s['al']);
              recent.push({
                id, name, singer: sNames.join(' / '), albumName: al ? asStr(al['name']) : '',
                albumId: al ? String(asNum(al['id']) || '') : '',
                coverUrl: al ? asStr(al['picUrl']) : '', durationMs: asNum(s['dt']),
                qualitys: ['128k', '320k', 'flac'], source: 'wy', songId: id,
              });
            }
          }
        } catch (_) {}
      }
    } else if (p === 'tx') {
      const uin = rec.userId;
      const map = parseCookieHeader(cookie);
      const gtk = qqGtk(qqMusicKeyFromMap(map));
      if (opts.syncFavorites) {
        try {
          const likedBody = `{"comm":{"uin":${JSON.stringify(uin)},"ct":24,"cv":0,"g_tk":${gtk}},"req_0":{"module":"music.srfDissInfo.DissInfo","method":"CgiGetDiss","param":{"disstid":0,"dirid":201,"tag":1,"song_begin":0,"song_num":1000,"userinfo":1,"orderlist":1}}}`;
          const likedRes = await this.qqMusicuPost(likedBody, cookie);
          const r0 = asObj(likedRes['req_0']);
          const d0 = r0 ? asObj(r0['data']) : null;
          favorites = this.parseQQSongs(d0 ? asArr(d0['songlist']) : []);
        } catch (_) {}
      }
      if (opts.syncPlaylists) {
        try {
          const seenTids = new Set<string>();
          let arr: Object[] = [];
          try {
            const createdResp = await this.httpRequest(
              `https://c.y.qq.com/rsc/fcgi-bin/fcg_user_created_diss?hostUin=0&hostuin=${uin}&sin=0&size=30&g_tk=${gtk}&loginUin=${uin}&format=json&platform=yqq.json`,
              http.RequestMethod.GET,
              { 'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/portal/profile.html', 'Cookie': cookie },
              undefined,
              7000
            );
            const cObj = parseJsonObject(createdResp.text);
            const cData = asObj(cObj['data']);
            arr = cData ? asArr(cData['disslist']) : [];
          } catch (_) {}
          if (arr.length === 0 && uin) {
            try {
              const fbBody = `{"comm":{"uin":${JSON.stringify(uin)},"ct":24,"cv":0,"g_tk":${gtk}},"req_0":{"module":"music.musicasset.PlaylistBaseRead","method":"GetPlaylistByUin","param":{"uin":${JSON.stringify(uin)}}}}`;
              const fbRes = await this.qqMusicuPost(fbBody, cookie);
              const r0 = asObj(fbRes['req_0']);
              const d0 = r0 ? asObj(r0['data']) : null;
              arr = d0 ? asArr(d0['v_playlist']) : [];
            } catch (_) {}
          }
          const maxPl = Math.min(arr.length, 30);
          for (let i = 0; i < maxPl; i++) {
            const pl = asObj(arr[i]);
            if (!pl) continue;
            const dirid = asNum(pl['dirid']);
            if (dirid === 201) continue;
            const tid = asStr(pl['tid']) || asStr(pl['dissid']);
            if (!tid || tid === '0' || seenTids.has(tid)) continue;
            seenTids.add(tid);
            const tracks = await this.fetchQQPlaylistTracks(tid, uin, cookie);
            playlists.push({
              portableId: dirid > 0 ? `tx:owned:${tid}:${dirid}` : `tx:owned:${tid}`,
              name: asStr(pl['diss_name']) || asStr(pl['name']) || 'QQ 音乐歌单',
              coverUrl: asStr(pl['diss_cover']) || asStr(pl['picUrl']),
              tracks,
            });
          }
          try {
            const colResp = await this.httpRequest(
              `https://c.y.qq.com/fav/fcgi-bin/fcg_get_profile_order_asset.fcg?format=json&inCharset=utf8&outCharset=utf-8&cid=205360956&userid=${uin}&reqtype=3&sin=0&ein=30`,
              http.RequestMethod.GET,
              { 'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/', 'Cookie': cookie },
              undefined,
              7000
            );
            const colObj = parseJsonObject(colResp.text);
            const colData = asObj(colObj['data']);
            const colArr = colData ? asArr(colData['cdlist']) : [];
            const maxCol = Math.min(colArr.length, 25);
            for (let i = 0; i < maxCol; i++) {
              const pl = asObj(colArr[i]);
              if (!pl) continue;
              const tid = asStr(pl['dissid']) || asStr(pl['tid']);
              if (!tid || tid === '0' || seenTids.has(tid)) continue;
              seenTids.add(tid);
              const tracks = await this.fetchQQPlaylistTracks(tid, uin, cookie);
              if (tracks.length > 0) {
                playlists.push({
                  portableId: `tx:saved:${tid}`,
                  name: asStr(pl['dissname']) || asStr(pl['diss_name']) || 'QQ 音乐收藏歌单',
                  coverUrl: asStr(pl['logo']) || asStr(pl['diss_cover']),
                  tracks,
                });
              }
            }
          } catch (_) {}
        } catch (_) {}
      }
    } else if (p === 'kg') {
      const map = parseCookieHeader(cookie);
      const uid = kugouUserIdFromMap(map);
      const token = kugouTokenFromMap(map);
      if (uid && token && (opts.syncFavorites || opts.syncPlaylists)) {
        try {
          const resp = await this.httpRequest(
            `https://gateway.kugou.com/v7/get_all_list?userid=${uid}&token=${encodeURIComponent(token)}&appid=1005&clientver=20489&page=1&pagesize=30`,
            http.RequestMethod.GET,
            { 'User-Agent': CHROME_UA, 'x-router': 'cloudlist.service.kugou.com', 'Cookie': cookie },
            undefined,
            7000
          );
          const obj = parseJsonObject(resp.text);
          const data = asObj(obj['data']);
          const arr = data ? asArr(data['info']) : [];
          const maxPl = Math.min(arr.length, 20);
          for (let i = 0; i < maxPl; i++) {
            const pl = asObj(arr[i]);
            if (!pl) continue;
            const gid = asStr(pl['global_collection_id']);
            const listid = asStr(pl['listid']) || gid;
            if (!gid) continue;
            const name = asStr(pl['name']) || '酷狗歌单';
            const isFav = name.indexOf('我喜欢') >= 0;
            if (isFav && !opts.syncFavorites) continue;
            if (!isFav && !opts.syncPlaylists) continue;
            const tracks = await this.fetchKugouPlaylistTracks(gid, uid, token, cookie);
            if (isFav) favorites = tracks;
            else {
              playlists.push({
                portableId: `kg:owned:${listid}`,
                name,
                coverUrl: asStr(pl['pic']).replace('{size}', '300'),
                tracks,
              });
            }
          }
        } catch (_) {}
      }
    } else if (p === 'kw') {
      const map = parseCookieHeader(cookie);
      const uid = kuwoUserIdFromMap(map);
      const sid = kuwoTokenFromMap(map);
      if (uid && (opts.syncFavorites || opts.syncPlaylists)) {
        try {
          const resp = await this.httpRequest(
            `https://nplserver.kuwo.cn/pl.svc?op=getlists&uid=${uid}&sid=${encodeURIComponent(sid)}&type=all&pn=0&rn=30&format=json`,
            http.RequestMethod.GET,
            { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kuwo.cn/', 'Cookie': cookie },
            undefined,
            7000
          );
          const root = parseJsonObject(resp.text);
          const arr = asArr(root['lists']).length > 0 ? asArr(root['lists']) : asArr(root['data']);
          const maxPl = Math.min(arr.length, 20);
          for (let i = 0; i < maxPl; i++) {
            const pl = asObj(arr[i]);
            if (!pl) continue;
            const pid = asStr(pl['id']) || asStr(pl['pid']);
            if (!pid) continue;
            const name = asStr(pl['title']) || asStr(pl['name']) || '酷我歌单';
            const isFav = name.indexOf('我喜欢') >= 0 || asStr(pl['type']).toLowerCase() === 'favorite';
            if (isFav && !opts.syncFavorites) continue;
            if (!isFav && !opts.syncPlaylists) continue;
            const tracks = await this.fetchKuwoPlaylistTracks(pid, cookie);
            if (isFav) favorites = tracks;
            else {
              playlists.push({
                portableId: `kw:owned:${pid}`,
                name,
                coverUrl: asStr(pl['pic']),
                tracks,
              });
            }
          }
        } catch (_) {}
      }
    }

    if (opts.syncFavorites) this.cachedFavorites.set(p, favorites);
    if (opts.syncRecent) this.cachedRecent.set(p, recent);
    let totalTracks = favorites.length + recent.length;
    for (let i = 0; i < playlists.length; i++) totalTracks += playlists[i].tracks.length;
    const updated = cloneRecord(rec, true);
    updated.syncedLists = playlists.length + (favorites.length > 0 ? 1 : 0);
    updated.syncedTracks = totalTracks;
    updated.lastSyncAt = Date.now();
    this.records.set(p, updated);
    this.save();
    return { account: updated, playlists, favorites, recent };
  }

  private async fetchKuwoPlaylistTracks(pid: string, cookie: string): Promise<Song[]> {
    try {
      const resp = await this.httpRequest(
        `https://nplserver.kuwo.cn/pl.svc?op=getlistinfo&pid=${pid}&pn=0&rn=1000&encode=utf8&keyset=pl2012&identity=kuwo&pcmp4=1&vipver=MUSIC_9.1.1.2_BCS2&newver=1`,
        http.RequestMethod.GET,
        { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kuwo.cn/', 'Cookie': cookie },
        undefined,
        7000
      );
      const arr = asArr(parseJsonObject(resp.text)['musiclist']);
      const out: Song[] = [];
      for (let i = 0; i < arr.length; i++) {
        const s = asObj(arr[i]);
        if (!s) continue;
        const id = (asStr(s['id']) || asStr(s['rid'])).replace(/^MUSIC_/, '').trim();
        const name = asStr(s['name']).trim();
        if (!id || !name) continue;
        out.push({
          id,
          name,
          singer: asStr(s['artist']),
          albumName: asStr(s['album']),
          albumId: asStr(s['albumid']),
          coverUrl: asStr(s['pic']),
          durationMs: asNum(s['duration']) * 1000,
          qualitys: ['128k', '320k', 'flac'],
          source: 'kw',
          songId: id,
        });
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  private resolveRemoteTrackId(platform: string, song: Song): string {
    const normSrc = normalizeAccountPlatform(song.source ?? '');
    if (normSrc !== platform) return '';
    if (platform === 'wy' || platform === 'tx') return (song.songId || song.id || '').trim();
    if (platform === 'kg') return (song.hash || song.id || '').trim();
    if (platform === 'kw') return (song.songId || song.id || '').replace(/^MUSIC_/, '').trim();
    return (song.id || '').trim();
  }

  async togglePlatformFavoriteBidirectional(
    platform: string,
    song: Song,
    forceWant?: boolean
  ): Promise<BidirectionalFavOutcome> {
    const p = platform.toLowerCase();
    if (p === 'hw') return huaweiMusic.toggleFavoriteBidirectional(song, forceWant);
    const cur = this.cachedFavorites.get(p) ?? [];
    const sk = `${song.source}:${song.id}`;
    const exists = cur.some((t: Song) => `${t.source}:${t.id}` === sk);
    const want = forceWant !== undefined ? forceWant : !exists;
    const nextList = want
      ? [song, ...cur.filter((t: Song) => `${t.source}:${t.id}` !== sk)]
      : cur.filter((t: Song) => `${t.source}:${t.id}` !== sk);
    this.cachedFavorites.set(p, nextList);
    this.save();

    const cookie = this.cookies.get(p) ?? '';
    const rec = this.records.get(p);
    if (!cookie || !rec || !rec.loggedIn) return { added: want, cloudSynced: false, note: `未登录${platformDisplayName(p)}` };
    const trackId = this.resolveRemoteTrackId(p, song);
    if (!trackId) return { added: want, cloudSynced: false, note: '跨平台曲目已保存到本机，请在对应平台内同步' };

    let ok = false;
    try {
      if (p === 'wy') {
        const res = await this.neteaseEapiPost('/api/radio/like', `{"trackId":${JSON.stringify(trackId)},"like":${want ? 'true' : 'false'}}`, cookie);
        ok = asNum(parseJsonObject(res.text)['code']) === 200;
      } else if (p === 'tx') {
        const map = parseCookieHeader(cookie);
        const uin = qqUinFromMap(map) || rec.userId;
        const gtk = qqGtk(qqMusicKeyFromMap(map));
        const ep = want
          ? 'https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_add2songdir.fcg'
          : 'https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_delbatchsong.fcg';
        const form = `loginUin=${encodeURIComponent(uin)}&hostUin=0&format=json&g_tk=${gtk}&dirid=201&midlist=${encodeURIComponent(song.id)}&typelist=13&formsender=4&source=153&r2=0&r3=1&utf8=1`;
        const res = await this.httpRequest(ep, http.RequestMethod.POST, {
          'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/', 'Content-Type': 'application/x-www-form-urlencoded', 'Cookie': cookie,
        }, form, 6000);
        ok = asNum(parseJsonObject(res.text)['code']) === 0;
      } else if (p === 'kw') {
        const map = parseCookieHeader(cookie);
        const uid = kuwoUserIdFromMap(map);
        const sid = kuwoTokenFromMap(map);
        const op = want ? 'add' : 'del';
        const res = await this.httpRequest(
          `https://nplserver.kuwo.cn/pl.svc?op=${op}&uid=${uid}&sid=${encodeURIComponent(sid)}&type=favorite&mids=${encodeURIComponent(trackId)}`,
          http.RequestMethod.GET,
          { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kuwo.cn/', 'Cookie': cookie },
          undefined,
          6000
        );
        ok = res.statusCode >= 200 && res.statusCode < 300;
      }
    } catch (_) {}
    return { added: want, cloudSynced: ok, note: ok ? '' : '云端同步暂未响应，变更已保存在本机' };
  }

  async createPlatformPlaylistBidirectional(platform: string, name: string): Promise<BidirectionalCreatePlaylistOutcome> {
    const p = platform.toLowerCase();
    const clean = name.trim();
    if (!clean) return { playlist: null, cloudSynced: false, note: '歌单名称不能为空' };
    const cookie = this.cookies.get(p) ?? '';
    const rec = this.records.get(p);
    if (!cookie || !rec || !rec.loggedIn) return { playlist: null, cloudSynced: false, note: `请先登录${platformDisplayName(p)}` };
    let remoteId = '';
    try {
      if (p === 'wy') {
        const res = await this.neteaseEapiPost('/api/playlist/create', `{"name":${JSON.stringify(clean)},"privacy":0}`, cookie);
        const obj = parseJsonObject(res.text);
        const plObj = asObj(obj['playlist']);
        remoteId = String(asNum(obj['id']) || (plObj ? asNum(plObj['id']) : 0) || '');
        if (remoteId === '0') remoteId = '';
      } else if (p === 'tx') {
        const map = parseCookieHeader(cookie);
        const uin = qqUinFromMap(map) || rec.userId;
        const gtk = qqGtk(qqMusicKeyFromMap(map));
        const form = `loginUin=${encodeURIComponent(uin)}&hostUin=0&format=json&g_tk=${gtk}&dirname=${encodeURIComponent(clean)}&formsender=4&utf8=1`;
        const res = await this.httpRequest('https://c.y.qq.com/splcloud/fcgi-bin/create_playlist.fcg', http.RequestMethod.POST, {
          'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/', 'Content-Type': 'application/x-www-form-urlencoded', 'Cookie': cookie,
        }, form, 6000);
        const obj = parseJsonObject(res.text);
        const dirid = asNum(obj['dirid']);
        const tid = asStr(obj['tid']);
        if (tid) remoteId = dirid > 0 ? `${tid}:${dirid}` : tid;
      } else if (p === 'kw') {
        const map = parseCookieHeader(cookie);
        const uid = kuwoUserIdFromMap(map);
        const sid = kuwoTokenFromMap(map);
        const res = await this.httpRequest(
          `https://nplserver.kuwo.cn/pl.svc?op=new&uid=${uid}&sid=${encodeURIComponent(sid)}&name=${encodeURIComponent(clean)}&format=json`,
          http.RequestMethod.GET,
          { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kuwo.cn/', 'Cookie': cookie },
          undefined,
          6000
        );
        const obj = parseJsonObject(res.text);
        remoteId = asStr(obj['id']) || asStr(obj['pid']);
      }
    } catch (_) {}
    const finalId = remoteId || `local-${Date.now()}`;
    return {
      playlist: { portableId: `${p}:owned:${finalId}`, name: clean, coverUrl: '', tracks: [] },
      cloudSynced: remoteId.length > 0,
      note: remoteId.length > 0 ? '' : '已在本机创建，平台云端暂未返回 ID',
    };
  }

  async deletePlatformPlaylistBidirectional(platform: string, remoteId: string): Promise<BidirectionalCloudOutcome> {
    const p = platform.toLowerCase();
    if (!remoteId || remoteId.startsWith('local-')) return { cloudSynced: false, note: '' };
    const cookie = this.cookies.get(p) ?? '';
    const rec = this.records.get(p);
    if (!cookie || !rec || !rec.loggedIn) return { cloudSynced: false, note: '' };
    try {
      if (p === 'wy') {
        const res = await this.neteaseEapiPost('/api/playlist/remove', `{"ids":"[${remoteId}]"}`, cookie);
        return { cloudSynced: asNum(parseJsonObject(res.text)['code']) === 200, note: '' };
      } else if (p === 'tx') {
        const idx = remoteId.indexOf(':');
        const dirid = idx > 0 ? remoteId.slice(idx + 1) : '';
        if (!dirid) return { cloudSynced: false, note: '' };
        const map = parseCookieHeader(cookie);
        const uin = qqUinFromMap(map) || rec.userId;
        const gtk = qqGtk(qqMusicKeyFromMap(map));
        const form = `loginUin=${encodeURIComponent(uin)}&hostUin=0&format=json&g_tk=${gtk}&dirid=${encodeURIComponent(dirid)}&formsender=4`;
        const res = await this.httpRequest('https://c.y.qq.com/splcloud/fcgi-bin/fcg_fav_modsongdir.fcg', http.RequestMethod.POST, {
          'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/', 'Content-Type': 'application/x-www-form-urlencoded', 'Cookie': cookie,
        }, form, 6000);
        return { cloudSynced: asNum(parseJsonObject(res.text)['code']) === 0, note: '' };
      } else if (p === 'kw') {
        const map = parseCookieHeader(cookie);
        const uid = kuwoUserIdFromMap(map);
        const sid = kuwoTokenFromMap(map);
        const res = await this.httpRequest(
          `https://nplserver.kuwo.cn/pl.svc?op=del&uid=${uid}&sid=${encodeURIComponent(sid)}&pid=${encodeURIComponent(remoteId)}&format=json`,
          http.RequestMethod.GET,
          { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kuwo.cn/', 'Cookie': cookie },
          undefined,
          6000
        );
        return { cloudSynced: res.statusCode >= 200 && res.statusCode < 300, note: '' };
      }
    } catch (e) {
      return { cloudSynced: false, note: (e as Error).message || '云端删除未成功' };
    }
    return { cloudSynced: false, note: '' };
  }

  async changePlatformPlaylistSongBidirectional(platform: string, remoteId: string, song: Song, add: boolean): Promise<BidirectionalCloudOutcome> {
    const p = platform.toLowerCase();
    if (!remoteId || remoteId.startsWith('local-')) return { cloudSynced: false, note: '' };
    const cookie = this.cookies.get(p) ?? '';
    const rec = this.records.get(p);
    if (!cookie || !rec || !rec.loggedIn) return { cloudSynced: false, note: '' };
    const trackId = this.resolveRemoteTrackId(p, song);
    if (!trackId) return { cloudSynced: false, note: '跨平台曲目仅同步本机' };
    try {
      if (p === 'wy') {
        const op = add ? 'add' : 'del';
        const res = await this.neteaseEapiPost('/api/playlist/manipulate/tracks', `{"op":${JSON.stringify(op)},"pid":${JSON.stringify(remoteId)},"trackIds":"[${trackId}]","imme":"true"}`, cookie);
        const obj = parseJsonObject(res.text);
        return { cloudSynced: asNum(obj['code']) === 200 || asNum(obj['status']) === 200, note: '' };
      } else if (p === 'tx') {
        const idx = remoteId.indexOf(':');
        const dirid = idx > 0 ? remoteId.slice(idx + 1) : '';
        if (!dirid) return { cloudSynced: false, note: '' };
        const map = parseCookieHeader(cookie);
        const uin = qqUinFromMap(map) || rec.userId;
        const gtk = qqGtk(qqMusicKeyFromMap(map));
        const ep = add
          ? 'https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_add2songdir.fcg'
          : 'https://c.y.qq.com/splcloud/fcgi-bin/fcg_music_delbatchsong.fcg';
        const form = `loginUin=${encodeURIComponent(uin)}&hostUin=0&format=json&g_tk=${gtk}&dirid=${encodeURIComponent(dirid)}&midlist=${encodeURIComponent(song.id)}&typelist=13&formsender=4&utf8=1`;
        const res = await this.httpRequest(ep, http.RequestMethod.POST, {
          'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/', 'Content-Type': 'application/x-www-form-urlencoded', 'Cookie': cookie,
        }, form, 6000);
        return { cloudSynced: asNum(parseJsonObject(res.text)['code']) === 0, note: '' };
      } else if (p === 'kw') {
        const map = parseCookieHeader(cookie);
        const uid = kuwoUserIdFromMap(map);
        const sid = kuwoTokenFromMap(map);
        const op = add ? 'add' : 'del';
        const res = await this.httpRequest(
          `https://nplserver.kuwo.cn/pl.svc?op=${op}&uid=${uid}&sid=${encodeURIComponent(sid)}&pid=${encodeURIComponent(remoteId)}&mids=${encodeURIComponent(trackId)}`,
          http.RequestMethod.GET,
          { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kuwo.cn/', 'Cookie': cookie },
          undefined,
          6000
        );
        return { cloudSynced: res.statusCode >= 200 && res.statusCode < 300, note: '' };
      }
    } catch (e) {
      return { cloudSynced: false, note: (e as Error).message || '云端同步失败' };
    }
    return { cloudSynced: false, note: '' };
  }

  private async fetchNeteasePlaylistTracks(pid: string, cookie: string): Promise<Song[]> {
    try {
      const resp = await this.neteaseEapiPost('/api/v6/playlist/detail', `{"id":${JSON.stringify(pid)},"n":1000,"s":0}`, cookie);
      const obj = parseJsonObject(resp.text);
      const pl = asObj(obj['playlist']);
      const tracks = pl ? asArr(pl['tracks']) : [];
      const out: Song[] = [];
      for (let i = 0; i < tracks.length; i++) {
        const s = asObj(tracks[i]);
        if (!s) continue;
        const id = String(asNum(s['id']) || '');
        const name = asStr(s['name']).trim();
        if (!id || id === '0' || !name) continue;
        const ars = asArr(s['ar']);
        const names: string[] = [];
        for (let j = 0; j < ars.length; j++) {
          const ao = asObj(ars[j]);
          const an = ao ? asStr(ao['name']).trim() : '';
          if (an) names.push(an);
        }
        const al = asObj(s['al']);
        out.push({
          id,
          name,
          singer: names.join(' / '),
          albumName: al ? asStr(al['name']) : '',
          albumId: al ? String(asNum(al['id']) || '') : '',
          coverUrl: al ? asStr(al['picUrl']) : '',
          durationMs: asNum(s['dt']),
          qualitys: ['128k', '320k', 'flac'],
          source: 'wy',
          songId: id,
        });
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  private async fetchQQPlaylistTracks(tid: string, uin: string, cookie: string): Promise<Song[]> {
    try {
      const resp = await this.httpRequest(
        `https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg?type=1&utf8=1&disstid=${tid}&loginUin=${uin}&format=json&platform=yqq.json`,
        http.RequestMethod.GET,
        { 'User-Agent': CHROME_UA, 'Referer': 'https://y.qq.com/n/yqq/playlist', 'Cookie': cookie },
        undefined,
        7000
      );
      const obj = parseJsonObject(resp.text);
      const cdlist = asArr(obj['cdlist']);
      const first = cdlist.length > 0 ? asObj(cdlist[0]) : null;
      return this.parseQQSongs(first ? asArr(first['songlist']) : []);
    } catch (_) {
      return [];
    }
  }

  private parseQQSongs(arr: Object[]): Song[] {
    const out: Song[] = [];
    for (let i = 0; i < arr.length; i++) {
      const raw = asObj(arr[i]);
      if (!raw) continue;
      const t = (raw['mid'] !== undefined || raw['songmid'] !== undefined) ? raw : (asObj(raw['track_info']) || raw);
      const mid = asStr(t['mid']) || asStr(t['songmid']);
      const name = (asStr(t['name']) || asStr(t['songname'])).trim();
      if (!mid || !name) continue;
      const singers = asArr(t['singer']);
      const sNames: string[] = [];
      for (let j = 0; j < singers.length; j++) {
        const so = asObj(singers[j]);
        const sn = so ? asStr(so['name']).trim() : '';
        if (sn) sNames.push(sn);
      }
      const album = asObj(t['album']);
      const albumMid = (album ? asStr(album['mid']) : '') || asStr(t['albummid']);
      const fileObj = asObj(t['file']);
      const mediaMid = (fileObj ? asStr(fileObj['media_mid']) : '') || asStr(t['strMediaMid']) || mid;
      out.push({
        id: mid,
        name,
        singer: sNames.join(' / '),
        albumName: (album ? asStr(album['name']) : '') || asStr(t['albumname']),
        albumId: albumMid,
        coverUrl: albumMid ? `https://y.qq.com/music/photo_new/T002R300x300M000${albumMid}.jpg?max_age=2592000` : '',
        durationMs: asNum(t['interval']) * 1000,
        qualitys: ['128k', '320k', 'flac'],
        source: 'tx',
        strMediaMid: mediaMid,
        songId: asStr(t['id']) || mid,
      });
    }
    return out;
  }

  private async fetchKugouPlaylistTracks(gid: string, uid: string, token: string, cookie: string): Promise<Song[]> {
    try {
      const resp = await this.httpRequest(
        `https://gateway.kugou.com/pubsongs/v2/get_other_list_file_nofilt?global_collection_id=${encodeURIComponent(gid)}&userid=${uid}&token=${encodeURIComponent(token)}&appid=1005&clientver=20489&page=1&pagesize=1000`,
        http.RequestMethod.GET,
        { 'User-Agent': CHROME_UA, 'Cookie': cookie },
        undefined,
        7000
      );
      const obj = parseJsonObject(resp.text);
      const data = asObj(obj['data']);
      const arr = data ? asArr(data['songs']) : [];
      const out: Song[] = [];
      for (let i = 0; i < arr.length; i++) {
        const s = asObj(arr[i]);
        if (!s) continue;
        const hash = asStr(s['hash']);
        const full = asStr(s['name']).trim();
        if (!hash || !full) continue;
        const idx = full.indexOf(' - ');
        const singer = idx > 0 ? full.slice(0, idx).trim() : '';
        const name = idx > 0 ? full.slice(idx + 3).trim() : full;
        const albumInfo = asObj(s['albuminfo']);
        out.push({
          id: hash,
          name,
          singer,
          albumName: albumInfo ? asStr(albumInfo['name']) : '',
          albumId: asStr(s['album_id']),
          coverUrl: asStr(s['cover']).replace('{size}', '300'),
          durationMs: asNum(s['timelen']),
          qualitys: ['128k', '320k', 'flac'],
          source: 'kg',
          hash,
        });
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  private async probeAudioUrl(url: string, expectedDurationMs: number, excludeUrls: string[]): Promise<boolean> {
    if (!url.startsWith('http://') && !url.startsWith('https://')) return false;
    if (excludeUrls.indexOf(url) >= 0) return false;
    if (expectedDurationMs >= 45000 && PREVIEW_URL_RE.test(url)) return false;
    const headers: Record<string, string> = { 'User-Agent': CHROME_UA, 'Range': 'bytes=0-1' };
    const low = url.toLowerCase();
    if (low.indexOf('163.com') >= 0 || low.indexOf('126.net') >= 0) headers['Referer'] = 'https://music.163.com/';
    else if (low.indexOf('qq.com') >= 0 || low.indexOf('qqmusic') >= 0) headers['Referer'] = 'https://y.qq.com/';
    else if (low.indexOf('kugou.com') >= 0) headers['Referer'] = 'https://www.kugou.com/';
    else if (low.indexOf('kuwo.cn') >= 0 || low.indexOf('kwcdn') >= 0) headers['Referer'] = 'https://www.kuwo.cn/';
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
      let respHeaders: Record<string, Object> = {};
      const evaluate = (statusCode: number): boolean => {
        if (statusCode >= 400 && statusCode !== 403 && statusCode !== 405 && statusCode !== 416) return false;
        let ct = '';
        let cr = '';
        let cl = '';
        const hKeys = Object.keys(respHeaders);
        for (let i = 0; i < hKeys.length; i++) {
          const lk = hKeys[i].toLowerCase();
          if (lk === 'content-type') ct = asStr(respHeaders[hKeys[i]]).toLowerCase();
          else if (lk === 'content-range') cr = asStr(respHeaders[hKeys[i]]);
          else if (lk === 'content-length') cl = asStr(respHeaders[hKeys[i]]);
        }
        if (ct && (ct.indexOf('text/html') >= 0 || ct.indexOf('application/json') >= 0 || ct.indexOf('text/plain') >= 0)) return false;
        let total = 0;
        const m = /\/(\d+)\s*$/.exec(cr);
        if (m && m[1]) total = Number(m[1]) || 0;
        else if (statusCode === 200 || statusCode === 0) total = Number(cl) || 0;
        if (total > 0 && total < 24000) return false;
        if (expectedDurationMs >= 45000 && total > 0) {
          const isLossless = low.indexOf('.flac') >= 0 || ct.indexOf('flac') >= 0;
          const minExpected = Math.min(1450000, Math.floor((expectedDurationMs / 1000) * (isLossless ? 11000 : 5200)));
          if (total < minExpected) return false;
        }
        return true;
      };
      client.on('headersReceive', (raw: Object) => {
        if (raw && typeof raw === 'object') respHeaders = raw as Record<string, Object>;
        let ct = '';
        let cl = 0;
        let hasCr = false;
        const hKeys = Object.keys(respHeaders);
        for (let i = 0; i < hKeys.length; i++) {
          const lk = hKeys[i].toLowerCase();
          if (lk === 'content-type') ct = asStr(respHeaders[hKeys[i]]).toLowerCase();
          else if (lk === 'content-length') cl = Number(respHeaders[hKeys[i]]) || 0;
          else if (lk === 'content-range') hasCr = true;
        }
        const badCt = ct.length > 0 && (ct.indexOf('text/html') >= 0 || ct.indexOf('application/json') >= 0 || ct.indexOf('text/plain') >= 0);
        if (badCt) {
          finish(false);
          return;
        }
        // 若服务器忽略 Range 返回整首音频流（>64KB），收到头立即校验并销毁连接，彻底杜绝大文件拖慢
        if (!hasCr && cl > 65536) {
          finish(evaluate(200));
        }
      });
      client.requestInStream(url, {
        method: http.RequestMethod.GET,
        header: headers,
        connectTimeout: 2000,
        readTimeout: 2000,
      }).then((code: number) => {
        finish(evaluate(code));
      }).catch(() => finish(true));
    });
  }

  async resolveNative(
    platform: string,
    song: Song,
    quality: string,
    excludeUrls: string[],
    forceResolve: boolean
  ): Promise<RacePlaybackHit | null> {
    const p = platform.toLowerCase();
    const rec = this.records.get(p);
    const cookie = this.cookies.get(p) ?? '';
    if (!rec || !rec.loggedIn || !rec.playbackReady || !cookie) return null;
    const cacheKey = `${p}:${song.id}:${quality}:${rec.userId}`;
    if (!forceResolve && !excludeUrls.length) {
      const cached = this.urlCache.get(cacheKey);
      if (cached && Date.now() < cached.expiresAt) return cached.hit;
    }
    const isVip = isAccountEntitledVip(rec);
    const isSvip = isAccountEntitledSvip(rec);
    const t0 = Date.now();
    let url = '';
    if (p === 'wy') url = await this.resolveNeteaseUrl(cookie, song, quality, isVip, isSvip, excludeUrls);
    else if (p === 'tx') url = await this.resolveQQUrl(cookie, rec.userId, song, quality, isVip, excludeUrls);
    else if (p === 'kg') url = await this.resolveKugouUrl(cookie, song, quality, isVip, excludeUrls);
    else if (p === 'kw') url = await this.resolveKuwoUrl(cookie, song, quality, isVip, excludeUrls);
    hilog.info(0x0000, 'LxMine', '[OfficialPlay] %{public}s id=%{public}s q=%{public}s vip=%{public}s ok=%{public}s ms=%{public}d', p, song.id, quality, String(isVip), String(url.length > 0), Date.now() - t0);
    if (!url) return null;
    const hit: RacePlaybackHit = {
      url,
      origin: 'account',
      sourceId: `account:${p}`,
      sourceName: isVip ? `${platformDisplayName(p)}会员账号` : `${platformDisplayName(p)}账号`,
      switched: false,
    };
    this.urlCache.set(cacheKey, { hit, expiresAt: Date.now() + 90000 });
    return hit;
  }

  private async resolveNeteaseUrl(
    cookie: string,
    song: Song,
    quality: string,
    isVip: boolean,
    isSvip: boolean,
    excludeUrls: string[]
  ): Promise<string> {
    const id = (song.songId || song.id || '').trim();
    if (!/^\d+$/.test(id)) return '';
    const reqKey = quality === 'hires' ? 'flac24bit' : (quality === 'lossless' ? 'flac' : quality);
    let startIdx = NETEASE_QUALITIES.length - 2;
    for (let i = 0; i < NETEASE_QUALITIES.length; i++) {
      if (NETEASE_QUALITIES[i].key === reqKey || NETEASE_QUALITIES[i].level === reqKey) { startIdx = i; break; }
    }
    for (let i = startIdx; i < NETEASE_QUALITIES.length; i++) {
      const q = NETEASE_QUALITIES[i];
      if (q.svipOnly && !isSvip) continue;
      if (q.vipOnly && !isVip) continue;
      try {
        let entry: Record<string, Object> | null = null;
        let explicitRestricted = false;
        try {
          const resp = await this.neteaseEapiPost('/api/song/enhance/player/url/v1', `{"ids":"[${id}]","level":${JSON.stringify(q.level)},"encodeType":"flac"}`, cookie);
          const obj = parseJsonObject(resp.text);
          const dataArr = asArr(obj['data']);
          entry = dataArr.length > 0 ? asObj(dataArr[0]) : null;
          if (entry !== null) {
            const fee = asNum(entry['fee']);
            const code = asNum(entry['code']);
            const trial = entry['freeTrialInfo'] !== undefined && entry['freeTrialInfo'] !== null;
            if (trial || code === -110 || code === 404 || (!asStr(entry['url']) && !isVip && (fee === 1 || fee === 4))) {
              explicitRestricted = true;
            }
          }
        } catch (_) {}
        if (explicitRestricted) return '';
        const u1 = entry ? asStr(entry['url']) : '';
        if (!u1) {
          const br = q.key === '128k' ? 128000 : (q.key === '320k' ? 320000 : 999000);
          try {
            const resp2 = await this.neteaseEapiPost('/api/song/enhance/player/url', `{"ids":"[${id}]","br":${br}}`, cookie);
            const obj2 = parseJsonObject(resp2.text);
            const dataArr2 = asArr(obj2['data']);
            const alt = dataArr2.length > 0 ? asObj(dataArr2[0]) : null;
            if (alt && alt['freeTrialInfo'] !== undefined && alt['freeTrialInfo'] !== null) return '';
            if (alt && asStr(alt['url'])) entry = alt;
          } catch (_) {}
        }
        if (!entry) continue;
        const u = asStr(entry['url']);
        const trial = entry['freeTrialInfo'] !== undefined && entry['freeTrialInfo'] !== null;
        if (!u || trial) continue;
        if (await this.probeAudioUrl(u, song.durationMs, excludeUrls)) return u;
      } catch (_) {}
    }
    return '';
  }

  private async resolveQQUrl(
    cookie: string,
    userId: string,
    song: Song,
    quality: string,
    isVip: boolean,
    excludeUrls: string[]
  ): Promise<string> {
    const mid = (song.id || '').trim();
    if (!mid) return '';
    const mediaMid = (song.strMediaMid || mid).trim();
    const map = parseCookieHeader(cookie);
    const uin = qqUinFromMap(map) || userId;
    const key = qqPlaybackKeyFromMap(map);
    if (!uin || !key) return '';
    const normQ = quality === 'hires' ? 'flac24bit' : (quality === 'lossless' ? 'flac' : quality);
    let startIdx = QQ_QUALITIES.length - 2;
    for (let i = 0; i < QQ_QUALITIES.length; i++) {
      if (QQ_QUALITIES[i].key === normQ) { startIdx = i; break; }
    }
    const mediaIds: string[] = mediaMid !== mid ? [mediaMid, mid] : [mid];
    const filenames: string[] = [];
    const mids: string[] = [];
    const types: number[] = [];
    for (let m = 0; m < mediaIds.length; m++) {
      for (let i = startIdx; i < QQ_QUALITIES.length; i++) {
        const q = QQ_QUALITIES[i];
        if (q.vipOnly && !isVip) continue;
        filenames.push(`${q.prefix}${mediaIds[m]}${q.ext}`);
        mids.push(mid);
        types.push(0);
      }
    }
    if (!filenames.length) return '';
    const guid = String(10000000 + Math.floor(Math.random() * 90000000));
    const body = `{"comm":{"uin":${JSON.stringify(uin)},"format":"json","ct":19,"cv":0,"authst":${JSON.stringify(key)}},"req_0":{"module":"vkey.GetVkeyServer","method":"CgiGetVkey","param":{"guid":${JSON.stringify(guid)},"songmid":${JSON.stringify(mids)},"songtype":${JSON.stringify(types)},"filename":${JSON.stringify(filenames)},"uin":${JSON.stringify(uin)},"loginflag":1,"platform":"20"}}}`;
    try {
      const json = await this.qqMusicuPost(body, cookie);
      const r0 = asObj(json['req_0']);
      const data = r0 ? asObj(r0['data']) : null;
      const infos = data ? asArr(data['midurlinfo']) : [];
      const rawSips = data ? asArr(data['sip']) : [];
      const sips: string[] = [];
      for (let i = 0; i < rawSips.length; i++) {
        const s = asStr(rawSips[i]);
        if (s.startsWith('http')) sips.push(s);
      }
      if (!sips.length) sips.push('https://ws.stream.qqmusic.qq.com/');
      for (let i = 0; i < infos.length; i++) {
        const info = asObj(infos[i]);
        const purl = info ? asStr(info['purl']) : '';
        if (!purl) continue;
        for (let s = 0; s < Math.min(2, sips.length); s++) {
          const u = `${sips[s]}${purl}`;
          if (await this.probeAudioUrl(u, song.durationMs, excludeUrls)) return u;
        }
      }
    } catch (_) {}
    return '';
  }

  private async resolveKugouUrl(
    cookie: string,
    song: Song,
    quality: string,
    isVip: boolean,
    excludeUrls: string[]
  ): Promise<string> {
    const hashes = song.hashes;
    const hash = ((hashes && hashes[quality]) || song.hash || song.id || '').trim();
    if (!hash) return '';
    const map = parseCookieHeader(cookie);
    const uid = kugouUserIdFromMap(map);
    const token = kugouTokenFromMap(map);
    const mid = map['kg_mid'] || map['mid'] || (await md5Hex(`lxmine-${uid}`));
    const dfid = map['kg_dfid'] || map['dfid'] || '-';
    const albumAudioId = (song.mixSongId && /^\d+$/.test(song.mixSongId.trim())) ? song.mixSongId.trim() : '0';
    if (uid && token) {
      const qParam = !isVip ? '128' : (quality.indexOf('flac') >= 0 ? 'flac' : (quality === '320k' ? '320' : '128'));
      const nowSec = String(Math.floor(Date.now() / 1000));
      const fileHash = hash.toLowerCase();
      const key = await md5Hex(`${fileHash}${KUGOU_SIGN_KEY_SALT}1014${mid}${uid}`);
      const pairs: [string, string][] = [
        ['IsFreePart', isVip ? '0' : '1'],
        ['album_audio_id', albumAudioId],
        ['album_id', song.albumId || '0'],
        ['appid', '1014'],
        ['area_code', '1'],
        ['behavior', 'play'],
        ['cdnBackup', '1'],
        ['clienttime', nowSec],
        ['clientver', '20000'],
        ['cmd', '26'],
        ['dfid', dfid],
        ['hash', fileHash],
        ['key', key],
        ['mid', mid],
        ['module', ''],
        ['pid', '2'],
        ['pidversion', '3001'],
        ['quality', qParam],
        ['srcappid', '2919'],
        ['ssa_flag', 'is_fromtrack'],
        ['token', token],
        ['userid', uid],
        ['uuid', mid],
        ['version', '11430'],
      ];
      let sigBody = KUGOU_H5_SALT;
      const qsParts: string[] = [];
      for (let i = 0; i < pairs.length; i++) {
        sigBody += `${pairs[i][0]}=${pairs[i][1]}`;
        qsParts.push(`${pairs[i][0]}=${encodeURIComponent(pairs[i][1])}`);
      }
      const sig = await md5Hex(sigBody + KUGOU_H5_SALT);
      qsParts.push(`signature=${sig}`);
      try {
        const resp = await this.httpRequest(
          `https://gateway.kugou.com/v5/url?${qsParts.join('&')}`,
          http.RequestMethod.GET,
          { 'User-Agent': CHROME_UA, 'x-router': 'trackercdn.kugou.com', 'Referer': 'https://www.kugou.com/', 'Cookie': cookie },
          undefined,
          4500
        );
        const obj = parseJsonObject(resp.text);
        const data = asObj(obj['data']);
        const isTrial = asNum(obj['is_free_part']) === 1 || (data !== null && asNum(data['is_free_part']) === 1);
        const priv = asNum(obj['privilege']) || (data !== null ? asNum(data['privilege']) : 0);
        const failProc = asNum(obj['fail_process']) || (data !== null ? asNum(data['fail_process']) : 0);
        if (isTrial || (!isVip && (priv >= 8 || failProc === 4))) return '';
        const urls = asArr(obj['url']).concat(asArr(obj['backupUrl']));
        const picked = urls.length > 0 ? asStr(urls[0]) : asStr(obj['url']);
        if (picked.startsWith('http') && (await this.probeAudioUrl(picked, song.durationMs, excludeUrls))) return picked;
      } catch (_) {}
      // 1b) Official H5 signed wwwapi.kugou.com/play/songinfo fallback
      try {
        const webPairs: [string, string][] = [];
        if (albumAudioId !== '0') webPairs.push(['album_audio_id', albumAudioId]);
        webPairs.push(['album_id', song.albumId || '0']);
        webPairs.push(['appid', '1014']);
        webPairs.push(['clienttime', String(Date.now())]);
        webPairs.push(['clientver', '20000']);
        webPairs.push(['dfid', dfid]);
        webPairs.push(['hash', hash]);
        webPairs.push(['mid', mid]);
        webPairs.push(['platid', '4']);
        webPairs.push(['srcappid', '2919']);
        webPairs.push(['token', token]);
        webPairs.push(['userid', uid]);
        webPairs.push(['uuid', mid]);
        webPairs.sort((a: [string, string], b: [string, string]) => (a[0] < b[0] ? -1 : (a[0] > b[0] ? 1 : 0)));
        let wSigBody = KUGOU_H5_SALT;
        const wQs: string[] = [];
        for (let i = 0; i < webPairs.length; i++) {
          wSigBody += `${webPairs[i][0]}=${webPairs[i][1]}`;
          wQs.push(`${webPairs[i][0]}=${encodeURIComponent(webPairs[i][1])}`);
        }
        wQs.push(`signature=${await md5Hex(wSigBody + KUGOU_H5_SALT)}`);
        const wResp = await this.httpRequest(
          `https://wwwapi.kugou.com/play/songinfo?${wQs.join('&')}`,
          http.RequestMethod.GET,
          { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kugou.com/', 'Cookie': cookie },
          undefined,
          4500
        );
        const wObj = parseJsonObject(wResp.text);
        const wData = asObj(wObj['data']);
        const wTrial = asNum(wObj['is_free_part']) === 1 || (wData !== null && asNum(wData['is_free_part']) === 1);
        if (!wTrial && wData !== null) {
          const wUrl = asStr(wData['play_url']) || asStr(wData['play_backup_url']);
          if (wUrl.startsWith('http') && (await this.probeAudioUrl(wUrl, song.durationMs, excludeUrls))) return wUrl;
        }
      } catch (_) {}
    }
    try {
      const mobKey = await md5Hex(`${hash}kgcloud`);
      const resp = await this.httpRequest(
        `https://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=${hash}&key=${mobKey}&album_id=${song.albumId || '0'}&pid=1&forceDown=0&vip=${isVip ? '1' : '65530'}&userid=${uid}&token=${encodeURIComponent(token)}`,
        http.RequestMethod.GET,
        { 'User-Agent': CHROME_UA, 'Referer': 'https://m.kugou.com/', 'Cookie': cookie },
        undefined,
        4500
      );
      const obj = parseJsonObject(resp.text);
      if (asNum(obj['is_free_part']) !== 1) {
        const u = asStr(obj['url']);
        if (u.startsWith('http') && (await this.probeAudioUrl(u, song.durationMs, excludeUrls))) return u;
      }
    } catch (_) {}
    return '';
  }

  private async resolveKuwoUrl(
    cookie: string,
    song: Song,
    quality: string,
    isVip: boolean,
    excludeUrls: string[]
  ): Promise<string> {
    const rid = (song.songId || song.id || '').replace(/^MUSIC_/, '').trim();
    if (!rid) return '';
    const qLow = quality.toLowerCase();
    const brs: string[] = (isVip && qLow === 'flac24bit')
      ? ['4000kflac', '2000kflac', '320kmp3', '128kmp3']
      : (isVip && qLow.includes('flac'))
        ? ['2000kflac', '320kmp3', '128kmp3']
        : (isVip && qLow === '320k' ? ['320kmp3', '128kmp3'] : ['128kmp3']);
    let effectiveCookie = cookie;
    const map = parseCookieHeader(effectiveCookie);
    let hmKey = '';
    const keys = Object.keys(map);
    for (let k = 0; k < keys.length; k++) {
      if (keys[k].startsWith('Hm_Iuvt_')) { hmKey = keys[k]; break; }
    }
    if (!hmKey) {
      if (this.kwHmKey && this.kwHmVal) {
        hmKey = this.kwHmKey;
        map[hmKey] = this.kwHmVal;
        effectiveCookie = `${effectiveCookie}; ${hmKey}=${this.kwHmVal}`;
      } else {
        try {
          const home = await this.httpRequest(
            'https://www.kuwo.cn/',
            http.RequestMethod.GET,
            { 'User-Agent': CHROME_UA, 'Referer': 'https://www.kuwo.cn/' },
            undefined,
            3200
          );
          const scMap = parseCookieHeader(this.extractSetCookies(home.headers));
          const scKeys = Object.keys(scMap);
          for (let k = 0; k < scKeys.length; k++) {
            if (scKeys[k].startsWith('Hm_Iuvt_') && scMap[scKeys[k]]) {
              hmKey = scKeys[k];
              this.kwHmKey = hmKey;
              this.kwHmVal = scMap[hmKey];
              map[hmKey] = this.kwHmVal;
              effectiveCookie = `${effectiveCookie}; ${hmKey}=${this.kwHmVal}`;
              break;
            }
          }
        } catch (_) {}
      }
    }
    const csrf = map['kw_token'] || '';
    for (let i = 0; i < brs.length; i++) {
      try {
        const secret = hmKey ? computeKuwoSecret(map[hmKey] || '', hmKey) : '';
        const hdrs: Record<string, string> = {
          'User-Agent': CHROME_UA,
          'Referer': 'https://www.kuwo.cn/',
          'Origin': 'https://www.kuwo.cn',
          'Cookie': effectiveCookie,
        };
        if (secret) hdrs['Secret'] = secret;
        if (csrf) hdrs['csrf'] = csrf;
        const resp = await this.httpRequest(
          `https://www.kuwo.cn/api/v1/www/music/playUrl?mid=${encodeURIComponent(rid)}&type=music&httpsStatus=1&br=${brs[i]}`,
          http.RequestMethod.GET,
          hdrs,
          undefined,
          4500
        );
        const respObj = parseJsonObject(resp.text);
        const data = asObj(respObj['data']);
        const u = data ? asStr(data['url']) : '';
        if (!u.startsWith('http')) {
          const msgStr = asStr(respObj['msg']) || asStr(respObj['message']);
          if ((!isVip || brs[i] === '128kmp3') && /收费|付费|会员|版权|下架|vip/i.test(msgStr)) {
            return '';
          }
          continue;
        }
        if (await this.probeAudioUrl(u, song.durationMs, excludeUrls)) return u;
      } catch (_) {}
    }
    try {
      const mResp = await this.httpRequest(
        `https://mobi.kuwo.cn/mobi.s?f=web&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk&from=pc&type=convert_url_with_sign&br=128kmp3&rid=${encodeURIComponent(rid)}`,
        http.RequestMethod.GET,
        { 'User-Agent': 'okhttp/3.10.0', 'Cookie': effectiveCookie },
        undefined,
        3800
      );
      const mData = asObj(parseJsonObject(mResp.text)['data']);
      const u = mData ? asStr(mData['url']) : '';
      const retRid = mData ? asStr(mData['rid']) : '';
      const isErrClip = !mData || asNum(mData['type']) === 1 || asNum(mData['bitrate']) <= 1 ||
        (retRid.length > 0 && retRid !== rid) || /\/kw-er|kw-er\./i.test(u);
      if (!isErrClip && u.startsWith('http') && (await this.probeAudioUrl(u, song.durationMs, excludeUrls))) return u;
    } catch (_) {}
    return '';
  }

  createResolver(
    findCandidates: (song: Song, platforms: string[]) => Promise<Song[]>,
    qualityPrefs?: Record<string, string>
  ): AccountPlaybackResolver {
    const qFor = (platform: string, fallback: string): string => {
      if (qualityPrefs && typeof qualityPrefs[platform] === 'string' && qualityPrefs[platform].trim().length > 0) {
        return qualityPrefs[platform].trim();
      }
      return fallback;
    };
    return {
      isLoggedIn: (platform: string): boolean => {
        if (platform === 'hw') return huaweiMusic.isLoggedIn();
        const r = this.records.get(platform);
        return Boolean(r && r.loggedIn && r.playbackReady && this.cookies.get(platform));
      },
      isVip: (platform: string): boolean => {
        if (platform === 'hw') return huaweiMusic.isVipEntitled();
        const r = this.records.get(platform);
        return r !== undefined && isAccountEntitledVip(r);
      },
      vipPlatforms: (): string[] => {
        const out: string[] = [];
        if (huaweiMusic.isVipEntitled()) out.push('hw');
        const rest = this.status().vipPlatforms;
        for (let i = 0; i < rest.length; i++) out.push(rest[i]);
        return out;
      },
      needsRefresh: (platform: string): boolean => (platform === 'hw' && huaweiMusic.needsSessionRefresh()),
      resolveNative: async (platform: string, song: Song, quality: string, excludeUrls: string[], forceResolve: boolean): Promise<RacePlaybackHit | null> => {
        if (platform === 'hw') {
          const hwHit = await huaweiMusic.resolvePlaybackUrl(song, quality, excludeUrls);
          if (!hwHit) return null;
          return {
            url: hwHit.url,
            origin: 'account',
            sourceId: 'account:hw',
            sourceName: hwHit.isVip ? '华为音乐会员账号' : '华为音乐账号',
            switched: (song.source ?? '').toLowerCase() !== 'hw',
          };
        }
        return this.resolveNative(platform, song, quality, excludeUrls, forceResolve);
      },
      resolveCrossPlatform: async (platforms: string[], song: Song, quality: string, excludeUrls: string[], forceResolve: boolean): Promise<RacePlaybackHit | null> => {
        if (!platforms.length) return null;
        const tasks: Promise<RacePlaybackHit | null>[] = [];
        if (platforms.indexOf('hw') >= 0 && huaweiMusic.isLoggedIn()) {
          tasks.push(huaweiMusic.resolvePlaybackUrl(song, qFor('hw', quality), excludeUrls).then((hwHit) => {
            if (!hwHit) return null;
            const res: RacePlaybackHit = {
              url: hwHit.url,
              origin: 'account',
              sourceId: 'account:hw',
              sourceName: hwHit.isVip ? '华为音乐会员账号' : '华为音乐账号',
              switched: true,
              switchedPlatform: 'hw',
            };
            return res;
          }).catch(() => null));
        }
        const otherPlatforms = platforms.filter((p: string) => p !== 'hw');
        if (otherPlatforms.length > 0) {
          let cands: Song[] = [];
          try { cands = await findCandidates(song, otherPlatforms); } catch (_) {}
          const filtered: Song[] = [];
          for (let i = 0; i < cands.length; i++) {
            const c = cands[i];
            if (song.durationMs > 0 && (c.durationMs <= 0 || Math.abs(c.durationMs - song.durationMs) > 5500)) continue;
            filtered.push(c);
          }
          if (song.durationMs > 0) {
            filtered.sort((a: Song, b: Song) => Math.abs(a.durationMs - song.durationMs) - Math.abs(b.durationMs - song.durationMs));
          }
          const top = filtered.slice(0, 4);
          for (let i = 0; i < top.length; i++) {
            const cand = top[i];
            const candSrc = cand.source ?? '';
            tasks.push(this.resolveNative(candSrc, cand, qFor(candSrc, quality), excludeUrls, forceResolve).then((hit: RacePlaybackHit | null) => {
              if (!hit || !isValidRaceHit(hit)) return null;
              const out: RacePlaybackHit = {
                url: hit.url,
                origin: hit.origin,
                sourceId: hit.sourceId,
                sourceName: hit.sourceName,
                switched: true,
                switchedPlatform: candSrc,
                matchedSong: cand,
              };
              return out;
            }).catch(() => null));
          }
        }
        if (!tasks.length) return null;
        return new Promise<RacePlaybackHit | null>((resolve) => {
          let settled = false;
          let remaining = tasks.length;
          for (let i = 0; i < tasks.length; i++) {
            tasks[i].then((hit: RacePlaybackHit | null) => {
              if (!settled && hit && isValidRaceHit(hit)) {
                settled = true;
                resolve(hit);
                return;
              }
              remaining -= 1;
              if (!settled && remaining <= 0) resolve(null);
            }).catch(() => {
              remaining -= 1;
              if (!settled && remaining <= 0) resolve(null);
            });
          }
        });
      },
    };
  }
}

export const platformAccounts: PlatformAccountsService = new PlatformAccountsService();
