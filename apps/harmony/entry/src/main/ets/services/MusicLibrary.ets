import { Song } from '../model/Song';

// 可跨端携带完整歌曲身份的 LX 歌单；支持自定义歌单封面（歌曲封面 URL 或本地图片 data/file URI）。
export interface MusicPlaylist {
  id: string;
  name: string;
  kind?: string;
  songs?: Song[];
  songIds?: string[];
  pcTracks?: Object[];
  customCover?: string;
  createdAt: number;
  updatedAt: number;
  isFavorite?: boolean;
  warning?: string;
  preserveQueue?: boolean;
}

export function songKey(song: Song): string { return `${song.source ?? 'kw'}:${song.id}`; }

const globalLikedKeys: Set<string> = new Set<string>();
export function setGlobalLikedKeys(keys: string[]): void {
  globalLikedKeys.clear();
  for (let i = 0; i < keys.length; i += 1) {
    if (keys[i]) globalLikedKeys.add(keys[i]);
  }
}
export function isGlobalLikedKey(key: string): boolean {
  return key.length > 0 && globalLikedKeys.has(key);
}

export function createPlaylist(name: string, favorite: boolean = false): MusicPlaylist {
  return { id: `lx-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`, name, kind: 'lx', songs: [], songIds: [], customCover: '', createdAt: Date.now(), updatedAt: Date.now(), isFavorite: favorite };
}

export interface PlaylistBatchAddResult {
  playlist: MusicPlaylist;
  added: number;
}

export function playlistWithSong(playlist: MusicPlaylist, song: Song, remove: boolean = false): MusicPlaylist {
  const songs = (playlist.songs ?? []).filter((item: Song) => songKey(item) !== songKey(song));
  if (!remove) songs.unshift(song);
  return { id: playlist.id, name: playlist.name, kind: 'lx', songs, pcTracks: playlist.pcTracks, customCover: playlist.customCover ?? '', songIds: songs.map(songKey), createdAt: playlist.createdAt, updatedAt: Date.now(), isFavorite: playlist.isFavorite, warning: playlist.warning };
}

export function playlistWithSongs(playlist: MusicPlaylist, songsToAdd: Song[]): PlaylistBatchAddResult {
  const existing = (playlist.songs ?? []).slice();
  const seen = new Set<string>(existing.map((item: Song) => songKey(item)));
  const fresh: Song[] = [];
  for (const item of songsToAdd) {
    if (!item) continue;
    const key = songKey(item);
    if (!key || seen.has(key)) continue;
    seen.add(key);
    fresh.push(item);
  }
  if (!fresh.length) {
    return { playlist, added: 0 };
  }
  const songs = fresh.concat(existing);
  const next: MusicPlaylist = {
    id: playlist.id,
    name: playlist.isFavorite && (!playlist.name || playlist.name === '我喜欢的') ? '我的收藏' : playlist.name,
    kind: 'lx',
    songs,
    pcTracks: playlist.pcTracks,
    customCover: playlist.customCover ?? '',
    songIds: songs.map(songKey),
    createdAt: playlist.createdAt,
    updatedAt: Date.now(),
    isFavorite: playlist.isFavorite,
    warning: playlist.warning,
  };
  return { playlist: next, added: fresh.length };
}

export function playlistWithoutSongs(playlist: MusicPlaylist, removeKeys: Set<string>): MusicPlaylist {
  const songs = (playlist.songs ?? []).filter((item: Song) => !removeKeys.has(songKey(item)));
  return { id: playlist.id, name: playlist.name, kind: playlist.kind ?? 'lx', songs, pcTracks: playlist.pcTracks, customCover: playlist.customCover ?? '', songIds: songs.map(songKey), createdAt: playlist.createdAt, updatedAt: Date.now(), isFavorite: playlist.isFavorite, warning: playlist.warning };
}

export function playlistRenamed(playlist: MusicPlaylist, nextName: string): MusicPlaylist {
  const clean = nextName.trim() || playlist.name;
  const songs = (playlist.songs ?? []).slice();
  return { id: playlist.id, name: clean, kind: playlist.kind ?? 'lx', songs, pcTracks: playlist.pcTracks, customCover: playlist.customCover ?? '', songIds: songs.map(songKey), createdAt: playlist.createdAt, updatedAt: Date.now(), isFavorite: playlist.isFavorite, warning: playlist.warning };
}

