import http from '@ohos.net.http';
import { Song } from '../model/Song';
import { searchKuwo } from './KuwoApi';
import { huaweiMusic } from './HuaweiMusicService';
import { platformAccounts } from './PlatformAccountsService';

// 鸿蒙端 LX 内置源搜索：酷我 / 酷狗 / 网易云 / QQ / 华为音乐（只读元数据）。
// 只做搜索，播放地址仍然只由用户添加的自定义源提供。

export type LxSearchSource = 'all' | 'kw' | 'kg' | 'wy' | 'tx' | 'hw';

export interface LxSearchResult {
  items: Song[];
  total: number;
  warning?: string;
  hasMore?: boolean;
}

interface KgTransParam {
  union_cover?: string;
}

interface KgItem {
  Audioid?: number;
  MixSongID?: string | number;
  FileHash?: string;
  SongName?: string;
  SingerName?: string;
  AlbumName?: string;
  AlbumID?: string;
  Duration?: string;
  HQFileHash?: string;
  SQFileHash?: string;
  ResFileHash?: string;
  SuperFileHash?: string;
  Image?: string;
  trans_param?: KgTransParam;
  Grp?: KgItem[];
}

interface KgData {
  lists?: KgItem[];
  total?: number;
}

interface KgResponse {
  error_code?: number;
  data?: KgData;
}

interface WyArtist {
  name?: string;
}

interface WyAlbum {
  id?: number;
  name?: string;
  picUrl?: string;
}

interface WySong {
  id?: number;
  name?: string;
  artists?: WyArtist[];
  ar?: WyArtist[];
  album?: WyAlbum;
  al?: WyAlbum;
  duration?: number;
  dt?: number;
}

interface WyResult {
  songs?: WySong[];
  songCount?: number;
}

interface WyResponse {
  result?: WyResult;
}

interface TxSinger {
  name?: string;
}

interface TxAlbum {
  name?: string;
  mid?: string;
  pmid?: string;
}

interface TxFile {
  media_mid?: string;
}

interface TxSong {
  id?: number;
  songid?: number;
  mid?: string;
  songmid?: string;
  strMediaMid?: string;
  name?: string;
  songname?: string;
  interval?: number;
  singer?: TxSinger[];
  album?: TxAlbum;
  albummid?: string;
  albumname?: string;
  file?: TxFile;
}

interface TxSongList {
  list?: TxSong[];
  totalnum?: number;
}

interface TxData {
  song?: TxSongList;
  lyric?: TxSongList;
}

interface TxResponse {
  code?: number;
  data?: TxData;
}

interface TxMusicuBody {
  song?: TxSongList;
  lyrics?: TxSongList;
}

interface TxMusicuMeta {
  sum?: number;
}

interface TxMusicuData {
  body?: TxMusicuBody;
  meta?: TxMusicuMeta;
}

interface TxMusicuReq {
  code?: number;
  data?: TxMusicuData;
}

interface TxMusicuResponse {
  req?: TxMusicuReq;
}

interface RankedSong {
  song: Song;
  score: number;
}

interface HttpHeaders {
  'content-type'?: string;
  'User-Agent'?: string;
  Referer?: string;
  Cookie?: string;
}

const SEARCH_UA: string = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

function buildKugouQualitys(entry: KgItem): string[] {
  const qualitys: string[] = ['128k'];
  if (entry.HQFileHash) qualitys.push('320k');
  if (entry.SQFileHash) qualitys.push('flac');
  if (entry.ResFileHash || entry.SuperFileHash) qualitys.push('flac24bit');
  return qualitys;
}

function normalizeCoverUrl(value: string | undefined): string {
  if (!value) return '';
  const secure = value.replace(/^http:/, 'https:');
  return secure.includes('?') ? secure : `${secure}?param=300y300`;
}

function decodeName(value: string | undefined): string {
  if (!value) return '';
  return value
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&apos;/g, "'");
}

function formatSinger(value: string | undefined): string {
  return decodeName(value).replace(/&/g, '、');
}

async function requestText(
  url: string,
  method: http.RequestMethod,
  body: string,
  headers: HttpHeaders
): Promise<string> {
  const client = http.createHttp();
  try {
    const response = await client.request(url, {
      method,
      header: headers,
      extraData: body.length > 0 ? body : undefined,
      connectTimeout: 15000,
      readTimeout: 15000,
    });
    if (response.responseCode !== 200) {
      throw new Error(`HTTP ${response.responseCode}`);
    }
    return response.result as string;
  } finally {
    client.destroy();
  }
}

