const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const BUILT_IN_PLAYLIST_VERSION = 1;
const BUILT_IN_PLAYLIST_FILE = 'built-in-playlists.json';
const FAVORITE_PORTABLE_ID = 'lxmine-favorite';
const FAVORITE_ID = crypto.createHash('sha256').update(FAVORITE_PORTABLE_ID).digest('hex').slice(0, 24);
const MAX_PLAYLISTS = 100;
const MAX_INDEX_BYTES = 32 * 1024 * 1024;
const MAX_TRACK_BYTES = 48 * 1024;
const ALLOWED_PROVIDERS = new Set(['netease', 'qq', 'kugou', 'qishui', 'local', 'kuwo', 'migu', 'huawei']);

const TRACK_FIELDS = [
  'lxSource', 'singer', 'albumName', 'coverUrl', 'qualitys', 'hashes', '_types', 'songmid',
  'provider', 'source', 'type', 'id', 'providerSongId', 'provider_song_id', 'trackId', 'track_id',
  'mid', 'songmid', 'mediaMid', 'media_mid', 'strMediaMid', 'songId', 'qqId',
  'hash', 'fileHash', 'audioHash', 'albumId', 'album_id', 'albumMid', 'albummid',
  'albumAudioId', 'album_audio_id', 'mixSongId', 'mix_song_id', 'hqHash', 'hq_hash',
  'sqHash', 'sq_hash', 'resHash', 'res_hash',
  'name', 'title', 'artist', 'album', 'cover', 'duration', 'durationMs', 'dt',
  'fee', 'Fee', 'playable', 'playbackMode', 'recommendationSource',
  'localKey', 'localFileId', 'localUrl', 'localPath', 'localMissing', 'hasLyric', 'lyricSource',
  'vipRequired', 'needVip', 'onlyVipPlayable', 'only_vip_playable',
  'privilege', 'Privilege', 'mediaPrivilege', 'media_privilege',
];

function cleanText(value, fallback = '', maxLength = 1000) {
  const text = String(value == null ? '' : value).replace(/\0/g, '').trim();
  return (text || String(fallback || '')).slice(0, maxLength);
}

function normalizeProvider(song) {
  const source = cleanText(song && (song.provider || song.source || song.lxSource || song.type), '', 32).toLowerCase();
  if (source === 'spotify' || song && (song.spotifyId || song.spotifyUri)) return 'unsupported';
  if (source === 'local' || song && (song.localFileId || song.localKey || song.localUrl)) return 'local';
  if (source === 'qq' || source === 'tx') return 'qq';
  if (source === 'kugou' || source === 'kg' || song && (song.hash || song.fileHash || song.audioHash)) return 'kugou';
  if (source === 'qishui') return 'qishui';
  if (source === 'huawei' || source === 'hw') return 'huawei';
  if (source === 'kuwo' || source === 'kw') return 'kuwo';
  if (source === 'migu' || source === 'mg') return 'migu';
  return 'netease';
}

function cleanValue(value, depth = 0) {
  if (value == null || typeof value === 'boolean') return value;
  if (typeof value === 'number') return Number.isFinite(value) ? value : 0;
  if (typeof value === 'string') return cleanText(value, '', 4096);
  if (depth >= 2) return undefined;
  if (Array.isArray(value)) {
    return value.slice(0, 20).map((entry) => cleanValue(entry, depth + 1)).filter((entry) => entry !== undefined);
  }
  if (typeof value === 'object') {
    const output = {};
    Object.keys(value).slice(0, 24).forEach((key) => {
      if (key === '__proto__' || key === 'prototype' || key === 'constructor') return;
      const cleaned = cleanValue(value[key], depth + 1);
      if (cleaned !== undefined) output[key] = cleaned;
    });
    return output;
  }
  return undefined;
}