export function playlistCoverUpdated(playlist: MusicPlaylist, cover: string): MusicPlaylist {
  const songs = (playlist.songs ?? []).slice();
  return { id: playlist.id, name: playlist.name, kind: playlist.kind ?? 'lx', songs, pcTracks: playlist.pcTracks, customCover: (cover || '').trim(), songIds: songs.map(songKey), createdAt: playlist.createdAt, updatedAt: Date.now(), isFavorite: playlist.isFavorite, warning: playlist.warning };
}

export function playlistReordered(playlist: MusicPlaylist, orderedKeys: string[]): MusicPlaylist {
  const current = (playlist.songs ?? []).slice();
  const rank = new Map<string, number>();
  for (let i = 0; i < orderedKeys.length; i += 1) rank.set(orderedKeys[i], i);
  current.sort((a: Song, b: Song): number => {
    const ra = rank.has(songKey(a)) ? rank.get(songKey(a))! : 999999;
    const rb = rank.has(songKey(b)) ? rank.get(songKey(b))! : 999999;
    return ra - rb;
  });
  return { id: playlist.id, name: playlist.name, kind: playlist.kind ?? 'lx', songs: current, pcTracks: playlist.pcTracks, customCover: playlist.customCover ?? '', songIds: current.map(songKey), createdAt: playlist.createdAt, updatedAt: Date.now(), isFavorite: playlist.isFavorite, warning: playlist.warning };
}

export function playlistSongReplaced(playlist: MusicPlaylist, targetKey: string, replacement: Song): MusicPlaylist {
  const nextKey = songKey(replacement);
  const replaced: Song[] = [];
  const seen = new Set<string>();
  for (const item of (playlist.songs ?? [])) {
    const current = songKey(item) === targetKey ? replacement : item;
    const key = songKey(current);
    if (seen.has(key)) continue;
    seen.add(key);
    replaced.push(current);
  }
  if (!seen.has(nextKey) && !(playlist.songs ?? []).some((item: Song) => songKey(item) === targetKey)) {
    replaced.push(replacement);
  }
  return { id: playlist.id, name: playlist.name, kind: playlist.kind ?? 'lx', songs: replaced, pcTracks: playlist.pcTracks, customCover: playlist.customCover ?? '', songIds: replaced.map(songKey), createdAt: playlist.createdAt, updatedAt: Date.now(), isFavorite: playlist.isFavorite, warning: playlist.warning };
}

export function playlistCoversPatched(playlist: MusicPlaylist, covers: Map<string, string>): MusicPlaylist {
  let changed = false;
  const songs = (playlist.songs ?? []).map((item: Song): Song => {
    if (item.coverUrl) return item;
    const found = covers.get(songKey(item)) ?? '';
    if (!found) return item;
    changed = true;
    const copy: Song = {
      source: item.source,
      hash: item.hash,
      hashes: item.hashes,
      id: item.id,
      name: item.name,
      singer: item.singer,
      albumName: item.albumName,
      albumId: item.albumId,
      durationMs: item.durationMs,
      qualitys: item.qualitys,
      coverUrl: found,
      strMediaMid: item.strMediaMid,
      songId: item.songId,
      mixSongId: item.mixSongId,
    };
    return copy;
  });
  if (!changed) return playlist;
  return { id: playlist.id, name: playlist.name, kind: playlist.kind ?? 'lx', songs, pcTracks: playlist.pcTracks, customCover: playlist.customCover ?? '', songIds: playlist.songIds ?? songs.map(songKey), createdAt: playlist.createdAt, updatedAt: playlist.updatedAt, isFavorite: playlist.isFavorite, warning: playlist.warning };
}

function clonePlaylistWithFavorite(playlist: MusicPlaylist, isFavorite: boolean, name: string): MusicPlaylist {
  const songs = (playlist.songs ?? []).slice();
  return {
    id: playlist.id,
    name,
    kind: playlist.kind ?? 'lx',
    songs,
    pcTracks: playlist.pcTracks,
    customCover: playlist.customCover ?? '',
    songIds: playlist.songIds ?? songs.map(songKey),
    createdAt: playlist.createdAt,
    updatedAt: playlist.updatedAt,
    isFavorite,
    warning: playlist.warning,
  };
}

