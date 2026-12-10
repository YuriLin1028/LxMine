'use strict';

// LX 内置源（QQ 音乐）搜索：使用公开的 client_search_cp 接口（new_json），只做搜索。
// 播放地址仍由用户的自定义源提供。

function decodeEntities(value) {
  return String(value ?? '')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'");
}

function mapQQItems(list) {
  const items = [];
  for (const song of Array.isArray(list) ? list : []) {
    if (!song) continue;
    const id = song.mid ?? song.songmid;
    if (!id) continue;
    const singers = Array.isArray(song.singer) ? song.singer.map(artist => artist?.name).filter(Boolean) : [];
    const album = song.album ?? {};
    const albumMid = String(album.mid || album.pmid || song.albummid || '').trim();
    const file = song.file ?? {};
    const mediaMid = String(file.media_mid || song.strMediaMid || '').trim();
    const songIdVal = song.id ?? song.songid;
    const qualitys = ['128k'];
    if (file.size_320mp3 || file.size_320 || !Object.keys(file).length) qualitys.push('320k');
    if (file.size_flac || file.size_ape || file.size_hires) qualitys.push('flac');
    items.push({
      id: String(id),
      name: decodeEntities(song.name || song.songname || song.title || ''),
      singer: singers.join('、'),
      albumName: decodeEntities(album.name || song.albumname || ''),
      albumId: albumMid,
      durationMs: (Number(song.interval) || 0) * 1000,
      qualitys,
      source: 'tx',
      ...(mediaMid ? { strMediaMid: mediaMid } : {}),
      ...(songIdVal ? { songId: String(songIdVal) } : {}),
      coverUrl: albumMid ? `https://y.gtimg.cn/music/photo_new/T002R500x500M000${albumMid}.jpg` : '',
    });
  }
  return items;
}

const CHROME_UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

function parseJsonpOrJson(text) {
  const trimmed = String(text || '').trim().replace(/^[a-zA-Z0-9_$.]+\(([\s\S]*)\)\s*;?$/, '$1');
  return JSON.parse(trimmed);
}

async function fetchJsonWithTimeout(url, options, fetchImpl, timeoutMs) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(new Error('QQ search timeout')), timeoutMs);
  try {
    const response = await fetchImpl(url, { ...options, signal: controller.signal });
    if (!response.ok) throw new Error(`QQ search failed: HTTP ${response.status}`);
    return parseJsonpOrJson(await response.text());
  } finally {
    clearTimeout(timer);
  }
}

async function searchQQViaClientCp(query, page, limit, tCode, fetchImpl, timeoutMs, cookie, host = 'https://shc.y.qq.com') {
  const params = new URLSearchParams({
    w: query,
    format: 'json',
    outCharset: 'utf-8',
    inCharset: 'utf8',
    n: String(limit),
    p: String(page),
    new_json: '1',
    cr: '1',
    t: String(tCode),
    aggr: '1',
    lossless: '0',
    flag_qc: '0',
    g_tk: '5381',
  });
  const headers = { 'User-Agent': CHROME_UA, Referer: 'https://y.qq.com/' };
  if (cookie) headers.Cookie = cookie;
  const json = await fetchJsonWithTimeout(
    `${host}/soso/fcgi-bin/client_search_cp?${params.toString()}`,
    { headers },
    fetchImpl,
    timeoutMs,
  );
  if (!json || json.code !== 0) throw new Error('QQ client_search_cp rejected');
  const bucket = tCode === 7 ? json.data?.lyric : json.data?.song;
  const items = mapQQItems(bucket?.list);
  const total = Number(bucket?.totalnum);
  return { items, total: Number.isFinite(total) ? total : items.length };
}

async function searchQQViaMusicu(query, page, limit, searchType, fetchImpl, timeoutMs, cookie) {
  const headers = { 'Content-Type': 'application/json; charset=utf-8', 'User-Agent': CHROME_UA, Referer: 'https://y.qq.com/' };
  if (cookie) headers.Cookie = cookie;
  const body = JSON.stringify({
    comm: { ct: '19', cv: '1859', uin: '0' },
    req: {
      method: 'DoSearchForQQMusicDesktop',
      module: 'music.search.SearchCgiService',
      param: { grp: 1, num_per_page: limit, page_num: page, query, search_type: searchType },
    },
  });
  const json = await fetchJsonWithTimeout('https://u.y.qq.com/cgi-bin/musicu.fcg', { method: 'POST', headers, body }, fetchImpl, timeoutMs);
  if (!json || !json.req || json.req.code !== 0) throw new Error('QQ musicu rejected');
  const bodyObj = json.req.data?.body || {};
  const list = searchType === 7
    ? (bodyObj.lyrics?.list || bodyObj.song?.list)
    : bodyObj.song?.list;
  if (!Array.isArray(list)) throw new Error('QQ musicu empty');
  const items = mapQQItems(list);
  const total = Number(json.req.data?.meta?.sum ?? json.req.data?.meta?.estimate_sum);
  return { items, total: Number.isFinite(total) && total > 0 ? total : items.length };
}

