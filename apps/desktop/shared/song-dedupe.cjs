'use strict';

/**
 * Cross-platform duplicate song merging & winner selection utility.
 * Shared across Desktop (and mirrored identically on Android SongDedupe.kt & HarmonyOS SongDedupe.ets).
 */

const DEFAULT_PLATFORM_ORDER = ['hw', 'tx', 'wy', 'kg', 'kw'];

function normalizePlatformCode(raw) {
  const v = String(raw || '').trim().toLowerCase();
  if (v === 'hw' || v === 'huawei') return 'hw';
  if (v === 'tx' || v === 'qq' || v === 'qqmusic' || v === 'tencent') return 'tx';
  if (v === 'wy' || v === 'netease' || v === 'cloud') return 'wy';
  if (v === 'kg' || v === 'kugou') return 'kg';
  if (v === 'kw' || v === 'kuwo') return 'kw';
  return '';
}

function normalizePreferredPlayPlatform(raw) {
  return normalizePlatformCode(raw);
}

function buildPlatformOrder(preferredPlatform) {
  const pref = normalizePreferredPlayPlatform(preferredPlatform);
  if (!pref) return DEFAULT_PLATFORM_ORDER.slice();
  return [pref, ...DEFAULT_PLATFORM_ORDER.filter((p) => p !== pref)];
}

const VERSION_BUCKETS = [
  ['live', /\b(?:live|unplugged)\b|现场|演唱会|音乐节|巡演/i],
  ['inst', /\b(?:inst|instrumental|karaoke|off\s*vocal)\b|伴奏|纯音乐|消音|演奏版/i],
  ['remix', /\b(?:dj|remix|mashup|mix)\b|电音|串烧|混音/i],
  ['cover', /\bcover\b|翻唱/i],
  ['acoustic', /\bacoustic\b|吉他版|钢琴版|木吉他/i],
  ['speed', /\b(?:slowed|sped\s*up|nightcore)\b|变速|加速版|降调/i],
  ['demo', /\bdemo\b|小样/i],
];

function extractVersionBucket(rawName) {
  const text = String(rawName || '');
  if (!text) return '';
  const tags = [];
  for (const [tag, re] of VERSION_BUCKETS) {
    if (re.test(text)) tags.push(tag);
  }
  return tags.join('+');
}

function stripPunctAndSpace(str) {
  return String(str || '')
    .toLowerCase()
    .replace(/[\s\u3000·•.,!?'"`~@#$%^&*()_+\-=\[\]{}|\\:;<>/?，。！？、；：“”‘’（）【】《》「」『』—…～]+/g, '');
}

function normalizeDedupeTitle(rawName) {
  let s = String(rawName || '').trim();
  if (!s) return '';
  try { s = s.normalize('NFKC'); } catch (_) {}
  const stripped = s
    .replace(/[\(（\[【《「][^\)）\]】》」]*[\)）\]】》」]/g, ' ')
    .replace(/\s*[-–—]\s*(?:feat\.?|ft\.?|live|remix|dj|伴奏|纯音乐).*$/i, '')
    .trim();
  const base = stripPunctAndSpace(stripped);
  return base || stripPunctAndSpace(s);
}

function normalizeDedupeArtistTokens(rawSinger) {
  let s = String(rawSinger || '').trim();
  if (!s || s === '未知歌手' || /^unknown$/i.test(s)) return [];
  try { s = s.normalize('NFKC'); } catch (_) {}
  const parts = s
    .split(/[\/、,&;，；]|(?:\bfeat\.?\b|\bft\.?\b|\s+x\s+|\s*×\s*)/i)
    .map((p) => stripPunctAndSpace(p))
    .filter((p) => p.length > 0 && p !== '未知歌手' && p !== 'unknown');
  return Array.from(new Set(parts)).sort();
}

function artistsCompatible(tokensA, tokensB) {
  if (!tokensA.length || !tokensB.length) return true;
  if (tokensA[0] === tokensB[0]) return true;
  const setB = new Set(tokensB);
  for (const t of tokensA) {
    if (setB.has(t)) return true;
  }
  return false;
}

function durationCompatible(durA, durB) {
  const a = Number(durA) || 0;
  const b = Number(durB) || 0;
  if (a <= 0 || b <= 0) return true;
  return Math.abs(a - b) <= 12000;
}

function songIdentityKey(song) {
  if (!song) return '';
  const src = String(song.lxSource || song.source || song.provider || 'kw').trim().toLowerCase();
  const id = String(song.id || song.songmid || song.hash || '').trim();
  return id ? `${src}:${id}` : '';
}

function stripAltSongs(song) {
  if (!song || typeof song !== 'object') return song;
  if (!Array.isArray(song.altSongs) || !song.altSongs.length) return song;
  const copy = Object.assign({}, song);
  delete copy.altSongs;
  return copy;
}