/**
 * 规范化收藏歌单唯一性（方案 B + 1.3.0 自愈）：
 * - 若整组歌单没有任何 isFavorite=true，仅为首个旧版「我喜欢的/我的收藏」补打 isFavorite=true（兼容 1.2 以前数据）；
 * - 若存在多个 isFavorite=true（1.3.0 导入同名 .lxmc 造成的幽灵收藏），仅保留第一个为内置收藏，其余自动恢复为独立普通歌单；
 * - 若已存在唯一 isFavorite=true，绝不按名称吞并同名导入/自建歌单。
 */
export function canonicalCloudPlaylistKey(rawId: string): string {
  const pid = (rawId || '').trim();
  if (!pid) return '';
  const tx = /^tx:(?:pl|owned|saved):([^:]+)(?::\d+)?$/i.exec(pid);
  if (tx) return `tx:list:${tx[1]}`;
  const other = /^(wy|kg|kw):(?:pl|owned|saved):(.+)$/i.exec(pid);
  if (other) return `${other[1].toLowerCase()}:list:${other[2]}`;
  const hw = /^huawei-(?:owned|saved)-(.+)$/i.exec(pid);
  if (hw) return `hw:${hw[1]}`;
  return '';
}

function cloudPlaylistPriority(playlist: MusicPlaylist): number {
  const pid = (playlist.id || '').trim();
  let score = 0;
  if (/:(?:owned|saved):/.test(pid) || /^huawei-(?:owned|saved)-/.test(pid)) score += 100;
  else if (/:pl:/.test(pid)) score += 10;
  if (/^tx:owned:[^:]+:\d+$/.test(pid)) score += 10;
  if ((playlist.songs?.length ?? 0) > 0) score += 20;
  return score;
}

export function deduplicateCloudPlaylists(lists: MusicPlaylist[]): MusicPlaylist[] {
  const out: MusicPlaylist[] = [];
  const keyToIdx = new Map<string, number>();
  for (const item of lists) {
    if (!item) continue;
    if (Boolean(item.isFavorite)) {
      out.push(item);
      continue;
    }
    const ck = canonicalCloudPlaylistKey(item.id || '');
    if (!ck) {
      out.push(item);
      continue;
    }
    const prevIdx = keyToIdx.get(ck);
    if (prevIdx === undefined) {
      keyToIdx.set(ck, out.length);
      out.push(item);
      continue;
    }
    const prev = out[prevIdx];
    const prevScore = cloudPlaylistPriority(prev);
    const curScore = cloudPlaylistPriority(item);
    const preferCur = curScore > prevScore || (curScore === prevScore && (item.updatedAt || 0) >= (prev.updatedAt || 0));
    const winner = preferCur ? item : prev;
    const loser = preferCur ? prev : item;
    const wSongs = winner.songs ?? [];
    const lSongs = loser.songs ?? [];
    const songs = wSongs.length > 0 ? wSongs : lSongs;
    out[prevIdx] = {
      id: winner.id,
      name: winner.name || loser.name,
      kind: winner.kind ?? loser.kind ?? 'lx',
      songs,
      songIds: songs.map(songKey),
      pcTracks: winner.pcTracks ?? loser.pcTracks,
      customCover: (winner.customCover || '').trim() || (loser.customCover || '').trim(),
      createdAt: Math.min(prev.createdAt || Date.now(), item.createdAt || Date.now()),
      updatedAt: Math.max(prev.updatedAt || 0, item.updatedAt || 0),
      isFavorite: false,
      warning: winner.warning,
    };
  }
  return out;
}