/** 酷狗：song_search_v2，拍平 Grp 子项并按 Audioid+FileHash 去重。 */
async function searchKugou(keyword: string, page: number, limit: number): Promise<LxSearchResult> {
  const url = `https://songsearch.kugou.com/song_search_v2?platform=AndroidFilter&iscorrection=1&keyword=${encodeURIComponent(keyword)}&hifiquality=1&pagesize=${limit}&PrivilegeFilter=0&page=${page}`;
  const headers: HttpHeaders = { 'User-Agent': 'Mozilla/5.0 LxMine/0.1' };
  const text = await requestText(url, http.RequestMethod.GET, '', headers);
  const payload = JSON.parse(text) as KgResponse;
  if (payload.error_code !== 0) throw new Error('酷狗搜索失败');

  const items: Song[] = [];
  const seen: Set<string> = new Set<string>();
  const push = (entry: KgItem): void => {
    if (!entry.FileHash) return;
    const key = `${entry.Audioid ?? 0}${entry.FileHash}`;
    if (seen.has(key)) return;
    seen.add(key);
    const duration = parseInt(entry.Duration ?? '0');
    const rawImg = entry.Image || entry.trans_param?.union_cover || '';
    const image = rawImg
      ? rawImg.replace('{size}', '400').replace(/^\/\//, 'https://').replace(/^http:/, 'https:')
      : '';
    items.push({
      source: 'kg',
      hash: entry.FileHash,
      hashes: { '128k': entry.FileHash, '320k': entry.HQFileHash ?? '', 'flac': entry.SQFileHash ?? '', 'flac24bit': entry.ResFileHash ?? entry.SuperFileHash ?? '' },
      id: entry.FileHash,
      name: decodeName(entry.SongName),
      singer: formatSinger(entry.SingerName),
      albumName: decodeName(entry.AlbumName),
      albumId: entry.AlbumID ?? '',
      mixSongId: entry.MixSongID !== undefined && entry.MixSongID !== null
        ? String(entry.MixSongID)
        : (entry.Audioid !== undefined && entry.Audioid !== null ? String(entry.Audioid) : ''),
      durationMs: Number.isFinite(duration) ? duration * 1000 : 0,
      qualitys: buildKugouQualitys(entry),
      coverUrl: image,
    });
  };
  for (const raw of payload.data?.lists ?? []) {
    push(raw);
    for (const child of raw.Grp ?? []) push(child);
  }
  const total = payload.data?.total;
  return { items, total: typeof total === 'number' ? total : items.length };
}

/** 网易云：优先 cloudsearch/pc（原生带高清专辑封面 al.picUrl），异常时自动回退 web 搜索。 */
async function searchNetease(keyword: string, page: number, limit: number): Promise<LxSearchResult> {
  const body = `s=${encodeURIComponent(keyword)}&type=1&offset=${(page - 1) * limit}&limit=${limit}&total=true`;
  const headers: HttpHeaders = {
    'content-type': 'application/x-www-form-urlencoded',
    'User-Agent': 'Mozilla/5.0 LxMine/0.1',
    Referer: 'https://music.163.com/',
  };
  let text = '';
  try {
    text = await requestText('https://music.163.com/api/cloudsearch/pc', http.RequestMethod.POST, body, headers);
  } catch (_) {
    text = await requestText('https://music.163.com/api/search/get/web', http.RequestMethod.POST, body, headers);
  }
  const payload = JSON.parse(text) as WyResponse;
  const items: Song[] = [];
  for (const song of payload.result?.songs ?? []) {
    if (song.id === undefined) continue;
    const singers: string[] = [];
    const artistList = song.ar ?? song.artists ?? [];
    for (const artist of artistList) {
      if (artist.name) singers.push(artist.name);
    }
    const album = song.al ?? song.album;
    items.push({
      source: 'wy',
      id: String(song.id),
      name: decodeName(song.name),
      singer: singers.join('、'),
      albumName: decodeName(album?.name),
      albumId: album && album.id !== undefined ? String(album.id) : '',
      durationMs: song.dt ?? song.duration ?? 0,
      qualitys: ['128k', '320k', 'flac'],
      coverUrl: normalizeCoverUrl(album?.picUrl),
    });
  }
  const total = payload.result?.songCount;
  return { items, total: typeof total === 'number' ? total : items.length };
}

function parseJsonOrJsonp<T>(raw: string): T {
  const trimmed = (raw || '').trim();
  const start = trimmed.indexOf('{');
  const end = trimmed.lastIndexOf('}');
  const jsonStr = (start >= 0 && end > start) ? trimmed.slice(start, end + 1) : trimmed;
  return JSON.parse(jsonStr) as T;
}

function shouldAugmentLyricSearch(query: string): boolean {
  const trimmed = (query || '').trim();
  const compact = trimmed.replace(/[\s，。！？、,.!?'"“”‘’()（）\-—_]/g, '');
  return compact.length >= 4 || trimmed.includes(' ');
}

function mergeAndRankWithLyrics(query: string, primary: Song[], lyricHits: Song[]): Song[] {
  if (!lyricHits.length) return primary;
  const qNorm = query.trim().toLowerCase().replace(/\s+/g, '');
  const seen: Set<string> = new Set<string>();
  const combined: RankedSong[] = [];
  const scoreOf = (song: Song, fromLyric: boolean, idx: number): number => {
    const n = (song.name || '').trim().toLowerCase().replace(/\s+/g, '');
    const a = (song.singer || '').trim().toLowerCase().replace(/\s+/g, '');
    let s = 0;
    if (n === qNorm) s += 100;
    else if (n.length > 0 && (n.includes(qNorm) || qNorm.includes(n))) s += 68;
    if (a.length > 0 && qNorm.includes(a)) s += 26;
    if (fromLyric) s += idx < 3 ? (76 - idx * 6) : 42;
    return s - idx;
  };
  for (let i = 0; i < primary.length; i += 1) {
    const song = primary[i];
    const key = `${song.source}:${song.id}`;
    if (!seen.has(key)) {
      seen.add(key);
      combined.push({ song, score: scoreOf(song, false, i) });
    }
  }
  for (let i = 0; i < lyricHits.length; i += 1) {
    const song = lyricHits[i];
    const key = `${song.source}:${song.id}`;
    if (!seen.has(key)) {
      seen.add(key);
      combined.push({ song, score: scoreOf(song, true, i) });
    }
  }
  combined.sort((a: RankedSong, b: RankedSong) => b.score - a.score);
  return combined.map((entry: RankedSong) => entry.song);
}

/** 网易云歌词搜歌（type=1006）：输入一句歌词也能精准找歌。 */
async function searchNeteaseLyrics(keyword: string, page: number, limit: number): Promise<LxSearchResult> {
  const body = `s=${encodeURIComponent(keyword)}&type=1006&offset=${(page - 1) * limit}&limit=${limit}&total=true`;
  const headers: HttpHeaders = {
    'content-type': 'application/x-www-form-urlencoded',
    'User-Agent': SEARCH_UA,
    Referer: 'https://music.163.com/',
  };
  const text = await requestText('https://music.163.com/api/cloudsearch/pc', http.RequestMethod.POST, body, headers);
  const payload = parseJsonOrJsonp<WyResponse>(text);
  const items: Song[] = [];
  for (const song of payload.result?.songs ?? []) {
    if (song.id === undefined) continue;
    const singers: string[] = [];
    const artistList = song.ar ?? song.artists ?? [];
    for (const artist of artistList) {
      if (artist.name) singers.push(artist.name);
    }
    const album = song.al ?? song.album;
    items.push({
      source: 'wy',
      id: String(song.id),
      name: decodeName(song.name),
      singer: singers.join('、'),
      albumName: decodeName(album?.name),
      albumId: album && album.id !== undefined ? String(album.id) : '',
      durationMs: song.dt ?? song.duration ?? 0,
      qualitys: ['128k', '320k', 'flac'],
      coverUrl: normalizeCoverUrl(album?.picUrl),
    });
  }
  const total = payload.result?.songCount;
  return { items, total: typeof total === 'number' ? total : items.length };
}

function mapQQSongs(list: TxSong[] | undefined): Song[] {
  const items: Song[] = [];
  for (const song of list ?? []) {
    const mid = song.mid || song.songmid || '';
    if (!mid) continue;
    const singers: string[] = [];
    for (const artist of song.singer ?? []) {
      if (artist.name) singers.push(artist.name);
    }
    const albumMid = (song.album?.mid && song.album.mid.length > 0)
      ? song.album.mid
      : ((song.album?.pmid && song.album.pmid.length > 0) ? song.album.pmid : (song.albummid ?? ''));
    const albumName = song.album?.name ?? song.albumname ?? '';
    const mediaMid = song.file?.media_mid || song.strMediaMid || mid;
    items.push({
      source: 'tx',
      id: mid,
      name: decodeName(song.name ?? song.songname),
      singer: singers.join('、'),
      albumName: decodeName(albumName),
      albumId: albumMid,
      durationMs: (song.interval ?? 0) * 1000,
      qualitys: ['128k', '320k', 'flac'],
      coverUrl: albumMid.length > 0 ? `https://y.gtimg.cn/music/photo_new/T002R500x500M000${albumMid}.jpg` : '',
      strMediaMid: mediaMid,
      songId: song.id !== undefined ? String(song.id) : (song.songid !== undefined ? String(song.songid) : mid),
    });
  }
  return items;
}

interface TxMusicuComm {
  ct: string;
  cv: string;
  uin: string;
}

interface TxMusicuParam {
  grp: number;
  num_per_page: number;
  page_num: number;
  query: string;
  search_type: number;
}

interface TxMusicuReqPayload {
  method: string;
  module: string;
  param: TxMusicuParam;
}

interface TxMusicuBodyPayload {
  comm: TxMusicuComm;
  req: TxMusicuReqPayload;
}

async function searchQQMusicu(keyword: string, page: number, limit: number, searchType: number): Promise<LxSearchResult | null> {
  const cookie = platformAccounts.getCookie('tx');
  const headers: HttpHeaders = {
    'content-type': 'application/json; charset=utf-8',
    'User-Agent': SEARCH_UA,
    Referer: 'https://y.qq.com/',
  };
  if (cookie) headers.Cookie = cookie;
  const reqObj: TxMusicuBodyPayload = {
    comm: { ct: '19', cv: '1859', uin: '0' },
    req: {
      method: 'DoSearchForQQMusicDesktop',
      module: 'music.search.SearchCgiService',
      param: { grp: 1, num_per_page: limit, page_num: page, query: keyword, search_type: searchType },
    },
  };
  const body = JSON.stringify(reqObj);
  const text = await requestText('https://u.y.qq.com/cgi-bin/musicu.fcg', http.RequestMethod.POST, body, headers);
  const payload = parseJsonOrJsonp<TxMusicuResponse>(text);
  const req = payload.req;
  if (!req || req.code !== 0) return null;
  const list = searchType === 7
    ? (req.data?.body?.lyrics?.list ?? req.data?.body?.song?.list)
    : req.data?.body?.song?.list;
  const items = mapQQSongs(list);
  const total = req.data?.meta?.sum;
  return { items, total: typeof total === 'number' ? total : items.length };
}

/** QQ 音乐：优先 musicu.fcg 与 search_for_qq_cp，失败回退 shc/c.y client_search_cp（兼容 JSONP 去壳）。 */
async function searchQQ(keyword: string, page: number, limit: number): Promise<LxSearchResult> {
  const cookie = platformAccounts.getCookie('tx');
  const headers: HttpHeaders = {
    'User-Agent': SEARCH_UA,
    Referer: 'https://y.qq.com/',
  };
  if (cookie) headers.Cookie = cookie;
  const encoded = encodeURIComponent(keyword);

  let musicu: LxSearchResult | null = null;
  try {
    musicu = await searchQQMusicu(keyword, page, limit, 0);
  } catch (_) {}
  if (musicu && musicu.items.length > 0) return musicu;

  let legacy: LxSearchResult | null = null;
  try {
    const legacyUrl = `https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp?g_tk=5381&uin=0&format=json&inCharset=utf-8&outCharset=utf-8&platform=h5&needNewCode=1&w=${encoded}&zhidaqu=1&catZhida=1&t=0&flag=1&ie=utf-8&sem=1&aggr=0&perpage=${limit}&n=${limit}&p=${page}&new_json=1`;
    const text = await requestText(legacyUrl, http.RequestMethod.GET, '', headers);
    const payload = parseJsonOrJsonp<TxResponse>(text);
    if (payload.code === 0) {
      const items = mapQQSongs(payload.data?.song?.list);
      const total = payload.data?.song?.totalnum;
      legacy = { items, total: typeof total === 'number' ? total : items.length };
    }
  } catch (_) {}
  if (legacy && legacy.items.length > 0) return legacy;

  const params = [
    `w=${encoded}`,
    'format=json',
    'outCharset=utf-8',
    'inCharset=utf8',
    `n=${limit}`,
    `p=${page}`,
    'new_json=1',
    'cr=1',
    't=0',
    'aggr=1',
    'lossless=0',
    'flag_qc=0',
    'g_tk=5381',
  ].join('&');
  let cpHit: LxSearchResult | null = null;
  const cpHosts: string[] = ['https://shc.y.qq.com', 'https://c.y.qq.com'];
  for (let i = 0; i < cpHosts.length; i += 1) {
    try {
      const text = await requestText(`${cpHosts[i]}/soso/fcgi-bin/client_search_cp?${params}`, http.RequestMethod.GET, '', headers);
      const payload = parseJsonOrJsonp<TxResponse>(text);
      if (payload.code === 0) {
        const items = mapQQSongs(payload.data?.song?.list);
        const total = payload.data?.song?.totalnum;
        const hit: LxSearchResult = { items, total: typeof total === 'number' ? total : items.length };
        if (items.length > 0) return hit;
        if (!cpHit) cpHit = hit;
      }
    } catch (_) {}
  }

  if (musicu) return musicu;
  if (legacy) return legacy;
  if (cpHit) return cpHit;
  throw new Error('QQ 音乐搜索暂时不可用');
}

async function searchQQLyrics(keyword: string, page: number, limit: number): Promise<LxSearchResult> {
  try {
    const musicu = await searchQQMusicu(keyword, page, limit, 7);
    if (musicu && musicu.items.length > 0) return musicu;
  } catch (_) {}
  const cookie = platformAccounts.getCookie('tx');
  const headers: HttpHeaders = {
    'User-Agent': SEARCH_UA,
    Referer: 'https://y.qq.com/',
  };
  if (cookie) headers.Cookie = cookie;
  const encoded = encodeURIComponent(keyword);
  const cpHosts: string[] = ['https://shc.y.qq.com', 'https://c.y.qq.com'];
  for (let i = 0; i < cpHosts.length; i += 1) {
    try {
      const url = `${cpHosts[i]}/soso/fcgi-bin/client_search_cp?w=${encoded}&format=json&outCharset=utf-8&inCharset=utf8&n=${limit}&p=${page}&new_json=1&cr=1&t=7&aggr=1&g_tk=5381`;
      const text = await requestText(url, http.RequestMethod.GET, '', headers);
      const payload = parseJsonOrJsonp<TxResponse>(text);
      if (payload.code === 0) {
        const items = mapQQSongs(payload.data?.lyric?.list);
        const total = payload.data?.lyric?.totalnum;
        if (items.length > 0) return { items, total: typeof total === 'number' ? total : items.length };
      }
    } catch (_) {}
  }
  return { items: [], total: 0 };
}

/** 统一入口：按平台分发，首页搜索自动融合歌词搜歌提升精准度。 */
export async function searchLx(
  source: LxSearchSource,
  keyword: string,
  page: number = 1,
  limit: number = 30
): Promise<LxSearchResult> {
  const query = keyword.trim();
  if (!query) return { items: [], total: 0 };
  const wantLyric = page === 1 && shouldAugmentLyricSearch(query);
  if (source === 'all') {
    const sources: LxSearchSource[] = huaweiMusic.isDigestConfigured() ? ['kw', 'kg', 'wy', 'tx', 'hw'] : ['kw', 'kg', 'wy', 'tx'];
    const pages = await Promise.allSettled(sources.map((platform: LxSearchSource) => searchLx(platform, query, page, limit)));
    const items: Song[] = []; let total = 0; let failed = 0;
    const fulfilled: LxSearchResult[] = [];
    for (const result of pages) {
      if (result.status === 'fulfilled') { fulfilled.push(result.value); total += result.value.total; } else failed++;
    }
    if (!fulfilled.length) throw new Error('检索平台暂时不可用，请稍后重试');
    const length = Math.max(...fulfilled.map((result:LxSearchResult)=>result.items.length));
    for (let index = 0; index < length; index++) for (const result of fulfilled) if (result.items[index]) items.push(result.items[index]);
    return { items, total, warning: failed ? `${failed} 个检索平台暂时不可用，已显示其余结果` : '' };
  }
  switch (source) {
    case 'kg':
      return searchKugou(query, page, limit);
    case 'wy': {
      const settled = await Promise.allSettled([
        searchNetease(query, page, limit),
        wantLyric ? searchNeteaseLyrics(query, 1, Math.min(limit, 12)) : Promise.resolve({ items: [], total: 0 } as LxSearchResult),
      ]);
      const base = settled[0].status === 'fulfilled' ? settled[0].value : null;
      const lyric = settled[1].status === 'fulfilled' ? settled[1].value : null;
      if (!base && !lyric) throw new Error('网易云音乐搜索暂时不可用');
      const merged = mergeAndRankWithLyrics(query, base?.items ?? [], lyric?.items ?? []);
      return { items: merged, total: Math.max(base?.total ?? 0, merged.length) };
    }
    case 'tx': {
      const settled = await Promise.allSettled([
        searchQQ(query, page, limit),
        wantLyric ? searchQQLyrics(query, 1, Math.min(limit, 12)) : Promise.resolve({ items: [], total: 0 } as LxSearchResult),
      ]);
      const base = settled[0].status === 'fulfilled' ? settled[0].value : null;
      const lyric = settled[1].status === 'fulfilled' ? settled[1].value : null;
      if (!base && !lyric) throw new Error('QQ 音乐搜索暂时不可用');
      const merged = mergeAndRankWithLyrics(query, base?.items ?? [], lyric?.items ?? []);
      return { items: merged, total: Math.max(base?.total ?? 0, merged.length) };
    }
    case 'hw':
      return huaweiMusic.searchSongs(query, page, limit);
    default:
      return searchKuwo(query, page, limit);
  }
}

/** One search action automatically enumerates every accessible provider page. */
export async function searchAllLx(
  source: LxSearchSource,
  keyword: string,
  onProgress: (items: Song[], total: number) => void = () => {},
  cancelled: () => boolean = () => false
): Promise<LxSearchResult> {
  const sources: LxSearchSource[] = source === 'all'
    ? (huaweiMusic.isDigestConfigured() ? ['kw', 'kg', 'wy', 'tx', 'hw'] : ['kw', 'kg', 'wy', 'tx'])
    : [source];
  const items: Song[] = [];
  const totals: number[] = sources.map(() => 0);
  const pending = await Promise.allSettled(sources.map(async (platform: LxSearchSource, index: number) => {
    const seen: Set<string> = new Set<string>();
    let page = 1, warning = '';
    for (;;) {
      if (cancelled()) break;
      let result: LxSearchResult;
      try {
        result = await searchLx(platform, keyword, page, 50);
      } catch (error) {
        if (!seen.size) throw new Error((error as Error).message);
        warning = '网络中断，已保留获取的结果，请重新搜索重试';
        break;
      }
      if (cancelled()) break;
      totals[index] = Math.max(totals[index], result.total);
      let added = 0;
      for (const item of result.items) {
        const key = `${item.source}:${item.id}`;
        if (seen.has(key)) continue;
        seen.add(key);
        items.push(item);
        added++;
      }
      onProgress(items.slice(), totals.reduce((sum: number, value: number) => sum + value, 0));
      if (!result.items.length || !added) {
        if (page * 50 < totals[index]) warning = '平台已停止返回新结果，已显示全部可获取结果';
        break;
      }
      if (result.hasMore === false) break;
      if (totals[index] > result.items.length && page * 50 >= totals[index]) break;
      if (totals[index] <= result.items.length && result.items.length < 50) break;
      page++;
    }
    return warning;
  }));
  const warnings: string[] = [];
  let failed = 0;
  for (const result of pending) {
    if (result.status === 'rejected') failed++;
    else if (result.value) warnings.push(result.value);
  }
  if (failed === sources.length) throw new Error('检索平台暂时不可用，请稍后重试');
  if (failed) warnings.push(`${failed} 个平台暂时不可用`);
  return { items, total: totals.reduce((sum: number, value: number) => sum + value, 0), warning: warnings.join('；') };
}