function trackIdentity(track) {
  const provider = normalizeProvider(track || {});
  let value = '';
  if (provider === 'local') value = track.localFileId || track.localKey || String(track.id || '').replace(/^local:/, '');
  else if (provider === 'qq') value = track.mid || track.songmid || track.id;
  else if (provider === 'kugou') value = track.hash || track.fileHash || track.audioHash || track.id;
  else if (provider === 'qishui' || provider === 'huawei') value = track.id || track.providerSongId || track.trackId || track.track_id;
  else value = track.id;
  value = cleanText(value, '', 512);
  return value ? `${provider}:${provider === 'kugou' ? value.toLowerCase() : value}` : '';
}

function sanitizeTrack(source) {
  if (!source || typeof source !== 'object' || Array.isArray(source)) return null;
  const provider = normalizeProvider(source);
  if (!ALLOWED_PROVIDERS.has(provider)) return null;
  const track = {};
  TRACK_FIELDS.forEach((key) => {
    if (source[key] == null || source[key] === '') return;
    const cleaned = cleanValue(source[key]);
    if (cleaned !== undefined && cleaned !== '') track[key] = cleaned;
  });
  track.provider = provider;
  track.source = provider;
  if (!track.type) track.type = provider === 'local' ? 'local' : (provider === 'qq' ? 'qq' : 'song');
  track.name = cleanText(track.name || track.title, '未知歌曲', 1000);
  track.title = cleanText(track.title || track.name, track.name, 1000);
  track.artist = cleanText(track.artist || track.singer, provider === 'local' ? '本地文件' : '未知歌手', 1000);
  const identity = trackIdentity(track);
  if (!identity) return null;
  track.builtInIdentity = identity;
  const serialized = JSON.stringify(track);
  if (Buffer.byteLength(serialized, 'utf8') > MAX_TRACK_BYTES) return null;
  return track;
}