export function normalizePlaylists(lists: MusicPlaylist[]): MusicPlaylist[] {
  const deduped = deduplicateCloudPlaylists(lists);
  let favCount = 0;
  for (const item of deduped) {
    if (item && Boolean(item.isFavorite)) favCount += 1;
  }
  if (favCount === 0) {
    let promoted = false;
    return deduped.map((item: MusicPlaylist): MusicPlaylist => {
      if (!promoted && (item.name === '我喜欢的' || item.name === '我的收藏')) {
        promoted = true;
        return clonePlaylistWithFavorite(item, true, '我的收藏');
      }
      return item;
    });
  }
  let keptPrimary = false;
  return deduped.map((item: MusicPlaylist): MusicPlaylist => {
    if (!Boolean(item.isFavorite)) return item;
    if (!keptPrimary) {
      keptPrimary = true;
      const normalizedName = !item.name.trim() || item.name === '我喜欢的' ? '我的收藏' : item.name;
      return normalizedName === item.name ? item : clonePlaylistWithFavorite(item, true, normalizedName);
    }
    return clonePlaylistWithFavorite(item, false, item.name);
  });
}

export function mergeSyncPlaylists(current: MusicPlaylist[], incoming: MusicPlaylist[]): MusicPlaylist[] {
  const merged: MusicPlaylist[] = normalizePlaylists(current);
  const normalizedIncoming: MusicPlaylist[] = normalizePlaylists(incoming);
  for (const rawItem of normalizedIncoming) {
    const itemIsFav = Boolean(rawItem.isFavorite);
    const favDisplayName = !rawItem.name || rawItem.name === '我喜欢的' ? '我的收藏' : rawItem.name;
    const item: MusicPlaylist = itemIsFav ? {
      id: rawItem.id, name: favDisplayName, kind: rawItem.kind ?? 'lx',
      songs: rawItem.songs ?? [], pcTracks: rawItem.pcTracks, customCover: rawItem.customCover ?? '',
      songIds: (rawItem.songs ?? []).map(songKey), createdAt: rawItem.createdAt, updatedAt: rawItem.updatedAt,
      isFavorite: true, warning: rawItem.warning
    } : rawItem;
    const idx = merged.findIndex((existing: MusicPlaylist) => {
      const existingIsFav = Boolean(existing.isFavorite);
      return (itemIsFav && existingIsFav) || (!itemIsFav && !existingIsFav && existing.id === item.id);
    });
    if (idx < 0) {
      if (merged.length < 100) merged.push(item);
      continue;
    }
    const existing = merged[idx];
    if (itemIsFav) {
      const incomingSongs = item.songs ?? [];
      const existingSongs = existing.songs ?? [];
      if (!incomingSongs.length && existingSongs.length) continue;
      const primary = (item.updatedAt || 0) >= (existing.updatedAt || 0) ? incomingSongs : existingSongs;
      const secondary = primary === incomingSongs ? existingSongs : incomingSongs;
      const seen = new Set<string>();
      const combined: Song[] = [];
      for (const s of primary) {
        const k = songKey(s);
        if (!seen.has(k)) { seen.add(k); combined.push(s); }
      }
      for (const s of secondary) {
        const k = songKey(s);
        if (!seen.has(k)) { seen.add(k); combined.push(s); }
      }
      const resolvedFavName = item.name && item.name !== '我喜欢的' ? item.name : (existing.name && existing.name !== '我喜欢的' ? existing.name : '我的收藏');
      merged[idx] = {
        id: existing.id,
        name: resolvedFavName,
        kind: 'lx',
        songs: combined,
        pcTracks: item.pcTracks ?? existing.pcTracks,
        customCover: item.customCover || existing.customCover || '',
        songIds: combined.map(songKey),
        createdAt: existing.createdAt,
        updatedAt: Math.max(existing.updatedAt || 0, item.updatedAt || 0),
        isFavorite: true,
        warning: item.warning,
      };
      continue;
    }
    const remoteTs = item.updatedAt || 0;
    const localTs = existing.updatedAt || 0;
    if (remoteTs > localTs) {
      merged[idx] = { id: existing.id, name: item.name, kind: item.kind ?? 'lx', songs: item.songs ?? [], pcTracks: item.pcTracks, customCover: item.customCover || existing.customCover || '', songIds: (item.songs ?? []).map(songKey), createdAt: existing.createdAt, updatedAt: item.updatedAt, isFavorite: false, warning: item.warning };
    } else if (remoteTs === localTs) {
      const seen = new Set<string>();
      const combined: Song[] = [];
      for (const s of (existing.songs ?? [])) {
        const k = songKey(s);
        if (!seen.has(k)) { seen.add(k); combined.push(s); }
      }
      for (const s of (item.songs ?? [])) {
        const k = songKey(s);
        if (!seen.has(k)) { seen.add(k); combined.push(s); }
      }
      merged[idx] = {
        id: existing.id,
        name: existing.name,
        kind: existing.kind ?? 'lx',
        songs: combined,
        pcTracks: existing.pcTracks ?? item.pcTracks,
        customCover: existing.customCover || item.customCover || '',
        songIds: combined.map(songKey),
        createdAt: existing.createdAt,
        updatedAt: localTs,
        isFavorite: false,
        warning: existing.warning,
      };
    } else if (!existing.customCover && item.customCover) {
      merged[idx] = {
        id: existing.id,
        name: existing.name,
        kind: existing.kind ?? 'lx',
        songs: existing.songs ?? [],
        pcTracks: existing.pcTracks,
        customCover: item.customCover,
        songIds: existing.songIds ?? (existing.songs ?? []).map(songKey),
        createdAt: existing.createdAt,
        updatedAt: localTs,
        isFavorite: false,
        warning: existing.warning,
      };
    }
  }
  return merged;
}

