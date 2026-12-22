import { Song } from '../model/Song';
import { normalizeAccountPlatform } from './PlaybackRacer';

export const DEFAULT_PLATFORM_ORDER: string[] = ['hw', 'tx', 'wy', 'kg', 'kw'];

interface VersionRule {
  tag: string;
  re: RegExp;
}

const VERSION_BUCKETS: VersionRule[] = [
  { tag: 'live', re: /\b(?:live|unplugged)\b|现场|演唱会|音乐节|巡演/i },
  { tag: 'inst', re: /\b(?:inst|instrumental|karaoke|off\s*vocal)\b|伴奏|纯音乐|消音|演奏版/i },
  { tag: 'remix', re: /\b(?:dj|remix|mashup|mix)\b|电音|串烧|混音/i },
  { tag: 'cover', re: /\bcover\b|翻唱/i },
  { tag: 'acoustic', re: /\bacoustic\b|吉他版|钢琴版|木吉他/i },
  { tag: 'speed', re: /\b(?:slowed|sped\s*up|nightcore)\b|变速|加速版|降调/i },
  { tag: 'demo', re: /\bdemo\b|小样/i },
];

const BRACKET_RE = /[\(（\[【《「][^\)）\]】》」]*[\)）\]】》」]/g;
const TRAILING_TAG_RE = /\s*[-–—]\s*(?:feat\.?|ft\.?|live|remix|dj|伴奏|纯音乐).*$/i;
const PUNCT_SPACE_RE = /[\s\u3000·•.,!?'"`~@#$%^&*()_+\-=\[\]{}|\\:;<>/?，。！？、；：“”‘’（）【】《》「」『』—…～]+/g;
const ARTIST_SPLIT_RE = /[\/、,&;，；]|(?:\bfeat\.?\b|\bft\.?\b|\s+x\s+|\s*×\s*)/i;

export function buildPlatformOrder(preferredPlatform: string): string[] {
  const pref = normalizeAccountPlatform(preferredPlatform);
  if (!pref) return DEFAULT_PLATFORM_ORDER.slice();
  const out: string[] = [pref];
  for (let i = 0; i < DEFAULT_PLATFORM_ORDER.length; i += 1) {
    if (DEFAULT_PLATFORM_ORDER[i] !== pref) out.push(DEFAULT_PLATFORM_ORDER[i]);
  }
  return out;
}

function stripPunctAndSpace(str: string): string {
  return (str || '').toLowerCase().replace(PUNCT_SPACE_RE, '');
}

export function extractVersionBucket(rawName: string): string {
  const text = rawName || '';
  if (!text) return '';
  const tags: string[] = [];
  for (let i = 0; i < VERSION_BUCKETS.length; i += 1) {
    if (VERSION_BUCKETS[i].re.test(text)) tags.push(VERSION_BUCKETS[i].tag);
  }
  return tags.join('+');
}

export function normalizeDedupeTitle(rawName: string): string {
  const s = (rawName || '').trim();
  if (!s) return '';
  const stripped = s.replace(BRACKET_RE, ' ').replace(TRAILING_TAG_RE, '').trim();
  const base = stripPunctAndSpace(stripped);
  return base || stripPunctAndSpace(s);
}

export function normalizeDedupeArtistTokens(rawSinger: string): string[] {
  const s = (rawSinger || '').trim();
  if (!s || s === '未知歌手' || s.toLowerCase() === 'unknown') return [];
  const rawParts = s.split(ARTIST_SPLIT_RE);
  const seen = new Set<string>();
  const out: string[] = [];
  for (let i = 0; i < rawParts.length; i += 1) {
    const token = stripPunctAndSpace(rawParts[i]);
    if (token.length > 0 && token !== '未知歌手' && token !== 'unknown' && !seen.has(token)) {
      seen.add(token);
      out.push(token);
    }
  }
  out.sort();
  return out;
}

function artistsCompatible(a: string[], b: string[]): boolean {
  if (!a.length || !b.length) return true;
  if (a[0] === b[0]) return true;
  const setB = new Set<string>(b);
  for (let i = 0; i < a.length; i += 1) {
    if (setB.has(a[i])) return true;
  }
  return false;
}

function durationCompatible(durA: number, durB: number): boolean {
  if (durA <= 0 || durB <= 0) return true;
  return Math.abs(durA - durB) <= 12000;
}

function dedupeSongKey(song: Song): string {
  return `${(song.source ?? 'kw').toLowerCase()}:${song.id}`;
}

function cloneSongClean(song: Song): Song {
  return {
    source: song.source,
    hash: song.hash,
    hashes: song.hashes,
    id: song.id,
    name: song.name,
    singer: song.singer,
    albumName: song.albumName,
    albumId: song.albumId,
    durationMs: song.durationMs,
    qualitys: song.qualitys,
    coverUrl: song.coverUrl,
    strMediaMid: song.strMediaMid,
    songId: song.songId,
    mixSongId: song.mixSongId,
  };
}

function scoreSong(
  song: Song,
  preferredPlatform: string,
  order: string[],
  loggedInSet: Set<string>,
  vipSet: Set<string>
): number {
  const plat = normalizeAccountPlatform(song.source ?? '');
  let score = 0;
  if (preferredPlatform.length > 0 && plat === preferredPlatform) score += 10000;
  if (plat.length > 0 && vipSet.has(plat)) score += 3000;
  else if (plat.length > 0 && loggedInSet.has(plat)) score += 1500;
  const idx = plat.length > 0 ? order.indexOf(plat) : -1;
  if (idx >= 0) score += (order.length - idx) * 100;
  if ((song.coverUrl || '').length > 0) score += 20;
  if ((song.durationMs || 0) > 0) score += 10;
  return score;
}

interface DedupeGroup {
  items: Song[];
  artistTokens: string[];
  durationMs: number;
  seenKeys: Set<string>;
}

export function dedupeMergedSongs(
  songs: Song[],
  preferredPlatform: string = '',
  loggedInPlatforms: string[] = [],
  vipPlatforms: string[] = []
): Song[] {
  if (songs.length <= 1) return songs.slice();
  const pref = normalizeAccountPlatform(preferredPlatform);
  const order = buildPlatformOrder(pref);
  const loggedInSet = new Set<string>();
  for (let i = 0; i < loggedInPlatforms.length; i += 1) {
    const p = normalizeAccountPlatform(loggedInPlatforms[i]);
    if (p) loggedInSet.add(p);
  }
  const vipSet = new Set<string>();
  for (let i = 0; i < vipPlatforms.length; i += 1) {
    const p = normalizeAccountPlatform(vipPlatforms[i]);
    if (p) vipSet.add(p);
  }

  const buckets = new Map<string, DedupeGroup[]>();
  const groups: DedupeGroup[] = [];

  for (let i = 0; i < songs.length; i += 1) {
    const item = cloneSongClean(songs[i]);
    const key = dedupeSongKey(item);
    const titleKey = normalizeDedupeTitle(item.name);
    const versionTag = extractVersionBucket(item.name);
    const artistTokens = normalizeDedupeArtistTokens(item.singer);
    const durMs = item.durationMs || 0;

    if (!titleKey) {
      const seenKeys = new Set<string>();
      seenKeys.add(key);
      groups.push({ items: [item], artistTokens, durationMs: durMs, seenKeys });
      continue;
    }

    const bucketKey = `${titleKey}|${versionTag}`;
    let cands = buckets.get(bucketKey);
    if (!cands) {
      cands = [];
      buckets.set(bucketKey, cands);
    }

    let matched: DedupeGroup | null = null;
    for (let j = 0; j < cands.length; j += 1) {
      const grp = cands[j];
      if (artistsCompatible(grp.artistTokens, artistTokens) && durationCompatible(grp.durationMs, durMs)) {
        matched = grp;
        break;
      }
    }

    if (matched !== null) {
      if (!matched.seenKeys.has(key)) {
        matched.seenKeys.add(key);
        matched.items.push(item);
        if (!matched.artistTokens.length && artistTokens.length) matched.artistTokens = artistTokens;
        if (matched.durationMs <= 0 && durMs > 0) matched.durationMs = durMs;
      }
    } else {
      const seenKeys = new Set<string>();
      seenKeys.add(key);
      const grp: DedupeGroup = { items: [item], artistTokens, durationMs: durMs, seenKeys };
      cands.push(grp);
      groups.push(grp);
    }
  }

  const out: Song[] = [];
  for (let g = 0; g < groups.length; g += 1) {
    const grp = groups[g];
    if (grp.items.length === 1) {
      out.push(grp.items[0]);
      continue;
    }
    let bestIdx = 0;
    let bestScore = scoreSong(grp.items[0], pref, order, loggedInSet, vipSet);
    for (let i = 1; i < grp.items.length; i += 1) {
      const sc = scoreSong(grp.items[i], pref, order, loggedInSet, vipSet);
      if (sc > bestScore) {
        bestScore = sc;
        bestIdx = i;
      }
    }
    const winner = cloneSongClean(grp.items[bestIdx]);
    const winnerKey = dedupeSongKey(winner);
    const alts: Song[] = [];
    for (let i = 0; i < grp.items.length; i += 1) {
      if (i === bestIdx) continue;
      const alt = grp.items[i];
      if (!winner.coverUrl && alt.coverUrl) winner.coverUrl = alt.coverUrl;
      if (winner.durationMs <= 0 && alt.durationMs > 0) winner.durationMs = alt.durationMs;
      if (!winner.albumName && alt.albumName) winner.albumName = alt.albumName;
      if (dedupeSongKey(alt) !== winnerKey) alts.push(cloneSongClean(alt));
    }
    if (alts.length > 0) winner.altSongs = alts;
    out.push(winner);
  }
  return out;
}