function sanitizePlaylist(source) {
  if (!source || typeof source !== 'object') return null;
  const id = cleanText(source.id, '', 64).toLowerCase();
  if (!/^[a-f0-9]{24}$/.test(id)) return null;
  const tracks = [];
  const seen = new Set();
  for (const item of Array.isArray(source.tracks) ? source.tracks : []) {
    const track = sanitizeTrack(item);
    if (!track || seen.has(track.builtInIdentity)) continue;
    seen.add(track.builtInIdentity);
    tracks.push(track);
  }
  const customCoverRaw = typeof source.customCover === 'string' ? source.customCover.trim() : '';
  const customCover = customCoverRaw && (customCoverRaw.startsWith('data:image/') || /^https?:\/\//i.test(customCoverRaw) || customCoverRaw.startsWith('file://'))
    ? customCoverRaw.slice(0, 600000)
    : '';
  const cleanName = cleanText(source.name, '未命名歌单', 80);
  const isFavorite = source.isFavorite === true;
  const normalizedName = isFavorite && cleanName === '我喜欢的' ? '我的收藏' : cleanName;
  return {
    id,
    name: normalizedName,
    customCover,
    isFavorite,
    portableId: cleanText(source.portableId, isFavorite ? FAVORITE_PORTABLE_ID : id, 128),
    createdAt: Math.max(0, Number(source.createdAt) || Date.now()),
    updatedAt: Math.max(0, Number(source.updatedAt) || Date.now()),
    tracks,
  };
}

/**
 * 规范化内置收藏唯一性（方案 B + 1.3.0 自愈）：
 * - 若没有任何 isFavorite=true，仅为首个旧版收藏项补打 isFavorite=true；
 * - 若存在多个 isFavorite=true（1.3.0 导入同名 .lxmc 造成的重复项），仅保留规范收藏（FAVORITE_ID 优先），其余恢复为独立普通歌单。
 */
function normalizeSingleFavorite(playlists) {
  const list = Array.isArray(playlists) ? playlists : [];
  const favIndices = [];
  for (let i = 0; i < list.length; i += 1) {
    if (list[i] && list[i].isFavorite === true) favIndices.push(i);
  }
  if (favIndices.length === 0) {
    let promoted = false;
    return list.map((item) => {
      if (!promoted && item && (item.id === FAVORITE_ID || item.portableId === FAVORITE_PORTABLE_ID || item.name === '我喜欢的' || item.name === '我的收藏')) {
        promoted = true;
        return {
          ...item,
          isFavorite: true,
          portableId: item.portableId || FAVORITE_PORTABLE_ID,
          name: (!item.name || item.name === '我喜欢的') ? '我的收藏' : item.name,
        };
      }
      return item;
    });
  }
  let keepIndex = favIndices.find((idx) => list[idx].id === FAVORITE_ID);
  if (keepIndex === undefined) {
    const portableMatches = favIndices.filter((idx) => list[idx].portableId === FAVORITE_PORTABLE_ID);
    keepIndex = portableMatches.length ? portableMatches[portableMatches.length - 1] : favIndices[favIndices.length - 1];
  }
  return list.map((item, idx) => {
    if (!item || item.isFavorite !== true) return item;
    if (idx === keepIndex) {
      return {
        ...item,
        isFavorite: true,
        portableId: item.portableId || FAVORITE_PORTABLE_ID,
        name: (!item.name || item.name === '我喜欢的') ? '我的收藏' : item.name,
      };
    }
    return {
      ...item,
      isFavorite: false,
      portableId: item.portableId === FAVORITE_PORTABLE_ID ? item.id : (item.portableId || item.id),
    };
  });
}

function canonicalCloudPlaylistKey(portableId) {
  const pid = cleanText(portableId, '', 160);
  if (!pid) return '';
  const low = pid.toLowerCase();
  if (low === 'huawei-favorites' || low === 'huawei-recent') return low;
  const hwMatch = /^huawei-(?:owned|saved)-(.+)$/i.exec(pid);
  if (hwMatch) return `hw:${hwMatch[1]}`;
  const m = /^(tx|wy|kg|kw):(fav|recent|pl|owned|saved)(?::(.+))?$/i.exec(pid);
  if (!m) return '';
  const p = m[1].toLowerCase();
  const kind = m[2].toLowerCase();
  if (kind === 'fav' || kind === 'recent') return `${p}:${kind}`;
  let rest = (m[3] || '').trim();
  if (!rest) return '';
  // QQ 音乐旧版为 tx:pl:<tid>，新版为 tx:owned:<tid>:<dirid>，按 tid 归并杜绝重复。
  if (p === 'tx' && rest.includes(':')) rest = rest.split(':')[0];
  return `${p}:list:${rest.toLowerCase()}`;
}

function deduplicateCloudPlaylists(playlists) {
  const list = Array.isArray(playlists) ? playlists : [];
  const out = [];
  const keyToIdx = new Map();
  let removed = 0;
  const isLegacyPortable = (pid) => /^(?:tx|wy|kg|kw):pl:/i.test(String(pid || ''));
  for (const item of list) {
    if (!item || item.isFavorite === true) {
      out.push(item);
      continue;
    }
    const ckey = canonicalCloudPlaylistKey(item.portableId);
    if (!ckey) {
      out.push(item);
      continue;
    }
    if (!keyToIdx.has(ckey)) {
      keyToIdx.set(ckey, out.length);
      out.push(item);
      continue;
    }
    removed += 1;
    const prevIdx = keyToIdx.get(ckey);
    const prev = out[prevIdx];
    const prevLegacy = isLegacyPortable(prev.portableId);
    const curLegacy = isLegacyPortable(item.portableId);
    // 优先保留新版 owned/saved portableId，或更新更完整的那条记录
    const preferCur = (prevLegacy && !curLegacy)
      || (prevLegacy === curLegacy && ((item.updatedAt || 0) > (prev.updatedAt || 0) || (item.tracks || []).length > (prev.tracks || []).length));
    if (preferCur) {
      out[prevIdx] = {
        ...item,
        customCover: item.customCover || prev.customCover || '',
        createdAt: Math.min(prev.createdAt || Date.now(), item.createdAt || Date.now()),
      };
    } else if (!prev.customCover && item.customCover) {
      out[prevIdx] = { ...prev, customCover: item.customCover };
    }
  }
  return { list: out, removed };
}

class BuiltInPlaylistLibrary {
  constructor(options = {}) {
    this.userDataPath = path.resolve(String(options.userDataPath || process.cwd()));
    this.indexPath = path.join(this.userDataPath, BUILT_IN_PLAYLIST_FILE);
    this.playlists = [];
    this.mutation = Promise.resolve();
    this.loadIndex();
  }

  loadIndex() {
    try {
      const stat = fs.statSync(this.indexPath);
      if (!stat.isFile() || stat.size <= 0 || stat.size > MAX_INDEX_BYTES) return;
      const parsed = JSON.parse(fs.readFileSync(this.indexPath, 'utf8'));
      if (!parsed || parsed.version !== BUILT_IN_PLAYLIST_VERSION || !Array.isArray(parsed.playlists)) return;
      const seen = new Set();
      const loaded = parsed.playlists.slice(0, MAX_PLAYLISTS).map(sanitizePlaylist).filter((playlist) => {
        if (!playlist || seen.has(playlist.id)) return false;
        seen.add(playlist.id);
        return true;
      });
      const deduped = deduplicateCloudPlaylists(normalizeSingleFavorite(loaded));
      this.playlists = deduped.list;
      if (deduped.removed > 0) {
        try {
          const payload = JSON.stringify({ version: BUILT_IN_PLAYLIST_VERSION, playlists: this.playlists });
          fs.writeFileSync(this.indexPath, payload, 'utf8');
        } catch (_) {}
      }
    } catch (_) {}
  }

  summary(playlist) {
    const firstWithCover = playlist.tracks.find((item) => item && (item.cover || item.coverUrl)) || playlist.tracks[0] || {};
    return {
      id: playlist.id,
      portableId: playlist.portableId || '',
      provider: 'mineradio',
      source: 'mineradio',
      builtin: true,
      name: playlist.name,
      creator: 'LxMine',
      isFavorite: playlist.isFavorite === true,
      trackCount: playlist.tracks.length,
      // 卡片封面优先取用户自定义封面，其次取第一首带封面的歌曲；历史数据里封面字段可能是 cover 或 coverUrl。
      cover: playlist.customCover || cleanText(firstWithCover.cover || firstWithCover.coverUrl, '', 4096),
      customCover: playlist.customCover || '',
      createdAt: playlist.createdAt,
      updatedAt: playlist.updatedAt,
      shelfPane: 'mine',
      subscribed: false,
    };
  }

  listSync() {
    return {
      ok: true,
      version: BUILT_IN_PLAYLIST_VERSION,
      count: this.playlists.length,
      playlists: this.playlists.map((playlist) => this.summary(playlist)),
    };
  }

  findById(id) {
    const target = cleanText(id, '', 64).toLowerCase();
    return this.playlists.find((item) => item.id === target) || null;
  }

  page(id, options = {}) {
    const playlist = this.playlists.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
    if (!playlist) return { ok: false, error: 'BUILT_IN_PLAYLIST_NOT_FOUND', playlist: null, tracks: [], total: 0, nextOffset: 0, hasMore: false };
    const offset = Math.max(0, Math.floor(Number(options.offset) || 0));
    const limit = Math.max(1, Math.min(500, Math.floor(Number(options.limit) || 96)));
    const tracks = playlist.tracks.slice(offset, offset + limit).map((track) => ({ ...track }));
    const nextOffset = offset + tracks.length;
    return {
      ok: true,
      playlist: this.summary(playlist),
      tracks,
      total: playlist.tracks.length,
      nextOffset,
      hasMore: nextOffset < playlist.tracks.length,
    };
  }

  async persist(playlists) {
    await fs.promises.mkdir(path.dirname(this.indexPath), { recursive: true });
    const payload = { version: BUILT_IN_PLAYLIST_VERSION, updatedAt: Date.now(), playlists };
    const text = JSON.stringify(payload);
    if (Buffer.byteLength(text, 'utf8') > MAX_INDEX_BYTES) {
      const error = new Error('BUILT_IN_PLAYLIST_INDEX_TOO_LARGE');
      error.code = 'BUILT_IN_PLAYLIST_INDEX_TOO_LARGE';
      throw error;
    }
    const temporary = `${this.indexPath}.${process.pid}.${Date.now()}.tmp`;
    try {
      await fs.promises.writeFile(temporary, text, 'utf8');
      await fs.promises.rename(temporary, this.indexPath);
    } catch (error) {
      try { fs.unlinkSync(temporary); } catch (_) {}
      throw error;
    }
  }

  mutate(worker) {
    const operation = async () => {
      const next = this.playlists.map((playlist) => ({ ...playlist, tracks: playlist.tracks.slice() }));
      const result = await worker(next);
      await this.persist(next);
      this.playlists = next;
      return { ...this.listSync(), ...(result || {}) };
    };
    const pending = this.mutation.then(operation, operation);
    this.mutation = pending.catch(() => {});
    return pending;
  }

  create(name) {
    return this.mutate((next) => {
      if (next.length >= MAX_PLAYLISTS) throw Object.assign(new Error('BUILT_IN_PLAYLIST_LIMIT_REACHED'), { code: 'BUILT_IN_PLAYLIST_LIMIT_REACHED' });
      const id = crypto.randomBytes(12).toString('hex');
      const playlist = { id, portableId: id, isFavorite: false, name: cleanText(name, '我的歌单', 80), createdAt: Date.now(), updatedAt: Date.now(), tracks: [] };
      next.unshift(playlist);
      return { playlist: this.summary(playlist) };
    });
  }

  importLists(lists) {
    const imported = lists.map(list => {
      const tracks = list.tracks.map(sanitizeTrack);
      if (tracks.some(track => !track)) throw new Error('导入歌单含有无效歌曲');
      const unique = [...new Map(tracks.map(track => [track.builtInIdentity, track])).values()];
      const id = crypto.randomBytes(12).toString('hex');
      return { id, portableId: id, isFavorite: false, name: cleanText(list.name, '导入歌单', 80), createdAt: Date.now(), updatedAt: Date.now(), tracks: unique };
    });
    return this.mutate(next => {
      if (next.length + imported.length > MAX_PLAYLISTS) throw new Error('歌单超过存储数量限制');
      next.unshift(...imported);
      return { imported: imported.reduce((sum, list) => sum + list.tracks.length, 0), importedLists: imported.length };
    });
  }

  upsertSyncedLists(lists) {
    const incoming = (Array.isArray(lists) ? lists : []).map((list) => {
      const portableId = cleanText(list && (list.portableId || list.externalId), '', 120);
      const id = portableId
        ? crypto.createHash('sha256').update(portableId).digest('hex').slice(0, 24)
        : crypto.randomBytes(12).toString('hex');
      const cleaned = [];
      const seen = new Set();
      for (const rawTrack of Array.isArray(list && list.tracks) ? list.tracks : []) {
        const track = sanitizeTrack(rawTrack);
        if (!track || seen.has(track.builtInIdentity)) continue;
        seen.add(track.builtInIdentity);
        cleaned.push(track);
      }
      const coverRaw = typeof (list && list.customCover) === 'string' ? list.customCover.trim() : '';
      const customCover = coverRaw && (coverRaw.startsWith('data:image/') || /^https?:\/\//i.test(coverRaw) || coverRaw.startsWith('file://'))
        ? coverRaw.slice(0, 600000)
        : '';
      return {
        id,
        portableId: portableId || id,
        isFavorite: false,
        name: cleanText(list && list.name, '华为音乐歌单', 80),
        customCover,
        tracks: cleaned,
      };
    });
    return this.mutate((next) => {
      const now = Date.now();
      let createdCount = 0;
      let updatedCount = 0;
      let trackTotal = 0;
      for (const item of incoming) {
        const itemKey = canonicalCloudPlaylistKey(item.portableId);
        const existingIndex = next.findIndex((p) => !p.isFavorite && (
          p.id === item.id
          || (item.portableId && p.portableId === item.portableId)
          || (itemKey && canonicalCloudPlaylistKey(p.portableId) === itemKey)
        ));
        if (existingIndex >= 0) {
          const existing = next[existingIndex];
          existing.name = item.name;
          existing.portableId = item.portableId;
          if (!existing.customCover && item.customCover) existing.customCover = item.customCover;
          existing.tracks = item.tracks;
          existing.updatedAt = now;
          // 同步清理同一远端歌单可能残留的其余历史重复副本
          if (itemKey) {
            for (let k = next.length - 1; k >= 0; k -= 1) {
              if (k === existingIndex || !next[k] || next[k].isFavorite) continue;
              if (canonicalCloudPlaylistKey(next[k].portableId) === itemKey) {
                if (!existing.customCover && next[k].customCover) existing.customCover = next[k].customCover;
                next.splice(k, 1);
              }
            }
          }
          updatedCount += 1;
        } else {
          if (next.length >= MAX_PLAYLISTS) throw new Error('歌单超过存储数量限制');
          next.push({
            id: item.id,
            portableId: item.portableId,
            isFavorite: false,
            name: item.name,
            customCover: item.customCover,
            createdAt: now,
            updatedAt: now,
            tracks: item.tracks,
          });
          createdCount += 1;
        }
        trackTotal += item.tracks.length;
      }
      return {
        syncedLists: incoming.length,
        createdLists: createdCount,
        updatedLists: updatedCount,
        syncedTracks: trackTotal,
      };
    });
  }

  deleteByPortableId(portableId) {
    const cleanPortable = cleanText(portableId, '', 120);
    if (!cleanPortable) return Promise.resolve({ removed: false });
    const targetId = crypto.createHash('sha256').update(cleanPortable).digest('hex').slice(0, 24);
    return this.mutate((next) => {
      const idx = next.findIndex((p) => !p.isFavorite && (p.id === targetId || p.portableId === cleanPortable));
      if (idx < 0) return { removed: false };
      const removed = next.splice(idx, 1)[0];
      return { removed: true, removedId: removed.id };
    });
  }

  deleteByPortablePrefix(prefix) {
    const cleanPrefix = cleanText(prefix, '', 120);
    if (!cleanPrefix) return Promise.resolve({ removedCount: 0 });
    return this.mutate((next) => {
      let removedCount = 0;
      for (let i = next.length - 1; i >= 0; i -= 1) {
        const p = next[i];
        if (!p || p.isFavorite) continue;
        if (typeof p.portableId === 'string' && p.portableId.startsWith(cleanPrefix)) {
          next.splice(i, 1);
          removedCount += 1;
        }
      }
      return { removedCount };
    });
  }

  toggleTrackInPortableList(portableId, listName, sourceTrack) {
    const cleanPortable = cleanText(portableId, '', 120);
    const track = sanitizeTrack(sourceTrack);
    if (!cleanPortable || !track) return Promise.reject(new Error('INVALID_PORTABLE_TRACK'));
    const targetId = crypto.createHash('sha256').update(cleanPortable).digest('hex').slice(0, 24);
    return this.mutate((next) => {
      const now = Date.now();
      let list = next.find((p) => !p.isFavorite && (p.id === targetId || p.portableId === cleanPortable));
      if (!list) {
        if (next.length >= MAX_PLAYLISTS) throw new Error('歌单超过存储数量限制');
        list = {
          id: targetId,
          portableId: cleanPortable,
          isFavorite: false,
          name: cleanText(listName, '华为音乐 · 收藏', 80),
          customCover: track.cover || track.coverUrl || '',
          createdAt: now,
          updatedAt: now,
          tracks: [track],
        };
        next.push(list);
        return { added: true, count: 1, playlist: this.summary(list) };
      }
      const existingIdx = list.tracks.findIndex((t) => t.builtInIdentity === track.builtInIdentity);
      if (existingIdx >= 0) {
        list.tracks.splice(existingIdx, 1);
        list.updatedAt = now;
        return { added: false, count: list.tracks.length, playlist: this.summary(list) };
      }
      list.tracks.unshift(track);
      list.updatedAt = now;
      return { added: true, count: list.tracks.length, playlist: this.summary(list) };
    });
  }

  rename(id, name) {
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      playlist.name = cleanText(name, playlist.name, 80);
      playlist.updatedAt = Date.now();
      return { playlist: this.summary(playlist) };
    });
  }

  setCover(id, coverValue) {
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      const raw = typeof coverValue === 'string' ? coverValue.trim() : '';
      playlist.customCover = raw && (raw.startsWith('data:image/') || /^https?:\/\//i.test(raw) || raw.startsWith('file://'))
        ? raw.slice(0, 600000)
        : '';
      playlist.updatedAt = Date.now();
      return { playlist: this.summary(playlist) };
    });
  }

  delete(id) {
    return this.mutate((next) => {
      const index = next.findIndex((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (index < 0) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      const removed = next.splice(index, 1)[0];
      return { removedId: removed.id };
    });
  }

  addTrack(id, source) {
    const track = sanitizeTrack(source);
    if (!track) return Promise.reject(Object.assign(new Error('BUILT_IN_PLAYLIST_TRACK_INVALID'), { code: 'BUILT_IN_PLAYLIST_TRACK_INVALID' }));
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      if (playlist.tracks.some((item) => item.builtInIdentity === track.builtInIdentity)) return { playlist: this.summary(playlist), duplicate: true };
      playlist.tracks.unshift(track);
      playlist.updatedAt = Date.now();
      return { playlist: this.summary(playlist), added: true };
    });
  }

  addTracks(id, sources) {
    const list = Array.isArray(sources) ? sources.map(sanitizeTrack).filter(Boolean) : [];
    if (!list.length) return Promise.reject(Object.assign(new Error('BUILT_IN_PLAYLIST_TRACK_INVALID'), { code: 'BUILT_IN_PLAYLIST_TRACK_INVALID' }));
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      const seen = new Set(playlist.tracks.map((item) => item.builtInIdentity));
      const toInsert = [];
      let skippedCount = 0;
      for (const track of list) {
        if (seen.has(track.builtInIdentity)) {
          skippedCount += 1;
          continue;
        }
        seen.add(track.builtInIdentity);
        toInsert.push(track);
      }
      if (toInsert.length) {
        playlist.tracks.unshift(...toInsert);
        playlist.updatedAt = Date.now();
      }
      return { playlist: this.summary(playlist), addedCount: toInsert.length, skippedCount };
    });
  }

  removeTrack(id, index) {
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      const target = Math.floor(Number(index));
      if (!Number.isFinite(target) || target < 0 || target >= playlist.tracks.length) throw Object.assign(new Error('BUILT_IN_PLAYLIST_TRACK_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_TRACK_NOT_FOUND' });
      playlist.tracks.splice(target, 1);
      playlist.updatedAt = Date.now();
      return { playlist: this.summary(playlist), removedIndex: target };
    });
  }

  replaceTrackAt(id, index, source) {
    const track = sanitizeTrack(source);
    if (!track) return Promise.reject(Object.assign(new Error('BUILT_IN_PLAYLIST_TRACK_INVALID'), { code: 'BUILT_IN_PLAYLIST_TRACK_INVALID' }));
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      const target = Math.floor(Number(index));
      if (!Number.isFinite(target) || target < 0 || target >= playlist.tracks.length) {
        throw Object.assign(new Error('BUILT_IN_PLAYLIST_TRACK_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_TRACK_NOT_FOUND' });
      }
      playlist.tracks[target] = track;
      playlist.tracks = playlist.tracks.filter((item, idx) => idx === target || item.builtInIdentity !== track.builtInIdentity);
      playlist.updatedAt = Date.now();
      return { playlist: this.summary(playlist), track };
    });
  }

  reorderTrack(id, fromIndex, toIndex) {
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      const from = Math.floor(Number(fromIndex));
      const to = Math.floor(Number(toIndex));
      if (![from, to].every(Number.isFinite) || from < 0 || from >= playlist.tracks.length || to < 0 || to >= playlist.tracks.length) {
        throw Object.assign(new Error('BUILT_IN_PLAYLIST_TRACK_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_TRACK_NOT_FOUND' });
      }
      const track = playlist.tracks.splice(from, 1)[0];
      playlist.tracks.splice(to, 0, track);
      playlist.updatedAt = Date.now();
      return { playlist: this.summary(playlist) };
    });
  }

  removeTracks(id, indices) {
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      const removeSet = new Set(
        (Array.isArray(indices) ? indices : [])
          .map((value) => Math.floor(Number(value)))
          .filter((value) => Number.isFinite(value) && value >= 0 && value < playlist.tracks.length)
      );
      if (!removeSet.size) return { playlist: this.summary(playlist), removedCount: 0 };
      playlist.tracks = playlist.tracks.filter((_, index) => !removeSet.has(index));
      playlist.updatedAt = Date.now();
      return { playlist: this.summary(playlist), removedCount: removeSet.size };
    });
  }

  replaceTracks(id, sources) {
    const cleaned = [];
    const seen = new Set();
    for (const source of Array.isArray(sources) ? sources : []) {
      const track = sanitizeTrack(source);
      if (!track || seen.has(track.builtInIdentity)) continue;
      seen.add(track.builtInIdentity);
      cleaned.push(track);
    }
    return this.mutate((next) => {
      const playlist = next.find((item) => item.id === cleanText(id, '', 64).toLowerCase());
      if (!playlist) throw Object.assign(new Error('BUILT_IN_PLAYLIST_NOT_FOUND'), { code: 'BUILT_IN_PLAYLIST_NOT_FOUND' });
      playlist.tracks = cleaned;
      playlist.updatedAt = Date.now();
      return { playlist: this.summary(playlist) };
    });
  }

  setFavoriteTracks(sources, options = {}) {
    const cleaned = [];
    const seen = new Set();
    for (const source of Array.isArray(sources) ? sources : []) {
      const track = sanitizeTrack(source);
      if (!track || seen.has(track.builtInIdentity)) continue;
      seen.add(track.builtInIdentity);
      cleaned.push(track);
    }
    const touch = options && options.touch === true;
    return this.mutate((next) => {
      let favorite = next.find((item) => item.isFavorite === true);
      if (!favorite) {
        favorite = {
          id: FAVORITE_ID,
          portableId: FAVORITE_PORTABLE_ID,
          name: '我的收藏',
          customCover: '',
          isFavorite: true,
          createdAt: Date.now(),
          updatedAt: cleaned.length > 0 || touch ? Date.now() : 0,
          tracks: cleaned,
        };
        next.unshift(favorite);
      } else {
        const prevSig = favorite.tracks.map(t => t.builtInIdentity).join('|');
        const nextSig = cleaned.map(t => t.builtInIdentity).join('|');
        favorite.isFavorite = true;
        if (!favorite.name || favorite.name === '我喜欢的') favorite.name = '我的收藏';
        favorite.portableId = favorite.portableId || FAVORITE_PORTABLE_ID;
        favorite.tracks = cleaned;
        if (touch || prevSig !== nextSig) {
          favorite.updatedAt = Date.now();
        }
      }
      return { playlist: this.summary(favorite) };
    });
  }
}

module.exports = {
  BUILT_IN_PLAYLIST_FILE,
  BUILT_IN_PLAYLIST_VERSION,
  FAVORITE_ID,
  FAVORITE_PORTABLE_ID,
  BuiltInPlaylistLibrary,
  normalizeSingleFavorite,
  sanitizeTrack,
  trackIdentity,
};