function fnvHash32(text: string, seed: number): string {
  let h = seed >>> 0;
  for (let i = 0; i < text.length; i += 1) {
    h = Math.imul((h ^ text.charCodeAt(i)) >>> 0, 0x01000193) >>> 0;
  }
  return h.toString(16).padStart(8, '0');
}

/** 跨三端（Windows / Android / HarmonyOS）逐比特一致的 16 位十六进制歌单状态摘要。 */
export function computeSyncDigest(playlists: MusicPlaylist[]): string {
  const entries: string[] = [];
  for (const list of normalizePlaylists(playlists)) {
    if (!list) continue;
    if (list.kind === 'local' || list.kind === 'recent') continue;
    const isFav = Boolean(list.isFavorite);
    const canonId = isFav ? '__fav__' : (list.id || '').trim();
    if (!canonId) continue;
    const canonName = isFav ? '我的收藏' : (list.name || '').trim();
    const keySet = new Set<string>();
    for (const song of (list.songs ?? [])) {
      if (song && song.id) {
        keySet.add(`${song.source || 'kw'}:${song.id}`);
      }
    }
    const sortedKeys = Array.from(keySet).sort((a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0));
    const coverStr = (list.customCover || '').trim();
    const coverTag = coverStr ? fnvHash32(coverStr, 0x811c9dc5) : '';
    entries.push(`${canonId}\t${canonName}\t${coverTag}\t${sortedKeys.join(',')}`);
  }
  entries.sort((a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0));
  const canonical = entries.join('\n');
  return fnvHash32(canonical, 0x811c9dc5) + fnvHash32(canonical, 0x050c5d1f);
}

/** 验证同步/持久化数据并保留 PC 的本地歌单，不丢失无法在移动端解析的文件引用。 */
export function parsePlaylists(json: string, imported: boolean = false): MusicPlaylist[] {
  const data = JSON.parse(json) as MusicPlaylist[];
  if (!Array.isArray(data)) throw new Error('歌单格式错误');
  for (const playlist of data) {
    if (!playlist || typeof playlist.id !== 'string' || typeof playlist.name !== 'string') throw new Error('歌单缺少名称或标识');
    if (imported) {
      playlist.isFavorite = false;
    } else if (playlist.isFavorite && (!playlist.name.trim() || playlist.name === '我喜欢的')) {
      playlist.name = '我的收藏';
    }
    if (playlist.songs !== undefined) {
      if (!Array.isArray(playlist.songs)) throw new Error('歌曲列表格式错误');
      for (const song of playlist.songs) {
        if (!song || typeof song.id !== 'string' || typeof song.name !== 'string' || !['kw', 'kg', 'wy', 'tx', 'mg', 'qishui', 'hw', 'local'].includes(song.source ?? 'kw')) throw new Error('歌曲身份错误');
      }
    }
  }
  return imported ? data : normalizePlaylists(data);
}