function platformRankScore(song, opts) {
  const plat = normalizePlatformCode(song && (song.lxSource || song.source || song.provider));
  const preferred = normalizePreferredPlayPlatform(opts.preferredPlatform);
  const order = buildPlatformOrder(preferred);
  const loggedInSet = opts.loggedInSet || new Set();
  const vipSet = opts.vipSet || new Set();
  let score = 0;

  // Explicit preferred platform gets top priority when present
  if (preferred && plat === preferred) {
    score += 10000;
  }
  // Logged-in VIP platforms outrank non-VIP, logged-in outranks unlogged-in
  if (plat && vipSet.has(plat)) {
    score += 3000;
  } else if (plat && loggedInSet.has(plat)) {
    score += 1500;
  }
  const idx = plat ? order.indexOf(plat) : -1;
  if (idx >= 0) {
    score += (order.length - idx) * 100;
  }
  // Tie-breakers: cover artwork, duration metadata
  if (song && (song.coverUrl || song.cover || song.pic || song.img)) score += 20;
  if (song && (Number(song.durationMs) || 0) > 0) score += 10;
  return score;
}

/**
 * Deduplicate an array of songs by normalized (title, versionBucket, compatible artist, compatible duration).
 * Preserves first-appearance order, chooses the best winner according to `preferredPlatform` / logged-in / VIP,
 * backfills missing metadata (coverUrl, durationMs, albumName) from alternates, and attaches `altSongs`.
 */
function dedupeMergedSongs(songs, options = {}) {
  const list = Array.isArray(songs) ? songs : [];
  if (list.length <= 1) return list.slice();
  const opts = options && typeof options === 'object' ? options : {};
  const loggedInSet = new Set(Array.isArray(opts.loggedInPlatforms) ? opts.loggedInPlatforms.map(normalizePlatformCode).filter(Boolean) : []);
  const vipSet = new Set(Array.isArray(opts.vipPlatforms) ? opts.vipPlatforms.map(normalizePlatformCode).filter(Boolean) : []);
  const scoreOpts = {
    preferredPlatform: opts.preferredPlatform || '',
    loggedInSet,
    vipSet,
  };

  // Bucket by (normTitle + '|' + versionBucket) for O(n) average performance even on 5000+ songs
  const buckets = new Map();
  const groups = [];

  for (const raw of list) {
    if (!raw || typeof raw !== 'object') continue;
    const item = stripAltSongs(raw);
    const titleKey = normalizeDedupeTitle(item.name);
    const versionTag = extractVersionBucket(item.name);
    const artistTokens = normalizeDedupeArtistTokens(item.artist || item.singer);
    const durMs = Number(item.durationMs) || (Number(item.duration) > 0 ? Number(item.duration) * 1000 : 0);

    if (!titleKey) {
      groups.push({ items: [item], artistTokens, durMs });
      continue;
    }

    const bucketKey = `${titleKey}|${versionTag}`;
    let candidates = buckets.get(bucketKey);
    if (!candidates) {
      candidates = [];
      buckets.set(bucketKey, candidates);
    }

    let matchedGroup = null;
    for (const grp of candidates) {
      if (artistsCompatible(grp.artistTokens, artistTokens) && durationCompatible(grp.durMs, durMs)) {
        matchedGroup = grp;
        break;
      }
    }

    if (matchedGroup) {
      const k = songIdentityKey(item);
      if (!k || !matchedGroup.seenKeys.has(k)) {
        if (k) matchedGroup.seenKeys.add(k);
        matchedGroup.items.push(item);
        if (!matchedGroup.artistTokens.length && artistTokens.length) matchedGroup.artistTokens = artistTokens;
        if (matchedGroup.durMs <= 0 && durMs > 0) matchedGroup.durMs = durMs;
      }
    } else {
      const seenKeys = new Set();
      const k = songIdentityKey(item);
      if (k) seenKeys.add(k);
      const grp = { items: [item], artistTokens, durMs, seenKeys };
      candidates.push(grp);
      groups.push(grp);
    }
  }

  return groups.map((grp) => {
    if (grp.items.length === 1) return grp.items[0];
    let bestIdx = 0;
    let bestScore = platformRankScore(grp.items[0], scoreOpts);
    for (let i = 1; i < grp.items.length; i += 1) {
      const sc = platformRankScore(grp.items[i], scoreOpts);
      if (sc > bestScore) {
        bestScore = sc;
        bestIdx = i;
      }
    }
    const baseWinner = grp.items[bestIdx];
    const winner = Object.assign({}, baseWinner);
    const alts = [];
    const winnerKey = songIdentityKey(winner);
    for (let i = 0; i < grp.items.length; i += 1) {
      if (i === bestIdx) continue;
      const alt = grp.items[i];
      if (!winner.coverUrl && alt.coverUrl) winner.coverUrl = alt.coverUrl;
      if (!winner.cover && alt.cover) winner.cover = alt.cover;
      if (!winner.pic && alt.pic) winner.pic = alt.pic;
      if ((!winner.durationMs || winner.durationMs <= 0) && alt.durationMs > 0) winner.durationMs = alt.durationMs;
      if (!winner.albumName && alt.albumName) winner.albumName = alt.albumName;
      if (!winner.album && alt.album) winner.album = alt.album;
      const ak = songIdentityKey(alt);
      if (!ak || ak !== winnerKey) {
        alts.push(stripAltSongs(alt));
      }
    }
    if (alts.length) winner.altSongs = alts;
    return winner;
  });
}

module.exports = {
  DEFAULT_PLATFORM_ORDER,
  normalizePlatformCode,
  normalizePreferredPlayPlatform,
  buildPlatformOrder,
  extractVersionBucket,
  normalizeDedupeTitle,
  normalizeDedupeArtistTokens,
  dedupeMergedSongs,
};
