import { http } from '@kit.NetworkKit';
import { buffer } from '@kit.ArkTS';
import { Song } from '../model/Song';
import { LyricLine, parseLrc } from './LyricParser';

interface TextLyric { lyric?: string; }
interface WyLyric { lrc?: TextLyric; yrc?: TextLyric; tlyric?: TextLyric; romalrc?: TextLyric; ytlrc?: TextLyric; yromalrc?: TextLyric; }
interface TxLyric { lyric?: string; trans?: string; }
interface KwLine { time: string; lineLyric: string; }
interface KwData { lrclist?: KwLine[]; }
interface KwLyric { data?: KwData; }
interface KgCandidate { id: string; accesskey: string; }
interface KgCandidates { candidates?: KgCandidate[]; }
interface KgLyric { content?: string; }
async function json(url: string, referer: string = ''): Promise<string> {
  const client = http.createHttp();
  try {
    const response = await client.request(url, { method: http.RequestMethod.GET,
      header: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130.0.0.0 Safari/537.36', 'Referer': referer }, connectTimeout: 4000, readTimeout: 4000 });
    if (response.responseCode !== 200) throw new Error('歌词服务暂不可用');
    return response.result as string;
  } finally { client.destroy(); }
}
// 音源未提供歌词时，读取歌曲原平台的公开歌词；不参与播放地址解析。
export interface PublicLyricBundle { lines: LyricLine[]; translation: LyricLine[]; romaji: LyricLine[]; }
export async function publicLyrics(song: Song): Promise<LyricLine[]> { return (await publicLyricBundle(song)).lines; }
export async function publicLyricBundle(song: Song): Promise<PublicLyricBundle> {
  const id = encodeURIComponent(song.id);
  if (song.source === 'wy') {
    let data: WyLyric | null = null;
    try {
      data = JSON.parse(await json(`https://music.163.com/api/song/lyric/v1?id=${id}&lv=0&kv=0&tv=0&rv=0&yv=0&ytv=0&yrv=0`, 'https://music.163.com/')) as WyLyric;
    } catch (_) {
      data = null;
    }
    if (!data || (!data.yrc?.lyric && !data.lrc?.lyric)) {
      data = JSON.parse(await json(`https://music.163.com/api/song/lyric?id=${id}&lv=-1&kv=-1&tv=-1&rv=-1&yv=-1&ytv=-1&yrv=-1`, 'https://music.163.com/')) as WyLyric;
    }
    return { lines: parseLrc(data.yrc?.lyric || data.lrc?.lyric || ''), translation: parseLrc(data.ytlrc?.lyric || data.tlyric?.lyric || ''), romaji: parseLrc(data.yromalrc?.lyric || data.romalrc?.lyric || '') };
  }
  if (song.source === 'tx') {
    const param = /^\d+$/.test(song.id) ? `songid=${id}` : `songmid=${id}`;
    const data = JSON.parse(await json(`https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?${param}&format=json&nobase64=1`, 'https://y.qq.com/')) as TxLyric;
    const lines = parseLrc((data.lyric || '').replace(/&#(\d+);/g, (_value: string, code: string) => String.fromCharCode(Number(code))).replace(/&amp;/g, '&'));
    return { lines, translation: parseLrc((data.trans || '').replace(/&#(\d+);/g, (_value: string, code: string) => String.fromCharCode(Number(code))).replace(/&amp;/g, '&')), romaji: [] };
  }
  if (song.source === 'kg') {
    return await fetchValidatedKugouLyric(song, true);
  }
  if (song.source === 'kw') {
    const data = JSON.parse(await json(`https://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=${id}`, 'https://m.kuwo.cn/')) as KwLyric;
    const lines = (data.data?.lrclist ?? []).map((line: KwLine) => { return { timeMs: Math.round(Number(line.time) * 1000), text: line.lineLyric, words: [] } as LyricLine; });
    return { lines, translation: [], romaji: [] };
  }
  return await fetchValidatedKugouLyric(song, false);
}

interface KgCandidateItem { id: string; accesskey: string; song?: string; singer?: string; duration?: number; score?: number; }

function normCoreLyricTitle(text: string): string {
  return text
    .replace(/\([^)]*\)|（[^）]*）|\[[^\]]*\]|【[^】]*】/g, '')
    .replace(/[\s\-_.,!?;:'"`~·•/|\\]/g, '')
    .toLowerCase();
}

function normArtistList(text: string): string[] {
  return text
    .split(/[、,&/;，+×]/)
    .map((s: string) => s.replace(/[\s\-_.,!?;:'"`~·•/|\\]/g, '').toLowerCase())
    .filter((s: string) => s.length > 0);
}

async function fetchValidatedKugouLyric(song: Song, includeHash: boolean): Promise<PublicLyricBundle> {
  const primaryArtist = (song.singer || '').split(/[、,&/;，]/)[0].trim();
  const kw = [song.name || '', primaryArtist].filter((s: string) => s.length > 0).join(' ').trim();
  const rawHash = (song.hash || (song.source === 'kg' ? song.id : '') || '').trim();
  const validHash = /^[0-9a-f]{32}$/i.test(rawHash) ? rawHash : '';
  if (!kw && !(includeHash && validHash)) return { lines: [], translation: [], romaji: [] };
  const hashParam = (includeHash && validHash) ? `&hash=${encodeURIComponent(validHash)}` : '';
  const search = JSON.parse(await json(`https://lyrics.kugou.com/search?ver=1&man=yes&client=pc&keyword=${encodeURIComponent(kw || song.name)}&duration=${song.durationMs || 0}${hashParam}`)) as KgCandidates;
  const list = (search.candidates ?? []) as KgCandidateItem[];
  if (!list.length) return { lines: [], translation: [], romaji: [] };
  const origCore = normCoreLyricTitle(song.name || '');
  const origArtists = normArtistList(song.singer || '');
  const origDur = song.durationMs || 0;
  const origHasInst = /伴奏|inst\.?\b|instrumental|karaoke|纯音乐/i.test(song.name || '');
  const instRe = /伴奏|inst\.?\b|instrumental|karaoke|卡拉ok/i;
  let best: KgCandidateItem | null = null;
  let bestScore = -1;
  for (let i = 0; i < list.length; i++) {
    const item = list[i];
    if (!item || !item.id || !item.accesskey) continue;
    const cSong = item.song || '';
    const cSinger = item.singer || '';
    if (!origHasInst && instRe.test(cSong)) continue;
    const cCore = normCoreLyricTitle(cSong);
    if (origCore && cCore) {
      const ok = cCore === origCore || (Math.min(origCore.length, cCore.length) >= 4 && (cCore.startsWith(origCore) || origCore.startsWith(cCore)));
      if (!ok) continue;
    } else if (origCore && !cCore && !(includeHash && validHash)) {
      continue;
    }
    const cArtists = normArtistList(cSinger);
    const artistHit = origArtists.length > 0 && cArtists.length > 0 && origArtists.some((a: string) => cArtists.some((b: string) => a === b || (Math.min(a.length, b.length) >= 2 && (a.includes(b) || b.includes(a)))));
    if (origArtists.length > 0) {
      if (!cArtists.length && !(includeHash && validHash)) continue;
      if (cArtists.length > 0 && !artistHit) continue;
    }
    const cDur = Number(item.duration || 0);
    if (origDur > 0 && cDur > 0 && Math.abs(origDur - cDur) > 10000) continue;
    let score = 50;
    if (origCore && cCore === origCore) score += 30;
    if (artistHit) score += 35;
    if (origDur > 0 && cDur > 0) {
      const diff = Math.abs(origDur - cDur);
      if (diff <= 2500) score += 20;
      else if (diff <= 6000) score += 10;
    }
    score += Math.min(12, Math.floor((Number(item.score || 0)) / 10));
    if (score > bestScore) {
      bestScore = score;
      best = item;
    }
  }
  if (!best) return { lines: [], translation: [], romaji: [] };
  const data = JSON.parse(await json(`https://lyrics.kugou.com/download?ver=1&client=pc&id=${encodeURIComponent(best.id)}&accesskey=${encodeURIComponent(best.accesskey)}&fmt=lrc&charset=utf8`)) as KgLyric;
  return { lines: parseLrc(data.content ? buffer.from(data.content, 'base64').toString() : ''), translation: [], romaji: [] };
}
