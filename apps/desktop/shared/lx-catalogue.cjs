/* LxMine public catalogue metadata, shared by desktop and ArkWeb. */
(function(root){ 'use strict';
function createCatalogue(io) {
const json = io.json;
function clean(value) { return String(value || '').replace(/<[^>]*>/g, '').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;/g, "'"); }
function httpsCover(value) { return clean(value).replace('{size}', '400').replace(/^\/\//, 'https://').replace(/^http:/, 'https:'); }
function txAlbumCover(mid) { return mid ? `https://y.gtimg.cn/music/photo_new/T002R500x500M000${mid}.jpg` : ''; }
function txSingerCover(mid) { return mid ? `https://y.gtimg.cn/music/photo_new/T001R300x300M000${mid}.jpg` : ''; }
function txSong(song) {
  const mid = String(song.mid || song.songmid || '').trim();
  if (!mid) return null;
  const singers = Array.isArray(song.singer) ? song.singer.map(a => clean(a && a.name)).filter(Boolean) : [];
  const album = song.album || {};
  const albumMid = String(album.mid || album.pmid || song.albummid || '').trim();
  const file = song.file || {};
  const qualitys = ['128k', '320k'];
  if (file.size_flac || file.size_ape || file.size_hires) qualitys.push('flac');
  return {
    source: 'tx',
    id: mid,
    name: clean(song.name || song.title || song.songname || ''),
    singer: singers.join('、'),
    albumName: clean(album.name || song.albumname || ''),
    albumId: albumMid,
    coverUrl: txAlbumCover(albumMid),
    durationMs: (Number(song.interval) || 0) * 1000,
    qualitys,
    ...(file.media_mid ? { strMediaMid: String(file.media_mid) } : {}),
    ...(song.id || song.songid ? { songId: String(song.id || song.songid) } : {}),
  };
}
async function txMusicuSearch(query, searchType, page, limit) {
  const body = JSON.stringify({
    comm: { ct: '19', cv: '1859', uin: '0' },
    req: {
      method: 'DoSearchForQQMusicDesktop',
      module: 'music.search.SearchCgiService',
      param: { grp: 1, num_per_page: limit, page_num: page, query, search_type: searchType },
    },
  });
  const doc = await json('https://u.y.qq.com/cgi-bin/musicu.fcg', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Referer: 'https://y.qq.com/' },
    body,
  });
  return doc?.req?.data?.body || {};
}
async function searchPlaylists({ query, source, page = 1, limit = 20 }) {
  let items, total;
  if (source === 'kw') {
    const result = await json('https://search.kuwo.cn/r.s?' + new URLSearchParams({ all: query, pn: String(page - 1), rn: String(limit), rformat: 'json', encoding: 'utf8', ver: 'mbox', ft: 'playlist', pay: '0' }));
    items = (result.abslist || []).map(item => ({ id: String(item.playlistid || item.PLAYLISTID || item.id), name: clean(item.name || item.NAME), cover: httpsCover(item.pic || item.picurl || item.img || ''), artist: clean(item.nickname || item.uname || item.username), count: Number(item.total || item.songnum) || 0 }));
    total = Number(result.TOTAL || result.total) || items.length;
  } else if (source === 'tx') {
    let rawList = [];
    let rawTotal = 0;
    try {
      const result = await json('https://c.y.qq.com/soso/fcgi-bin/client_music_search_songlist?' + new URLSearchParams({ page_no: String(page - 1), num_per_page: String(limit), format: 'json', query, remoteplace: 'txt.yqq.playlist', inCharset: 'utf8', outCharset: 'utf-8' }), { headers: { Referer: 'https://y.qq.com/portal/search.html' } });
      if (result && result.code === 0 && Array.isArray(result.data?.list)) {
        rawList = result.data.list;
        rawTotal = Number(result.data?.sum) || rawList.length;
      }
    } catch (_) {}
    if (!rawList.length) {
      const b = await txMusicuSearch(query, 3, page, limit);
      rawList = Array.isArray(b.songlist?.list) ? b.songlist.list : [];
      rawTotal = Number(b.songlist?.totalnum) || rawList.length;
    }
    items = rawList.map(item => ({ id: String(item.dissid || item.tid || ''), name: clean(item.dissname || item.name), cover: httpsCover(item.imgurl || item.logo || ''), artist: clean(item.creator?.name || item.creator?.nickname || ''), count: Number(item.song_count || item.songnum) || 0 }));
    total = rawTotal || items.length;
  } else if (source === 'kg') {
    const result = await json('https://msearchretry.kugou.com/api/v3/search/special?' + new URLSearchParams({ keyword: query, page: String(page), pagesize: String(limit), showtype: '10', filter: '0', version: '7910', sver: '2' }));
    if (result.errcode) throw new Error('酷狗歌单检索暂时不可用');
    items = (result.data?.info || []).map(item => ({ id: String(item.specialid), name: clean(item.specialname), cover: httpsCover(item.imgurl || ''), artist: clean(item.nickname), count: Number(item.songcount) || 0 })); total = Number(result.data?.total) || items.length;
  } else {
    const result = await json('https://music.163.com/api/cloudsearch/pc?' + new URLSearchParams({ s: query, type: '1000', offset: String((page - 1) * limit), limit: String(limit) }), { headers: { Referer: 'https://music.163.com/' } })
      .catch(() => json('https://music.163.com/api/search/get/web?' + new URLSearchParams({ s: query, type: '1000', offset: String((page - 1) * limit), limit: String(limit) }), { headers: { Referer: 'https://music.163.com/' } }));
    if (result.code !== 200) throw new Error('网易云歌单检索暂时不可用');
    items = (result.result?.playlists || []).map(item => ({ id: String(item.id), name: clean(item.name), cover: httpsCover(item.coverImgUrl || ''), artist: clean(item.creator?.nickname), count: Number(item.trackCount) || 0 })); total = Number(result.result?.playlistCount) || items.length;
  }
  return { source, type: 'songlist', page, limit, total, items: items.filter(item => item.id && item.id !== 'undefined' && item.name).map(item => ({ ...item, source, kind: 'songlist' })) };
}

async function searchQQEntities({ query, type, page = 1, limit = 20 }) {
  const headers = { Referer: 'https://y.qq.com/' };
  const fetchCp = async (tCode) => {
    const params = new URLSearchParams({ w: query, format: 'json', outCharset: 'utf-8', inCharset: 'utf8', n: String(limit), p: String(page), new_json: '1', cr: '1', t: String(tCode), aggr: '1', g_tk: '5381' });
    for (const url of [
      'https://shc.y.qq.com/soso/fcgi-bin/client_search_cp?' + params.toString(),
      'https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp?' + params.toString(),
      'https://c.y.qq.com/soso/fcgi-bin/client_search_cp?' + params.toString(),
    ]) {
      try {
        const res = await json(url, { headers });
        if (res && res.code === 0) return res;
      } catch (_) {}
    }
    return null;
  };
  if (type === 'album') {
    const items = [];
    const seen = new Set();
    let total = 0;
    try {
      const b = await txMusicuSearch(query, 2, page, limit);
      const list = Array.isArray(b.album?.list) ? b.album.list : [];
      for (const item of list) {
        const mid = String(item.albumMID || item.albumMid || item.mid || '').trim();
        const id = mid || String(item.albumID || item.id || '');
        const name = clean(item.albumName || item.name);
        if (!id || !name || seen.has(id)) continue;
        seen.add(id);
        items.push({ id, name, cover: httpsCover(item.albumPic || txAlbumCover(mid)), artist: clean(item.singerName || (item.singer_list || []).map(s => s && s.name).filter(Boolean).join('、')), source: 'tx', kind: 'album' });
      }
      total = Number(b.album?.totalnum) || items.length;
    } catch (_) {}
    if (!items.length) {
      const result = await fetchCp(8);
      for (const item of result?.data?.album?.list || []) {
        const mid = String(item.albumMID || item.albumMid || '').trim();
        const id = mid || String(item.albumID || '');
        const name = clean(item.albumName || item.name);
        if (!id || !name || seen.has(id)) continue;
        seen.add(id);
        items.push({ id, name, cover: httpsCover(item.albumPic || txAlbumCover(mid)), artist: clean(item.singerName || (item.singer_list || []).map(s => s && s.name).filter(Boolean).join('、')), source: 'tx', kind: 'album' });
      }
      total = Number(result?.data?.album?.totalnum) || items.length;
    }
    if (!items.length && page === 1) {
      try {
        const sb = await json('https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg?' + new URLSearchParams({ key: query, format: 'json' }), { headers });
        for (const item of sb?.data?.album?.itemlist || []) {
          const mid = String(item.mid || '').trim();
          const id = mid || String(item.id || '');
          const name = clean(item.name);
          if (!id || !name || seen.has(id)) continue;
          seen.add(id);
          items.push({ id, name, cover: httpsCover(item.pic || txAlbumCover(mid)), artist: clean(item.singer), source: 'tx', kind: 'album' });
        }
        total = items.length;
      } catch (_) {}
    }
    if (!items.length) {
      const songRes = await fetchCp(0);
      for (const song of songRes?.data?.song?.list || []) {
        const mid = String(song?.album?.mid || song?.albummid || '').trim();
        const name = clean(song?.album?.name || song?.albumname);
        if (!mid || !name || seen.has(mid)) continue;
        seen.add(mid);
        const artist = (Array.isArray(song.singer) ? song.singer : []).map(s => s && s.name).filter(Boolean).join('、');
        items.push({ id: mid, name, cover: txAlbumCover(mid), artist: clean(artist), source: 'tx', kind: 'album' });
      }
      total = items.length;
    }
    return { source: 'tx', type, page, limit, total: total || items.length, items };
  }
  if (type === 'lyric') {
    let rawList = [];
    let total = 0;
    try {
      const b = await txMusicuSearch(query, 7, page, limit);
      rawList = Array.isArray(b.lyrics?.list) ? b.lyrics.list : (Array.isArray(b.song?.list) ? b.song.list : []);
      total = Number(b.lyrics?.totalnum || b.song?.totalnum) || rawList.length;
    } catch (_) {}
    if (!rawList.length) {
      const result = await fetchCp(7);
      rawList = result?.data?.lyric?.list || [];
      total = Number(result?.data?.lyric?.totalnum) || rawList.length;
    }
    const items = rawList.map(item => {
      const mapped = txSong(item);
      if (!mapped) return null;
      return {
        id: mapped.id,
        name: mapped.name,
        cover: mapped.coverUrl,
        artist: mapped.singer,
        lyricSnippet: clean(item.content || '').split(/\r?\n/).find(l => l.trim().length > 0) || '',
        source: 'tx',
        kind: 'lyric',
        song: mapped,
      };
    }).filter(Boolean);
    return { source: 'tx', type, page, limit, total: total || items.length, items };
  }
  if (type === 'artist') {
    const items = [];
    const seen = new Set();
    try {
      const b = await txMusicuSearch(query, 1, page, limit);
      for (const s of Array.isArray(b.singer?.list) ? b.singer.list : []) {
        const mid = String(s.singerMID || s.singer_mid || '').trim();
        if (!mid || seen.has(mid)) continue;
        seen.add(mid);
        items.push({ id: mid, name: clean(s.singerName || s.singer_name), cover: httpsCover(s.singerPic || txSingerCover(mid)), artist: `${Number(s.songNum || s.song_num || 0) || ''} 首单曲`.trim(), source: 'tx', kind: 'artist' });
      }
    } catch (_) {}
    if (!items.length && page === 1) {
      try {
        const sb = await json('https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg?' + new URLSearchParams({ key: query, format: 'json' }), { headers });
        for (const s of sb?.data?.singer?.itemlist || []) {
          const mid = String(s.mid || '').trim();
          const name = clean(s.name);
          if (!mid || !name || seen.has(mid)) continue;
          seen.add(mid);
          items.push({ id: mid, name, cover: httpsCover(s.pic || txSingerCover(mid)), artist: 'QQ 音乐歌手', source: 'tx', kind: 'artist' });
        }
      } catch (_) {}
    }
    if (!items.length) {
      const result = await fetchCp(0);
      const zhida = result?.data?.zhida?.zhida_singer;
      if (zhida && zhida.singerMID) {
        const mid = String(zhida.singerMID);
        seen.add(mid);
        items.push({ id: mid, name: clean(zhida.singerName), cover: httpsCover(zhida.singerPic || txSingerCover(mid)), artist: 'QQ 音乐歌手', source: 'tx', kind: 'artist' });
      }
      for (const song of result?.data?.song?.list || []) {
        for (const s of Array.isArray(song.singer) ? song.singer : []) {
          const mid = String(s && s.mid || '').trim();
          const name = clean(s && s.name);
          if (!mid || !name || seen.has(mid)) continue;
          seen.add(mid);
          items.push({ id: mid, name, cover: txSingerCover(mid), artist: 'QQ 音乐歌手', source: 'tx', kind: 'artist' });
        }
      }
    }
    return { source: 'tx', type, page, limit, total: items.length, items };
  }
  throw new Error('此平台暂未提供该类型的公开检索');
}

async function searchEntities({ query, source, type, page = 1, limit = 20 }) {
  if (type === 'songlist') return searchPlaylists({ query, source, page, limit });
  if (source === 'tx') return searchQQEntities({ query, type, page, limit });
  if (source !== 'wy') throw new Error('此平台暂未提供该类型的公开检索');
  const codes = { artist: '100', album: '10', lyric: '1006', podcast: '1009' };
  if (!codes[type]) throw new Error('不支持的检索类型');
  const result = await json('https://music.163.com/api/cloudsearch/pc?' + new URLSearchParams({ s: query, type: codes[type], offset: String((page - 1) * limit), limit: String(limit) }), { headers: { Referer: 'https://music.163.com/' } })
    .catch(() => json('https://music.163.com/api/search/get/web?' + new URLSearchParams({ s: query, type: codes[type], offset: String((page - 1) * limit), limit: String(limit) }), { headers: { Referer: 'https://music.163.com/' } }));
  if (result.code !== 200) throw new Error('检索暂时不可用');
  const data = result.result || {};
  const keys = { artist: ['artists', 'artistCount'], album: ['albums', 'albumCount'], lyric: ['songs', 'songCount'], podcast: ['djRadios', 'djRadiosCount'] }[type];
  const items = (data[keys[0]] || []).map(item => ({ id: String(item.id), name: clean(item.name), cover: httpsCover(item.picUrl || item.img1v1Url || item.cover || item.album?.picUrl || item.al?.picUrl || ''), artist: clean(item.artist?.name || item.dj?.nickname || (item.artists || item.ar || []).map(artist => artist.name).join('、')), source, kind: type, ...(type === 'lyric' ? { song: wySong(item) } : {}) }));
  return { source, type, page, limit, total: Number(data[keys[1]]) || items.length, items };
}

function wySong(item) {
  const album = item.al || item.album || {};
  return { source: 'wy', id: String(item.id), name: clean(item.name), singer: (item.ar || item.artists || []).map(artist => clean(artist.name)).join('、'),
    albumName: clean(album.name), albumId: String(album.id || ''), coverUrl: httpsCover(album.picUrl || item.picUrl || ''), durationMs: Number(item.dt || item.duration) || 0, qualitys: ['128k', '320k', 'flac'] };
}
async function entityTracks({ id, source, kind, page = 1, limit = 50, all = false }) {
  if(all&&kind!=='album') {
    const collect=io.collectAll||(typeof module!=='undefined'&&module.exports?require('../public/lxmine/pagination.js').collectAll:root.LxPagination.collectAll);
    return collect((next,size)=>entityTracks({id,source,kind,page:next,limit:size}),{limit});
  }
  if (source === 'tx') {
    const headers = { Referer: 'https://y.qq.com/' };
    if (kind === 'album') {
      const data = await json('https://c.y.qq.com/v8/fcg-bin/fcg_v8_album_info_cp.fcg?' + new URLSearchParams({ albummid: String(id), format: 'json', inCharset: 'utf8', outCharset: 'utf-8' }), { headers });
      const songs = (data?.data?.list || []).map(s => txSong({ ...s, mid: s.songmid, name: s.songname, album: { mid: s.albummid || id, name: s.albumname } })).filter(Boolean);
      return { items: songs, total: songs.length, page: 1, limit: songs.length || limit, hasMore: false };
    }
    if (kind === 'artist') {
      const begin = (page - 1) * limit;
      const data = await json('https://c.y.qq.com/v8/fcg-bin/fcg_v8_singer_track_cp.fcg?' + new URLSearchParams({ singermid: String(id), order: 'listen', begin: String(begin), num: String(limit), songstatus: '1', format: 'json' }), { headers });
      const list = data?.data?.list || [];
      const songs = list.map(entry => {
        const s = entry && entry.musicData ? entry.musicData : entry;
        return s ? txSong({ ...s, mid: s.songmid || s.mid, name: s.songname || s.name, album: { mid: s.albummid || '', name: s.albumname || '' } }) : null;
      }).filter(Boolean);
      const total = Number(data?.data?.total) || songs.length;
      return { items: songs, total, page, limit, hasMore: begin + songs.length < total };
    }
    throw new Error('此平台暂未开放该详情类型');
  }
  if (source !== 'wy') throw new Error('此平台暂未开放该详情类型');
  let data, songs, total;
  const headers = { Referer: 'https://music.163.com/' };
  if (kind === 'artist') {
    data = await json('https://music.163.com/api/v1/artist/songs?' + new URLSearchParams({id,order:'hot',offset:String((page-1)*limit),limit:String(limit)}), { headers });
    songs = data.songs || []; total = Number(data.total) || songs.length;
  } else if (kind === 'album') {
    data = await json('https://music.163.com/api/album/' + encodeURIComponent(id), { headers });
    songs = data.songs || data.album?.songs || []; total = songs.length;
  } else if (kind === 'podcast') {
    data = await json('https://music.163.com/api/dj/program/byradio?radioId=' + encodeURIComponent(id) + '&limit=' + limit + '&offset=' + ((page - 1) * limit), { headers });
    songs = (data.programs || []).map(program => ({ ...program.mainSong, name: program.name, album: { name: program.radio?.name, picUrl: program.coverUrl } }));
    total = Number(data.count) || songs.length;
  } else throw new Error('不支持的详情类型');
  if (data.code !== 200) throw new Error('公开详情暂不可用');
  return { items: songs.map(wySong), total, page, limit, ...(typeof data.more==='boolean'?{hasMore:data.more}:{}) };
}

return { searchEntities, entityTracks };
}
const api={createCatalogue};if(typeof module!=='undefined'&&module.exports)module.exports=api;else root.LxCatalogue=api;
})(typeof window!=='undefined'?window:globalThis);