async function searchQQViaLegacyCp(query, page, limit, fetchImpl, timeoutMs, cookie) {
  const params = new URLSearchParams({
    w: query,
    format: 'json',
    outCharset: 'utf-8',
    inCharset: 'utf8',
    n: String(limit),
    perpage: String(limit),
    p: String(page),
    new_json: '1',
    cr: '1',
    t: '0',
    g_tk: '5381',
  });
  const headers = { 'User-Agent': CHROME_UA, Referer: 'https://y.qq.com/' };
  if (cookie) headers.Cookie = cookie;
  const json = await fetchJsonWithTimeout(
    `https://c.y.qq.com/soso/fcgi-bin/search_for_qq_cp?${params.toString()}`,
    { headers },
    fetchImpl,
    timeoutMs,
  );
  if (!json || json.code !== 0) throw new Error('QQ legacy search rejected');
  const items = mapQQItems(json.data?.song?.list);
  const total = Number(json.data?.song?.totalnum);
  return { items, total: Number.isFinite(total) ? total : items.length };
}

async function searchQQ(options) {
  const { query, page = 1, limit = 30, fetchImpl = globalThis.fetch, timeoutMs = 8_000, cookie = '' } = options;
  const attemptMs = Math.min(timeoutMs, 7_500);
  const race = [
    searchQQViaMusicu(query, page, limit, 0, fetchImpl, attemptMs, cookie),
    searchQQViaLegacyCp(query, page, limit, fetchImpl, attemptMs, cookie),
    searchQQViaClientCp(query, page, limit, 0, fetchImpl, attemptMs, cookie, 'https://shc.y.qq.com'),
    searchQQViaClientCp(query, page, limit, 0, fetchImpl, attemptMs, cookie, 'https://c.y.qq.com'),
  ].map(p => p.then(res => {
    if (!res || (!res.items.length && page === 1)) throw new Error('empty');
    return res;
  }));
  try {
    const win = await Promise.any(race);
    return { ...win, page, limit, source: 'tx' };
  } catch (aggErr) {
    // Allow genuine 0-hit result if any endpoint answered HTTP 200 with code=0
    const settled = await Promise.allSettled([
      searchQQViaLegacyCp(query, page, limit, fetchImpl, 5000, cookie),
      searchQQViaMusicu(query, page, limit, 0, fetchImpl, 5000, cookie),
    ]);
    for (const s of settled) {
      if (s.status === 'fulfilled' && s.value) return { ...s.value, page, limit, source: 'tx' };
    }
    throw (aggErr && aggErr.errors && aggErr.errors[0]) || new Error('QQ 音乐搜索暂时不可用');
  }
}

async function searchQQLyrics(options) {
  const { query, page = 1, limit = 15, fetchImpl = globalThis.fetch, timeoutMs = 7_500, cookie = '' } = options;
  const attemptMs = Math.min(timeoutMs, 6_500);
  const race = [
    searchQQViaMusicu(query, page, limit, 7, fetchImpl, attemptMs, cookie),
    searchQQViaClientCp(query, page, limit, 7, fetchImpl, attemptMs, cookie, 'https://shc.y.qq.com'),
    searchQQViaClientCp(query, page, limit, 7, fetchImpl, attemptMs, cookie, 'https://c.y.qq.com'),
  ].map(p => p.then(res => {
    if (!res || !res.items.length) throw new Error('empty');
    return res;
  }));
  try {
    const win = await Promise.any(race);
    return { ...win, page, limit, source: 'tx' };
  } catch (_) {
    return { items: [], total: 0, page, limit, source: 'tx' };
  }
}

module.exports = {
  searchQQ,
  searchQQLyrics,
  mapQQItems,
};
