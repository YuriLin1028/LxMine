/* LxMine PC renderer — tablet-first layout, rewritten on top of the existing
   Electron IPC/LX source backend. */
(function () {
  'use strict';

  const $ = (sel, root) => (root || document).querySelector(sel);
  const $$ = (sel, root) => Array.from((root || document).querySelectorAll(sel));
  const audio = $('#audio');
  const audioB = $('#audio-b');
  const STORE_KEY = 'lxmine.pc.v1';
  const MINE_STYLES = [
    ['smart-auto', '随声绘色'],
    ['off', '关闭动效'],
    ['mine-0', 'emily专辑封面'], ['mine-1', '滚筒'], ['mine-2', '星球'], ['mine-3', '虚空'],
    ['mine-4', '唱片'], ['mine-5', '星河'], ['mine-6', '安魂'], ['mine-7', '音域回响 · 地形'],
    ['mine-8', '音域回响 · 工坊'], ['mine-9', '月蚀圣环'], ['mine-10', '雨幕霓虹'],
    ['mine-11', '折光蝶群'], ['mine-12', '深海绽放'],
    ['folia-partita', 'Folia · 云阶'], ['folia-pendolo', 'Folia · Pendolo'],
    ['folia-diorama', 'Folia · 镜台'], ['folia-fume', 'Folia · Fume'],
    ['folia-sonnet', 'Folia · 商籁'], ['folia-tempera', 'Folia · 凝彩'],
    ['folia-lumiere', 'Folia · 绘光'], ['folia-monet', 'Folia · Monet'],
    ['folia-cadenza', 'Folia · Mindscape'], ['folia-claddagh', 'Folia · Claddagh'],
    ['folia-tilt', 'Folia · Tilt'], ['folia-classic', 'Folia · Luminous'],
    ['folia-cappella', 'Folia · Cappella']
  ];
  const PLATFORMS = [
    ['all', '聚合', 'all'], ['tx', 'QQ 音乐', 'qq'], ['wy', '网易云音乐', 'netease'], ['kg', '酷狗音乐', 'kugou'], ['kw', '酷我音乐', 'kuwo']
  ];
  const KIND_TABS = [['music', '综合'], ['songlist', '歌单'], ['artist', '歌手'], ['album', '专辑'], ['lyric', '歌词'], ['podcast', '播客']];
  const PROVIDER_LABEL = { kuwo: '酷我音乐', kugou: '酷狗音乐', netease: '网易云音乐', qq: 'QQ 音乐', migu: '咪咕音乐', qishui: '汽水音乐', huawei: '华为音乐', local: '本地', mineradio: 'LxMine' };
  const SOURCE_OF_PROVIDER = { kuwo: 'kw', kugou: 'kg', netease: 'wy', qq: 'tx', migu: 'mg', qishui: 'qishui', huawei: 'hw', local: 'local' };
  const PROVIDER_OF_SOURCE = { kw: 'kuwo', kg: 'kugou', wy: 'netease', tx: 'qq', mg: 'migu', qishui: 'qishui', hw: 'huawei', local: 'local' };
  const SEARCH_SOURCES = ['kw', 'kg', 'wy', 'tx'];

  function canonicalSoundfieldSource(song) {
    if (!song) return 'wy';
    const raw = String(song.lxSource || SOURCE_OF_PROVIDER[song.provider] || song.source || song.provider || 'wy').trim().toLowerCase();
    return SOURCE_OF_PROVIDER[raw] || (PROVIDER_OF_SOURCE[raw] ? raw : 'wy');
  }
  function buildSoundfieldWireSong(song) {
    if (!song) return null;
    const src = canonicalSoundfieldSource(song);
    const singerStr = String(song.singer || song.artist || '').trim();
    const coverStr = rawCoverOf(song);
    const hashes = {};
    if (song.hashes && typeof song.hashes === 'object' && !Array.isArray(song.hashes)) {
      for (const [k, v] of Object.entries(song.hashes)) {
        if (k && typeof v === 'string' && v.trim()) hashes[k] = v.trim();
      }
    }
    const rawQuals = Array.isArray(song.qualitys) ? song.qualitys : (Array.isArray(song.types) ? song.types.map(t => (typeof t === 'string' ? t : (t && t.type))) : []);
    const qualitys = [];
    for (const q of rawQuals) {
      const qs = String(q || '').trim();
      if (qs && !qualitys.includes(qs)) qualitys.push(qs);
    }
    const wire = {
      source: src,
      id: String(song.id || song.songmid || song.mid || ''),
      name: String(song.name || ''),
      singer: singerStr,
      artist: singerStr,
      albumName: String(song.albumName || song.album || ''),
      albumId: String(song.albumId || ''),
      durationMs: Math.round(Number(song.durationMs) || durationOf(song) || 0),
      coverUrl: coverStr,
      cover: coverStr,
      hash: String(song.hash || song.fileHash || song.audioHash || ''),
      strMediaMid: String(song.strMediaMid || ''),
      songId: String(song.songId || ''),
      mid: String(song.mid || song.songmid || ''),
      copyrightId: String(song.copyrightId || ''),
    };
    if (Object.keys(hashes).length > 0) wire.hashes = hashes;
    if (qualitys.length > 0) wire.qualitys = qualitys;
    return wire;
  }
  function buildPlayableSongFromSoundfield(song) {
    if (!song) return null;
    const src = canonicalSoundfieldSource(song);
    const prov = PROVIDER_OF_SOURCE[src] || 'netease';
    const singerStr = String(song.singer || song.artist || '').trim();
    const coverStr = String(song.coverUrl || song.cover || song.picUrl || '').trim();
    const rawQuals = Array.isArray(song.qualitys) ? song.qualitys : [];
    const qualitys = rawQuals.filter(q => typeof q === 'string' && q.trim());
    const hashes = (song.hashes && typeof song.hashes === 'object' && !Array.isArray(song.hashes)) ? Object.assign({}, song.hashes) : undefined;
    const mid = String(song.mid || song.songmid || (src === 'tx' ? (song.strMediaMid || song.id || '') : '')).trim();
    const out = {
      source: src,
      lxSource: src === 'local' ? '' : src,
      provider: prov,
      id: String(song.id || `sf-${song.name || ''}`),
      name: String(song.name || '声场同步中'),
      singer: singerStr,
      artist: singerStr,
      albumName: String(song.albumName || ''),
      album: String(song.albumName || ''),
      albumId: String(song.albumId || ''),
      durationMs: Number(song.durationMs) || 0,
      coverUrl: coverStr,
      cover: coverStr,
      picUrl: coverStr,
      hash: String(song.hash || ''),
      strMediaMid: String(song.strMediaMid || ''),
      songId: String(song.songId || ''),
      mid,
      songmid: mid,
      copyrightId: String(song.copyrightId || ''),
      qualitys: qualitys.length ? qualitys : undefined,
      types: qualitys.length ? qualitys.map(type => ({ type })) : undefined,
      hashes,
    };
    if (src === 'local' && Array.isArray(S.localTracks) && S.localTracks.length) {
      const nLower = out.name.trim().toLowerCase();
      const sLower = singerStr.trim().toLowerCase();
      const hit = S.localTracks.find(t => t && String(t.name || '').trim().toLowerCase() === nLower && (!sLower || String(t.artist || t.singer || '').trim().toLowerCase() === sLower));
      if (hit) return Object.assign({}, hit);
    }
    return out;
  }

  const QUALITY_BUCKETS = ['hw', 'tx', 'wy', 'kg', 'kw', 'lx'];
  const QUALITY_BUCKET_LABELS = {
    hw: '华为音乐',
    tx: 'QQ 音乐',
    wy: '网易云音乐',
    kg: '酷狗音乐',
    kw: '酷我音乐',
    lx: '第三方音源',
  };
  const QUALITY_CATALOG = {
    hw: [
      ['128k', '标准 128k', '标准', 0],
      ['320k', '高清 HQ', '高清', 1],
      ['flac', '无损 SQ', '无损', 1],
      ['flac24bit', 'Hi-Res 无损', 'Hi-Res', 1],
      ['spatial', '空间音频', '空间音频', 3],
      ['ultrahd', '超高清音频', '超高清', 3],
    ],
    tx: [
      ['128k', '标准品质', '标准', 0],
      ['320k', 'HQ 高品质', 'HQ', 1],
      ['flac', 'SQ 无损', 'SQ无损', 1],
      ['flac24bit', 'Hi-Res', 'Hi-Res', 2],
      ['master', '臻品母带', '母带', 2],
    ],
    wy: [
      ['128k', '标准', '标准', 0],
      ['320k', '极高 (HQ)', '极高', 0],
      ['flac', '无损 (SQ)', '无损', 1],
      ['flac24bit', 'Hi-Res', 'Hi-Res', 1],
      ['jyeffect', '高清臻音', '臻音', 2],
      ['sky', '沉浸环绕声', '环绕声', 2],
      ['jymaster', '超清母带', '母带', 2],
    ],
    kg: [
      ['128k', '标准音质', '标准', 0],
      ['320k', '高品 320k', '高品', 1],
      ['flac', '无损 FLAC', '无损', 1],
      ['flac24bit', 'Hi-Res / 蝰蛇母带', '母带', 2],
    ],
    kw: [
      ['128k', '标准音质', '标准', 0],
      ['320k', '超品 320k', '超品', 1],
      ['flac', '无损 FLAC', '无损', 1],
      ['flac24bit', '至臻母带', '母带', 2],
    ],
    lx: [
      ['128k', '标准 128k', '标准', 0],
      ['320k', '高品质 320k', '高品质', 0],
      ['flac', '无损 FLAC', '无损', 0],
      ['flac24bit', 'Hi-Res 无损', 'Hi-Res', 0],
    ],
  };
  function normalizeQualityBucket(raw) {
    const s = String(raw || '').trim().toLowerCase();
    if (s === 'hw' || s === 'huawei' || s === 'account:hw') return 'hw';
    if (s === 'tx' || s === 'qq' || s === 'qqmusic' || s === 'account:tx') return 'tx';
    if (s === 'wy' || s === 'netease' || s === 'cloud' || s === 'account:wy') return 'wy';
    if (s === 'kg' || s === 'kugou' || s === 'account:kg') return 'kg';
    if (s === 'kw' || s === 'kuwo' || s === 'account:kw') return 'kw';
    return 'lx';
  }
  function entitlementTierForBucket(bucket) {
    const b = normalizeQualityBucket(bucket);
    if (b === 'lx') return 3;
    if (b === 'hw') {
      const hw = S.huaweiStatus;
      if (!hw || !hw.loggedIn) return 0;
      const m = hw.membership;
      if (!m || !m.isVip || (m.expireMs > 0 && m.expireMs <= Date.now())) return 0;
      if (m.isSuperDiamond === true || (Number(m.tier) || 0) >= 3) return 3;
      if (m.isSvip === true || (Number(m.tier) || 0) >= 2) return 2;
      if (m.isVip === true || (Number(m.tier) || 0) >= 1) return 1;
      return 0;
    }
    const rec = S.accountsStatus && S.accountsStatus.accounts && S.accountsStatus.accounts[b];
    if (!rec?.loggedIn || !rec.playbackReady || !rec.membershipVerified || !rec.isVip ||
        (rec.expiresAt > 0 && rec.expiresAt <= Date.now())) return 0;
    if (rec.isSvip) return 2;
    if (rec.isVip) return 1;
    return 0;
  }
  function bucketQualityDetail(bucket) {
    const b = normalizeQualityBucket(bucket);
    if (b === 'lx') return '已导入第三方 LX 音源脚本播放与下载优先档位';
    const tier = entitlementTierForBucket(b);
    if (b === 'hw') {
      if (!S.huaweiStatus || !S.huaweiStatus.loggedIn) return '此版本未安装华为音乐接入模块';
      if (tier >= 3) return '超钻会员 · Hi-Res、超高清与空间音频以实际返回为准';
      if (tier >= 2) return '超级音乐会员 · Hi-Res 以单曲授权为准';
      if (tier >= 1) return '音乐会员 · 高清 HQ、无损 SQ、Hi-Res 以单曲授权为准';
      return '普通账号 · 仅可选标准音质';
    }
    const rec = S.accountsStatus && S.accountsStatus.accounts && S.accountsStatus.accounts[b];
    if (!rec || !rec.loggedIn) return '未登录官方账号，仅可选基础免费音质';
    if (tier >= 2) return 'SVIP 会员 · 已解锁全部高阶无损与母带音质（超限时自动适配）';
    if (tier >= 1) return 'VIP 会员 · 已解锁无损音质（更高母带档位需 SVIP）';
    return '普通账号 · 仅可选免费音质（高音质需对应平台会员）';
  }
  function qualityOptionsFor(bucket, maxTier = 99) {
    const all = QUALITY_CATALOG[normalizeQualityBucket(bucket)] || QUALITY_CATALOG.lx;
    if (maxTier >= 99) return all;
    const cap = Math.max(0, Number(maxTier) || 0);
    const filtered = all.filter(o => (Number(o[3]) || 0) <= cap);
    return filtered.length ? filtered : [all[0]];
  }
  function normalizeQualityForBucket(bucket, raw, fallback) {
    const opts = qualityOptionsFor(bucket);
    const v = String(raw || '').trim().toLowerCase();
    const alias = v === 'lossless' ? 'flac' : (v === 'hires' ? 'flac24bit' : (v === 'uhd' ? 'ultrahd' : (v === 'exhigh' || v === 'hq' ? '320k' : (v === 'standard' ? '128k' : v))));
    if (opts.some(o => o[0] === alias)) return alias;
    const fb = String(fallback || 'flac').trim().toLowerCase();
    if (opts.some(o => o[0] === fb)) return fb;
    return opts[Math.min(2, opts.length - 1)][0];
  }
  function clampQualityForTier(bucket, raw, maxTier = 99, fallback = '128k') {
    const allowed = qualityOptionsFor(bucket, maxTier);
    const norm = normalizeQualityForBucket(bucket, raw, fallback);
    if (allowed.some(o => o[0] === norm)) return norm;
    return allowed[allowed.length - 1][0];
  }
  function getRawQualityPrefs() {
    const base = S.quality || 'flac';
    const raw = S.qualityPrefs && typeof S.qualityPrefs === 'object' ? S.qualityPrefs : {};
    const out = {};
    QUALITY_BUCKETS.forEach(b => { out[b] = normalizeQualityForBucket(b, raw[b] != null ? raw[b] : base, base); });
    return out;
  }
  let hwSpatialReady = false;
  let hwSpatialGeneration = 0;
  function getQualityPrefs() {
    const raw = getRawQualityPrefs();
    const out = {};
    QUALITY_BUCKETS.forEach(b => {
      out[b] = clampQualityForTier(b, raw[b], entitlementTierForBucket(b), '128k');
    });
    if (out.hw === 'spatial' && !hwSpatialReady) out.hw = 'flac';
    return out;
  }
  function qualityForBucket(bucket) {
    const b = normalizeQualityBucket(bucket);
    const prefs = getQualityPrefs();
    return prefs[b] || prefs.lx;
  }
  function qualityLabelFor(bucket, val) {
    const opts = qualityOptionsFor(bucket);
    const norm = normalizeQualityForBucket(bucket, val != null ? val : qualityForBucket(bucket));
    return (opts.find(o => o[0] === norm) || opts[0])[1];
  }
  function qualityShortLabelFor(bucket, val) {
    const opts = qualityOptionsFor(bucket);
    const norm = normalizeQualityForBucket(bucket, val != null ? val : qualityForBucket(bucket));
    return (opts.find(o => o[0] === norm) || opts[0])[2];
  }
  function activeQualityChannelLabel(bucketOverride) {
    const b = normalizeQualityBucket(bucketOverride || activeQualityBucket());
    const bLabel = QUALITY_BUCKET_LABELS[b] || '第三方音源';
    const sn = String(S.currentResolvedSourceName || '').trim();
    const base = b !== 'lx' ? `${bLabel}官方源` : (sn ? `第三方音源 · ${sn}` : '第三方音源');
    const act = String(S.currentActualQuality || '').trim();
    if (!act) return base;
    const actNorm = normalizeQualityForBucket(b, act, '');
    const selNorm = normalizeQualityForBucket(b, qualityForBucket(b), '');
    if (!actNorm) return base;
    const actShort = qualityShortLabelFor(b, actNorm);
    return (selNorm && actNorm !== selNorm) ? `${base} · 实际输出 ${actShort}` : `${base} · 实际 ${actShort}`;
  }
  function activeQualityBucket(songOverride) {
    const song = songOverride || S.current;
    const resolvedId = String(S.currentResolvedSourceId || '').trim().toLowerCase();
    if (!songOverride && resolvedId) {
      if (resolvedId.startsWith('account:')) return normalizeQualityBucket(resolvedId);
      return 'lx';
    }
    const vipPriorityOn = !(S.accountsStatus && S.accountsStatus.settings && S.accountsStatus.settings.accountVipPriority === false);
    if (song && vipPriorityOn) {
      const rawSrc = String(song.lxSource || song.source || song.provider || '').trim().toLowerCase();
      const b = normalizeQualityBucket(rawSrc);
      if (b === 'hw' && S.huaweiStatus && S.huaweiStatus.loggedIn) return 'hw';
      if (b !== 'lx' && S.accountsStatus && S.accountsStatus.accounts && S.accountsStatus.accounts[b] && S.accountsStatus.accounts[b].loggedIn) {
        return b;
      }
    }
    return 'lx';
  }

  const defaults = {
    tab: 'home', homePlatform:'wy', quality: 'flac', qualityPrefs: null, mode: '列表循环', styleName: 'mine-7', appearance: 'system', lyricOffset: 0,
    stageBgOpacity: 0.78, stageBgMode: 'cover', stageBgBlur: 0, stageBgScale: 1.0,
    pageBgOpacity: 0.35, pageBgMode: 'cover', pageBgBlur: 0, pageBgScale: 1.0,
    wallpaperBgOpacity: 0.42, wallpaperOverallOpacity: 0.95,
    resumeOnStartup: false, downloadSyncLyrics: false, startupAnimation: false, refreshAlgoOnDoubleTap: true, algoRefreshSeed: 0,
    desktopLyrics: false, desktopLyricsLocked:false, wallpaperMode: false, closeToTray: false, launchAtStartup: false, lanAutoSync: false, lanHandoffEnabled: true, islandPrefs: { align: 'auto', widthDelta: 0, heightDelta: 0, offsetX: 0, offsetY: 0 }, favorites: [], recentlyPlayed: [], searchHistory: [], volume: 1,
    lyricShowTranslation: true, lyricShowRomaji: true, lyricFontSize: 1, lyricLineSpacing: 1.2, lyricMaxLines: 0,
    lyricColorMode: 'cover-gradient', lyricColor: '#7dd3fc', lyricColor2: '#a5b4fc',
    desktopLyricLines: 3, desktopLyricSize: 1,
    desktopLyricShowTranslation: true, desktopLyricShowRomaji: true,
    desktopLyricColorMode: 'cover-gradient', desktopLyricColor: '#7dd3fc', desktopLyricColor2: '#a5b4fc',
    audioFx: { preset: 'off', customBands: [0, 0, 0, 0, 0], spatial: false, spatialMode: 'off', reverb: 'none' },
    earMonitor: { mode: 'off', micVolume: 1.0, vocalVolume: 1.0 },
    shortcuts: {
      toggle: 'Space',
      prev: 'Alt+Left',
      next: 'Alt+Right',
      volUp: 'Alt+Up',
      volDown: 'Alt+Down',
      mute: 'Ctrl+M',
      like: 'Ctrl+L',
      detail: 'Ctrl+P',
      immersive: 'F11',
      search: 'Ctrl+F',
      desktopLyrics: 'Ctrl+Alt+D',
      lockLyrics: 'Ctrl+Alt+L',
      cycleMode: 'Ctrl+Shift+M'
    },
    globalShortcutsEnabled: true,
    autoMixEnabled: false, playPauseFadeEnabled: true, stageResetCameraOnSong: true, dislikedKeys: [], blockedArtists: [], artistHabits: {}, sleepFinishSong: false,
    smartStageCache: { catalogSignature: '', choices: {} },
    mosaicSeed: 0,
    libraryViewMode: 'list',
    libraryViewModeV2: true,
    libraryOrder: [],
    libraryShapes: {},
    hiddenHomeSections: []
  };
  const DEFAULT_SHORTCUTS = Object.freeze(Object.assign({}, defaults.shortcuts));
  const SHORTCUT_META = [
    ['toggle', '播放 / 暂停', '控制当前歌曲播放或暂停', true],
    ['prev', '上一首', '切换到播放队列上一首歌曲', true],
    ['next', '下一首', '切换到播放队列下一首歌曲', true],
    ['volUp', '增大音量', '每次提高 5% 音量', true],
    ['volDown', '减小音量', '每次降低 5% 音量', true],
    ['mute', '静音 / 取消静音', '快速切换静音状态', true],
    ['like', '收藏 / 取消收藏', '收藏或取消收藏当前歌曲', true],
    ['detail', '打开 / 关闭播放页', '在主界面与歌词舞台间切换', false],
    ['immersive', '切换沉浸模式', '播放页隐藏/恢复控件（全屏纯享）', false],
    ['search', '打开搜索', '快速定位到搜索输入框', false],
    ['desktopLyrics', '开关桌面歌词', '快速显示或隐藏悬浮桌面歌词', true],
    ['lockLyrics', '锁定 / 解锁桌面歌词', '切换桌面歌词鼠标穿透锁定', true],
    ['cycleMode', '切换播放顺序', '列表循环 / 单曲 / 随机 / 顺序', false]
  ];
  function loadStore() {
    try {
      const value = JSON.parse(localStorage.getItem(STORE_KEY) || '{}');
      return Object.assign({}, defaults, value || {});
    } catch (_) { return Object.assign({}, defaults); }
  }
  const S = Object.assign(loadStore(), {
    feed: null, feedCache:{}, feedLoading: false, library: [], localTracks: [], downloads: [], devices: [],
    sources: [], activeSourceId: '', sourcesLoading: false,
    search: { open: false, kind: 'music', platform: 'all', query: '', results: [], entities: [], page: 1, hasMore: false, loading: false, historyOnly: true },
    queue: [], queueIndex: -1, current: null, loadedSongKey: '', playingFromSearch: false, searchAddedPlaylistMap: {}, playing: false, playRequested: false, resolving: false, position: 0, duration: 0,
    roamMode: false, roamPool: [], roamHistory: [], roamSeenKeys: [], roamLoading: false, roamBatchSeed: 0, roamToken: 0, roamReasonMap: {}, roamLastSong: null, roamLastPositionMs: 0,
    roamIpodMode: false, roamIpodLocked: false,
    lyrics: [], lyricIndex: -1,
    resolvedStyleName: 'mine-7', autoMixPreview: '', autoMixActive: false, currentAutoMixPlan: null,
    sleepMode: 'off', sleepEndAt: 0, sleepPendingStop: false, sleepRemainingText: '',
    detailOpen: false, commentsOpen: false, searchOpen: false, searchReturnToPlayer: false, desktopLyricsPushedAt: 0, searchOriginRect: null, homeCompact: false, phoneExpanded: false, dockCompact: false, scrollTravel: 0, lastScroll: null, homeChipAnchor: 'banner', homeChipHoldUntil: 0, playingFeedId: '', viewTransitionToken: 0,
    scrollMemory: {}, commentToken: 0, resolveToken: 0, feedToken: 0,
    libraryPlatformTab: 'lm', selectedAccountTab: 'hw', accountFavorites: {}, accountRecent: {},
    currentView: { name: 'home' }, stack: [], routeSeed: 0
  });
  S.recentlyPlayed = Array.isArray(S.recentlyPlayed) ? S.recentlyPlayed.filter(song => song && song.id && song.name) : [];
  S.lyricOffset = Number(S.lyricOffset) || 0;
  const BG_MODES = ['cover', 'contain', 'stretch', 'tile', 'depth'];
  const BG_MODE_META = [
    ['cover', '自动裁切', '默认模式：保持原图比例自动居中裁切铺满画面，绝不拉伸变形'],
    ['contain', '完整适应', '保持原图比例完整展示不裁切，四周以同图柔焦自然补边'],
    ['stretch', '拉伸铺满', '忽略原图比例，按容器宽高直接拉伸铺满整个画面'],
    ['tile', '无缝平铺', '保持原图比例等比缩放，无缝重复平铺为纹理壁纸'],
    ['depth', '景深虚化', '保持原图比例自动裁切居中，外围光学虚化并叠加景深暗角']
  ];
  const normalizeBgMode = v => BG_MODES.includes(String(v || '').toLowerCase()) ? String(v).toLowerCase() : 'cover';
  const bgModeDesc = m => (BG_MODE_META.find(x => x[0] === m) || BG_MODE_META[0])[2];
  S.stageBgOpacity = Number.isFinite(Number(S.stageBgOpacity)) ? Math.max(0, Math.min(1, Number(S.stageBgOpacity))) : 0.78;
  S.stageBgMode = normalizeBgMode(S.stageBgMode);
  S.stageBgBlur = Number.isFinite(Number(S.stageBgBlur)) ? Math.max(0, Math.min(24, Math.round(Number(S.stageBgBlur)))) : 0;
  S.stageBgScale = Number.isFinite(Number(S.stageBgScale)) ? Math.max(1.0, Math.min(1.6, Number(S.stageBgScale))) : 1.0;
  S.stageBgImage = '';
  try { S.stageBgImage = localStorage.getItem(STORE_KEY + '.stageBgImage') || ''; } catch (_) {}
  S.pageBgOpacity = Number.isFinite(Number(S.pageBgOpacity)) ? Math.max(0.10, Math.min(0.85, Number(S.pageBgOpacity))) : 0.35;
  S.pageBgMode = normalizeBgMode(S.pageBgMode);
  S.pageBgBlur = Number.isFinite(Number(S.pageBgBlur)) ? Math.max(0, Math.min(24, Math.round(Number(S.pageBgBlur)))) : 0;
  S.pageBgScale = Number.isFinite(Number(S.pageBgScale)) ? Math.max(1.0, Math.min(1.6, Number(S.pageBgScale))) : 1.0;
  S.wallpaperBgOpacity = Number.isFinite(Number(S.wallpaperBgOpacity)) ? Math.max(0, Math.min(1, Number(S.wallpaperBgOpacity))) : 0.42;
  S.wallpaperOverallOpacity = Number.isFinite(Number(S.wallpaperOverallOpacity)) ? Math.max(0.25, Math.min(1, Number(S.wallpaperOverallOpacity))) : 0.95;
  S.pageBgImage = '';
  try { S.pageBgImage = localStorage.getItem(STORE_KEY + '.pageBgImage') || ''; } catch (_) {}
  S.refreshAlgoOnDoubleTap = S.refreshAlgoOnDoubleTap !== false;
  S.algoRefreshSeed = Math.max(0, Math.floor(Number(S.algoRefreshSeed) || 0));
  S.volume = Number(S.volume);
  if (!Number.isFinite(S.volume) || S.volume < 0) S.volume = 1;
  S.volume = Math.max(0, Math.min(1, S.volume));
  const lyricColorModes = ['cover-solid', 'cover-gradient', 'custom-solid', 'custom-gradient'];
  for (const key of ['lyricColorMode', 'desktopLyricColorMode']) {
    if (!lyricColorModes.includes(S[key])) S[key] = 'cover-gradient';
  }
  S.lyricShowTranslation = S.lyricShowTranslation !== false;
  S.lyricShowRomaji = S.lyricShowRomaji !== false;
  S.desktopLyricShowTranslation = S.desktopLyricShowTranslation !== false;
  S.desktopLyricShowRomaji = S.desktopLyricShowRomaji !== false;
  S.lyricFontSize = Math.max(0.55, Math.min(1.5, Number(S.lyricFontSize) || 1));
  S.lyricLineSpacing = Math.max(0.85, Math.min(1.8, Number(S.lyricLineSpacing) || 1.2));
  S.lyricMaxLines = Math.max(0, Math.min(10, Math.round(Number(S.lyricMaxLines) || 0)));
  S.autoMixEnabled = S.autoMixEnabled === true;
  S.stageResetCameraOnSong = S.stageResetCameraOnSong !== false;
  S.sleepFinishSong = S.sleepFinishSong === true;
  S.dislikedKeys = Array.isArray(S.dislikedKeys) ? S.dislikedKeys.filter(Boolean).slice(0, 600) : [];
  S.blockedArtists = Array.isArray(S.blockedArtists) ? S.blockedArtists.filter(v => typeof v === 'string' && v.trim()).slice(0, 200) : [];
  S.artistHabits = (S.artistHabits && typeof S.artistHabits === 'object' && !Array.isArray(S.artistHabits)) ? S.artistHabits : {};
  if (!S.libraryViewModeV2) {
    S.libraryViewMode = 'list';
    S.libraryViewModeV2 = true;
  } else {
    S.libraryViewMode = S.libraryViewMode === 'mosaic' ? 'mosaic' : 'list';
  }
  S.libraryOrder = Array.isArray(S.libraryOrder) ? S.libraryOrder.filter(v => typeof v === 'string' && v) : [];
  S.libraryShapes = (S.libraryShapes && typeof S.libraryShapes === 'object' && !Array.isArray(S.libraryShapes)) ? S.libraryShapes : {};
  S.hiddenHomeSections = Array.isArray(S.hiddenHomeSections) ? S.hiddenHomeSections.filter(v => typeof v === 'string' && v) : [];
  S.audioFx = window.LxMineAudioFx ? window.LxMineAudioFx.normalizeConfig(S.audioFx) : Object.assign({ preset: 'off', customBands: [0,0,0,0,0], spatial: false, reverb: 'none' }, S.audioFx || {});
  if (!S.smartStageCache || typeof S.smartStageCache !== 'object') S.smartStageCache = { catalogSignature: '', choices: {} };
  if (!S.smartStageCache.choices || typeof S.smartStageCache.choices !== 'object') S.smartStageCache.choices = {};
  function normalizeIslandPrefs(raw) {
    const src = (raw && typeof raw === 'object') ? raw : {};
    const align = ['auto', 'left', 'center', 'right'].includes(src.align) ? src.align : 'auto';
    const clampInt = (v, lo, hi) => Math.max(lo, Math.min(hi, Math.round(Number(v) || 0)));
    return {
      align,
      widthDelta: clampInt(src.widthDelta, -40, 120),
      heightDelta: clampInt(src.heightDelta, -8, 24),
      offsetX: clampInt(src.offsetX, -80, 80),
      offsetY: clampInt(src.offsetY, -16, 40),
    };
  }
  S.lanAutoSync = S.lanAutoSync === true;
  S.lanHandoffEnabled = S.lanHandoffEnabled !== false;
  S.islandPrefs = normalizeIslandPrefs(S.islandPrefs);
  S.desktopLyricLines = [1, 2, 3, 5].includes(Number(S.desktopLyricLines)) ? Number(S.desktopLyricLines) : 3;
  S.desktopLyricSize = Math.max(0.72, Math.min(1.55, Number(S.desktopLyricSize) || 1));
  S.lyricColor = /^#[0-9a-f]{6}$/i.test(S.lyricColor || '') ? S.lyricColor : '#7dd3fc';
  S.lyricColor2 = /^#[0-9a-f]{6}$/i.test(S.lyricColor2 || '') ? S.lyricColor2 : '#a5b4fc';
  S.desktopLyricColor = /^#[0-9a-f]{6}$/i.test(S.desktopLyricColor || '') ? S.desktopLyricColor : '#7dd3fc';
  S.desktopLyricColor2 = /^#[0-9a-f]{6}$/i.test(S.desktopLyricColor2 || '') ? S.desktopLyricColor2 : '#a5b4fc';
  if (S.lyricColorMode.startsWith('cover-')) {
    if (S.lyricColor.toLowerCase() === '#f4d28a') S.lyricColor = '#7dd3fc';
    if (S.lyricColor2.toLowerCase() === '#8fb2a6') S.lyricColor2 = '#a5b4fc';
  }
  if (S.desktopLyricColorMode.startsWith('cover-')) {
    if (S.desktopLyricColor.toLowerCase() === '#f4d28a') S.desktopLyricColor = '#7dd3fc';
    if (S.desktopLyricColor2.toLowerCase() === '#8fb2a6') S.desktopLyricColor2 = '#a5b4fc';
  }

  let saveStoreTimer = 0;
  function scheduleSaveStore(delayMs = 260) {
    if (saveStoreTimer) clearTimeout(saveStoreTimer);
    saveStoreTimer = setTimeout(() => { saveStoreTimer = 0; saveStore(); }, delayMs);
  }
  let stageMetaPushTimer = 0;
  function scheduleStageMetadataPush(delayMs = 45) {
    if (stageMetaPushTimer) return;
    stageMetaPushTimer = setTimeout(() => { stageMetaPushTimer = 0; pushStageMetadata(); }, delayMs);
  }
  function saveStore() {
    if (saveStoreTimer) { clearTimeout(saveStoreTimer); saveStoreTimer = 0; }
    try {
      localStorage.setItem(STORE_KEY, JSON.stringify({
        tab: S.tab === 'roam' ? 'home' : S.tab, homePlatform:S.homePlatform, quality: S.quality, qualityPrefs: getRawQualityPrefs(), mode: S.mode, styleName: S.styleName,
        stageBgOpacity: S.stageBgOpacity, stageBgMode: S.stageBgMode, stageBgBlur: S.stageBgBlur, stageBgScale: S.stageBgScale,
        pageBgOpacity: S.pageBgOpacity, pageBgMode: S.pageBgMode, pageBgBlur: S.pageBgBlur, pageBgScale: S.pageBgScale,
        wallpaperBgOpacity: S.wallpaperBgOpacity, wallpaperOverallOpacity: S.wallpaperOverallOpacity,
        lyricOffset: S.lyricOffset, appearance: S.appearance, resumeOnStartup: S.resumeOnStartup === true, downloadSyncLyrics: S.downloadSyncLyrics === true, startupAnimation: S.startupAnimation,
        refreshAlgoOnDoubleTap: S.refreshAlgoOnDoubleTap !== false, algoRefreshSeed: S.algoRefreshSeed,
        desktopLyrics: S.desktopLyrics, desktopLyricsLocked:S.desktopLyricsLocked, wallpaperMode: S.wallpaperMode, closeToTray: S.closeToTray, launchAtStartup: S.launchAtStartup, lanAutoSync: S.lanAutoSync === true, lanHandoffEnabled: S.lanHandoffEnabled !== false, islandPrefs: normalizeIslandPrefs(S.islandPrefs),
        favorites: S.favorites, recentlyPlayed: S.recentlyPlayed, searchHistory: S.searchHistory, volume: S.volume,
        lyricShowTranslation: S.lyricShowTranslation, lyricShowRomaji: S.lyricShowRomaji, lyricFontSize: S.lyricFontSize,
        lyricLineSpacing: S.lyricLineSpacing, lyricMaxLines: S.lyricMaxLines,
        lyricColorMode: S.lyricColorMode, lyricColor: S.lyricColor, lyricColor2: S.lyricColor2,
        desktopLyricLines: S.desktopLyricLines, desktopLyricSize: S.desktopLyricSize,
        desktopLyricShowTranslation: S.desktopLyricShowTranslation !== false,
        desktopLyricShowRomaji: S.desktopLyricShowRomaji !== false,
        desktopLyricColorMode: S.desktopLyricColorMode, desktopLyricColor: S.desktopLyricColor, desktopLyricColor2: S.desktopLyricColor2,
        audioFx: { preset: S.audioFx?.preset || 'off', customBands: (S.audioFx?.customBands || [0,0,0,0,0]).slice(0, 5), spatial: !!S.audioFx?.spatial, spatialMode: S.audioFx?.spatialMode || 'off', reverb: S.audioFx?.reverb || 'none' },
        earMonitor: { mode: S.earMonitor?.mode || 'off', micVolume: Number.isFinite(Number(S.earMonitor?.micVolume)) ? Number(S.earMonitor.micVolume) : 1, vocalVolume: Number.isFinite(Number(S.earMonitor?.vocalVolume)) ? Number(S.earMonitor.vocalVolume) : 1 },
        shortcuts: Object.assign({}, DEFAULT_SHORTCUTS, S.shortcuts || {}),
        globalShortcutsEnabled: S.globalShortcutsEnabled !== false,
        autoMixEnabled: !!S.autoMixEnabled, playPauseFadeEnabled: S.playPauseFadeEnabled !== false, stageResetCameraOnSong: S.stageResetCameraOnSong !== false, dislikedKeys: (S.dislikedKeys || []).slice(0, 600), blockedArtists: (S.blockedArtists || []).slice(0, 200), artistHabits: S.artistHabits || {}, sleepFinishSong: !!S.sleepFinishSong,
        smartStageCache: S.smartStageCache,
        mosaicSeed: S.mosaicSeed,
        libraryViewMode: S.libraryViewMode === 'mosaic' ? 'mosaic' : 'list',
        libraryViewModeV2: true,
        libraryOrder: Array.isArray(S.libraryOrder) ? S.libraryOrder : [],
        libraryShapes: S.libraryShapes || {},
        hiddenHomeSections: Array.isArray(S.hiddenHomeSections) ? S.hiddenHomeSections : []
      }));
    } catch (_) {}
  }
  // 曲库拼贴只随机一次：种子写入 localStorage，之后每次启动都复用同一排列。
  if (!Number.isFinite(Number(S.mosaicSeed)) || Number(S.mosaicSeed) === 0) {
    S.mosaicSeed = Math.floor(Math.random() * 0x7fffffff) + 1;
    saveStore();
  }

  function h(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text != null) node.textContent = text;
    return node;
  }
  function installGlassDecorator() { window.LxGlass.install(); }
  const ICONS = {
    ic_home: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M10.72 3.28a1.9 1.9 0 0 1 2.56 0l7.15 6.55c.36.33.57.8.57 1.29v7.38A2.5 2.5 0 0 1 18.5 21h-13A2.5 2.5 0 0 1 3 18.5v-7.38c0-.49.21-.96.57-1.29l7.15-6.55ZM12 5.22 5 11.63v6.87c0 .28.22.5.5.5h3.75v-4.25a2.75 2.75 0 1 1 5.5 0V19h3.75a.5.5 0 0 0 .5-.5v-6.87L12 5.22Zm-1.25 9.53a1.25 1.25 0 1 1 2.5 0V19h-2.5v-4.25Z"/></g></svg>',
    ic_roam: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M12 9.75a2.25 2.25 0 1 0 0 4.5 2.25 2.25 0 0 0 0-4.5Zm4.38-2.13a6.2 6.2 0 0 1 0 8.76.9.9 0 0 1-1.27-1.27 4.4 4.4 0 0 0 0-6.22.9.9 0 0 1 1.27-1.27Zm-8.76 8.76a6.2 6.2 0 0 1 0-8.76.9.9 0 0 1 1.27 1.27 4.4 4.4 0 0 0 0 6.22.9.9 0 0 1-1.27 1.27Zm10.94-11.66a9.8 9.8 0 0 1 0 14.56.9.9 0 0 1-1.21-1.34 8 8 0 0 0 0-11.88.9.9 0 0 1 1.21-1.34ZM5.44 19.28a9.8 9.8 0 0 1 0-14.56.9.9 0 0 1 1.21 1.34 8 8 0 0 0 0 11.88.9.9 0 0 1-1.21 1.34Z"/></g></svg>',
    ic_library: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M6.5 3A1.5 1.5 0 0 1 8 1.5h8A1.5 1.5 0 0 1 17.5 3a.75.75 0 0 1-.75.75h-9.5A.75.75 0 0 1 6.5 3ZM4.75 5.75A1.25 1.25 0 0 1 6 4.5h12a1.25 1.25 0 0 1 1.25 1.25.75.75 0 0 1-.75.75H5.5a.75.75 0 0 1-.75-.75ZM5.75 8h12.5A2.75 2.75 0 0 1 21 10.75v7.5A2.75 2.75 0 0 1 18.25 21H5.75A2.75 2.75 0 0 1 3 18.25v-7.5A2.75 2.75 0 0 1 5.75 8Zm4.65 3.42a.95.95 0 0 0-1.45.81v4.54a.95.95 0 0 0 1.45.81l3.78-2.27a.95.95 0 0 0 0-1.62l-3.78-2.27Z"/></g></svg>',
    ic_settings: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M4.2 6.8a.9.9 0 0 1 .9-.9h4.65a2.35 2.35 0 0 1 4.5 0h4.65a.9.9 0 1 1 0 1.8h-4.65a2.35 2.35 0 0 1-4.5 0H5.1a.9.9 0 0 1-.9-.9Zm6.9 0a.9.9 0 1 0 1.8 0 .9.9 0 0 0-1.8 0ZM4.2 12a.9.9 0 0 1 .9-.9h1.15a2.35 2.35 0 0 1 4.5 0h8.15a.9.9 0 1 1 0 1.8h-8.15a2.35 2.35 0 0 1-4.5 0H5.1a.9.9 0 0 1-.9-.9Zm3.4 0a.9.9 0 1 0 1.8 0 .9.9 0 0 0-1.8 0ZM4.2 17.2a.9.9 0 0 1 .9-.9h8.15a2.35 2.35 0 0 1 4.5 0h1.15a.9.9 0 1 1 0 1.8h-1.15a2.35 2.35 0 0 1-4.5 0H5.1a.9.9 0 0 1-.9-.9Zm10.4 0a.9.9 0 1 0 1.8 0 .9.9 0 0 0-1.8 0Z"/></g></svg>',
    ic_play: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M7.35 4.86C7.35 3.63 8.7 2.88 9.76 3.52l10.02 6.08c1.01.61 1.01 2.09 0 2.7L9.76 18.38c-1.06.64-2.41-.11-2.41-1.34V4.86Z" transform="translate(0 1.05)"/></g></svg>',
    ic_pause: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M6.75 4.5A2.25 2.25 0 0 1 9 6.75v10.5a2.25 2.25 0 1 1-4.5 0V6.75A2.25 2.25 0 0 1 6.75 4.5Zm10.5 0a2.25 2.25 0 0 1 2.25 2.25v10.5a2.25 2.25 0 1 1-4.5 0V6.75a2.25 2.25 0 0 1 2.25-2.25Z"/></g></svg>',
    ic_next: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M4.8 6.84C4.8 5.76 5.98 5.1 6.91 5.67L15.13 10.83A1.38 1.38 0 0 1 15.13 13.17L6.91 18.33C5.98 18.9 4.8 18.24 4.8 17.16V6.84ZM18 5.25A1.2 1.2 0 0 1 19.2 6.45V17.55A1.2 1.2 0 0 1 16.8 17.55V6.45A1.2 1.2 0 0 1 18 5.25Z"/></g></svg>',
    ic_previous: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M6 5.25A1.2 1.2 0 0 1 7.2 6.45V17.55A1.2 1.2 0 0 1 4.8 17.55V6.45A1.2 1.2 0 0 1 6 5.25ZM19.2 6.84V17.16C19.2 18.24 18.02 18.9 17.09 18.33L8.87 13.17A1.38 1.38 0 0 1 8.87 10.83L17.09 5.67C18.02 5.1 19.2 5.76 19.2 6.84Z"/></g></svg>',
    ic_repeat: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M16.72 3.22a.9.9 0 0 1 1.28 0l2.45 2.45a.9.9 0 0 1 0 1.28l-2.45 2.45a.9.9 0 1 1-1.28-1.28l.91-.91H8.25A3.25 3.25 0 0 0 5 10.46v1.29a.9.9 0 1 1-1.8 0v-1.29A5.05 5.05 0 0 1 8.25 5.4h9.38l-.91-.9a.9.9 0 0 1 0-1.28Zm3.18 8.13a.9.9 0 0 1 .9.9v1.29a5.05 5.05 0 0 1-5.05 5.06H6.37l.91.9a.9.9 0 1 1-1.28 1.28l-2.45-2.45a.9.9 0 0 1 0-1.28l2.45-2.45a.9.9 0 1 1 1.28 1.28l-.91.91h9.38A3.25 3.25 0 0 0 19 13.54v-1.29a.9.9 0 0 1 .9-.9Z"/></g></svg>',
    ic_repeat_one: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M16.72 3.22a.9.9 0 0 1 1.28 0l2.45 2.45a.9.9 0 0 1 0 1.28l-2.45 2.45a.9.9 0 1 1-1.28-1.28l.91-.91H8.25A3.25 3.25 0 0 0 5 10.46v1.29a.9.9 0 1 1-1.8 0v-1.29A5.05 5.05 0 0 1 8.25 5.4h9.38l-.91-.9a.9.9 0 0 1 0-1.28Zm3.18 8.13a.9.9 0 0 1 .9.9v1.29a5.05 5.05 0 0 1-5.05 5.06H6.37l.91.9a.9.9 0 1 1-1.28 1.28l-2.45-2.45a.9.9 0 0 1 0-1.28l2.45-2.45a.9.9 0 1 1 1.28 1.28l-.91.91h9.38A3.25 3.25 0 0 0 19 13.54v-1.29a.9.9 0 0 1 .9-.9ZM12.35 8.85a.8.8 0 0 1 .8.8v4.7a.8.8 0 1 1-1.6 0v-3.15l-.68.42a.75.75 0 1 1-.79-1.27l1.45-.9a.8.8 0 0 1 .82-.6Z"/></g></svg>',
    ic_shuffle: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M17.22 3.72a.9.9 0 0 1 1.28 0l2.25 2.25a.9.9 0 0 1 0 1.28l-2.25 2.25a.9.9 0 1 1-1.28-1.28l.71-.72h-1.36a3.4 3.4 0 0 0-2.72 1.36l-4.2 5.6A5.2 5.2 0 0 1 5.49 16.5H3.9a.9.9 0 1 1 0-1.8h1.59a3.4 3.4 0 0 0 2.72-1.36l4.2-5.6A5.2 5.2 0 0 1 16.57 5.7h1.36l-.71-.7a.9.9 0 0 1 0-1.28ZM3.9 5.7h1.59a5.2 5.2 0 0 1 4.16 2.08l.76 1.01a.9.9 0 1 1-1.44 1.08l-.76-1.01A3.4 3.4 0 0 0 5.49 7.5H3.9a.9.9 0 0 1 0-1.8Zm9.69 8.43a.9.9 0 0 1 1.26.18l.76 1.01a3.4 3.4 0 0 0 2.72 1.38h.96l-.71-.72a.9.9 0 1 1 1.28-1.28l2.25 2.25a.9.9 0 0 1 0 1.28l-2.25 2.25a.9.9 0 1 1-1.28-1.28l.71-.7h-.96a5.2 5.2 0 0 1-4.16-2.08l-.76-1.01a.9.9 0 0 1 .18-1.28Z"/></g></svg>',
    ic_order_seq: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M4 5.75A.95.95 0 0 1 4.95 4.8h14.1a.95.95 0 1 1 0 1.9H4.95A.95.95 0 0 1 4 5.75Zm0 5.5a.95.95 0 0 1 .95-.95h10.1a.95.95 0 1 1 0 1.9H4.95a.95.95 0 0 1-.95-.95Zm0 5.5a.95.95 0 0 1 .95-.95h7.6a.95.95 0 1 1 0 1.9h-7.6a.95.95 0 0 1-.95-.95Zm12.05-2.63c0-.72.79-1.16 1.4-.78l3.7 2.28a.92.92 0 0 1 0 1.56l-3.7 2.28c-.61.38-1.4-.06-1.4-.78v-4.56Z"/></g></svg>',
    ic_queue: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M16.25 3.6a.95.95 0 0 1 1.16-.92l3.1.78a.95.95 0 0 1 .72.92v1.65a.95.95 0 0 1-1.18.92l-1.9-.48v8.03a3.25 3.25 0 1 1-1.9-2.96V3.6ZM3.75 6.25a.95.95 0 0 1 .95-.95h7.6a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Zm0 5.25a.95.95 0 0 1 .95-.95h7.6a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Zm0 5.25a.95.95 0 0 1 .95-.95h5.1a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Z"/></g></svg>',
    ic_heart: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M12 5.74C10.17 3.92 7.18 3.77 5.2 5.66c-2.06 1.96-2.15 5.23-.26 7.36 1.57 1.77 5.24 4.98 6.4 5.95.38.32.94.32 1.32 0 1.16-.97 4.83-4.18 6.4-5.95 1.89-2.13 1.8-5.4-.26-7.36-1.98-1.89-4.97-1.74-6.8.08Zm-.67 2.02a.95.95 0 0 0 1.34 0l.56-.58c1.19-1.22 3.14-1.32 4.41-.11 1.32 1.26 1.38 3.35.15 4.73-1.25 1.4-4.27 4.05-5.79 5.34-1.52-1.29-4.54-3.94-5.79-5.34-1.23-1.38-1.17-3.47.15-4.73 1.27-1.21 3.22-1.11 4.41.11l.56.58Z"/></g></svg>',
    ic_heart_fill: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><path d="M12 5.82C10.18 3.94 7.16 3.78 5.16 5.69c-2.08 1.98-2.17 5.28-.26 7.43 1.59 1.79 5.29 5.02 6.44 5.99.38.32.94.32 1.32 0 1.15-.97 4.85-4.2 6.44-5.99 1.91-2.15 1.82-5.45-.26-7.43-2-1.91-5.02-1.75-6.84.13Z" fill="#FF4D5A"/><path d="M7.6 7.25a2.6 2.6 0 0 0-1.55 2.4.65.65 0 0 1-1.3 0 3.9 3.9 0 0 1 2.33-3.58.65.65 0 1 1 .52 1.18Z" fill="#FFFFFF" fill-opacity="0.34"/></svg>',
    ic_dislike: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M7.5 4.2h7a1.7 1.7 0 0 1 1.7 1.7v6.6a2.2 2.2 0 0 1-.33 1.16L12.1 19.6a1.85 1.85 0 0 1-3.37-1.42l.82-3.38h-4a2.25 2.25 0 0 1-2.16-2.88l1.72-5.95A2.5 2.5 0 0 1 7.5 4.2Zm0 1.7a.8.8 0 0 0-.77.58l-1.72 5.95a.55.55 0 0 0 .54.7h5.13a.85.85 0 0 1 .83 1.05l-1.08 4.44a.15.15 0 0 0 .27.12l3.75-5.93a.5.5 0 0 0 .05-.27V5.9H7.5Z"/><path d="M19.2 4.4a1 1 0 0 1 1 1v7.2a1 1 0 1 1-2 0V5.4a1 1 0 0 1 1-1Z"/></g></svg>',
    ic_block_artist: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M9.6 3.6a3.8 3.8 0 1 0 0 7.6 3.8 3.8 0 0 0 0-7.6Zm0 1.7a2.1 2.1 0 1 1 0 4.2 2.1 2.1 0 0 1 0-4.2Z"/><path d="M3 19.5A6.6 6.6 0 0 1 10.75 13a.85.85 0 1 1-.3 1.67A4.9 4.9 0 0 0 4.7 19.5a.85.85 0 0 1-1.7 0Z"/><path d="M16.8 12.4a4.4 4.4 0 1 0 0 8.8 4.4 4.4 0 0 0 0-8.8Zm0 1.6a2.8 2.8 0 1 1 0 5.6 2.8 2.8 0 0 1 0-5.6Z"/><path d="M15.09 13.99l4.52 4.52-1.1 1.1-4.52-4.52 1.1-1.1Z"/></g></svg>',
    ic_download: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M12 3.25a.95.95 0 0 1 .95.95v8.56l2.42-2.42a.95.95 0 1 1 1.34 1.34l-4.04 4.04a.95.95 0 0 1-1.34 0L7.29 11.68a.95.95 0 1 1 1.34-1.34l2.42 2.42V4.2a.95.95 0 0 1 .95-.95ZM4.45 15.4a.95.95 0 0 1 .95.95v1.15c0 .75.6 1.35 1.35 1.35h10.5c.75 0 1.35-.6 1.35-1.35v-1.15a.95.95 0 1 1 1.9 0v1.15A3.25 3.25 0 0 1 17.25 20.75H6.75A3.25 3.25 0 0 1 3.5 17.5v-1.15a.95.95 0 0 1 .95-.95Z"/></g></svg>',
    ic_search: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M10.5 3.1a7.4 7.4 0 1 0 4.6 13.2l4.76 4.77a.9.9 0 0 0 1.28-1.27l-4.77-4.77A7.4 7.4 0 0 0 10.5 3.1Zm-5.6 7.4a5.6 5.6 0 1 1 11.2 0 5.6 5.6 0 0 1-11.2 0Z"/></g></svg>',
    ic_back: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M14.78 4.97a1.05 1.05 0 0 1 0 1.48L9.23 12l5.55 5.55a1.05 1.05 0 1 1-1.48 1.48l-6.3-6.29a1.05 1.05 0 0 1 0-1.48l6.3-6.29a1.05 1.05 0 0 1 1.48 0Z"/></g></svg>',
    ic_forward: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd" transform="translate(24 0) scale(-1 1)"><path d="M14.78 4.97a1.05 1.05 0 0 1 0 1.48L9.23 12l5.55 5.55a1.05 1.05 0 1 1-1.48 1.48l-6.3-6.29a1.05 1.05 0 0 1 0-1.48l6.3-6.29a1.05 1.05 0 0 1 1.48 0Z"/></g></svg>',
    ic_down: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M5.22 8.97a1.02 1.02 0 0 1 1.44 0L12 14.31l5.34-5.34a1.02 1.02 0 1 1 1.44 1.44l-6.06 6.06a1.02 1.02 0 0 1-1.44 0L5.22 10.41a1.02 1.02 0 0 1 0-1.44Z"/></g></svg>',
    ic_close: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M6.22 6.22a1.02 1.02 0 0 1 1.44 0L12 10.56l4.34-4.34a1.02 1.02 0 1 1 1.44 1.44L13.44 12l4.34 4.34a1.02 1.02 0 1 1-1.44 1.44L12 13.44l-4.34 4.34a1.02 1.02 0 0 1-1.44-1.44L10.56 12 6.22 7.66a1.02 1.02 0 0 1 0-1.44Z"/></g></svg>',
    ic_more: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M6.25 12a1.65 1.65 0 1 1-3.3 0 1.65 1.65 0 0 1 3.3 0Zm7.4 0a1.65 1.65 0 1 1-3.3 0 1.65 1.65 0 0 1 3.3 0Zm5.75 1.65a1.65 1.65 0 1 0 0-3.3 1.65 1.65 0 0 0 0 3.3Z"/></g></svg>',
    ic_plus: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M12 4.25a1.05 1.05 0 0 1 1.05 1.05v5.65h5.65a1.05 1.05 0 1 1 0 2.1h-5.65v5.65a1.05 1.05 0 1 1-2.1 0v-5.65H5.3a1.05 1.05 0 1 1 0-2.1h5.65V5.3A1.05 1.05 0 0 1 12 4.25Z"/></g></svg>',
    ic_import: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M12 3.25a.95.95 0 0 1 .95.95v7.86l2.18-2.18a.95.95 0 1 1 1.34 1.34l-3.8 3.8a.95.95 0 0 1-1.34 0l-3.8-3.8a.95.95 0 1 1 1.34-1.34l2.18 2.18V4.2a.95.95 0 0 1 .95-.95ZM6.5 9.25a.9.9 0 0 1 0 1.8h-.75c-.75 0-1.35.6-1.35 1.35v5.1c0 .75.6 1.35 1.35 1.35h12.5c.75 0 1.35-.6 1.35-1.35v-5.1c0-.75-.6-1.35-1.35-1.35h-.75a.9.9 0 1 1 0-1.8h.75A3.15 3.15 0 0 1 21.4 12.4v5.1a3.15 3.15 0 0 1-3.15 3.15H5.75A3.15 3.15 0 0 1 2.6 17.5v-5.1a3.15 3.15 0 0 1 3.15-3.15h.75Z"/></g></svg>',
    refresh: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M12 3.6a8.4 8.4 0 0 1 6.72 3.36V5.35a.9.9 0 1 1 1.8 0v3.95a.9.9 0 0 1-.9.9h-3.95a.9.9 0 1 1 0-1.8h1.85A6.6 6.6 0 0 0 5.46 11.1a.9.9 0 1 1-1.78-.24A8.4 8.4 0 0 1 12 3.6Zm8.1 9.3a.9.9 0 0 1 .78 1.02A8.4 8.4 0 0 1 5.28 17.04v1.61a.9.9 0 1 1-1.8 0V14.7a.9.9 0 0 1 .9-.9h3.95a.9.9 0 1 1 0 1.8H6.48a6.6 6.6 0 0 0 12.06-2.7.9.9 0 0 1 1.56 0Z"/></g></svg>',
    ic_trash: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M9.5 3.25A1.75 1.75 0 0 1 11.25 1.5h1.5A1.75 1.75 0 0 1 14.5 3.25v.75h4.25a.9.9 0 1 1 0 1.8h-.92l-.68 11.63A2.75 2.75 0 0 1 14.4 20h-4.8a2.75 2.75 0 0 1-2.75-2.57L6.17 5.8h-.92a.9.9 0 1 1 0-1.8H9.5v-.75Zm1.8.25v.5h1.4v-.5a.25.25 0 0 0-.25-.25h-.9a.25.25 0 0 0-.25.25ZM7.98 5.8l.66 11.52c.03.49.44.88.96.88h4.8c.52 0 .93-.39.96-.88L16.02 5.8H7.98Zm2.27 2.95a.8.8 0 0 1 .8.8v5.2a.8.8 0 1 1-1.6 0v-5.2a.8.8 0 0 1 .8-.8Zm3.5 0a.8.8 0 0 1 .8.8v5.2a.8.8 0 1 1-1.6 0v-5.2a.8.8 0 0 1 .8-.8Z" transform="translate(0 1)"/></g></svg>',
    ic_edit: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M15.58 3.58a2.45 2.45 0 0 1 3.46 3.46l-8.95 8.95a2.2 2.2 0 0 1-1.02.58l-3.32.83a.9.9 0 0 1-1.09-1.09l.83-3.32c.1-.4.3-.75.58-1.02l8.95-8.95.56-.44Zm2.18 1.28a.65.65 0 0 0-.92 0l-.98.98.92.92.98-.98a.65.65 0 0 0 0-.92Zm-2.26 2.26-6.95 6.95a.5.5 0 0 0-.13.23l-.47 1.88 1.88-.47a.5.5 0 0 0 .23-.13l6.95-6.95-.92-.92-.59-.59ZM13.5 18.7a.9.9 0 0 1 .9-.9h5.35a.9.9 0 1 1 0 1.8H14.4a.9.9 0 0 1-.9-.9Z"/></g></svg>',
    ic_switch_platform: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M7.25 4.5a2.75 2.75 0 1 0 0 5.5 2.75 2.75 0 0 0 0-5.5Zm-1.15 2.75a1.15 1.15 0 1 1 2.3 0 1.15 1.15 0 0 1-2.3 0Zm10.65 6.75a2.75 2.75 0 1 0 0 5.5 2.75 2.75 0 0 0 0-5.5Zm-1.15 2.75a1.15 1.15 0 1 1 2.3 0 1.15 1.15 0 0 1-2.3 0ZM15.72 3.72a.88.88 0 0 1 1.24 0l2.32 2.32a.88.88 0 0 1 0 1.24l-2.32 2.32a.88.88 0 1 1-1.24-1.24l.82-.82h-4.29a.88.88 0 1 1 0-1.76h4.29l-.82-.82a.88.88 0 0 1 0-1.24ZM8.28 14.4a.88.88 0 0 1 0 1.24l-.82.82h4.29a.88.88 0 1 1 0 1.76H7.46l.82.82a.88.88 0 1 1-1.24 1.24l-2.32-2.32a.88.88 0 0 1 0-1.24l2.32-2.32a.88.88 0 0 1 1.24 0Z"/></g></svg>',
    ic_play_next: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M8 3.25h8A4.75 4.75 0 0 1 20.75 8v8A4.75 4.75 0 0 1 16 20.75H8A4.75 4.75 0 0 1 3.25 16V8A4.75 4.75 0 0 1 8 3.25ZM8 5a3 3 0 0 0-3 3v8a3 3 0 0 0 3 3h8a3 3 0 0 0 3-3V8a3 3 0 0 0-3-3H8Zm.15 4.18c0-.68.74-1.1 1.33-.75l4.02 2.42c.57.34.57 1.16 0 1.5l-4.02 2.42c-.59.35-1.33-.07-1.33-.75V9.18Zm7.2-.83a.8.8 0 0 1 .8.8v5.7a.8.8 0 1 1-1.6 0v-5.7a.8.8 0 0 1 .8-.8Z"/></g></svg>',
    ic_music: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M18.88 3.28a1.1 1.1 0 0 1 1.37 1.07v10.9a3.5 3.5 0 1 1-1.9-3.11V7.02l-7.6 1.9v8.08a3.5 3.5 0 1 1-1.9-3.11V6.35a1.1 1.1 0 0 1 .83-1.07l9.2-2Z"/></g></svg>',
    ic_comment_official: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M5.5 4.25h13A2.75 2.75 0 0 1 21.25 7v8.25A2.75 2.75 0 0 1 18.5 18h-7.1l-3.95 2.63A.9.9 0 0 1 6.05 19.9V18H5.5a2.75 2.75 0 0 1-2.75-2.75V7A2.75 2.75 0 0 1 5.5 4.25Zm0 1.7A1.05 1.05 0 0 0 4.45 7v8.25c0 .58.47 1.05 1.05 1.05h1.4a.85.85 0 0 1 .85.85v1.18l2.8-1.86a.85.85 0 0 1 .47-.17h7.48c.58 0 1.05-.47 1.05-1.05V7c0-.58-.47-1.05-1.05-1.05h-13ZM8.5 11.1a1.15 1.15 0 1 1-2.3 0 1.15 1.15 0 0 1 2.3 0Zm4.65 0a1.15 1.15 0 1 1-2.3 0 1.15 1.15 0 0 1 2.3 0Zm3.5 1.15a1.15 1.15 0 1 0 0-2.3 1.15 1.15 0 0 0 0 2.3Z"/></g></svg>',
    ic_share_official: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M17.5 3.5a2.75 2.75 0 1 0 0 5.5 2.75 2.75 0 0 0 0-5.5Zm-11 5.75a2.75 2.75 0 1 0 0 5.5 2.75 2.75 0 0 0 0-5.5Zm11 5.75a2.75 2.75 0 1 0 0 5.5 2.75 2.75 0 0 0 0-5.5Zm-8.28-4.76 5.9-3.16a.85.85 0 1 1 .8 1.5l-5.9 3.16a.85.85 0 1 1-.8-1.5Zm0 3.52a.85.85 0 0 1 1.15-.35l5.9 3.16a.85.85 0 1 1-.8 1.5l-5.9-3.16a.85.85 0 0 1-.35-1.15Z"/></g></svg>',
    ic_cast: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M5.75 4.25h12.5A2.75 2.75 0 0 1 21 7v8.5a2.75 2.75 0 0 1-2.75 2.75h-2.1a.9.9 0 1 1 0-1.8h2.1c.52 0 .95-.43.95-.95V7c0-.52-.43-.95-.95-.95H5.75c-.52 0-.95.43-.95.95v1.6a.9.9 0 1 1-1.8 0V7a2.75 2.75 0 0 1 2.75-2.75ZM3.9 11.9a.9.9 0 0 1 .9-.9A8.2 8.2 0 0 1 13 19.2a.9.9 0 1 1-1.8 0 6.4 6.4 0 0 0-6.4-6.4.9.9 0 0 1-.9-.9Zm0 3.6a.9.9 0 0 1 .9-.9 4.6 4.6 0 0 1 4.6 4.6.9.9 0 1 1-1.8 0 2.8 2.8 0 0 0-2.8-2.8.9.9 0 0 1-.9-.9Zm2.35 3.7a1.45 1.45 0 1 1-2.9 0 1.45 1.45 0 0 1 2.9 0Z"/></g></svg>',
    ic_style_wand: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><path d="M9.6 3.4c.28-.65 1.18-.65 1.46 0l1.46 3.45 3.45 1.46c.65.28.65 1.18 0 1.46l-3.45 1.46-1.46 3.45c-.28.65-1.18.65-1.46 0l-1.46-3.45-3.45-1.46c-.65-.28-.65-1.18 0-1.46l3.45-1.46L9.6 3.4Z" fill="#FFFFFF"/><path d="M16.95 13.1c.2-.46.86-.46 1.06 0l.82 1.94 1.94.82c.46.2.46.86 0 1.06l-1.94.82-.82 1.94c-.2.46-.86.46-1.06 0l-.82-1.94-1.94-.82c-.46-.2-.46-.86 0-1.06l1.94-.82.82-1.94Z" fill="#64D2FF"/></svg>',
    ic_sparkle: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><path d="M11.35 2.95c.26-.6 1.04-.6 1.3 0l1.42 3.28 3.28 1.42c.6.26.6 1.04 0 1.3l-3.28 1.42-1.42 3.28c-.26.6-1.04.6-1.3 0L9.93 10.37 6.65 8.95c-.6-.26-.6-1.04 0-1.3l3.28-1.42 1.42-3.28Z" fill="#64D2FF"/><path d="M17.55 13.75c.19-.43.81-.43 1 0l.68 1.52 1.52.68c.43.19.43.81 0 1l-1.52.68-.68 1.52c-.19.43-.81.43-1 0l-.68-1.52-1.52-.68c-.43-.19-.43-.81 0-1l1.52-.68.68-1.52Z" fill="#A5B4FC"/><path d="M6.05 14.35c.16-.36.64-.36.8 0l.5 1.15 1.15.5c.36.16.36.64 0 .8l-1.15.5-.5 1.15c-.16.36-.64.36-.8 0l-.5-1.15-1.15-.5c-.36-.16-.36-.64 0-.8l1.15-.5.5-1.15Z" fill="#FFFFFF"/></svg>',
    fullscreen: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M14.2 4.1a.85.85 0 0 1 .85-.85h4.85a.85.85 0 0 1 .85.85v4.85a.85.85 0 1 1-1.7 0V6.15l-4.25 4.25a.85.85 0 1 1-1.2-1.2l4.25-4.25h-2.8a.85.85 0 0 1-.85-.85ZM9.8 19.9a.85.85 0 0 1-.85.85H4.1a.85.85 0 0 1-.85-.85v-4.85a.85.85 0 1 1 1.7 0v2.8l4.25-4.25a.85.85 0 1 1 1.2 1.2l-4.25 4.25h2.8a.85.85 0 0 1 .85.85Z"/></g></svg>',
    shrink: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M7.8 3.6a.9.9 0 0 1 .9.9v2.1a2.1 2.1 0 0 1-2.1 2.1H4.5a.9.9 0 1 1 0-1.8h2.1a.3.3 0 0 0 .3-.3V4.5a.9.9 0 0 1 .9-.9Zm8.4 0a.9.9 0 0 1 .9.9v2.1c0 .17.13.3.3.3h2.1a.9.9 0 1 1 0 1.8h-2.1a2.1 2.1 0 0 1-2.1-2.1V4.5a.9.9 0 0 1 .9-.9ZM4.5 15.3h2.1a2.1 2.1 0 0 1 2.1 2.1v2.1a.9.9 0 1 1-1.8 0v-2.1a.3.3 0 0 0-.3-.3H4.5a.9.9 0 1 1 0-1.8Zm10.8 2.1a2.1 2.1 0 0 1 2.1-2.1h2.1a.9.9 0 1 1 0 1.8h-2.1a.3.3 0 0 0-.3.3v2.1a.9.9 0 1 1-1.8 0v-2.1Z"/></g></svg>',
    ic_volume: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M11.35 4.52a1.1 1.1 0 0 1 1.9.76v13.44a1.1 1.1 0 0 1-1.9.76L7.38 15.6H4.75A1.75 1.75 0 0 1 3 13.85v-3.7A1.75 1.75 0 0 1 4.75 8.4h2.63l3.97-3.88Zm4.58 3.92a.9.9 0 0 1 1.27-.04 5.25 5.25 0 0 1 0 7.2.9.9 0 1 1-1.31-1.23 3.45 3.45 0 0 0 0-4.74.9.9 0 0 1 .04-1.19Zm2.58-2.46a.9.9 0 0 1 1.27-.03 8.65 8.65 0 0 1 0 12.1.9.9 0 1 1-1.3-1.24 6.85 6.85 0 0 0 0-9.62.9.9 0 0 1 .03-1.21Z"/></g></svg>',
    ic_mute: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M11.35 4.52a1.1 1.1 0 0 1 1.9.76v13.44a1.1 1.1 0 0 1-1.9.76L7.38 15.6H4.75A1.75 1.75 0 0 1 3 13.85v-3.7A1.75 1.75 0 0 1 4.75 8.4h2.63l3.97-3.88Zm4.37 4.7a.9.9 0 0 1 1.27 0L18.5 10.73l1.51-1.51a.9.9 0 1 1 1.27 1.27L19.77 12l1.51 1.51a.9.9 0 1 1-1.27 1.27L18.5 13.27l-1.51 1.51a.9.9 0 1 1-1.27-1.27L17.23 12l-1.51-1.51a.9.9 0 0 1 0-1.27Z"/></g></svg>',
    symbol_clock: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18ZM4.8 12a7.2 7.2 0 1 1 14.4 0 7.2 7.2 0 0 1-14.4 0Zm7.2-4.35a.9.9 0 0 1 .9.9v3.1l2.22 1.33a.9.9 0 1 1-.92 1.54l-2.65-1.59a.9.9 0 0 1-.45-.78V8.55a.9.9 0 0 1 .9-.9Z"/></g></svg>',
    chip_music: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M18.88 3.28a1.1 1.1 0 0 1 1.37 1.07v10.9a3.5 3.5 0 1 1-1.9-3.11V7.02l-7.6 1.9v8.08a3.5 3.5 0 1 1-1.9-3.11V6.35a1.1 1.1 0 0 1 .83-1.07l9.2-2Z"/></g></svg>',
    chip_music_on: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="#64D2FF" fill-rule="evenodd" clip-rule="evenodd"><path d="M18.88 3.28a1.1 1.1 0 0 1 1.37 1.07v10.9a3.5 3.5 0 1 1-1.9-3.11V7.02l-7.6 1.9v8.08a3.5 3.5 0 1 1-1.9-3.11V6.35a1.1 1.1 0 0 1 .83-1.07l9.2-2Z"/></g></svg>',
    chip_library: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M6.5 3A1.5 1.5 0 0 1 8 1.5h8A1.5 1.5 0 0 1 17.5 3a.75.75 0 0 1-.75.75h-9.5A.75.75 0 0 1 6.5 3ZM4.75 5.75A1.25 1.25 0 0 1 6 4.5h12a1.25 1.25 0 0 1 1.25 1.25.75.75 0 0 1-.75.75H5.5a.75.75 0 0 1-.75-.75ZM5.75 8h12.5A2.75 2.75 0 0 1 21 10.75v7.5A2.75 2.75 0 0 1 18.25 21H5.75A2.75 2.75 0 0 1 3 18.25v-7.5A2.75 2.75 0 0 1 5.75 8Zm4.65 3.42a.95.95 0 0 0-1.45.81v4.54a.95.95 0 0 0 1.45.81l3.78-2.27a.95.95 0 0 0 0-1.62l-3.78-2.27Z"/></g></svg>',
    chip_library_on: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="#64D2FF" fill-rule="evenodd" clip-rule="evenodd"><path d="M6.5 3A1.5 1.5 0 0 1 8 1.5h8A1.5 1.5 0 0 1 17.5 3a.75.75 0 0 1-.75.75h-9.5A.75.75 0 0 1 6.5 3ZM4.75 5.75A1.25 1.25 0 0 1 6 4.5h12a1.25 1.25 0 0 1 1.25 1.25.75.75 0 0 1-.75.75H5.5a.75.75 0 0 1-.75-.75ZM5.75 8h12.5A2.75 2.75 0 0 1 21 10.75v7.5A2.75 2.75 0 0 1 18.25 21H5.75A2.75 2.75 0 0 1 3 18.25v-7.5A2.75 2.75 0 0 1 5.75 8Zm4.65 3.42a.95.95 0 0 0-1.45.81v4.54a.95.95 0 0 0 1.45.81l3.78-2.27a.95.95 0 0 0 0-1.62l-3.78-2.27Z"/></g></svg>',
    chip_queue: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M16.25 3.6a.95.95 0 0 1 1.16-.92l3.1.78a.95.95 0 0 1 .72.92v1.65a.95.95 0 0 1-1.18.92l-1.9-.48v8.03a3.25 3.25 0 1 1-1.9-2.96V3.6ZM3.75 6.25a.95.95 0 0 1 .95-.95h7.6a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Zm0 5.25a.95.95 0 0 1 .95-.95h7.6a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Zm0 5.25a.95.95 0 0 1 .95-.95h5.1a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Z"/></g></svg>',
    chip_queue_on: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="#64D2FF" fill-rule="evenodd" clip-rule="evenodd"><path d="M16.25 3.6a.95.95 0 0 1 1.16-.92l3.1.78a.95.95 0 0 1 .72.92v1.65a.95.95 0 0 1-1.18.92l-1.9-.48v8.03a3.25 3.25 0 1 1-1.9-2.96V3.6ZM3.75 6.25a.95.95 0 0 1 .95-.95h7.6a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Zm0 5.25a.95.95 0 0 1 .95-.95h7.6a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Zm0 5.25a.95.95 0 0 1 .95-.95h5.1a.95.95 0 1 1 0 1.9H4.7a.95.95 0 0 1-.95-.95Z"/></g></svg>',
    chip_play: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M7.35 4.86C7.35 3.63 8.7 2.88 9.76 3.52l10.02 6.08c1.01.61 1.01 2.09 0 2.7L9.76 18.38c-1.06.64-2.41-.11-2.41-1.34V4.86Z" transform="translate(0 1.05)"/></g></svg>',
    chip_play_on: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="#64D2FF" fill-rule="evenodd" clip-rule="evenodd"><path d="M7.35 4.86C7.35 3.63 8.7 2.88 9.76 3.52l10.02 6.08c1.01.61 1.01 2.09 0 2.7L9.76 18.38c-1.06.64-2.41-.11-2.41-1.34V4.86Z" transform="translate(0 1.05)"/></g></svg>',
    chip_more: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M6.25 12a1.65 1.65 0 1 1-3.3 0 1.65 1.65 0 0 1 3.3 0Zm7.4 0a1.65 1.65 0 1 1-3.3 0 1.65 1.65 0 0 1 3.3 0Zm5.75 1.65a1.65 1.65 0 1 0 0-3.3 1.65 1.65 0 0 0 0 3.3Z"/></g></svg>',
    chip_more_on: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="#64D2FF" fill-rule="evenodd" clip-rule="evenodd"><path d="M6.25 12a1.65 1.65 0 1 1-3.3 0 1.65 1.65 0 0 1 3.3 0Zm7.4 0a1.65 1.65 0 1 1-3.3 0 1.65 1.65 0 0 1 3.3 0Zm5.75 1.65a1.65 1.65 0 1 0 0-3.3 1.65 1.65 0 0 0 0 3.3Z"/></g></svg>',
    ic_view_list: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M4.2 6.5a1.1 1.1 0 1 1 2.2 0 1.1 1.1 0 0 1-2.2 0Zm4.3-.9h10.8a.9.9 0 1 1 0 1.8H8.5a.9.9 0 0 1 0-1.8ZM4.2 12a1.1 1.1 0 1 1 2.2 0 1.1 1.1 0 0 1-2.2 0Zm4.3-.9h10.8a.9.9 0 1 1 0 1.8H8.5a.9.9 0 0 1 0-1.8ZM4.2 17.5a1.1 1.1 0 1 1 2.2 0 1.1 1.1 0 0 1-2.2 0Zm4.3-.9h10.8a.9.9 0 1 1 0 1.8H8.5a.9.9 0 0 1 0-1.8Z"/></g></svg>',
    ic_view_grid: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><g fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"><path d="M4 5.75A1.75 1.75 0 0 1 5.75 4h4.5A1.75 1.75 0 0 1 12 5.75v4.5A1.75 1.75 0 0 1 10.25 12h-4.5A1.75 1.75 0 0 1 4 10.25v-4.5Zm1.75-.15a.15.15 0 0 0-.15.15v4.5c0 .08.07.15.15.15h4.5a.15.15 0 0 0 .15-.15v-4.5a.15.15 0 0 0-.15-.15h-4.5ZM13.75 4A1.75 1.75 0 0 0 12 5.75v4.5c0 .97.78 1.75 1.75 1.75h4.5A1.75 1.75 0 0 0 20 10.25v-4.5A1.75 1.75 0 0 0 18.25 4h-4.5Zm-.15 1.75a.15.15 0 0 1 .15-.15h4.5a.15.15 0 0 1 .15.15v4.5a.15.15 0 0 1-.15.15h-4.5a.15.15 0 0 1-.15-.15v-4.5ZM4 13.75A1.75 1.75 0 0 1 5.75 12h4.5A1.75 1.75 0 0 1 12 13.75v4.5A1.75 1.75 0 0 1 10.25 20h-4.5A1.75 1.75 0 0 1 4 18.25v-4.5Zm1.75-.15a.15.15 0 0 0-.15.15v4.5c0 .08.07.15.15.15h4.5a.15.15 0 0 0 .15-.15v-4.5a.15.15 0 0 0-.15-.15h-4.5ZM13.75 12A1.75 1.75 0 0 0 12 13.75v4.5c0 .97.78 1.75 1.75 1.75h4.5A1.75 1.75 0 0 0 20 18.25v-4.5A1.75 1.75 0 0 0 18.25 12h-4.5Zm-.15 1.75a.15.15 0 0 1 .15-.15h4.5a.15.15 0 0 1 .15.15v4.5a.15.15 0 0 1-.15.15h-4.5a.15.15 0 0 1-.15-.15v-4.5Z"/></g></svg>',
    ic_ipod: '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none"><path fill="currentColor" fill-rule="evenodd" d="M7 1h10a3 3 0 0 1 3 3v16a3 3 0 0 1-3 3H7a3 3 0 0 1-3-3V4a3 3 0 0 1 3-3Zm0 1.8A1.2 1.2 0 0 0 5.8 4v16A1.2 1.2 0 0 0 7 21.2h10a1.2 1.2 0 0 0 1.2-1.2V4A1.2 1.2 0 0 0 17 2.8H7Z"/><rect x="7.4" y="4.4" width="9.2" height="6.2" rx="1.1" fill="currentColor"/><path fill="currentColor" fill-rule="evenodd" d="M12 12a3.9 3.9 0 1 1 0 7.8 3.9 3.9 0 1 1 0-7.8Zm0 2.3a1.6 1.6 0 1 0 0 3.2 1.6 1.6 0 1 0 0-3.2Z"/></svg>',
    ic_lock: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><path fill="currentColor" fill-rule="evenodd" clip-rule="evenodd" d="M12 2.5a4.5 4.5 0 0 0-4.5 4.5v2.5H6.2A2.2 2.2 0 0 0 4 11.7v7.6A2.2 2.2 0 0 0 6.2 21.5h11.6a2.2 2.2 0 0 0 2.2-2.2v-7.6a2.2 2.2 0 0 0-2.2-2.2h-1.3V7A4.5 4.5 0 0 0 12 2.5Zm2.7 7V7a2.7 2.7 0 1 0-5.4 0v2.5h5.4Zm-8.5 1.8a.4.4 0 0 0-.4.4v7.6a.4.4 0 0 0 .4.4h11.6a.4.4 0 0 0 .4-.4v-7.6a.4.4 0 0 0-.4-.4H6.2Zm5.8 2.4a1.4 1.4 0 0 1 .9 2.47v1.43a.9.9 0 1 1-1.8 0v-1.43a1.4 1.4 0 0 1 .9-2.47Z"/></svg>',
    ic_unlock: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><path fill="currentColor" fill-rule="evenodd" clip-rule="evenodd" d="M12 2.5a4.5 4.5 0 0 0-4.5 4.5v2.5H6.2A2.2 2.2 0 0 0 4 11.7v7.6A2.2 2.2 0 0 0 6.2 21.5h11.6a2.2 2.2 0 0 0 2.2-2.2v-7.6a2.2 2.2 0 0 0-2.2-2.2H9.3V7a2.7 2.7 0 0 1 5.14-1.15.9.9 0 1 0 1.63-.77A4.5 4.5 0 0 0 12 2.5Zm-5.8 8.8a.4.4 0 0 0-.4.4v7.6a.4.4 0 0 0 .4.4h11.6a.4.4 0 0 0 .4-.4v-7.6a.4.4 0 0 0-.4-.4H6.2Zm5.8 2.4a1.4 1.4 0 0 1 .9 2.47v1.43a.9.9 0 1 1-1.8 0v-1.43a1.4 1.4 0 0 1 .9-2.47Z"/></svg>'
  };
  const ICON_ALIASES = {
    home: 'ic_home', roam: 'ic_roam', library: 'ic_library', settings: 'ic_settings',
    play: 'ic_play', pause: 'ic_pause', next: 'ic_next', previous: 'ic_previous', prev: 'ic_previous',
    repeat: 'ic_repeat', repeatOne: 'ic_repeat_one', shuffle: 'ic_shuffle', orderSeq: 'ic_order_seq',
    queue: 'ic_queue', heart: 'ic_heart', heartFill: 'ic_heart_fill', dislike: 'ic_dislike', blockArtist: 'ic_block_artist', download: 'ic_download',
    search: 'ic_search', left: 'ic_back', back: 'ic_back', right: 'ic_forward', down: 'ic_down',
    close: 'ic_close', more: 'ic_more', plus: 'ic_plus', import: 'ic_import', refresh: 'refresh',
    trash: 'ic_trash', edit: 'ic_edit', switchPlatform: 'ic_switch_platform', playNext: 'ic_play_next', music: 'ic_music',
    comment: 'ic_comment_official', share: 'ic_share_official', cast: 'ic_cast',
    styleWand: 'ic_style_wand', sparkle: 'ic_sparkle', scan: 'ic_sparkle',
    fullscreen: 'fullscreen', shrink: 'shrink', volume: 'ic_volume', mute: 'ic_mute', clock: 'symbol_clock',
    chipMusic: 'chip_music', chipLibrary: 'chip_library', chipQueue: 'chip_queue', chipPlay: 'chip_play', chipMore: 'chip_more',
    viewList: 'ic_view_list', viewGrid: 'ic_view_grid', lock: 'ic_lock', unlock: 'ic_unlock'
  };
  function svgMarkup(name, className) {
    const key = ICONS[name] ? name : (ICON_ALIASES[name] || 'ic_music');
    const raw = ICONS[key] || ICONS.ic_music;
    return className ? raw.replace('<svg ', '<svg class="' + className + '" ') : raw;
  }
  function svgIcon(name, className) {
    const holder = document.createElement('div');
    holder.innerHTML = svgMarkup(name, className);
    return holder.firstElementChild || document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  }
  function iconButton(name, label, handler, className) {
    const btn = h('button', 'icon-btn glass light ' + (className || '').trim());
    btn.type = 'button'; btn.setAttribute('aria-label', label);
    btn.appendChild(svgIcon(name)); btn.onclick = handler;
    return btn;
  }
  function coverUrl(value) {
    if (!value) return '';
    const text = String(value);
    if (/^(local|data|blob|lxmine-file):/i.test(text)) return text;
    if (/^https?:\/\//i.test(text)) return '/api/cover?url=' + encodeURIComponent(text);
    return text;
  }
  function rawCoverOf(item) {
    return String((item && (item.cover || item.coverUrl)) || '').trim();
  }
  function songSource(song) {
    return (song && (song.lxSource || SOURCE_OF_PROVIDER[song.provider] || (['kw','kg','wy','tx'].includes(song.source) ? song.source : ''))) || '';
  }
  function platformName(song) {
    const provider = song && (song.provider === 'netease' ? 'netease' : song.provider);
    return PROVIDER_LABEL[provider] || PROVIDER_LABEL[SOURCE_OF_PROVIDER[songSource(song)]] || (song && song.artist === '本地文件' ? '本地' : '音源');
  }
  function fmtTime(ms) {
    const value = Math.max(0, Number(ms) || 0);
    const total = Math.floor(value / 1000);
    const m = Math.floor(total / 60), s = total % 60;
    return m + ':' + String(s).padStart(2, '0');
  }
  function durationOf(song) { return Number(song && (song.durationMs || song.duration || song.dt) || 0); }
  function identity(song) {
    if (!song) return '';
    const src = songSource(song) || song.provider || 'x';
    let rawId = '';
    if (src === 'local' || song.provider === 'local') rawId = song.localFileId || song.localKey || String(song.id || '').replace(/^local:/, '') || song.name || '';
    else if (src === 'tx' || song.provider === 'qq') rawId = song.mid || song.songmid || song.id || song.name || '';
    else if (src === 'kg' || song.provider === 'kugou') rawId = String(song.hash || song.fileHash || song.audioHash || song.id || song.name || '').toLowerCase();
    else rawId = song.id || song.name || '';
    return src + ':' + String(rawId);
  }
  function escapeHtml(value) {
    return String(value == null ? '' : value).replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[ch]));
  }
  function cleanUiMessage(text) {
    let s = String(text == null ? '' : text);
    s = s.replace(/Error invoking remote method '[^']+':\s*(?:(?:Error|TypeError|RangeError):\s*)*/gi, '');
    s = s.replace(/^(?:(?:Error|TypeError|RangeError):\s*)+/i, '');
    return s.trim();
  }
  function notify(text, duration) {
    const clean = cleanUiMessage(text);
    const toast = $('#toast');
    toast.textContent = clean;
    toast.classList.add('show');
    clearTimeout(notify.timer);
    notify.timer = setTimeout(() => toast.classList.remove('show'), duration || 2600);
    console.log('[LxMine]', clean);
  }
  async function getJson(url, options) {
    const response = await fetch(url, Object.assign({ cache: 'no-store' }, options || {}));
    const text = await response.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch (_) { throw new Error('服务返回了无效数据'); }
    if (!response.ok || (data && data.error && data.ok === false)) throw new Error((data && (data.error || data.message)) || ('HTTP ' + response.status));
    return data;
  }

  /* ---------------- stage / colours ---------------- */
  const SMART_MODE_ID = (window.LxMineSmartStage && window.LxMineSmartStage.SMART_MODE_ID) || 'smart-auto';
  const SMART_MODE_TIP = (window.LxMineSmartStage && window.LxMineSmartStage.SMART_MODE_TIP) || '依据每首歌的曲风意象与专属声纹特征，智能匹配契合的动效模式（涵盖全部 MineRadio 与 Folia 动效及关闭动效纯享模式）。同一首歌在任意歌单、平台或设备再次播放都将稳定锁定相同的专属动效；未来版本新增动效时会自动重新匹配。';
  function effectiveStyleName() {
    if (S.styleName === SMART_MODE_ID) return S.resolvedStyleName || 'mine-7';
    return S.styleName;
  }
  function resolvedStyleLabel() {
    const eff = effectiveStyleName();
    return (MINE_STYLES.find(item => item[0] === eff) || [])[1] || '';
  }
  let smartStageSaveTimer = 0;
  function scheduleSmartStageSave() {
    clearTimeout(smartStageSaveTimer);
    smartStageSaveTimer = setTimeout(() => { smartStageSaveTimer = 0; saveStore(); }, 1200);
  }
  function updateSmartStage(forceCommit, skipPush) {
    if (S.styleName !== SMART_MODE_ID || !window.LxMineSmartStage) return;
    const candidates = MINE_STYLES.map(item => item[0]).filter(id => id !== SMART_MODE_ID);
    const decision = window.LxMineSmartStage.selectSmartMode({
      song: S.current,
      candidates,
      cache: S.smartStageCache,
      forceCommit: !!forceCommit
    });
    const prev = S.resolvedStyleName;
    S.resolvedStyleName = decision.modeId || 'mine-7';
    if (decision.ready && S.current && decision.songKey) {
      if (S.smartStageCache.catalogSignature !== decision.catalogSignature) {
        S.smartStageCache = { catalogSignature: decision.catalogSignature, choices: {} };
      }
      if (S.smartStageCache.choices[decision.songKey] !== S.resolvedStyleName) {
        S.smartStageCache.choices[decision.songKey] = S.resolvedStyleName;
        const keys = Object.keys(S.smartStageCache.choices);
        if (keys.length > 500) delete S.smartStageCache.choices[keys[0]];
        scheduleSmartStageSave();
      }
    }
    if (!skipPush && prev !== S.resolvedStyleName) pushStageMetadata();
  }
  function openSmartStageInfoModal() {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '随声绘色'));
    box.appendChild(h('p', 'muted', SMART_MODE_TIP));
    if (S.styleName === SMART_MODE_ID && resolvedStyleLabel()) {
      const tag = h('p', '', '当前歌曲匹配动效：' + resolvedStyleLabel());
      tag.style.color = 'var(--accent)';
      tag.style.fontSize = '13px';
      box.appendChild(tag);
    }
    const actions = h('div', 'modal-actions');
    const ok = h('button', 'pill-btn accent', '知道了');
    ok.onclick = () => closeModal(backdrop);
    actions.appendChild(ok);
    box.appendChild(actions);
    backdrop.appendChild(box);
  }
  function openPlayTransitionInfoModal() {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '混韵天成'));
    box.appendChild(h('p', 'muted', '开启后会自动分析播放队列中相邻两首歌曲的节拍能量与尾奏/前奏区间，提前预载下一首并以等功率曲线平滑衔接，减少切歌冷场与突兀停顿。\n\n若需手动精确对比单曲或使用单曲循环，可随时在此或播放页「更多」中关闭。'));
    const actions = h('div', 'modal-actions');
    const ok = h('button', 'pill-btn accent', '知道了');
    ok.onclick = () => closeModal(backdrop);
    actions.appendChild(ok);
    box.appendChild(actions);
    backdrop.appendChild(box);
  }
  function makeSliderResetBtn(label, onReset, isModified) {
    const btn = h('button', 'slider-reset-btn' + (isModified ? ' modified' : ''));
    btn.type = 'button';
    btn.title = '恢复默认' + (label || '');
    btn.setAttribute('aria-label', '恢复默认' + (label || ''));
    btn.appendChild(svgIcon('refresh'));
    btn.onclick = event => {
      event.stopPropagation();
      if (typeof onReset === 'function') onReset();
    };
    return btn;
  }
  let stageWindowVisible = !document.hidden;
  let previousStageStyle = effectiveStyleName();
  let lastMineStyle = (effectiveStyleName() === 'off' || String(effectiveStyleName() || '').startsWith('folia-')) ? 'mine-7' : effectiveStyleName();
  let lastFoliaStyle = String(effectiveStyleName() || '').startsWith('folia-') ? effectiveStyleName() : 'folia-partita';
  function activeStageFrameId() {
    const eff = effectiveStyleName();
    if (eff === 'off' || S.stageGraphicsFailed) return 'plain-stage-frame';
    return String(eff || '').startsWith('folia-') ? 'folia-stage-frame' : 'stage-frame';
  }
  function syncDynamicStageReadyFlag() {
    const eff = effectiveStyleName();
    if (eff === 'off' || S.stageGraphicsFailed) {
      S.dynamicStageReady = false;
      return;
    }
    S.dynamicStageReady = String(eff || '').startsWith('folia-') ? !!S.foliaStageReady : !!S.mineStageReady;
  }
  function stageWindow() {
    try { return document.getElementById(activeStageFrameId())?.contentWindow || null; } catch (_) { return null; }
  }
  let immersiveEdgeHideTimer = 0;
  let immersiveEnteredAt = 0;
  let immersiveRequireLeave = false;
  function setImmersiveEdgePeek(show) {
    clearTimeout(immersiveEdgeHideTimer);
    immersiveEdgeHideTimer = 0;
    const allow = !!show && !!S.detailOpen && document.body.classList.contains('detail-immersive');
    document.body.classList.toggle('immersive-edge-peek', allow);
  }
  function scheduleImmersiveEdgeHide(delayMs = 90) {
    if (!document.body.classList.contains('immersive-edge-peek')) return;
    if (delayMs <= 0) {
      setImmersiveEdgePeek(false);
      return;
    }
    if (immersiveEdgeHideTimer) return;
    immersiveEdgeHideTimer = setTimeout(() => setImmersiveEdgePeek(false), delayMs);
  }
  function isInImmersiveEdgeHotZone(clientX, clientY) {
    const w = window.innerWidth || 0;
    const minY = document.body.classList.contains('window-fullscreen') ? 0 : 28;
    return clientX >= (w - 94) && clientX <= w && clientY >= minY && clientY <= 92;
  }
  function handleImmersiveEdgePointer(clientX, clientY) {
    if (!S.detailOpen || !document.body.classList.contains('detail-immersive')) return;
    if (!isInImmersiveEdgeHotZone(clientX, clientY)) {
      immersiveRequireLeave = false;
      const farOutside = clientX < (window.innerWidth - 116) || clientY > 112 || clientY < 20;
      scheduleImmersiveEdgeHide(farOutside ? 0 : 90);
      return;
    }
    if (immersiveRequireLeave && (Date.now() - immersiveEnteredAt) < 750) return;
    immersiveRequireLeave = false;
    setImmersiveEdgePeek(true);
  }
  function bindStageImmersivePointer(frame) {
    try {
      const doc = frame && frame.contentWindow && frame.contentWindow.document;
      if (!doc || doc.__lxmineImmersivePointerBound) return;
      doc.__lxmineImmersivePointerBound = true;
      doc.addEventListener('pointermove', (ev) => {
        if (!S.detailOpen || !document.body.classList.contains('detail-immersive')) return;
        const rect = frame.getBoundingClientRect();
        handleImmersiveEdgePointer(rect.left + ev.clientX, rect.top + ev.clientY);
      }, { passive: true });
      doc.addEventListener('pointerdown', (ev) => {
        if (!S.detailOpen || !document.body.classList.contains('detail-immersive')) return;
        const rect = frame.getBoundingClientRect();
        if (!isInImmersiveEdgeHotZone(rect.left + ev.clientX, rect.top + ev.clientY)) {
          setImmersiveEdgePeek(false);
        }
      }, { passive: true });
    } catch (_) {}
  }
  function setDetailImmersive(immersive) {
    const hidden = !!S.detailOpen && !!immersive;
    const prevHidden = document.body.classList.contains('detail-immersive');
    document.body.classList.toggle('detail-immersive', hidden);
    clearTimeout(immersiveEdgeHideTimer);
    immersiveEdgeHideTimer = 0;
    document.body.classList.remove('immersive-edge-peek');
    if (hidden && !prevHidden) {
      immersiveEnteredAt = Date.now();
      immersiveRequireLeave = true;
    } else if (!hidden) {
      immersiveRequireLeave = false;
    }
    const dock = document.getElementById('dock-stack');
    if (dock) dock.inert = hidden;
    document.querySelectorAll('#detail-head > :not(#immersive-btn)').forEach(node => { node.inert = hidden; });
    const immBtn = $('#immersive-btn');
    if (immBtn) {
      if (hidden && document.activeElement === immBtn) immBtn.blur();
      // Preserve liquid-glass .glass-surface child AND keep the exact mobile fullscreen.svg glyph!
      immBtn.setAttribute('aria-label', hidden ? '退出沉浸模式' : '沉浸模式');
      immBtn.setAttribute('title', hidden ? '退出沉浸模式' : '沉浸模式');
    }
    if (prevHidden !== hidden && S.detailOpen) {
      const insets = { topInset: hidden ? 24 : 68, bottomInset: hidden ? 28 : 176 };
      for (const target of stageWindowsForUpdate()) {
        try { target.lxmineStage?.setInsets?.(insets); } catch (_) {}
      }
    }
  }
  function stageWindowsForUpdate() {
    return ['stage-frame', 'folia-stage-frame', 'plain-stage-frame']
      .map(id => document.getElementById(id)?.contentWindow)
      .filter(target => target?.lxmineStage);
  }
  function initStage() {
    ['stage-frame', 'folia-stage-frame', 'plain-stage-frame'].forEach(id => {
      const frame = document.getElementById(id);
      if (!frame) return;
      const isDynamic = id === 'stage-frame' || id === 'folia-stage-frame';
      const degraded = () => {
        if (!isDynamic || S.stageGraphicsFailed) return;
        S.stageGraphicsFailed = true; S.mineStageReady = false; S.foliaStageReady = false;
        S.mineStageMounted = false; S.foliaStageMounted = false;
        S.dynamicStageReady = false; S.dynamicStageMounted = false; S.plainStageMounted = true;
        pushStagePresentation();
        notify('图形资源暂不可用，已临时使用纯文字歌词');
      };
      const visualReady = () => {
        if (!isDynamic || frame.dataset.ready !== '1' || S.stageGraphicsFailed) return;
        if (id === 'stage-frame') S.mineStageReady = true;
        if (id === 'folia-stage-frame') S.foliaStageReady = true;
        const prevReady = !!S.dynamicStageReady;
        syncDynamicStageReadyFlag();
        if (prevReady !== !!S.dynamicStageReady) pushStagePresentation();
      };
      const ready = () => {
        bindStageImmersivePointer(frame);
        if (frame.contentWindow?.__lxmineStageUnavailable) { degraded(); return; }
        if (!frame.contentWindow?.lxmineStage) return;
        frame.contentWindow.__lxmineNative = { seek: ms => seekTo(Number(ms) || 0), visualReady, degraded,
          immersive: show => {
            if (S.detailOpen && !S.commentsOpen && frame.style.pointerEvents === 'auto' && frame.style.opacity === '1') setDetailImmersive(String(show) !== '1');
          } };
        frame.dataset.ready = '1';
        if (id === 'folia-stage-frame') S.foliaStageReady = true;
        syncDynamicStageReadyFlag();
        pushStagePresentation(); pushStageMetadata(); pushStageClock(true);
      };
      bindStageImmersivePointer(frame);
      frame.addEventListener('load', () => { bindStageImmersivePointer(frame); ready(); });
      window.addEventListener('message', event => {
        if (event.source !== frame.contentWindow || event.origin !== location.origin) return;
        if (event.data?.type === 'lxmine-stage-ready') ready();
        if (event.data?.type === 'lxmine-stage-visual-ready') visualReady();
        if (event.data?.type === 'lxmine-stage-degraded') degraded();
      });
    });
  }
  function stageAudioUrl() {
    const url = S.playbackUrl || '';
    if (!url) return '';
    if (/^https?:\/\//i.test(url)) return location.origin + '/api/audio?url=' + encodeURIComponent(url);
    return url;
  }
  function stageCoverSource(song) {
    const text = String((song && song.cover) || '');
    if (!text) return '';
    // The stage has its own /api/cover proxy; unwrap ours so the artwork is
    // not fetched through two nested proxies (which breaks window decoding).
    if (text.charAt(0) === '/' || /^https?:\/\//i.test(text)) {
      try {
        const url = new URL(text, location.href);
        if (url.pathname === '/api/cover') {
          const inner = url.searchParams.get('url');
          if (inner) return inner;
        }
        return text;
      } catch (_) { return text; }
    }
    return text;
  }
  function pushStageMetadata() {
    clearTimeout(pushStageMetadata.retryTimer);
    pushStagePresentation();
    if (!S.current) return;
    const win = stageWindow();
    if (!win || !win.lxmineStage) pushStageMetadata.retryTimer = setTimeout(pushStageMetadata, 220);
    const cover = stageCoverSource(S.current);
    const lyricColors = resolveLyricColors('detail');
    const effStyle = effectiveStyleName();
    const scaleVal = Math.max(0.55, Math.min(1.5, Number(S.lyricFontSize) || 1));
    const spacingVal = Math.max(0.85, Math.min(1.8, Number(S.lyricLineSpacing) || 1.2));
    const maxLinesVal = Math.max(0, Math.min(10, Math.round(Number(S.lyricMaxLines) || 0)));
    const data = {
      id: identity(S.current),
      audioUrl: stageAudioUrl(),
      mode: effStyle,
      lines: S.lyrics.map(line => {
        const auxText = [S.lyricShowTranslation ? line.translation : '', S.lyricShowRomaji ? line.romaji : ''].filter(Boolean).join('\n');
        return { timeMs: line.time, text: line.text, ...(auxText ? { translation: auxText } : {}), ...(line.words ? { words: line.words } : {}) };
      }),
      translationLines: S.lyrics
        .filter(line => (S.lyricShowTranslation && line.translation) || (S.lyricShowRomaji && line.romaji))
        .map(line => ({ timeMs: line.time, text: [S.lyricShowTranslation ? line.translation : '', S.lyricShowRomaji ? line.romaji : ''].filter(Boolean).join('\n') })),
      lyricColorMode: S.lyricColorMode.endsWith('gradient') ? 'custom-gradient' : 'custom-solid',
      lyricColors: { primary: lyricColors.primary, secondary: lyricColors.secondary, highlight: lyricColors.gradient ? lyricColors.secondary : lyricColors.highlight, glow: lyricColors.glow },
      name: S.current.name || '',
      singer: S.current.artist || S.current.singer || '',
      cover: cover ? new URL(cover, location.href).href : '',
      duration: Math.max(
        S.duration || durationOf(S.current) || 0,
        S.lyrics.length ? ((Number(S.lyrics[S.lyrics.length - 1].time) || 0) + 5000) : 0
      ),
      lyricOffset: Number(S.lyricOffset) || 0,
      lyricScale: scaleVal,
      lyricLineSpacing: spacingVal,
      lyricMaxLines: maxLinesVal,
      resetCameraOnSong: S.stageResetCameraOnSong !== false,
      appearance: document.body.classList.contains('light-theme') ? 'light' : 'dark',
      bgImage: S.stageBgImage || '',
      bgOpacity: S.stageBgOpacity,
      bgMode: S.stageBgMode,
      bgBlur: S.stageBgBlur,
      bgScale: S.stageBgScale,
      wallpaperBgOpacity: S.wallpaperBgOpacity,
      wallpaperOverallOpacity: S.wallpaperOverallOpacity,
      topInset: document.body.classList.contains('detail-immersive') ? 24 : 68,
      bottomInset: document.body.classList.contains('detail-immersive') ? 28 : 176
    };
    document.documentElement.style.setProperty('--lyric-detail-scale', String(scaleVal));
    const playingNow = stageClockPlaying();
    const livePosMs = liveStagePositionMs();
    const isFoliaActive = String(effStyle || '').startsWith('folia-');
    if (effStyle !== 'off') {
      if (isFoliaActive) lastFoliaStyle = effStyle;
      else lastMineStyle = effStyle;
    }
    const mineWin = document.getElementById('stage-frame')?.contentWindow;
    const foliaWin = document.getElementById('folia-stage-frame')?.contentWindow;
    const plainWin = document.getElementById('plain-stage-frame')?.contentWindow;
    if (mineWin?.lxmineStage && !isFoliaActive) {
      try {
        mineWin.lxmineStage.metadata({ ...data, mode: lastMineStyle, positionMs: livePosMs, playing: playingNow });
        mineWin.lxmineStage.clock({ positionMs: livePosMs, playing: playingNow });
      } catch (error) { console.warn('[Stage] mine metadata', error); }
    }
    if (foliaWin?.lxmineStage && isFoliaActive) {
      try {
        foliaWin.lxmineStage.metadata({ ...data, mode: lastFoliaStyle, positionMs: livePosMs, playing: playingNow });
        foliaWin.lxmineStage.clock({ positionMs: livePosMs, playing: playingNow });
      } catch (error) { console.warn('[Stage] folia metadata', error); }
    }
    if (plainWin?.lxmineStage && (effStyle === 'off' || S.stageGraphicsFailed || !S.dynamicStageReady)) {
      try {
        plainWin.lxmineStage.metadata({ ...data, mode: 'off', positionMs: livePosMs, playing: playingNow });
        plainWin.lxmineStage.clock({ positionMs: livePosMs, playing: playingNow });
      } catch (error) { console.warn('[Stage] plain metadata', error); }
    }
    S.wallpaperStage = data;
    if (S.wallpaperMode) window.desktopWindow?.updateWallpaperMode?.({ stage: data, clock: { positionMs: livePosMs, playing: playingNow } }).catch(() => {});
  }
  function applyCustomBgLayers(backEl, frontEl, vigEl, imgUrl, modeRaw, blurRaw, scaleRaw, opacityVal) {
    if (!frontEl) return;
    if (!imgUrl) {
      frontEl.style.backgroundImage = 'none';
      if (backEl) { backEl.style.display = 'none'; backEl.style.backgroundImage = 'none'; }
      if (vigEl) vigEl.style.display = 'none';
      return;
    }
    const urlCss = 'url("' + String(imgUrl).replace(/\\/g, '\\\\').replace(/"/g, '%22') + '")';
    const mode = normalizeBgMode(modeRaw);
    const blurPx = Math.max(0, Math.min(24, Number(blurRaw) || 0));
    const scaleVal = Math.max(1.0, Math.min(1.6, Number(scaleRaw) || 1.0));
    const bleed = blurPx > 0 ? (1 + blurPx * 0.0045) : 1;
    const opStr = Math.max(0, Math.min(1, Number(opacityVal))).toFixed(3);
    frontEl.style.backgroundImage = urlCss;
    frontEl.style.opacity = opStr;
    frontEl.style.maskImage = 'none';
    frontEl.style.webkitMaskImage = 'none';
    if (backEl) { backEl.style.display = 'none'; backEl.style.opacity = opStr; }
    if (vigEl) { vigEl.style.display = 'none'; vigEl.style.opacity = opStr; }
    if (mode === 'contain') {
      if (backEl) {
        backEl.style.display = 'block';
        backEl.style.backgroundImage = urlCss;
        backEl.style.backgroundSize = 'cover';
        backEl.style.backgroundRepeat = 'no-repeat';
        backEl.style.filter = `blur(${Math.max(24, blurPx + 20)}px) saturate(1.18) brightness(0.68)`;
        backEl.style.transform = 'scale(1.14)';
        backEl.style.opacity = (Math.max(0, Math.min(1, Number(opacityVal))) * 0.92).toFixed(3);
      }
      frontEl.style.backgroundSize = 'contain';
      frontEl.style.backgroundRepeat = 'no-repeat';
      frontEl.style.filter = blurPx > 0.1 ? `blur(${blurPx}px)` : 'none';
      frontEl.style.transform = `scale(${scaleVal.toFixed(3)})`;
    } else if (mode === 'stretch') {
      frontEl.style.backgroundSize = '100% 100%';
      frontEl.style.backgroundRepeat = 'no-repeat';
      frontEl.style.filter = blurPx > 0.1 ? `blur(${blurPx}px)` : 'none';
      frontEl.style.transform = `scale(${(scaleVal * bleed).toFixed(3)})`;
    } else if (mode === 'tile') {
      frontEl.style.backgroundSize = `${Math.round(240 * scaleVal)}px auto`;
      frontEl.style.backgroundRepeat = 'repeat';
      frontEl.style.filter = blurPx > 0.1 ? `blur(${blurPx}px)` : 'none';
      frontEl.style.transform = bleed > 1.001 ? `scale(${bleed.toFixed(3)})` : 'none';
    } else if (mode === 'depth') {
      const frontBlur = Math.round(blurPx * 0.25 * 10) / 10;
      if (backEl) {
        backEl.style.display = 'block';
        backEl.style.backgroundImage = urlCss;
        backEl.style.backgroundSize = 'cover';
        backEl.style.backgroundRepeat = 'no-repeat';
        backEl.style.filter = `blur(${Math.max(18, blurPx + 18)}px) saturate(1.24) brightness(0.82)`;
        backEl.style.transform = `scale(${(scaleVal * 1.12).toFixed(3)})`;
      }
      frontEl.style.backgroundSize = 'cover';
      frontEl.style.backgroundRepeat = 'no-repeat';
      frontEl.style.filter = frontBlur > 0.1 ? `blur(${frontBlur}px)` : 'none';
      frontEl.style.transform = `scale(${(scaleVal * 1.02).toFixed(3)})`;
      const mask = 'radial-gradient(ellipse 68% 62% at 50% 46%, #000 24%, rgba(0,0,0,0.82) 48%, transparent 86%)';
      frontEl.style.maskImage = mask;
      frontEl.style.webkitMaskImage = mask;
      if (vigEl) {
        vigEl.style.display = 'block';
        vigEl.style.background = 'radial-gradient(ellipse 76% 72% at 50% 46%, transparent 38%, rgba(0,0,0,0.34) 100%)';
      }
    } else {
      frontEl.style.backgroundSize = 'cover';
      frontEl.style.backgroundRepeat = 'no-repeat';
      frontEl.style.filter = blurPx > 0.1 ? `blur(${blurPx}px)` : 'none';
      frontEl.style.transform = `scale(${(scaleVal * bleed).toFixed(3)})`;
    }
  }
  function applyStageFallbackBg(song) {
    const fallback = document.getElementById('stage-fallback');
    if (!fallback) return;
    const op = Math.max(0, Math.min(1, Number(S.stageBgOpacity)));
    const hasCustom = !!(S.stageBgImage && S.stageBgImage.length > 0);
    fallback.classList.toggle('has-custom-bg', hasCustom);
    if (hasCustom) {
      fallback.style.backgroundImage = 'none';
      fallback.style.opacity = '1';
      applyCustomBgLayers(
        document.getElementById('stage-fallback-back'),
        document.getElementById('stage-fallback-front'),
        document.getElementById('stage-fallback-vig'),
        S.stageBgImage, S.stageBgMode, S.stageBgBlur, S.stageBgScale, op
      );
    } else {
      const cur = song !== undefined ? song : S.current;
      const cover = cur && cur.cover ? coverUrl(cur.cover) : '';
      fallback.style.backgroundImage = cover ? 'url("' + cover.replace(/"/g, '%22') + '")' : 'none';
      fallback.style.opacity = op.toFixed(3);
    }
  }
  function pushStageBackground() {
    applyStageFallbackBg();
    const payload = {
      bgImage: S.stageBgImage || '',
      bgOpacity: S.stageBgOpacity,
      bgMode: S.stageBgMode,
      bgBlur: S.stageBgBlur,
      bgScale: S.stageBgScale,
      wallpaperBgOpacity: S.wallpaperBgOpacity,
      wallpaperOverallOpacity: S.wallpaperOverallOpacity
    };
    for (const target of stageWindowsForUpdate()) {
      try {
        if (typeof target.lxmineStage?.setBackground === 'function') target.lxmineStage.setBackground(payload);
      } catch (_) {}
    }
    if (S.wallpaperMode && S.wallpaperStage) {
      S.wallpaperStage = Object.assign({}, S.wallpaperStage, payload);
      window.desktopWindow?.updateWallpaperMode?.({ stage: S.wallpaperStage, clock: { positionMs: S.position, playing: !!S.playing } }).catch(() => {});
    }
  }
  function saveStageBgImage(dataUrl) {
    S.stageBgImage = dataUrl || '';
    try {
      if (S.stageBgImage) localStorage.setItem(STORE_KEY + '.stageBgImage', S.stageBgImage);
      else localStorage.removeItem(STORE_KEY + '.stageBgImage');
    } catch (_) {
      notify('图片过大，无法持久保存');
    }
    if (S.stageBgImage) refreshLyricPalette(S.stageBgImage);
    else refreshLyricPalette(S.current && S.current.cover);
    pushStageBackground();
  }
  function pickStageBgImage(onDone) {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = 'image/*';
    input.onchange = () => {
      const file = input.files && input.files[0];
      if (!file) return;
      const reader = new FileReader();
      reader.onload = () => {
        const raw = String(reader.result || '');
        const img = new Image();
        img.onload = () => {
          try {
            const maxDim = 1920;
            const scale = Math.min(1, maxDim / Math.max(img.width || 1, img.height || 1));
            const canvas = document.createElement('canvas');
            canvas.width = Math.max(1, Math.round((img.width || 1) * scale));
            canvas.height = Math.max(1, Math.round((img.height || 1) * scale));
            canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
            saveStageBgImage(canvas.toDataURL('image/jpeg', 0.86));
          } catch (_) {
            saveStageBgImage(raw);
          }
          notify('已更新播放页自定义背景图');
          if (onDone) onDone();
        };
        img.onerror = () => notify('图片读取失败');
        img.src = raw;
      };
      reader.readAsDataURL(file);
    };
    input.click();
  }
  function applyPageCustomBg() {
    const backEl = document.getElementById('page-custom-bg-back');
    const imgEl = document.getElementById('page-custom-bg-img');
    const vigEl = document.getElementById('page-custom-bg-vig');
    const hasBg = !!(S.pageBgImage && S.pageBgImage.length > 0);
    document.body.classList.toggle('has-page-custom-bg', hasBg);
    if (!imgEl) return;
    const op = Math.max(0.10, Math.min(0.85, Number(S.pageBgOpacity) || 0.35));
    applyCustomBgLayers(backEl, imgEl, vigEl, hasBg ? S.pageBgImage : '', S.pageBgMode, S.pageBgBlur, S.pageBgScale, op);
  }
  function savePageBgImage(dataUrl) {
    S.pageBgImage = dataUrl || '';
    try {
      if (S.pageBgImage) localStorage.setItem(STORE_KEY + '.pageBgImage', S.pageBgImage);
      else localStorage.removeItem(STORE_KEY + '.pageBgImage');
    } catch (_) {
      notify('图片过大，无法持久保存');
    }
    applyPageCustomBg();
  }
  function pickPageBgImage(onDone) {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = 'image/*';
    input.onchange = () => {
      const file = input.files && input.files[0];
      if (!file) return;
      const reader = new FileReader();
      reader.onload = () => {
        const raw = String(reader.result || '');
        const img = new Image();
        img.onload = () => {
          try {
            const maxDim = 1920;
            const scale = Math.min(1, maxDim / Math.max(img.width || 1, img.height || 1));
            const canvas = document.createElement('canvas');
            canvas.width = Math.max(1, Math.round((img.width || 1) * scale));
            canvas.height = Math.max(1, Math.round((img.height || 1) * scale));
            canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
            savePageBgImage(canvas.toDataURL('image/jpeg', 0.86));
          } catch (_) {
            savePageBgImage(raw);
          }
          notify('已更新页面自定义背景图');
          if (onDone) onDone();
        };
        img.onerror = () => notify('图片读取失败');
        img.src = raw;
      };
      reader.readAsDataURL(file);
    };
    input.click();
  }
  function liveStagePositionMs() {
    if (audio && audio.readyState >= 1 && !S.resolving && !(typeof seekGuardUntil !== 'undefined' && seekGuardUntil > Date.now())) {
      const live = Number(audio.currentTime);
      if (Number.isFinite(live) && live >= 0) return live * 1000;
    }
    return Math.max(0, Number(S.position) || 0);
  }
  function setStageSong(song, skipPush) {
    refreshLyricPalette(S.stageBgImage || (song && song.cover));
    applyStageFallbackBg(song);
    updateSmartStage(false, true);
    if (!skipPush) pushStageMetadata();
  }
  let audioBuffering = false;
  let audioStallWatchdog = 0;
  let audioStallRecoverCount = 0;
  function clearAudioStallWatchdog() {
    if (audioStallWatchdog) { clearTimeout(audioStallWatchdog); audioStallWatchdog = 0; }
  }
  function scheduleAudioStallWatchdog() {
    clearAudioStallWatchdog();
    if (!S.playing || !S.playRequested || S.resolving || !S.current || !audio || audio.paused) return;
    const stallToken = S.resolveToken;
    const stallTime = Number(audio.currentTime) || 0;
    audioStallWatchdog = setTimeout(() => {
      audioStallWatchdog = 0;
      if (stallToken !== S.resolveToken || !S.playing || !S.playRequested || S.resolving || !S.current || !audio || audio.paused) return;
      const nowTime = Number(audio.currentTime) || 0;
      const stillStuck = (audioBuffering || audio.readyState < 3 || audio.seeking) && Math.abs(nowTime - stallTime) < 0.08;
      if (!stillStuck) {
        audioBuffering = false;
        pushStageClock(true);
        return;
      }
      if (typeof audioFxGraph !== 'undefined' && audioFxGraph && audioFxGraph.ctx && audioFxGraph.ctx.state !== 'running') {
        try { audioFxGraph.ctx.resume().catch(() => {}); } catch (_) {}
      }
      if (audioStallRecoverCount >= 1) return;
      audioStallRecoverCount += 1;
      const resumeMs = Math.max(0, Math.round(liveStagePositionMs()));
      void playSong(S.current, S.queue, {
        startMs: resumeMs,
        autoPlay: true,
        forceResolve: true,
        preserveQueue: true,
        preserveRoam: Boolean(S.roamMode),
        keepFeedId: true,
      });
    }, 5500);
  }
  function stageClockPlaying() {
    // In Soundfield peer/slave mode, local <audio> stays paused while soundfield-audio plays PCM/URL.
    if (window.LxMineSoundfieldUI && window.LxMineSoundfieldUI.isSlaveMode && window.LxMineSoundfieldUI.isSlaveMode()) {
      return !!S.playing;
    }
    if (S.resolving || audioBuffering) return false;
    // Keep the stage clock advancing smoothly during the 620ms pause fade-out while audio is still
    // audible, and immediately halt whenever the underlying <audio> element is paused, seeking, or starved.
    if (audio && (audio.paused || audio.seeking || audio.readyState < 3)) return false;
    if (playPauseFadeMode === 'out') return true;
    return !!S.playing;
  }
  function pushStageClock(force) {
    const posMs = liveStagePositionMs();
    const playingNow = stageClockPlaying();
    const now = performance.now();
    const expectedMs = (pushStageClock.lastPos || 0) + (pushStageClock.lastPlaying ? (now - (pushStageClock.lastAt || now)) : 0);
    const shouldPush = force
      || !pushStageClock.lastAt
      || pushStageClock.lastPlaying !== playingNow
      || Math.abs(posMs - expectedMs) > 90
      || (playingNow && (now - pushStageClock.lastAt) >= 1000);
    if (shouldPush) {
      pushStageClock.lastPos = posMs;
      pushStageClock.lastPlaying = playingNow;
      pushStageClock.lastAt = now;
      const activeId = typeof activeStageFrameId === 'function' ? activeStageFrameId() : '';
      const activeTarget = activeId ? document.getElementById(activeId)?.contentWindow : null;
      if (activeTarget?.lxmineStage) {
        try { activeTarget.lxmineStage.clock({ positionMs: posMs, playing: playingNow }); } catch (_) {}
      } else {
        for (const target of stageWindowsForUpdate()) {
          try { target.lxmineStage.clock({ positionMs: posMs, playing: playingNow }); } catch (_) {}
        }
      }
    }
    if (S.wallpaperMode && (force || Date.now() - (S.wallpaperClockAt || 0) > 1000)) {
      S.wallpaperClockAt = Date.now();
      window.desktopWindow?.updateWallpaperMode?.({ clock: { positionMs: posMs, playing: playingNow } }).catch(() => {});
    }
  }
  function pushStagePresentation() {
    applyAppearance();
    const active = window.desktopWindow ? stageWindowVisible : !document.hidden;
    const effStyle = effectiveStyleName();
    const isFolia = String(effStyle || '').startsWith('folia-');
    if (previousStageStyle !== effStyle) {
      S.stageGraphicsFailed = false;
      previousStageStyle = effStyle;
    }
    if (effStyle !== 'off') {
      if (isFolia) lastFoliaStyle = effStyle;
      else lastMineStyle = effStyle;
    }
    if (active && S.detailOpen) {
      if (effStyle === 'off') S.plainStageMounted = true;
      else if (!S.stageGraphicsFailed) {
        if (isFolia) S.foliaStageMounted = true;
        else S.mineStageMounted = true;
        S.dynamicStageMounted = !!(S.mineStageMounted || S.foliaStageMounted);
      }
    }
    syncDynamicStageReadyFlag();
    const plainVisible = effStyle === 'off' || S.stageGraphicsFailed || (S.plainStageMounted && !S.dynamicStageReady);
    document.body.classList.toggle('plain-stage', !!plainVisible);
    document.getElementById('stage')?.setAttribute('aria-hidden', String(!(S.detailOpen && !S.commentsOpen)));
    const opaqueStageCoversFallback = active && S.detailOpen && !S.commentsOpen && !plainVisible && ((isFolia && !!S.foliaStageReady) || (effStyle === 'mine-8' && !!S.mineStageReady));
    const stageFallbackEl = document.getElementById('stage-fallback');
    if (stageFallbackEl) stageFallbackEl.style.visibility = opaqueStageCoversFallback ? 'hidden' : '';
    const slots = [
      { id: 'stage-frame', mounted: !!S.mineStageMounted && !S.stageGraphicsFailed, url: '/mine-stage/harmony-stage.html', active: effStyle !== 'off' && !isFolia && !S.stageGraphicsFailed, ready: !!S.mineStageReady },
      { id: 'folia-stage-frame', mounted: !!S.foliaStageMounted && !S.stageGraphicsFailed, url: '/mine-stage/folia-stage/index.html', active: effStyle !== 'off' && isFolia && !S.stageGraphicsFailed, ready: !!S.foliaStageReady },
      { id: 'plain-stage-frame', mounted: !!S.plainStageMounted, url: '/mine-stage/plain-stage.html', active: plainVisible, ready: true },
    ];
    for (const slot of slots) {
      const frame = document.getElementById(slot.id);
      if (!frame) continue;
      const path = slot.mounted ? slot.url : 'about:blank';
      if (frame.getAttribute('src') !== path) {
        frame.dataset.ready = '';
        if (slot.id === 'stage-frame') S.mineStageReady = false;
        if (slot.id === 'folia-stage-frame') S.foliaStageReady = false;
        frame.src = path;
      }
      const visible = active && S.detailOpen && !S.commentsOpen && slot.active;
      frame.contentWindow?.lxmineStage?.presentation?.({ visible: !!visible, detail: !!visible });
      frame.style.visibility = visible ? 'visible' : 'hidden';
      frame.style.opacity = visible && slot.ready ? '1' : '0';
      frame.style.pointerEvents = visible && (slot.id === 'plain-stage-frame' ? plainVisible : !plainVisible) ? 'auto' : 'none';
    }
    S.stageReady = document.getElementById(activeStageFrameId())?.dataset.ready === '1';
    syncTimelineAdaptiveTheme();
  }
  const systemAppearance = matchMedia('(prefers-color-scheme: dark)');
  function adaptColorForBackdrop(hex, onDark) {
    const clean = normalizeHexColor(hex, onDark ? '#7dd3fc' : '#2563eb');
    const rgb = [1, 3, 5].map(i => parseInt(clean.slice(i, i + 2), 16));
    const hsl = rgbToHsl(rgb[0], rgb[1], rgb[2]);
    // Strictly preserve the song's cover hue (hsl.h) and saturation; adapt ONLY luminance for readability.
    if (onDark) {
      if (hsl.l < 0.58) hsl.l = 0.58 + (hsl.l / 0.58) * 0.12;
      else if (hsl.l > 0.88) hsl.l = 0.88;
    } else {
      if (hsl.l > 0.46) hsl.l = 0.30 + ((1 - hsl.l) / 0.54) * 0.16;
      else if (hsl.l < 0.22) hsl.l = 0.22;
    }
    return hslToHex(hsl.h, hsl.s, hsl.l);
  }
  function syncTimelineAdaptiveTheme() {
    const timeline = typeof $ === 'function' ? $('#timeline') : null;
    if (!timeline) return;
    const lightTheme = document.body.classList.contains('light-theme');
    const effStyle = typeof effectiveStyleName === 'function' ? effectiveStyleName() : 'mine-0';
    const dynamicActive = effStyle !== 'off' && !S.stageGraphicsFailed;
    const isFolia = String(effStyle || '').startsWith('folia-');
    // Dynamic 3D MineRadio scenes render over a dark stage even when app appearance is Light;
    // Plain stage ('off') and Folia visualizers natively follow light/dark app appearance.
    const onDark = !lightTheme || (dynamicActive && !isFolia);
    const cover = S.coverPalette || lyricFallbackPalette();
    const rawC1 = cover.primary || '#7dd3fc';
    const rawC2 = cover.secondary || rawC1;
    const c1 = adaptColorForBackdrop(rawC1, onDark);
    const c2 = adaptColorForBackdrop(rawC2, onDark);
    const thumb = adaptColorForBackdrop(rawC2, onDark);
    timeline.style.setProperty('--seek-c1', c1);
    timeline.style.setProperty('--seek-c2', c2);
    timeline.style.setProperty('--seek-thumb', thumb);
    const ringEl = typeof $ === 'function' ? $('#cover-ring') : null;
    if (ringEl) {
      ringEl.style.setProperty('--ring-c1', adaptColorForBackdrop(rawC1, !lightTheme));
      ringEl.style.setProperty('--ring-c2', adaptColorForBackdrop(rawC2, !lightTheme));
      ringEl.style.setProperty('--ring-track', lightTheme ? 'rgba(15,23,42,.20)' : 'rgba(255,255,255,.24)');
    }
    if (onDark) {
      timeline.style.setProperty('--seek-track', 'rgba(255,255,255,.34)');
      timeline.style.setProperty('--seek-track-shadow', '0 0 0 0.75px rgba(0,0,0,.46), 0 1px 4px rgba(0,0,0,.58)');
      timeline.style.setProperty('--seek-thumb-shadow', '0 0 0 1.5px rgba(0,0,0,.48), 0 1px 6px rgba(0,0,0,.6)');
      timeline.style.setProperty('--seek-time-color', '#f4f6fa');
      timeline.style.setProperty('--seek-time-shadow', '0 1px 4px rgba(0,0,0,.85)');
    } else {
      timeline.style.setProperty('--seek-track', 'rgba(15,23,42,.26)');
      timeline.style.setProperty('--seek-track-shadow', '0 0 0 0.75px rgba(255,255,255,.65), 0 1px 3px rgba(0,0,0,.16)');
      timeline.style.setProperty('--seek-thumb-shadow', '0 0 0 1.5px rgba(255,255,255,.85), 0 1px 5px rgba(15,23,42,.35)');
      timeline.style.setProperty('--seek-time-color', '#141923');
      timeline.style.setProperty('--seek-time-shadow', '0 1px 3px rgba(255,255,255,.88)');
    }
  }
  function applyAppearance() {
    const light = S.appearance === 'light' || (S.appearance !== 'dark' && !systemAppearance.matches);
    const changed = document.body.classList.contains('light-theme') !== light;
    document.body.classList.toggle('light-theme', light);
    document.documentElement.style.colorScheme = light ? 'light' : 'dark';
    const bgHex = light ? '#d0d4db' : '#151619';
    if (applyAppearance.lastBg !== bgHex) {
      applyAppearance.lastBg = bgHex;
      window.desktopWindow?.setBackgroundColor?.(bgHex)?.catch?.(() => {});
    }
    syncTimelineAdaptiveTheme();
    if (changed) { window.LxGlass?.refresh?.(); queueMicrotask(pushStageMetadata); }
  }
  systemAppearance.addEventListener('change', applyAppearance);
  document.addEventListener('visibilitychange', () => {
    pushStagePresentation();
    if (!document.hidden && typeof maybeRefreshHomeLive === 'function') maybeRefreshHomeLive('visibility');
  });

  /* ---------------- header / navigation ---------------- */
  async function refreshHomeByDoubleTap() {
    const syncAlgo = S.refreshAlgoOnDoubleTap !== false;
    const prevSnapshot = (!syncAlgo && S.feed && S.feed.personalized) ? {
      forYou: (S.feed.forYou || []).slice(),
      dailySongs: (S.feed.dailySongs || []).slice(),
      personalized: true,
      topArtists: (S.feed.topArtists || []).slice(),
      dailyCover: S.feed.daily ? S.feed.daily.cover : ''
    } : null;
    if (syncAlgo) {
      S.algoRefreshSeed = (Math.max(0, Math.floor(Number(S.algoRefreshSeed) || 0)) + 1) % 100000;
      saveStore();
    }
    S.feedLoading = false;
    await loadHome(true, { preservedAlgo: prevSnapshot });
    notify(syncAlgo ? '首页与算法推荐已刷新' : '首页信息已刷新');
  }
  function setHeader(title, subtitle, options) {
    const opts = options || {};
    $('#page-title').textContent = title;
    // 双击左上角标题 = 刷新首页内容；依据设置开关决定是否同步重算算法推荐。
    $('#page-title').ondblclick = () => {
      if (S.tab === 'home' && (!S.currentView || S.currentView.name === 'home') && !S.searchOpen && !S.detailOpen && !S.commentsOpen) {
        void refreshHomeByDoubleTap();
      }
    };
    $('#page-subtitle').textContent = subtitle || '';
    const backBtn = $('#back-btn');
    if (backBtn) {
      backBtn.classList.remove('hidden');
      backBtn.classList.toggle('back-off', !opts.back);
      backBtn.setAttribute('aria-hidden', opts.back ? 'false' : 'true');
      backBtn.tabIndex = opts.back ? 0 : -1;
      backBtn.onclick = opts.back || null;
    }
    const actions = $('#header-actions');
    actions.replaceChildren();
    (opts.actions || []).forEach(action => {
      if (action.node) actions.appendChild(action.node);
      else actions.appendChild(iconButton(action.icon, action.label, action.onClick));
    });
  }
  function setBodyMode(mode) {
    document.body.classList.toggle('secondary', mode === 'secondary');
    document.body.classList.toggle('search-open', mode === 'search');
    document.body.classList.toggle('detail-open', mode === 'detail' || (mode === 'comments' && S.detailOpen));
    document.body.classList.toggle('comments-open', mode === 'comments');
  }
  function hideSplash() {
    const splash = $('#splash');
    if (!splash || splash.classList.contains('hide')) return;
    requestAnimationFrame(() => {
      splash.classList.add('hide');
      setTimeout(() => {
        splash.style.display = 'none';
        try { const frame = $('#splash-frame'); if (frame) frame.src = 'about:blank'; } catch (_) {}
      }, 560);
    });
  }
  function showSplash() {
    const splash = $('#splash');
    if (true) {
      splash.classList.add('hide'); splash.style.display = 'none';
      try { const frame = $('#splash-frame'); if (frame) frame.src = 'about:blank'; } catch (_) {}
      return;
    }
    const frame = $('#splash-frame');
    if (!frame) return;
    const arm = () => {
      try { frame.contentWindow.__lxStartup = { done: hideSplash }; } catch (_) {}
    };
    frame.addEventListener('load', arm);
    try { if (frame.contentDocument && frame.contentDocument.readyState === 'complete') arm(); } catch (_) {}
    setTimeout(hideSplash, 6200);
    setTimeout(() => { try { if (frame.contentWindow && typeof frame.contentWindow.dismissSplash === 'function') frame.contentWindow.dismissSplash(); } catch (_) {} }, 4600);
  }
  function bindWindowChrome() {
    const controls = $('#window-controls');
    if (!window.desktopWindow || !controls) {
      if (controls) controls.classList.add('hidden');
      const drag = $('#window-drag'); if (drag) drag.classList.add('hidden');
      return;
    }
    $('#win-fullscreen').onclick = () => (window.desktopWindow.toggleFullscreen || window.desktopWindow.toggleMaximize).call(window.desktopWindow).catch(() => {});
    $('#win-minimize').onclick = () => window.desktopWindow.minimize().catch(() => {});
    $('#win-maximize').onclick = () => window.desktopWindow.toggleMaximize().catch(() => {});
    $('#win-close').onclick = () => window.desktopWindow.close().catch(() => {});
    let lastOverlayRight = '';
    let lastOverlayHeight = '';
    const syncTitleBarOverlayMetrics = () => {
      let nextRight = '138px';
      let nextHeight = '34px';
      try {
        const wco = navigator && navigator.windowControlsOverlay;
        if (wco && typeof wco.getTitlebarAreaRect === 'function') {
          const rect = wco.getTitlebarAreaRect();
          if (rect && rect.width > 0 && rect.height > 0 && window.innerWidth > rect.width) {
            nextRight = Math.max(96, Math.round(window.innerWidth - (rect.x + rect.width))) + 'px';
            nextHeight = Math.max(28, Math.round(rect.height)) + 'px';
          }
        }
      } catch (_) {}
      if (nextRight === lastOverlayRight && nextHeight === lastOverlayHeight) return;
      lastOverlayRight = nextRight;
      lastOverlayHeight = nextHeight;
      document.documentElement.style.setProperty('--win-overlay-height', nextHeight);
      const drag = $('#window-drag');
      if (controls) {
        controls.style.setProperty('--win-overlay-right', nextRight);
      }
      if (drag) {
        drag.style.setProperty('--win-overlay-right', nextRight);
      }
    };
    if (navigator && navigator.windowControlsOverlay && typeof navigator.windowControlsOverlay.addEventListener === 'function') {
      navigator.windowControlsOverlay.addEventListener('geometrychange', syncTitleBarOverlayMetrics);
    }
    const applyChromeState = state => {
      state = state || {};
      stageWindowVisible = !state.isMinimized && state.isVisible !== false;
      pushStagePresentation();
      document.body.classList.toggle('native-titlebar-overlay', !!state.nativeTitleBarOverlay);
      document.body.classList.toggle('window-maximized', !!state.isMaximized);
      document.body.classList.toggle('window-fullscreen', !!(state.isFullScreen || state.isNativeFullScreen));
      syncTitleBarOverlayMetrics();
      const fsBtn = $('#win-fullscreen');
      if (fsBtn) {
        const isFs = !!(state.isFullScreen || state.isNativeFullScreen);
        fsBtn.setAttribute('aria-label', isFs ? '退出全屏' : '全屏');
        fsBtn.title = isFs ? '退出全屏' : '全屏';
      }
      const maxBtn = $('#win-maximize');
      if (maxBtn) {
        maxBtn.setAttribute('aria-label', state.isMaximized ? '还原' : '最大化');
        maxBtn.classList.toggle('is-restored', !!state.isMaximized);
        const icon = state.isMaximized
          ? '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><path fill="currentColor" fill-rule="evenodd" clip-rule="evenodd" d="M8.8 4h9.4A1.8 1.8 0 0 1 20 5.8v9.4a1.8 1.8 0 0 1-1.8 1.8h-.7v-1.6h.6a.3.3 0 0 0 .3-.3V5.9a.3.3 0 0 0-.3-.3H8.9a.3.3 0 0 0-.3.3v.6H7v-.7A1.8 1.8 0 0 1 8.8 4ZM5.8 7.6h9.4A1.8 1.8 0 0 1 17 9.4v8.8a1.8 1.8 0 0 1-1.8 1.8H5.8A1.8 1.8 0 0 1 4 18.2V9.4a1.8 1.8 0 0 1 1.8-1.8Zm0 1.6a.2.2 0 0 0-.2.2v8.8c0 .11.09.2.2.2h9.4a.2.2 0 0 0 .2-.2V9.4a.2.2 0 0 0-.2-.2H5.8Z"/></svg>'
          : '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"><path fill="currentColor" fill-rule="evenodd" clip-rule="evenodd" d="M6.8 5h10.4A1.8 1.8 0 0 1 19 6.8v10.4a1.8 1.8 0 0 1-1.8 1.8H6.8A1.8 1.8 0 0 1 5 17.2V6.8A1.8 1.8 0 0 1 6.8 5Zm.1 1.75a.15.15 0 0 0-.15.15v10.2c0 .08.07.15.15.15h10.2a.15.15 0 0 0 .15-.15V6.9a.15.15 0 0 0-.15-.15H6.9Z"/></svg>';
        if (maxBtn.dataset.icon !== icon) {
          maxBtn.dataset.icon = icon;
          maxBtn.innerHTML = icon;
        }
      }
    };
    if (window.desktopWindow.getState) window.desktopWindow.getState().then(applyChromeState).catch(() => {});
    if (window.desktopWindow.onStateChange) window.desktopWindow.onStateChange(applyChromeState);
    if (window.desktopWindow.onSurfaceRefresh) {
      window.desktopWindow.onSurfaceRefresh(() => {
        try {
          // 强制触发一次根层合成器重绘，确保 DWM/DirectComposition 立即提交新帧。
          const rootEl = document.documentElement;
          if (rootEl) {
            rootEl.style.transform = 'translateZ(0)';
            requestAnimationFrame(() => { rootEl.style.transform = ''; });
          }
          if (window.LxGlass && typeof window.LxGlass.refresh === 'function') window.LxGlass.refresh();
          window.dispatchEvent(new Event('resize'));
          pushStagePresentation();
          const frames = [$('#stage-frame'), $('#folia-stage-frame'), $('#plain-stage-frame')];
          frames.forEach(frame => {
            try { frame && frame.contentWindow && frame.contentWindow.postMessage({ type: 'lxmine-surface-refresh' }, '*'); } catch (_) {}
          });
        } catch (_) {}
      });
    }
    document.addEventListener('visibilitychange', () => {
      if (!document.hidden && S.playing) {
        if (typeof audioFxGraph !== 'undefined' && audioFxGraph && audioFxGraph.ctx && audioFxGraph.ctx.state === 'suspended') {
          try { audioFxGraph.ctx.resume().catch(() => {}); } catch (_) {}
        }
        if (audio && !S.autoMixActive && !autoMixHandoffActive && playPauseFadeMode === '' && S.volume > 0.02 && audio.volume < 0.01) {
          try { audio.volume = Math.max(0, Math.min(1, Number(S.volume) || 0)); } catch (_) {}
        }
      }
    });
  }

  /* ---------------- playback ---------------- */
  function persistFavoritesToLibrary(touch = false) {
    if (!window.desktopWindow || !window.desktopWindow.syncFavoriteTracks) return Promise.resolve();
    return window.desktopWindow.syncFavoriteTracks(S.favorites, { touch: !!touch }).then(() => {
      if (touch) window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
    }).catch(() => {});
  }
  async function hydrateFavoritesFromLibrary(playlists, forceOverwrite) {
    if (!window.desktopWindow || !window.desktopWindow.readBuiltInPlaylist) return;
    const list = Array.isArray(playlists) ? playlists : [];
    const fav = list.find(item => item && item.isFavorite === true);
    if (!fav) {
      if (forceOverwrite) {
        S.favorites = [];
        saveStore();
        syncAllLikeStates();
        updateDock();
      } else if (S.favorites.length > 0) {
        await persistFavoritesToLibrary(false);
      }
      return;
    }
    if (!forceOverwrite && fav.trackCount === 0 && S.favorites.length > 0) {
      await persistFavoritesToLibrary(false);
      return;
    }
    try {
      const collected = await window.LxPagination.collectAll(async (page, limit) => {
        const data = await window.desktopWindow.readBuiltInPlaylist(fav.id, { offset: (page - 1) * limit, limit });
        if (!data || data.ok === false) throw new Error(data?.error || '歌单不可用');
        return { ...data, items: data.tracks || [] };
      }, { limit: 500 });
      if (forceOverwrite) {
        S.favorites = collected.items;
        saveStore();
        syncAllLikeStates();
        updateDock();
        if (S.currentView?.name === 'playlist' && S.currentView.kind === 'favorites') {
          S.currentView.tracks = S.favorites.slice();
          S.currentView.count = S.favorites.length;
        }
        return;
      }
      if (!S.favorites.length && collected.items.length > 0) {
        S.favorites = collected.items;
        saveStore();
        syncAllLikeStates();
        updateDock();
      } else if (S.favorites.length > 0 && collected.items.length > 0) {
        const prevSig = S.favorites.map(identity).join('|');
        const libSig = collected.items.map(identity).join('|');
        if (prevSig !== libSig) {
          const merged = [];
          const seen = new Set();
          for (const item of [...S.favorites, ...collected.items]) {
            const k = identity(item);
            if (!k || seen.has(k)) continue;
            seen.add(k);
            merged.push(item);
          }
          S.favorites = merged;
          saveStore();
          syncAllLikeStates();
          updateDock();
          await persistFavoritesToLibrary(false);
        }
      }
    } catch (_) {}
  }
  function modeSvg(mode) {
    if (mode === '随机播放') return svgMarkup('shuffle', 'mode-icon');
    if (mode === '单曲循环') return svgMarkup('repeatOne', 'mode-icon');
    if (mode === '顺序播放') return svgMarkup('orderSeq', 'mode-icon');
    return svgMarkup('repeat', 'mode-icon');
  }
  const ACCOUNT_PLATFORM_ORDER = ['hw', 'tx', 'wy', 'kg', 'kw'];
  const ACCOUNT_PLATFORM_INFO = {
    hw: { id: 'hw', name: '华为音乐', shortName: '华为音乐', favName: '华为音乐 · 收藏', recentName: '华为音乐 · 最近播放', icon: 'lxmine/logo-hw.png' },
    tx: { id: 'tx', name: 'QQ 音乐', shortName: 'QQ 音乐', favName: 'QQ 音乐 · 我喜欢', recentName: 'QQ 音乐 · 最近播放', icon: 'lxmine/logo-tx.png' },
    wy: { id: 'wy', name: '网易云音乐', shortName: '网易云音乐', favName: '网易云音乐 · 我喜欢的音乐', recentName: '网易云音乐 · 最近播放', icon: 'lxmine/logo-wy.png' },
    kg: { id: 'kg', name: '酷狗音乐', shortName: '酷狗音乐', favName: '酷狗音乐 · 我喜欢', recentName: '酷狗音乐 · 最近播放', icon: 'lxmine/logo-kg.png' },
    kw: { id: 'kw', name: '酷我音乐', shortName: '酷我音乐', favName: '酷我音乐 · 我喜欢', recentName: '酷我音乐 · 最近播放', icon: 'lxmine/logo-kw.png' },
  };
  function trackMetaSignature(song) {
    if (!song) return '';
    const name = String(song.name || '').trim().toLowerCase().replace(/[\s\-_()（）【】[\]]+/g, '');
    const artist = String(song.artist || song.singer || '').trim().toLowerCase().replace(/[\s/、,&，]+/g, '');
    return name ? `${name}::${artist}` : '';
  }
  function isPlatformLoggedIn(platform) {
    if (platform === 'hw') return Boolean(S.huaweiStatus && S.huaweiStatus.loggedIn);
    return Boolean(S.accountsStatus && S.accountsStatus.accounts && S.accountsStatus.accounts[platform] && S.accountsStatus.accounts[platform].loggedIn);
  }
  function loggedInAccountPlatforms() {
    return ACCOUNT_PLATFORM_ORDER.filter(isPlatformLoggedIn);
  }
  function platformFavoritesOf(platform) {
    if (platform === 'hw') return Array.isArray(S.huaweiFavoriteTracks) ? S.huaweiFavoriteTracks : [];
    const list = S.accountFavorites && S.accountFavorites[platform];
    return Array.isArray(list) ? list : [];
  }
  function songBelongsToPlatform(song, platform) {
    if (!song || !platform) return false;
    const raw = String(song.lxSource || song.source || song.provider || '').toLowerCase();
    if (platform === 'hw') return raw === 'hw' || raw === 'huawei';
    if (platform === 'tx') return raw === 'tx' || raw === 'qq';
    if (platform === 'wy') return raw === 'wy' || raw === 'netease';
    if (platform === 'kg') return raw === 'kg' || raw === 'kugou';
    if (platform === 'kw') return raw === 'kw' || raw === 'kuwo';
    return false;
  }
  function platformRecentOf(platform) {
    const cloud = platform === 'hw'
      ? (Array.isArray(S.huaweiRecentTracks) ? S.huaweiRecentTracks : [])
      : (Array.isArray(S.accountRecent && S.accountRecent[platform]) ? S.accountRecent[platform] : []);
    const localForPlatform = (Array.isArray(S.recentlyPlayed) ? S.recentlyPlayed : []).filter(s => songBelongsToPlatform(s, platform));
    return mergeTrackArrays(localForPlatform, cloud);
  }
  function songMatchesInList(song, list) {
    if (!song || !Array.isArray(list) || !list.length) return false;
    const key = identity(song);
    const sig = trackMetaSignature(song);
    return list.some(item => {
      if (!item) return false;
      if (key && identity(item) === key) return true;
      return Boolean(sig && trackMetaSignature(item) === sig);
    });
  }
  function isLocalFavorite(song) {
    const key = identity(song);
    return !!key && S.favorites.some(item => identity(item) === key);
  }
  function isSongLikedOnPlatform(song, platform) {
    if (!isPlatformLoggedIn(platform)) return false;
    return songMatchesInList(song, platformFavoritesOf(platform));
  }
  function isHuaweiFavorite(song) {
    return isSongLikedOnPlatform(song, 'hw');
  }
  function isHuaweiMergeFavorites() {
    const hwMerged = Boolean(S.huaweiStatus && S.huaweiStatus.config && S.huaweiStatus.config.mergeFavorites === true);
    const accMerged = Boolean(S.accountsStatus && S.accountsStatus.settings && S.accountsStatus.settings.mergeFavorites === true);
    return hwMerged || accMerged;
  }
  function isHuaweiMergeRecent() {
    const hwMerged = Boolean(S.huaweiStatus && S.huaweiStatus.config && S.huaweiStatus.config.mergeRecent === true);
    const accMerged = Boolean(S.accountsStatus && S.accountsStatus.settings && S.accountsStatus.settings.mergeRecent === true);
    return hwMerged || accMerged;
  }
  function mergeTrackArrays(primary, secondary) {
    const out = [];
    const seen = new Set();
    for (const item of [...(Array.isArray(primary) ? primary : []), ...(Array.isArray(secondary) ? secondary : [])]) {
      const key = identity(item);
      if (!key || seen.has(key)) continue;
      seen.add(key);
      out.push(item);
    }
    return out;
  }
  function allSyncedPlatformFavorites() {
    const extra = [];
    for (const p of ACCOUNT_PLATFORM_ORDER) {
      if (isPlatformLoggedIn(p)) {
        const list = platformFavoritesOf(p);
        if (list.length) extra.push(...list);
      }
    }
    return extra;
  }
  function allSyncedPlatformRecent() {
    const extra = [];
    for (const p of ACCOUNT_PLATFORM_ORDER) {
      if (isPlatformLoggedIn(p)) {
        const list = platformRecentOf(p);
        if (list.length) extra.push(...list);
      }
    }
    return extra;
  }
  function isMergeDuplicateSongsEnabled() {
    return !(S.accountsStatus && S.accountsStatus.settings && S.accountsStatus.settings.mergeDuplicateSongs === false);
  }
  function preferredPlayPlatformOf() {
    const raw = String(S.accountsStatus?.settings?.preferredPlayPlatform || '').trim().toLowerCase();
    return ['hw', 'tx', 'wy', 'kg', 'kw'].includes(raw) ? raw : '';
  }
  const DEDUPE_VERSION_RULES = [
    ['live', /\b(?:live|unplugged)\b|现场|演唱会|音乐节|巡演/i],
    ['inst', /\b(?:inst|instrumental|karaoke|off\s*vocal)\b|伴奏|纯音乐|消音|演奏版/i],
    ['remix', /\b(?:dj|remix|mashup|mix)\b|电音|串烧|混音/i],
    ['cover', /\bcover\b|翻唱/i],
    ['acoustic', /\bacoustic\b|吉他版|钢琴版|木吉他/i],
    ['speed', /\b(?:slowed|sped\s*up|nightcore)\b|变速|加速版|降调/i],
    ['demo', /\bdemo\b|小样/i],
  ];
  function dedupeStripPunct(str) {
    return String(str || '').toLowerCase()
      .replace(/[\s\u3000·•.,!?'"`~@#$%^&*()_+\-=\[\]{}|\\:;<>/?，。！？、；：“”‘’（）【】《》「」『』—…～]+/g, '');
  }
  function dedupeVersionBucket(rawName) {
    const text = String(rawName || '');
    if (!text) return '';
    const tags = [];
    for (const [tag, re] of DEDUPE_VERSION_RULES) {
      if (re.test(text)) tags.push(tag);
    }
    return tags.join('+');
  }
  function dedupeNormTitle(rawName) {
    let s = String(rawName || '').trim();
    if (!s) return '';
    try { s = s.normalize('NFKC'); } catch (_) {}
    const stripped = s
      .replace(/[\(（\[【《「][^\)）\]】》」]*[\)）\]】》」]/g, ' ')
      .replace(/\s*[-–—]\s*(?:feat\.?|ft\.?|live|remix|dj|伴奏|纯音乐).*$/i, '')
      .trim();
    return dedupeStripPunct(stripped) || dedupeStripPunct(s);
  }
  function dedupeArtistTokens(rawSinger) {
    let s = String(rawSinger || '').trim();
    if (!s || s === '未知歌手' || /^unknown$/i.test(s)) return [];
    try { s = s.normalize('NFKC'); } catch (_) {}
    return Array.from(new Set(
      s.split(/[\/、,&;，；]|(?:\bfeat\.?\b|\bft\.?\b|\s+x\s+|\s*×\s*)/i)
        .map(dedupeStripPunct)
        .filter(t => t.length > 0 && t !== '未知歌手' && t !== 'unknown')
    )).sort();
  }
  function dedupeArtistsMatch(a, b) {
    if (!a.length || !b.length) return true;
    if (a[0] === b[0]) return true;
    const setB = new Set(b);
    return a.some(t => setB.has(t));
  }
  function dedupePlatformCode(song) {
    const raw = String(song?.lxSource || song?.source || song?.provider || '').trim().toLowerCase();
    if (raw === 'hw' || raw === 'huawei') return 'hw';
    if (raw === 'tx' || raw === 'qq' || raw === 'qqmusic' || raw === 'tencent') return 'tx';
    if (raw === 'wy' || raw === 'netease' || raw === 'cloud') return 'wy';
    if (raw === 'kg' || raw === 'kugou') return 'kg';
    if (raw === 'kw' || raw === 'kuwo') return 'kw';
    return '';
  }
  function dedupeStripAlts(song) {
    if (!song || typeof song !== 'object' || !Array.isArray(song.altSongs)) return song;
    const copy = Object.assign({}, song);
    delete copy.altSongs;
    return copy;
  }
  function dedupeMergedSongs(list) {
    if (!Array.isArray(list) || list.length <= 1 || !isMergeDuplicateSongsEnabled()) return Array.isArray(list) ? list : [];
    const pref = preferredPlayPlatformOf();
    const order = pref ? [pref, ...ACCOUNT_PLATFORM_ORDER.filter(p => p !== pref)] : ACCOUNT_PLATFORM_ORDER.slice();
    const loggedSet = new Set(loggedInAccountPlatforms());
    const vipSet = new Set();
    if (S.huaweiStatus?.loggedIn && S.huaweiStatus?.membership?.isVip) vipSet.add('hw');
    for (const p of ['tx', 'wy', 'kg', 'kw']) {
      if (S.accountsStatus?.accounts?.[p]?.loggedIn && S.accountsStatus?.accounts?.[p]?.isVip) vipSet.add(p);
    }
    const scoreOf = (song) => {
      const p = dedupePlatformCode(song);
      let sc = 0;
      if (pref && p === pref) sc += 10000;
      if (p && vipSet.has(p)) sc += 3000;
      else if (p && loggedSet.has(p)) sc += 1500;
      const idx = p ? order.indexOf(p) : -1;
      if (idx >= 0) sc += (order.length - idx) * 100;
      if (rawCoverOf(song)) sc += 20;
      if (durationOf(song) > 0) sc += 10;
      return sc;
    };
    const buckets = new Map();
    const groups = [];
    for (const raw of list) {
      if (!raw || typeof raw !== 'object') continue;
      const item = dedupeStripAlts(raw);
      const titleKey = dedupeNormTitle(item.name);
      const verTag = dedupeVersionBucket(item.name);
      const aTokens = dedupeArtistTokens(item.artist || item.singer);
      const durMs = durationOf(item) || 0;
      const k = identity(item);
      if (!titleKey) {
        groups.push({ items: [item], aTokens, durMs, seen: new Set(k ? [k] : []) });
        continue;
      }
      const bKey = titleKey + '|' + verTag;
      let cands = buckets.get(bKey);
      if (!cands) { cands = []; buckets.set(bKey, cands); }
      let matched = null;
      for (const grp of cands) {
        const durOk = grp.durMs <= 0 || durMs <= 0 || Math.abs(grp.durMs - durMs) <= 12000;
        if (durOk && dedupeArtistsMatch(grp.aTokens, aTokens)) { matched = grp; break; }
      }
      if (matched) {
        if (!k || !matched.seen.has(k)) {
          if (k) matched.seen.add(k);
          matched.items.push(item);
          if (!matched.aTokens.length && aTokens.length) matched.aTokens = aTokens;
          if (matched.durMs <= 0 && durMs > 0) matched.durMs = durMs;
        }
      } else {
        const grp = { items: [item], aTokens, durMs, seen: new Set(k ? [k] : []) };
        cands.push(grp);
        groups.push(grp);
      }
    }
    return groups.map(grp => {
      if (grp.items.length === 1) return grp.items[0];
      let bestIdx = 0;
      let bestScore = scoreOf(grp.items[0]);
      for (let i = 1; i < grp.items.length; i += 1) {
        const sc = scoreOf(grp.items[i]);
        if (sc > bestScore) { bestScore = sc; bestIdx = i; }
      }
      const winner = Object.assign({}, grp.items[bestIdx]);
      const winKey = identity(winner);
      const alts = [];
      for (let i = 0; i < grp.items.length; i += 1) {
        if (i === bestIdx) continue;
        const alt = grp.items[i];
        if (!winner.coverUrl && alt.coverUrl) winner.coverUrl = alt.coverUrl;
        if (!winner.cover && alt.cover) winner.cover = alt.cover;
        if ((!winner.durationMs || winner.durationMs <= 0) && alt.durationMs > 0) winner.durationMs = alt.durationMs;
        if (!winner.albumName && alt.albumName) winner.albumName = alt.albumName;
        if (!winner.album && alt.album) winner.album = alt.album;
        if (identity(alt) !== winKey) alts.push(dedupeStripAlts(alt));
      }
      if (alts.length) winner.altSongs = alts;
      return winner;
    });
  }
  function displayFavorites() {
    if (isHuaweiMergeFavorites()) return dedupeMergedSongs(mergeTrackArrays(S.favorites, allSyncedPlatformFavorites()));
    return Array.isArray(S.favorites) ? S.favorites.slice() : [];
  }
  function displayRecent() {
    if (isHuaweiMergeRecent()) return dedupeMergedSongs(mergeTrackArrays(S.recentlyPlayed, allSyncedPlatformRecent()));
    return Array.isArray(S.recentlyPlayed) ? S.recentlyPlayed.slice() : [];
  }
  let favLookupCache = { token: '', keys: new Set(), sigs: new Set() };
  function getFavoriteLookupSets() {
    const logged = loggedInAccountPlatforms();
    const parts = [
      String(S.favorites.length),
      S.favorites.length ? identity(S.favorites[0]) : '',
      S.favorites.length > 1 ? identity(S.favorites[S.favorites.length - 1]) : '',
    ];
    for (const p of logged) {
      const list = platformFavoritesOf(p);
      parts.push(p + ':' + list.length + ':' + (list.length ? identity(list[0]) : ''));
    }
    const token = parts.join('|');
    if (favLookupCache.token === token) return favLookupCache;
    const keys = new Set();
    const sigs = new Set();
    for (const item of S.favorites) {
      if (!item) continue;
      const k = identity(item);
      if (k) keys.add(k);
    }
    for (const p of logged) {
      for (const item of platformFavoritesOf(p)) {
        if (!item) continue;
        const k = identity(item);
        if (k) keys.add(k);
        const s = trackMetaSignature(item);
        if (s) sigs.add(s);
      }
    }
    favLookupCache = { token, keys, sigs };
    return favLookupCache;
  }
  function isFavorite(song) {
    const key = identity(song);
    if (!key) return false;
    const sets = getFavoriteLookupSets();
    if (sets.keys.has(key)) return true;
    if (sets.sigs.size) {
      const sig = trackMetaSignature(song);
      if (sig && sets.sigs.has(sig)) return true;
    }
    return false;
  }
  function renderLikeButton(btn, liked, pop) {
    if (!btn) return;
    const on = !!liked;
    btn.classList.toggle('active', on);
    btn.setAttribute('aria-label', on ? '取消收藏' : '我喜欢');
    btn.title = on ? '取消收藏' : '我喜欢';
    const iconState = on ? 'fill' : 'line';
    if (btn.dataset.iconState !== iconState) {
      btn.dataset.iconState = iconState;
      const surface = btn.querySelector(':scope > .glass-surface');
      const prevSvg = btn.querySelector(':scope > svg');
      if (prevSvg || surface) {
        const nextIcon = svgIcon(on ? 'ic_heart_fill' : 'ic_heart');
        if (prevSvg) prevSvg.replaceWith(nextIcon);
        else btn.insertBefore(nextIcon, surface);
      } else {
        btn.innerHTML = on ? ICONS.ic_heart_fill : ICONS.ic_heart;
      }
    }
    if (pop) {
      btn.classList.remove('pop');
      void btn.offsetWidth;
      btn.classList.add('pop');
    }
  }
  function syncAllLikeStates(popKey) {
    const allFavs = mergeTrackArrays(S.favorites, allSyncedPlatformFavorites());
    const favKeySet = new Set(allFavs.map(identity).filter(Boolean));
    const currentKey = identity(S.current);
    const currentLiked = Boolean(S.current && isFavorite(S.current));
    $$('#dock-controls [data-action="like"]').forEach(btn => {
      renderLikeButton(btn, currentLiked, !!popKey && currentKey === popKey);
    });
    $$('[data-like-key]').forEach(btn => {
      const k = btn.dataset.likeKey || '';
      const liked = !!k && favKeySet.has(k);
      renderLikeButton(btn, liked, !!popKey && k === popKey);
    });
    const shownCount = displayFavorites().length;
    const favCountNode = $('.mosaic-tile[data-tile-kind="favorites"] .count');
    if (favCountNode) favCountNode.textContent = shownCount + ' 首歌曲';
    if (S.roamIpodMode) syncRoamIpodOverlay();
  }
  async function switchSearchQueueToTarget(songKey, target) {
    if (!songKey || !target) return;
    try {
      let tracks = [];
      if (target.type === 'favorites') {
        tracks = Array.isArray(S.favorites) ? S.favorites.slice() : [];
      } else if (target.type === 'builtin' && target.id) {
        tracks = await loadPlaylistTracks({ kind: 'builtin', id: target.id });
      }
      if (!Array.isArray(tracks) || !tracks.length) return;
      if (!S.current || identity(S.current) !== songKey) return;
      let idx = tracks.findIndex(item => identity(item) === songKey);
      if (idx < 0) {
        tracks.unshift(S.current);
        idx = 0;
      }
      S.queue = tracks;
      S.queueIndex = idx;
      S.playingFromSearch = false;
      if (typeof refreshAutoMixPlan === 'function') refreshAutoMixPlan();
      if (typeof preloadNextQueueTrack === 'function') preloadNextQueueTrack();
    } catch (_) {}
  }
  function toggleLocalFavoriteDirect(song, silent, forceWant) {
    if (!song) return false;
    const key = identity(song);
    if (!key) return false;
    const index = S.favorites.findIndex(item => identity(item) === key);
    const currentlyLiked = index >= 0;
    const want = typeof forceWant === 'boolean' ? forceWant : !currentlyLiked;
    if (want === currentlyLiked) return want;
    if (want) S.favorites.unshift(song); else S.favorites.splice(index, 1);
    saveStore();
    syncAllLikeStates(key);
    updateDock();
    void persistFavoritesToLibrary(true);
    if (want) {
      const fromSearch = !!S.searchOpen || (S.current && identity(S.current) === key && S.playingFromSearch);
      if (fromSearch) {
        S.searchAddedPlaylistMap[key] = { type: 'favorites' };
        if (S.current && identity(S.current) === key && S.playingFromSearch) {
          void switchSearchQueueToTarget(key, { type: 'favorites' });
        }
      }
    }
    if (!silent) notify(want ? '已添加到「LxMine · 我的收藏」' : '已从「LxMine · 我的收藏」移出');
    if (S.tab === 'library' && S.currentView?.name === 'library') renderLibrary();
    return want;
  }
  async function togglePlatformFavoriteDirect(platform, song, want, silent) {
    if (!song || !window.lxMusic?.accountsToggleFavorite) return { ok: false };
    const info = ACCOUNT_PLATFORM_INFO[platform] || { name: platform, favName: platform };
    const res = await window.lxMusic.accountsToggleFavorite({ platform, song, want });
    if (platform === 'hw') {
      if (res && res.status) S.huaweiStatus = res.status;
      await syncHuaweiCachedTracks(true);
    } else {
      await syncAccountCachedFavorites(true);
    }
    syncAllLikeStates(identity(song));
    updateDock();
    if (!silent) {
      const actionText = res && res.added ? `已添加到「${info.favName}」` : `已从「${info.favName}」移出`;
      const suffix = res && res.cloudSynced ? '（已双向同步至平台云端）' : (res && res.note ? `（${res.note}）` : '');
      notify(actionText + suffix);
    }
    return res || { ok: true };
  }
  function openFavoriteDestinationModal(song) {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '选择收藏位置'));
    box.appendChild(h('p', 'muted', `${song.name || '未知歌曲'} · ${song.artist || song.singer || ''}\n当前未开启「合并各平台收藏」，可自由选择添加或移出任意平台收藏（变更将双向同步至对应音乐平台）。`));
    const listWrap = h('div', 'settings-card');
    listWrap.style.margin = '12px 0';

    const loggedIn = loggedInAccountPlatforms();
    const refreshModalBody = () => {
      listWrap.replaceChildren();
      const localLiked = isLocalFavorite(song);
      const rowLocal = h('div', 'fav-dest-row');
      const icLocal = h('img', 'fav-dest-icon');
      icLocal.src = './lxmine/logo-lm.png';
      icLocal.alt = 'LxMine';
      const cLocal = h('div', 'fav-dest-copy');
      cLocal.append(h('strong', '', 'LxMine · 我的收藏'), h('small', '', localLiked ? '当前已收藏在本机' : '点击添加到 LxMine 本地收藏'));
      const btnLocal = h('button', 'pill-btn' + (localLiked ? '' : ' accent'), localLiked ? '移出' : '收藏');
      btnLocal.type = 'button';
      btnLocal.onclick = () => {
        toggleLocalFavoriteDirect(song, false);
        refreshModalBody();
      };
      rowLocal.append(icLocal, cLocal, btnLocal);
      listWrap.appendChild(rowLocal);

      for (const p of loggedIn) {
        const info = ACCOUNT_PLATFORM_INFO[p];
        const liked = isSongLikedOnPlatform(song, p);
        const row = h('div', 'fav-dest-row');
        const img = h('img', 'fav-dest-icon');
        img.src = info.icon;
        img.alt = info.name;
        const copy = h('div', 'fav-dest-copy');
        copy.append(
          h('strong', '', info.favName),
          h('small', '', liked ? `当前已在${info.name}收藏/喜欢中 · 变更将同步云端` : `添加到${info.name}并同步到平台云端`)
        );
        const btn = h('button', 'pill-btn' + (liked ? '' : ' accent'), liked ? '移出' : '收藏');
        btn.type = 'button';
        btn.onclick = async () => {
          btn.disabled = true;
          btn.textContent = liked ? '移出中…' : '同步中…';
          try {
            await togglePlatformFavoriteDirect(p, song, !liked, false);
            refreshModalBody();
          } catch (error) {
            notify(`${info.name}操作失败：` + error.message);
            refreshModalBody();
          }
        };
        row.append(img, copy, btn);
        listWrap.appendChild(row);
      }
    };
    refreshModalBody();

    const actions = h('div', 'modal-actions');
    const allLiked = () => isLocalFavorite(song) && loggedIn.every(p => isSongLikedOnPlatform(song, p));
    if (!allLiked()) {
      const allBtn = h('button', 'pill-btn accent', '全部收藏');
      allBtn.type = 'button';
      allBtn.onclick = async () => {
        allBtn.disabled = true;
        allBtn.textContent = '同步中…';
        try {
          if (!isLocalFavorite(song)) toggleLocalFavoriteDirect(song, true, true);
          let syncedCount = 0;
          for (const p of loggedIn) {
            if (!isSongLikedOnPlatform(song, p)) {
              const r = await togglePlatformFavoriteDirect(p, song, true, true);
              if (r && r.cloudSynced) syncedCount += 1;
            }
          }
          notify(`已全部收藏（云端同步 ${syncedCount}/${loggedIn.length} 个平台）`);
          closeModal(backdrop);
        } catch (error) {
          notify('操作失败：' + error.message);
          allBtn.disabled = false;
          allBtn.textContent = '全部收藏';
        }
      };
      actions.appendChild(allBtn);
    }
    const cancel = h('button', 'pill-btn', '完成');
    cancel.type = 'button';
    cancel.onclick = () => closeModal(backdrop);
    actions.appendChild(cancel);
    box.append(listWrap, actions);
    backdrop.appendChild(box);
  }
  function toggleFavorite(song) {
    if (!song) return;
    const key = identity(song);
    if (!key) return;
    const loggedIn = loggedInAccountPlatforms();
    if (!isHuaweiMergeFavorites() && loggedIn.length > 0) {
      openFavoriteDestinationModal(song);
      return;
    }
    const want = !isFavorite(song);
    const mergedCopies = [song, ...(Array.isArray(song.altSongs) ? song.altSongs : [])];
    if (!want) {
      for (const copy of mergedCopies) {
        if (isLocalFavorite(copy)) toggleLocalFavoriteDirect(copy, loggedIn.length > 0, false);
      }
    } else {
      toggleLocalFavoriteDirect(song, loggedIn.length > 0, true);
    }
    if (isHuaweiMergeFavorites() && loggedIn.length > 0) {
      const nativeSrc = BADGE_SOURCE_FILES[String(songSource(song) || '').toLowerCase()] || '';
      const prefSrc = preferredPlayPlatformOf();
      let targetPairs = [];
      if (want) {
        if (prefSrc && loggedIn.includes(prefSrc)) {
          const matchCopy = mergedCopies.find(c => (BADGE_SOURCE_FILES[String(songSource(c) || '').toLowerCase()] || '') === prefSrc) || song;
          targetPairs = [[prefSrc, matchCopy]];
        } else if (nativeSrc && loggedIn.includes(nativeSrc)) {
          targetPairs = [[nativeSrc, song]];
        } else {
          targetPairs = loggedIn.filter(p => {
            if (p === 'hw') return S.huaweiStatus?.config?.syncFavorites !== false;
            return S.accountsStatus?.accounts?.[p]?.syncOptions?.syncFavorites !== false;
          }).map(p => [p, song]);
        }
      } else {
        for (const p of loggedIn) {
          const matchCopy = mergedCopies.find(c => isSongLikedOnPlatform(c, p));
          if (matchCopy) targetPairs.push([p, matchCopy]);
        }
      }
      if (!targetPairs.length) {
        notify(want ? '已添加到「我的收藏」' : '已取消收藏');
        return;
      }
      Promise.allSettled(targetPairs.map(([p, targetSong]) => togglePlatformFavoriteDirect(p, targetSong, want, true))).then(results => {
        const cloudOk = results.filter(r => r.status === 'fulfilled' && r.value && r.value.cloudSynced).length;
        const base = want ? '已添加到「我的收藏」' : '已取消收藏';
        notify(cloudOk > 0 ? `${base}，并已双向同步至 ${cloudOk} 个平台云端` : base);
      });
    }
  }
  function collectSongsBatch(songs) {
    const valid = (Array.isArray(songs) ? songs : []).filter(item => item && identity(item));
    if (!valid.length) return;
    const existingKeys = new Set((S.favorites || []).map(identity));
    const toAdd = [];
    for (const song of valid) {
      const key = identity(song);
      if (key && !existingKeys.has(key)) {
        existingKeys.add(key);
        toAdd.push(song);
      }
    }
    if (!toAdd.length) {
      notify('所选歌曲均已收藏');
      return;
    }
    S.favorites = toAdd.concat(S.favorites || []);
    saveStore();
    for (const song of toAdd) syncAllLikeStates(identity(song));
    updateDock();
    void persistFavoritesToLibrary(true);
    notify('已批量收藏 ' + toAdd.length + ' 首歌曲');
  }
  function updateDock() {
    const song = S.current;
    const key = identity(song);
    if (key !== updateDock.lastKey) {
      if (key) {
        const copy = $('#dock-copy');
        copy.classList.remove('swap'); void copy.offsetWidth; copy.classList.add('swap');
      }
      $$('.for-you-card[data-song-key], .song-row[data-song-key], .queue-row[data-song-key]').forEach(el => el.classList.toggle('playing', !!key && el.dataset.songKey === key));
    }
    updateDock.lastKey = key;
    $('#dock-title').textContent = song ? song.name : '尚未播放';
    $('#dock-artist').textContent = song ? (song.busy ? '正在准备…' : (song.artist || song.singer || '未知歌手')) : '选择歌曲，开始聆听';
    const rawDockCover = rawCoverOf(song);
    const coverSig = key + '|' + rawDockCover + '|' + (song ? (song.name || '') : '');
    const coverChanged = coverSig !== updateDock.lastCoverSig;
    updateDock.lastCoverSig = coverSig;
    const coverInner = $('#cover-inner');
    if (coverInner && coverChanged) {
      if (rawDockCover) {
        const grad = gradFor((song && (song.name || song.artist)) || 'LxMine');
        coverInner.style.backgroundImage = 'url("' + coverUrl(rawDockCover).replace(/"/g, '%22') + '"), linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
        coverInner.style.backgroundColor = '';
      } else if (song) {
        const grad = gradFor(song.name || song.artist || 'LxMine');
        coverInner.style.backgroundImage = 'linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
        coverInner.style.backgroundColor = '';
      } else {
        coverInner.style.backgroundImage = 'none';
        coverInner.style.backgroundColor = '#1a1c20';
      }
    }
    $('#cover-ring').style.setProperty('--progress', (S.duration > 0 ? Math.min(100, S.position / S.duration * 100) : 0) + '%');
    $$('#dock-controls [data-action="like"]').forEach(btn => renderLikeButton(btn, isFavorite(song), false));
    $('#play-btn').setAttribute('aria-label', S.playing ? '暂停' : '播放');
    if (S.roamIpodMode) syncRoamIpodOverlay();
    const modeBtn = $('#dock-controls [data-action="mode"]');
    if (modeBtn) {
      if (modeBtn.dataset.modeName !== S.mode) {
        modeBtn.dataset.modeName = S.mode;
        modeBtn.innerHTML = modeSvg(S.mode);
      }
      modeBtn.title = '播放顺序：' + S.mode;
      modeBtn.setAttribute('aria-label', '播放顺序：' + S.mode);
    }
    document.body.classList.toggle('playing', S.playing);
    updateDesktopLyricsButton();
    updateVolumeUI();
    document.querySelectorAll('[data-tab]').forEach(tab => tab.classList.toggle('active', tab.dataset.tab === S.tab));
    if ('mediaSession' in navigator && song) {
      try {
        if (coverChanged) {
          navigator.mediaSession.metadata = new MediaMetadata({
            title: song.name || '', artist: song.artist || song.singer || '', album: song.album || '',
            artwork: coverUrl(rawDockCover) ? [{ src: coverUrl(rawDockCover), sizes: '512x512', type: 'image/jpeg' }] : []
          });
        }
        navigator.mediaSession.playbackState = S.playing ? 'playing' : 'paused';
      } catch (_) {}
    }
  }
  let seekGuardTarget = -1;
  let seekGuardUntil = 0;
  let pendingStartSeekMs = 0;
  let pendingStartSeekToken = 0;
  let nextShuffleKey = '';
  let shuffleBagKeys = [];
  let shufflePlayedKeys = new Set();
  let shuffleHistoryKeys = [];
  let shuffleQueueSig = '';
  function computeShuffleQueueSig(list) {
    if (!Array.isArray(list) || !list.length) return '';
    const mid = list[Math.floor(list.length / 2)];
    let hash = list.length;
    for (let i = 0; i < list.length; i += 1) {
      const k = identity(list[i]);
      for (let j = 0; j < k.length; j += 1) hash = ((hash << 5) - hash + k.charCodeAt(j)) | 0;
    }
    return `${list.length}:${identity(list[0])}:${identity(mid)}:${identity(list[list.length - 1])}:${hash}`;
  }
  function resetShuffleState(curKey) {
    shuffleBagKeys = [];
    shufflePlayedKeys = new Set();
    shuffleHistoryKeys = [];
    shuffleQueueSig = computeShuffleQueueSig(S.queue);
    if (curKey) shufflePlayedKeys.add(curKey);
  }
  function markShufflePlayed(key) {
    if (!key) return;
    shufflePlayedKeys.add(key);
    if (shuffleBagKeys.length) shuffleBagKeys = shuffleBagKeys.filter(k => k !== key);
  }
  function syncShuffleForQueue(list, curKey) {
    const sig = computeShuffleQueueSig(list);
    if (sig !== shuffleQueueSig) {
      shuffleBagKeys = [];
      shufflePlayedKeys = new Set();
      shuffleHistoryKeys = [];
      shuffleQueueSig = sig;
    }
    if (curKey) markShufflePlayed(curKey);
  }
  function ensureShuffleBag(curKey) {
    const sig = computeShuffleQueueSig(S.queue);
    if (sig !== shuffleQueueSig) {
      shuffleBagKeys = [];
      shufflePlayedKeys = new Set();
      shuffleHistoryKeys = [];
      shuffleQueueSig = sig;
    }
    if (curKey) shufflePlayedKeys.add(curKey);
    const valid = new Set(S.queue.map(item => identity(item)));
    shuffleBagKeys = shuffleBagKeys.filter(k => valid.has(k) && k !== curKey && !shufflePlayedKeys.has(k));
    if (shuffleBagKeys.length > 0) return;
    const unplayed = [];
    const seen = new Set();
    for (let i = 0; i < S.queue.length; i += 1) {
      const k = identity(S.queue[i]);
      if (k === curKey || seen.has(k) || shufflePlayedKeys.has(k)) continue;
      seen.add(k);
      unplayed.push(k);
    }
    let pool = unplayed;
    if (!pool.length) {
      shufflePlayedKeys = new Set();
      if (curKey) shufflePlayedKeys.add(curKey);
      const nextRound = [];
      const seen2 = new Set();
      for (let i = 0; i < S.queue.length; i += 1) {
        const k = identity(S.queue[i]);
        if (k === curKey || seen2.has(k)) continue;
        seen2.add(k);
        nextRound.push(k);
      }
      pool = nextRound;
    }
    for (let i = pool.length - 1; i > 0; i -= 1) {
      const j = Math.floor(Math.random() * (i + 1));
      const tmp = pool[i]; pool[i] = pool[j]; pool[j] = tmp;
    }
    shuffleBagKeys = pool;
  }
  function peekShuffleNextIndex(curKey) {
    if (!Array.isArray(S.queue) || S.queue.length <= 1) return -1;
    ensureShuffleBag(curKey);
    const k = shuffleBagKeys[0];
    return k ? S.queue.findIndex(item => identity(item) === k) : -1;
  }
  function popShuffleIndex(curKey, step) {
    if (!Array.isArray(S.queue) || S.queue.length <= 1) return 0;
    if (step < 0) {
      while (shuffleHistoryKeys.length > 0) {
        const prevKey = shuffleHistoryKeys.pop();
        if (prevKey === curKey) continue;
        const prevIdx = S.queue.findIndex(item => identity(item) === prevKey);
        if (prevIdx >= 0) {
          if (curKey) {
            shufflePlayedKeys.delete(curKey);
            shuffleBagKeys = [curKey, ...shuffleBagKeys.filter(k => k !== curKey)];
          }
          return prevIdx;
        }
      }
    }
    ensureShuffleBag(curKey);
    if (curKey) {
      shuffleHistoryKeys.push(curKey);
      if (shuffleHistoryKeys.length > 200) shuffleHistoryKeys = shuffleHistoryKeys.slice(-200);
    }
    const nextKey = shuffleBagKeys.shift();
    if (nextKey) {
      shufflePlayedKeys.add(nextKey);
      const nextIdx = S.queue.findIndex(item => identity(item) === nextKey);
      if (nextIdx >= 0) return nextIdx;
    }
    return (Math.max(0, S.queueIndex) + 1) % S.queue.length;
  }
  function applyPendingStartSeek() {
    if (pendingStartSeekMs <= 0 || pendingStartSeekToken !== S.resolveToken) return false;
    if (!audio || audio.readyState < 1) return false;
    const targetMs = pendingStartSeekMs;
    const durMs = (Number.isFinite(audio.duration) && audio.duration > 0) ? audio.duration * 1000 : 0;
    const clampedMs = durMs > 1000 ? Math.min(targetMs, Math.max(0, durMs - 500)) : targetMs;
    const targetSec = clampedMs / 1000;
    if (Math.abs((audio.currentTime || 0) - targetSec) <= 0.85) {
      pendingStartSeekMs = 0;
      pendingStartSeekToken = 0;
      return true;
    }
    // Do not abort an already in-flight seek targeting the same timestamp.
    if (audio.seeking && seekGuardTarget >= 0 && Math.abs(seekGuardTarget - clampedMs) <= 1200) {
      return true;
    }
    seekGuardTarget = clampedMs;
    seekGuardUntil = Date.now() + 5500;
    try {
      audio.currentTime = targetSec;
      if (!audio.seeking && audio.readyState >= 2 && Math.abs((audio.currentTime || 0) - targetSec) <= 1.2) {
        pendingStartSeekMs = 0;
        pendingStartSeekToken = 0;
      }
      return true;
    } catch (_) {
      return false;
    }
  }
  const _progCache = { nowEl: null, totalEl: null, seekEl: null, ringEl: null, nowText: '', totalText: '', seekPct: '', ringPct: '' };
  function updateProgress(overrideMs) {
    const hasOverride = typeof overrideMs === 'number' && Number.isFinite(overrideMs);
    const rawMs = hasOverride ? overrideMs : (audio.currentTime || 0) * 1000;
    if (!hasOverride && seekGuardUntil > 0) {
      if (Date.now() < seekGuardUntil && Math.abs(rawMs - seekGuardTarget) > 2500) {
        return;
      }
      if (Math.abs(rawMs - seekGuardTarget) <= 2500 || Date.now() >= seekGuardUntil) {
        seekGuardUntil = 0;
        seekGuardTarget = -1;
      }
    }
    S.position = Math.max(0, rawMs);
    S.duration = Number.isFinite(audio.duration) && audio.duration > 0 ? audio.duration * 1000 : durationOf(S.current);
    if (!_progCache.nowEl) _progCache.nowEl = $('#time-now');
    if (!_progCache.totalEl) _progCache.totalEl = $('#time-total');
    if (!_progCache.seekEl) _progCache.seekEl = $('#seek');
    if (!_progCache.ringEl) _progCache.ringEl = $('#cover-ring');
    if (_progCache.seekEl && _progCache.seekEl.dataset.drag !== '1' && S.duration > 0) {
      const syncedMaxStr = String(Math.max(1, Math.round(S.duration)));
      if (_progCache.seekEl.max !== syncedMaxStr) _progCache.seekEl.max = syncedMaxStr;
    }
    const ratioPct = S.duration > 0 ? Math.min(100, (S.position / S.duration) * 100) : 0;
    if (S.detailOpen || hasOverride) {
      const nowStr = fmtTime(S.position);
      if (_progCache.nowEl && nowStr !== _progCache.nowText) {
        _progCache.nowText = nowStr;
        _progCache.nowEl.textContent = nowStr;
      }
      const totalStr = fmtTime(S.duration);
      if (_progCache.totalEl && totalStr !== _progCache.totalText) {
        _progCache.totalText = totalStr;
        _progCache.totalEl.textContent = totalStr;
      }
      const seek = _progCache.seekEl;
      if (seek && seek.dataset.drag !== '1') {
        const maxVal = Math.max(1, S.duration);
        const clampedPos = Math.max(0, Math.min(S.position, maxVal));
        const maxStr = String(maxVal);
        if (seek.max !== maxStr) seek.max = maxStr;
        seek.value = String(clampedPos);
        const pctStr = (S.duration > 0 ? Math.min(100, (clampedPos / maxVal) * 100) : 0).toFixed(3) + '%';
        if (pctStr !== _progCache.seekPct) {
          _progCache.seekPct = pctStr;
          seek.style.setProperty('--seek-pct', pctStr);
        }
      }
    }
    const ringStr = ratioPct.toFixed(2) + '%';
    if (_progCache.ringEl && ringStr !== _progCache.ringPct) {
      _progCache.ringPct = ringStr;
      _progCache.ringEl.style.setProperty('--progress', ringStr);
    }
    syncLyric();
    if (S.playing && !S.autoMixActive && !autoMixHandoffActive && playPauseFadeMode === '' && audio && !audio.paused) {
      if (typeof audioFxGraph !== 'undefined' && audioFxGraph && audioFxGraph.ctx && audioFxGraph.ctx.state !== 'running') {
        try { audioFxGraph.ctx.resume().catch(() => {}); } catch (_) {}
      }
      if (S.volume > 0.02 && audio.volume < 0.01) {
        try { audio.volume = Math.max(0, Math.min(1, Number(S.volume) || 0)); } catch (_) {}
      }
    }
    pushStageClock(false);
    pushDesktopLyrics(false);
    if (S.roamIpodMode) updateRoamIpodProgress();
    if (S.wallpaperMode) syncWallpaperUi();
    void tickAutoMix(S.position, S.duration);
  }
  function setPlaying(value) {
    S.playing = !!value;
    try { window.desktopWindow?.setAudioPlayingState?.(S.playing); } catch (_) {}
    updateDock();
    pushStageClock(true);
    pushDesktopLyrics(true);
    syncWallpaperUi();
    pushLanHandoffPlayback(true);
  }
  function friendlyPlayError(err) {
    const msg = String((err && err.message) || err || '').trim();
    if (!msg) return '暂未找到可用完整音源，请稍后重试';
    // 屏蔽原始英文网络/协议报错，统一为友好中文提示。
    if (/^[a-zA-Z0-9_\-:\s./()]+$/.test(msg) || /ECONN|ETIMEDOUT|ENOTFOUND|fetch failed|socket|status code|timeout|AbortError|NotSupportedError/i.test(msg)) {
      return '当前歌曲暂无法获取完整音源，请稍后重试或检查音源设置';
    }
    return msg;
  }
  async function resolveWithFallback(song, extraOpts) {
    if (song.localUrl) return { url: song.localUrl };
    if (song.url && /^https?:/i.test(song.url) && !(extraOpts && extraOpts.forceResolve)) return { url: song.url };
    const prefs = getQualityPrefs();
    const bucket = activeQualityBucket(song);
    const q = prefs[bucket] || S.quality;
    const result = await window.lxMusic.resolve(song, q, Object.assign({}, extraOpts || {}, { qualityPrefs: prefs }));
    if (result && result.url) {
      if (result.sourceId && !String(result.sourceId).startsWith('account:') && result.sourceId !== S.activeSourceId) {
        S.activeSourceId = result.sourceId;
      }
      return result;
    }
    throw new Error('暂未找到可用完整音源，请检查网络或导入更多音源');
  }
  let playPauseFadeTimer = 0;
  let playPauseFadeToken = 0;
  let playPauseFadeMode = '';
  function cancelPlayPauseFade(restoreVolume = true) {
    playPauseFadeToken += 1;
    if (playPauseFadeTimer) { clearInterval(playPauseFadeTimer); playPauseFadeTimer = 0; }
    playPauseFadeMode = '';
    if (restoreVolume && !S.autoMixActive && !autoMixHandoffActive && audio) {
      try { audio.volume = Math.max(0, Math.min(1, Number(S.volume) || 0)); } catch (_) {}
    }
  }
  let externalCallPaused = false;
  let externalCallResumeTimer = 0;
  function pauseWithFade(fromSession = false) {
    if (!fromSession) {
      externalCallPaused = false;
      clearTimeout(externalCallResumeTimer);
    }
    S.playRequested = false;
    if (typeof cancelActiveCrossfade === 'function') cancelActiveCrossfade();
    if (!audio || audio.paused) {
      cancelPlayPauseFade(true);
      setPlaying(false);
      return;
    }
    const targetVol = Math.max(0, Math.min(1, Number(S.volume) || 0));
    if (S.playPauseFadeEnabled === false || targetVol <= 0.01 || document.hidden) {
      cancelPlayPauseFade(true);
      audio.pause();
      return;
    }
    cancelPlayPauseFade(false);
    const token = playPauseFadeToken;
    playPauseFadeMode = 'out';
    const startVol = Math.max(0, Math.min(1, Number(audio.volume) || targetVol));
    const startedAt = Date.now();
    const durationMs = 620;
    // Update UI immediately so pause response feels snappy while audio glides smoothly to silence.
    setPlaying(false);
    // 使用基于墙钟的 setInterval 替代 requestAnimationFrame，避免后台窗口暂停淡出卡死。
    playPauseFadeTimer = setInterval(() => {
      if (token !== playPauseFadeToken) { clearInterval(playPauseFadeTimer); playPauseFadeTimer = 0; return; }
      const t = Math.max(0, Math.min(1, (Date.now() - startedAt) / durationMs));
      const gain = Math.pow(Math.cos(t * Math.PI * 0.5), 1.8);
      try { audio.volume = Math.max(0, Math.min(1, startVol * gain)); } catch (_) {}
      if (t >= 1) {
        clearInterval(playPauseFadeTimer);
        playPauseFadeTimer = 0;
        playPauseFadeMode = '';
        try { audio.pause(); } catch (_) {}
        try { audio.volume = Math.max(0, Math.min(1, Number(S.volume) || 0)); } catch (_) {}
        S.position = Math.max(0, (audio.currentTime || 0) * 1000);
        pushStageClock(true);
      }
    }, 16);
  }
  function resumeWithFade(startFromZero = false) {
    externalCallPaused = false;
    clearTimeout(externalCallResumeTimer);
    S.playRequested = true;
    if (!audio) return Promise.resolve();
    if (typeof audioFxGraph !== 'undefined' && audioFxGraph && audioFxGraph.ctx && audioFxGraph.ctx.state !== 'running') {
      try { audioFxGraph.ctx.resume().catch(() => {}); } catch (_) {}
    }
    const targetVol = Math.max(0, Math.min(1, Number(S.volume) || 0));
    // 窗口处于隐藏/最小化/被遮挡时直接以目标音量起播，彻底根治后台 rAF 挂起导致音量卡在 0 无声的问题！
    if (S.playPauseFadeEnabled === false || targetVol <= 0.01 || document.hidden) {
      cancelPlayPauseFade(true);
      try { audio.volume = targetVol; } catch (_) {}
      return audio.play();
    }
    const wasPaused = audio.paused;
    const fromVol = startFromZero ? 0 : (wasPaused ? 0 : Math.max(0, Math.min(targetVol, Number(audio.volume) || 0)));
    cancelPlayPauseFade(false);
    const token = playPauseFadeToken;
    playPauseFadeMode = 'in';
    try { audio.volume = fromVol; } catch (_) {}
    const playPromise = wasPaused ? audio.play() : Promise.resolve();
    if (!wasPaused) setPlaying(true);
    const startedAt = Date.now();
    const durationMs = (startFromZero || wasPaused) ? 680 : 540;
    playPauseFadeTimer = setInterval(() => {
      if (token !== playPauseFadeToken) { clearInterval(playPauseFadeTimer); playPauseFadeTimer = 0; return; }
      const liveTarget = Math.max(0, Math.min(1, Number(S.volume) || 0));
      const t = document.hidden ? 1 : Math.max(0, Math.min(1, (Date.now() - startedAt) / durationMs));
      const ease = Math.pow(t, 1.65);
      try { audio.volume = Math.max(0, Math.min(1, fromVol + (liveTarget - fromVol) * ease)); } catch (_) {}
      if (t >= 1) {
        clearInterval(playPauseFadeTimer);
        playPauseFadeTimer = 0;
        playPauseFadeMode = '';
        try { audio.volume = liveTarget; } catch (_) {}
      }
    }, 16);
    return playPromise.catch(err => {
      if (token === playPauseFadeToken) cancelPlayPauseFade(true);
      throw err;
    });
  }
  function effectiveExpectedDurationMs(song) {
    const metaDur = durationOf(song);
    if (metaDur >= 45000) return metaDur;
    const lastLyric = Array.isArray(S.lyrics) && S.lyrics.length
      ? Number(S.lyrics[S.lyrics.length - 1].time || 0)
      : 0;
    return Math.max(metaDur, lastLyric > 0 ? lastLyric + 8000 : 0);
  }
  function classifyStreamDurationMismatch(song, actualMs) {
    if (!song || song.localUrl || song.source === 'local' || song.provider === 'local') return 'ok';
    if (!Number.isFinite(actualMs) || actualMs <= 3000) return 'ok';
    const expectedMs = effectiveExpectedDurationMs(song);
    if (expectedMs >= 45000 && actualMs <= 72000 && actualMs < expectedMs * 0.58) {
      return 'preview';
    }
    const metaDur = durationOf(song);
    if (metaDur >= 45000 && Math.abs(actualMs - metaDur) > 15000) {
      return 'wrong';
    }
    return 'ok';
  }
  function handleMismatchExhausted(token, mismatch) {
    if (token !== S.resolveToken) return;
    audio.pause();
    const canAutoNext = S.playRequested
      && S.mode !== '单曲循环'
      && (S.roamMode || (Array.isArray(S.queue) && S.queue.length > 1))
      && (S.consecutiveMismatchSkips || 0) < 5;
    if (canAutoNext) {
      S.consecutiveMismatchSkips = (S.consecutiveMismatchSkips || 0) + 1;
      notify(mismatch === 'wrong'
        ? '当前歌曲音源曲目不符，已自动切换下一首'
        : '当前歌曲暂无完整音源，已自动切换下一首');
      setTimeout(() => {
        if (token !== S.resolveToken) return;
        if (S.roamMode) void advanceRoam(1, { fromAutoAdvance: true });
        else nextSong(1, { fromAutoAdvance: true });
      }, 260);
      return;
    }
    setPlaying(false);
    notify(mismatch === 'wrong'
      ? '检测到音源返回曲目与原曲不符，已拦截，请切换音源或平台'
      : '检测到试听片段且暂无可用完整音源，已停止');
  }
  function recoverVipPreviewOrShortStream(resumeAtMs, reason, onExhausted) {
    if (typeof reason === 'function') {
      onExhausted = reason;
      reason = 'preview';
    }
    const modeReason = reason || 'preview';
    const song = S.current;
    if (!song || song.localUrl || song.source === 'local' || song.provider === 'local' || S.previewRecovering) return false;
    const currentRetry = Number(S.previewRetryCount) || 0;
    if (currentRetry >= 3) return false;
    S.previewRecovering = true;
    if (!Array.isArray(S.previewBadUrls)) S.previewBadUrls = [];
    if (!Array.isArray(S.previewBadSourceIds)) S.previewBadSourceIds = [];
    if (S.playbackUrl && !S.previewBadUrls.includes(S.playbackUrl)) S.previewBadUrls.push(S.playbackUrl);
    if (S.currentResolvedSourceId && !S.previewBadSourceIds.includes(S.currentResolvedSourceId)) {
      S.previewBadSourceIds.push(S.currentResolvedSourceId);
    }
    const token = S.resolveToken;
    const safeResumeSec = modeReason === 'wrong' ? 0 : Math.max(0, Number(resumeAtMs) || 0) / 1000;
    if (currentRetry === 0) {
      notify(modeReason === 'wrong'
        ? '检测到曲目不符，正在自动切换匹配音源…'
        : '检测到试听片段，正在自动切换完整音源…');
    }
    (async () => {
      while ((Number(S.previewRetryCount) || 0) < 3) {
        if (token !== S.resolveToken) return;
        const attempt = Number(S.previewRetryCount) || 0;
        S.previewRetryCount = attempt + 1;
        const hasOtherSource = Array.isArray(S.sources)
          && S.sources.some(src => src && src.id && !S.previewBadSourceIds.includes(src.id));
        if (attempt === 0 && !hasOtherSource) continue;
        const preferCross = attempt >= 1;
        const excludeSourceIds = attempt === 0
          ? S.previewBadSourceIds.slice()
          : (attempt >= 2 ? S.previewBadSourceIds.slice() : []);
        try {
          const resolved = await resolveWithFallback(song, {
            forceResolve: true,
            raceAll: true,
            preferCrossPlatform: preferCross,
            excludeSourceIds,
            excludeUrls: S.previewBadUrls.slice(),
          });
          if (token !== S.resolveToken) return;
          const nextUrl = resolved && (typeof resolved === 'string' ? resolved : resolved.url);
          if (!nextUrl || S.previewBadUrls.includes(nextUrl)) continue;
          const nextSourceId = (resolved && typeof resolved === 'object' && resolved.sourceId)
            ? resolved.sourceId
            : (S.activeSourceId || '');
          S.playbackUrl = nextUrl;
          S.currentResolvedSourceId = nextSourceId;
          S.currentResolvedSourceName = String((resolved && typeof resolved === 'object' && resolved.sourceName) || '');
          S.currentActualQuality = String((resolved && typeof resolved === 'object' && (resolved.level || resolved.actualQuality || resolved.type)) || '');
          setDeckSource(audio, nextUrl);
          S.loadedSongKey = identity(song);
          const metaOk = await new Promise(resolveMeta => {
            let done = false;
            const finish = (ok) => {
              if (done) return;
              done = true;
              clearTimeout(timer);
              audio.removeEventListener('loadedmetadata', onMeta);
              audio.removeEventListener('error', onErr);
              resolveMeta(ok);
            };
            const onMeta = () => finish(true);
            const onErr = () => finish(false);
            const timer = setTimeout(() => finish(audio.readyState >= 1), 3500);
            audio.addEventListener('loadedmetadata', onMeta, { once: true });
            audio.addEventListener('error', onErr, { once: true });
            audio.load();
          });
          if (token !== S.resolveToken) return;
          if (!metaOk) {
            if (!S.previewBadUrls.includes(nextUrl)) S.previewBadUrls.push(nextUrl);
            if (nextSourceId && !S.previewBadSourceIds.includes(nextSourceId)) S.previewBadSourceIds.push(nextSourceId);
            continue;
          }
          const nextActualMs = Number.isFinite(audio.duration) ? audio.duration * 1000 : 0;
          const nextMismatch = classifyStreamDurationMismatch(song, nextActualMs);
          if (nextMismatch !== 'ok') {
            audio.pause();
            if (!S.previewBadUrls.includes(nextUrl)) S.previewBadUrls.push(nextUrl);
            if (nextSourceId && !S.previewBadSourceIds.includes(nextSourceId)) S.previewBadSourceIds.push(nextSourceId);
            continue;
          }
          S.previewRecovering = false;
          if (safeResumeSec > 1 && Number.isFinite(audio.duration) && audio.duration > safeResumeSec + 4) {
            try { audio.currentTime = safeResumeSec; } catch (_) {}
          }
          if (S.playRequested) audio.play().catch(() => {});
          return;
        } catch (_) {}
      }
      if (token !== S.resolveToken) return;
      S.previewRecovering = false;
      if (typeof onExhausted === 'function') onExhausted();
    })().catch(() => {
      if (token !== S.resolveToken) return;
      S.previewRecovering = false;
      if (typeof onExhausted === 'function') onExhausted();
    });
    return true;
  }
  let listenTrackSong = null, listenTrackAccumMs = 0, listenTrackLastTickAt = 0, listenTrackCommitted = false, listenTrackScrobbled = false;
  let habitDirtyEvents = 0, lastLiveHomeReenrichAt = 0, homeFeedFetchedAt = 0, homeFeedDayKey = 0;
  function loadLiveRecExclusions(includeHomeShown) {
    const out = new Set();
    const now = Date.now();
    const readKey = (storageKey, ttlMs) => {
      try {
        const raw = JSON.parse(localStorage.getItem(storageKey) || '[]');
        if (!Array.isArray(raw)) return;
        for (const entry of raw) {
          if (entry && entry.k && now - (Number(entry.t) || 0) <= ttlMs) out.add(String(entry.k));
        }
      } catch (_) {}
    };
    readKey('lxmine.rec.skipped.v1', 48 * 3600000);
    if (includeHomeShown) readKey('lxmine.rec.homeShown.v1', 48 * 3600000);
    else readKey('lxmine.rec.roamSeen.v1', 5 * 86400000);
    return out;
  }
  function appendLiveRecKeys(storageKey, keys, maxItems, ttlMs) {
    if (!keys || !keys.length) return;
    const now = Date.now();
    const map = new Map();
    try {
      const raw = JSON.parse(localStorage.getItem(storageKey) || '[]');
      if (Array.isArray(raw)) {
        for (const entry of raw) {
          if (entry && entry.k && now - (Number(entry.t) || 0) <= ttlMs) map.set(String(entry.k), Number(entry.t) || now);
        }
      }
    } catch (_) {}
    for (const k of keys) { if (k) map.set(String(k), now); }
    const arr = Array.from(map.entries()).slice(-maxItems).map(([k, t]) => ({ k, t }));
    try { localStorage.setItem(storageKey, JSON.stringify(arr)); } catch (_) {}
  }
  function recordRoamSeenSongs(songs) {
    const ks = [];
    for (const s of (songs || [])) {
      const id = identity(s), hk = songHabitKey(s);
      if (id) ks.push(id);
      if (hk) ks.push(hk);
    }
    appendLiveRecKeys('lxmine.rec.roamSeen.v1', ks, 260, 5 * 86400000);
  }
  function recordSkippedSong48h(song) {
    if (!song) return;
    const ks = [];
    const id = identity(song), hk = songHabitKey(song);
    if (id) ks.push(id);
    if (hk) ks.push(hk);
    appendLiveRecKeys('lxmine.rec.skipped.v1', ks, 120, 48 * 3600000);
  }
  function recordHomeShownSongs(songs) {
    const ks = [];
    for (const s of (songs || [])) {
      const id = identity(s), hk = songHabitKey(s);
      if (id) ks.push(id);
      if (hk) ks.push(hk);
    }
    appendLiveRecKeys('lxmine.rec.homeShown.v1', ks, 120, 48 * 3600000);
  }
  function pruneRoamPoolForArtist(singer) {
    if (!Array.isArray(S.roamPool) || !S.roamPool.length || !singer) return;
    const skippedArts = new Set(splitArtists(singer).map(normArtistToken).filter(Boolean));
    if (!skippedArts.size) return;
    S.roamPool = S.roamPool.filter(c => !splitArtists(c.artist || c.singer).some(a => skippedArts.has(normArtistToken(a))));
  }
  function maybeRefreshHomeLive(reason) {
    const now = Date.now();
    const dayKey = Math.floor(now / 86400000);
    const stale = (homeFeedDayKey > 0 && homeFeedDayKey !== dayKey) || (homeFeedFetchedAt > 0 && now - homeFeedFetchedAt >= 30 * 60000);
    if (stale) {
      S.algoRefreshSeed = ((Number(S.algoRefreshSeed) || 0) + 1) % 100000;
      loadHome(true);
      return;
    }
    if (habitDirtyEvents >= 3 && S.feed && now - lastLiveHomeReenrichAt >= 90000) {
      lastLiveHomeReenrichAt = now;
      habitDirtyEvents = 0;
      enrichFeedWithHabits(S.feed).then(updated => {
        if (updated) {
          S.feed = updated;
          if (S.currentView?.name === 'home' && !document.hidden) renderHome();
        }
      }).catch(() => {});
    }
  }
  function reportListenTime(song, dur, completed) {
    if (listenTrackScrobbled || listenTrackAccumMs < (completed ? 15000 : 30000)) return;
    listenTrackScrobbled = true;
    if (S.accountsStatus?.settings?.scrobbleEnabled === false) return;
    window.lxMusic?.accountsReportPlayback?.({
      song, playedMs: Math.floor(listenTrackAccumMs), totalMs: Math.round(dur), completed,
    }).catch(() => {});
  }

  function flushListenHabit(completed) {
    const song = listenTrackSong;
    if (!song) return;
    const dur = Math.max(Number(S.duration) || 0, durationOf(song));
    const listened = completed ? Math.max(listenTrackAccumMs, dur) : listenTrackAccumMs;
    const ratio = dur > 0 ? listened / dur : 0;
    const isComplete = !!completed || ratio >= 0.65 || listened >= 90000;
    reportListenTime(song, dur, completed);
    if (listenTrackCommitted) return;
    const isEarlySkip = !isComplete && listened >= 1500 && listened < 20000 && dur > 45000 && ratio < 0.22;
    const delta = isComplete ? 3.6 : (isEarlySkip ? -1.8 : (listened >= 30000 ? 1.2 : 0));
    if (delta !== 0) {
      listenTrackCommitted = true;
      recordArtistHabit(song.artist || song.singer, delta);
      if (isEarlySkip) {
        recordSkippedSong48h(song);
        pruneRoamPoolForArtist(song.artist || song.singer);
      }
      habitDirtyEvents += 1;
      scheduleSaveStore(1200);
      if (habitDirtyEvents >= 3) maybeRefreshHomeLive('habit');
    }
  }
  async function playSong(song, queue, options) {
    if (!song) return;
    const opts = options || {};
    if (!opts.fromSoundfieldRemote && window.LxMineSoundfieldUI && window.LxMineSoundfieldUI.isSlaveMode && window.LxMineSoundfieldUI.isSlaveMode()) {
      window.soundfield?.remotePlaySong?.(buildSoundfieldWireSong(song)).catch(() => {});
      return;
    }
    if (S.current && identity(S.current) !== identity(song) && typeof flushListenHabit === 'function') {
      flushListenHabit(false);
    }
    if (typeof listenTrackSong !== 'undefined') {
      listenTrackSong = song;
      listenTrackAccumMs = 0;
      listenTrackLastTickAt = 0;
      listenTrackCommitted = false;
      listenTrackScrobbled = false;
    }
    if (!opts.preserveRoam && S.roamMode) {
      if (S.current) {
        const curDur = S.duration || durationOf(S.current) || 0;
        const curPos = Math.max(0, Math.floor(S.position || (Number.isFinite(audio.currentTime) ? audio.currentTime * 1000 : 0)));
        S.roamLastSong = S.current;
        S.roamLastPositionMs = (curDur > 5000 && curPos >= curDur - 2500) ? 0 : curPos;
      }
      S.roamMode = false;
    } else if (opts.preserveRoam) {
      S.roamLastSong = song;
      S.roamLastPositionMs = Math.max(0, Number(opts.startMs) || 0);
    }
    externalCallPaused = false;
    clearTimeout(externalCallResumeTimer);
    const fromAutoAdvance = Boolean(opts.fromAutoAdvance);
    if (!fromAutoAdvance) {
      S.consecutiveAutoSkipCount = 0;
      S.consecutiveMismatchSkips = 0;
    }
    const token = ++S.resolveToken;
    const songKey = identity(song);
    S.playRequested = opts.autoPlay !== false;
    S.resolving = true;
    audioBuffering = false;
    audioStallRecoverCount = 0;
    clearAudioStallWatchdog();
    S.previewRetryKey = '';
    S.previewRetryCount = 0;
    S.previewBadUrls = [];
    S.previewBadSourceIds = [];
    const sameSongQualitySwitch = Boolean(opts.preferredBucket && S.current && identity(S.current) === songKey);
    if (!opts.preferredBucket) {
      S.currentResolvedSourceId = '';
      S.currentResolvedSourceName = '';
      S.currentActualQuality = '';
    }
    S.previewRecovering = false;
    seekGuardTarget = -1;
    seekGuardUntil = 0;
    nextShuffleKey = '';
    if (!fromAutoAdvance && Array.isArray(queue) && queue !== S.queue && !opts.preserveQueue) {
      upNextKeys = [];
    } else if (songKey) {
      upNextKeys = upNextKeys.filter(k => k !== songKey);
    }
    cancelPlayPauseFade(false);
    // Clear stale media source immediately so offline/failed switches NEVER replay the previous cached track.
    audio.pause();
    audio.removeAttribute('src');
    try { audio.load(); } catch (_) {}
    S.playbackUrl = '';
    S.loadedSongKey = '';
    const preAddedTarget = (opts.fromSearch && !opts.playAllSearch && songKey) ? S.searchAddedPlaylistMap[songKey] : null;
    const preserveQueue = !opts.preserveRoam && Boolean((opts.fromSearch && !opts.playAllSearch) || opts.preserveQueue);
    let list = opts.preserveRoam ? [song] : (Array.isArray(queue) && queue.length ? queue.slice() : [song]);
    if (preserveQueue) {
      if (preAddedTarget && preAddedTarget.type === 'favorites' && Array.isArray(S.favorites) && S.favorites.length) {
        list = S.favorites.slice();
        if (!list.some(item => identity(item) === songKey)) list.unshift(song);
      } else if (!(preAddedTarget && preAddedTarget.type === 'builtin' && preAddedTarget.id)) {
        // 搜索、榜单与首页单曲点播不覆盖原播放列表：保留原有队列，如不在原队列中则插播在当前曲目之后，后续继续按原列表播放。
        if (Array.isArray(S.queue) && S.queue.length) {
          const existingIdx = S.queue.findIndex(item => identity(item) === songKey);
          if (existingIdx >= 0) {
            list = S.queue.slice();
          } else {
            const curKey = S.current ? identity(S.current) : '';
            const curIdx = curKey ? S.queue.findIndex(item => identity(item) === curKey) : S.queueIndex;
            const insertAt = curIdx >= 0 ? Math.min(S.queue.length, curIdx + 1) : 0;
            list = S.queue.slice();
            list.splice(insertAt, 0, song);
          }
        } else {
          list = [song];
        }
      }
    }
    const requestedStartMs = Math.max(0, Number(opts.startMs) || 0);
    const index = Math.max(0, list.findIndex(item => identity(item) === songKey));
    S.queue = list; S.queueIndex = index; S.current = song; S.matchedFromKey = ''; S.duration = durationOf(song); S.position = requestedStartMs;
    syncShuffleForQueue(list, identity(song));
    pushLanHandoffPlayback(true);
    if (S.commentsOpen) void openComments();
    pendingStartSeekMs = requestedStartMs > 200 ? requestedStartMs : 0;
    pendingStartSeekToken = requestedStartMs > 200 ? token : 0;
    if (requestedStartMs > 200) {
      seekGuardTarget = requestedStartMs;
      seekGuardUntil = Date.now() + 9500;
    }
    S.playingFromSearch = Boolean(opts.fromSearch && !preAddedTarget);
    if (preAddedTarget && preAddedTarget.type === 'builtin' && preAddedTarget.id) {
      S.playingFromSearch = true;
      void switchSearchQueueToTarget(songKey, preAddedTarget);
    }
    if (typeof $ === 'function') {
      const seekEl = $('#seek');
      if (seekEl) {
        if (seekEl.dataset) seekEl.dataset.drag = '';
        if (typeof document !== 'undefined' && document.activeElement === seekEl && typeof seekEl.blur === 'function') seekEl.blur();
        const initMax = Math.max(1, S.duration);
        const initVal = Math.max(0, Math.min(S.position, initMax));
        seekEl.max = String(initMax);
        seekEl.value = String(initVal);
        seekEl.style.setProperty('--seek-pct', (S.duration > 0 ? Math.min(100, (initVal / initMax) * 100) : 0).toFixed(3) + '%');
      }
      if (typeof fmtTime === 'function') {
        const tn = $('#time-now'); if (tn) tn.textContent = fmtTime(S.position);
        const tt = $('#time-total'); if (tt) tt.textContent = fmtTime(S.duration);
      }
    }
    if (!opts.keepFeedId) S.playingFeedId = '';
    if (!sameSongQualitySwitch) {
      S.lyrics = []; S.lyricIndex = -1;
    }
    if (typeof cancelAutoMix === 'function') cancelAutoMix();
    S.currentAutoMixPlan = null;
    S.autoMixPreview = '';
    setStageSong(song, !sameSongQualitySwitch); updateDock(); if (typeof syncRoamUi === 'function') syncRoamUi();
    if (typeof updateProgress === 'function') updateProgress(S.position);
    renderDetailLyrics(); pushStageMetadata(); pushStageClock(true); pushDesktopLyrics(true); syncWallpaperUi();
    // 立即并发预拉歌词（不再干等音频直链解析完才拉歌词，消除切歌后歌词慢半拍）
    if (!sameSongQualitySwitch || !S.lyrics.length) {
      loadLyrics(song, token);
    }
    try {
      const isOnlineTrack = !song.localUrl && song.source !== 'local' && song.provider !== 'local';
      if (isOnlineTrack && typeof navigator !== 'undefined' && navigator.onLine === false) {
        throw new Error('OFFLINE_NETWORK');
      }
      const loadAndStartPlayback = async (resolved) => {
        const url = typeof resolved === 'string' ? resolved : resolved.url;
        S.playbackUrl = url;
        S.currentResolvedSourceId = (resolved && typeof resolved === 'object' && resolved.sourceId)
          ? resolved.sourceId
          : (S.activeSourceId || '');
        S.currentResolvedSourceName = (resolved && typeof resolved === 'object' && resolved.sourceName)
          ? String(resolved.sourceName)
          : '';
        S.currentActualQuality = (resolved && typeof resolved === 'object' && (resolved.level || resolved.actualQuality || resolved.type))
          ? String(resolved.level || resolved.actualQuality || resolved.type)
          : '';
        if (typeof setDeckSource === 'function') setDeckSource(audio, url);
        else audio.src = url;
        S.loadedSongKey = songKey;
        audio.volume = S.volume;
        let loadErrored = false;
        const needMetaGate = isOnlineTrack && audio.readyState < 1;
        if ((pendingStartSeekMs > 200 && pendingStartSeekToken === token) || needMetaGate) {
          if (audio.readyState >= 1) {
            applyPendingStartSeek();
          } else {
            await new Promise(resolve => {
              let done = false;
              const finish = (ev) => {
                if (done) return;
                done = true;
                if (ev && ev.type === 'error') loadErrored = true;
                clearTimeout(timer);
                audio.removeEventListener('loadedmetadata', finish);
                audio.removeEventListener('canplay', finish);
                audio.removeEventListener('error', finish);
                resolve();
              };
              const timer = setTimeout(() => finish(null), 4500);
              audio.addEventListener('loadedmetadata', finish, { once: true });
              audio.addEventListener('canplay', finish, { once: true });
              audio.addEventListener('error', finish, { once: true });
            });
            if (token !== S.resolveToken) return false;
            if (!loadErrored) applyPendingStartSeek();
          }
        }
        if (loadErrored) throw new Error('AUDIO_LOAD_ERROR');
        // If an initial seek (e.g. quality switch / resume) is in flight, wait cleanly for seeked/canplay
        // before calling play() so we never double-seek FLAC/320k Range streams into a stall.
        if (audio.seeking || (pendingStartSeekMs > 200 && pendingStartSeekToken === token)) {
          await new Promise(resolve => {
            let done = false;
            const finish = (ev) => {
              if (done) return;
              done = true;
              if (ev && ev.type === 'error') loadErrored = true;
              clearTimeout(timer);
              audio.removeEventListener('seeked', finish);
              audio.removeEventListener('canplay', finish);
              audio.removeEventListener('error', finish);
              resolve();
            };
            const timer = setTimeout(() => finish(null), 3200);
            audio.addEventListener('seeked', finish, { once: true });
            audio.addEventListener('canplay', finish, { once: true });
            audio.addEventListener('error', finish, { once: true });
          });
          if (token !== S.resolveToken) return false;
          if (loadErrored) throw new Error('AUDIO_LOAD_ERROR');
        }
        const actualMs = Number.isFinite(audio.duration) ? audio.duration * 1000 : 0;
        const mismatch = classifyStreamDurationMismatch(song, actualMs);
        if (mismatch !== 'ok') {
          audio.pause();
          const stopExhausted = () => handleMismatchExhausted(token, mismatch);
          const started = recoverVipPreviewOrShortStream(0, mismatch, stopExhausted);
          if (!started && !S.previewRecovering) stopExhausted();
          return false;
        }
        S.consecutiveMismatchSkips = 0;
        if (S.playRequested) {
          if (typeof audioFxGraph !== 'undefined' && audioFxGraph && audioFxGraph.ctx && audioFxGraph.ctx.state !== 'running') {
            await Promise.race([
              audioFxGraph.ctx.resume().catch(() => {}),
              new Promise(r => setTimeout(r, 400)),
            ]);
            if (token !== S.resolveToken) return false;
          }
          if (!S.playRequested || token !== S.resolveToken) return false;
          await resumeWithFade(true);
          if (pendingStartSeekMs > 200 && pendingStartSeekToken === token && !audio.seeking) {
            applyPendingStartSeek();
          }
        }
        return true;
      };
      const initialOpts = {};
      if (opts.forceResolve) { initialOpts.forceResolve = true; initialOpts.raceAll = true; }
      if (opts.preferredBucket) { initialOpts.preferredBucket = opts.preferredBucket; initialOpts.forceResolve = true; }
      const resolveStartedAt = Date.now();
      let resolved;
      try {
        resolved = await resolveWithFallback(song, initialOpts);
      } catch (firstResolveErr) {
        if (token !== S.resolveToken) return;
        // 仅在首次解析快速失败（< 4.5s，多为瞬时网络抖动）时自动重试一次；切音质锁定通道时不擅自跨平台跳源。
        if (isOnlineTrack && (Date.now() - resolveStartedAt) < 4500) {
          await new Promise(r => setTimeout(r, 320));
          if (token !== S.resolveToken) return;
          resolved = await resolveWithFallback(song, {
            forceResolve: true,
            raceAll: true,
            preferCrossPlatform: !opts.preferredBucket && fromAutoAdvance,
            ...(opts.preferredBucket ? { preferredBucket: opts.preferredBucket } : {}),
          });
        } else {
          throw firstResolveErr;
        }
      }
      if (token !== S.resolveToken) return;
      try {
        const started = await loadAndStartPlayback(resolved);
        if (!started || token !== S.resolveToken) return;
      } catch (playErr) {
        if (token !== S.resolveToken) return;
        if (playErr && playErr.name === 'AbortError' && !S.playRequested) return;
        const failedUrl = typeof resolved === 'string' ? resolved : (resolved && resolved.url) || '';
        if (isOnlineTrack) {
          // 直链失效/403/容器不兼容时，先跨源强制重解析当前曲目一次，不直接跳歌。
          const failedSourceId = resolved && typeof resolved === 'object' ? resolved.sourceId : '';
          const retryResolved = await resolveWithFallback(song, {
            forceResolve: true,
            raceAll: true,
            preferCrossPlatform: !opts.preferredBucket,
            ...(opts.preferredBucket ? { preferredBucket: opts.preferredBucket } : {}),
            excludeSourceIds: failedSourceId ? [failedSourceId] : [],
            excludeUrls: failedUrl ? [failedUrl] : [],
          });
          if (token !== S.resolveToken) return;
          resolved = retryResolved;
          const startedRetry = await loadAndStartPlayback(retryResolved);
          if (!startedRetry || token !== S.resolveToken) return;
        } else {
          throw playErr;
        }
      }
      const origSrc = song && (song.lxSource || song.source || song.provider || '');
      const isVirtualTrack = origSrc === 'qishui' || origSrc === 'mg' || origSrc === 'migu';
      if (isVirtualTrack && resolved && resolved.matchedSong && identity(resolved.matchedSong) !== songKey) {
        void persistAutoMatchedSong(song, resolved.matchedSong);
      }
      if (opts.requestedSwitchQuality) {
        const deliveredBucket = normalizeQualityBucket(
          (S.currentResolvedSourceId && String(S.currentResolvedSourceId).startsWith('account:'))
            ? S.currentResolvedSourceId
            : 'lx'
        );
        const reqNorm = normalizeQualityForBucket(deliveredBucket, opts.requestedSwitchQuality, '128k');
        const actNorm = normalizeQualityForBucket(deliveredBucket, S.currentActualQuality || reqNorm, reqNorm);
        const actLabel = qualityLabelFor(deliveredBucket, actNorm);
        if (actNorm !== reqNorm) {
          notify(deliveredBucket === 'hw' && reqNorm === 'ultrahd'
            ? '华为返回 ' + actLabel + '，未启用华为原版的 AI 超高清增强'
            : '本次实际播放 ' + actLabel, 3200);
        } else {
          notify(`已切换至 ${QUALITY_BUCKET_LABELS[deliveredBucket] || '第三方音源'} · ${actLabel}`);
        }
      } else if (resolved && resolved.switched && resolved.sourceName) {
        notify('已自动切换至「' + resolved.sourceName + '」');
      }
      pushStageMetadata();
      pushStageClock(true);
      if (typeof refreshAutoMixPlan === 'function') refreshAutoMixPlan();
      if (typeof preloadNextQueueTrack === 'function') preloadNextQueueTrack();
    } catch (error) {
      if (token !== S.resolveToken) return;
      if (error && error.name === 'AbortError' && !S.playRequested) return;
      audio.pause();
      audio.removeAttribute('src');
      try { audio.load(); } catch (_) {}
      S.playbackUrl = '';
      S.loadedSongKey = '';
      setPlaying(false);
      // 仅在自然切歌（播完自动下一首）遇到失效曲目时允许有界静默跳过；
      // 用户手动点播或重启后点击播放绝不擅自连跳多首歌曲。
      if (fromAutoAdvance && S.playRequested && Array.isArray(S.queue) && S.queue.length > 1 && (S.consecutiveAutoSkipCount || 0) < 4) {
        S.consecutiveAutoSkipCount = (S.consecutiveAutoSkipCount || 0) + 1;
        setTimeout(() => { if (token === S.resolveToken) nextSong(1, { fromAutoAdvance: true }); }, 220);
      } else if (!fromAutoAdvance) {
        notify(friendlyPlayError(error));
      }
    } finally {
      if (token === S.resolveToken) S.resolving = false;
    }
  }
  function togglePlayback() {
    if (window.LxMineSoundfieldUI && window.LxMineSoundfieldUI.isSlaveMode && window.LxMineSoundfieldUI.isSlaveMode()) {
      window.soundfield?.remotePlayback?.('toggle', 0)?.catch?.(() => {});
      return;
    }
    if (!S.current) return;
    if (S.resolving) { S.playRequested = !S.playRequested; updateDock(); return; }
    const curKey = identity(S.current);
    if (!audio.getAttribute('src') || !S.playbackUrl || S.loadedSongKey !== curKey) {
      const durMs = durationOf(S.current);
      const safeStartMs = (durMs > 5000 && S.position >= durMs - 2500) ? 0 : Math.max(0, Number(S.position) || 0);
      playSong(S.current, S.queue, { startMs: safeStartMs, fromSearch: S.playingFromSearch, forceResolve: true });
      return;
    }
    if (audio.paused || playPauseFadeMode === 'out') {
      resumeWithFade(false).catch(() => {});
    } else {
      pauseWithFade();
    }
  }
  let upNextKeys = [];
  function resolveUpNextIndex() {
    if (!upNextKeys.length || !Array.isArray(S.queue) || !S.queue.length) return -1;
    const curKey = S.current ? identity(S.current) : '';
    const cleaned = [];
    let foundIdx = -1;
    for (const key of upNextKeys) {
      if (!key || key === curKey) continue;
      const idx = S.queue.findIndex(item => identity(item) === key);
      if (idx >= 0) {
        if (foundIdx < 0) foundIdx = idx;
        cleaned.push(key);
      }
    }
    upNextKeys = cleaned;
    return foundIdx;
  }
  function playNextSong(song) {
    if (!song) return;
    const key = identity(song);
    if (!S.current || !Array.isArray(S.queue) || !S.queue.length) {
      playSong(song, [song]);
      return;
    }
    const curKey = identity(S.current);
    if (key && key === curKey) {
      notify('当前正在播放「' + (song.name || '此歌曲') + '」');
      return;
    }
    const nextQueue = S.queue.filter(item => identity(item) !== key);
    let curIdx = nextQueue.findIndex(item => identity(item) === curKey);
    if (curIdx < 0) curIdx = Math.max(0, Math.min(S.queueIndex, nextQueue.length - 1));
    nextQueue.splice(curIdx + 1, 0, song);
    S.queue = nextQueue;
    S.queueIndex = curIdx;
    if (key) {
      upNextKeys = [key, ...upNextKeys.filter(k => k !== key)];
      nextShuffleKey = key;
    }
    if (typeof cancelAutoMix === 'function') cancelAutoMix();
    if (typeof refreshAutoMixPlan === 'function') refreshAutoMixPlan();
    saveStore();
    notify('已设为下一首播放「' + (song.name || '歌曲') + '」');
  }
  function nextSong(step, options) {
    const opts = options || {};
    if (!opts.fromSoundfieldRemote && window.LxMineSoundfieldUI && window.LxMineSoundfieldUI.isSlaveMode && window.LxMineSoundfieldUI.isSlaveMode()) {
      window.soundfield?.remotePlayback?.(step < 0 ? 'prev' : 'next', 0)?.catch?.(() => {});
      return;
    }
    if (S.roamMode) {
      void advanceRoam(step, opts);
      return;
    }
    if (!S.queue.length) return;
    let index = S.queueIndex;
    const upNextIdx = step > 0 ? resolveUpNextIndex() : -1;
    if (upNextIdx >= 0) {
      index = upNextIdx;
      const chosenKey = identity(S.queue[index]);
      upNextKeys = upNextKeys.filter(k => k !== chosenKey);
    } else if (S.mode === '随机播放' && S.queue.length > 1) {
      const curKey = S.current ? identity(S.current) : '';
      index = popShuffleIndex(curKey, step);
    } else {
      index = (index + step + S.queue.length) % S.queue.length;
    }
    nextShuffleKey = '';
    S.queueIndex = index;
    playSong(S.queue[index], S.queue, { fromAutoAdvance: Boolean(opts.fromAutoAdvance) });
  }
  function cycleMode() {
    const modes = ['列表循环', '单曲循环', '随机播放', '顺序播放'];
    S.mode = modes[(modes.indexOf(S.mode) + 1) % modes.length];
    nextShuffleKey = '';
    if (S.mode === '随机播放') resetShuffleState(S.current ? identity(S.current) : '');
    saveStore();
    notify('播放顺序：' + S.mode);
    updateDock();
    if (typeof refreshAutoMixPlan === 'function') refreshAutoMixPlan();
  }
  function seekTo(ms) {
    if (window.LxMineSoundfieldUI && window.LxMineSoundfieldUI.isSlaveMode && window.LxMineSoundfieldUI.isSlaveMode()) {
      window.soundfield?.remotePlayback?.('seek', Math.max(0, Math.round(Number(ms) || 0)))?.catch?.(() => {});
      return;
    }
    const durMs = (Number.isFinite(audio.duration) && audio.duration > 0) ? audio.duration * 1000 : S.duration;
    if (!durMs) return;
    if (typeof cancelActiveCrossfade === 'function') cancelActiveCrossfade();
    autoMixTriggeredKey = '';
    autoMixPreloadRetryAt = 0;
    autoMixQuietSince = 0;
    const value = Math.max(0, Math.min(Number(ms) || 0, durMs));
    seekGuardTarget = value;
    seekGuardUntil = Date.now() + 2600;
    if (S.resolving || !audio.getAttribute('src') || audio.readyState < 1) {
      pendingStartSeekMs = value;
      pendingStartSeekToken = S.resolveToken;
    } else {
      pendingStartSeekMs = 0;
      pendingStartSeekToken = 0;
      try { audio.currentTime = value / 1000; } catch (_) {}
    }
    S.position = value; updateProgress(value); syncLyric(true); pushStageClock(true); pushDesktopLyrics(true);
    pushLanHandoffPlayback(true);
  }
  function downloadCurrent(target) {
    const song = target || S.current;
    if (!song) return;
    if (!window.lxMusic || !window.lxMusic.download) { notify('当前环境不支持下载'); return; }
    const dlPrefs = getQualityPrefs();
    const dlQ = dlPrefs[activeQualityBucket(song)] || S.quality;
    window.lxMusic.download(song, dlQ, { qualityPrefs: dlPrefs, syncLyrics: S.downloadSyncLyrics === true }).then(job => {
      if (job) notify('开始下载「' + song.name + '」');
      refreshDownloads();
    }).catch(error => notify('下载失败：' + error.message));
  }

  /* ---------------- Audio FX DSP / Spatial Audio / Ear-Monitor / AI AutoMix / Sleep Timer ---------------- */
  let audioFxGraph = null;
  let preloadNextTimer = 0;
  function preloadNextQueueTrack() {
    clearTimeout(preloadNextTimer);
    if (!window.lxMusic || typeof window.lxMusic.resolve !== 'function') return;
    const next = typeof peekNextQueueSong === 'function' ? peekNextQueueSong() : null;
    if (!next || next.localUrl || next.source === 'local' || next.provider === 'local') return;
    preloadNextTimer = setTimeout(() => {
      const prefs = getQualityPrefs();
      const q = prefs[activeQualityBucket(next)] || S.quality;
      window.lxMusic.resolve(next, q, { raceAll: true, qualityPrefs: prefs }).catch(() => {});
    }, 4500);
  }
  function playableUrlForFx(url) {
    const raw = String(url || '');
    if (!raw) return '';
    if (audioFxGraph && /^https?:\/\//i.test(raw) && !raw.startsWith(location.origin)) {
      return location.origin + '/api/audio?url=' + encodeURIComponent(raw);
    }
    return raw;
  }
  // Match the selected media endpoint only. Never request microphone access to reveal hidden labels.
  function huaweiSpatialOutput(devices, sinkId) {
    const output = devices.find(d => d.kind === 'audiooutput' && d.deviceId === (sinkId || 'default'));
    const name = String(output?.label || '');
    return !/hands[- ]?free|ag audio|免提/i.test(name) && /\b(?:FreeBuds\s*(?:Pro\s*(?:[2-5]|2\s*\+)|[56]|7i?|Lipstick\s*2|Neo)|FreeClip(?:\s*2)?)(?![a-z0-9]|\s+(?:i\b|lite\b))/i.test(name);
  }
  async function checkHuaweiOutput() {
    try {
      const devices = await navigator.mediaDevices.enumerateDevices();
      return huaweiSpatialOutput(devices, audio?.sinkId);
    } catch (_) { return false; }
  }
  async function recheckHuaweiSpatial() {
    const generation = ++hwSpatialGeneration;
    if (getRawQualityPrefs().hw !== 'spatial') return;
    const ready = await checkHuaweiOutput();
    if (generation !== hwSpatialGeneration || getRawQualityPrefs().hw !== 'spatial') return;
    hwSpatialReady = ready;
    if (!ready || S.audioFx.spatial || S.audioFx.spatialMode !== 'off') {
      switchQuality('flac', '', 'hw');
      notify('华为空间音频已关闭，已恢复默认音质');
      if (S.currentView?.name === 'settings-playback') renderPlaybackSettings();
    }
  }
  async function switchQuality(value, label, bucketOverride) {
    const bucket = normalizeQualityBucket(bucketOverride || activeQualityBucket());
    const maxTier = entitlementTierForBucket(bucket);
    if (bucket === 'hw') {
      const generation = ++hwSpatialGeneration;
      if (value === 'spatial') {
        const ready = await checkHuaweiOutput();
        if (generation !== hwSpatialGeneration) return;
        if (!ready) {
          if (getRawQualityPrefs().hw === 'spatial') switchQuality('flac', '', 'hw');
          notify('请佩戴指定耳机，并将其设为当前音频输出');
          return;
        }
        if (entitlementTierForBucket('hw') < 3) return notify('请先刷新华为音乐超钻会员权益');
        hwSpatialReady = true;
        applyAudioFx({ preset: 'off', spatial: false, spatialMode: 'off', reverb: 'none' }, false);
      }
    }
    const rawPrefs = getRawQualityPrefs();
    const normVal = clampQualityForTier(bucket, value, maxTier, '128k');
    const prevEffective = clampQualityForTier(bucket, rawPrefs[bucket], maxTier, '128k');
    const qLabel = (value === normVal && label) || qualityLabelFor(bucket, normVal);
    const bucketLabel = QUALITY_BUCKET_LABELS[bucket] || '第三方音源';
    const changed = prevEffective !== normVal || rawPrefs[bucket] !== normVal;
    rawPrefs[bucket] = normVal;
    S.qualityPrefs = rawPrefs;
    if (bucket === 'lx') S.quality = normVal;
    saveStore();
    const curBucket = activeQualityBucket();
    const actualNorm = S.currentActualQuality
      ? normalizeQualityForBucket(curBucket, S.currentActualQuality, '')
      : '';
    const isOnlineCurrent = Boolean(S.current && !S.current.localUrl && S.current.source !== 'local' && S.current.provider !== 'local');
    const needsReload = isOnlineCurrent && bucket === curBucket && (changed || (actualNorm && actualNorm !== normVal));
    if (needsReload) {
      notify(`正在切换${bucketLabel}音质至 ${qLabel}…`);
      if (typeof cancelAutoMix === 'function') cancelAutoMix();
      autoMixPreloadToken += 1;
      autoMixPreloadedReady = false;
      autoMixNextSourceId = '';
      autoMixNextSourceName = '';
      autoMixNextQuality = '';
      const resumePosMs = Math.max(0, Math.round(liveStagePositionMs()));
      const shouldPlay = Boolean(S.playing || S.playRequested || (audio && !audio.paused));
      void playSong(S.current, S.queue, {
        startMs: resumePosMs,
        autoPlay: shouldPlay,
        forceResolve: true,
        preferredBucket: bucket,
        requestedSwitchQuality: normVal,
        preserveQueue: true,
        preserveRoam: Boolean(S.roamMode),
        keepFeedId: true,
      });
    } else {
      notify(`已保存${bucketLabel}默认音质为 ${qLabel}`);
    }
  }
  function setDeckSource(el, rawUrl) {
    if (!el) return;
    const proxied = playableUrlForFx(rawUrl);
    if (audioFxGraph) {
      el.crossOrigin = 'anonymous';
      if (el.dataset) el.dataset.fxCorsReady = '1';
    } else {
      el.removeAttribute('crossorigin');
      if (el.dataset) el.dataset.fxCorsReady = '';
    }
    el.src = proxied;
  }
  function setAudioParamSmooth(ctx, param, rawVal, now, tau = 0.025) {
    if (!param) return;
    const val = Number.isFinite(Number(rawVal)) ? Number(rawVal) : 0;
    const t = Number.isFinite(Number(now)) ? Number(now) : (ctx ? ctx.currentTime : 0);
    try {
      if (ctx && ctx.state === 'running') {
        param.cancelScheduledValues(t);
        param.setTargetAtTime(val, t, Math.max(0.005, tau));
      } else {
        param.cancelScheduledValues(0);
        param.value = val;
      }
    } catch (_) {
      try { param.value = val; } catch (_) {}
    }
  }
  function buildReverbImpulse(ctx, seconds, decay, stereoDecorrelate = true) {
    const rate = ctx.sampleRate || 44100;
    const length = Math.max(1, Math.floor(rate * seconds));
    const buffer = ctx.createBuffer(2, length, rate);
    for (let ch = 0; ch < 2; ch += 1) {
      const data = buffer.getChannelData(ch);
      let seed = ch === 0 ? 0x1234567 : (stereoDecorrelate ? 0x9e3779b9 : 0x1234567);
      const preDelay = Math.floor(rate * (ch === 0 ? 0.008 : 0.015));
      for (let i = 0; i < length; i += 1) {
        if (i < preDelay) { data[i] = 0; continue; }
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
        const white = (seed / 2147483648) - 1;
        const env = Math.pow(1 - (i - preDelay) / Math.max(1, length - preDelay), decay);
        data[i] = white * env;
      }
    }
    return buffer;
  }
  function ensureAudioFxGraph() {
    if (audioFxGraph) return audioFxGraph;
    const Ctx = window.AudioContext || window.webkitAudioContext;
    if (!Ctx) return null;
    try {
      const ctx = new Ctx({ latencyHint: 'interactive' });
      if (audio) audio.crossOrigin = 'anonymous';
      if (audioB) audioB.crossOrigin = 'anonymous';
      const srcA = ctx.createMediaElementSource(audio);
      const srcB = audioB ? ctx.createMediaElementSource(audioB) : null;
      const deckALowShelf = ctx.createBiquadFilter();
      deckALowShelf.type = 'lowshelf'; deckALowShelf.frequency.value = 180; deckALowShelf.gain.value = 0;
      const deckAFilter = ctx.createBiquadFilter();
      deckAFilter.type = 'lowpass'; deckAFilter.frequency.value = 20000; deckAFilter.Q.value = 0.7;
      const deckBLowShelf = ctx.createBiquadFilter();
      deckBLowShelf.type = 'lowshelf'; deckBLowShelf.frequency.value = 180; deckBLowShelf.gain.value = 0;
      const outroAnalyser = ctx.createAnalyser();
      outroAnalyser.fftSize = 512; outroAnalyser.smoothingTimeConstant = 0.72;
      const inputMix = ctx.createGain();
      srcA.connect(deckALowShelf);
      deckALowShelf.connect(deckAFilter);
      deckAFilter.connect(inputMix);
      deckAFilter.connect(outroAnalyser);
      if (srcB) {
        srcB.connect(deckBLowShelf);
        deckBLowShelf.connect(inputMix);
      }
      const bypassGain = ctx.createGain();
      bypassGain.gain.value = 1;
      const fxOutGain = ctx.createGain();
      fxOutGain.gain.value = 0;

      // 5-band parametric EQ (punchy audible Q & 95Hz lowshelf so kick/bass punch clearly on speakers & headphones)
      const freqs = [95, 240, 910, 3600, 11500];
      const filters = freqs.map((freq, idx) => {
        const f = ctx.createBiquadFilter();
        f.type = idx === 0 ? 'lowshelf' : (idx === freqs.length - 1 ? 'highshelf' : 'peaking');
        f.frequency.value = freq;
        if (f.type === 'peaking') f.Q.value = idx === 1 ? 0.85 : 1.0;
        f.gain.value = 0;
        return f;
      });
      const fxHeadroomGain = ctx.createGain();
      fxHeadroomGain.gain.value = 1;
      const masterOutBus = ctx.createGain();
      masterOutBus.gain.value = 1;
      inputMix.connect(bypassGain);
      bypassGain.connect(masterOutBus);
      inputMix.connect(fxHeadroomGain);
      let eqOut = fxHeadroomGain;
      filters.forEach(f => { eqOut.connect(f); eqOut = f; });

      // True Stereo Mid-Side Widener + Asymmetric Haas 3D Surround Matrix
      const splitter = ctx.createChannelSplitter(2);
      const merger = ctx.createChannelMerger(2);
      eqOut.connect(splitter);
      const lDirect = ctx.createGain(); lDirect.gain.value = 1.0;
      const rDirect = ctx.createGain(); rDirect.gain.value = 1.0;
      const lToRCross = ctx.createGain(); lToRCross.gain.value = 0; // negative widens side image
      const rToLCross = ctx.createGain(); rToLCross.gain.value = 0;
      splitter.connect(lDirect, 0);
      splitter.connect(rDirect, 1);
      splitter.connect(lToRCross, 0);
      splitter.connect(rToLCross, 1);
      lDirect.connect(merger, 0, 0);
      rToLCross.connect(merger, 0, 0);
      rDirect.connect(merger, 0, 1);
      lToRCross.connect(merger, 0, 1);

      // Asymmetric Haas Stereo Surround Branch (L->R 15ms, R->L 22ms through 260Hz HPF)
      const haasHpL = ctx.createBiquadFilter(); haasHpL.type = 'highpass'; haasHpL.frequency.value = 260;
      const haasHpR = ctx.createBiquadFilter(); haasHpR.type = 'highpass'; haasHpR.frequency.value = 260;
      const delayLtoR = ctx.createDelay(0.06); delayLtoR.delayTime.value = 0.015;
      const delayRtoL = ctx.createDelay(0.06); delayRtoL.delayTime.value = 0.022;
      const haasGainL = ctx.createGain(); haasGainL.gain.value = 0;
      const haasGainR = ctx.createGain(); haasGainR.gain.value = 0;
      splitter.connect(haasHpL, 0);
      haasHpL.connect(delayLtoR);
      delayLtoR.connect(haasGainR);
      haasGainR.connect(merger, 0, 1);
      splitter.connect(haasHpR, 1);
      haasHpR.connect(delayRtoL);
      delayRtoL.connect(haasGainL);
      haasGainL.connect(merger, 0, 0);

      // True Binaural HRTF Spatial Audio Stage (#18)
      const hrtfPannerL = ctx.createPanner();
      hrtfPannerL.panningModel = 'HRTF';
      hrtfPannerL.distanceModel = 'inverse';
      hrtfPannerL.positionX.value = -1.65; hrtfPannerL.positionY.value = 0.25; hrtfPannerL.positionZ.value = -1.1;
      const hrtfPannerR = ctx.createPanner();
      hrtfPannerR.panningModel = 'HRTF';
      hrtfPannerR.distanceModel = 'inverse';
      hrtfPannerR.positionX.value = 1.65; hrtfPannerR.positionY.value = 0.25; hrtfPannerR.positionZ.value = -1.1;
      const hrtfWet = ctx.createGain(); hrtfWet.gain.value = 0;
      splitter.connect(hrtfPannerL, 0);
      splitter.connect(hrtfPannerR, 1);
      hrtfPannerL.connect(hrtfWet);
      hrtfPannerR.connect(hrtfWet);

      const dryGain = ctx.createGain(); dryGain.gain.value = 1;
      const smallWetGain = ctx.createGain(); smallWetGain.gain.value = 0;
      const hallWetGain = ctx.createGain(); hallWetGain.gain.value = 0;
      const smallConvolver = ctx.createConvolver();
      const hallConvolver = ctx.createConvolver();
      const smallImpulse = buildReverbImpulse(ctx, 0.72, 2.3, true);
      const hallImpulse = buildReverbImpulse(ctx, 2.15, 1.9, true);
      smallConvolver.buffer = smallImpulse;
      hallConvolver.buffer = hallImpulse;

      // 4th-Order Sub-Bass (105Hz) + Mid-Side Vocal Suppressor / Zero-Clip Vocal Booster
      const vocalBusIn = ctx.createGain();
      vocalBusIn.gain.value = 1;
      const vcSplit = ctx.createChannelSplitter(2);
      const vcMerge = ctx.createChannelMerger(2);
      const vcLToMid = ctx.createGain(); vcLToMid.gain.value = 0.5;
      const vcRToMid = ctx.createGain(); vcRToMid.gain.value = 0.5;
      const vcLToSide = ctx.createGain(); vcLToSide.gain.value = 0.5;
      const vcRToSide = ctx.createGain(); vcRToSide.gain.value = -0.5;
      const vcMidBus = ctx.createGain(); vcMidBus.gain.value = 1;
      const vcSideBus = ctx.createGain(); vcSideBus.gain.value = 1;
      const vcMidVocalDirect = ctx.createGain(); vcMidVocalDirect.gain.value = 1;
      const vcMidLowLp1 = ctx.createBiquadFilter(); vcMidLowLp1.type = 'lowpass'; vcMidLowLp1.frequency.value = 105; vcMidLowLp1.Q.value = 0.7071;
      const vcMidLowLp2 = ctx.createBiquadFilter(); vcMidLowLp2.type = 'lowpass'; vcMidLowLp2.frequency.value = 105; vcMidLowLp2.Q.value = 0.7071;
      const vcMidLowPreserve = ctx.createGain(); vcMidLowPreserve.gain.value = 0;
      const vcMidVocalBoostEq = ctx.createBiquadFilter(); vcMidVocalBoostEq.type = 'peaking'; vcMidVocalBoostEq.frequency.value = 1850; vcMidVocalBoostEq.Q.value = 0.65; vcMidVocalBoostEq.gain.value = 0;
      const vcMidOut = ctx.createGain(); vcMidOut.gain.value = 1;
      const vcSideVocalNotch = ctx.createBiquadFilter(); vcSideVocalNotch.type = 'peaking'; vcSideVocalNotch.frequency.value = 1550; vcSideVocalNotch.Q.value = 0.52; vcSideVocalNotch.gain.value = 0;
      const vcSidePreserve = ctx.createGain(); vcSidePreserve.gain.value = 1;
      const vcSideInvert = ctx.createGain(); vcSideInvert.gain.value = -1;
      const vcTrimGain = ctx.createGain(); vcTrimGain.gain.value = 1;

      const vcSoftShaper = ctx.createWaveShaper();
      {
        const n = 4096, curve = new Float32Array(n), knee = 0.72, ceiling = 0.94, span = ceiling - knee;
        for (let i = 0; i < n; i += 1) {
          const x = (i * 2) / (n - 1) - 1;
          const ax = Math.abs(x);
          curve[i] = ax <= knee ? x : (x < 0 ? -1 : 1) * (knee + span * Math.tanh((ax - knee) / span));
        }
        vcSoftShaper.curve = curve;
        vcSoftShaper.oversample = '2x';
      }

      // Transparent peak safety limiter only (do NOT squash boosted EQ bands at -10dB!)
      const compressor = ctx.createDynamicsCompressor();
      compressor.threshold.value = -1.5;
      compressor.knee.value = 3.0;
      compressor.ratio.value = 12.0;
      compressor.attack.value = 0.003;
      compressor.release.value = 0.08;

      merger.connect(dryGain);
      dryGain.connect(vocalBusIn);
      hrtfWet.connect(vocalBusIn);
      merger.connect(smallConvolver);
      smallConvolver.connect(smallWetGain);
      smallWetGain.connect(vocalBusIn);
      merger.connect(hallConvolver);
      hallConvolver.connect(hallWetGain);
      hallWetGain.connect(vocalBusIn);
      vocalBusIn.connect(vcSplit);
      vcSplit.connect(vcLToMid, 0); vcSplit.connect(vcRToMid, 1);
      vcSplit.connect(vcLToSide, 0); vcSplit.connect(vcRToSide, 1);
      vcLToMid.connect(vcMidBus); vcRToMid.connect(vcMidBus);
      vcLToSide.connect(vcSideBus); vcRToSide.connect(vcSideBus);
      vcMidBus.connect(vcMidVocalDirect); vcMidVocalDirect.connect(vcMidVocalBoostEq); vcMidVocalBoostEq.connect(vcMidOut);
      vcMidBus.connect(vcMidLowLp1); vcMidLowLp1.connect(vcMidLowLp2); vcMidLowLp2.connect(vcMidLowPreserve); vcMidLowPreserve.connect(vcMidOut);
      vcSideBus.connect(vcSideVocalNotch); vcSideVocalNotch.connect(vcSidePreserve); vcSidePreserve.connect(vcSideInvert);
      vcMidOut.connect(vcMerge, 0, 0); vcSidePreserve.connect(vcMerge, 0, 0);
      vcMidOut.connect(vcMerge, 0, 1); vcSideInvert.connect(vcMerge, 0, 1);
      vcMerge.connect(vcTrimGain);
      vcTrimGain.connect(compressor);
      compressor.connect(vcSoftShaper);
      vcSoftShaper.connect(fxOutGain);
      fxOutGain.connect(masterOutBus);
      if (window.LxMineSoundfieldAudio && typeof window.LxMineSoundfieldAudio.attachMasterGraph === 'function') {
        window.LxMineSoundfieldAudio.attachMasterGraph(ctx, masterOutBus);
      } else {
        masterOutBus.connect(ctx.destination);
      }

      audioFxGraph = {
        ctx, filters, fxHeadroomGain, dryGain, smallWetGain, hallWetGain, bypassGain, fxOutGain,
        smallConvolver, hallConvolver, smallImpulse, hallImpulse, masterOutBus,
        lDirect, rDirect, lToRCross, rToLCross, haasGainL, haasGainR, hrtfWet,
        deckALowShelf, deckAFilter, deckBLowShelf, outroAnalyser,
        vcMidVocalDirect, vcMidLowPreserve, vcMidVocalBoostEq, vcSideVocalNotch, vcSidePreserve, vcTrimGain,
      };
      if (ctx.state !== 'running') {
        try { ctx.resume().catch(() => {}); } catch (_) {}
      }
      updateAudioFxBypass(audioFxGraph, ctx.currentTime);
      // If currently loaded with an external non-CORS stream (or loaded before crossOrigin="anonymous"),
      // cleanly reload through our same-origin /api/audio proxy so Chromium WebAudio outputs real PCM
      // instead of silent zeroes while currentTime keeps advancing.
      const rawExternalSrc = (S.playbackUrl && /^https?:\/\//i.test(S.playbackUrl))
        ? S.playbackUrl
        : ((audio.src && /^https?:\/\//i.test(audio.src) && !audio.src.startsWith(location.origin)) ? audio.src : '');
      const needsCorsReload = Boolean(
        rawExternalSrc &&
        (!audio.src.startsWith(location.origin) || !audio.dataset || audio.dataset.fxCorsReady !== '1')
      );
      if (needsCorsReload) {
        if (!S.playbackUrl) S.playbackUrl = rawExternalSrc;
        const curTime = Number.isFinite(audio.currentTime) && audio.currentTime > 0 ? audio.currentTime : (Math.max(0, Number(S.position) || 0) / 1000);
        const wasPlaying = Boolean(!audio.paused || S.playing || S.playRequested);
        const reloadToken = S.resolveToken;
        const reloadSong = S.current;
        cancelPlayPauseFade(false);
        try { audio.pause(); } catch (_) {}
        audio.crossOrigin = 'anonymous';
        if (audio.dataset) audio.dataset.fxCorsReady = '1';
        if (curTime > 0.25) {
          pendingStartSeekMs = curTime * 1000;
          pendingStartSeekToken = reloadToken;
          seekGuardTarget = curTime * 1000;
          seekGuardUntil = Date.now() + 7000;
        }
        const proxiedUrl = location.origin + '/api/audio?url=' + encodeURIComponent(S.playbackUrl) + '&_fx=1';
        let handled = false;
        const cleanupReload = () => {
          audio.removeEventListener('loadedmetadata', onMeta);
          audio.removeEventListener('canplay', onReady);
          audio.removeEventListener('error', onErr);
        };
        const startAfterReload = async () => {
          if (handled) return;
          handled = true;
          cleanupReload();
          if (reloadToken !== S.resolveToken) return;
          if (curTime > 0.25) applyPendingStartSeek();
          if (audio.seeking) {
            await new Promise(resolve => {
              let done = false;
              const fin = () => { if (done) return; done = true; clearTimeout(t); audio.removeEventListener('seeked', fin); audio.removeEventListener('canplay', fin); resolve(); };
              const t = setTimeout(fin, 2600);
              audio.addEventListener('seeked', fin, { once: true });
              audio.addEventListener('canplay', fin, { once: true });
            });
          }
          if (reloadToken !== S.resolveToken) return;
          if (ctx.state !== 'running') {
            await Promise.race([ctx.resume().catch(() => {}), new Promise(r => setTimeout(r, 350))]);
          }
          if (wasPlaying && reloadToken === S.resolveToken) {
            S.playRequested = true;
            resumeWithFade(false).catch(() => {});
          }
        };
        const onMeta = () => {
          if (curTime > 0.25) applyPendingStartSeek();
          if (audio.readyState >= 3) void startAfterReload();
        };
        const onReady = () => { void startAfterReload(); };
        const onErr = () => {
          if (handled) return;
          handled = true;
          cleanupReload();
          if (reloadToken !== S.resolveToken || !reloadSong) return;
          void playSong(reloadSong, S.queue, {
            startMs: curTime * 1000,
            autoPlay: wasPlaying,
            forceResolve: true,
            preserveQueue: true,
            preserveRoam: Boolean(S.roamMode),
            keepFeedId: true,
          });
        };
        audio.addEventListener('loadedmetadata', onMeta);
        audio.addEventListener('canplay', onReady);
        audio.addEventListener('error', onErr);
        audio.src = proxiedUrl;
        try { audio.load(); } catch (_) {}
      }
      // If deck B was previously loaded with a non-proxied external URL before audioFxGraph existed, invalidate it so it reloads via /api/audio (preventing CORS silent-zeroes).
      if (audioB && audioB.src && /^https?:\/\//i.test(audioB.src) && !audioB.src.startsWith(location.origin)) {
        autoMixPreloadKey = '';
        autoMixPreloadRetryAt = 0;
        autoMixPreloadedReady = false;
        try { audioB.pause(); audioB.removeAttribute('src'); audioB.load(); } catch (_) {}
      }
      return audioFxGraph;
    } catch (_) {
      return null;
    }
  }
  function audioFxSummary(cfg) {
    const raw = cfg || S.audioFx || {};
    const c = window.LxMineAudioFx ? window.LxMineAudioFx.normalizeConfig(raw) : raw;
    const spMode = raw.spatialMode || 'off';
    const hasSpatialAudio = spMode === 'hrtf' || spMode === 'system';
    if (!c.active && !hasSpatialAudio) return '原声（关闭）';
    const parts = [c.preset === 'off' ? '原声' : (c.shortLabel || c.label || '自定义')];
    if (c.spatial) parts.push('3D 环绕');
    if (spMode === 'hrtf') parts.push('空间音频 HRTF');
    else if (spMode === 'system') parts.push('空间音频直通');
    if (c.reverb === 'hall') parts.push('音乐厅');
    else if (c.reverb === 'small') parts.push('室内混响');
    return parts.join(' · ');
  }
  function updateAudioFxBypass(g, now) {
    if (!g || !g.bypassGain || !g.fxOutGain) return;
    const raw = S.audioFx || {};
    const norm = window.LxMineAudioFx ? window.LxMineAudioFx.normalizeConfig(raw) : raw;
    const spMode = ['off', 'hrtf', 'system'].includes(raw.spatialMode) ? raw.spatialMode : 'off';
    const fxActive = Boolean(norm.active || spMode !== 'off');
    const earActive = Boolean(S.earMonitor && S.earMonitor.mode !== 'off');
    const vocalMix = earActive ? Math.max(0, Math.min(1.5, earNum(S.earMonitor.vocalVolume, 1))) : 1;
    const vocalActive = earActive && Math.abs(vocalMix - 1) > 0.02;
    const useFxChain = fxActive || vocalActive;
    const t = now != null ? now : g.ctx.currentTime;
    // Bit-transparent dry bypass when FX & vocal suppression are off: zero compressor/waveshaper coloration!
    setAudioParamSmooth(g.ctx, g.bypassGain.gain, useFxChain ? 0 : 1, t, 0.015);
    setAudioParamSmooth(g.ctx, g.fxOutGain.gain, useFxChain ? 1 : 0, t, 0.015);
    if (g.masterOutBus) setAudioParamSmooth(g.ctx, g.masterOutBus.gain, 1, t, 0.015);
  }
  function applyAudioFx(nextConfig, persist = true) {
    const incoming = Object.assign({}, S.audioFx || {}, nextConfig || {});
    const norm = window.LxMineAudioFx
      ? window.LxMineAudioFx.normalizeConfig(incoming)
      : Object.assign({ preset: 'off', bands: [0,0,0,0,0], customBands: [0,0,0,0,0], spatial: false, reverb: 'none', active: false }, incoming);
    const spMode = ['off', 'hrtf', 'system'].includes(incoming.spatialMode) ? incoming.spatialMode : 'off';
    norm.spatialMode = spMode;
    norm.active = norm.active || spMode !== 'off';
    S.audioFx = norm;
    if (norm.spatial || spMode !== 'off') {
      ++hwSpatialGeneration;
      if (getRawQualityPrefs().hw === 'spatial') {
        switchQuality('flac', '', 'hw');
        if (S.currentView?.name === 'settings-playback') renderPlaybackSettings();
      }
    }
    if (persist) saveStore();
    const earActive = S.earMonitor && S.earMonitor.mode !== 'off';
    if (!norm.active && !earActive && !audioFxGraph) return;
    const g = ensureAudioFxGraph();
    if (!g) return;
    if (g.ctx.state !== 'running') g.ctx.resume().catch(() => {});
    const now = g.ctx.currentTime;
    const bands = norm.bands || [0, 0, 0, 0, 0];
    const bassBoost = norm.preset !== 'off' && Number.isFinite(Number(norm.bassBoost)) ? Number(norm.bassBoost) : 0;
    let maxPosDb = 0;
    g.filters.forEach((f, idx) => {
      const rawBand = Number(bands[idx]);
      const base = norm.preset !== 'off' && Number.isFinite(rawBand) ? rawBand : 0;
      const lifted = idx === 0 ? (base + bassBoost * 0.35) : (base * 1.15);
      const db = Math.max(-14, Math.min(14, lifted));
      if (db > maxPosDb) maxPosDb = db;
      setAudioParamSmooth(g.ctx, f.gain, db, now, 0.025);
    });
    if (g.fxHeadroomGain) {
      const trimDb = Math.min(3.6, maxPosDb * 0.30);
      setAudioParamSmooth(g.ctx, g.fxHeadroomGain.gain, Math.pow(10, -trimDb / 20), now, 0.025);
    }
    // True Mid-Side Stereo Widening + Asymmetric Haas Cross-Delay for unmistakable 3D Surround!
    const surroundOn = !!norm.spatial;
    const hrtfOn = spMode === 'hrtf';
    const width = surroundOn ? 1.72 : (spMode === 'system' ? 1.18 : 1.0);
    const dirGain = (1 + width) * 0.5;
    const crossGain = (1 - width) * 0.5;
    setAudioParamSmooth(g.ctx, g.lDirect.gain, dirGain, now, 0.03);
    setAudioParamSmooth(g.ctx, g.rDirect.gain, dirGain, now, 0.03);
    setAudioParamSmooth(g.ctx, g.lToRCross.gain, crossGain, now, 0.03);
    setAudioParamSmooth(g.ctx, g.rToLCross.gain, crossGain, now, 0.03);
    setAudioParamSmooth(g.ctx, g.haasGainL.gain, surroundOn ? -0.34 : 0, now, 0.03);
    setAudioParamSmooth(g.ctx, g.haasGainR.gain, surroundOn ? 0.34 : 0, now, 0.03);
    // HRTF Binaural Spatial Audio blend
    setAudioParamSmooth(g.ctx, g.hrtfWet.gain, hrtfOn ? 0.85 : 0, now, 0.04);
    const revMode = norm.reverb !== 'none' ? norm.reverb : (surroundOn ? 'small' : 'none');
    const wet = norm.reverb === 'hall' ? 0.44 : norm.reverb === 'small' ? 0.24 : (surroundOn ? 0.14 : 0);
    // Dual pre-built convolver crossfade: zero live ConvolverNode.buffer swaps = zero dropouts!
    setAudioParamSmooth(g.ctx, g.smallWetGain.gain, revMode === 'small' ? wet : 0, now, 0.04);
    setAudioParamSmooth(g.ctx, g.hallWetGain.gain, revMode === 'hall' ? wet : 0, now, 0.04);
    const baseDry = hrtfOn ? 0.35 : (1 - wet * 0.22);
    setAudioParamSmooth(g.ctx, g.dryGain.gain, baseDry, now, 0.04);
    const vocalMix = earActive ? Math.max(0, Math.min(1.5, earNum(S.earMonitor.vocalVolume, 1))) : 1;
    applyVocalSuppressorGains(g, vocalMix, now);
    updateAudioFxBypass(g, now);
  }
  function applyVocalSuppressorGains(g, vocalMix, now) {
    if (!g || !g.vcMidVocalDirect) return;
    const v = Math.max(0, Math.min(1.5, earNum(vocalMix, 1)));
    const suppress = Math.max(0, 1 - Math.min(1, v));
    const boost = Math.max(0, (v - 1.0) * 2.0);
    const midDirect = v <= 1.0 ? (v * v) : 1.0;
    const lowKeep = suppress * (1 + suppress * 0.12);
    const midBoostDb = boost * 5.2;
    const sideNotchDb = suppress > 0 ? (-7.5 * suppress) : (-2.2 * boost);
    const sideGain = suppress > 0 ? (1.0 + suppress * 0.42) : (1.0 - boost * 0.34);
    const trim = 1.0 / (1.0 + boost * 0.24);
    const t = now != null ? now : g.ctx.currentTime;
    setAudioParamSmooth(g.ctx, g.vcMidVocalDirect.gain, midDirect, t, 0.025);
    setAudioParamSmooth(g.ctx, g.vcMidLowPreserve.gain, lowKeep, t, 0.025);
    setAudioParamSmooth(g.ctx, g.vcMidVocalBoostEq.gain, midBoostDb, t, 0.025);
    setAudioParamSmooth(g.ctx, g.vcSideVocalNotch.gain, sideNotchDb, t, 0.025);
    setAudioParamSmooth(g.ctx, g.vcSidePreserve.gain, sideGain, t, 0.025);
    if (g.vcTrimGain) setAudioParamSmooth(g.ctx, g.vcTrimGain.gain, trim, t, 0.025);
  }

  /* ---------------- Ear-Monitor / 耳返低延迟引擎 (#19) ---------------- */
  function earNum(v, fallback = 1) {
    const n = Number(v);
    return Number.isFinite(n) ? n : fallback;
  }
  function earMicPreampGain(micVol) {
    const v = Math.max(0, Math.min(1.5, earNum(micVol, 1)));
    if (v <= 0.001) return 0;
    // Balanced studio preamp (+7.2dB at 100%, +11.6dB at 150%) to avoid amplifying mic noise floor into clipping.
    return Math.pow(v, 1.15) * 2.3;
  }
  function buildEarImpulse(ctx, seconds, decay, earlyDensity, brightness) {
    const rate = ctx.sampleRate || 48000;
    const length = Math.max(1, Math.floor(rate * seconds));
    const buffer = ctx.createBuffer(2, length, rate);
    for (let ch = 0; ch < 2; ch += 1) {
      const data = buffer.getChannelData(ch);
      let seed = ch === 0 ? 0x243f6a88 : 0x85a308d3;
      let lp = 0;
      const lpCoef = Math.max(0.08, Math.min(0.95, brightness));
      const preSamples = Math.floor(rate * (ch === 0 ? 0.006 : 0.011));
      for (let i = 0; i < length; i += 1) {
        if (i < preSamples) { data[i] = 0; continue; }
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
        const white = (seed / 2147483648) - 1;
        lp = lp + lpCoef * (white - lp);
        const t = (i - preSamples) / Math.max(1, length - preSamples);
        const env = Math.pow(1 - t, decay) * (1 + earlyDensity * Math.exp(-t * 14));
        data[i] = lp * env;
      }
    }
    return buffer;
  }
  const EAR_MONITOR_MODES = [
    ['off', '关闭', '关闭实时耳返监听'],
    ['original', '原生', '纯净低延迟干声直通，零混响清晰还原'],
    ['ktv', 'KTV', '高亮人声激励 + 立体声节奏回声与包厢混响'],
    ['theater', '剧场', '温暖厚实木质剧场中低频反射与空间感'],
    ['concert', '音乐厅', '宽广恢弘交响厅堂长混响与空气光泽']
  ];
  let earMonitorRuntime = null;
  function updateEarMonitorButton() {
    const btn = $('#ear-monitor-btn');
    if (!btn) return;
    const on = !!(S.earMonitor && S.earMonitor.mode !== 'off');
    btn.classList.toggle('active', on);
    btn.setAttribute('aria-pressed', String(on));
    const modeLabel = (EAR_MONITOR_MODES.find(m => m[0] === (S.earMonitor?.mode || 'off')) || [])[1] || '关闭';
    btn.title = on ? ('耳返：' + modeLabel) : '耳返监听';
  }
  function stopEarMonitor() {
    if (earMonitorRuntime) {
      try { earMonitorRuntime.stream?.getTracks?.().forEach(t => t.stop()); } catch (_) {}
      try { earMonitorRuntime.ctx?.close?.(); } catch (_) {}
      earMonitorRuntime = null;
    }
    if (audioFxGraph) {
      applyVocalSuppressorGains(audioFxGraph, 1, audioFxGraph.ctx.currentTime);
      updateAudioFxBypass(audioFxGraph, audioFxGraph.ctx.currentTime);
    }
    if (audio && Number.isFinite(S.volume)) {
      try { audio.volume = Math.max(0, Math.min(1, S.volume)); } catch (_) {}
    }
    updateEarMonitorButton();
  }
  function applyEarMonitorParams() {
    const cfg = S.earMonitor || { mode: 'off', micVolume: 1, vocalVolume: 1 };
    const vGain = cfg.mode === 'off' ? 1 : Math.max(0, Math.min(1.5, earNum(cfg.vocalVolume, 1)));
    const needVocalDsp = cfg.mode !== 'off' && Math.abs(vGain - 1) > 0.02;
    const g = audioFxGraph || (needVocalDsp ? ensureAudioFxGraph() : null);
    if (g && g.vcMidVocalDirect) {
      if (g.ctx && g.ctx.state === 'suspended' && S.playing) {
        g.ctx.resume().catch(() => {});
      }
      applyVocalSuppressorGains(g, vGain, g.ctx.currentTime);
      updateAudioFxBypass(g, g.ctx.currentTime);
    }
    if (audio && !S.autoMixActive && Number.isFinite(S.volume)) {
      try { audio.volume = Math.max(0, Math.min(1, S.volume)); } catch (_) {}
    }
    if (!earMonitorRuntime) return;
    const {
      ctx, preampGain, eqLow, eqMid, eqAir, dryGain, wetGain, preDelay, wetLp,
      convolver, echoFbL, echoFbR, echoWetGain, masterGain, impulses
    } = earMonitorRuntime;
    if (ctx.state === 'suspended') ctx.resume().catch(() => {});
    const now = ctx.currentTime;
    const micVol = Math.max(0, Math.min(1.5, earNum(cfg.micVolume, 1)));
    preampGain.gain.setTargetAtTime(earMicPreampGain(micVol), now, 0.02);
    masterGain.gain.setTargetAtTime(micVol <= 0.001 ? 0 : 1.0, now, 0.02);
    if (cfg.mode === 'original') {
      eqLow.gain.setTargetAtTime(0.0, now, 0.03);
      eqMid.gain.setTargetAtTime(1.8, now, 0.03);
      eqAir.gain.setTargetAtTime(1.4, now, 0.03);
      dryGain.gain.setTargetAtTime(1.0, now, 0.03);
      wetGain.gain.setTargetAtTime(0.0, now, 0.03);
      echoWetGain.gain.setTargetAtTime(0.0, now, 0.03);
      echoFbL.gain.setTargetAtTime(0.0, now, 0.03);
      echoFbR.gain.setTargetAtTime(0.0, now, 0.03);
    } else if (cfg.mode === 'ktv') {
      if (earMonitorRuntime.activeImpulse !== 'ktv') {
        convolver.buffer = impulses.ktv;
        earMonitorRuntime.activeImpulse = 'ktv';
      }
      eqLow.gain.setTargetAtTime(-1.5, now, 0.03);
      eqMid.gain.setTargetAtTime(5.2, now, 0.03);
      eqAir.gain.setTargetAtTime(4.8, now, 0.03);
      preDelay.delayTime.setTargetAtTime(0.012, now, 0.03);
      wetLp.frequency.setTargetAtTime(8600, now, 0.03);
      dryGain.gain.setTargetAtTime(0.88, now, 0.03);
      wetGain.gain.setTargetAtTime(0.85, now, 0.03);
      echoWetGain.gain.setTargetAtTime(0.72, now, 0.03);
      echoFbL.gain.setTargetAtTime(0.42, now, 0.03);
      echoFbR.gain.setTargetAtTime(0.38, now, 0.03);
    } else if (cfg.mode === 'theater') {
      if (earMonitorRuntime.activeImpulse !== 'theater') {
        convolver.buffer = impulses.theater;
        earMonitorRuntime.activeImpulse = 'theater';
      }
      eqLow.gain.setTargetAtTime(5.2, now, 0.03);
      eqMid.gain.setTargetAtTime(1.2, now, 0.03);
      eqAir.gain.setTargetAtTime(-2.2, now, 0.03);
      preDelay.delayTime.setTargetAtTime(0.028, now, 0.03);
      wetLp.frequency.setTargetAtTime(3200, now, 0.03);
      dryGain.gain.setTargetAtTime(0.74, now, 0.03);
      wetGain.gain.setTargetAtTime(1.30, now, 0.03);
      echoWetGain.gain.setTargetAtTime(0.22, now, 0.03);
      echoFbL.gain.setTargetAtTime(0.18, now, 0.03);
      echoFbR.gain.setTargetAtTime(0.15, now, 0.03);
    } else if (cfg.mode === 'concert') {
      if (earMonitorRuntime.activeImpulse !== 'concert') {
        convolver.buffer = impulses.concert;
        earMonitorRuntime.activeImpulse = 'concert';
      }
      eqLow.gain.setTargetAtTime(1.6, now, 0.03);
      eqMid.gain.setTargetAtTime(2.0, now, 0.03);
      eqAir.gain.setTargetAtTime(5.5, now, 0.03);
      preDelay.delayTime.setTargetAtTime(0.046, now, 0.03);
      wetLp.frequency.setTargetAtTime(11500, now, 0.03);
      dryGain.gain.setTargetAtTime(0.58, now, 0.03);
      wetGain.gain.setTargetAtTime(1.85, now, 0.03);
      echoWetGain.gain.setTargetAtTime(0.26, now, 0.03);
      echoFbL.gain.setTargetAtTime(0.30, now, 0.03);
      echoFbR.gain.setTargetAtTime(0.28, now, 0.03);
    }
  }
  let earMonitorErrorText = '';
  let earMonitorNeedsSystemSettings = false;
  let earMonitorSelectedDeviceId = '';
  async function setEarMonitorMode(mode, opts = {}) {
    S.earMonitor = Object.assign({ mode: 'off', micVolume: 1, vocalVolume: 1 }, S.earMonitor || {}, { mode });
    saveStore();
    earMonitorErrorText = '';
    earMonitorNeedsSystemSettings = false;
    if (mode === 'off') {
      stopEarMonitor();
      return true;
    }
    if (opts.restart && earMonitorRuntime) {
      stopEarMonitor();
    }
    if (!earMonitorRuntime) {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        earMonitorErrorText = '当前运行环境不支持麦克风采集接口';
        notify(earMonitorErrorText);
        S.earMonitor.mode = 'off'; saveStore(); updateEarMonitorButton();
        return false;
      }
      if (window.desktopWindow && typeof window.desktopWindow.requestEarMonitorMicPermission === 'function') {
        try {
          const perm = await window.desktopWindow.requestEarMonitorMicPermission();
          if (!perm || perm.granted !== true) {
            earMonitorErrorText = '未授予麦克风权限，无法开启耳返监听';
            notify(earMonitorErrorText);
            S.earMonitor.mode = 'off'; saveStore(); updateEarMonitorButton();
            return false;
          }
        } catch (_) {}
      }
      try {
        const devConstraint = earMonitorSelectedDeviceId ? { deviceId: { exact: earMonitorSelectedDeviceId } } : {};
        const attempts = [
          { audio: Object.assign({ echoCancellation: false, noiseSuppression: true, autoGainControl: false, channelCount: 1 }, devConstraint) },
          { audio: Object.assign({ echoCancellation: false, noiseSuppression: true, autoGainControl: false }, devConstraint) },
          { audio: Object.keys(devConstraint).length ? devConstraint : true },
          { audio: true },
        ];
        let stream = null;
        let lastErr = null;
        for (const constraints of attempts) {
          try {
            stream = await navigator.mediaDevices.getUserMedia(constraints);
            if (stream) break;
          } catch (e) {
            lastErr = e;
            if (e && (e.name === 'NotAllowedError' || e.name === 'PermissionDeniedError')) break;
          }
        }
        if (!stream) throw lastErr || new Error('MIC_STREAM_FAILED');
        const Ctx = window.AudioContext || window.webkitAudioContext;
        const ctx = new Ctx({ latencyHint: 'interactive' });
        if (ctx.state === 'suspended') {
          try { await ctx.resume(); } catch (_) {}
        }
        const source = ctx.createMediaStreamSource(stream);
        const hp = ctx.createBiquadFilter(); hp.type = 'highpass'; hp.frequency.value = 110; hp.Q.value = 0.7071;
        const micLp = ctx.createBiquadFilter(); micLp.type = 'lowpass'; micLp.frequency.value = 9200; micLp.Q.value = 0.7071;
        const preampGain = ctx.createGain(); preampGain.gain.value = earMicPreampGain(S.earMonitor.micVolume);
        const analyser = ctx.createAnalyser(); analyser.fftSize = 256; analyser.smoothingTimeConstant = 0.65;
        const eqLow = ctx.createBiquadFilter(); eqLow.type = 'peaking'; eqLow.frequency.value = 240; eqLow.Q.value = 0.9; eqLow.gain.value = 0;
        const eqMid = ctx.createBiquadFilter(); eqMid.type = 'peaking'; eqMid.frequency.value = 3100; eqMid.Q.value = 1.05; eqMid.gain.value = 1.8;
        const eqAir = ctx.createBiquadFilter(); eqAir.type = 'peaking'; eqAir.frequency.value = 6500; eqAir.Q.value = 0.9; eqAir.gain.value = 1.2;

        const sumBus = ctx.createGain(); sumBus.gain.value = 1.0;
        const dryGain = ctx.createGain(); dryGain.gain.value = 1.0;

        // Tailored reverb branch with pre-delay and wet tone shaping
        const preDelay = ctx.createDelay(0.12); preDelay.delayTime.value = 0.015;
        const convolver = ctx.createConvolver();
        convolver.normalize = true;
        const impulses = {
          ktv: buildEarImpulse(ctx, 1.15, 2.0, 0.85, 0.72),
          theater: buildEarImpulse(ctx, 2.15, 1.65, 0.75, 0.36),
          concert: buildEarImpulse(ctx, 3.60, 1.42, 0.45, 0.84),
        };
        convolver.buffer = impulses.ktv;
        const wetLp = ctx.createBiquadFilter(); wetLp.type = 'lowpass'; wetLp.frequency.value = 6800;
        const wetGain = ctx.createGain(); wetGain.gain.value = 0.0;

        // Stereo ping-pong feedback slap-back echo branch (unmistakable KTV / Hall presence)
        const echoDelayL = ctx.createDelay(0.5); echoDelayL.delayTime.value = 0.125;
        const echoDelayR = ctx.createDelay(0.5); echoDelayR.delayTime.value = 0.175;
        const echoFbL = ctx.createGain(); echoFbL.gain.value = 0;
        const echoFbR = ctx.createGain(); echoFbR.gain.value = 0;
        const echoLpL = ctx.createBiquadFilter(); echoLpL.type = 'lowpass'; echoLpL.frequency.value = 4600;
        const echoLpR = ctx.createBiquadFilter(); echoLpR.type = 'lowpass'; echoLpR.frequency.value = 4600;
        const echoMerger = ctx.createChannelMerger(2);
        const echoWetGain = ctx.createGain(); echoWetGain.gain.value = 0;

        const limiter = ctx.createDynamicsCompressor();
        limiter.threshold.value = -8;
        limiter.knee.value = 12;
        limiter.ratio.value = 12;
        limiter.attack.value = 0.002;
        limiter.release.value = 0.08;
        const earShaper = ctx.createWaveShaper();
        {
          const n = 4096, curve = new Float32Array(n), knee = 0.72, ceiling = 0.94, span = ceiling - knee;
          for (let i = 0; i < n; i += 1) {
            const x = (i * 2) / (n - 1) - 1;
            const ax = Math.abs(x);
            curve[i] = ax <= knee ? x : (x < 0 ? -1 : 1) * (knee + span * Math.tanh((ax - knee) / span));
          }
          earShaper.curve = curve;
          earShaper.oversample = '2x';
        }
        const masterGain = ctx.createGain(); masterGain.gain.value = 1;

        source.connect(hp);
        hp.connect(micLp);
        micLp.connect(preampGain);
        preampGain.connect(analyser);
        preampGain.connect(eqLow);
        eqLow.connect(eqMid);
        eqMid.connect(eqAir);

        // Dry
        eqAir.connect(dryGain);
        dryGain.connect(sumBus);

        // Reverb
        eqAir.connect(preDelay);
        preDelay.connect(convolver);
        convolver.connect(wetLp);
        wetLp.connect(wetGain);
        wetGain.connect(sumBus);

        // Stereo Ping-Pong Slap Echo
        eqAir.connect(echoDelayL);
        echoDelayL.connect(echoLpL);
        echoLpL.connect(echoMerger, 0, 0);
        echoLpL.connect(echoFbL);
        echoFbL.connect(echoDelayR);

        eqAir.connect(echoDelayR);
        echoDelayR.connect(echoLpR);
        echoLpR.connect(echoMerger, 0, 1);
        echoLpR.connect(echoFbR);
        echoFbR.connect(echoDelayL);

        echoMerger.connect(echoWetGain);
        echoWetGain.connect(sumBus);

        sumBus.connect(limiter);
        limiter.connect(earShaper);
        earShaper.connect(masterGain);
        masterGain.connect(ctx.destination);

        earMonitorRuntime = {
          stream, ctx, preampGain, analyser, eqLow, eqMid, eqAir, dryGain, wetGain,
          preDelay, wetLp, convolver, echoFbL, echoFbR, echoWetGain, masterGain, impulses,
          activeImpulse: 'ktv'
        };
      } catch (err) {
        const name = String(err && err.name || '');
        if (name === 'NotAllowedError' || name === 'PermissionDeniedError' || name === 'SecurityError') {
          earMonitorErrorText = '系统麦克风权限未开启，请在 Windows 隐私设置中允许桌面应用访问麦克风';
          earMonitorNeedsSystemSettings = true;
        } else if (name === 'NotFoundError' || name === 'DevicesNotFoundError') {
          earMonitorErrorText = '未检测到可用麦克风设备，请确认耳机麦克风已正确连接并设为输入设备';
        } else if (name === 'NotReadableError' || name === 'TrackStartError') {
          earMonitorErrorText = '麦克风正被其他程序独占使用，请关闭占用麦克风的应用后重试';
        } else {
          earMonitorErrorText = '耳返启动失败：' + (err && err.message ? err.message : '请检查麦克风与耳机连接');
        }
        notify(earMonitorErrorText, 3600);
        S.earMonitor.mode = 'off'; saveStore(); updateEarMonitorButton();
        return false;
      }
    }
    ensureAudioFxGraph();
    applyEarMonitorParams();
    updateEarMonitorButton();
    return true;
  }
  function openEarMonitorSheet() {
    const backdrop = modal(null);
    backdrop.classList.add('sheet-backdrop');
    const box = h('div', 'modal glass sheet');
    const head = h('div', 'sheet-sticky-head');
    const titleWrap = h('div', 'sheet-title-wrap');
    const title = h('h2', '', '耳返监听'); title.style.margin = '0';
    titleWrap.append(title, h('span', 'beta-pill', 'Beta'));
    const doneBtn = h('button', 'pill-btn', '完成'); doneBtn.type = 'button';
    doneBtn.onclick = () => closeModal(backdrop);
    head.append(titleWrap, doneBtn);
    box.appendChild(head);
    const body = h('div', 'sheet-scroll-body');
    box.appendChild(body);
    let inputDevices = [];
    let meterFill = null;
    let meterRaf = 0;
    const meterBuf = new Uint8Array(128);
    const tickMeter = () => {
      if (!backdrop.isConnected) { meterRaf = 0; return; }
      if (meterFill && earMonitorRuntime && earMonitorRuntime.analyser) {
        earMonitorRuntime.analyser.getByteTimeDomainData(meterBuf);
        let sumSq = 0;
        for (let i = 0; i < meterBuf.length; i += 1) {
          const d = (meterBuf[i] - 128) / 128;
          sumSq += d * d;
        }
        const rms = Math.sqrt(sumSq / meterBuf.length);
        const pct = Math.max(0, Math.min(100, Math.round(rms * 240)));
        meterFill.style.width = pct + '%';
      } else if (meterFill) {
        meterFill.style.width = '0%';
      }
      meterRaf = requestAnimationFrame(tickMeter);
    };
    const loadInputs = async () => {
      try {
        if (!navigator.mediaDevices?.enumerateDevices) return;
        const list = await navigator.mediaDevices.enumerateDevices();
        inputDevices = list.filter(d => d && d.kind === 'audioinput' && d.deviceId);
        draw();
      } catch (_) {}
    };
    const draw = () => {
      body.replaceChildren();
      meterFill = null;
      const cfg = S.earMonitor || { mode: 'off', micVolume: 1, vocalVolume: 1 };
      const curMeta = EAR_MONITOR_MODES.find(m => m[0] === cfg.mode) || EAR_MONITOR_MODES[0];
      const tip = h('p', 'muted', curMeta[2] + '（建议佩戴有线或低延迟耳机以防啸叫）');
      tip.style.margin = '0 0 8px';
      body.appendChild(tip);
      if (earMonitorErrorText) {
        const errBox = h('div', 'more-sheet-panel');
        errBox.style.marginBottom = '10px';
        errBox.style.border = '1px solid rgba(255,107,118,.38)';
        const errP = h('p', '', earMonitorErrorText);
        errP.style.margin = '0'; errP.style.fontSize = '12.5px'; errP.style.color = '#ff8a93';
        errBox.appendChild(errP);
        if (earMonitorNeedsSystemSettings && window.desktopWindow?.openSystemMicSettings) {
          const openBtn = h('button', 'pill-btn accent', '打开 Windows 麦克风权限设置');
          openBtn.type = 'button';
          openBtn.onclick = () => window.desktopWindow.openSystemMicSettings();
          errBox.appendChild(openBtn);
        }
        body.appendChild(errBox);
      }
      const grid = h('div', 'ear-mode-grid');
      EAR_MONITOR_MODES.forEach(([id, label]) => {
        const btn = h('button', 'ear-mode-chip' + (cfg.mode === id ? ' active' : ''), label);
        btn.type = 'button';
        btn.onclick = async () => { await setEarMonitorMode(id); draw(); await loadInputs(); };
        grid.appendChild(btn);
      });
      body.appendChild(grid);

      const panel = h('div', 'more-sheet-panel');
      if (cfg.mode !== 'off') {
        const meterRow = h('div', 'fx-eq-row');
        meterRow.appendChild(h('span', 'fx-eq-label', '收音电平'));
        const track = h('div', '');
        track.style.cssText = 'flex:1;height:6px;border-radius:999px;background:rgba(255,255,255,.12);overflow:hidden;';
        meterFill = h('div', '');
        meterFill.style.cssText = 'width:0%;height:100%;border-radius:999px;background:linear-gradient(90deg,#34d399,#64d2ff,#fbbf24);transition:width 40ms linear;';
        track.appendChild(meterFill);
        meterRow.appendChild(track);
        panel.appendChild(meterRow);
      }
      if (inputDevices.length > 1) {
        const devRow = h('div', 'fx-inline-row');
        devRow.appendChild(h('span', 'fx-eq-label', '输入源'));
        const sel = document.createElement('select');
        sel.style.cssText = 'flex:1;height:32px;border-radius:10px;border:1px solid rgba(255,255,255,.16);background:rgba(255,255,255,.08);color:var(--text);padding:0 8px;font-size:12px;';
        const defOpt = document.createElement('option'); defOpt.value = ''; defOpt.textContent = '系统默认麦克风';
        sel.appendChild(defOpt);
        inputDevices.forEach((d, idx) => {
          const opt = document.createElement('option');
          opt.value = d.deviceId;
          opt.textContent = d.label || ('麦克风设备 ' + (idx + 1));
          sel.appendChild(opt);
        });
        sel.value = earMonitorSelectedDeviceId;
        sel.onchange = async () => {
          earMonitorSelectedDeviceId = sel.value;
          if (S.earMonitor && S.earMonitor.mode !== 'off') {
            await setEarMonitorMode(S.earMonitor.mode, { restart: true });
            draw();
          }
        };
        devRow.appendChild(sel);
        panel.appendChild(devRow);
      }
      const micRow = h('div', 'fx-eq-row');
      micRow.appendChild(h('span', 'fx-eq-label', '麦克风'));
      const micSlider = h('input'); micSlider.type = 'range'; micSlider.min = '0'; micSlider.max = '150'; micSlider.step = '1';
      micSlider.value = String(Math.round(Math.max(0, Math.min(1.5, earNum(cfg.micVolume, 1))) * 100));
      const micVal = h('span', 'fx-eq-val', micSlider.value + '%');
      const micReset = makeSliderResetBtn('麦克风音量', () => {
        S.earMonitor.micVolume = 1;
        micSlider.value = '100';
        micVal.textContent = '100%';
        micReset.classList.remove('modified');
        applyEarMonitorParams();
        saveStore();
      }, Number(micSlider.value) !== 100);
      micSlider.oninput = () => {
        const pct = Math.round(Number(micSlider.value) || 0);
        S.earMonitor.micVolume = pct / 100;
        micVal.textContent = pct + '%';
        micReset.classList.toggle('modified', pct !== 100);
        applyEarMonitorParams();
      };
      micSlider.onchange = () => saveStore();
      micRow.append(micSlider, micVal, micReset);

      const vocRow = h('div', 'fx-eq-row');
      vocRow.appendChild(h('span', 'fx-eq-label', '原唱人声'));
      const vocSlider = h('input'); vocSlider.type = 'range'; vocSlider.min = '0'; vocSlider.max = '150'; vocSlider.step = '1';
      vocSlider.value = String(Math.round(Math.max(0, Math.min(1.5, earNum(cfg.vocalVolume, 1))) * 100));
      const vocVal = h('span', 'fx-eq-val', vocSlider.value + '%');
      const vocReset = makeSliderResetBtn('原唱人声', () => {
        S.earMonitor.vocalVolume = 1;
        vocSlider.value = '100';
        vocVal.textContent = '100%';
        vocReset.classList.remove('modified');
        applyEarMonitorParams();
        saveStore();
      }, Number(vocSlider.value) !== 100);
      vocSlider.oninput = () => {
        const pct = Math.round(Number(vocSlider.value) || 0);
        S.earMonitor.vocalVolume = pct / 100;
        vocVal.textContent = pct + '%';
        vocReset.classList.toggle('modified', pct !== 100);
        if (S.earMonitor.mode !== 'off') ensureAudioFxGraph();
        applyEarMonitorParams();
      };
      vocSlider.onchange = () => saveStore();
      vocRow.append(vocSlider, vocVal, vocReset);
      const vocHint = h('p', 'muted', '调低可抑制歌曲中心原唱人声，同时保留低频鼓点与立体声伴奏。');
      vocHint.style.cssText = 'margin:2px 0 0;font-size:11px;opacity:.76;';

      panel.append(micRow, vocRow, vocHint);
      body.appendChild(panel);
    };
    draw();
    void loadInputs();
    backdrop.appendChild(box);
    meterRaf = requestAnimationFrame(tickMeter);
  }

  let autoMixPreloadKey = '';
  let autoMixPreloadToken = 0;
  let autoMixPreloadState = 'idle'; // 'idle' | 'resolving' | 'loading' | 'ready' | 'failed'
  let autoMixPreloadStartedAt = 0;
  let autoMixPreloadRetryAt = 0;
  let autoMixPreloadAttempts = 0;
  let autoMixPreloadCleanup = null;
  let autoMixPreloadTimer = 0;
  const autoMixFailedUrls = new Map();
  let autoMixTriggeredKey = '';
  let autoMixNextSong = null;
  let autoMixNextUrl = '';
  let autoMixNextSourceId = '';
  let autoMixNextSourceName = '';
  let autoMixNextQuality = '';
  let autoMixPreloadedReady = false;
  let autoMixPlanDurationMs = 0;
  let autoMixQuietSince = 0;
  let autoMixHandoffActive = false;
  const autoMixQuietBuf = new Uint8Array(256);
  let autoMixTimer = 0;
  function clearAutoMixPreloadListeners() {
    if (autoMixPreloadTimer) { clearTimeout(autoMixPreloadTimer); autoMixPreloadTimer = 0; }
    if (typeof autoMixPreloadCleanup === 'function') {
      try { autoMixPreloadCleanup(); } catch (_) {}
      autoMixPreloadCleanup = null;
    }
  }
  const autoMixNextLyricsCache = new Map();
  const autoMixNextLyricsPending = new Set();
  function prefetchNextLyricsForAutoMix(next) {
    if (!next || !next.name) return;
    const key = identity(next);
    if (autoMixNextLyricsCache.has(key) || autoMixNextLyricsPending.has(key)) return;
    if (next.localUrl || next.source === 'local' || next.provider === 'local') return;
    if (!window.lxMusic || typeof window.lxMusic.songAssets !== 'function') return;
    autoMixNextLyricsPending.add(key);
    window.lxMusic.songAssets(next)
      .then(payload => {
        autoMixNextLyricsPending.delete(key);
        const raw = payload && (payload.lyric || payload.lxlyric || payload.yrc || '') || '';
        const parsed = raw ? parseLrc(raw) : [];
        autoMixNextLyricsCache.set(key, parsed);
        if (autoMixNextLyricsCache.size > 24) {
          const oldest = autoMixNextLyricsCache.keys().next().value;
          if (oldest != null) autoMixNextLyricsCache.delete(oldest);
        }
        const curNext = peekNextQueueSong();
        if (S.autoMixEnabled && !S.autoMixActive && curNext && identity(curNext) === key) {
          refreshAutoMixPlan();
        }
      })
      .catch(() => {
        autoMixNextLyricsPending.delete(key);
      });
  }
  function resetAutoMixBassFilters() {
    try { if (audio && audio.playbackRate !== 1) audio.playbackRate = 1; } catch (_) {}
    try { if (audioB && audioB.playbackRate !== 1) audioB.playbackRate = 1; } catch (_) {}
    if (!audioFxGraph || !audioFxGraph.deckALowShelf || !audioFxGraph.deckBLowShelf) return;
    const now = audioFxGraph.ctx.currentTime;
    audioFxGraph.deckALowShelf.gain.setTargetAtTime(0, now, 0.04);
    audioFxGraph.deckBLowShelf.gain.setTargetAtTime(0, now, 0.04);
    if (audioFxGraph.deckAFilter) {
      audioFxGraph.deckAFilter.type = 'lowpass';
      audioFxGraph.deckAFilter.frequency.setTargetAtTime(20000, now, 0.04);
      audioFxGraph.deckAFilter.Q.setTargetAtTime(0.7, now, 0.04);
    }
  }
  function peekNextQueueSong() {
    if (!S.current || !Array.isArray(S.queue) || S.queue.length <= 1 || S.mode === '单曲循环') return null;
    const curKey = identity(S.current);
    const upNextIdx = resolveUpNextIndex();
    if (upNextIdx >= 0) {
      const cand = S.queue[upNextIdx];
      if (cand && identity(cand) !== curKey) {
        nextShuffleKey = identity(cand);
        return cand;
      }
    }
    if (S.mode === '顺序播放' && S.queueIndex >= S.queue.length - 1) return null;
    if (S.mode === '随机播放') {
      const nextIdx = peekShuffleNextIndex(curKey);
      const picked = nextIdx >= 0 ? S.queue[nextIdx] : null;
      if (picked && identity(picked) !== curKey) {
        nextShuffleKey = identity(picked);
        return picked;
      }
      return null;
    }
    nextShuffleKey = '';
    const nextIdx = (S.queueIndex + 1) % S.queue.length;
    const cand = S.queue[nextIdx];
    return cand && identity(cand) !== curKey ? cand : null;
  }
  /** 仅中止正在进行的淡入淡出混音，保留已缓冲完成的下一首音轨，避免暂停/拖动进度条后过渡永久失效。 */
  function cancelActiveCrossfade() {
    if (!S.autoMixActive && !autoMixTimer) return;
    clearInterval(autoMixTimer);
    autoMixTimer = 0;
    S.autoMixActive = false;
    autoMixQuietSince = 0;
    resetAutoMixBassFilters();
    clearAutoMixPreloadListeners();
    if (audioB) {
      try { audioB.pause(); audioB.removeAttribute('src'); audioB.load(); } catch (_) {}
    }
    autoMixPreloadToken += 1;
    autoMixPreloadState = 'idle';
    autoMixPreloadedReady = false;
    autoMixPreloadKey = '';
    autoMixPreloadRetryAt = 0;
    autoMixPreloadAttempts = 0;
    audio.volume = S.volume;
  }
  function cancelAutoMix() {
    clearInterval(autoMixTimer);
    autoMixTimer = 0;
    clearAutoMixPreloadListeners();
    S.autoMixActive = false;
    autoMixPreloadToken += 1;
    autoMixPreloadState = 'idle';
    autoMixPreloadStartedAt = 0;
    autoMixPreloadKey = '';
    autoMixPreloadRetryAt = 0;
    autoMixPreloadAttempts = 0;
    autoMixHandoffActive = false;
    autoMixTriggeredKey = '';
    autoMixNextSong = null;
    autoMixNextUrl = '';
    autoMixPreloadedReady = false;
    autoMixQuietSince = 0;
    resetAutoMixBassFilters();
    if (audioB) {
      try { audioB.pause(); audioB.removeAttribute('src'); audioB.load(); } catch (_) {}
    }
    audio.volume = S.volume;
  }
  /** 主动式、防竞态、支持失败切源重试的下一首副轨预加载引擎：
   *  - 切歌、换歌单、切播放模式、开启开关后立即预热，不再苦等最后 40 秒；
   *  - 同首下一曲已在副轨就绪时直接复用，绝不重复打断；
   *  - 副轨解码/网络失败或 12s 超时自动记入坏链并强制重新跨源解析重试。 */
  async function ensureAutoMixPreload(forceRetry = false) {
    if (!S.autoMixEnabled || !audioB || S.autoMixActive || autoMixHandoffActive || S.sleepMode === 'song' || S.sleepPendingStop) return;
    const cur = S.current;
    const next = peekNextQueueSong();
    if (!cur || !next) return;
    const curKey = identity(cur);
    const nextKey = identity(next);
    const pairKey = curKey + '->' + nextKey;
    const now = Date.now();
    // 若副轨已经为同一首下一曲就绪（且在 WebAudio 已启用时走同源代理），直接复用！
    if (autoMixPreloadedReady && autoMixNextSong && identity(autoMixNextSong) === nextKey && audioB.readyState >= 2) {
      const corsBad = Boolean(audioFxGraph && audioB.src && /^https?:\/\//i.test(audioB.src) && !audioB.src.startsWith(location.origin));
      if (!corsBad) {
        autoMixPreloadKey = pairKey;
        autoMixPreloadState = 'ready';
        return;
      }
    }
    // 同组合正在解析或缓冲中，且未超过 12s 卡死阈值，绝不中途打断！
    if (!forceRetry && autoMixPreloadKey === pairKey && (autoMixPreloadState === 'resolving' || autoMixPreloadState === 'loading')) {
      if (now - autoMixPreloadStartedAt < 12000) return;
    }
    // 冷却期内暂不重试（最多 3 次自动退避重试，避免死循环）
    if (!forceRetry && autoMixPreloadKey === pairKey && autoMixPreloadState === 'failed' && now < autoMixPreloadRetryAt) {
      return;
    }
    if (autoMixPreloadKey !== pairKey) {
      autoMixPreloadAttempts = 0;
    }
    if (autoMixPreloadAttempts >= 3 && !forceRetry) return;
    const attempt = autoMixPreloadAttempts;
    autoMixPreloadAttempts += 1;
    const token = ++autoMixPreloadToken;
    clearAutoMixPreloadListeners();
    autoMixPreloadKey = pairKey;
    autoMixPreloadState = 'resolving';
    autoMixPreloadStartedAt = now;
    autoMixPreloadedReady = false;
    autoMixNextSong = next;
    const badUrls = autoMixFailedUrls.get(nextKey) || [];
    try {
      const resolveOpts = attempt > 0
        ? { forceResolve: true, raceAll: true, preferCrossPlatform: attempt >= 2, excludeUrls: badUrls.slice() }
        : { raceAll: true, excludeUrls: badUrls.slice() };
      const resolved = await resolveWithFallback(next, resolveOpts);
      if (token !== autoMixPreloadToken || !S.autoMixEnabled || !S.current || identity(S.current) !== curKey) return;
      const nextUrl = typeof resolved === 'string' ? resolved : (resolved && resolved.url);
      if (!nextUrl) {
        autoMixPreloadState = 'failed';
        autoMixPreloadRetryAt = Date.now() + 3000;
        return;
      }
      autoMixNextUrl = nextUrl;
      autoMixNextSourceId = (resolved && typeof resolved === 'object' && resolved.sourceId) ? String(resolved.sourceId) : '';
      autoMixNextSourceName = (resolved && typeof resolved === 'object' && resolved.sourceName) ? String(resolved.sourceName) : '';
      autoMixNextQuality = (resolved && typeof resolved === 'object' && (resolved.level || resolved.actualQuality || resolved.type))
        ? String(resolved.level || resolved.actualQuality || resolved.type)
        : '';
      autoMixPreloadState = 'loading';
      autoMixPreloadStartedAt = Date.now();
      try { audioB.pause(); } catch (_) {}
      audioB.preload = 'auto';
      setDeckSource(audioB, nextUrl);
      audioB.volume = 0.001;
      let settled = false;
      const cleanup = () => {
        audioB.removeEventListener('loadeddata', onReady);
        audioB.removeEventListener('canplay', onReady);
        audioB.removeEventListener('canplaythrough', onReady);
        audioB.removeEventListener('error', onErr);
      };
      const markReady = () => {
        if (settled || token !== autoMixPreloadToken) return;
        const isOnlineNext = next && !next.localUrl && next.source !== 'local' && next.provider !== 'local';
        const actualNextMs = Number.isFinite(audioB.duration) ? audioB.duration * 1000 : 0;
        const metaNextMs = durationOf(next);
        if (isOnlineNext && metaNextMs >= 45000 && actualNextMs > 3000) {
          const isWrongNext = Math.abs(actualNextMs - metaNextMs) > 8000;
          const isShortNext = actualNextMs <= 72000 && actualNextMs < metaNextMs * 0.58;
          if (isWrongNext || isShortNext) {
            onErr();
            return;
          }
        }
        settled = true;
        clearAutoMixPreloadListeners();
        const plan = S.currentAutoMixPlan;
        if (plan && plan.nextEntryMs > 200 && Number.isFinite(audioB.duration)) {
          try { audioB.currentTime = Math.min(plan.nextEntryMs / 1000, Math.max(0, audioB.duration - 2)); } catch (_) {}
        }
        autoMixPreloadedReady = true;
        autoMixPreloadState = 'ready';
        autoMixPreloadRetryAt = 0;
        // 如果当前播放进度已经进入混音区间（如用户刚拖到末尾），就绪瞬间立刻补触发！
        if (S.playing && !S.autoMixActive && S.current && identity(S.current) === curKey) {
          void tickAutoMix(S.position, S.duration);
        }
      };
      const onReady = () => markReady();
      const onErr = () => {
        if (settled || token !== autoMixPreloadToken) return;
        settled = true;
        clearAutoMixPreloadListeners();
        if (nextUrl && !badUrls.includes(nextUrl)) {
          badUrls.push(nextUrl);
          autoMixFailedUrls.set(nextKey, badUrls.slice(-4));
        }
        autoMixPreloadedReady = false;
        autoMixPreloadState = 'failed';
        autoMixPreloadRetryAt = Date.now() + 2500;
        if (autoMixPreloadAttempts < 3) {
          autoMixPreloadTimer = setTimeout(() => {
            if (token === autoMixPreloadToken && S.autoMixEnabled) void ensureAutoMixPreload(true);
          }, 1200);
        }
      };
      autoMixPreloadCleanup = cleanup;
      audioB.addEventListener('loadeddata', onReady);
      audioB.addEventListener('canplay', onReady);
      audioB.addEventListener('canplaythrough', onReady);
      audioB.addEventListener('error', onErr);
      autoMixPreloadTimer = setTimeout(() => {
        if (!settled && token === autoMixPreloadToken) {
          if (audioB.readyState >= 2) markReady();
          else onErr();
        }
      }, 11000);
      audioB.load();
      if (audioB.readyState >= 2) markReady();
    } catch (_) {
      if (token !== autoMixPreloadToken) return;
      autoMixPreloadedReady = false;
      autoMixPreloadState = 'failed';
      autoMixPreloadRetryAt = Date.now() + 3000;
    }
  }
  function refreshAutoMixPlan() {
    if (!S.autoMixEnabled || !window.LxAutoMix) {
      S.currentAutoMixPlan = null;
      S.autoMixPreview = '';
      autoMixPlanDurationMs = 0;
      return;
    }
    const cur = S.current;
    const next = peekNextQueueSong();
    if (!cur || !next) {
      S.currentAutoMixPlan = null;
      S.autoMixPreview = next ? '' : '队列末尾无下一首';
      autoMixPlanDurationMs = 0;
      return;
    }
    const nextKey = identity(next);
    const curKey = identity(cur);
    const pairKey = curKey + '->' + nextKey;
    // 队列/歌单切换导致下一曲变更时，立即清理旧曲目的触发锁与失效预载
    if (autoMixTriggeredKey && autoMixTriggeredKey !== pairKey) autoMixTriggeredKey = '';
    if (autoMixNextSong && identity(autoMixNextSong) !== nextKey && !S.autoMixActive && !autoMixHandoffActive) {
      clearAutoMixPreloadListeners();
      autoMixPreloadToken += 1;
      autoMixPreloadState = 'idle';
      autoMixPreloadKey = '';
      autoMixPreloadRetryAt = 0;
      autoMixPreloadAttempts = 0;
      autoMixPreloadedReady = false;
      autoMixNextSong = null;
      autoMixNextUrl = '';
      try { audioB.pause(); audioB.removeAttribute('src'); audioB.load(); } catch (_) {}
    }
    const realAudioMs = Number.isFinite(audio.duration) && audio.duration > 15 ? Math.round(audio.duration * 1000) : 0;
    const effDur = realAudioMs || (S.duration > 15000 ? S.duration : 0) || durationOf(cur);
    autoMixPlanDurationMs = effDur;
    const cachedNextLyrics = autoMixNextLyricsCache.get(nextKey) || [];
    if (!autoMixNextLyricsCache.has(nextKey)) {
      prefetchNextLyricsForAutoMix(next);
    }
    const plan = window.LxAutoMix.planAutoMix(
      Object.assign({}, cur, { durationMs: effDur, lyricLines: S.lyrics }),
      Object.assign({}, next, { lyricLines: cachedNextLyrics })
    );
    S.currentAutoMixPlan = plan && plan.enabled ? plan : null;
    S.autoMixPreview = plan && plan.enabled ? (plan.summary + ' → ' + (next.name || '')) : (plan?.summary || '');
    // 主动式提前预加载：一旦规划就绪且正在播放（或非解析中），立即后台预热副轨，绝不拖到最后 40 秒
    if (S.currentAutoMixPlan && !S.resolving && !S.autoMixActive && S.playing) {
      void ensureAutoMixPreload(false);
    }
  }
  async function tickAutoMix(posMs, durMs) {
    if (!S.autoMixEnabled || !S.playing || !audioB || S.sleepMode === 'song' || S.sleepPendingStop || S.autoMixActive) return;
    const cur = S.current;
    const next = peekNextQueueSong();
    if (!cur || !next) return;
    const realAudioMs = Number.isFinite(audio.duration) && audio.duration > 15 ? Math.round(audio.duration * 1000) : 0;
    const effDur = realAudioMs || (Number(durMs) > 15000 ? Number(durMs) : 0) || durationOf(cur);
    if ((!S.currentAutoMixPlan || Math.abs(effDur - autoMixPlanDurationMs) > 2500) && effDur > 22000) {
      refreshAutoMixPlan();
    }
    const plan = S.currentAutoMixPlan;
    if (!plan || !plan.enabled) return;
    const pairKey = identity(cur) + '->' + identity(next);
    // 播放满 2 秒起就主动保持下一首副轨已预加载（换歌单/拖进度/网络抖动均自动补齐）
    if (posMs >= 2000) {
      void ensureAutoMixPreload(false);
    }
    const remainingMs = Math.max(0, effDur - posMs);
    let quietOutroTrigger = false;
    const quietFloorMs = Math.max(Number(plan.vocalFinishMs || 0) + 2200, effDur * 0.72);
    if (autoMixPreloadedReady && remainingMs <= 14000 && remainingMs >= 2000 && posMs >= quietFloorMs && audioFxGraph && audioFxGraph.outroAnalyser) {
      audioFxGraph.outroAnalyser.getByteTimeDomainData(autoMixQuietBuf);
      let sumSq = 0;
      for (let i = 0; i < autoMixQuietBuf.length; i += 1) {
        const d = (autoMixQuietBuf[i] - 128) / 128;
        sumSq += d * d;
      }
      const rms = Math.sqrt(sumSq / autoMixQuietBuf.length);
      if (rms < 0.018) {
        if (!autoMixQuietSince) autoMixQuietSince = Date.now();
        else if (Date.now() - autoMixQuietSince >= 1100) quietOutroTrigger = true;
      } else {
        autoMixQuietSince = 0;
      }
    } else {
      autoMixQuietSince = 0;
    }
    const shouldMix = (posMs >= plan.mixStartMs || quietOutroTrigger) && remainingMs >= 1600;
    if (shouldMix && autoMixTriggeredKey !== pairKey && autoMixPreloadedReady && autoMixNextSong && identity(autoMixNextSong) === identity(next)) {
      // 防呆：如果 WebAudio 图已建且副轨是外部非同源链接，立即用同源代理重载而非静默放弃。
      if (audioFxGraph && audioB.src && /^https?:\/\//i.test(audioB.src) && !audioB.src.startsWith(location.origin)) {
        autoMixPreloadedReady = false;
        void ensureAutoMixPreload(true);
        return;
      }
      autoMixTriggeredKey = pairKey;
      S.autoMixActive = true;
      const targetSong = autoMixNextSong;
      const targetUrl = autoMixNextUrl;
      const plannedFade = Math.max(2000, Math.min(11000, Number(plan.crossfadeMs) || 7400));
      const fadeDur = Math.max(1800, Math.min(plannedFade, Math.max(1800, remainingMs - 250)));
      const strategy = plan.strategy || 'echo-wash-bridge';
      const filterSweep = plan.filterSweep || 'none';
      const useTempoMatch = Boolean(plan.tempoMatch && Number(plan.rateA) && Number(plan.rateB));
      const targetRateA = useTempoMatch ? Math.max(0.965, Math.min(1.035, Number(plan.rateA) || 1)) : 1;
      const targetRateB = useTempoMatch ? Math.max(0.965, Math.min(1.035, Number(plan.rateB) || 1)) : 1;
      const useBassSwap = Boolean(plan.bassSwap && audioFxGraph && audioFxGraph.deckALowShelf && audioFxGraph.deckBLowShelf);
      const useDeckAFilter = Boolean(filterSweep !== 'none' && audioFxGraph && audioFxGraph.deckAFilter);
      try {
        if (audioFxGraph && audioFxGraph.ctx.state === 'suspended') {
          await audioFxGraph.ctx.resume().catch(() => {});
        }
        // 零突兀弹入：副轨以极低底噪起步，完全由包络曲线自然浮现
        audioB.volume = Math.max(0.002, Math.min(0.01, S.volume * 0.005));
        if (useTempoMatch) {
          try { audio.preservesPitch = true; audioB.preservesPitch = true; audioB.playbackRate = targetRateB; } catch (_) {}
        }
        if (useBassSwap) {
          const now = audioFxGraph.ctx.currentTime;
          audioFxGraph.deckALowShelf.gain.setTargetAtTime(0, now, 0.03);
          audioFxGraph.deckBLowShelf.gain.setTargetAtTime(-8, now, 0.02);
        }
        if (useDeckAFilter) {
          const now = audioFxGraph.ctx.currentTime;
          if (filterSweep === 'lowpass-warm') {
            audioFxGraph.deckAFilter.type = 'lowpass';
            audioFxGraph.deckAFilter.frequency.setTargetAtTime(18500, now, 0.03);
            audioFxGraph.deckAFilter.Q.setTargetAtTime(0.75, now, 0.03);
          } else if (filterSweep === 'highpass-lift') {
            audioFxGraph.deckAFilter.type = 'highpass';
            audioFxGraph.deckAFilter.frequency.setTargetAtTime(24, now, 0.03);
            audioFxGraph.deckAFilter.Q.setTargetAtTime(0.75, now, 0.03);
          }
        }
        await audioB.play();
      } catch (_) {
        cancelAutoMix();
        autoMixPreloadRetryAt = Date.now() + 10000;
        return;
      }
      // 等待副轨真正出声（最多 3500ms），避免在线流短暂缓冲就误判取消过渡。
      const baseSec = Math.max(0, audioB.currentTime || 0);
      const waitStarted = Date.now();
      const waitDeadline = waitStarted + 3500;
      let deckAudible = false;
      while (S.autoMixActive && Date.now() < waitDeadline) {
        if (audioB.error || audioB.ended) break;
        const waited = Date.now() - waitStarted;
        if (!audioB.paused && audioB.readyState >= 2 && ((audioB.currentTime || 0) >= baseSec + 0.015 || waited >= 350)) {
          deckAudible = true;
          break;
        }
        await new Promise(resolve => setTimeout(resolve, 35));
      }
      if (!S.autoMixActive || !deckAudible) {
        cancelAutoMix();
        autoMixPreloadRetryAt = Date.now() + 10000;
        return;
      }
      const startedAt = Date.now();
      clearInterval(autoMixTimer);
      autoMixTimer = setInterval(() => {
        if (!S.autoMixActive) { clearInterval(autoMixTimer); return; }
        const mainEnded = audio.ended || audio.paused;
        const t = mainEnded ? 1 : Math.max(0, Math.min(1, (Date.now() - startedAt) / fadeDur));
        const gains = window.LxAutoMix.equalPowerGains(t, strategy);
        audio.volume = Math.max(0, Math.min(1, S.volume * gains.outGain));
        audioB.volume = Math.max(0, Math.min(1, S.volume * gains.inGain));
        if (useTempoMatch) {
          const rA = 1 + (targetRateA - 1) * Math.min(1, t / 0.65);
          const rB = t <= 0.45 ? targetRateB : (targetRateB + (1 - targetRateB) * ((t - 0.45) / 0.55));
          try { audio.playbackRate = rA; audioB.playbackRate = rB; } catch (_) {}
        }
        if (useBassSwap && audioFxGraph?.deckALowShelf && audioFxGraph?.deckBLowShelf) {
          const now = audioFxGraph.ctx.currentTime;
          const outBass = t <= 0.30 ? 0 : (t >= 0.72 ? -9.5 : -9.5 * ((t - 0.30) / 0.42));
          const inBass = t <= 0.30 ? -7.5 : (t >= 0.68 ? 0 : -7.5 * (1 - (t - 0.30) / 0.38));
          audioFxGraph.deckALowShelf.gain.setTargetAtTime(outBass, now, 0.035);
          audioFxGraph.deckBLowShelf.gain.setTargetAtTime(inBass, now, 0.035);
        }
        if (useDeckAFilter && audioFxGraph?.deckAFilter) {
          const now = audioFxGraph.ctx.currentTime;
          // 前 36% 保持旧歌尾奏完整清晰度，中后段再轻柔退远空间，绝不闷糊
          const sweepU = t <= 0.36 ? 0 : Math.min(1, (t - 0.36) / 0.64);
          if (filterSweep === 'lowpass-warm') {
            const freq = 19000 * Math.pow(4400 / 19000, sweepU);
            audioFxGraph.deckAFilter.frequency.setTargetAtTime(freq, now, 0.04);
          } else if (filterSweep === 'highpass-lift') {
            const freq = 24 * Math.pow(380 / 24, sweepU);
            audioFxGraph.deckAFilter.frequency.setTargetAtTime(freq, now, 0.04);
          }
        }
        if (t >= 1) {
          clearInterval(autoMixTimer);
          autoMixTimer = 0;
          resetAutoMixBassFilters();
          const resumeSec = Math.max(0, audioB.currentTime || 0);
          const committedKey = identity(targetSong);
          upNextKeys = upNextKeys.filter(k => k !== committedKey);
          const prevShuffleKey = S.current ? identity(S.current) : '';
          if (S.mode === '随机播放' && prevShuffleKey && prevShuffleKey !== committedKey && shuffleHistoryKeys[shuffleHistoryKeys.length - 1] !== prevShuffleKey) {
            shuffleHistoryKeys.push(prevShuffleKey);
            if (shuffleHistoryKeys.length > 500) shuffleHistoryKeys.splice(0, shuffleHistoryKeys.length - 500);
          }
          const nextIdx = S.queue.findIndex(item => identity(item) === committedKey);
          if (nextIdx >= 0) S.queueIndex = nextIdx;
          nextShuffleKey = '';
          markShufflePlayed(committedKey);
          S.current = targetSong;
          S.playbackUrl = targetUrl;
          S.previewRetryKey = '';
          S.previewRetryCount = 0;
          S.previewBadUrls = [];
          S.previewBadSourceIds = [];
          S.currentResolvedSourceId = autoMixNextSourceId || '';
          S.currentResolvedSourceName = autoMixNextSourceName || '';
          S.currentActualQuality = autoMixNextQuality || '';
          autoMixNextSourceId = '';
          autoMixNextSourceName = '';
          autoMixNextQuality = '';
          S.previewRecovering = false;
          S.duration = (Number.isFinite(audioB.duration) && audioB.duration > 5 ? Math.round(audioB.duration * 1000) : 0) || durationOf(targetSong);
          S.position = resumeSec * 1000;
          S.lyrics = []; S.lyricIndex = -1;
          S.currentAutoMixPlan = null;
          autoMixPreloadKey = '';
          autoMixPreloadState = 'idle';
          autoMixPreloadRetryAt = 0;
          autoMixPreloadAttempts = 0;
          autoMixPreloadedReady = false;
          autoMixTriggeredKey = '';
          autoMixQuietSince = 0;
          S.autoMixActive = false;
          autoMixHandoffActive = true;
          const token = ++S.resolveToken;
          setDeckSource(audio, targetUrl);
          S.loadedSongKey = committedKey;
          audio.volume = 0;
          let releasedB = false;
          let handoffRan = false;
          let handoffTimer = 0;
          const releaseB = (fallbackReplay = false) => {
            if (releasedB) return;
            releasedB = true;
            clearTimeout(handoffTimer);
            autoMixHandoffActive = false;
            audio.removeEventListener('playing', onAudioPlaying);
            audio.removeEventListener('loadedmetadata', handoff);
            audio.removeEventListener('canplay', handoff);
            audio.removeEventListener('error', onAudioError);
            const liveB = Math.max(resumeSec, audioB.currentTime || 0);
            try { audioB.pause(); audioB.removeAttribute('src'); audioB.load(); } catch (_) {}
            autoMixPreloadToken += 1;
            autoMixPreloadState = 'idle';
            autoMixPreloadKey = '';
            autoMixPreloadedReady = false;
            autoMixNextSong = null;
            autoMixNextUrl = '';
            if (fallbackReplay && token === S.resolveToken && S.playRequested) {
              audio.volume = S.volume;
              playSong(targetSong, S.queue, { startMs: Math.round(liveB * 1000), fromAutoAdvance: true, forceResolve: true });
              return;
            }
            audio.volume = S.volume;
            if (token === S.resolveToken && S.playRequested && audio.paused) {
              audio.play().catch(() => {
                if (token === S.resolveToken && S.playRequested) {
                  playSong(targetSong, S.queue, { startMs: Math.round(liveB * 1000), fromAutoAdvance: true, forceResolve: true });
                }
              });
            }
            refreshAutoMixPlan();
          };
          const onAudioPlaying = () => releaseB(false);
          const onAudioError = () => releaseB(true);
          const handoff = () => {
            if (handoffRan || releasedB || token !== S.resolveToken) return;
            handoffRan = true;
            audio.removeEventListener('loadedmetadata', handoff);
            audio.removeEventListener('canplay', handoff);
            const liveSec = Math.max(resumeSec, audioB.currentTime || 0);
            try { audio.currentTime = liveSec; } catch (_) {}
            audio.addEventListener('playing', onAudioPlaying, { once: true });
            audio.play().catch(() => releaseB(true));
          };
          audio.addEventListener('loadedmetadata', handoff);
          audio.addEventListener('canplay', handoff);
          audio.addEventListener('error', onAudioError, { once: true });
          handoffTimer = setTimeout(() => releaseB(audio.paused), 5000);
          audio.load();
          if (audio.readyState >= 1) handoff();
          setStageSong(targetSong);
          updateDock();
          renderDetailLyrics();
          pushStageMetadata();
          pushStageClock(true);
          loadLyrics(targetSong, token);
          refreshAutoMixPlan();
          S.recentlyPlayed = [Object.assign({}, targetSong), ...S.recentlyPlayed.filter(item => identity(item) !== identity(targetSong))];
          saveStore();
        }
      }, 35);
    }
  }

  let sleepTimerInterval = 0;
  let sleepFadeTimer = 0;
  function fadeOutAndPause(durationMs = 1400) {
    clearInterval(sleepFadeTimer);
    cancelAutoMix();
    if (audio.paused) { S.playRequested = false; return; }
    const startVol = audio.volume;
    const startedAt = Date.now();
    sleepFadeTimer = setInterval(() => {
      const t = Math.max(0, Math.min(1, (Date.now() - startedAt) / durationMs));
      audio.volume = Math.max(0, startVol * (1 - t));
      if (t >= 1) {
        clearInterval(sleepFadeTimer);
        sleepFadeTimer = 0;
        S.playRequested = false;
        audio.pause();
        audio.volume = S.volume;
      }
    }, 55);
  }
  function updateSleepRemainingLabel() {
    if (S.sleepMode === 'off') { S.sleepRemainingText = ''; return; }
    if (S.sleepMode === 'song' || S.sleepPendingStop) { S.sleepRemainingText = '播完本首后暂停'; return; }
    const leftSec = Math.max(0, Math.floor((S.sleepEndAt - Date.now()) / 1000));
    const m = Math.floor(leftSec / 60), s = leftSec % 60;
    S.sleepRemainingText = String(m).padStart(2, '0') + ':' + String(s).padStart(2, '0');
  }
  function clearSleepTimer(silent) {
    clearInterval(sleepTimerInterval);
    sleepTimerInterval = 0;
    S.sleepMode = 'off';
    S.sleepEndAt = 0;
    S.sleepPendingStop = false;
    S.sleepRemainingText = '';
    if (!silent) notify('已关闭定时关闭');
  }
  function setSleepTimer(modeId, minutes) {
    clearInterval(sleepTimerInterval);
    sleepTimerInterval = 0;
    S.sleepPendingStop = false;
    if (modeId === 'off') { clearSleepTimer(false); return; }
    if (modeId === 'song' || minutes < 0) {
      S.sleepMode = 'song';
      S.sleepEndAt = 0;
      S.sleepRemainingText = '播完本首后暂停';
      notify('定时关闭：播完本首后暂停');
      return;
    }
    const mins = Math.max(1, Math.min(480, Math.round(Number(minutes) || 30)));
    S.sleepMode = modeId;
    S.sleepEndAt = Date.now() + mins * 60000;
    updateSleepRemainingLabel();
    notify(`定时关闭：${mins} 分钟后停止播放`);
    sleepTimerInterval = setInterval(() => {
      if (S.sleepMode === 'off' || S.sleepMode === 'song') { clearInterval(sleepTimerInterval); return; }
      if (Date.now() >= S.sleepEndAt) {
        clearInterval(sleepTimerInterval);
        sleepTimerInterval = 0;
        if (S.sleepFinishSong && S.playing) {
          S.sleepPendingStop = true;
          S.sleepRemainingText = '播完本首后暂停';
          notify('倒计时结束，将播完当前歌曲后暂停');
        } else {
          clearSleepTimer(true);
          fadeOutAndPause(1400);
          notify('定时关闭已到，已暂停播放');
        }
        return;
      }
      updateSleepRemainingLabel();
      document.querySelectorAll('[data-sleep-live="1"]').forEach(node => {
        node.textContent = S.sleepRemainingText || '已开启';
      });
    }, 1000);
  }
  function isSongInUserLibrary(song) {
    if (!song) return false;
    if (song.source === 'local' || song.provider === 'local') return true;
    const key = identity(song);
    if (!key) return false;
    if (isFavorite(song)) return true;
    if ((S.localTracks || []).some(t => identity(t) === key)) return true;
    if ((S.downloads || []).some(d => d && d.state === 'complete' && (identity(d.song || d) === key || String(d.songId || '') === String(song.id || '')))) return true;
    if ((S.library || []).some(pl => Array.isArray(pl.tracks) && pl.tracks.some(t => identity(t) === key))) return true;
    if ((S.librarySampleTracks || []).some(t => identity(t) === key)) return true;
    return false;
  }
  const JUNK_TITLE_RE = /\b(?:dj|remix|sped\s*up|slowed|8d|ringtone|karaoke|instrumental|acapella)\b|(?:伴奏|铃声|片段|翻唱|变速|降调|升调|慢摇|串烧|喊麦|广场舞|抖音热播|热播版|吉他版|钢琴版|唢呐版|古筝版|女声版|男声版|童声版|烟嗓版|人声版|卡拉OK)/i;
  function normArtistToken(name) {
    return String(name || '').toLowerCase().replace(/[\s\-_·.,，。!?！？'"`()（）\[\]【】]+/g, '').trim();
  }
  function blockedArtistNormSet() {
    const out = new Set();
    for (const a of (S.blockedArtists || [])) {
      const n = normArtistToken(a);
      if (n) out.add(n);
    }
    return out;
  }
  function isArtistBlocked(singer, precomputedNorms) {
    const norms = precomputedNorms || blockedArtistNormSet();
    if (!norms.size || !singer) return false;
    for (const part of splitArtists(singer)) {
      const n = normArtistToken(part);
      if (n && norms.has(n)) return true;
    }
    const whole = normArtistToken(singer);
    return !!(whole && norms.has(whole));
  }
  function isSongHidden(song, dislikedSet, blockedNorms) {
    if (!song) return false;
    const dSet = dislikedSet || new Set(S.dislikedKeys || []);
    if (dSet.size) {
      const id = identity(song);
      if (id && dSet.has(id)) return true;
      const hk = songHabitKey(song);
      if (hk && dSet.has(hk)) return true;
    }
    return isArtistBlocked(song.artist || song.singer, blockedNorms);
  }
  function dislikedSongsCount() {
    const list = S.dislikedKeys || [];
    const byId = list.filter(k => String(k).includes(':')).length;
    const byCan = list.filter(k => String(k).includes('|')).length;
    return Math.max(byId, byCan);
  }
  function recordArtistHabit(singer, delta) {
    if (!singer || !delta) return;
    if (!S.artistHabits || typeof S.artistHabits !== 'object') S.artistHabits = {};
    const now = Date.now();
    for (const name of splitArtists(singer)) {
      const prev = S.artistHabits[name];
      const decay = prev && Number.isFinite(prev.t) ? Math.exp(-Math.max(0, now - prev.t) / (21 * 86400000)) : 1;
      const base = prev && Number.isFinite(prev.s) ? prev.s * decay : 0;
      const next = Math.max(-25, Math.min(60, Math.round((base + delta) * 100) / 100));
      S.artistHabits[name] = { s: next, t: now };
    }
    const entries = Object.entries(S.artistHabits);
    if (entries.length > 200) {
      entries.sort((a, b) => (Math.abs(b[1]?.s || 0) + (b[1]?.t || 0) / 1e13) - (Math.abs(a[1]?.s || 0) + (a[1]?.t || 0) / 1e13));
      S.artistHabits = Object.fromEntries(entries.slice(0, 160));
    }
  }
  function currentArtistHabitScores() {
    const out = {};
    if (!S.artistHabits || typeof S.artistHabits !== 'object') return out;
    const now = Date.now();
    for (const [artist, entry] of Object.entries(S.artistHabits)) {
      if (!entry || !Number.isFinite(entry.s)) continue;
      const decay = Number.isFinite(entry.t) ? Math.exp(-Math.max(0, now - entry.t) / (21 * 86400000)) : 1;
      const val = entry.s * decay;
      if (Math.abs(val) >= 0.08) out[artist] = Math.round(val * 100) / 100;
    }
    return out;
  }
  async function persistAutoMatchedSong(original, matched) {
    if (!original || !matched) return;
    const oldKey = identity(original);
    const nextSongObj = Object.assign({}, matched);
    if (!rawCoverOf(nextSongObj) && rawCoverOf(original)) {
      nextSongObj.cover = rawCoverOf(original);
      nextSongObj.coverUrl = rawCoverOf(original);
    }
    if (!nextSongObj.album && (original.album || original.albumName)) {
      nextSongObj.album = original.album || original.albumName;
    }
    if (S.current && identity(S.current) === oldKey) {
      S.matchedFromKey = oldKey;
      S.current = nextSongObj;
      S.loadedSongKey = identity(nextSongObj);
      if (!S.lyrics.length) {
        loadLyrics(nextSongObj, S.resolveToken, 0);
      }
    }
    let qTouched = false;
    if (Array.isArray(S.queue)) {
      S.queue.forEach((item, idx) => {
        if (identity(item) === oldKey) { S.queue[idx] = nextSongObj; qTouched = true; }
      });
    }
    if (qTouched) savePlayback();
    if (Array.isArray(S.recentlyPlayed) && S.recentlyPlayed.some(t => identity(t) === oldKey)) {
      S.recentlyPlayed = S.recentlyPlayed.map(t => identity(t) === oldKey ? nextSongObj : t);
      saveStore();
    }
    if (Array.isArray(S.favorites) && S.favorites.some(t => identity(t) === oldKey)) {
      S.favorites = S.favorites.map(t => identity(t) === oldKey ? nextSongObj : t);
      saveStore();
      await persistFavoritesToLibrary(true);
    }
    // 若当前打开的是自建/导入歌单且包含该曲，同步写回歌单，下次点击即刻可播
    if (S.currentView && S.currentView.name === 'playlist' && S.currentView.kind === 'builtin' && Array.isArray(S.currentView.tracks)) {
      const idx = S.currentView.tracks.findIndex(t => identity(t) === oldKey);
      if (idx >= 0) {
        S.currentView.tracks[idx] = nextSongObj;
        if (window.lxMusic && typeof window.lxMusic.replacePlaylistTrack === 'function') {
          await window.lxMusic.replacePlaylistTrack({ playlistId: S.currentView.id, index: idx, track: nextSongObj }).catch(() => {});
        } else if (window.desktopWindow?.replaceBuiltInPlaylistTracks) {
          await window.desktopWindow.replaceBuiltInPlaylistTracks(S.currentView.id, S.currentView.tracks).catch(() => {});
        }
      }
    }
    updateDock();
  }
  function purgeHiddenFromFeedsAndRecent() {
    const dislikedSet = new Set(S.dislikedKeys || []);
    const blockedNorms = blockedArtistNormSet();
    const keep = s => !isSongHidden(s, dislikedSet, blockedNorms);
    if (Array.isArray(S.recentlyPlayed)) {
      const nextRecent = S.recentlyPlayed.filter(keep);
      if (nextRecent.length !== S.recentlyPlayed.length) S.recentlyPlayed = nextRecent;
    }
    if (S.feed) {
      if (Array.isArray(S.feed.forYou)) S.feed.forYou = S.feed.forYou.filter(keep);
      if (Array.isArray(S.feed.newSongs)) S.feed.newSongs = S.feed.newSongs.filter(keep);
      if (Array.isArray(S.feed.dailySongs)) S.feed.dailySongs = S.feed.dailySongs.filter(keep);
      if (Array.isArray(S.feed.baseDailySongs)) S.feed.baseDailySongs = S.feed.baseDailySongs.filter(keep);
      if (Array.isArray(S.feed.topArtists)) S.feed.topArtists = S.feed.topArtists.filter(a => !blockedNorms.has(normArtistToken(a)));
      if (S.feed.daily && Array.isArray(S.feed.dailySongs)) {
        S.feed.daily.count = S.feed.dailySongs.length;
      }
    }
    if (S.currentView && S.currentView.name === 'playlist' && (S.currentView.id === 'daily-30' || S.currentView.kind === 'similar') && Array.isArray(S.currentView.tracks)) {
      S.currentView.tracks = S.currentView.tracks.filter(keep);
      S.currentView.count = S.currentView.tracks.length;
      renderCurrent();
    } else if (S.currentView && S.currentView.name === 'home') {
      renderHome();
    }
  }
  function dislikeSong(song) {
    if (!song) return;
    const key = identity(song);
    const hk = songHabitKey(song);
    const additions = [key, hk].filter(k => k && !(S.dislikedKeys || []).includes(k));
    if (additions.length) {
      S.dislikedKeys = [...additions, ...(S.dislikedKeys || [])].slice(0, 600);
    }
    recordArtistHabit(song.artist || song.singer, -2.5);
    saveStore();
    purgeHiddenFromFeedsAndRecent();
    if (Array.isArray(S.roamPool) && S.roamPool.length) {
      S.roamPool = S.roamPool.filter(s => identity(s) !== key && (!hk || songHabitKey(s) !== hk));
    }
    if (S.roamLastSong && (identity(S.roamLastSong) === key || (hk && songHabitKey(S.roamLastSong) === hk))) {
      S.roamLastSong = null; S.roamLastPositionMs = 0;
    }
    notify('已屏蔽「' + (song.name || '') + '」，将不再向你推荐');
    const isCurrent = S.current && (identity(S.current) === key || (hk && songHabitKey(S.current) === hk));
    if (isCurrent) {
      if (S.roamMode) {
        void advanceRoam(1, { skipHistory: true });
        return;
      }
      const nextQueue = S.queue.filter(s => identity(s) !== key && (!hk || songHabitKey(s) !== hk));
      if (nextQueue.length) {
        const nextIdx = Math.min(Math.max(0, S.queueIndex), nextQueue.length - 1);
        S.queue = nextQueue;
        S.queueIndex = nextIdx;
        playSong(nextQueue[nextIdx], nextQueue);
      } else {
        S.playRequested = false;
        audio.pause();
      }
    }
  }
  function dislikeCurrentSong() {
    if (!S.current) return;
    dislikeSong(S.current);
  }
  function clearDislikedSongs() {
    S.dislikedKeys = [];
    saveStore();
    notify('已清空不感兴趣屏蔽列表');
  }
  function requestBlockArtistForSong(song) {
    if (!song) return;
    const artists = splitArtists(song.artist || song.singer);
    if (!artists.length) { notify('当前歌曲没有可屏蔽的歌手信息'); return; }
    if (artists.length === 1) { blockArtist(artists[0]); return; }
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '选择要屏蔽的歌手'));
    box.appendChild(h('p', 'muted', '屏蔽后，首页推荐与随心听将不再出现该歌手的作品；可随时在设置中取消屏蔽。'));
    artists.forEach(artist => {
      const row = h('div', 'queue-row');
      const copy = h('div', 'copy'); copy.appendChild(h('strong', '', artist));
      const tag = h('span', 'muted', '屏蔽'); tag.style.color = '#ff7a7a'; tag.style.fontSize = '13px';
      row.append(copy, tag);
      row.onclick = () => { closeModal(backdrop); blockArtist(artist); };
      box.appendChild(row);
    });
    const actions = h('div', 'modal-actions');
    const cancel = h('button', 'btn', '取消'); cancel.type = 'button'; cancel.onclick = () => closeModal(backdrop);
    const allBtn = h('button', 'btn danger', '全部屏蔽'); allBtn.type = 'button';
    allBtn.onclick = () => { closeModal(backdrop); artists.forEach(a => blockArtist(a)); };
    actions.append(cancel, allBtn);
    box.appendChild(actions);
    backdrop.appendChild(box);
  }
  function blockArtist(artistName) {
    const clean = String(artistName || '').trim();
    const norm = normArtistToken(clean);
    if (!clean || !norm) return;
    if (!(S.blockedArtists || []).some(a => normArtistToken(a) === norm)) {
      S.blockedArtists = [clean, ...(S.blockedArtists || [])].slice(0, 200);
    }
    recordArtistHabit(clean, -6.0);
    saveStore();
    purgeHiddenFromFeedsAndRecent();
    const singleSet = new Set([norm]);
    if (Array.isArray(S.roamPool) && S.roamPool.length) {
      S.roamPool = S.roamPool.filter(s => !isArtistBlocked(s.artist || s.singer, singleSet));
    }
    if (S.roamLastSong && isArtistBlocked(S.roamLastSong.artist || S.roamLastSong.singer, singleSet)) {
      S.roamLastSong = null; S.roamLastPositionMs = 0;
    }
    if (S.current && isArtistBlocked(S.current.artist || S.current.singer, singleSet)) {
      if (S.roamMode) {
        notify('已屏蔽歌手「' + clean + '」，将不再向你推荐');
        void advanceRoam(1, { skipHistory: true });
        return;
      }
      const nextQueue = S.queue.filter(s => !isArtistBlocked(s.artist || s.singer, singleSet));
      if (nextQueue.length) {
        const nextIdx = Math.min(Math.max(0, S.queueIndex), nextQueue.length - 1);
        S.queue = nextQueue;
        S.queueIndex = nextIdx;
        playSong(nextQueue[nextIdx], nextQueue);
      } else {
        S.playRequested = false;
        audio.pause();
      }
    }
    notify('已屏蔽歌手「' + clean + '」，将不再向你推荐');
  }
  function unblockArtist(artistName) {
    const norm = normArtistToken(artistName);
    S.blockedArtists = (S.blockedArtists || []).filter(a => normArtistToken(a) !== norm);
    saveStore();
    notify('已取消屏蔽「' + artistName + '」');
  }
  function clearBlockedArtists() {
    S.blockedArtists = [];
    saveStore();
    notify('已清空屏蔽歌手列表');
  }
  function syncRoamUi() {
    const badge = $('#detail-roam-badge');
    if (badge) badge.classList.toggle('hidden', !S.roamMode);
    if (S.roamIpodMode) syncRoamIpodOverlay();
    if (S.currentView && S.currentView.name === 'roam' && !S.detailOpen && !isSearchVisible() && !S.commentsOpen) {
      renderRoam();
    }
  }
  function buildRoamSeedSongs() {
    const dislikedSet = new Set(S.dislikedKeys || []);
    const blockedSet = new Set((S.blockedArtists || []).map(normArtistToken).filter(Boolean));
    const out = [];
    const seen = new Set();
    const push = (song) => {
      if (!song || !song.name) return;
      if (song.source === 'local' || song.provider === 'local') return;
      if (isSongHidden(song, dislikedSet, blockedSet)) return;
      const k = songHabitKey(song) || identity(song);
      if (!k || seen.has(k)) return;
      seen.add(k);
      out.push(song);
    };
    // 1. 当前歌曲 + 最近真实听歌优先（实时响应当下听歌口味）
    if (S.current) push(S.current);
    (S.recentlyPlayed || []).slice(0, 4).forEach(push);
    // 2. 收藏按天 + 批次动态轮换采样，彻底告别每天固定前 6 首老收藏
    const favs = (S.favorites || []).filter(s => s && s.name && s.source !== 'local' && s.provider !== 'local' && !isSongHidden(s, dislikedSet, blockedSet));
    if (favs.length) {
      const daySlot = Math.floor(Date.now() / 86400000);
      const shift = Math.abs(daySlot * 3 + (S.roamBatchSeed || 0) * 5) % favs.length;
      for (let i = 0; i < Math.min(6, favs.length); i++) {
        push(favs[(shift + i * 2) % favs.length]);
      }
    }
    // 3. 补充其余最近播放与歌单曲目
    (S.recentlyPlayed || []).slice(4, 10).forEach(push);
    return out.slice(0, 12);
  }
  function roamFallbackSongs(excludeSet, dislikedSet, blockedSet) {
    const pool = [];
    const feed = S.feed || {};
    const add = (list, reason) => {
      for (const s of (list || [])) {
        if (!s || !s.name || isSongHidden(s, dislikedSet, blockedSet)) continue;
        const hk = songHabitKey(s) || identity(s);
        if (!hk || excludeSet.has(hk) || excludeSet.has(identity(s))) continue;
        pool.push(Object.assign({}, s, { recommendReason: s.recommendReason || reason }));
      }
    };
    add(feed.forYou, '猜你喜欢');
    add(feed.dailySongs, '每日推荐');
    add(feed.newSongs, '新歌探索');
    add(S.favorites, '常听收藏');
    return pool;
  }
  async function fetchRoamPool(resetSeen) {
    if (S.roamLoading) return;
    S.roamLoading = true;
    const token = ++S.roamToken;
    if (S.currentView?.name === 'roam') renderRoam();
    try {
      if (resetSeen) S.roamSeenKeys = S.current ? [songHabitKey(S.current) || identity(S.current)].filter(Boolean) : [];
      const dislikedSet = new Set(S.dislikedKeys || []);
      const blockedSet = new Set((S.blockedArtists || []).map(normArtistToken).filter(Boolean));
      const excludeSet = new Set([...loadLiveRecExclusions(false), ...(S.roamSeenKeys || [])]);
      for (const s of (S.roamPool || [])) {
        const hk = songHabitKey(s); const id = identity(s);
        if (hk) excludeSet.add(hk);
        if (id) excludeSet.add(id);
      }
      if (S.current) {
        const hk = songHabitKey(S.current); const id = identity(S.current);
        if (hk) excludeSet.add(hk);
        if (id) excludeSet.add(id);
      }
      const seeds = buildRoamSeedSongs();
      const liveBatchSeed = (++S.roamBatchSeed) + (Math.floor(Date.now() / 3600000) & 0xFFFF);
      let items = [];
      if (window.lxMusic && typeof window.lxMusic.roamBatch === 'function') {
        try {
          const res = await window.lxMusic.roamBatch({
            seeds,
            excludeKeys: Array.from(excludeSet).slice(0, 400),
            dislikedKeys: S.dislikedKeys || [],
            blockedArtists: S.blockedArtists || [],
            artistScores: currentArtistHabitScores(),
            batchSeed: liveBatchSeed,
            seedOffset: liveBatchSeed,
            limit: 20
          });
          if (res && Array.isArray(res.items)) items = res.items;
        } catch (_) {}
      }
      if (token !== S.roamToken) return;
      if (!items.length) items = roamFallbackSongs(excludeSet, dislikedSet, blockedSet);
      const clean = [];
      const localSeen = new Set(excludeSet);
      for (const raw of items) {
        if (!raw || !raw.name || isSongHidden(raw, dislikedSet, blockedSet)) continue;
        const hk = songHabitKey(raw); const id = identity(raw);
        if ((hk && localSeen.has(hk)) || (id && localSeen.has(id))) continue;
        if (hk) localSeen.add(hk);
        if (id) localSeen.add(id);
        const norm = Object.assign({}, raw, {
          source: raw.source || raw.lxSource || 'wy',
          lxSource: raw.lxSource || raw.source || 'wy',
          artist: raw.artist || raw.singer || '',
          singer: raw.singer || raw.artist || ''
        });
        const reason = raw.recommendReason || raw.recommendationReason || '';
        if (reason) S.roamReasonMap[identity(norm)] = reason;
        clean.push(norm);
      }
      if (clean.length) recordRoamSeenSongs(clean);
      if (clean.length) {
        S.roamPool = [...(S.roamPool || []), ...clean].slice(0, 60);
      }
    } finally {
      if (token === S.roamToken) S.roamLoading = false;
      if (S.currentView?.name === 'roam') renderRoam();
    }
  }
  function ensureRoamPool() {
    if (!S.roamMode || S.roamLoading) return;
    if ((S.roamPool || []).length < 8) void fetchRoamPool(false);
  }
  async function advanceRoam(step, opts) {
    const options = opts || {};
    if (step < 0) {
      if (!S.roamHistory || !S.roamHistory.length) {
        notify('已经是随心听第一首了');
        return;
      }
      const prev = S.roamHistory.pop();
      if (S.current) S.roamPool.unshift(S.current);
      await playSong(prev, [prev], { preserveRoam: true, fromAutoAdvance: Boolean(options.fromAutoAdvance) });
      syncRoamUi();
      return;
    }
    const dislikedSet = new Set(S.dislikedKeys || []);
    const blockedSet = new Set((S.blockedArtists || []).map(normArtistToken).filter(Boolean));
    const popValid = () => {
      while (S.roamPool && S.roamPool.length) {
        const cand = S.roamPool.shift();
        if (cand && !isSongHidden(cand, dislikedSet, blockedSet)) return cand;
      }
      return null;
    };
    let next = popValid();
    if (!next) {
      await fetchRoamPool(false);
      next = popValid();
    }
    if (!next) {
      await fetchRoamPool(true);
      next = popValid();
    }
    if (!next) {
      notify('暂时没有获取到新的随心听推荐，请检查网络后重试');
      return;
    }
    if (S.current && !options.skipHistory) {
      S.roamHistory = [...(S.roamHistory || []), S.current].slice(-80);
    }
    const hk = songHabitKey(next); const id = identity(next);
    if (hk && !S.roamSeenKeys.includes(hk)) S.roamSeenKeys.push(hk);
    if (id && !S.roamSeenKeys.includes(id)) S.roamSeenKeys.push(id);
    if (S.roamSeenKeys.length > 400) S.roamSeenKeys = S.roamSeenKeys.slice(-300);
    await playSong(next, [next], { preserveRoam: true, fromAutoAdvance: Boolean(options.fromAutoAdvance) });
    syncRoamUi();
    ensureRoamPool();
  }
  async function startRoamMode(forceNext) {
    const wasRoam = S.roamMode;
    S.roamMode = true;
    syncRoamUi();
    if (wasRoam && S.current && !forceNext) {
      if (!S.playing && !S.resolving) togglePlayback();
      ensureRoamPool();
      return;
    }
    if (!forceNext && S.roamLastSong) {
      const dislikedSet = new Set(S.dislikedKeys || []);
      const blockedSet = blockedArtistNormSet();
      if (!isSongHidden(S.roamLastSong, dislikedSet, blockedSet)) {
        const resumeSong = S.roamLastSong;
        const resumeMs = Math.max(0, Number(S.roamLastPositionMs) || 0);
        await playSong(resumeSong, [resumeSong], { startMs: resumeMs, preserveRoam: true });
        syncRoamUi();
        ensureRoamPool();
        return;
      }
      S.roamLastSong = null; S.roamLastPositionMs = 0;
    }
    await advanceRoam(1, { skipHistory: !wasRoam });
  }
  function renderRoam() {
    setHeader('随心听', '');
    const view = $('#view');
    if (!view) return;
    view.replaceChildren();
    const wrap = h('div', 'roam-stage-view');
    const card = h('div', 'roam-card');
    const song = S.roamMode ? S.current : null;
    const art = h('div', 'roam-art');
    if (song) {
      applyArtSurface(art, rawCoverOf(song), song.name || song.artist || '', 'music', identity(song));
      art.onclick = () => openDetail();
    } else {
      art.appendChild(svgIcon('ic_roam'));
      art.onclick = () => void startRoamMode(false);
    }
    const pill = h('div', 'roam-pill');
    const dot = h('span', 'roam-dot');
    const reasonText = song ? (S.roamReasonMap[identity(song)] || song.recommendReason || '随心听模式 · 无限推荐') : (S.roamLoading ? '正在计算推荐口味…' : '点击立即开启随心听');
    pill.append(dot, h('span', '', reasonText));
    const title = h('h2', 'roam-title', song ? (song.name || '未知歌曲') : '随心听无线电台');
    const singer = h('p', 'roam-singer', song ? (song.artist || song.singer || '未知歌手') : '根据收藏、常听与相似歌单持续发现合拍好歌');
    const acts = h('div', 'roam-actions');
    const openLabel = song ? '打开播放页' : '立即开始播放';
    const openBtn = h('button', 'roam-icon-btn accent');
    openBtn.type = 'button';
    openBtn.setAttribute('aria-label', openLabel);
    openBtn.title = openLabel;
    openBtn.appendChild(svgIcon(song ? 'fullscreen' : 'ic_play'));
    openBtn.onclick = () => {
      if (S.roamMode && S.current) openDetail();
      else void startRoamMode(false);
    };
    const nextBtn = iconButton('ic_next', '下一首', () => void startRoamMode(true), 'roam-icon-btn');
    nextBtn.title = '下一首';
    const ipodBtn = iconButton('ic_ipod', 'iPod 转盘', () => enterRoamIpodMode(), 'roam-icon-btn');
    ipodBtn.title = 'iPod 转盘';
    acts.append(openBtn, nextBtn, ipodBtn);
    if (song) {
      const songKey = identity(song);
      const likeBtn = iconButton(isFavorite(song) ? 'ic_heart_fill' : 'ic_heart', isFavorite(song) ? '取消收藏' : '我喜欢', () => {
        toggleFavorite(song);
        renderLikeButton(likeBtn, isFavorite(song), true);
      }, 'roam-icon-btn');
      if (songKey) likeBtn.dataset.likeKey = songKey;
      renderLikeButton(likeBtn, isFavorite(song), false);
      const dislikeBtn = iconButton('ic_dislike', '不感兴趣', () => dislikeSong(song), 'roam-icon-btn');
      dislikeBtn.title = '不感兴趣';
      acts.append(likeBtn, dislikeBtn);
      card.oncontextmenu = event => {
        event.preventDefault();
        openSongContextMenu(event, song, { allowDislike: true, hidePlayNext: true });
      };
    }
    const meta = h('div', 'roam-meta');
    meta.append(pill, title, singer, acts);
    card.append(art, meta);
    wrap.appendChild(card);
    // 随心听页内容一屏即可展示，额外监听纵向拖动与滚轮以便窄屏下手动上滑/下滑也能切换底栏一栏/两栏。
    let roamWheelTravel = 0;
    wrap.addEventListener('wheel', event => {
      if (!document.body.classList.contains('phone-layout')) return;
      const dy = Number(event.deltaY) || 0;
      if (Math.abs(dy) < 2) return;
      if (roamWheelTravel !== 0 && (dy > 0) !== (roamWheelTravel > 0)) roamWheelTravel = 0;
      roamWheelTravel += dy;
      if (roamWheelTravel > 28 && !S.dockCompact) {
        roamWheelTravel = 0;
        S.dockCompact = true; S.phoneExpanded = false;
        updateHomeCompact();
      } else if (roamWheelTravel < -28 && S.dockCompact) {
        roamWheelTravel = 0;
        S.dockCompact = false;
        updateHomeCompact();
      }
    }, { passive: true });
    let roamDragging = false, roamLastY = 0, roamLastX = 0, roamDragY = 0, roamPanTravel = 0;
    const resetRoamRubber = () => {
      if (!roamDragging) return;
      roamDragging = false;
      roamDragY = 0; roamPanTravel = 0;
      card.style.transition = 'transform .34s cubic-bezier(.22,1,.36,1)';
      card.style.transform = '';
    };
    wrap.addEventListener('pointerdown', event => {
      if (event.button !== 0 && event.pointerType === 'mouse') return;
      roamDragging = true;
      roamLastY = event.clientY; roamLastX = event.clientX;
      roamDragY = 0; roamPanTravel = 0;
      card.style.transition = 'none';
    }, { passive: true });
    wrap.addEventListener('pointermove', event => {
      if (!roamDragging) return;
      const dy = event.clientY - roamLastY;
      const dx = event.clientX - roamLastX;
      roamLastY = event.clientY; roamLastX = event.clientX;
      if (Math.abs(dy) <= Math.abs(dx) || Math.abs(dy) < 0.5) return;
      const appEl = $('#app');
      const noOverflow = !appEl || (appEl.scrollHeight <= appEl.clientHeight + 8);
      if (noOverflow) {
        roamDragY = Math.max(-120, Math.min(120, roamDragY + dy));
        const shift = Math.tanh(roamDragY / 85) * 20;
        card.style.transform = `translateY(${shift.toFixed(1)}px)`;
      }
      if (!document.body.classList.contains('phone-layout')) return;
      const travelDelta = -dy;
      if (roamPanTravel !== 0 && (travelDelta > 0) !== (roamPanTravel > 0)) roamPanTravel = 0;
      roamPanTravel += travelDelta;
      if (roamPanTravel > 36 && !S.dockCompact) {
        roamPanTravel = 0;
        S.dockCompact = true; S.phoneExpanded = false;
        updateHomeCompact();
      } else if (roamPanTravel < -36 && S.dockCompact) {
        roamPanTravel = 0;
        S.dockCompact = false;
        updateHomeCompact();
      }
    }, { passive: true });
    wrap.addEventListener('pointerup', resetRoamRubber, { passive: true });
    wrap.addEventListener('pointercancel', resetRoamRubber, { passive: true });
    wrap.addEventListener('pointerleave', resetRoamRubber, { passive: true });
    view.appendChild(wrap);
  }

  let roamIpodEls = null;
  function ensureRoamIpodOverlay() {
    if (roamIpodEls) return roamIpodEls;
    const root = h('div', 'roam-ipod-overlay hidden');
    root.id = 'roam-ipod-overlay';
    const topBar = h('div', 'roam-ipod-topbar');
    const backBtn = iconButton('back', '退出极简模式', () => {
      if (S.roamIpodLocked) return;
      exitRoamIpodMode(false);
    });
    const holdBtn = h('button', 'icon-btn glass light roam-ipod-lock-btn');
    holdBtn.type = 'button';
    holdBtn.setAttribute('aria-label', '锁屏');
    holdBtn.title = '锁屏';
    const holdIcon = h('span', 'roam-ipod-lock-ic');
    holdIcon.appendChild(svgIcon('ic_unlock'));
    holdBtn.appendChild(holdIcon);
    holdBtn.addEventListener('click', () => {
      S.roamIpodLocked = !S.roamIpodLocked;
      syncRoamIpodOverlay();
    });
    topBar.append(backBtn, holdBtn);

    const chassis = h('div', 'roam-ipod-chassis');
    const screen = h('div', 'roam-ipod-screen');
    const screenStatus = h('div', 'roam-ipod-screen-status');
    const statusLeft = h('button', 'roam-ipod-status-left', '转盘 · 音量');
    statusLeft.type = 'button';
    statusLeft.title = '切换音量、进度、切歌';
    const statusRight = h('span', 'roam-ipod-status-right', '正在播放');
    screenStatus.append(statusLeft, statusRight);

    const screenMain = h('div', 'roam-ipod-screen-main');
    const cover = h('div', 'roam-ipod-cover');
    const copy = h('div', 'roam-ipod-copy');
    const songTitle = h('div', 'roam-ipod-title', '随心听无线电台');
    const songArtist = h('div', 'roam-ipod-artist', '无限随机发现合拍好歌');
    const reason = h('div', 'roam-ipod-reason', '私人定制 · 随机播放');
    copy.append(songTitle, songArtist, reason);
    screenMain.append(cover, copy);

    const progWrap = h('div', 'roam-ipod-progress-wrap');
    const progTrack = h('div', 'roam-ipod-progress-track');
    const progFill = h('div', 'roam-ipod-progress-fill');
    progTrack.appendChild(progFill);
    const progTimes = h('div', 'roam-ipod-times');
    const timeNow = h('span', '', '0:00');
    const timeTotal = h('span', '', '0:00');
    progTimes.append(timeNow, timeTotal);
    const slider = h('input', 'roam-ipod-slider');
    slider.type = 'range';
    slider.min = '0';
    slider.step = '1';
    slider.setAttribute('aria-label', '播放进度');
    progWrap.append(progTrack, slider, progTimes);

    screen.append(screenStatus, screenMain, progWrap);

    const wheelWrap = h('div', 'roam-ipod-wheel-wrap');
    const wheel = h('div', 'roam-ipod-wheel');
    const wheelGuard = (fn) => () => {
      if (S.roamIpodLocked) return;
      fn();
    };
    const mkWheelBtn = (cls, iconName, label, fn) => {
      const btn = h('button', 'roam-ipod-wbtn ' + cls);
      btn.type = 'button';
      btn.setAttribute('aria-label', label);
      btn.title = label;
      btn.appendChild(svgIcon(iconName));
      btn.onclick = wheelGuard(fn);
      return btn;
    };
    const btnLike = mkWheelBtn('top', 'ic_heart', '我喜欢', () => {
      if (S.current) { toggleFavorite(S.current); syncRoamIpodOverlay(); }
    });
    const btnDislike = mkWheelBtn('bottom', 'ic_dislike', '不感兴趣并切歌', () => {
      if (S.current) dislikeSong(S.current);
      else void startRoamMode(true);
    });
    const btnPrev = mkWheelBtn('left', 'ic_previous', '上一首', () => {
      void advanceRoam(-1);
    });
    const btnNext = mkWheelBtn('right', 'ic_next', '下一首随机', () => {
      void startRoamMode(true);
    });
    const centerBtn = h('button', 'roam-ipod-center');
    centerBtn.type = 'button';
    centerBtn.setAttribute('aria-label', '播放或暂停');
    centerBtn.title = '播放 / 暂停';
    centerBtn.onclick = wheelGuard(() => {
      if (!S.roamMode || !S.current) void startRoamMode(false);
      else togglePlayback();
    });
    wheel.append(btnLike, btnDislike, btnPrev, btnNext, centerBtn);
    wheelWrap.appendChild(wheel);
    wheel.tabIndex = 0;
    wheel.setAttribute('role', 'group');
    wheel.setAttribute('aria-label', '转盘，长按中键切换功能');
    let drag = null, holdTimer = 0, ignoreClick = false, restore = 0;
    const canTurn = () => S.roamIpodMode && !S.roamIpodLocked;
    const hints = ['转动调音量 · 长按中键切换', '转动快进快退 · 松手定位', '逆转上一首 · 顺转下一首'];
    function drawDial(message) {
      const mode = roamIpodEls.mode;
      statusLeft.textContent = '转盘 · ' + ['音量', '进度', '切歌'][mode];
      statusLeft.disabled = S.roamIpodLocked;
      reason.textContent = S.roamIpodLocked ? '已锁定' : (message || hints[mode]);
    }
    function resetDial() {
      clearTimeout(holdTimer);
      clearTimeout(restore);
      if (drag?.moved && roamIpodEls.mode === 0) saveStore();
      drag = null;
      roamIpodEls.preview = null;
      drawDial();
      updateRoamIpodProgress();
    }
    function cycleDial() {
      if (!canTurn()) return;
      roamIpodEls.mode = (roamIpodEls.mode + 1) % 3;
      resetDial();
    }
    statusLeft.onclick = cycleDial;
    slider.oninput = () => {
      if (!canTurn()) return;
      roamIpodEls.preview = Number(slider.value);
      updateRoamIpodProgress();
    };
    slider.onchange = () => {
      if (canTurn() && roamIpodEls.preview != null && S.duration > 0) seekTo(Number(slider.value));
      resetDial();
    };
    slider.onpointercancel = resetDial;
    slider.onkeydown = e => {
      const delta = { ArrowLeft: -5000, ArrowRight: 5000, ArrowUp: 5000, ArrowDown: -5000 }[e.key];
      if (!delta) return;
      e.preventDefault();
      if (canTurn()) seekTo(S.position + delta);
    };
    wheel.addEventListener('click', e => {
      if (ignoreClick && e.detail) { e.preventDefault(); e.stopImmediatePropagation(); }
      ignoreClick = false;
    }, true);
    wheel.oncontextmenu = e => e.preventDefault();
    wheel.onpointerdown = e => {
      if (!canTurn() || e.button !== 0 || !e.isPrimary) return;
      ignoreClick = false;
      const box = wheel.getBoundingClientRect();
      const cx = box.left + box.width / 2, cy = box.top + box.height / 2;
      const dx = e.clientX - cx, dy = e.clientY - cy;
      if (Math.hypot(dx, dy) > box.width / 2 + 1) return;
      const center = centerBtn.contains(e.target);
      drag = { id: e.pointerId, cx, cy, x: e.clientX, y: e.clientY, center, angle: Math.atan2(dy, dx),
        carry: 0, ticks: 0, initial: S.position, song: S.current, moved: false };
      // Keep taps on their original button. Capture the whole ring only after movement.
      e.target.setPointerCapture(e.pointerId);
      if (center) holdTimer = setTimeout(() => { ignoreClick = true; cycleDial(); }, 480);
    };
    wheel.onpointermove = e => {
      if (!drag || e.pointerId !== drag.id || !canTurn()) return;
      if (!drag.moved && Math.hypot(e.clientX - drag.x, e.clientY - drag.y) < 5) return;
      ignoreClick = true;
      clearTimeout(holdTimer);
      const dx = e.clientX - drag.cx, dy = e.clientY - drag.cy;
      if (drag.center || Math.hypot(dx, dy) < centerBtn.offsetWidth / 2) { resetDial(); return; }
      if (!drag.moved) wheel.setPointerCapture(e.pointerId);
      drag.moved = true;
      const angle = Math.atan2(dy, dx), delta = angle - drag.angle;
      drag.angle = angle;
      drag.carry += Math.atan2(Math.sin(delta), Math.cos(delta)) * 180 / Math.PI;
      const steps = Math.trunc(drag.carry / 12);
      if (!steps) return;
      drag.carry -= steps * 12;
      drag.ticks += steps;
      if (roamIpodEls.mode === 0) {
        setVolume(S.volume + steps * .02, false);
        drawDial('音量 ' + Math.round(S.volume * 100) + '%');
      } else if (roamIpodEls.mode === 1) {
        if (!S.duration) { drawDial('等待歌曲加载'); return; }
        roamIpodEls.preview = Math.max(0, Math.min(S.duration, drag.initial + drag.ticks * 2000));
        drawDial('定位到 ' + fmtTime(roamIpodEls.preview));
        updateRoamIpodProgress();
      } else {
        drawDial(Math.abs(drag.ticks) < 3 ? '再转一点切歌' : (drag.ticks > 0 ? '松手播放下一首' : '松手播放上一首'));
      }
    };
    wheel.onpointerup = e => {
      if (!drag || drag.id !== e.pointerId) return;
      const { moved, song, ticks } = drag;
      const { mode, preview } = roamIpodEls;
      resetDial();
      if (!canTurn() || !moved || song !== S.current || !ticks) return;
      if (mode === 1 && preview != null) seekTo(preview);
      if (mode === 2 && Math.abs(ticks) >= 3) {
        if (ticks > 0) void startRoamMode(true); else void advanceRoam(-1);
      }
    };
    wheel.onpointercancel = resetDial;
    window.addEventListener('blur', () => { if (S.roamIpodMode) resetDial(); });
    function nudge(sign) {
      if (!canTurn() || drag) return;
      if (roamIpodEls.mode === 0) {
        setVolume(S.volume + sign * .02, true);
        drawDial('音量 ' + Math.round(S.volume * 100) + '%');
        clearTimeout(restore);
        restore = setTimeout(() => drawDial(), 900);
      } else if (roamIpodEls.mode === 1) seekTo(S.position + sign * 2000);
      else if (sign > 0) void startRoamMode(true); else void advanceRoam(-1);
    }
    let lastScroll = 0;
    wheel.addEventListener('wheel', e => {
      e.preventDefault();
      e.stopPropagation();
      if (!canTurn() || !e.deltaY) return;
      const now = performance.now();
      const elapsed = now - lastScroll;
      lastScroll = now;
      if (roamIpodEls.mode !== 2 || elapsed > 350) nudge(-Math.sign(e.deltaY));
    }, { passive: false });
    wheel.onkeydown = e => {
      if (!['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'].includes(e.key)) return;
      e.preventDefault();
      e.stopPropagation();
      if (!e.repeat || roamIpodEls.mode !== 2) nudge(['ArrowUp','ArrowRight'].includes(e.key) ? 1 : -1);
    };
    chassis.append(screen, wheelWrap);
    const content = h('div', 'roam-ipod-content');
    content.appendChild(chassis);
    root.append(topBar, content);
    document.body.appendChild(root);
    roamIpodEls = {
      root, backBtn, holdBtn, holdIcon,
      statusRight, cover, songTitle, songArtist, reason,
      progFill, timeNow, timeTotal, btnLike, centerBtn, lastCoverSig: '',
      slider, preview: null, mode: 0, drawDial, resetDial, track: null
    };
    return roamIpodEls;
  }
  function updateRoamIpodProgress() {
    if (!roamIpodEls || !S.roamIpodMode) return;
    const dur = Math.max(0, Number(S.duration) || 0);
    const pos = Math.min(dur, Math.max(0, Number(roamIpodEls.preview ?? S.position) || 0));
    const pct = dur > 0 ? Math.min(100, (pos / dur) * 100) : 0;
    const slider = roamIpodEls.slider;
    slider.disabled = S.roamIpodLocked || !dur;
    slider.max = String(Math.max(1, Math.round(dur)));
    if (roamIpodEls.preview == null) slider.value = String(Math.round(pos));
    slider.setAttribute('aria-valuetext', fmtTime(pos));
    roamIpodEls.progFill.style.width = pct.toFixed(2) + '%';
    roamIpodEls.timeNow.textContent = fmtTime(pos);
    roamIpodEls.timeTotal.textContent = fmtTime(dur);
  }
  function syncRoamIpodOverlay() {
    if (!roamIpodEls) return;
    const els = roamIpodEls;
    const song = S.current;
    els.root.classList.toggle('locked', Boolean(S.roamIpodLocked));
    els.backBtn.classList.toggle('dimmed', Boolean(S.roamIpodLocked));
    els.holdIcon.replaceChildren(svgIcon(S.roamIpodLocked ? 'ic_lock' : 'ic_unlock'));
    els.holdBtn.classList.toggle('locked', Boolean(S.roamIpodLocked));
    els.holdBtn.setAttribute('aria-label', S.roamIpodLocked ? '解除锁屏' : '锁屏');
    els.holdBtn.title = S.roamIpodLocked ? '解除锁屏' : '锁屏';
    els.statusRight.textContent = S.resolving ? '缓冲中…' : (S.playing ? '正在播放' : '已暂停');
    els.songTitle.textContent = song ? (song.name || '未知歌曲') : '随心听无线电台';
    els.songArtist.textContent = song ? (song.artist || song.singer || '未知歌手') : '无限随机发现合拍好歌';
    if (els.track !== song || S.roamIpodLocked) {
      els.track = song;
      els.resetDial();
    }
    els.drawDial();
    const rawCov = rawCoverOf(song);
    const covSig = (song ? identity(song) : '') + '|' + rawCov;
    if (covSig !== els.lastCoverSig) {
      els.lastCoverSig = covSig;
      els.cover.replaceChildren();
      if (song) {
        applyArtSurface(els.cover, rawCov, song.name || song.artist || '', 'music', identity(song));
      } else {
        els.cover.style.backgroundImage = '';
        els.cover.appendChild(svgIcon('ic_roam'));
      }
    }
    const liked = Boolean(song && isFavorite(song));
    els.btnLike.classList.toggle('liked', liked);
    els.btnLike.replaceChildren(svgIcon(liked ? 'ic_heart_fill' : 'ic_heart'));
    els.centerBtn.replaceChildren(svgIcon(S.playing ? 'ic_pause' : 'ic_play'));
    els.centerBtn.setAttribute('aria-label', S.playing ? '暂停' : '播放');
    updateRoamIpodProgress();
  }
  function enterRoamIpodMode() {
    const els = ensureRoamIpodOverlay();
    els.mode = 0;
    S.roamIpodMode = true;
    S.roamIpodLocked = false;
    if (!S.roamMode || !S.current) {
      void startRoamMode(false);
    }
    els.root.classList.remove('hidden');
    requestAnimationFrame(() => {
      els.root.classList.add('open');
      try { window.LxGlass?.refresh?.(); } catch (_) {}
    });
    syncRoamIpodOverlay();
  }
  function exitRoamIpodMode(immediate) {
    S.roamIpodMode = false;
    S.roamIpodLocked = false;
    if (!roamIpodEls) return;
    roamIpodEls.resetDial();
    roamIpodEls.root.classList.remove('open');
    if (immediate) {
      roamIpodEls.root.classList.add('hidden');
    } else {
      setTimeout(() => {
        if (!S.roamIpodMode && roamIpodEls) roamIpodEls.root.classList.add('hidden');
      }, 260);
    }
  }
  function openBlockedArtistsModal(onUpdated) {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    const renderBody = () => {
      box.innerHTML = '';
      const list = S.blockedArtists || [];
      box.appendChild(h('h2', '', `已屏蔽歌手（${list.length}）`));
      if (!list.length) {
        box.appendChild(h('p', 'muted', '暂无已屏蔽的歌手'));
      } else {
        const wrap = h('div', 'queue-list');
        wrap.style.maxHeight = '340px';
        wrap.style.overflow = 'auto';
        list.forEach(artist => {
          const row = h('div', 'queue-row');
          const copy = h('div', 'copy'); copy.appendChild(h('strong', '', artist));
          const btn = h('button', 'btn', '取消屏蔽'); btn.type = 'button';
          btn.onclick = ev => {
            ev.stopPropagation();
            unblockArtist(artist);
            if (typeof onUpdated === 'function') onUpdated();
            if (!(S.blockedArtists || []).length) closeModal(backdrop);
            else renderBody();
          };
          row.append(copy, btn);
          wrap.appendChild(row);
        });
        box.appendChild(wrap);
      }
      const actions = h('div', 'modal-actions');
      if (list.length) {
        const clr = h('button', 'btn danger', '清空全部'); clr.type = 'button';
        clr.onclick = () => { clearBlockedArtists(); if (typeof onUpdated === 'function') onUpdated(); closeModal(backdrop); };
        actions.appendChild(clr);
      }
      const done = h('button', 'btn primary', '完成'); done.type = 'button';
      done.onclick = () => closeModal(backdrop);
      actions.appendChild(done);
      box.appendChild(actions);
    };
    renderBody();
    backdrop.appendChild(box);
  }
  function viewCurrentArtist() {
    const song = S.current;
    if (!song) return;
    const artist = splitArtists(song.artist || song.singer)[0] || String(song.artist || song.singer || '').trim();
    if (!artist || IGNORED_ARTISTS.has(artist.toLowerCase())) { notify('当前歌曲没有可用的艺人信息'); return; }
    const fromPlayer = !!S.detailOpen;
    if (S.detailOpen) closeDetail({ suppressRestoreSearch: true });
    S.search.kind = 'artist';
    openSearch({ returnToPlayer: fromPlayer });
    const input = $('#search-input');
    if (input) { input.value = artist; $('#search-clear')?.classList.remove('hidden'); }
    S.search.query = artist;
    performSearch(false);
  }
  function viewCurrentAlbum() {
    const song = S.current;
    if (!song) return;
    const rawAlbum = String(song.album || song.albumName || '').trim();
    const album = rawAlbum || String(song.name || '').trim();
    if (!album) { notify('当前歌曲没有可用的专辑信息'); return; }
    const fromPlayer = !!S.detailOpen;
    if (S.detailOpen) closeDetail({ suppressRestoreSearch: true });
    S.search.kind = rawAlbum ? 'album' : 'music';
    openSearch({ returnToPlayer: fromPlayer });
    const input = $('#search-input');
    if (input) { input.value = album; $('#search-clear')?.classList.remove('hidden'); }
    S.search.query = album;
    performSearch(false);
  }
  async function openSimilarSongs() {
    const song = S.current;
    if (!song) return;
    const fromPlayer = !!S.detailOpen;
    const fromSearch = !!S.detailFromSearch && !!S.searchOpen;
    if (S.detailOpen) closeDetail({ suppressRestoreSearch: true });
    const view = { name: 'playlist', kind: 'similar', id: 'similar-' + identity(song), title: '相似歌曲 · ' + (song.name || ''), tracks: null, main: false, returnToPlayer: fromPlayer, returnToSearch: !fromPlayer && fromSearch, preserveQueue: true };
    pushView(view);
    const dislikedSet = new Set(S.dislikedKeys || []);
    const blockedNorms = blockedArtistNormSet();
    const selfKey = identity(song);
    const found = [];
    const seen = new Set([selfKey]);
    try {
      if (window.lxMusic && typeof window.lxMusic.similarSongs === 'function') {
        const res = await window.lxMusic.similarSongs(song);
        for (const item of (res && res.items) || []) {
          const k = identity(item);
          if (k && !isSongHidden(item, dislikedSet, blockedNorms) && !seen.has(k)) { seen.add(k); found.push(item); }
        }
      }
    } catch (_) {}
    if (found.length < 8 && window.lxMusic && typeof window.lxMusic.search === 'function') {
      try {
        const artist = splitArtists(song.artist || song.singer)[0] || song.name || '';
        const res = await window.lxMusic.search({ query: artist, source: songSource(song) || 'wy', page: 1, limit: 24, type: 'music' });
        for (const item of (res && res.items) || []) {
          const k = identity(item);
          if (k && !isSongHidden(item, dislikedSet, blockedNorms) && !seen.has(k)) { seen.add(k); found.push(item); }
        }
      } catch (_) {}
    }
    view.tracks = found;
    view.count = found.length;
    if (S.currentView === view) renderPlaylist(view);
  }


  /* ---------------- retained PC-only modes ---------------- */
  function overlayColors() {
    const style = getComputedStyle(document.documentElement);
    return {
      primary: style.getPropertyValue('--stage-b').trim() || '#38bdf8',
      secondary: '#ffffff',
      highlight: style.getPropertyValue('--stage-a').trim() || '#a5b4fc',
      glow: style.getPropertyValue('--stage-b').trim() || '#38bdf8'
    };
  }
  const LYRIC_COLOR_MODES = [
    ['cover-solid', '封面取色 · 纯色'],
    ['cover-gradient', '封面取色 · 渐变'],
    ['custom-solid', '自定义 · 纯色'],
    ['custom-gradient', '自定义 · 渐变']
  ];
  function normalizeHexColor(value, fallback) {
    const text = String(value || '').trim();
    return /^#[0-9a-f]{6}$/i.test(text) ? text.toLowerCase() : fallback;
  }
  function mixHex(a, b, amount) {
    const parse = value => [1, 3, 5].map(i => parseInt(value.slice(i, i + 2), 16));
    const ca = parse(normalizeHexColor(a, '#ffffff'));
    const cb = parse(normalizeHexColor(b, '#000000'));
    const mix = ca.map((v, i) => Math.round(v + (cb[i] - v) * Math.max(0, Math.min(1, amount))));
    return '#' + mix.map(v => v.toString(16).padStart(2, '0')).join('');
  }
  function rgbToHex(r, g, b) {
    return '#' + [r, g, b].map(v => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0')).join('');
  }
  function rgbToHsl(r, g, b) {
    r /= 255; g /= 255; b /= 255;
    const max = Math.max(r, g, b), min = Math.min(r, g, b);
    let h = 0, s = 0;
    const l = (max + min) / 2;
    if (max !== min) {
      const d = max - min;
      s = l > .5 ? d / (2 - max - min) : d / (max + min);
      if (max === r) h = (g - b) / d + (g < b ? 6 : 0);
      else if (max === g) h = (b - r) / d + 2;
      else h = (r - g) / d + 4;
      h /= 6;
    }
    return { h, s, l };
  }
  function hslToHex(h, s, l) {
    h = ((h % 1) + 1) % 1;
    const hue = (p, q, t) => {
      if (t < 0) t += 1;
      if (t > 1) t -= 1;
      if (t < 1 / 6) return p + (q - p) * 6 * t;
      if (t < 1 / 2) return q;
      if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
      return p;
    };
    let r, g, b;
    if (s === 0) r = g = b = l;
    else {
      const q = l < .5 ? l * (1 + s) : l + s - l * s;
      const p = 2 * l - q;
      r = hue(p, q, h + 1 / 3);
      g = hue(p, q, h);
      b = hue(p, q, h - 1 / 3);
    }
    return rgbToHex(r * 255, g * 255, b * 255);
  }
  function readableHex(hex, minLightness) {
    const value = normalizeHexColor(hex, '#7dd3fc');
    const rgb = [1, 3, 5].map(i => parseInt(value.slice(i, i + 2), 16));
    const hsl = rgbToHsl(rgb[0], rgb[1], rgb[2]);
    if (hsl.l < minLightness) hsl.l = minLightness;
    if (hsl.s < .22) hsl.s = .22;
    return hslToHex(hsl.h, hsl.s, hsl.l);
  }
  function lyricFallbackPalette() {
    const primary = '#7dd3fc';
    const secondary = '#a5b4fc';
    return { primary, secondary, highlight: mixHex(primary, '#ffffff', .38), glow: '#38bdf8' };
  }
  function paletteFromImage(image) {
    const canvas = document.createElement('canvas');
    canvas.width = 40; canvas.height = 40;
    const ctx = canvas.getContext('2d', { willReadFrequently: true });
    ctx.drawImage(image, 0, 0, 40, 40);
    const data = ctx.getImageData(0, 0, 40, 40).data;
    let ar = 0, ag = 0, ab = 0, count = 0;
    let best = null;
    const candidates = [];
    for (let i = 0; i < data.length; i += 4) {
      if (data[i + 3] < 160) continue;
      const r = data[i], g = data[i + 1], b = data[i + 2];
      const hsl = rgbToHsl(r, g, b);
      if (hsl.l < .08 || hsl.l > .94) continue;
      ar += r; ag += g; ab += b; count += 1;
      const score = hsl.s * (0.68 + (1 - Math.abs(hsl.l - .54)) * 0.32);
      const candidate = { hex: rgbToHex(r, g, b), h: hsl.h, s: hsl.s, l: hsl.l, score };
      candidates.push(candidate);
      if (!best || score > best.score) best = candidate;
    }
    if (!count || !best) return null;
    const average = rgbToHex(ar / count, ag / count, ab / count);
    let primary = best.hex;
    let secondary = null;
    const differentHue = candidates
      .filter(item => {
        const diff = Math.abs(item.h - best.h);
        return Math.min(diff, 1 - diff) > .075;
      })
      .sort((a, b) => b.score - a.score)[0];
    if (differentHue) secondary = differentHue.hex;
    if (!secondary) {
      const hsl = rgbToHsl.apply(null, [1, 3, 5].map(i => parseInt(primary.slice(i, i + 2), 16)));
      secondary = hslToHex(hsl.h + .11, Math.max(.42, hsl.s), Math.max(.55, hsl.l));
    }
    primary = readableHex(primary, .62);
    secondary = readableHex(secondary, .60);
    return {
      primary,
      secondary,
      highlight: mixHex(primary, '#ffffff', .38),
      glow: secondary,
      average: readableHex(average, .52)
    };
  }
  function resolveLyricColors(kind) {
    const desktop = kind === 'desktop';
    const mode = desktop ? S.desktopLyricColorMode : S.lyricColorMode;
    const custom1 = normalizeHexColor(desktop ? S.desktopLyricColor : S.lyricColor, '#7dd3fc');
    const custom2 = normalizeHexColor(desktop ? S.desktopLyricColor2 : S.lyricColor2, '#a5b4fc');
    const cover = S.coverPalette || lyricFallbackPalette();
    let primary, secondary, highlight, glow, gradient;
    if (mode === 'custom-solid' || mode === 'custom-gradient') {
      gradient = mode === 'custom-gradient';
      primary = custom1;
      secondary = gradient ? custom2 : primary;
    } else {
      gradient = mode === 'cover-gradient';
      primary = readableHex(cover.primary, .62);
      secondary = gradient ? readableHex(cover.secondary, .60) : primary;
    }
    highlight = gradient ? mixHex(primary, '#ffffff', .38) : primary;
    glow = gradient ? secondary : primary;
    return { primary, secondary, highlight, glow, gradient, mode };
  }
  function applyLyricTheme() {
    const detail = resolveLyricColors('detail');
    const root = document.documentElement;
    root.style.setProperty('--lyric-detail-1', detail.primary);
    root.style.setProperty('--lyric-detail-2', detail.secondary);
    root.style.setProperty('--lyric-detail-glow', detail.glow);
    root.style.setProperty('--lyric-detail-gradient', `linear-gradient(100deg, ${detail.primary} 0%, ${detail.secondary} 58%, ${detail.highlight} 100%)`);
    document.body.classList.toggle('lyric-detail-gradient', detail.gradient);
    syncTimelineAdaptiveTheme();
    pushDesktopLyrics(true);
    pushStageMetadata();
    const preview = document.querySelector('.lyric-settings-preview');
    if (preview) updateLyricPreview(preview);
  }
  let lastUiPopupClosedAt = 0;
  function isUiTransitionOrPopupBusy() {
    return document.body.classList.contains('detail-entering')
      || document.body.classList.contains('detail-leaving')
      || !!document.querySelector('.anchored-menu, .modal.glass')
      || (performance.now() - lastUiPopupClosedAt < 480);
  }
  function refreshLyricPalette(cover) {
    const key = String(cover || '');
    if (S.coverPaletteKey === key && S.coverPalette) return;
    const token = (S.coverPaletteToken || 0) + 1;
    S.coverPaletteToken = token;
    S.coverPaletteKey = key;
    const fallback = lyricFallbackPalette();
    S.coverPalette = fallback;
    applyLyricTheme();
    if (!key) return;
    const image = new Image();
    image.crossOrigin = 'anonymous';
    const commitPalette = () => {
      if (token !== S.coverPaletteToken) return;
      if (isUiTransitionOrPopupBusy()) {
        setTimeout(commitPalette, 320);
        return;
      }
      try {
        const palette = paletteFromImage(image);
        if (palette) {
          S.coverPalette = palette;
          applyLyricTheme();
          updateSmartStage(false);
          if (S.currentView && S.currentView.name === 'lyrics-settings') renderLyricsSettings();
        }
      } catch (_) {
        S.coverPalette = fallback;
        applyLyricTheme();
      }
    };
    image.onload = commitPalette;
    image.onerror = () => { if (token === S.coverPaletteToken) { S.coverPalette = fallback; applyLyricTheme(); } };
    image.src = coverUrl(cover);
  }
  function updateLyricPreview(preview) {
    const detail = resolveLyricColors('detail');
    const desktop = resolveLyricColors('desktop');
    preview.style.setProperty('--preview-detail-1', detail.primary);
    preview.style.setProperty('--preview-detail-2', detail.secondary);
    preview.style.setProperty('--preview-desktop-1', desktop.primary);
    preview.style.setProperty('--preview-desktop-2', desktop.secondary);
    const detailLine = preview.querySelector('.preview-detail-line');
    const desktopLine = preview.querySelector('.preview-desktop-line');
    if (detailLine) detailLine.classList.toggle('gradient', detail.gradient);
    if (desktopLine) desktopLine.classList.toggle('gradient', desktop.gradient);
    preview.querySelectorAll('[data-preview="detail"]').forEach(node => {
      node.style.background = detail.gradient ? `linear-gradient(100deg, ${detail.primary}, ${detail.secondary})` : detail.primary;
    });
    preview.querySelectorAll('[data-preview="desktop"]').forEach(node => {
      node.style.background = desktop.gradient ? `linear-gradient(100deg, ${desktop.primary}, ${desktop.secondary})` : desktop.primary;
    });
  }

  function findLyricIndexAt(targetMs) {
    const list = S.lyrics;
    const len = list.length;
    if (!len) return 0;
    const cur = S.lyricIndex;
    if (cur >= 0 && cur < len && list[cur].time <= targetMs) {
      if (cur + 1 >= len || list[cur + 1].time > targetMs) return cur;
      if (cur + 2 >= len || list[cur + 2].time > targetMs) return cur + 1;
    }
    let lo = 0, hi = len - 1, ans = 0;
    while (lo <= hi) {
      const mid = (lo + hi) >> 1;
      if (list[mid].time <= targetMs) { ans = mid; lo = mid + 1; }
      else hi = mid - 1;
    }
    return ans;
  }
  function lyricLineWordProgress(line, next, targetMs) {
    if (!line) return 0;
    const words = Array.isArray(line.words) ? line.words : [];
    if (words.length > 1) {
      const totalChars = words.reduce((sum, w) => sum + String(w.text || '').length, 0);
      if (totalChars > 0) {
        let cursor = 0;
        let prev = 0;
        for (let i = 0; i < words.length; i++) {
          const w = words[i];
          const len = String(w.text || '').length;
          const p0 = cursor / totalChars;
          cursor += len;
          const p1 = cursor / totalChars;
          const wStart = Number(w.timeMs ?? w.startMs);
          const wDur = Math.max(20, Number(w.durationMs) || (Number(w.endMs) - wStart) || 120);
          if (!Number.isFinite(wStart)) continue;
          if (targetMs < wStart) return prev;
          if (targetMs < wStart + wDur) {
            return Math.max(prev, p0 + (p1 - p0) * Math.max(0, Math.min(1, (targetMs - wStart) / wDur)));
          }
          prev = Math.max(prev, p1);
        }
        return 1;
      }
    }
    const span = Math.max(500, (next ? next.time : line.time + 4200) - line.time);
    return Math.max(0, Math.min(1, (targetMs - line.time) / span));
  }
  function lyricSnapshot() {
    if (!S.lyrics.length) return { text: '', translation: '', romaji: '', words: [], progress: 0, index: 0, targetMs: 0, spanSec: 4.2 };
    const targetMs = S.position + (Number(S.lyricOffset) || 0);
    const index = findLyricIndexAt(targetMs);
    const line = S.lyrics[index];
    const next = S.lyrics[index + 1];
    const spanMs = Math.max(500, (next ? next.time : line.time + 4200) - line.time);
    return {
      text: line.text || '',
      translation: String(line.translation || '').trim(),
      romaji: String(line.romaji || '').trim(),
      words: Array.isArray(line.words) ? line.words : [],
      progress: lyricLineWordProgress(line, next, targetMs),
      index,
      targetMs,
      spanSec: spanMs / 1000
    };
  }
  function desktopLyricLines(index, count, auxRowCount) {
    if (!S.lyrics.length) return [];
    const total = Math.max(1, Math.min(5, Number(count) || 1));
    const remaining = Math.max(0, total - 1 - Math.max(0, Number(auxRowCount) || 0));
    const active = Math.max(0, Math.min(S.lyrics.length - 1, Number(index) || 0));
    const before = Math.floor(remaining / 2);
    const after = remaining - before;
    const start = Math.max(0, active - before);
    const end = Math.min(S.lyrics.length, active + after + 1);
    return S.lyrics.slice(start, end).map((line, i) => ({ text: line.text, active: start + i === active }));
  }
  function desktopLyricsPayload(enabled) {
    const lyric = lyricSnapshot();
    const colors = resolveLyricColors('desktop');
    const count = Math.max(1, Math.min(5, Number(S.desktopLyricLines) || 3));
    const transText = (S.lyricShowTranslation !== false && S.desktopLyricShowTranslation !== false) ? (lyric.translation || '') : '';
    const romaText = (S.lyricShowRomaji !== false && S.desktopLyricShowRomaji !== false) ? (lyric.romaji || '') : '';
    const auxCount = (transText ? 1 : 0) + (romaText ? 1 : 0);
    return {
      enabled: !!enabled,
      text: lyric.text || (S.current ? '暂无歌词' : '尚未播放'),
      translation: transText,
      romaji: romaText,
      words: lyric.words,
      positionMs: lyric.targetMs,
      lines: desktopLyricLines(lyric.index, count, auxCount),
      lineCount: count,
      gradient: colors.gradient,
      progress: lyric.progress,
      progressSpan: Math.max(0.75, lyric.spanSec || 4.2),
      title: S.current ? (S.current.name || '') : '',
      artist: S.current ? (S.current.artist || S.current.singer || '') : '',
      playing: !!S.playing,
      size: Math.max(0.72, Math.min(1.55, Number(S.desktopLyricSize) || 1)),
      opacity: 0.94,
      y: 0.82,
      clickThrough: !!S.desktopLyricsLocked,
      lyricGlowParticles: false,
      cinema: true,
      highlightFollow: true,
      frameRate: 120,
      fontFamily: '"HarmonyOS Sans SC","PingFang SC","Microsoft YaHei UI",sans-serif',
      fontWeight: 650,
      letterSpacing: 0.02,
      lineHeight: 1.2,
      lyricScale: 1,
      feather: 0.035,
      motion: { lyricGlow: true, lyricGlowBeat: true, lyricGlowStrength: 0.5, highBloom: 0.35, beatGlow: 0.35, beatPulse: 0.35, bass: 0.5 },
      colors: { primary: colors.primary, secondary: colors.secondary, highlight: colors.highlight, glow: colors.glow }
    };
  }
  let sfLastLyricsPushedSig = '';
  function pushSoundfieldMeta(force, extra) {
    if (!window.soundfield || !window.LxMineSoundfieldAudio || !window.LxMineSoundfieldAudio.isMasterActive()) return;
    const now = Date.now();
    if (!force && now - (S.sfMetaPushedAt || 0) < 260) return;
    S.sfMetaPushedAt = now;
    const lyr = lyricSnapshot();
    const curLine = S.lyrics[lyr.index] || null;
    const nextLine = S.lyrics[lyr.index + 1] || null;
    const wireSong = S.current ? buildSoundfieldWireSong(S.current) : null;
    if (wireSong && S.duration > 0 && wireSong.durationMs <= 0) wireSong.durationMs = Math.round(S.duration);
    const sfAux = curLine
      ? [S.lyricShowTranslation ? (curLine.translation || curLine.tlyric || '') : '', S.lyricShowRomaji ? (curLine.romaji || '') : ''].filter(Boolean).join('\n')
      : '';
    const songKeyStr = wireSong ? `${wireSong.source || ''}:${wireSong.id || ''}:${wireSong.name || ''}` : '';
    const lyrSig = `${songKeyStr}|${Array.isArray(S.lyrics) ? S.lyrics.length : 0}`;
    const payload = Object.assign({
      playing: !!S.playing,
      song: wireSong,
      posMs: Math.round(S.position || 0),
      lyricLine: (curLine && curLine.text) || '',
      lyricNext: (nextLine && nextLine.text) || '',
      lyricTrans: sfAux,
      audioUrl: S.playbackUrl || '',
    }, extra || {});
    if (songKeyStr && lyrSig !== sfLastLyricsPushedSig && Array.isArray(S.lyrics) && S.lyrics.length > 0) {
      sfLastLyricsPushedSig = lyrSig;
      payload.lyricsBundle = {
        songKey: songKeyStr,
        lines: S.lyrics.slice(0, 1000).map(l => ({
          timeMs: Math.max(0, Math.round(Number(l.timeMs != null ? l.timeMs : l.time) || 0)),
          text: String(l.text || ''),
          words: Array.isArray(l.words) ? l.words : [],
        })),
        translation: S.lyrics.filter(l => l && (l.translation || l.tlyric)).slice(0, 1000).map(l => ({
          timeMs: Math.max(0, Math.round(Number(l.timeMs != null ? l.timeMs : l.time) || 0)),
          text: String(l.translation || l.tlyric || ''),
        })),
        romaji: S.lyrics.filter(l => l && l.romaji).slice(0, 1000).map(l => ({
          timeMs: Math.max(0, Math.round(Number(l.timeMs != null ? l.timeMs : l.time) || 0)),
          text: String(l.romaji || ''),
        })),
      };
    }
    window.soundfield.updatePlaybackMeta(payload);
  }
  function pushDesktopLyrics(force) {
    pushSoundfieldMeta(force);
    if (!S.desktopLyrics || !window.desktopWindow || !window.desktopWindow.updateDesktopLyrics) return;
    if (!force && !S.playing) return;
    const now = Date.now();
    if (!force && now - (S.desktopLyricsPushedAt || 0) < 140) return;
    S.desktopLyricsPushedAt = now;
    window.desktopWindow.updateDesktopLyrics(desktopLyricsPayload(true)).catch(() => {});
  }
  function updateDesktopLyricsButton() {
    const button = $('#dock-controls [data-action="desktop-lyrics"]');
    if (!button) return;
    const enabled = !!S.desktopLyrics;
    button.classList.toggle('active', enabled);
    button.setAttribute('aria-pressed', String(enabled));
    button.title = (enabled ? '关闭桌面歌词' : '打开桌面歌词') + '；右键锁定或解锁';
  }
  function applyDesktopLyrics(enabled) {
    const previous = !!S.desktopLyrics;
    S.desktopLyrics = !!enabled;
    saveStore();
    updateDesktopLyricsButton();
    if (!window.desktopWindow || !window.desktopWindow.setDesktopLyricsEnabled) {
      S.desktopLyrics = previous; saveStore(); updateDesktopLyricsButton();
      notify('当前环境不支持桌面歌词'); return;
    }
    window.desktopWindow.setDesktopLyricsEnabled(!!enabled, desktopLyricsPayload(!!enabled))
      .then(result => {
        if (!result || result.ok !== true) {
          S.desktopLyrics = previous; saveStore(); updateDesktopLyricsButton();
          notify('桌面歌词启动失败');
        }
      })
      .catch(error => {
        S.desktopLyrics = previous; saveStore(); updateDesktopLyricsButton();
        notify('桌面歌词失败：' + error.message);
      });
  }
  function updateVolumeUI() {
    const button = $('#volume-btn');
    const percent = Math.round(Math.max(0, Math.min(1, Number(S.volume) || 0)) * 100);
    if (button) {
      const muted = percent <= 0;
      button.classList.toggle('is-muted', muted);
      const volState = muted ? 'mute' : 'vol';
      if (button.dataset.volState !== volState) {
        button.dataset.volState = volState;
        button.innerHTML = muted ? ICONS.ic_mute : ICONS.ic_volume;
      }
      button.setAttribute('aria-label', '音量 ' + percent + '%');
      button.title = '音量 ' + percent + '%';
    }
    const panel = document.querySelector('.volume-popover');
    if (panel) {
      const input = panel.querySelector('input[type="range"]');
      const value = panel.querySelector('.volume-value');
      if (input) input.value = String(percent);
      if (value) value.textContent = percent + '%';
    }
  }
  function setVolume(value, persist) {
    const next = Math.max(0, Math.min(1, Number(value) || 0));
    S.volume = next;
    if (playPauseFadeMode !== 'out' && !S.autoMixActive) {
      audio.volume = next;
    }
    updateVolumeUI();
    if (persist) saveStore();
  }
  function openVolumePopover(anchor) {
    if (!anchor) return;
    document.querySelectorAll('.menu-backdrop').forEach(backdrop => backdrop.click());
    const rect = anchor.getBoundingClientRect();
    const backdrop = h('div', 'menu-backdrop');
    const panel = h('div', 'popover anchored-menu glass volume-popover');
    panel.setAttribute('role', 'dialog');
    panel.setAttribute('aria-label', '音量');
    const head = h('div', 'volume-head');
    head.appendChild(h('span', 'volume-label', '音量'));
    const headRight = h('div', 'volume-head-right');
    const value = h('span', 'volume-value', Math.round(S.volume * 100) + '%');
    const resetVolBtn = makeSliderResetBtn('音量', () => {
      setVolume(defaults.volume, true);
      input.value = String(Math.round(defaults.volume * 100));
      value.textContent = Math.round(defaults.volume * 100) + '%';
      resetVolBtn.classList.remove('modified');
    }, Math.abs(S.volume - defaults.volume) > 0.005);
    headRight.append(value, resetVolBtn);
    head.appendChild(headRight);
    const input = document.createElement('input');
    input.type = 'range';
    input.min = '0';
    input.max = '100';
    input.step = '1';
    input.value = String(Math.round(S.volume * 100));
    input.setAttribute('aria-label', '音量');
    panel.append(head, input);
    panel.style.visibility = 'hidden';
    document.body.append(backdrop, panel);

    const size = { width: panel.offsetWidth, height: panel.offsetHeight };
    const gap = 8;
    const above = rect.top - gap - size.height >= 12;
    const top = above ? rect.top - gap - size.height : Math.min(window.innerHeight - 12 - size.height, rect.bottom + gap);
    const left = Math.max(16, Math.min(rect.left + rect.width / 2 - size.width / 2, window.innerWidth - 16 - size.width));
    panel.style.top = top + 'px';
    panel.style.left = left + 'px';
    panel.classList.toggle('above', above);
    const originX = rect.left + rect.width / 2 - left;
    const originY = rect.top + rect.height / 2 - top;
    panel.style.transformOrigin = originX + 'px ' + originY + 'px';
    panel.dataset.popupOriginX = String(originX / size.width);

    let closed = false;
    const close = () => {
      if (closed) return;
      closed = true;
      saveStore();
      document.removeEventListener('keydown', onKeyDown, true);
      window.removeEventListener('resize', close);
      document.removeEventListener('scroll', onScroll, true);
      Promise.resolve(window.LxPopupMotion.close(panel)).finally(() => {
        panel.remove(); backdrop.remove();
      });
    };
    const onKeyDown = event => {
      if (event.key !== 'Escape') return;
      event.preventDefault(); event.stopPropagation(); close();
    };
    const onScroll = event => { if (!panel.contains(event.target)) close(); };
    input.addEventListener('input', () => {
      setVolume(Number(input.value) / 100, false);
      resetVolBtn.classList.toggle('modified', Math.abs(S.volume - defaults.volume) > 0.005);
    });
    input.addEventListener('change', () => saveStore());
    backdrop.addEventListener('click', close);
    document.addEventListener('keydown', onKeyDown, true);
    window.addEventListener('resize', close);
    document.addEventListener('scroll', onScroll, true);
    window.LxGlass.prepare(panel);
    panel.style.visibility = '';
    window.LxPopupMotion.open(panel);
    requestAnimationFrame(() => input.focus({ preventScroll: true }));
    return close;
  }
  function buildWallpaperStageSnapshot() {
    const auxSig = `${S.lyricShowTranslation ? 1 : 0}:${S.lyricShowRomaji ? 1 : 0}:${(S.lyrics || []).length}`;
    if (S.wallpaperStage && S.current && S.wallpaperStage.id === identity(S.current) && S.wallpaperStage.mode === effectiveStyleName() && S.wallpaperStage._auxSig === auxSig) {
      return S.wallpaperStage;
    }
    const cover = S.current ? stageCoverSource(S.current) : '';
    const lyricColors = resolveLyricColors('detail');
    const effStyle = effectiveStyleName();
    return {
      _auxSig: auxSig,
      id: S.current ? identity(S.current) : 'wallpaper-idle',
      audioUrl: stageAudioUrl(),
      mode: effStyle,
      lines: (S.lyrics || []).map(line => {
        const auxText = [S.lyricShowTranslation ? line.translation : '', S.lyricShowRomaji ? line.romaji : ''].filter(Boolean).join('\n');
        return { timeMs: line.time, text: line.text, ...(auxText ? { translation: auxText } : {}), ...(line.words ? { words: line.words } : {}) };
      }),
      translationLines: (S.lyrics || [])
        .filter(line => (S.lyricShowTranslation && line.translation) || (S.lyricShowRomaji && line.romaji))
        .map(line => ({ timeMs: line.time, text: [S.lyricShowTranslation ? line.translation : '', S.lyricShowRomaji ? line.romaji : ''].filter(Boolean).join('\n') })),
      lyricColorMode: S.lyricColorMode.endsWith('gradient') ? 'custom-gradient' : 'custom-solid',
      lyricColors: { primary: lyricColors.primary, secondary: lyricColors.secondary, highlight: lyricColors.gradient ? lyricColors.secondary : lyricColors.highlight, glow: lyricColors.glow },
      name: S.current ? (S.current.name || '') : '',
      singer: S.current ? (S.current.artist || S.current.singer || '') : '',
      cover: cover ? new URL(cover, location.href).href : '',
      duration: S.duration || (S.current ? durationOf(S.current) : 0),
      lyricOffset: Number(S.lyricOffset) || 0,
      lyricScale: Math.max(0.55, Math.min(1.5, Number(S.lyricFontSize) || 1)),
      lyricLineSpacing: Math.max(0.85, Math.min(1.8, Number(S.lyricLineSpacing) || 1.2)),
      lyricMaxLines: Math.max(0, Math.min(10, Math.round(Number(S.lyricMaxLines) || 0))),
      resetCameraOnSong: S.stageResetCameraOnSong !== false,
      appearance: document.body.classList.contains('light-theme') ? 'light' : 'dark',
      bgImage: S.stageBgImage || '',
      bgOpacity: S.stageBgOpacity,
      bgMode: S.stageBgMode,
      bgBlur: S.stageBgBlur,
      bgScale: S.stageBgScale,
      wallpaperBgOpacity: S.wallpaperBgOpacity,
      wallpaperOverallOpacity: S.wallpaperOverallOpacity,
      topInset: 96,
      bottomInset: 140
    };
  }
  function wallpaperPayload(enabled) {
    const stageSnap = buildWallpaperStageSnapshot();
    S.wallpaperStage = stageSnap;
    const effStyle = effectiveStyleName();
    return {
      stage: stageSnap,
      clock: { positionMs: S.position, playing: !!S.playing },
      enabled: !!enabled,
      title: S.current ? (S.current.name || '') : '',
      artist: S.current ? (S.current.artist || S.current.singer || '') : '',
      cover: S.current ? (S.current.cover || '') : '',
      playing: !!S.playing,
      mode: effStyle,
      preset: effStyle === 'off' ? -1 : (Number(String(effStyle).replace('mine-', '')) || 0),
      opacity: 1,
      frameRate: 60,
      colors: overlayColors()
    };
  }
  function syncWallpaperUi() {
    // Wallpaper has its own desktop host; the application remains usable.
    document.body.classList.remove('wallpaper-mode');
    const ui = $('#wallpaper-ui');
    ui.classList.add('hidden');
    if (S.currentView?.name === 'settings-general') {
      const wpSwitch = document.querySelector('[data-setting-id="wallpaper-mode"]');
      if (wpSwitch) {
        wpSwitch.classList.toggle('on', !!S.wallpaperMode);
        wpSwitch.setAttribute('aria-checked', String(!!S.wallpaperMode));
      }
    }
    if (!S.wallpaperMode) return;
    $('#wallpaper-title').textContent = S.current ? (S.current.name || '未命名') : '尚未播放';
    $('#wallpaper-artist').textContent = S.current ? (S.current.artist || S.current.singer || '') : '选择一首歌，让画面铺满桌面';
    const lyric = lyricSnapshot();
    $('#wallpaper-lyric').textContent = lyric.text;
  }
  async function applyWallpaperMode(enabled) {
    if (!window.desktopWindow || !window.desktopWindow.setWallpaperMode) { notify('当前环境不支持全屏壁纸模式'); return; }
    try {
      const result = await window.desktopWindow.setWallpaperMode(!!enabled, wallpaperPayload(!!enabled));
      const active = !!(result && (result.enabled === true || (result.status && (result.status.enabled === true || result.status.active === true))));
      S.wallpaperMode = !!enabled && active;
      if (enabled && !active) notify('无法进入壁纸模式：' + ((result && (result.error || result.status && result.status.lastError)) || '系统不支持'));
      saveStore(); syncWallpaperUi();
      if (S.currentView?.name === 'settings-general') renderGeneralSettings();
      if (S.wallpaperMode) notify('壁纸模式已开启（支持无动效与随声绘色），可在设置或托盘菜单关闭');
    } catch (error) {
      S.wallpaperMode = false; saveStore(); syncWallpaperUi();
      if (S.currentView?.name === 'settings-general') renderGeneralSettings();
      notify('壁纸模式失败：' + error.message);
    }
  }
  function initRetainedPcModes() {
    if (!window.desktopWindow) return;
    if (window.desktopWindow.onWallpaperModeState) {
      try {
        window.desktopWindow.onWallpaperModeState(state => {
          const active = !!(state && (state.enabled === true || state.active === true));
          const changed = S.wallpaperMode !== active;
          S.wallpaperMode = active;
          syncWallpaperUi();
          if (changed && (S.currentView?.name === 'settings' || S.currentView?.name === 'settings-general')) {
            if (S.currentView.name === 'settings-general') renderGeneralSettings();
            else renderSettings();
          }
        });
      } catch (_) {}
    }
    if (window.desktopWindow.getWallpaperModeStatus) {
      window.desktopWindow.getWallpaperModeStatus().then(result => {
        const active = !!(result && result.status && (result.status.enabled === true || result.status.active === true));
        S.wallpaperMode = active; syncWallpaperUi();
        if (S.currentView?.name === 'settings-general') renderGeneralSettings();
      }).catch(() => {});
    }
  }

  /* ---------------- lyrics ---------------- */
  function parseLrc(text) {
    if (!text) return [];
    const rows = [];
    const offset = Number(String(text).match(/\[offset:([+-]?\d+)\]/i)?.[1]) || 0;
    const raw = String(text).split(/\r?\n/);
    const makeWord = (wStart, wDur, wText) => {
      const start = Math.max(0, Math.round(wStart));
      const dur = Math.max(20, Math.round(wDur));
      return { timeMs: start, durationMs: dur, startMs: start, endMs: start + dur, text: wText };
    };
    for (const line of raw) {
      const enhanced = line.match(/^\[(\d+),(\d+)\](.*)$/);
      if (enhanced) {
        const lineStart = Number(enhanced[1]) + offset;
        const payload = enhanced[3] || '';
        const words = [];
        const yrc = Array.from(payload.matchAll(/\((-?\d+),(-?\d+)(?:,-?\d+)?\)([^(\n]*)/g));
        const krc = Array.from(payload.matchAll(/<(-?\d+),(-?\d+)(?:,-?\d+)?>([^<\n]*)/g));
        const qrc = !yrc.length && !krc.length ? Array.from(payload.matchAll(/([^(\n]+)\((-?\d+),(-?\d+)\)/g)) : [];
        if (yrc.length) {
          for (const m of yrc) {
            const wStart = Number(m[1]) + offset;
            const wDur = Math.max(20, Number(m[2]) || 0);
            const wText = m[3] || '';
            if (wText) words.push(makeWord(wStart, wDur, wText));
          }
        } else if (krc.length) {
          for (const m of krc) {
            const wStart = lineStart + Number(m[1]);
            const wDur = Math.max(20, Number(m[2]) || 0);
            const wText = m[3] || '';
            if (wText) words.push(makeWord(wStart, wDur, wText));
          }
        } else if (qrc.length) {
          for (const m of qrc) {
            const wText = m[1] || '';
            const wStart = Number(m[2]) + offset;
            const wDur = Math.max(20, Number(m[3]) || 0);
            if (wText) words.push(makeWord(wStart, wDur, wText));
          }
        }
        const body = (words.length ? words.map(w => w.text).join('') : payload.replace(/[<(]-?\d+,-?\d+(?:,-?\d+)?[>)]/g, '')).trim();
        if (body) rows.push({ time: lineStart, text: body, words });
        continue;
      }
      const stamps = Array.from(line.matchAll(/\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]/g));
      if (!stamps.length) continue;
      const stripped = line.replace(/\[[^\]]*\]/g, '');
      const relWordMatches = Array.from(stripped.matchAll(/<(-?\d+),(-?\d+)(?:,-?\d+)?>([^<\n]*)/g));
      const inlineMatches = !relWordMatches.length ? Array.from(stripped.matchAll(/<(\d{1,3}):(\d{2}(?:[.:]\d{1,3})?)>([^<]*)/g)) : [];
      const body = stripped.replace(/<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>|<-?\d+,-?\d+(?:,-?\d+)?>/g, '').trim();
      if (!body) continue;
      for (const stamp of stamps) {
        const secRaw = String(stamp[2]).replace(':', '.');
        const time = (Number(stamp[1]) * 60 + Number(secRaw)) * 1000 + offset;
        if (!Number.isFinite(time)) continue;
        const words = [];
        if (relWordMatches.length) {
          for (const m of relWordMatches) {
            const wStart = time + Number(m[1]);
            const wDur = Math.max(20, Number(m[2]) || 0);
            const wText = m[3] || '';
            if (wText) words.push(makeWord(wStart, wDur, wText));
          }
        } else if (inlineMatches.length) {
          for (let wi = 0; wi < inlineMatches.length; wi += 1) {
            const m = inlineMatches[wi];
            const sec = Number(String(m[2]).replace(':', '.'));
            const wStart = (Number(m[1]) * 60 + sec) * 1000 + offset;
            const nextM = inlineMatches[wi + 1];
            const nextStart = nextM
              ? (Number(nextM[1]) * 60 + Number(String(nextM[2]).replace(':', '.'))) * 1000 + offset
              : (wStart + 360);
            const wText = m[3] || '';
            if (wText) words.push(makeWord(wStart, Math.max(20, nextStart - wStart), wText));
          }
        }
        rows.push({ time, text: body, words });
      }
    }
    return rows.sort((a, b) => a.time - b.time);
  }
  function mergeLyricAux(main, auxiliary, key) {
    if (!auxiliary || !auxiliary.length) return main;
    const exact = new Map();
    auxiliary.forEach(line => exact.set(Math.round(line.time / 100), line.text));
    return main.map(line => {
      let text = exact.get(Math.round(line.time / 100));
      if (!text) {
        let best = null, distance = 650;
        for (const candidate of auxiliary) {
          const diff = Math.abs(candidate.time - line.time);
          if (diff <= distance) { distance = diff; best = candidate; }
        }
        if (best && distance <= 650) text = best.text;
      }
      text = String(text || '').trim();
      if (!text || text === line.text || /^[\/\\\-—–_~·•\s]+$/.test(text)) return line;
      return Object.assign({}, line, { [key]: text });
    });
  }

  async function loadLyrics(song, token, retryCount = 0) {
    clearTimeout(loadLyrics.retryTimer);
    const retryStep = typeof retryCount === 'number' ? retryCount : (retryCount ? 1 : 0);
    if (!retryStep) { S.lyrics = []; S.lyricIndex = -1; renderDetailLyrics(); }
    const songKey = identity(song);
    const activeToken = Number.isFinite(Number(token)) && Number(token) > 0 ? Number(token) : S.resolveToken;
    const isStillCurrent = () => Boolean(S.current && S.resolveToken === activeToken && (identity(S.current) === songKey || S.matchedFromKey === songKey));
    const hasTimedLrc = value => /\[\d{1,3}:\d{2}|\[\d+,\d+\]/.test(String(value || ''));
    const hasWordTag = value => /[<(]-?\d+,\d+(?:,\d+)?[>)]|<\d{1,3}:\d{2}/.test(String(value || ''));
    const pickBestLyricText = (...candidates) => {
      const valid = candidates.filter(c => hasTimedLrc(c));
      const wordTimed = valid.find(c => hasWordTag(c));
      return wordTimed || valid[0] || candidates.find(Boolean) || '';
    };
    let lockedExactIdMatch = false;
    const normBody = s => String(s || '').replace(/[^\p{L}\p{N}]/gu, '').toLowerCase();
    const sameContentAsCurrent = candidateLines => {
      if (!S.lyrics.length || !candidateLines.length) return false;
      const refSet = new Set(S.lyrics.map(l => normBody(l.text)).filter(s => s.length >= 2));
      if (!refSet.size) return true;
      let hits = 0;
      const sample = Math.min(candidateLines.length, 14);
      for (let i = 0; i < sample; i += 1) {
        const b = normBody(candidateLines[Math.floor((i * candidateLines.length) / sample)].text);
        if (b && (refSet.has(b) || Array.from(refSet).some(r => r.includes(b) || b.includes(r)))) hits += 1;
      }
      return hits >= Math.max(2, Math.ceil(sample * 0.5));
    };
    const publish = payload => {
      if (!payload || !isStillCurrent()) return;
      const incomingCover = String(payload.coverUrl || payload.cover || '').trim();
      let coverUpdated = false;
      if (incomingCover && incomingCover !== rawCoverOf(song)) {
        propagateSongCover(song, incomingCover, { persistLists: true });
        coverUpdated = true;
      }
      let mainText = pickBestLyricText(payload.yrc, payload.lxlyric, payload.lyric);
      if (!hasTimedLrc(mainText) && payload.instrumental) {
        mainText = '[00:00.00]纯音乐，请欣赏';
      }
      const main = parseLrc(mainText);
      const translated = parseLrc(payload.tlyric || payload.ytlrc || '');
      const romanized = parseLrc(payload.rlyric || payload.romalrc || payload.yromalrc || payload.roma || '');
      if (!main.length && !translated.length && !romanized.length) {
        if (coverUpdated) pushStageMetadata();
        return;
      }
      const prevTrans = S.lyrics.filter(l => l.translation).map(l => ({ time: l.time, text: l.translation }));
      const prevRoma = S.lyrics.filter(l => l.romaji).map(l => ({ time: l.time, text: l.romaji }));
      const incomingExact = Boolean(payload.exactIdMatch && main.length);
      let lines = S.lyrics;
      let mainReplaced = false;
      if (incomingExact) {
        const prevHasWords = S.lyrics.some(l => Array.isArray(l.words) && l.words.length > 1);
        const mainHasWords = main.some(l => Array.isArray(l.words) && l.words.length > 1);
        const same = sameContentAsCurrent(main);
        lines = (prevHasWords && !mainHasWords && same) ? S.lyrics : main;
        mainReplaced = S.lyrics.length > 0 && !same;
        lockedExactIdMatch = true;
      } else if (lockedExactIdMatch) {
        const prevHasWords = S.lyrics.some(l => Array.isArray(l.words) && l.words.length > 1);
        const mainHasWords = main.some(l => Array.isArray(l.words) && l.words.length > 1);
        if (mainHasWords && !prevHasWords && sameContentAsCurrent(main)) {
          lines = main;
        }
      } else if (!S.lyrics.length || (main.length > S.lyrics.length && (payload._verified || !S.lyrics.length))) {
        mainReplaced = S.lyrics.length > 0 && !sameContentAsCurrent(main);
        lines = main;
      }
      const effTrans = translated.length ? translated : (mainReplaced ? [] : prevTrans);
      const effRoma = romanized.length ? romanized : (mainReplaced ? [] : prevRoma);
      S.lyrics = mergeLyricAux(mergeLyricAux(lines, effTrans, 'translation'), effRoma, 'romaji');
      S.lyricIndex = -1;
      updateSmartStage(true);
      refreshAutoMixPlan();
      renderDetailLyrics(); syncLyric(true); pushStageMetadata(); pushDesktopLyrics(true);
    };
    const canQueryPublicAssets = Boolean(window.lxMusic && typeof window.lxMusic.songAssets === 'function' && song && song.name);
    const publicPending = canQueryPublicAssets && song.provider !== 'local'
      ? window.lxMusic.songAssets(song).then(res => publish(res ? { ...res, _verified: true } : res)).catch(() => {})
      : Promise.resolve();
    // 网易云歌曲并发直连本地 /api/lyric，150ms 内秒出，不再串行等待自定义音源返回后再查。
    const directWyPending = (song.provider !== 'local' && (songSource(song) === 'wy' || song.provider === 'netease'))
      ? getJson('/api/lyric?id=' + encodeURIComponent(song.id)).then(data => {
          const directText = pickBestLyricText(data && data.yrc, data && data.lyric, data && data.lrc);
          const directTrans = (data && (data.ytlrc || data.tlyric || '')) || '';
          const directRoma = (data && (data.yromalrc || data.romalrc || data.roma || '')) || '';
          if (hasTimedLrc(directText)) {
            publish({ lyric: directText, tlyric: directTrans, romalrc: directRoma, exactIdMatch: true });
          }
          return data;
        }).catch(() => null)
      : Promise.resolve(null);
    let payload = null;
    try {
      payload = song.provider === 'local' && song.localFileId
        ? await window.desktopWindow.readLocalMusicLyric(song.localFileId)
        : await window.lxMusic.lyric(song, S.quality);
    } catch (_) {}
    let text = payload ? pickBestLyricText(payload.yrc, payload.lxlyric, payload.lyric) : '';
    let translation = payload && (payload.tlyric || payload.ytlrc || '');
    let romaji = payload && (payload.rlyric || payload.romalrc || payload.yromalrc || payload.roma || '');
    let exactIdMatch = Boolean(payload && payload.exactIdMatch);
    const directWy = await directWyPending;
    if (directWy && (!hasTimedLrc(text) || !hasWordTag(text) || !romaji)) {
      text = pickBestLyricText(directWy.yrc, text, directWy.lyric, directWy.lrc);
      translation = translation || (directWy.ytlrc || directWy.tlyric || '');
      romaji = romaji || (directWy.yromalrc || directWy.romalrc || directWy.roma || '');
      if (hasTimedLrc(text)) exactIdMatch = true;
    }
    publish({ ...(payload || {}), lyric: text, tlyric: translation, romalrc: romaji, exactIdMatch });
    await publicPending;
    if (!isStillCurrent()) return;
    if (canQueryPublicAssets && (!S.lyrics.length || !rawCoverOf(song))) {
      try {
        const fallbackAssets = await window.lxMusic.songAssets(song);
        if (isStillCurrent() && fallbackAssets) publish(fallbackAssets);
      } catch (_) {}
    }
    if (!isStillCurrent()) return;
    // 首轮若因短暂网络抖动未拿到歌词，最多自动静默重试 2 次（1.2s / 3.2s），彻底消除"首播无歌词、切歌再切回才有"
    if (retryStep < 2 && song.provider !== 'local' && !S.lyrics.length) {
      const delay = retryStep === 0 ? 1200 : 3200;
      loadLyrics.retryTimer = setTimeout(() => {
        if (isStillCurrent() && !S.lyrics.length) loadLyrics(S.current, activeToken, retryStep + 1);
      }, delay);
    }
  }
  function renderDetailLyrics() {
    const root = $('#detail-lyrics');
    root.replaceChildren();
    if (!S.lyrics.length) {
      const hint = h('div', 'lyric-line current', S.current ? '暂无歌词 · 正在聆听' : '选择一首歌');
      root.appendChild(hint); return;
    }
    S.lyrics.forEach((line, index) => {
      const node = h('div', 'lyric-line');
      node.dataset.index = String(index);
      node.appendChild(h('span', 'lyric-main', line.text));
      if (S.lyricShowTranslation && line.translation) node.appendChild(h('span', 'trans', line.translation));
      if (S.lyricShowRomaji && line.romaji) node.appendChild(h('span', 'romaji', line.romaji));
      node.onclick = () => seekTo(Math.max(0, line.time - (Number(S.lyricOffset) || 0)));
      root.appendChild(node);
    });
  }
  function syncLyric(force) {
    if (!S.lyrics.length) return;
    const target = (Number(S.position) || 0) + (Number(S.lyricOffset) || 0);
    const index = findLyricIndexAt(target);
    if (!force && index === S.lyricIndex) return;
    S.lyricIndex = index;
    const lines = $$('#detail-lyrics .lyric-line');
    lines.forEach((node, i) => {
      const distance = Math.abs(i - index);
      node.classList.toggle('current', i === index);
      node.classList.toggle('near', distance <= 2 && i !== index);
      node.style.opacity = i === index ? '1' : distance <= 2 ? '.92' : distance <= 5 ? '.5' : distance <= 8 ? '.16' : '0';
    });
    const current = lines[index];
    if (current && S.detailOpen) {
      const box = $('#detail-body');
      const offset = box.clientHeight / 2 - (current.offsetTop + current.clientHeight / 2);
      $('#detail-lyrics').style.transform = 'translateY(' + offset + 'px)';
    }
    pushDesktopLyrics(true);
    if (S.wallpaperMode) syncWallpaperUi();
  }

  /* ---------------- data loaders ---------------- */
  let syncLibraryRefresh = null;
  function refreshSyncedLibrary(syncPayload) {
    if (syncLibraryRefresh) return syncLibraryRefresh;
    syncLibraryRefresh = (async () => {
      S.libraryRevision = (S.libraryRevision || 0) + 1;
      const [library, sources] = await Promise.all([
        window.desktopWindow.listBuiltInPlaylists(), window.lxMusic.sources()
      ]);
      if (!library || library.ok === false || !Array.isArray(library.playlists)) throw new Error('同步后读取曲库失败');
      S.library = library.playlists;
      S.sources = sources.sources || [];
      S.activeSourceId = sources.activeId || '';
      await hydrateFavoritesFromLibrary(S.library, true);
      if (S.currentView?.name === 'playlist' && S.currentView.kind === 'builtin') {
        delete S.currentView.tracks;
      }
      renderCurrent();
      const visibleCount = S.library.filter(item => !item.isFavorite && item.name !== '我喜欢的' && item.name !== '我的收藏').length;
      notify((syncPayload?.autoSync ? '已自动同步歌单：' : '同步已保存：') + visibleCount + ' 个歌单，我的收藏 ' + S.favorites.length + ' 首');
    })().finally(() => { syncLibraryRefresh = null; });
    return syncLibraryRefresh;
  }
  // 每日三十首：日期种子确定性洗牌（与移动端同一规则）。
  function dailyShuffle(songs, dayNumber) {
    let state = (dayNumber ^ 0x9E3779B9) >>> 0;
    const next = () => { state = (state + 0x6D2B79F5) | 0; let t = Math.imul(state ^ (state >>> 15), 1 | state); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
    const pool = songs.slice(0, 60);
    for (let i = pool.length - 1; i > 0; i--) { const j = Math.floor(next() * (i + 1)); const t = pool[i]; pool[i] = pool[j]; pool[j] = t; }
    return pool.slice(0, 30);
  }
  function chartConcept(name) {
    if (!name) return null;
    if (name.includes('飙升') || name.includes('上升')) return '飙升榜';
    if (name.includes('新歌')) return '新歌榜';
    if (name.includes('热歌')) return '热歌榜';
    if (name.includes('原创')) return '原创榜';
    return null;
  }
  function mergeRoundRobin(lists, key) {
    const out = [], seen = new Set();
    for (let round = 0; true; round++) {
      let added = false;
      for (const list of lists) if (round < list.length) {
        if (round + 1 < list.length) added = true;
        const item = list[round], k = key(item);
        if (!seen.has(k)) { seen.add(k); out.push(item); }
      }
      if (!added) return out;
    }
  }
  const IGNORED_ARTISTS = new Set(['未知歌手', '本地文件', '未知', '未知艺人', '群星', '佚名', 'various artists', 'unknown', 'unknown artist']);
  function splitArtists(raw) {
    if (!raw) return [];
    return String(raw)
      .split(/\s*(?:\/|、|&|,|，|;|；|\bfeat\.?\b|\bft\.?\b)\s*/i)
      .map(name => name.trim())
      .filter(name => name && name.length <= 42 && !IGNORED_ARTISTS.has(name.toLowerCase()));
  }
  function songHabitKey(song) {
    if (!song) return '';
    const title = String(song.name || '')
      .toLowerCase()
      .replace(/[\(\（\[\【][^\)\）\]\】]*[\)\）\]\】]/g, '')
      .replace(/[\s\-_·.,，。!?！？'"`~～:：;；]+/g, '')
      .trim();
    const rawArtist = splitArtists(song.artist || song.singer)[0] || String(song.artist || song.singer || '').split(/[\/、,&;，]+/)[0] || '';
    const artist = normArtistToken(rawArtist);
    return title ? (title + '|' + artist) : identity(song);
  }
  function buildListeningProfile(extraTracks) {
    const artistScores = new Map();
    const sourceScores = new Map();
    const recentLast5Keys = new Set();
    const favoriteKeys = new Set();
    const dislikedSet = new Set(S.dislikedKeys || []);
    const blockedNorms = blockedArtistNormSet();
    const addTrackWeight = (song, weight, bucket) => {
      if (!song || isSongHidden(song, dislikedSet, blockedNorms)) return;
      const src = songSource(song);
      if (SEARCH_SOURCES.includes(src)) {
        sourceScores.set(src, (sourceScores.get(src) || 0) + weight);
      }
      const names = splitArtists(song.artist || song.singer);
      names.forEach((name, idx) => {
        const key = normArtistToken(name);
        if (!key || blockedNorms.has(key)) return;
        const factor = idx === 0 ? 1 : 0.65;
        let entry = artistScores.get(key);
        if (!entry) {
          entry = { artist: name, score: 0, favCount: 0, recentCount: 0, playlistCount: 0 };
          artistScores.set(key, entry);
        }
        entry.score += weight * factor;
        if (bucket === 'fav') entry.favCount += 1;
        else if (bucket === 'recent') entry.recentCount += 1;
        else if (bucket === 'playlist') entry.playlistCount += 1;
      });
    };
    const habits = currentArtistHabitScores();
    for (const [artist, scoreDelta] of Object.entries(habits)) {
      const key = normArtistToken(artist);
      if (!key || blockedNorms.has(key)) continue;
      let entry = artistScores.get(key);
      if (!entry) {
        entry = { artist, score: 0, favCount: 0, recentCount: 0, playlistCount: 0 };
        artistScores.set(key, entry);
      }
      entry.score += scoreDelta;
    }
    const favorites = mergeTrackArrays(S.favorites, allSyncedPlatformFavorites());
    const recent = mergeTrackArrays(S.recentlyPlayed, S.huaweiRecentTracks);
    recent.slice(0, 5).forEach(song => {
      const id = identity(song), hk = songHabitKey(song);
      if (id) recentLast5Keys.add(id);
      if (hk) recentLast5Keys.add(hk);
    });
    const favArtistCounts = new Map();
    favorites.forEach((song) => {
      const id = identity(song), hk = songHabitKey(song);
      if (id) favoriteKeys.add(id);
      if (hk) favoriteKeys.add(hk);
      if (!song || isSongHidden(song, dislikedSet, blockedNorms)) return;
      const src = songSource(song);
      if (src) sourceScores.set(src, (sourceScores.get(src) || 0) + 1.5);
      for (const name of splitArtists(song.artist || song.singer)) {
        const key = normArtistToken(name);
        if (!key || blockedNorms.has(key)) continue;
        favArtistCounts.set(key, { artist: name, count: ((favArtistCounts.get(key)?.count) || 0) + 1 });
      }
    });
    // 对静态收藏做对数饱和封顶，避免旧收藏永久压倒实时听歌习惯
    for (const [key, info] of favArtistCounts.entries()) {
      let entry = artistScores.get(key);
      if (!entry) {
        entry = { artist: info.artist, score: 0, favCount: 0, recentCount: 0, playlistCount: 0 };
        artistScores.set(key, entry);
      }
      entry.favCount += info.count;
      entry.score += Math.log1p(info.count) * 4.8;
    }
    recent.forEach((song, idx) => {
      const recencyBoost = Math.pow(0.88, Math.min(idx, 30));
      addTrackWeight(song, 2.6 * (1 + 0.9 * recencyBoost), 'recent');
    });
    const playlistTracks = [];
    (Array.isArray(S.library) ? S.library : []).forEach(pl => {
      if (pl && !pl.isFavorite && pl.name !== '我喜欢的' && pl.name !== '我的收藏' && Array.isArray(pl.tracks)) {
        playlistTracks.push(...pl.tracks);
      }
    });
    if (Array.isArray(S.librarySampleTracks)) playlistTracks.push(...S.librarySampleTracks);
    if (Array.isArray(extraTracks)) playlistTracks.push(...extraTracks);
    playlistTracks.forEach(song => addTrackWeight(song, 1, 'playlist'));
    const ranked = Array.from(artistScores.values())
      .filter(entry => entry.score > 0.3 && !blockedNorms.has(normArtistToken(entry.artist)))
      .sort((a, b) => (
        b.score - a.score || b.favCount - a.favCount || b.recentCount - a.recentCount
      ));
    let preferredSource = 'wy';
    let bestSrcScore = -1;
    for (const [src, sc] of sourceScores) {
      if (sc > bestSrcScore) { bestSrcScore = sc; preferredSource = src; }
    }
    const artistMeta = new Map();
    ranked.forEach(entry => artistMeta.set(entry.artist.toLowerCase(), entry));
    return {
      topArtists: ranked.map(entry => entry.artist),
      artistMeta,
      preferredSource,
      recentLast5Keys,
      favoriteKeys,
      hasHistory: ranked.length > 0
    };
  }
  async function sampleBuiltInPlaylistTracks(playlists) {
    if (!window.desktopWindow || typeof window.desktopWindow.readBuiltInPlaylist !== 'function') return [];
    const candidates = (Array.isArray(playlists) ? playlists : [])
      .filter(pl => pl && !pl.isFavorite && pl.name !== '我喜欢的' && pl.name !== '我的收藏' && (pl.trackCount || 0) > 0)
      .slice(0, 4);
    if (!candidates.length) return [];
    const pages = await Promise.all(candidates.map(pl =>
      window.desktopWindow.readBuiltInPlaylist(pl.id, { offset: 0, limit: 60 })
        .then(res => (res && Array.isArray(res.tracks) ? res.tracks : []))
        .catch(() => [])
    ));
    return pages.flat();
  }
  async function enrichFeedWithHabits(feed, extraTracks, customSearchFn) {
    if (!feed || typeof feed !== 'object') return feed;
    const dislikedSet = new Set(S.dislikedKeys || []);
    const blockedNorms = blockedArtistNormSet();
    const notHidden = s => !isSongHidden(s, dislikedSet, blockedNorms);
    if (!Array.isArray(feed.baseDailySongs)) feed.baseDailySongs = (feed.dailySongs || []).slice();
    feed.baseDailySongs = feed.baseDailySongs.filter(notHidden);
    if (Array.isArray(feed.newSongs)) feed.newSongs = feed.newSongs.filter(notHidden);
    const profile = buildListeningProfile(extraTracks);
    const runSearch = typeof customSearchFn === 'function' ? customSearchFn : (window.lxMusic && typeof window.lxMusic.search === 'function' ? payload => window.lxMusic.search(payload) : null);
    if (!profile.topArtists.length || !runSearch) {
      feed.personalized = false;
      feed.topArtists = [];
      feed.forYou = [];
      feed.dailySongs = feed.baseDailySongs.filter(notHidden).slice(0, 30);
      if (feed.daily) {
        feed.daily.count = feed.dailySongs.length;
        feed.daily.cover = (feed.dailySongs[0] || {}).cover || feed.daily.cover || '';
      }
      return feed;
    }
    const algoSeed = Math.max(0, Math.floor(Number(S.algoRefreshSeed) || 0));
    const liveSlot = Math.floor(Date.now() / 7200000) + algoSeed;
    let top3 = profile.topArtists.slice(0, 3);
    if (profile.topArtists.length > 3) {
      const pool = profile.topArtists.slice(0, Math.min(9, profile.topArtists.length));
      const anchor = pool[liveSlot % Math.min(2, pool.length)];
      const rest = pool.filter(name => name !== anchor);
      const offset = liveSlot % rest.length;
      const rotated = rest.slice(offset).concat(rest.slice(0, offset));
      top3 = [anchor, ...rotated.slice(0, 2)];
    }
    const fallbackSrc = profile.preferredSource === 'wy' ? 'tx' : 'wy';
    const searchPage = (liveSlot % 3) + 1;
    const searchArtist = async artist => {
      const targetNorm = normArtistToken(artist);
      const fetchOnce = async (source, pageNum) => {
        const res = await runSearch({ query: artist, source, page: pageNum, limit: 12, type: 'music' });
        const list = Array.isArray(res && res.items) ? res.items : (Array.isArray(res && res.list) ? res.list : []);
        return list.filter(song => {
          if (!song || !(song.id || song.hash || song.mid) || !song.name) return false;
          if (isSongHidden(song, dislikedSet, blockedNorms)) return false;
          if (JUNK_TITLE_RE.test(song.name)) return false;
          const dur = Number(song.durationMs || song.duration || 0);
          if (dur > 0 && (dur < 45000 || dur > 720000)) return false;
          const artists = splitArtists(song.artist || song.singer);
          return !artists.length || artists.some(a => normArtistToken(a) === targetNorm);
        }).map(song => Object.assign({}, song, {
          source: song.source || source,
          artist: song.artist || song.singer || artist
        }));
      };
      try {
        const primary = await fetchOnce(profile.preferredSource, searchPage);
        if (primary.length) return primary;
        if (searchPage > 1) {
          const fallbackPage1 = await fetchOnce(profile.preferredSource, 1);
          if (fallbackPage1.length) return fallbackPage1;
        }
      } catch (_) {}
      try {
        return await fetchOnce(fallbackSrc, 1);
      } catch (_) { return []; }
    };
    const perArtistRaw = await Promise.all(top3.map(artist => searchArtist(artist)));
    // 协同过滤发现：优先当前/最近听歌 + 时段轮换收藏种子，注入实时探索与 48h 避让
    let collabSongs = [];
    const liveHomeExcludes = loadLiveRecExclusions(true);
    if (window.lxMusic && typeof window.lxMusic.personalizedMix === 'function') {
      const recentClean = mergeTrackArrays(S.recentlyPlayed, S.huaweiRecentTracks).filter(s => s && s.name && s.source !== 'local' && s.provider !== 'local' && notHidden(s));
      const favClean = mergeTrackArrays(S.favorites, allSyncedPlatformFavorites()).filter(s => s && s.name && s.source !== 'local' && s.provider !== 'local' && notHidden(s));
      const favShift = favClean.length ? (Math.abs(liveSlot * 3) % favClean.length) : 0;
      const favRot = favShift > 0 ? favClean.slice(favShift).concat(favClean.slice(0, favShift)) : favClean;
      const seedPool = [
        ...(S.current && S.current.source !== 'local' && notHidden(S.current) ? [S.current] : []),
        ...recentClean.slice(0, 4),
        ...favRot.slice(0, 8),
        ...recentClean.slice(4, 8)
      ];
      if (seedPool.length) {
        const uniqueSeeds = [];
        const seenSeed = new Set();
        for (let i = 0; i < seedPool.length && uniqueSeeds.length < 12; i++) {
          const cand = seedPool[i];
          const k = identity(cand) || songHabitKey(cand);
          if (k && !seenSeed.has(k)) { seenSeed.add(k); uniqueSeeds.push(cand); }
        }
        try {
          const mix = await window.lxMusic.personalizedMix({
            seeds: uniqueSeeds,
            excludeKeys: [...(S.dislikedKeys || []), ...profile.recentLast5Keys, ...liveHomeExcludes],
            blockedArtists: S.blockedArtists || [],
            artistScores: currentArtistHabitScores(),
            seedOffset: liveSlot,
            limit: 32
          });
          collabSongs = (mix && Array.isArray(mix.items))
            ? mix.items.filter(notHidden).map(s => Object.assign({}, s, { recommendReason: s.recommendReason || s.recommendationReason || '猜你喜欢' }))
            : [];
        } catch (_) {}
      }
    }
    const freshByArtist = [];
    if (collabSongs.length) freshByArtist.push(seededShuffle(collabSongs, liveSlot * 193 + 11));
    const reservePlayed = [];
    top3.forEach((artist, artistIdx) => {
      const meta = profile.artistMeta.get(artist.toLowerCase()) || { favCount: 0, recentCount: 0 };
      const fresh = [];
      let rawList = perArtistRaw[artistIdx] || [];
      if (rawList.length > 1) {
        rawList = seededShuffle(rawList, liveSlot * 131 + artistIdx * 97 + 7);
      }
      rawList.forEach((song, itemIdx) => {
        const reason = meta.favCount > 0 && (meta.recentCount === 0 || itemIdx % 3 === 1)
          ? '收藏偏好'
          : ('常听 · ' + artist);
        const tagged = Object.assign({}, song, { recommendReason: reason });
        const inLast5 = profile.recentLast5Keys.has(identity(tagged)) || profile.recentLast5Keys.has(songHabitKey(tagged));
        if (inLast5) reservePlayed.push(tagged);
        else fresh.push(tagged);
      });
      freshByArtist.push(fresh);
    });
    const artistCap = new Map();
    const dedup = (items, seenIds, seenHabits, maxPerArtist = 2) => {
      const out = [];
      for (const song of items) {
        if (!song || isSongHidden(song, dislikedSet, blockedNorms)) continue;
        const id = identity(song), hk = songHabitKey(song);
        if ((id && seenIds.has(id)) || (hk && seenHabits.has(hk))) continue;
        const artKey = normArtistToken(splitArtists(song.artist || song.singer)[0] || '');
        if (maxPerArtist > 0 && artKey && (artistCap.get(artKey) || 0) >= maxPerArtist) continue;
        if (id) seenIds.add(id);
        if (hk) seenHabits.add(hk);
        if (artKey) artistCap.set(artKey, (artistCap.get(artKey) || 0) + 1);
        out.push(song);
      }
      return out;
    };
    const seenIds = new Set(), seenHabits = new Set();
    const interleaved = dedup(mergeRoundRobin(freshByArtist, song => identity(song) || songHabitKey(song)), seenIds, seenHabits);
    if (interleaved.length < 14) {
      const topSet = new Set(top3.map(a => a.toLowerCase()));
      const localMatches = [...(S.favorites || []), ...(feed.newSongs || [])].filter(song => {
        if (!song || song.source === 'local' || song.provider === 'local') return false;
        const matched = splitArtists(song.artist || song.singer).find(a => topSet.has(a.toLowerCase()));
        return !!matched && !profile.recentLast5Keys.has(identity(song)) && !profile.recentLast5Keys.has(songHabitKey(song));
      }).map(song => {
        const matched = splitArtists(song.artist || song.singer).find(a => topSet.has(a.toLowerCase())) || top3[0];
        const isFav = profile.favoriteKeys.has(identity(song)) || profile.favoriteKeys.has(songHabitKey(song));
        return Object.assign({}, song, { recommendReason: isFav ? '收藏偏好' : ('常听 · ' + matched) });
      });
      interleaved.push(...dedup(localMatches, seenIds, seenHabits));
    }
    if (interleaved.length < 12 && reservePlayed.length) {
      interleaved.push(...dedup(reservePlayed, seenIds, seenHabits));
    }
    if (!interleaved.length) {
      feed.personalized = false;
      feed.topArtists = [];
      feed.forYou = [];
      return feed;
    }
    const orderedInterleaved = seededShuffle(interleaved, liveSlot * 257 + 19);
    const unseenFirst = orderedInterleaved.filter(s => !liveHomeExcludes.has(identity(s)) && !liveHomeExcludes.has(songHabitKey(s)));
    const seenFallback = orderedInterleaved.filter(s => liveHomeExcludes.has(identity(s)) || liveHomeExcludes.has(songHabitKey(s)));
    const finalOrdered = unseenFirst.concat(seenFallback);
    feed.forYou = finalOrdered.slice(0, 16);
    homeFeedFetchedAt = Date.now();
    homeFeedDayKey = Math.floor(homeFeedFetchedAt / 86400000);
    if (feed.forYou.length) recordHomeShownSongs(feed.forYou);
    const forYouSeenIds = new Set(feed.forYou.map(identity).filter(Boolean));
    const forYouSeenHabits = new Set(feed.forYou.map(songHabitKey).filter(Boolean));
    // 每日三十首：严格避开「猜你喜欢」已展示曲目，优先从新歌尾段取平台探索曲目，避免与「新歌速递」前排重复。
    const remainingPersonal = finalOrdered.slice(16).filter(s => {
      const id = identity(s), hk = songHabitKey(s);
      return !(id && forYouSeenIds.has(id)) && !(hk && forYouSeenHabits.has(hk));
    });
    const personalPicks = remainingPersonal.slice(0, 18);
    const dailySeenIds = new Set([...forYouSeenIds, ...personalPicks.map(identity).filter(Boolean)]);
    const dailySeenHabits = new Set([...forYouSeenHabits, ...personalPicks.map(songHabitKey).filter(Boolean)]);
    const tailNew = (feed.newSongs || []).length > 22 ? [...feed.newSongs.slice(20), ...feed.newSongs.slice(0, 20)] : (feed.newSongs || []);
    let platformFresh = [];
    const platformReserve = [];
    for (const song of [...tailNew, ...(feed.baseDailySongs || [])]) {
      if (!notHidden(song)) continue;
      const id = identity(song), hk = songHabitKey(song);
      if ((id && dailySeenIds.has(id)) || (hk && dailySeenHabits.has(hk))) continue;
      if (id) dailySeenIds.add(id);
      if (hk) dailySeenHabits.add(hk);
      if (profile.recentLast5Keys.has(id) || profile.recentLast5Keys.has(hk)) platformReserve.push(song);
      else platformFresh.push(song);
    }
    if (platformFresh.length > 1) {
      platformFresh = seededShuffle(platformFresh, liveSlot * 389 + 41);
    }
    const platformPicks = [...platformFresh, ...platformReserve].slice(0, Math.max(0, 30 - personalPicks.length));
    const blendedDaily = [];
    let pi = 0, fi = 0;
    while ((pi < personalPicks.length || fi < platformPicks.length) && blendedDaily.length < 30) {
      for (let k = 0; k < 2 && pi < personalPicks.length && blendedDaily.length < 30; k++) blendedDaily.push(personalPicks[pi++]);
      for (let k = 0; k < 3 && fi < platformPicks.length && blendedDaily.length < 30; k++) blendedDaily.push(platformPicks[fi++]);
    }
    feed.dailySongs = blendedDaily;
    // 新歌速递前置未在猜你喜欢/每日三十首中出现的新歌，保证三板块几乎零重复。
    const usedInRec = new Set([...forYouSeenHabits, ...blendedDaily.map(songHabitKey).filter(Boolean)]);
    if (Array.isArray(feed.newSongs) && feed.newSongs.length) {
      const visibleNew = feed.newSongs.filter(notHidden);
      feed.newSongs = [
        ...visibleNew.filter(s => !usedInRec.has(songHabitKey(s))),
        ...visibleNew.filter(s => usedInRec.has(songHabitKey(s)))
      ];
    }
    feed.personalized = true;
    feed.topArtists = [...top3, ...profile.topArtists.filter(a => !top3.includes(a))].slice(0, 6);
    if (feed.daily) {
      feed.daily.count = blendedDaily.length;
      const firstCovered = blendedDaily.find(s => rawCoverOf(s));
      feed.daily.cover = rawCoverOf(firstCovered) || feed.daily.cover || '';
    }
    return feed;
  }
  async function loadMergedFeed(options) {
    const opts = options || {};
    const platforms = ['wy', 'tx', 'kw', 'kg'];
    if (S.huaweiStatus && (S.huaweiStatus.digestConfigured || S.huaweiStatus.loggedIn)) {
      platforms.push('hw');
    }
    const parts = await Promise.all(platforms.map(p => window.lxMusic.homeLite(p).catch(() => null)));
    const ok = parts.filter(Boolean);
    if (!ok.length) throw new Error('所有平台的首页都暂不可用');
    const playlistKey = item => (item.source || '') + ':' + item.id;
    const songKeyFn = song => song.source + ':' + song.id;
    const recommend = mergeRoundRobin(ok.map(part => part.recommend || []), playlistKey);
    const hot = mergeRoundRobin(ok.map(part => part.hot || []), playlistKey);
    // 榜单大融合：同概念合并成一个多来源榜单（无角标），其余榜单保留各自角标。
    const charts = [], concepts = new Map();
    for (const part of ok) for (const chart of part.charts || []) {
      const concept = chartConcept(chart.name);
      if (!concept) { charts.push(chart); continue; }
      const mergedItem = concepts.get(concept);
      if (mergedItem) {
        if (!mergedItem.cover && chart.cover) mergedItem.cover = chart.cover;
        mergedItem.count = (mergedItem.count || 0) + (chart.count || 0);
        mergedItem.playCount = (mergedItem.playCount || 0) + (chart.playCount || 0);
        mergedItem.parts.push(chart);
      } else {
        const entry = { id: 'merged-' + concept, name: concept, cover: chart.cover, count: chart.count || 0, playCount: chart.playCount || 0, kind: chart.kind, period: chart.period, parts: [chart] };
        concepts.set(concept, entry); charts.push(entry);
      }
    }
    // 跨平台新歌按规范化歌名+主歌手去重，并过滤不感兴趣与已屏蔽歌手，避免四平台同一热歌重复。
    const rawNewSongs = mergeRoundRobin(ok.map(part => part.newSongs || []), songKeyFn);
    const dislikedSet = new Set(S.dislikedKeys || []);
    const blockedNorms = blockedArtistNormSet();
    const seenNewHabit = new Set();
    const newSongs = [];
    for (const s of rawNewSongs) {
      if (isSongHidden(s, dislikedSet, blockedNorms)) continue;
      const hk = songHabitKey(s) || identity(s);
      if (hk && seenNewHabit.has(hk)) continue;
      if (hk) seenNewHabit.add(hk);
      newSongs.push(s);
    }
    // 补齐所有榜单封面：优先融合子榜封面，其次取歌单/新歌不重复真实封面。
    const fallbackChartCovers = [
      ...recommend.map(p => p && p.cover).filter(Boolean),
      ...hot.map(p => p && p.cover).filter(Boolean),
      ...newSongs.map(s => rawCoverOf(s)).filter(Boolean)
    ];
    const usedChartCovers = new Set(charts.map(c => c && c.cover).filter(Boolean));
    let chartFallbackIdx = 0;
    for (const chart of charts) {
      if (!chart.cover && Array.isArray(chart.parts)) {
        const pc = chart.parts.find(p => p && p.cover);
        if (pc) chart.cover = pc.cover;
      }
      if (!chart.cover && fallbackChartCovers.length) {
        let picked = fallbackChartCovers.find(u => !usedChartCovers.has(u));
        if (!picked) picked = fallbackChartCovers[(chartFallbackIdx++) % fallbackChartCovers.length];
        chart.cover = picked;
        usedChartCovers.add(picked);
      }
    }
    const dayNumber = Math.floor(Date.now() / 86400000) + (Number(S.algoRefreshSeed) || 0) * 7919;
    const bannerCharts = charts.length > 5 ? seededShuffle(charts, dayNumber + 1301).slice(0, 5) : charts.slice(0, 5);
    const coveredPool = [...recommend, ...hot, ...charts].filter(pl => pl && pl.cover);
    const usedCatCovers = new Set();
    const categoryItems = [], categorySeen = new Set();
    let catCoverCursor = 0;
    for (const part of ok) for (const tag of part.categories || []) {
      const name = typeof tag.name === 'string' ? tag.name : '';
      if (!name || categorySeen.has(name)) continue;
      categorySeen.add(name);
      let catCover = String(tag.cover || tag.pic || '').trim();
      if (!catCover && coveredPool.length) {
        const matched = coveredPool.find(pl => !usedCatCovers.has(pl.cover) && String(pl.name || '').includes(name));
        if (matched) {
          catCover = matched.cover;
          usedCatCovers.add(catCover);
        } else {
          const candidate = coveredPool.find(pl => !usedCatCovers.has(pl.cover)) || coveredPool[catCoverCursor % coveredPool.length];
          catCoverCursor += 1;
          if (candidate && candidate.cover) {
            catCover = candidate.cover;
            usedCatCovers.add(catCover);
          }
        }
      }
      categoryItems.push({ id: 'category-' + name, name, cover: catCover, count: 0, playCount: 0, request: { source: part.source || 'wy', type: 'hot', category: name } });
    }
    const tailFirstNew = newSongs.length > 22 ? [...newSongs.slice(20), ...newSongs.slice(0, 20)] : newSongs;
    const dailySongs = dailyShuffle(tailFirstNew, dayNumber);
    const firstDailyCover = rawCoverOf(dailySongs.find(s => rawCoverOf(s))) || (coveredPool[0] && coveredPool[0].cover) || '';
    const daily = { id: 'daily-30', name: '每日三十首', cover: firstDailyCover, count: dailySongs.length, playCount: 0 };
    const sections = [
      { id: 'playlists', title: '推荐歌单', kind: 'playlist', items: recommend },
      { id: 'charts', title: '排行榜', kind: 'playlist', items: charts },
      { id: 'hot', title: '热门歌单', kind: 'playlist', items: hot },
      { id: 'category', title: '歌单分类', kind: 'playlist', items: categoryItems },
    ];
    const feed = { source: 'all', sections, playlists: recommend, newSongs, charts, bannerCharts, daily, dailySongs, baseDailySongs: dailySongs.slice(), forYou: [], personalized: false, topArtists: [] };
    if (opts.preservedAlgo) {
      const keepPrev = s => !isSongHidden(s, dislikedSet, blockedNorms);
      feed.forYou = (opts.preservedAlgo.forYou || []).filter(keepPrev);
      feed.dailySongs = (opts.preservedAlgo.dailySongs || []).filter(keepPrev);
      feed.personalized = opts.preservedAlgo.personalized;
      feed.topArtists = (opts.preservedAlgo.topArtists || []).filter(a => !blockedNorms.has(normArtistToken(a)));
      if (feed.daily) {
        feed.daily.count = feed.dailySongs.length;
        feed.daily.cover = opts.preservedAlgo.dailyCover || rawCoverOf(feed.dailySongs.find(s => rawCoverOf(s))) || feed.daily.cover;
      }
    } else {
      await enrichFeedWithHabits(feed);
    }
    return feed;
  }
  async function loadHome(force, options) {
    const opts = options || {};
    if (S.feedLoading) return;
    if (S.feed && !force) return;
    S.feedLoading = true;
    S.feedLoadingPlatform='all';
    const token = ++S.feedToken;
    const libraryRevision = S.libraryRevision || 0;
    try {
      const libraryPromise = window.desktopWindow && window.desktopWindow.listBuiltInPlaylists
        ? window.desktopWindow.listBuiltInPlaylists().catch(() => ({ playlists: [] })) : Promise.resolve({ playlists: [] });
      const localPromise = window.desktopWindow && window.desktopWindow.listLocalMusicLibrary
        ? window.desktopWindow.listLocalMusicLibrary().catch(() => ({ tracks: [] })) : Promise.resolve({ tracks: [] });
      const downloadsPromise = window.lxMusic && window.lxMusic.downloads
        ? window.lxMusic.downloads().catch(() => []) : Promise.resolve([]);
      const sourcesPromise = window.lxMusic && window.lxMusic.sources
        ? window.lxMusic.sources().catch(() => ({ sources: [], activeId: '' })) : Promise.resolve({ sources: [], activeId: '' });
      const [feed, library, local, downloads, sources] = await Promise.all([
        loadMergedFeed(opts), libraryPromise, localPromise, downloadsPromise, sourcesPromise
      ]);
      S.feedCache['all']=feed;
      if (token !== S.feedToken) return;
      S.feed = feed || { playlists: [], newSongs: [], charts: [] };
      if (libraryRevision === (S.libraryRevision || 0)) {
        const prevTopKey = (S.feed.topArtists || []).slice(0, 3).join('|');
        S.library = (library && library.playlists) || [];
        await hydrateFavoritesFromLibrary(S.library, false);
        S.librarySampleTracks = await sampleBuiltInPlaylistTracks(S.library);
        const nextProfile = buildListeningProfile(S.librarySampleTracks);
        if (!opts.preservedAlgo && token === S.feedToken && nextProfile.topArtists.slice(0, 3).join('|') !== prevTopKey) {
          await enrichFeedWithHabits(S.feed, S.librarySampleTracks);
        }
      }
      S.localTracks = (local && local.tracks) || [];
      S.downloads = Array.isArray(downloads) ? downloads : [];
      if (libraryRevision === (S.libraryRevision || 0)) {
        S.sources = (sources && sources.sources) || [];
        S.activeSourceId = (sources && sources.activeId) || '';
      }
      if (S.feed) {
        void hydrateCovers([
          ...(S.feed.forYou || []),
          ...(S.feed.dailySongs || []),
          ...(S.feed.newSongs || []).slice(0, 36)
        ], () => {
          if (S.feed && S.feed.daily && !S.feed.daily.cover) {
            const firstWithCover = (S.feed.dailySongs || []).find(s => rawCoverOf(s));
            if (firstWithCover) {
              S.feed.daily.cover = rawCoverOf(firstWithCover);
              const dailyBanner = $('.banner-card[data-banner-id="daily-30"]');
              if (dailyBanner) dailyBanner.style.backgroundImage = 'url("' + coverUrl(S.feed.daily.cover).replace(/"/g, '%22') + '")';
            }
          }
        });
      }
      if (S.tab === 'home'&&S.currentView?.name==='home') renderHome(true);
      if (S.tab !== 'home') renderCurrent();
    } catch (error) {
      console.warn('[Home]', error);
      if(token!==S.feedToken)return;
      if (!S.feed) {
        S.feed = { playlists: [], newSongs: [], charts: [], error:error.message };
        if (S.tab === 'home') renderHome(true);
      }
    } finally { if(token===S.feedToken)S.feedLoading = false; }
  }
  function refreshDownloads() {
    if (!window.lxMusic || !window.lxMusic.downloads) return;
    window.lxMusic.downloads().then(jobs => {
      S.downloads = Array.isArray(jobs) ? jobs : [];
      if (S.currentView.name === 'downloads') renderDownloads();
    }).catch(() => {});
  }
  function refreshSources(silent) {
    if (!window.lxMusic || !window.lxMusic.sources) return Promise.resolve();
    S.sourcesLoading = true;
    return window.lxMusic.sources().then(snapshot => {
      S.sources = (snapshot && snapshot.sources) || [];
      S.activeSourceId = (snapshot && snapshot.activeId) || '';
      S.sourcesLoading = false;
      if (S.currentView.name === 'sources') renderSources();
      if (S.currentView.name === 'settings') renderSettings();
    }).catch(error => { S.sourcesLoading = false; if (!silent) notify(error.message); });
  }
  async function loadSyncDevices() {
    if (!window.lxMusic || !window.lxMusic.syncDevices) return [];
    try { S.devices = await window.lxMusic.syncDevices() || []; } catch (_) { S.devices = []; }
    refreshLanHandoffCandidate();
    return S.devices;
  }

  /* ---------------- view routing ---------------- */
  function scrollKey(view) {
    if (!view) return 'home';
    return view.name + ':' + (view.section || view.id || '');
  }
  function saveScroll() {
    if (S.currentView && S.currentView.main) S.scrollMemory[scrollKey(S.currentView)] = $('#app').scrollTop;
  }
  function restoreScroll(key) {
    const value = Number(S.scrollMemory[key] || 0);
    const apply = () => { try { $('#app').scrollTop = value; } catch (_) {} };
    requestAnimationFrame(() => requestAnimationFrame(apply));
    setTimeout(apply, 90); setTimeout(apply, 260);
  }
  function transitionView(renderFn, back, axis = 'y') {
    const view = $('#view');
    const token = ++S.viewTransitionToken;
    if (!view || !view.childElementCount) { renderFn(); return; }
    const isX = axis === 'x';
    view.style.transition = 'opacity .12s cubic-bezier(.3,0,.8,.15), transform .12s cubic-bezier(.3,0,.8,.15)';
    view.style.opacity = '0';
    view.style.transform = isX
      ? (back ? 'translateX(22px)' : 'translateX(-14px)')
      : (back ? 'translateY(8px)' : 'translateY(-8px)');
    setTimeout(() => {
      if (token !== S.viewTransitionToken) return;
      S.suppressViewInAnim = true;
      try {
        renderFn();
      } catch (err) {
        console.error('[LxMine] view render error:', err);
      } finally {
        S.suppressViewInAnim = false;
        view.style.transition = 'none';
        view.style.opacity = '0';
        view.style.transform = isX
          ? (back ? 'translateX(-18px)' : 'translateX(28px)')
          : (back ? 'translateY(-10px)' : 'translateY(14px)');
        requestAnimationFrame(() => {
          if (token !== S.viewTransitionToken) return;
          view.style.transition = 'opacity .26s cubic-bezier(.2,.85,.2,1), transform .32s cubic-bezier(.2,.88,.2,1)';
          view.style.opacity = '1';
          view.style.transform = 'none';
        });
      }
    }, 115);
  }
  let pageFloatSearchSession = null;
  let pageFloatSearchCloseTimer = 0;
  let pageFloatSearchSiblingsTimer = 0;
  let pageFloatSearchHiddenAnchor = null;
  let pageFloatSearchTransitionEnd = null;
  function clearPageFloatSearchCloseHooks(revealAnchor) {
    const el = $('#page-float-search');
    if (pageFloatSearchCloseTimer) { clearTimeout(pageFloatSearchCloseTimer); pageFloatSearchCloseTimer = 0; }
    if (pageFloatSearchSiblingsTimer) { clearTimeout(pageFloatSearchSiblingsTimer); pageFloatSearchSiblingsTimer = 0; }
    if (pageFloatSearchTransitionEnd && el) {
      el.removeEventListener('transitionend', pageFloatSearchTransitionEnd);
      pageFloatSearchTransitionEnd = null;
    }
    if (revealAnchor) {
      if (pageFloatSearchHiddenAnchor) {
        pageFloatSearchHiddenAnchor.classList.remove('pfs-anchor-hidden');
        pageFloatSearchHiddenAnchor = null;
      }
      document.querySelectorAll('#header-actions .pfs-anchor-hidden').forEach(node => node.classList.remove('pfs-anchor-hidden'));
    }
  }
  function isPageFloatSearchOpen() {
    const el = $('#page-float-search');
    return Boolean(pageFloatSearchSession && el && !el.classList.contains('hidden'));
  }
  function updatePageFloatSearchCount(text) {
    const el = $('#page-float-search-count');
    if (el) el.textContent = text ? String(text) : '';
  }
  function computePageFloatSearchTargetRect(originRect) {
    const phone = document.body.classList.contains('phone-layout');
    const header = getComputedStyle($('#app-header'));
    const pad = parseFloat(header.paddingRight);
    const targetH = parseFloat(header.getPropertyValue('--page-control'));
    const targetTop = Math.max(parseFloat(header.paddingTop), Math.round(originRect?.top || 0));
    if (phone) {
      return { left: pad, top: targetTop, width: Math.max(200, window.innerWidth - pad * 2), height: targetH };
    }
    const rightEdge = window.innerWidth - pad;
    const backBtn = $('#back-btn');
    const hasBack = Boolean(backBtn && !backBtn.classList.contains('hidden') && !backBtn.classList.contains('back-off'));
    const leftSafe = hasBack ? 104 : 180;
    const maxAvail = Math.max(240, rightEdge - leftSafe);
    const targetW = Math.min(520, maxAvail);
    return { left: Math.round(rightEdge - targetW), top: targetTop, width: Math.round(targetW), height: targetH };
  }
  function applyPageFloatSearchRect(el, rect) {
    el.style.left = rect.left + 'px';
    el.style.top = rect.top + 'px';
    el.style.width = rect.width + 'px';
    el.style.height = rect.height + 'px';
    el.style.borderRadius = Math.round(rect.height / 2) + 'px';
  }
  function closePageFloatSearch(opts) {
    const el = $('#page-float-search');
    const session = pageFloatSearchSession;
    pageFloatSearchSession = null;
    clearPageFloatSearchCloseHooks(false);
    const immediate = Boolean(opts && opts.immediate);
    const clearQuery = Boolean(opts && opts.clearQuery);
    const input = $('#page-float-search-input');
    if (clearQuery && input) input.value = '';
    if (session && clearQuery && typeof session.onChange === 'function') {
      try { session.onChange(''); } catch (_) {}
    }
    if (session && typeof session.onClose === 'function') {
      try { session.onClose(); } catch (_) {}
    }
    if (!el || el.classList.contains('hidden')) {
      document.body.classList.remove('page-float-search-open');
      clearPageFloatSearchCloseHooks(true);
      return;
    }
    const anchor = (session && session.anchor && session.anchor.isConnected) ? session.anchor : pageFloatSearchHiddenAnchor;
    const liveAnchorRect = (anchor && anchor.isConnected && typeof anchor.getBoundingClientRect === 'function')
      ? anchor.getBoundingClientRect()
      : (session && session.originRect);
    if (immediate || !liveAnchorRect || !liveAnchorRect.width) {
      el.classList.remove('expanded');
      el.classList.add('hidden');
      document.body.classList.remove('page-float-search-open');
      clearPageFloatSearchCloseHooks(true);
      return;
    }
    // Keep anchor hidden (.pfs-anchor-hidden) for the entire return flight so there is ZERO ghosting,
    // and reveal sibling header buttons only after the shrinking pill clears them (~150ms).
    if (anchor) {
      anchor.classList.add('pfs-anchor-hidden');
      pageFloatSearchHiddenAnchor = anchor;
    }
    el.classList.remove('expanded');
    applyPageFloatSearchRect(el, {
      left: Math.round(liveAnchorRect.left),
      top: Math.round(liveAnchorRect.top),
      width: Math.round(liveAnchorRect.width),
      height: Math.round(liveAnchorRect.height),
    });
    pageFloatSearchSiblingsTimer = setTimeout(() => {
      pageFloatSearchSiblingsTimer = 0;
      if (!pageFloatSearchSession) {
        document.body.classList.remove('page-float-search-open');
      }
    }, 150);
    let finalized = false;
    const finalizeClose = () => {
      if (finalized) return;
      finalized = true;
      clearPageFloatSearchCloseHooks(false);
      if (!pageFloatSearchSession) {
        document.body.classList.remove('page-float-search-open');
        // Atomic handoff: hide morphing pill and restore real anchor button in the exact same frame.
        el.classList.add('hidden');
        clearPageFloatSearchCloseHooks(true);
      }
    };
    pageFloatSearchTransitionEnd = (ev) => {
      if (ev && ev.target === el && (ev.propertyName === 'width' || ev.propertyName === 'left')) {
        finalizeClose();
      }
    };
    el.addEventListener('transitionend', pageFloatSearchTransitionEnd);
    pageFloatSearchCloseTimer = setTimeout(finalizeClose, 450);
  }
  function openPageFloatSearch(opts) {
    const el = $('#page-float-search');
    const input = $('#page-float-search-input');
    const clearBtn = $('#page-float-search-clear');
    if (!el || !input) return;
    clearPageFloatSearchCloseHooks(true);
    const cfg = opts || {};
    const anchor = cfg.anchor || null;
    const originRect = anchor && typeof anchor.getBoundingClientRect === 'function' ? anchor.getBoundingClientRect() : null;
    pageFloatSearchSession = {
      anchor,
      originRect,
      onChange: cfg.onChange || null,
      onClose: cfg.onClose || null,
    };
    input.placeholder = cfg.placeholder || '搜索本列表歌曲、歌手或专辑';
    input.value = String(cfg.query || '');
    if (clearBtn) clearBtn.classList.toggle('hidden', !input.value);
    updatePageFloatSearchCount(cfg.countText || '');
    const targetRect = computePageFloatSearchTargetRect(originRect);
    const startRect = (originRect && originRect.width > 0)
      ? { left: Math.round(originRect.left), top: Math.round(originRect.top), width: Math.round(originRect.width), height: Math.round(originRect.height) }
      : { left: targetRect.left + targetRect.width - 42, top: targetRect.top, width: 42, height: 42 };
    el.style.transition = 'none';
    el.classList.remove('expanded');
    applyPageFloatSearchRect(el, startRect);
    el.classList.remove('hidden');
    if (anchor) {
      anchor.classList.add('pfs-anchor-hidden');
      pageFloatSearchHiddenAnchor = anchor;
    }
    void el.offsetWidth;
    el.style.transition = '';
    document.body.classList.add('page-float-search-open');
    requestAnimationFrame(() => {
      if (!pageFloatSearchSession) return;
      el.classList.add('expanded');
      applyPageFloatSearchRect(el, targetRect);
      setTimeout(() => {
        try { if (window.LxGlass && typeof window.LxGlass.prepare === 'function') window.LxGlass.prepare(el); } catch (_) {}
      }, 240);
    });
    setTimeout(() => { try { input.focus(); input.setSelectionRange(input.value.length, input.value.length); } catch (_) {} }, 50);
  }
  function setTab(tab, options) {
    const opts = options || {};
    const sameRootTab = Boolean(
      S.tab === tab &&
      S.currentView && S.currentView.name === tab && S.currentView.main &&
      (!S.stack || !S.stack.length) &&
      !S.searchOpen && !S.detailOpen && !S.commentsOpen
    );
    if (S.roamIpodMode) exitRoamIpodMode(true);
    closePageFloatSearch({ immediate: true });
    saveScroll();
    S.tab = tab;
    S.phoneExpanded = false;
    S.dockCompact = false;
    // 换页后滚动基准归零，避免把上一页的偏移当成滑动方向。
    S.lastScroll = null; S.scrollTravel = 0;
    S.stack = [];
    S.currentView = { name: tab, main: true };
    $('#search-overlay').classList.add('hidden');
    $('#detail-overlay').classList.add('hidden');
    $('#comments-overlay').classList.add('hidden');
    S.searchOpen = false; S.detailOpen = false; S.commentsOpen = false; S.searchReturnToPlayer = false;
    setBodyMode(tab === 'home' || tab === 'roam' || tab === 'library' || tab === 'settings' ? 'tab' : 'secondary');
    const renderTab = () => {
      if (tab === 'home') renderHome(sameRootTab);
      else if (tab === 'roam') renderRoam();
      else if (tab === 'library') renderLibrary();
      else renderSettings();
    };
    if (sameRootTab) {
      ++S.viewTransitionToken;
      const view = $('#view');
      if (view) { view.style.transition = ''; view.style.opacity = '1'; view.style.transform = 'none'; }
      renderTab();
    } else {
      transitionView(renderTab, false, 'y');
    }
    restoreScroll(scrollKey(S.currentView));
    updateHomeCompact();
    updateDock();
    if (tab === 'roam' && !opts.silentRoam) {
      void startRoamMode(false);
    }
  }
  function pushView(view) {
    closePageFloatSearch({ immediate: true });
    saveScroll();
    S.stack.push(S.currentView);
    S.currentView = view;
    transitionView(() => renderCurrent(), false, 'x');
    try { $('#app').scrollTop = 0; } catch (_) {}
  }
  function isSearchVisible() {
    const overlay = $('#search-overlay');
    return Boolean(S.searchOpen && overlay && !overlay.classList.contains('hidden'));
  }
  function goBack() {
    // Dismiss the visible surface first; Escape must not navigate the page
    // underneath a queue sheet or an anchored material menu.
    const menuBackdrop = $$('.menu-backdrop').at(-1);
    if (menuBackdrop) { menuBackdrop.click(); return; }
    const modalBackdrop = $$('.modal-backdrop').at(-1);
    if (modalBackdrop) {
      if (!modalBackdrop.dataset.busy) closeModal(modalBackdrop);
      return;
    }
    if (S.roamIpodMode) {
      if (S.roamIpodLocked) return;
      exitRoamIpodMode(false);
      return;
    }
    if ($('#detail-overlay').classList.contains('closing')) return;
    if (S.commentsOpen) { closeComments(); return; }
    if (S.detailOpen) { closeDetail(); return; }
    if (isSearchVisible()) { closeSearch(); return; }
    if (isPageFloatSearchOpen()) { closePageFloatSearch({ clearQuery: true }); return; }
    saveScroll();
    const leaving = S.currentView;
    const previous = S.stack.pop();
    if (leaving && leaving.returnToSearch && S.searchOpen) {
      S.currentView = previous || { name: S.tab, main: true };
      $('#search-overlay').classList.remove('hidden');
      setBodyMode('search');
      updateHomeCompact();
      if (leaving.returnToPlayer && S.current) openDetail();
      return;
    }
    if (previous) {
      S.currentView = previous;
      transitionView(() => renderCurrent(), true, 'x');
      restoreScroll(scrollKey(previous));
    } else {
      setTab(S.tab);
    }
    if (leaving && leaving.returnToPlayer && S.current) {
      openDetail();
    }
  }
  let lastWinResizeAt = 0;
  let winResizeRefreshTimer = 0;
  function isWindowResizingQuietly() {
    return lastWinResizeAt > 0 && (performance.now() - lastWinResizeAt) < 900;
  }
  function deferPageRefresh() {
    if (!S.detailOpen && !isSearchVisible() && !S.commentsOpen && !isWindowResizingQuietly()) { S.pageRefreshPending = false; return false; }
    S.pageRefreshPending = true;
    return true;
  }
  function flushPageRefresh() {
    if (!S.pageRefreshPending || S.detailOpen || isSearchVisible() || S.commentsOpen || isWindowResizingQuietly()) return;
    const root = $('#app'), scroll = root.scrollTop;
    S.pageRefreshPending = false;
    renderCurrent();
    root.scrollTop = scroll;
    updateHomeCompact();
  }
  function renderCurrent() {
    const view = S.currentView;
    if (!view) return setTab('home');
    if (view.name === 'home') renderHome();
    else if (view.name === 'roam') renderRoam();
    else if (view.name === 'library') renderLibrary();
    else if (view.name === 'settings') renderSettings();
    else if (view.name === 'settings-accounts') renderAccountsSettings();
    else if (view.name === 'settings-huawei') { S.selectedAccountTab = 'hw'; renderAccountsSettings(); }
    else if (view.name === 'settings-playback') renderPlaybackSettings();
    else if (view.name === 'settings-appearance') renderAppearanceSettings();
    else if (view.name === 'settings-developer') renderDeveloperSettings();
    else if (view.name === 'settings-general') renderGeneralSettings();
    else if (view.name === 'settings-shortcuts') renderShortcutSettings();
    else if (view.name === 'lyrics-settings') renderLyricsSettings();
    else if (view.name === 'more') renderMore(view);
    else if (view.name === 'playlist') renderPlaylist(view);
    else if (view.name === 'sources') renderSources();
    else if (view.name === 'downloads') renderDownloads();
    else if (view.name === 'local') renderLocal();
  }
  function mainRoot(className, skipAnim) {
    const root = $('#view');
    root.replaceChildren();
    // skipAnim：数据刷新或已由 transitionView 承载过渡时，不叠放第二层 .view-in 动画。
    const wrapper = h('div', ((skipAnim || S.suppressViewInAnim) ? '' : 'view-in ') + (className || ''));
    root.appendChild(wrapper);
    return wrapper;
  }

  /* ---------------- cards / sections ---------------- */
  function formatPlayCount(count) {
    if (count >= 100000000) return (count / 100000000).toFixed(1) + '亿';
    if (count >= 10000) return Math.round(count / 10000) + '万';
    return count > 0 ? String(count) : '';
  }
  // 平台角标：融合数据里 short（wy/tx/kw/kg）与 long（netease/qq/kuwo/kugou）两种
  // source 命名并存（新歌速递是 long），统一映射到 public/lxmine/logo-*.png。
  const BADGE_SOURCE_FILES = { wy: 'wy', netease: 'wy', tx: 'tx', qq: 'tx', tencent: 'tx', kw: 'kw', kuwo: 'kw', kg: 'kg', kugou: 'kg', hw: 'hw', huawei: 'hw' };
  function srcBadge(source) {
    const file = BADGE_SOURCE_FILES[String(source || '').toLowerCase()];
    if (!file) return null;
    const img = document.createElement('img');
    img.className = 'src-badge';
    img.src = 'lxmine/logo-' + file + '.png';
    img.alt = '';
    return img;
  }
  const GRADS = [['#1E3A8A','#38BDF8'],['#0F5257','#2DD4BF'],['#312E81','#8B5CF6'],['#164E63','#64D2FF'],['#1E293B','#60A5FA'],['#3B0764','#A78BFA']];
  function gradFor(name) {
    const str = String(name || 'LxMine');
    let hash = 0;
    for (let i = 0; i < str.length; i++) hash = (hash * 31 + str.charCodeAt(i)) >>> 0;
    return GRADS[hash % GRADS.length];
  }
  const artLazyObserver = typeof IntersectionObserver === 'function'
    ? new IntersectionObserver(entries => {
        for (let i = 0; i < entries.length; i += 1) {
          const entry = entries[i];
          if (!entry.isIntersecting) continue;
          const node = entry.target;
          const pending = node.dataset.lazyCoverBg;
          if (pending) {
            node.style.backgroundImage = pending;
            node.style.backgroundSize = 'cover';
            node.style.backgroundPosition = 'center';
            delete node.dataset.lazyCoverBg;
          }
          artLazyObserver.unobserve(node);
        }
      }, { rootMargin: '320px 320px' })
    : null;
  function applyArtSurface(el, rawCover, seedText, fallbackIcon, trackKey) {
    if (!el) return;
    if (trackKey) el.dataset.coverTrackKey = trackKey;
    const grad = gradFor(seedText || 'LxMine');
    const gradBg = 'linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
    const cleanCover = String(rawCover || '').trim();
    const oldGlyph = el.querySelector('.art-fallback-glyph, .for-you-fallback-icon');
    if (cleanCover) {
      if (oldGlyph) oldGlyph.remove();
      const fullBg = 'url("' + coverUrl(cleanCover).replace(/"/g, '%22') + '"), ' + gradBg;
      const eager = !artLazyObserver || el.id === 'dock-art' || el.id === 'detail-art' || el.classList.contains('roam-art');
      if (eager) {
        delete el.dataset.lazyCoverBg;
        el.style.backgroundImage = fullBg;
        el.style.backgroundSize = 'cover';
        el.style.backgroundPosition = 'center';
      } else {
        el.style.backgroundImage = gradBg;
        el.dataset.lazyCoverBg = fullBg;
        artLazyObserver.observe(el);
      }
    } else {
      if (artLazyObserver && el.dataset.lazyCoverBg) {
        delete el.dataset.lazyCoverBg;
        artLazyObserver.unobserve(el);
      }
      el.style.backgroundImage = gradBg;
      if (fallbackIcon !== null && !oldGlyph) {
        const cls = el.classList.contains('for-you-art') ? 'for-you-fallback-icon' : 'art-fallback-glyph';
        el.prepend(svgIcon(fallbackIcon || 'music', cls));
      }
    }
  }
  const coverAttemptedKeys = new Set();
  const coverInFlightKeys = new Set();
  let persistCoverTimer = 0;
  function propagateSongCover(song, nextCover, opts) {
    const clean = String(nextCover || '').trim();
    if (!song || !clean) return false;
    const key = identity(song);
    const hk = songHabitKey(song);
    song.cover = clean;
    song.coverUrl = clean;
    let touchedFav = false;
    let touchedRecent = false;
    let touchedQueue = false;
    const syncPool = (pool, tag) => {
      if (!Array.isArray(pool)) return;
      for (const item of pool) {
        if (!item) continue;
        if ((key && identity(item) === key) || (hk && songHabitKey(item) === hk && !rawCoverOf(item))) {
          if (rawCoverOf(item) !== clean) {
            item.cover = clean;
            item.coverUrl = clean;
            if (tag === 'fav') touchedFav = true;
            if (tag === 'recent') touchedRecent = true;
            if (tag === 'queue') touchedQueue = true;
          }
        }
      }
    };
    syncPool(S.queue, 'queue');
    syncPool(S.favorites, 'fav');
    syncPool(S.recentlyPlayed, 'recent');
    syncPool(S.search && S.search.results, 'search');
    syncPool(S.currentView && S.currentView.tracks, 'view');
    if (S.feed) {
      syncPool(S.feed.forYou, 'feed');
      syncPool(S.feed.dailySongs, 'feed');
      syncPool(S.feed.newSongs, 'feed');
    }
    if (S.current && ((key && identity(S.current) === key) || (hk && songHabitKey(S.current) === hk && !rawCoverOf(S.current)))) {
      S.current.cover = clean;
      S.current.coverUrl = clean;
      setStageSong(S.current);
      updateDock();
    }
    if (key) {
      document.querySelectorAll('[data-cover-track-key]').forEach(node => {
        if (node.dataset.coverTrackKey === key) {
          applyArtSurface(node, clean, song.name || song.artist || '', null, key);
        }
      });
    }
    if ((opts && opts.persistLists) || touchedFav || touchedRecent || touchedQueue) {
      clearTimeout(persistCoverTimer);
      persistCoverTimer = setTimeout(() => {
        if (touchedFav || touchedRecent) saveStore();
        if (touchedFav) void persistFavoritesToLibrary(true);
        if (touchedQueue) savePlayback();
      }, 600);
    }
    return true;
  }
  async function hydrateCovers(songs, onBatchUpdated) {
    if (!window.lxMusic || typeof window.lxMusic.songCovers !== 'function') return 0;
    const pending = [];
    const seen = new Set();
    for (const song of Array.isArray(songs) ? songs : []) {
      if (!song || song.source === 'local' || song.provider === 'local') continue;
      if (rawCoverOf(song)) continue;
      const key = identity(song);
      if (!key || seen.has(key) || coverAttemptedKeys.has(key) || coverInFlightKeys.has(key)) continue;
      seen.add(key);
      coverInFlightKeys.add(key);
      pending.push(song);
      if (pending.length >= 48) break;
    }
    if (!pending.length) return 0;
    let totalUpdated = 0;
    try {
      for (let offset = 0; offset < pending.length; offset += 24) {
        const chunk = pending.slice(offset, offset + 24);
        let urls = [];
        try {
          urls = await window.lxMusic.songCovers(chunk);
        } catch (_) { urls = []; }
        while (isUiTransitionOrPopupBusy() || S.detailOpen) {
          await new Promise(r => setTimeout(r, 320));
        }
        let chunkUpdated = 0;
        for (let idx = 0; idx < chunk.length; idx += 1) {
          if (idx > 0 && idx % 4 === 0) {
            await new Promise(r => setTimeout(r, 16));
            while (isUiTransitionOrPopupBusy() || S.detailOpen) {
              await new Promise(r => setTimeout(r, 320));
            }
          }
          const song = chunk[idx];
          const key = identity(song);
          coverInFlightKeys.delete(key);
          coverAttemptedKeys.add(key);
          const found = Array.isArray(urls) ? String(urls[idx] || '').trim() : '';
          if (found && propagateSongCover(song, found)) {
            chunkUpdated += 1;
            totalUpdated += 1;
          }
        }
        if (chunkUpdated > 0 && typeof onBatchUpdated === 'function') {
          try { onBatchUpdated(chunkUpdated); } catch (_) {}
        }
      }
    } finally {
      pending.forEach(song => coverInFlightKeys.delete(identity(song)));
    }
    return totalUpdated;
  }
  function playlistCard(item) {
    const node = h('div', 'card');
    const art = h('div', 'art');
    const cover = rawCoverOf(item);
    if (cover) {
      applyArtSurface(art, cover, item.name || '', null);
    } else {
      const grad = gradFor(item.name || '');
      art.style.backgroundImage = 'linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
      art.style.color = '#F2F1F7';
      art.style.fontSize = '28px';
      art.style.fontWeight = '700';
      art.textContent = (item.name || '歌').slice(0, 2);
    }
    const badge = srcBadge(item.source);
    if (badge) art.appendChild(badge);
    node.append(art);
    node.appendChild(h('h3', '', item.name || '未命名歌单'));
    node.appendChild(h('p', '', (item.trackCount||item.count)>0?(item.trackCount||item.count)+' 首':item.kind==='chart'?'排行榜':'歌单'));
    node.onclick = () => openFeedPlaylist(item);
    return node;
  }
  function songCard(song, queue) {
    const node = h('div', 'card song-card');
    const songKey = identity(song);
    if (songKey) node.dataset.songKey = songKey;
    if (S.current && identity(S.current) === songKey) node.classList.add('playing');
    const art = h('div', 'art');
    applyArtSurface(art, rawCoverOf(song), song.name || song.artist || '', 'music', songKey);
    const badge = srcBadge(song.source);
    if (badge) art.appendChild(badge);
    node.append(art);
    node.appendChild(h('h3', '', song.name || '未知歌曲'));
    node.appendChild(h('p', '', (song.artist || song.singer || platformName(song))));
    node.onclick = () => playSong(song, Array.isArray(queue) && queue.length ? queue : [song], { preserveQueue: true });
    node.oncontextmenu = event => { event.preventDefault(); openSongContextMenu(event, song, { allowDislike: true, onPlay: () => playSong(song, Array.isArray(queue) && queue.length ? queue : [song], { preserveQueue: true }) }); };
    return node;
  }
  function forYouCard(song, queue) {
    const node = h('div', 'for-you-card');
    const songKey = identity(song);
    if (songKey) node.dataset.songKey = songKey;
    if (S.current && identity(S.current) === songKey) node.classList.add('playing');
    const art = h('div', 'for-you-art');
    applyArtSurface(art, rawCoverOf(song), song.name || song.artist || '', 'music', songKey);
    const badge = srcBadge(song.source);
    if (badge) art.appendChild(badge);
    const playCue = h('span', 'for-you-play-cue');
    playCue.appendChild(svgIcon('play'));
    art.appendChild(playCue);
    const copy = h('div', 'for-you-copy');
    if (song.recommendReason) {
      const isFavReason = String(song.recommendReason).includes('收藏') || String(song.recommendReason).includes('红心');
      const pill = h('span', 'for-you-reason' + (isFavReason ? ' is-fav' : ''), song.recommendReason);
      copy.appendChild(pill);
    }
    copy.appendChild(h('strong', 'for-you-title', song.name || '未知歌曲'));
    copy.appendChild(h('span', 'for-you-sub', (song.artist || song.singer || platformName(song)) + (song.album ? ' · ' + song.album : '')));
    node.append(art, copy);
    node.onclick = () => playSong(song, Array.isArray(queue) && queue.length ? queue : [song], { preserveQueue: true });
    node.oncontextmenu = event => { event.preventDefault(); openSongContextMenu(event, song, { allowDislike: true, onPlay: () => playSong(song, Array.isArray(queue) && queue.length ? queue : [song], { preserveQueue: true }) }); };
    return node;
  }
  function localPlaylistCard(playlist) {
    const node = h('div', 'card');
    const art = h('div', 'art');
    const cover = rawCoverOf(playlist);
    if (cover) applyArtSurface(art, cover, playlist.name || '', null);
    else {
      const grad = gradFor(playlist.name || '');
      art.style.backgroundImage = 'linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
      const heart = svgIcon('music', 'heart'); heart.style.width = '46px'; heart.style.height = '46px';
      heart.style.color = 'rgba(255,255,255,.88)'; art.appendChild(heart);
    }
    node.append(art);
    node.appendChild(h('h3', '', (!playlist.name || playlist.name === '我喜欢的') ? '我的收藏' : playlist.name));
    node.appendChild(h('p', '', (playlist.trackCount || 0) + ' 首歌曲'));
    node.onclick = () => openBuiltIn(playlist);
    return node;
  }
  // 横向行的左右圆形玻璃按钮（PC 独有；滚轮不再横向滚动）。
  function addRowNav(block, row) {
    const left = h('button', 'row-btn glass light left');
    left.type = 'button';
    left.setAttribute('aria-label', '向左滑动');
    left.appendChild(svgIcon('left'));
    left.onclick = () => row.scrollBy({ left: -Math.max(360, row.clientWidth * 0.6), behavior: 'smooth' });
    const right = h('button', 'row-btn glass light right');
    right.type = 'button';
    right.setAttribute('aria-label', '向右滑动');
    right.appendChild(svgIcon('right'));
    right.onclick = () => row.scrollBy({ left: Math.max(360, row.clientWidth * 0.6), behavior: 'smooth' });
    block.appendChild(left);
    block.appendChild(right);
  }
  function sectionBlock(title, note, section, items, kind) {
    const block = h('section', 'section');
    block.dataset.section = section;
    const head = h('div', 'section-head');
    head.appendChild(h('h2', '', title));
    if (note) head.appendChild(h('span', 'note', note));
    head.appendChild(h('div', 'spacer'));
    const more = h('button', 'more-ball glass light');
    more.type = 'button'; more.setAttribute('aria-label', title + '，更多');
    more.appendChild(svgIcon('more'));
    more.onclick = () => openMore(section, title);
    head.appendChild(more);
    block.appendChild(head);
    const wrap = h('div', 'row-wrap');
    const row = h('div', 'row-scroll');
    (items || []).forEach(item => row.appendChild(kind === 'song' ? songCard(item) : playlistCard(item)));
    if (!items || !items.length) row.appendChild(h('div', 'empty-hint', '这里还没有内容'));
    wrap.appendChild(row);
    addRowNav(wrap, row);
    block.appendChild(wrap);
    return block;
  }

  const HOME_CHIP_SPECS = [
    ['猜你喜欢', 'forYou', 'heart'],
    ['新歌速递', 'newSongs', 'chipMusic'],
    ['推荐歌单', 'playlists', 'chipLibrary'],
    ['排行榜', 'charts', 'chipQueue'],
    ['热门歌单', 'hot', 'chipPlay'],
    ['歌单分类', 'category', 'chipMore']
  ];
  function isHomeSectionHidden(id) {
    return Array.isArray(S.hiddenHomeSections) && S.hiddenHomeSections.includes(id);
  }
  function hideHomeSection(id, label) {
    if (!id) return;
    if (!Array.isArray(S.hiddenHomeSections)) S.hiddenHomeSections = [];
    if (!S.hiddenHomeSections.includes(id)) {
      S.hiddenHomeSections = [...S.hiddenHomeSections, id];
      saveStore();
    }
    if (S.tab === 'home' && (!S.currentView || S.currentView.name === 'home')) renderHome(true);
    notify(`已关闭「${label || id}」，可在「设置 → 通用与交互」中重新开启`);
  }
  function setHomeSectionVisible(id, visible) {
    if (!Array.isArray(S.hiddenHomeSections)) S.hiddenHomeSections = [];
    if (visible) {
      S.hiddenHomeSections = S.hiddenHomeSections.filter(x => x !== id);
    } else if (!S.hiddenHomeSections.includes(id)) {
      S.hiddenHomeSections = [...S.hiddenHomeSections, id];
    }
    saveStore();
  }

  function renderHome(skipAnim) {
    if (deferPageRefresh()) return;
    S.tab = 'home';
    setBodyMode('tab');
    setHeader('LxMine', '', { actions: [] });
    const root = mainRoot('', skipAnim);
    if (!S.feed) {
      root.appendChild(h('div', 'empty-hint', '正在载入首页内容…'));
      loadHome(true);
      return;
    }
    // 第一排：头图竖排长卡片（每日三十首 + 随机推荐融合榜单），卡片贴屏幕物理边缘。
    const bannerItems=[];
    if(S.feed.daily)bannerItems.push(S.feed.daily);
    (S.feed.bannerCharts&&S.feed.bannerCharts.length?S.feed.bannerCharts:(S.feed.charts||[]).slice(0,5)).forEach(chart=>bannerItems.push(chart));
    const bannerBlock=h('section','section banner-section');
    bannerBlock.dataset.section='banner';
    const bannerWrap=h('div','row-wrap');
    const bannerRow=h('div','row-scroll banner-row');
    bannerItems.forEach(item=>{
      const card=h('button','banner-card');
      card.dataset.bannerId = String(item.id || '');
      const grad=gradFor(item.name||'');
      if(item.cover)card.style.backgroundImage='url("'+coverUrl(item.cover).replace(/"/g,'%22')+'"), linear-gradient(135deg,'+grad[0]+','+grad[1]+')';
      else card.style.backgroundImage='linear-gradient(135deg,'+grad[0]+','+grad[1]+')';
      const isDaily = item.id === 'daily-30';
      const isPersonalizedDaily = isDaily && S.feed.personalized && Array.isArray(S.feed.topArtists) && S.feed.topArtists.length > 0;
      const note = isDaily
        ? (new Date().getMonth() + 1) + '月' + new Date().getDate() + '日 · ' + (
            isPersonalizedDaily
              ? '为你定制 · ' + S.feed.topArtists.slice(0, 2).join(' / ') + ' 等 ' + (item.count || 30) + ' 首'
              : '融合推荐 ' + (item.count || 30) + ' 首'
          )
        : ((item.playCount ? formatPlayCount(item.playCount) + '次播放 · ' : '') + (item.count || 0) + ' 首');
      if (isPersonalizedDaily) {
        card.appendChild(h('span', 'banner-tag', '专属定制'));
      }
      const copy=h('div','banner-copy');
      copy.appendChild(h('h3','',item.name));
      copy.appendChild(h('p','',note));
      card.appendChild(copy);
      const play=h('span','banner-play');
      play.dataset.feed=String(item.id);
      play.appendChild(svgIcon('play'));
      play.onclick=event=>{event.stopPropagation();playBanner(item);};
      card.appendChild(play);
      const badge=srcBadge(item.source);
      if(badge)card.appendChild(badge);
      card.onclick=()=>openFeedPlaylist(item);
      bannerRow.appendChild(card);
    });
    if(bannerItems.length){
      bannerWrap.appendChild(bannerRow);
      addRowNav(bannerWrap, bannerRow);
      bannerBlock.appendChild(bannerWrap);
    }
    root.appendChild(bannerBlock);
    // 快捷置顶栏位于第一排头图下方，滚动时保持原有吸顶过渡；最左侧第一位为「新歌速递」，紧随「猜你喜欢」及各推荐板块；板块显隐统一在设置中控制。
    const visibleChips = HOME_CHIP_SPECS.filter(([, anchor]) => {
      if (isHomeSectionHidden(anchor)) return false;
      if (anchor === 'forYou' && !(Array.isArray(S.feed.forYou) && S.feed.forYou.length)) return false;
      return true;
    });
    if (visibleChips.length) {
      const chipsRow = h('div', 'home-chips');
      visibleChips.forEach(([label, anchor, icon]) => {
        const chip = h('button', 'home-chip glass light' + (S.homeChipAnchor === anchor ? ' active' : ''));
        chip.appendChild(svgIcon(icon));
        chip.appendChild(h('span', 'home-chip-label', label));
        chip.type = 'button'; chip.dataset.anchor = anchor;
        chip.onclick = () => {
          S.homeChipAnchor = anchor;
          S.homeChipHoldUntil = Date.now() + 800;
          chipsRow.querySelectorAll('.home-chip').forEach(node => node.classList.toggle('active', node.dataset.anchor === anchor));
          const target = document.querySelector('.section[data-section="' + anchor + '"]');
          if (target) target.scrollIntoView({ behavior: 'smooth', block: 'start' });
        };
        chipsRow.appendChild(chip);
      });
      root.appendChild(chipsRow);
      root.appendChild(h('div', 'home-chips-space'));
    }
    if(S.feed?.error){const error=h('div','empty-hint',S.feed.error);const retry=h('button','pill-btn','重新载入');retry.onclick=()=>{S.feed=null;loadHome(true);renderHome();};error.appendChild(retry);root.appendChild(error);}
    // 猜你喜欢：对齐鸿蒙与其他横向板块，统一采用单排正方形大封面卡片横向滑动。
    if (!isHomeSectionHidden('forYou') && Array.isArray(S.feed.forYou) && S.feed.forYou.length) {
      const forYouBlock = h('section', 'section');
      forYouBlock.dataset.section = 'forYou';
      const forYouHead = h('div', 'section-head');
      forYouHead.appendChild(h('h2', '', '猜你喜欢'));
      forYouHead.appendChild(h('span', 'note', '基于你的常听与收藏歌手'));
      forYouHead.appendChild(h('div', 'spacer'));
      const moreForYou = h('button', 'more-ball glass light');
      moreForYou.type = 'button';
      moreForYou.setAttribute('aria-label', '猜你喜欢，更多');
      moreForYou.appendChild(svgIcon('more'));
      moreForYou.onclick = () => openMore('forYou', '猜你喜欢');
      forYouHead.appendChild(moreForYou);
      forYouBlock.appendChild(forYouHead);
      const forYouWrap = h('div', 'row-wrap');
      const forYouRow = h('div', 'row-scroll');
      S.feed.forYou.forEach(song => forYouRow.appendChild(songCard(song, S.feed.forYou)));
      forYouWrap.appendChild(forYouRow);
      addRowNav(forYouWrap, forYouRow);
      forYouBlock.appendChild(forYouWrap);
      root.appendChild(forYouBlock);
    }
    const homeRenderToken = (S.homeRenderToken = (S.homeRenderToken || 0) + 1);
    const deferredTasks = [];
    // 新歌速递：与其他列表页同一种标准歌曲行（song-row），点行播放、整列作为播放队列。
    if (!isHomeSectionHidden('newSongs') && (S.feed.newSongs||[]).length) {
      deferredTasks.push(() => {
        const tools = S.homeNewTools || (S.homeNewTools = { query: '', mode: 'added', manual: null, searchOpen: false });
        let refreshNewSongs = () => {};
        const block=h('section','section');
        block.dataset.section='newSongs';
        const head=h('div','section-head');
        head.appendChild(h('h2','','新歌速递'));
        head.appendChild(h('span','note','全平台一起看'));
        head.appendChild(h('div','spacer'));
        const more=h('button','more-ball glass light');
        more.type='button';
        more.setAttribute('aria-label','新歌速递，更多');
        more.appendChild(svgIcon('more'));
        more.onclick=()=>openMore('newSongs','新歌速递');
        head.appendChild(more);
        block.appendChild(head);
        const bar = createListBar(S.feed.newSongs, tools, () => refreshNewSongs());
        const play = h('button', 'list-tools-play', '播放全部');
        play.onclick = () => { const list = arrangeSongs(S.feed.newSongs, tools); if (list.length) playSong(list[0], list); };
        const sort = h('button', 'list-tools-sort', '排列');
        sort.onclick = () => openListSortMenu(sort, S.feed.newSongs, tools, () => refreshNewSongs());
        const batchCol = h('button', 'list-tools-sort', '批量收藏');
        batchCol.onclick = () => openBatchCollectModal(arrangeSongs(S.feed.newSongs, tools), '新歌速递');
        bar.node.prepend(play, sort, batchCol);
        const host = h('div', 'list-tools-host');
        block.append(bar.node, host);
        refreshNewSongs = () => {
          const list = arrangeSongs(S.feed.newSongs, tools);
          bar.setCount(list.length);
          host.replaceChildren();
          if (list.length) host.appendChild(songListCard(list.slice(0, 10), list, { preserveQueue: true }));
          else host.appendChild(h('div', 'empty-hint', '没有匹配的歌曲'));
        };
        refreshNewSongs();
        root.appendChild(block);
      });
    }
    const sections=S.feed.sections||[];
    for(const section of sections){
      if (isHomeSectionHidden(section.id)) continue;
      deferredTasks.push(() => {
        const block=sectionBlock(section.title,section.error||'',section.id,section.items,section.kind);
        if(section.error){const retry=h('button','pill-btn','重试');retry.onclick=()=>loadHome(true);block.appendChild(retry);}
        root.appendChild(block);
      });
    }
    syncRowBleed();
    refreshHomeSectionOffsets();
    updateHomeCompact();
    if (deferredTasks.length) {
      let idx = 0;
      const pump = () => {
        if (homeRenderToken !== S.homeRenderToken || !root.isConnected) return;
        const task = deferredTasks[idx++];
        if (task) task();
        if (idx < deferredTasks.length) {
          requestAnimationFrame(pump);
        } else {
          syncRowBleed();
          refreshHomeSectionOffsets();
          updateHomeCompact();
        }
      };
      requestAnimationFrame(pump);
    }
  }

  function openMore(section, title) {
    const view={name:'more',section,title:title||sectionTitle(section),main:true};
    if (section === 'forYou') {
      view.items = (S.feed && S.feed.forYou) || [];
      view.itemKind = 'song';
    } else {
      const spec=S.feed?.sections?.find(s=>s.id===section);view.items=spec?.items;view.itemKind=spec?.kind;
      if(spec?.request)window.LxPagination.collectAll((page,limit)=>window.lxMusic.homeSection({...spec.request,page,limit}),{limit:spec.request.source==='kg'?20:36,cancelled:()=>S.currentView!==view}).then(result=>{if(S.currentView===view){view.items=result.items;view.warning=result.warning;renderMore(view);}}).catch(error=>{if(S.currentView===view){view.warning=error.message;renderMore(view);}});
    }
    pushView(view);
  }
  function sectionTitle(section) {
    return ({ playlists: '推荐歌单', newSongs: '每周新歌', charts: '排行榜', recent: '最近常听', forYou: '猜你喜欢' })[section] || section;
  }
  function moreItems(view) {
    if(view.items)return view.items;
    if (view.section === 'forYou') return (S.feed && S.feed.forYou) || [];
    if (view.section === 'recent') {
      const list = [];
      if (S.current) list.push(S.current);
      (S.library || []).forEach(item => list.push({ __playlist: true, ...item }));
      return list;
    }
    return (S.feed && S.feed[view.section]) || [];
  }
  function renderMore(view) {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    const tools = view.tools || (view.tools = { query: '', mode: 'added', manual: null, searchOpen: false });
    let toggleListSearch = null;
    let refreshList = () => {};
    setHeader(view.title || sectionTitle(view.section), '', { back: goBack, actions: [
      { icon: 'search', label: '搜索本列表', onClick: (ev) => { if (toggleListSearch) toggleListSearch(ev && ev.currentTarget); } }
    ] });
    const root = mainRoot();
    requestAnimationFrame(() => syncRowBleed());
    const items = moreItems(view);
    const loadingRow = () => {
      const row = h('div', 'loading-row');
      row.append(h('span', 'loading-spin'), h('span', '', '正在载入板块内容…'));
      return row;
    };
    // 歌曲类列表页（新歌速递/热门/相似等）一律用标准 song-row 列表，与歌单详情一致。
    if (view.itemKind==='song' || view.section==='newSongs' || view.section==='forYou') {
      if(view.warning)root.appendChild(h('div','empty-hint',view.warning));
      const bar = createListBar(items, tools, () => refreshList());
      toggleListSearch = (anchorEl) => {
        if (isPageFloatSearchOpen()) {
          closePageFloatSearch({ clearQuery: true });
          return;
        }
        openPageFloatSearch({
          anchor: anchorEl || null,
          query: tools.query || '',
          placeholder: '搜索本列表歌曲、歌手或专辑',
          countText: `${arrangeSongs(items, tools).length} 首`,
          onChange: (val) => {
            tools.query = val;
            if (bar.input) bar.input.value = val;
            refreshList();
            updatePageFloatSearchCount(`${arrangeSongs(items, tools).length} 首`);
          },
          onClose: () => {
            if (tools.query) {
              tools.query = '';
              if (bar.input) bar.input.value = '';
              refreshList();
            }
          },
        });
      };
      const play = h('button', 'list-tools-play', '播放全部');
      play.onclick = () => { const list = arrangeSongs(items, tools); if (list.length) playSong(list[0], list); };
      const sort = h('button', 'list-tools-sort', '排列');
      sort.onclick = () => openListSortMenu(sort, items, tools, () => refreshList());
      const batchCol = h('button', 'list-tools-sort', '批量收藏');
      batchCol.onclick = () => openBatchCollectModal(arrangeSongs(items, tools), view.title || sectionTitle(view.section));
      bar.node.prepend(play, sort, batchCol);
      const host = h('div', 'list-tools-host');
      root.append(bar.node, host);
      refreshList = () => {
        const list = arrangeSongs(items, tools);
        bar.setCount(list.length);
        host.replaceChildren();
        if (list.length) host.appendChild(songListCard(list, items, { preserveQueue: true }));
        else if (view.loading) host.appendChild(loadingRow());
        else host.appendChild(h('div', 'empty-hint', items.length ? '没有匹配的歌曲' : '暂时没有内容'));
      };
      refreshList();
      return;
    }
    const gridHost = h('div', 'grid-cards');
    if (view.warning) root.appendChild(h('div', 'empty-hint', view.warning));
    root.appendChild(gridHost);
    const renderGrid = () => {
      const q = String(tools.query || '').trim().toLowerCase();
      const filtered = q
        ? items.filter(item => `${item.name || ''} ${item.artist || item.singer || ''} ${item.desc || ''}`.toLowerCase().includes(q))
        : items;
      gridHost.replaceChildren();
      if (!filtered.length) {
        gridHost.appendChild(view.loading ? loadingRow() : h('div', 'empty-hint', q ? `没有匹配「${tools.query.trim()}」的内容` : (view.section === 'recent' ? '还没有最近常听' : '这里还没有内容')));
        return;
      }
      if (view.section === 'recent') {
        filtered.forEach(item => {
          if (item.__playlist) {
            const copy = Object.assign({}, item); delete copy.__playlist;
            gridHost.appendChild(localPlaylistCard(copy));
          } else {
            gridHost.appendChild(songCard(item));
          }
        });
      } else {
        requestAnimationFrame(() => appendRowsInFrames(gridHost, filtered, item => playlistCard(item)));
      }
    };
    toggleListSearch = (anchorEl) => {
      if (isPageFloatSearchOpen()) {
        closePageFloatSearch({ clearQuery: true });
        return;
      }
      openPageFloatSearch({
        anchor: anchorEl || null,
        query: tools.query || '',
        placeholder: '筛选当前板块内容',
        countText: `${items.length} 项`,
        onChange: (val) => {
          tools.query = val;
          renderGrid();
          const q = String(val || '').trim().toLowerCase();
          const count = q ? items.filter(item => `${item.name || ''} ${item.artist || item.singer || ''} ${item.desc || ''}`.toLowerCase().includes(q)).length : items.length;
          updatePageFloatSearchCount(`${count} 项`);
        },
        onClose: () => {
          if (tools.query) {
            tools.query = '';
            renderGrid();
          }
        },
      });
    };
    renderGrid();
  }

  // 横幅播放键：只播放/暂停该板块队列（留在首页），不进入列表页；图标随播放状态变化。
  const bannerQueues = {};
  function bannerPlaying(item) {
    return !!S.playing && S.playingFeedId === String(item.id);
  }
  async function playBanner(item) {
    const key = String(item.id);
    if (bannerQueues[key] === S.queue && S.queue.length) { togglePlayback(); return; }
    let tracks = [];
    if (item.id === 'daily-30' && S.feed && S.feed.dailySongs && S.feed.dailySongs.length) {
      tracks = S.feed.dailySongs;
    } else {
      tracks = await loadPlaylistTracks({ kind: 'feed', feedItem: item, id: String(item.id), title: item.name });
    }
    if (!tracks.length) { notify('歌单暂时没有可播放歌曲'); return; }
    bannerQueues[key] = tracks;
    S.playingFeedId = key;
    await playSong(tracks[0], tracks);
    refreshBannerPlay();
  }
  function refreshBannerPlay() {
    document.querySelectorAll('.banner-play').forEach(el => {
      const active = bannerPlaying({ id: el.dataset.feed });
      el.innerHTML = '';
      el.appendChild(svgIcon(active ? 'pause' : 'play'));
    });
  }
  function isChartFeedItem(item) {
    if (!item) return false;
    if (item.kind === 'chart' || item.isChart) return true;
    if (Array.isArray(item.parts) && item.parts.length > 0) return true;
    const id = String(item.id || '');
    if (id === 'daily-30') return true;
    if (S.feed && Array.isArray(S.feed.charts) && S.feed.charts.some(c => String(c.id) === id)) return true;
    if (S.feed && Array.isArray(S.feed.bannerCharts) && S.feed.bannerCharts.some(c => String(c.id) === id)) return true;
    if (/榜/.test(String(item.name || ''))) return true;
    return false;
  }
  async function openFeedPlaylist(item, autoplay, extraOpts) {
    if (item.request && !item.source) {
      // 分类入口：进入该分类的歌单列表页（按平台拉取），拉取期间显示加载圈。
      const view={name:'more',section:'category-'+item.id,title:item.name,main:true};
      view.items=[];view.itemKind='playlist';view.loading=true;
      pushView(view);
      window.LxPagination.collectAll((page,limit)=>window.lxMusic.homeSection({...item.request,page,limit}),{limit:item.request.source==='kg'?20:36,cancelled:()=>S.currentView!==view}).then(result=>{if(S.currentView===view){view.items=result.items;view.warning=result.warning;view.loading=false;renderMore(view);}}).catch(error=>{if(S.currentView===view){view.warning=error.message;view.loading=false;renderMore(view);}});
      return;
    }
    pushView({ name: 'playlist', kind: 'feed', feedItem:item, id: String(item.id), title: item.name, cover: item.cover, count: item.count||item.trackCount || 0, main: !(extraOpts && extraOpts.returnToSearch), autoplay: !!autoplay, returnToPlayer: !!(extraOpts && extraOpts.returnToPlayer), returnToSearch: !!(extraOpts && extraOpts.returnToSearch), preserveQueue: isChartFeedItem(item) });
  }
  function openBuiltIn(playlist) {
    pushView({ name: 'playlist', kind: 'builtin', id: playlist.id, title: playlist.name, cover: playlist.cover, count: playlist.trackCount || 0, main: true });
  }
  function openLocal() {
    pushView({ name: 'local', title: '本地音乐', main: true });
  }

  function songRow(song, context, index, options) {
    // 唯一歌曲行：宽窗（>=760px）行内直接显示下载/切换平台/爱心/加号；窄窗收成下载+展开箭头，
    // 展开后再显示操作与时长。搜索、歌单、榜单、板块详情共用这一份 DOM。
    const opts = options || {};
    const songKey = identity(song);
    const isOnline = song && song.source !== 'local' && song.provider !== 'local';
    const item = h('div', 'song-item');
    const row = h('div', 'song-row');
    if (songKey) row.dataset.songKey = songKey;
    const art = h('div', 'row-art');
    applyArtSurface(art, rawCoverOf(song), song.name || song.artist || '', 'music', songKey);
    const badge = srcBadge(song.source);
    if (badge) art.appendChild(badge);
    const main = h('div', 'row-main');
    main.appendChild(h('strong', '', (index != null ? String(index + 1).padStart(2, '0') + '  ' : '') + (song.name || '未知歌曲')));
    main.appendChild(h('small', '', (song.artist || song.singer || '未知歌手') + (song.album ? ' · ' + song.album : '')));
    const album = h('div', 'album', song.album || '');
    const dl = h('button', 'row-act row-download');
    dl.type = 'button'; dl.setAttribute('aria-label', '下载歌曲');
    dl.appendChild(svgIcon('download'));
    dl.onclick = event => { event.stopPropagation(); downloadCurrent(song); };
    const like = h('button', 'row-act row-like');
    like.type = 'button';
    if (songKey) like.dataset.likeKey = songKey;
    renderLikeButton(like, isFavorite(song), false);
    const playNextBtn = h('button', 'row-act row-play-next');
    playNextBtn.type = 'button';
    playNextBtn.setAttribute('aria-label', '下一首播放');
    playNextBtn.title = '下一首播放';
    playNextBtn.appendChild(svgIcon('playNext'));
    playNextBtn.onclick = event => { event.stopPropagation(); playNextSong(song); };
    const add = h('button', 'row-act row-add');
    add.type = 'button'; add.setAttribute('aria-label', '添加到歌单');
    add.appendChild(svgIcon('plus'));
    add.onclick = event => { event.stopPropagation(); openAddMenu(song, opts); };
    const actions = h('div', 'row-actions');
    if (!isOnline) actions.append(like, playNextBtn, add);
    else actions.append(dl, like, playNextBtn, add);
    if (isOnline && typeof opts.onSwitchPlatform === 'function') {
      const switchBtn = h('button', 'row-act row-switch');
      switchBtn.type = 'button';
      switchBtn.setAttribute('aria-label', '切换歌曲平台');
      switchBtn.title = '切换歌曲平台';
      switchBtn.appendChild(svgIcon('switchPlatform'));
      switchBtn.onclick = event => { event.stopPropagation(); opts.onSwitchPlatform(song, index); };
      actions.insertBefore(switchBtn, like);
    }
    if (typeof opts.onRemove === 'function') {
      const removeBtn = h('button', 'row-act row-remove');
      removeBtn.type = 'button'; removeBtn.setAttribute('aria-label', opts.removeLabel || '从歌单移除');
      removeBtn.title = opts.removeLabel || '从歌单移除';
      removeBtn.appendChild(svgIcon('trash'));
      removeBtn.onclick = event => { event.stopPropagation(); opts.onRemove(song, index); };
      actions.appendChild(removeBtn);
    }
    const hasExtra = (isOnline && typeof opts.onSwitchPlatform === 'function') || typeof opts.onRemove === 'function';
    if (hasExtra) row.classList.add('has-extra');
    // 展开面板仅在窄窗且含切换平台/移除等扩展操作时使用；四个核心按钮（下载/喜欢/下一首/加歌单）永远直出主行。
    const panel = h('div', 'song-expand');
    let panelBuilt = false;
    const toggleLike = event => {
      event.stopPropagation();
      toggleFavorite(song);
      const nowLiked = isFavorite(song);
      renderLikeButton(like, nowLiked, true);
      if (typeof opts.onLikeChanged === 'function') opts.onLikeChanged(song, nowLiked);
    };
    like.onclick = toggleLike;
    const buildPanel = () => {
      if (panelBuilt) return;
      panelBuilt = true;
      if (isOnline && typeof opts.onSwitchPlatform === 'function') {
        const panelSwitch = h('button', 'row-act row-switch');
        panelSwitch.type = 'button';
        panelSwitch.setAttribute('aria-label', '切换歌曲平台');
        panelSwitch.title = '切换歌曲平台';
        panelSwitch.appendChild(svgIcon('switchPlatform'));
        panelSwitch.onclick = event => { event.stopPropagation(); opts.onSwitchPlatform(song, index); };
        panel.appendChild(panelSwitch);
      }
      if (typeof opts.onRemove === 'function') {
        const panelRemove = h('button', 'row-act row-remove');
        panelRemove.type = 'button'; panelRemove.setAttribute('aria-label', opts.removeLabel || '从歌单移除');
        panelRemove.appendChild(svgIcon('trash'));
        panelRemove.onclick = event => { event.stopPropagation(); opts.onRemove(song, index); };
        panel.appendChild(panelRemove);
      }
      const time = h('span', 'song-duration', fmtTime(song.durationMs || 0));
      panel.appendChild(time);
    };
    const expand = h('button', 'row-act row-expand');
    expand.type = 'button'; expand.setAttribute('aria-label', '展开更多歌曲操作');
    expand.appendChild(svgIcon('down'));
    expand.onclick = event => { event.stopPropagation(); buildPanel(); item.classList.toggle('open'); };
    row.append(art, main, album, actions, expand);
    row.onclick = () => { playSong(song, context || [song], { fromSearch: !!opts.fromSearch, preserveQueue: !!opts.preserveQueue }); if (opts.openDetail) openDetail(); };
    row.oncontextmenu = event => { event.preventDefault(); openSongContextMenu(event, song, opts); };
    if (S.current && identity(S.current) === songKey) row.classList.add('playing');
    item.append(row, panel);
    return item;
  }
  function songListCard(songs, context, rowOptions) {
    const card = h('div', 'song-list');
    requestAnimationFrame(() => appendRowsInFrames(card, songs, (song, index) => songRow(song, context, index, rowOptions)));
    return card;
  }

  /* ---------------- pointer drag reorder with continuous edge auto-scroll ---------------- */
  function installSortableList(container, opts) {
    if (!container) return () => {};
    const rowSelector = opts.rowSelector || '.manual-order-row';
    const handleSelector = opts.handleSelector || '';
    const ignoreSelector = opts.ignoreSelector || 'input, button, a, select, textarea, label';
    let state = null;
    let suppressClickUntil = 0;

    const getRows = () => Array.from(container.querySelectorAll(rowSelector)).filter(el => !el.classList.contains('sortable-source-hidden'));

    const updateTargetFromClientY = (clientY) => {
      if (!state) return;
      const rows = getRows();
      let inserted = false;
      for (const row of rows) {
        const rect = row.getBoundingClientRect();
        if (clientY < rect.top + rect.height * 0.5) {
          container.insertBefore(state.placeholder, row);
          inserted = true;
          break;
        }
      }
      if (!inserted) container.appendChild(state.placeholder);
    };

    const tickAutoScroll = () => {
      if (!state) return;
      const rect = container.getBoundingClientRect();
      const edge = 64;
      const topDist = state.lastY - rect.top;
      const bottomDist = rect.bottom - state.lastY;
      let delta = 0;
      if (topDist < edge) {
        const ratio = Math.min(2.2, Math.max(0.08, (edge - topDist) / edge));
        delta = -Math.ceil(ratio * ratio * 14);
      } else if (bottomDist < edge) {
        const ratio = Math.min(2.2, Math.max(0.08, (edge - bottomDist) / edge));
        delta = Math.ceil(ratio * ratio * 14);
      }
      if (delta !== 0) {
        const prev = container.scrollTop;
        container.scrollTop += delta;
        if (container.scrollTop !== prev) {
          updateTargetFromClientY(state.lastY);
        }
      }
      state.raf = requestAnimationFrame(tickAutoScroll);
    };

    const finishDrag = (commit) => {
      if (!state) return;
      const cur = state;
      state = null;
      if (cur.raf) cancelAnimationFrame(cur.raf);
      window.removeEventListener('pointermove', onPointerMove, true);
      window.removeEventListener('pointerup', onPointerUp, true);
      window.removeEventListener('pointercancel', onPointerCancel, true);
      window.removeEventListener('wheel', onWheel, { capture: true });
      document.body.classList.remove('sortable-active');
      let toIndex = cur.fromIndex;
      if (cur.started) {
        const children = Array.from(container.children).filter(el => el === cur.placeholder || (el.matches(rowSelector) && !el.classList.contains('sortable-source-hidden')));
        const phIdx = children.indexOf(cur.placeholder);
        if (phIdx >= 0) toIndex = phIdx;
        cur.placeholder.remove();
        cur.ghost.remove();
        cur.sourceRow.classList.remove('sortable-source-hidden');
        suppressClickUntil = Date.now() + 260;
      }
      if (commit && cur.started && toIndex !== cur.fromIndex && typeof opts.onMove === 'function') {
        opts.onMove(cur.fromIndex, toIndex);
      }
    };

    const startVisualDrag = () => {
      if (!state || state.started) return;
      state.started = true;
      const rect = state.sourceRow.getBoundingClientRect();
      const ghost = state.sourceRow.cloneNode(true);
      ghost.classList.add('sortable-ghost');
      ghost.style.width = rect.width + 'px';
      ghost.style.height = rect.height + 'px';
      ghost.style.left = rect.left + 'px';
      ghost.style.top = rect.top + 'px';
      document.body.appendChild(ghost);
      const placeholder = h('div', 'sortable-placeholder');
      placeholder.style.height = rect.height + 'px';
      container.insertBefore(placeholder, state.sourceRow);
      state.sourceRow.classList.add('sortable-source-hidden');
      state.ghost = ghost;
      state.placeholder = placeholder;
      state.offsetY = state.startY - rect.top;
      document.body.classList.add('sortable-active');
      state.raf = requestAnimationFrame(tickAutoScroll);
    };

    const onPointerMove = (e) => {
      if (!state || e.pointerId !== state.pointerId) return;
      state.lastY = e.clientY;
      if (!state.started) {
        if (Math.abs(e.clientY - state.startY) < 5) return;
        startVisualDrag();
      }
      e.preventDefault();
      state.ghost.style.top = (e.clientY - state.offsetY) + 'px';
      updateTargetFromClientY(e.clientY);
    };

    const onWheel = (e) => {
      if (!state || !state.started) return;
      container.scrollTop += e.deltaY;
      updateTargetFromClientY(state.lastY);
    };

    const onPointerUp = (e) => {
      if (!state || e.pointerId !== state.pointerId) return;
      finishDrag(true);
    };
    const onPointerCancel = (e) => {
      if (!state || e.pointerId !== state.pointerId) return;
      finishDrag(false);
    };

    const onPointerDown = (e) => {
      if (e.button !== 0) return;
      if (typeof opts.isEnabled === 'function' && !opts.isEnabled()) return;
      const row = e.target && e.target.closest ? e.target.closest(rowSelector) : null;
      if (!row || !container.contains(row)) return;
      const onHandle = handleSelector ? !!(e.target.closest && e.target.closest(handleSelector)) : false;
      if (!onHandle && e.target.closest && e.target.closest(ignoreSelector)) return;
      const rows = getRows();
      const fromIndex = rows.indexOf(row);
      if (fromIndex < 0 || rows.length < 2) return;
      state = {
        pointerId: e.pointerId,
        sourceRow: row,
        fromIndex,
        startY: e.clientY,
        lastY: e.clientY,
        offsetY: 0,
        started: false,
        ghost: null,
        placeholder: null,
        raf: 0
      };
      if (onHandle) {
        e.preventDefault();
        startVisualDrag();
      }
      window.addEventListener('pointermove', onPointerMove, true);
      window.addEventListener('pointerup', onPointerUp, true);
      window.addEventListener('pointercancel', onPointerCancel, true);
      window.addEventListener('wheel', onWheel, { capture: true, passive: true });
    };

    const onClickCapture = (e) => {
      if (Date.now() < suppressClickUntil) {
        e.preventDefault();
        e.stopPropagation();
      }
    };

    container.addEventListener('pointerdown', onPointerDown);
    container.addEventListener('click', onClickCapture, true);
    return () => {
      finishDrag(false);
      container.removeEventListener('pointerdown', onPointerDown);
      container.removeEventListener('click', onClickCapture, true);
    };
  }

  /* ---------------- library ---------------- */
  const LIBRARY_SHAPES = [
    { code: '1x1', label: '小方格 (1×1)', cs: 1, rs: 1, area: 1 },
    { code: '2x1', label: '宽横条 (2×1)', cs: 2, rs: 1, area: 2 },
    { code: '1x2', label: '高竖卡 (1×2)', cs: 1, rs: 2, area: 2 },
    { code: '1x3', label: '修长竖卡 (1×3)', cs: 1, rs: 3, area: 3 },
    { code: '3x1', label: '超宽横幅 (3×1)', cs: 3, rs: 1, area: 3 },
    { code: '2x2', label: '大方格 (2×2)', cs: 2, rs: 2, area: 4 },
    { code: '4x1', label: '通栏横幅 (4×1)', cs: 4, rs: 1, area: 4 },
    { code: '2x3', label: '高大海报 (2×3)', cs: 2, rs: 3, area: 6 },
    { code: '3x2', label: '大横幅 (3×2)', cs: 3, rs: 2, area: 6 }
  ];
  const MOSAIC_VARIANTS = [
    [[2, 2], [1, 1], [1, 2], [2, 1], [1, 1], [2, 1], [1, 2], [1, 1], [2, 2], [1, 2], [2, 1], [1, 1]],
    [[2, 1], [2, 2], [2, 1], [1, 2], [1, 1], [3, 1], [1, 1], [2, 2], [1, 1], [1, 2], [2, 1], [1, 1]],
    [[1, 2], [2, 1], [1, 1], [2, 2], [2, 1], [1, 1], [2, 2], [1, 1], [2, 1], [1, 2], [1, 1], [2, 1]],
    [[2, 2], [2, 1], [2, 1], [1, 1], [1, 2], [2, 2], [1, 1], [2, 1], [1, 2], [1, 1], [2, 1], [1, 1]],
    [[1, 1], [2, 2], [1, 2], [3, 1], [2, 1], [1, 1], [2, 1], [1, 2], [2, 2], [1, 1], [1, 1], [2, 1]]
  ];
  const MOSAIC_4_VARIANTS = [
    [[2, 2], [2, 1], [1, 1], [1, 1]],
    [[2, 1], [2, 2], [1, 1], [1, 1]],
    [[1, 2], [2, 2], [1, 1], [1, 1]],
    [[2, 1], [2, 1], [2, 2], [2, 1]]
  ];
  const MOSAIC_5_VARIANTS = [
    [[2, 2], [2, 2], [2, 1], [1, 1], [1, 1]],
    [[2, 1], [2, 2], [1, 2], [1, 1], [2, 1]],
    [[2, 2], [1, 2], [2, 1], [1, 1], [2, 1]],
    [[1, 2], [2, 2], [2, 1], [1, 1], [2, 1]]
  ];
  const MOSAIC_GRADS = [
    ['#1E3A8A', '#38BDF8'], ['#0F5257', '#2DD4BF'], ['#312E81', '#8B5CF6'],
    ['#164E63', '#64D2FF'], ['#1E293B', '#60A5FA'], ['#3B0764', '#A78BFA']
  ];
  function mosaicGrad(name) {
    let hash = 0;
    for (let i = 0; i < name.length; i += 1) hash = (hash * 31 + name.charCodeAt(i)) >>> 0;
    return MOSAIC_GRADS[hash % MOSAIC_GRADS.length];
  }
  function mosaicSpan(index, total) {
    const seed = (Number(S.mosaicSeed) >>> 0) || 1;
    if (total === 4) {
      const seq = MOSAIC_4_VARIANTS[seed % MOSAIC_4_VARIANTS.length];
      return seq[index % seq.length];
    }
    if (total === 5) {
      const seq = MOSAIC_5_VARIANTS[seed % MOSAIC_5_VARIANTS.length];
      return seq[index % seq.length];
    }
    const base = MOSAIC_VARIANTS[seed % MOSAIC_VARIANTS.length];
    const rotatedOffset = (seed >>> 4) % base.length;
    return base[(index + rotatedOffset) % base.length];
  }
  // 用持久化的 mosaicSeed 洗牌一次：首次随机，之后每次启动复用同一顺序；
  // span 序列保持不变，所以常见数量下仍然填满，只是哪张卡进大/小格由种子决定。
  function seededShuffle(items, seed) {
    const out = items.slice();
    let state = (Number(seed) >>> 0) || 0x9E3779B9;
    const rand = () => {
      state ^= state << 13; state >>>= 0;
      state ^= state >>> 17;
      state ^= state << 5; state >>>= 0;
      return state / 4294967296;
    };
    for (let i = out.length - 1; i > 0; i -= 1) {
      const j = Math.floor(rand() * (i + 1));
      const tmp = out[i]; out[i] = out[j]; out[j] = tmp;
    }
    return out;
  }
  function currentLibraryCols() {
    const mainEl = $('#main');
    const width = (mainEl && mainEl.clientWidth) || window.innerWidth || 1000;
    return width >= 1500 ? 6 : width >= 1100 ? 5 : width >= 760 ? 4 : width >= 560 ? 3 : 2;
  }
  function libraryShapesForCols(maxCols) {
    const cols = Math.max(2, maxCols || 2);
    return LIBRARY_SHAPES.filter(s => s.cs <= cols);
  }
  function parseShapeCode(code, maxCols) {
    const cols = Math.max(2, maxCols || 2);
    const hit = LIBRARY_SHAPES.find(s => s.code === code);
    if (!hit) return null;
    return [Math.min(hit.cs, cols), hit.rs];
  }
  function shapeCodeOf(span) {
    return (span && span.length >= 2) ? (span[0] + 'x' + span[1]) : '1x1';
  }
  function libraryShapeLabel(code) {
    const hit = LIBRARY_SHAPES.find(s => s.code === code);
    return hit ? hit.label : code;
  }
  function effectiveTileSpan(tileKey, index, total, maxCols) {
    const cols = Math.max(2, maxCols || 2);
    const custom = S.libraryShapes && S.libraryShapes[tileKey];
    const parsed = custom ? parseShapeCode(custom, cols) : null;
    if (parsed) return parsed;
    const base = mosaicSpan(index, total);
    return [Math.min(base[0], cols), base[1]];
  }
  function adjustTileShape(tileKey, action, fallbackSpan, maxCols) {
    const cols = Math.max(2, maxCols || 2);
    const allowed = libraryShapesForCols(cols);
    const curCode = (S.libraryShapes && S.libraryShapes[tileKey]) || shapeCodeOf(fallbackSpan);
    const curIdx = Math.max(0, allowed.findIndex(s => s.code === curCode));
    const cur = allowed[curIdx] || allowed[0];
    let next = cur;
    if (action === 'enlarge') {
      next = allowed.find((s, i) => i > curIdx && s.area > cur.area) || allowed[Math.min(allowed.length - 1, curIdx + 1)] || cur;
    } else if (action === 'shrink') {
      const smaller = allowed.slice(0, curIdx).reverse().find(s => s.area < cur.area);
      next = smaller || allowed[Math.max(0, curIdx - 1)] || cur;
    } else if (action === 'morph') {
      next = allowed[(curIdx + 1) % allowed.length] || cur;
    } else if (LIBRARY_SHAPES.some(s => s.code === action)) {
      next = allowed.find(s => s.code === action) || cur;
    }
    if (!S.libraryShapes || typeof S.libraryShapes !== 'object') S.libraryShapes = {};
    S.libraryShapes[tileKey] = next.code;
    saveStore();
    return next;
  }
  function platformOfPlaylist(playlist) {
    if (!playlist) return 'lm';
    const pid = String(playlist.portableId || '').trim().toLowerCase();
    if (pid.startsWith('huawei-')) return 'hw';
    if (pid.startsWith('tx:')) return 'tx';
    if (pid.startsWith('wy:')) return 'wy';
    if (pid.startsWith('kg:')) return 'kg';
    if (pid.startsWith('kw:')) return 'kw';
    const name = String(playlist.name || '').trim();
    if (name.startsWith('华为音乐')) return 'hw';
    if (name.startsWith('QQ音乐') || name.startsWith('QQ 音乐')) return 'tx';
    if (name.startsWith('网易云')) return 'wy';
    if (name.startsWith('酷狗')) return 'kg';
    if (name.startsWith('酷我')) return 'kw';
    return 'lm';
  }
  function buildLibraryTiles(platformTab) {
    const tab = ['lm', ...ACCOUNT_PLATFORM_ORDER].includes(platformTab) ? platformTab : (S.libraryPlatformTab || 'lm');
    const allPlaylists = (S.library || []).filter(playlist => playlist && playlist.isFavorite !== true);
    if (tab === 'lm') {
      const libraryItems = allPlaylists.filter(pl => platformOfPlaylist(pl) === 'lm');
      const favList = displayFavorites();
      const recentList = displayRecent();
      const favBuiltIn = (S.library || []).find(p => p && p.isFavorite === true);
      const favCover = (favBuiltIn && (favBuiltIn.customCover || favBuiltIn.cover)) || S.favoriteCustomCover || rawCoverOf(favList.find(s => rawCoverOf(s)));
      const recentCover = rawCoverOf(recentList.find(s => rawCoverOf(s)));
      const localCover = rawCoverOf(S.localTracks.find(s => rawCoverOf(s)));
      const tiles = [];
      tiles.push({ tileKey: '__favorite__', tileKind: 'favorites', cover: favCover, icon: 'heartFill', countText: favList.length + ' 首歌曲',
        name: '我的收藏', detail: isHuaweiMergeFavorites() ? '已融合各平台收藏' : '你收藏的歌曲',
        onClick: () => pushView({ name: 'playlist', kind: 'favorites', id: 'favorites', title: '我的收藏', count: favList.length, main: true }) });
      tiles.push({ tileKey: '__recent__', tileKind: 'recent', cover: recentCover, icon: 'clock', countText: recentList.length + ' 首歌曲',
        name: '最近播放', detail: isHuaweiMergeRecent() ? '已融合各平台最近播放' : '按最近播放时间排列',
        onClick: () => pushView({ name: 'playlist', kind: 'recent', id: 'recent', title: '最近播放', count: recentList.length, main: true }) });
      libraryItems.forEach(playlist => tiles.push({
        tileKey: 'pl:' + playlist.id, playlistId: playlist.id, cover: playlist.cover, icon: 'music', countText: (playlist.trackCount || 0) + ' 首歌曲',
        name: playlist.name || '歌单', detail: 'LxMine 本地歌单', onClick: () => openBuiltIn(playlist) }));
      tiles.push({ tileKey: '__local__', tileKind: 'local', cover: localCover, icon: 'music', countText: S.localTracks.length + ' 首本地歌曲',
        name: '本地音乐', detail: '导入电脑里的音频', onClick: openLocal });
      return { tiles, libraryItems };
    }
    const info = ACCOUNT_PLATFORM_INFO[tab];
    const libraryItems = allPlaylists.filter(pl => platformOfPlaylist(pl) === tab);
    const tiles = [];
    const hasBuiltinFav = libraryItems.some(pl => {
      const pid = String(pl.portableId || '').toLowerCase();
      return pid === 'huawei-favorites' || pid === `${tab}:fav`;
    });
    const cachedFavs = platformFavoritesOf(tab);
    if (!hasBuiltinFav && (cachedFavs.length > 0 || isPlatformLoggedIn(tab))) {
      tiles.push({
        tileKey: `pf:${tab}:fav`, tileKind: 'platform-favorites',
        cover: rawCoverOf(cachedFavs.find(s => rawCoverOf(s))), icon: 'heartFill',
        countText: cachedFavs.length + ' 首歌曲',
        name: info.favName, detail: '平台云端喜欢 · 双向同步',
        onClick: () => pushView({ name: 'playlist', kind: 'platform-favorites', platform: tab, id: `${tab}:fav`, title: info.favName, count: cachedFavs.length, main: true })
      });
    }
    const hasBuiltinRecent = libraryItems.some(pl => {
      const pid = String(pl.portableId || '').toLowerCase();
      return pid === 'huawei-recent' || pid === `${tab}:recent`;
    });
    const cachedRec = platformRecentOf(tab);
    if (!hasBuiltinRecent) {
      tiles.push({
        tileKey: `pf:${tab}:recent`, tileKind: 'platform-recent',
        cover: rawCoverOf(cachedRec.find(s => rawCoverOf(s))), icon: 'clock',
        countText: cachedRec.length + ' 首歌曲',
        name: info.recentName, detail: cachedRec.length ? '按最近播放时间排列' : '暂无最近播放记录',
        onClick: () => pushView({ name: 'playlist', kind: 'platform-recent', platform: tab, id: `${tab}:recent`, title: info.recentName, count: cachedRec.length, main: true })
      });
    }
    libraryItems.forEach(playlist => {
      const pid = String(playlist.portableId || '').toLowerCase();
      const isFavPl = pid === 'huawei-favorites' || pid === `${tab}:fav`;
      const isRecPl = pid === 'huawei-recent' || pid === `${tab}:recent`;
      const isSavedPl = pid.startsWith('huawei-saved-') || pid.startsWith(`${tab}:saved:`);
      tiles.push({
        tileKey: 'pl:' + playlist.id, playlistId: playlist.id, cover: playlist.cover,
        icon: isFavPl ? 'heartFill' : (isRecPl ? 'clock' : 'music'),
        countText: (playlist.trackCount || 0) + ' 首歌曲',
        name: playlist.name || '歌单',
        detail: isFavPl ? '平台喜欢 · 双向同步' : (isRecPl ? '按最近播放时间排列' : (isSavedPl ? `${info.name}收藏歌单` : `${info.name}自建歌单 · 双向同步`)),
        onClick: () => openBuiltIn(playlist)
      });
    });
    return { tiles, libraryItems };
  }
  function resolveOrderedLibraryTiles(tiles) {
    if ((S.libraryPlatformTab || 'lm') !== 'lm') return tiles;
    const manual = Array.isArray(S.libraryOrder) ? S.libraryOrder.filter(Boolean) : [];
    if (!manual.length) return seededShuffle(tiles, S.mosaicSeed);
    const byKey = new Map(tiles.map(t => [t.tileKey, t]));
    const out = [];
    const used = new Set();
    for (const k of manual) {
      const hit = byKey.get(k);
      if (hit && !used.has(k)) { used.add(k); out.push(hit); }
    }
    for (const t of tiles) {
      if (!used.has(t.tileKey)) out.push(t);
    }
    return out;
  }
  function pinLibraryTileTop(tileKey, currentOrderedKeys) {
    const base = (Array.isArray(S.libraryOrder) && S.libraryOrder.length) ? S.libraryOrder.slice() : (currentOrderedKeys || []).slice();
    S.libraryOrder = [tileKey, ...base.filter(k => k !== tileKey)];
    saveStore();
    renderLibrary();
    notify('已置顶到曲库首位');
  }
  function openLibraryPopupMenu(anchorOrEvent, items) {
    closeSongContextMenu();
    const menu = h('div', 'song-ctx-menu glass popover');
    items.forEach(item => {
      const btn = h('button', 'song-ctx-item' + (item.danger ? ' danger' : ''), item.label);
      btn.type = 'button';
      btn.onclick = ev => { ev.stopPropagation(); closeSongContextMenu(); item.onClick(); };
      menu.appendChild(btn);
    });
    document.body.appendChild(menu);
    const rect = menu.getBoundingClientRect();
    let x = 120, y = 120;
    if (anchorOrEvent && typeof anchorOrEvent.getBoundingClientRect === 'function') {
      const ar = anchorOrEvent.getBoundingClientRect();
      x = ar.right - rect.width;
      y = ar.bottom + 8;
    } else if (anchorOrEvent && Number.isFinite(anchorOrEvent.clientX)) {
      x = anchorOrEvent.clientX;
      y = anchorOrEvent.clientY;
    }
    x = Math.max(8, Math.min(window.innerWidth - rect.width - 8, x));
    y = Math.max(8, Math.min(window.innerHeight - rect.height - 8, y));
    menu.style.left = x + 'px';
    menu.style.top = y + 'px';
    const onPointerDown = e => { if (!menu.contains(e.target)) closeSongContextMenu(); };
    const onKeyDown = e => { if (e.key === 'Escape') closeSongContextMenu(); };
    setTimeout(() => {
      document.addEventListener('pointerdown', onPointerDown, true);
      document.addEventListener('keydown', onKeyDown, true);
    }, 0);
    activeSongCtxCleanup = () => {
      document.removeEventListener('pointerdown', onPointerDown, true);
      document.removeEventListener('keydown', onKeyDown, true);
      menu.remove();
    };
  }
  function openLibraryDiyModal() {
    const { tiles } = buildLibraryTiles();
    let ordered = resolveOrderedLibraryTiles(tiles);
    const maxCols = currentLibraryCols();
    const backdrop = h('div', 'manual-order-backdrop');
    const box = h('div', 'manual-order-box lib-diy-box glass');
    const head = h('div', 'manual-order-head');
    const copy = h('div', '');
    copy.append(h('strong', '', '曲库布局 DIY'), h('small', '', '拖动调整歌单顺序（支持拖到边缘自动滚动），自由增大、缩小或切换卡片形态'));
    const closeBtn = h('button', 'manual-order-close', '关闭');
    head.append(copy, closeBtn);

    const bar = h('div', 'lib-diy-bar');
    const modeBtn = h('button', 'pill-btn', S.libraryViewMode === 'list' ? '当前：常规列表（点此切拼贴）' : '当前：拼贴模式（点此切列表）');
    modeBtn.type = 'button';
    modeBtn.onclick = () => {
      S.libraryViewMode = S.libraryViewMode === 'list' ? 'mosaic' : 'list';
      modeBtn.textContent = S.libraryViewMode === 'list' ? '当前：常规列表（点此切拼贴）' : '当前：拼贴模式（点此切列表）';
      saveStore();
      renderLibrary();
      draw();
    };
    const shuffleBtn = h('button', 'pill-btn', '随机洗牌');
    shuffleBtn.type = 'button';
    shuffleBtn.onclick = () => {
      S.mosaicSeed = Math.floor(Math.random() * 0x7fffffff) + 1;
      S.libraryOrder = [];
      S.libraryShapes = {};
      saveStore();
      ordered = resolveOrderedLibraryTiles(buildLibraryTiles().tiles);
      renderLibrary();
      draw();
      notify('已随机重排曲库');
    };
    const resetBtn = h('button', 'pill-btn', '恢复默认');
    resetBtn.type = 'button';
    resetBtn.onclick = () => {
      S.libraryViewMode = 'list';
      S.libraryOrder = [];
      S.libraryShapes = {};
      saveStore();
      modeBtn.textContent = '当前：常规列表（点此切拼贴）';
      ordered = resolveOrderedLibraryTiles(buildLibraryTiles().tiles);
      renderLibrary();
      draw();
      notify('已恢复默认列表曲库布局');
    };
    bar.append(modeBtn, shuffleBtn, resetBtn);

    const body = h('div', 'manual-order-list');
    const foot = h('div', 'manual-order-foot');
    const countText = h('span', 'manual-order-count', ordered.length + ' 项');
    const doneBtn = h('button', 'pill-btn accent', '完成');
    doneBtn.type = 'button';
    foot.append(countText, doneBtn);

    let cleanupSortable = () => {};
    const close = () => { cleanupSortable(); backdrop.remove(); };
    const persistOrder = () => {
      S.libraryOrder = ordered.map(t => t.tileKey);
      saveStore();
      renderLibrary();
    };
    const draw = () => {
      body.replaceChildren();
      const total = ordered.length;
      ordered.forEach((tile, index) => {
        const row = h('div', 'lib-diy-row');
        const handle = h('span', 'manual-order-handle sortable-handle', '≡');
        const idxEl = h('span', 'manual-order-index', String(index + 1).padStart(2, '0'));
        const art = h('div', 'lib-diy-art');
        const grad = mosaicGrad(tile.name || '');
        if (tile.cover) {
          art.style.backgroundImage = 'url("' + coverUrl(tile.cover).replace(/"/g, '%22') + '"), linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
        } else {
          art.style.backgroundImage = 'linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
          const ic = svgIcon(tile.icon || 'music'); ic.style.width = '20px'; ic.style.height = '20px'; ic.style.color = '#fff';
          art.appendChild(ic);
        }
        const span = effectiveTileSpan(tile.tileKey, index, total, maxCols);
        const code = shapeCodeOf(span);
        const main = h('div', 'manual-order-main');
        main.append(
          h('strong', '', tile.name),
          h('small', '', tile.countText + (S.libraryViewMode === 'mosaic' ? (' · ' + libraryShapeLabel(code)) : ''))
        );
        const acts = h('div', 'lib-diy-acts');
        const pinBtn = h('button', 'lib-diy-btn', '置顶'); pinBtn.type = 'button';
        pinBtn.disabled = index === 0;
        pinBtn.onclick = ev => {
          ev.stopPropagation();
          if (index === 0) return;
          const [moved] = ordered.splice(index, 1);
          ordered.unshift(moved);
          persistOrder();
          draw();
        };
        acts.appendChild(pinBtn);
        if (S.libraryViewMode === 'mosaic') {
          const shrinkBtn = h('button', 'lib-diy-btn', '缩小'); shrinkBtn.type = 'button';
          shrinkBtn.onclick = ev => { ev.stopPropagation(); adjustTileShape(tile.tileKey, 'shrink', span, maxCols); renderLibrary(); draw(); };
          const growBtn = h('button', 'lib-diy-btn', '增大'); growBtn.type = 'button';
          growBtn.onclick = ev => { ev.stopPropagation(); adjustTileShape(tile.tileKey, 'enlarge', span, maxCols); renderLibrary(); draw(); };
          const morphBtn = h('button', 'lib-diy-btn accent', '变形'); morphBtn.type = 'button';
          morphBtn.onclick = ev => { ev.stopPropagation(); adjustTileShape(tile.tileKey, 'morph', span, maxCols); renderLibrary(); draw(); };
          acts.append(shrinkBtn, growBtn, morphBtn);
        }
        row.append(handle, idxEl, art, main, acts);
        body.appendChild(row);
      });
    };
    cleanupSortable = installSortableList(body, {
      rowSelector: '.lib-diy-row',
      handleSelector: '.sortable-handle',
      onMove: (from, to) => {
        const [moved] = ordered.splice(from, 1);
        ordered.splice(to, 0, moved);
        persistOrder();
        draw();
      }
    });
    closeBtn.onclick = close;
    doneBtn.onclick = close;
    backdrop.onclick = ev => { if (ev.target === backdrop) close(); };
    box.append(head, bar, body, foot);
    backdrop.appendChild(box);
    document.body.appendChild(backdrop);
    draw();
  }
  // 时刻/相册式拼贴：固定 14px 间距和窗口边距，卡片尺寸/比例支持用户 DIY 增大/缩小/变形。
  function libraryCard(opts, index, total, maxCols, allKeys) {
    const node = h('div', 'mosaic-tile');
    if (opts.tileKind) node.dataset.tileKind = opts.tileKind;
    if (opts.playlistId) node.dataset.playlistId = opts.playlistId;
    if (opts.tileKey) node.dataset.tileKey = opts.tileKey;
    const span = effectiveTileSpan(opts.tileKey, index, total, maxCols);
    node.style.gridColumn = 'span ' + span[0];
    node.style.gridRow = 'span ' + span[1];
    const art = h('div', 'art');
    const grad = mosaicGrad(opts.name || '');
    if (opts.cover) {
      art.style.backgroundImage = 'url("' + coverUrl(opts.cover).replace(/"/g, '%22') + '"), linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
    } else {
      art.style.backgroundImage = 'linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
      art.appendChild(iconGlyph(opts.icon || 'music'));
    }
    const shade = h('div', 'shade');
    const count = h('div', 'count', opts.countText);
    const copy = h('div', 'copy');
    copy.append(h('h3', '', opts.name), h('p', '', opts.detail));
    node.append(art, shade, count, copy);
    node.onclick = opts.onClick;
    node.oncontextmenu = ev => {
      ev.preventDefault();
      openLibraryPopupMenu(ev, [
        { label: '置顶到首位', onClick: () => pinLibraryTileTop(opts.tileKey, allKeys) },
        { label: '增大卡片', onClick: () => { adjustTileShape(opts.tileKey, 'enlarge', span, maxCols); renderLibrary(); } },
        { label: '缩小卡片', onClick: () => { adjustTileShape(opts.tileKey, 'shrink', span, maxCols); renderLibrary(); } },
        { label: '切换形态（变形）', onClick: () => { const s = adjustTileShape(opts.tileKey, 'morph', span, maxCols); renderLibrary(); notify('已切换为 ' + s.label); } },
        { label: '曲库布局 DIY（排序与变形）…', onClick: openLibraryDiyModal },
        { label: '切换为常规列表模式', onClick: () => { S.libraryViewMode = 'list'; saveStore(); renderLibrary(); } }
      ]);
    };
    return node;
  }
  function libraryListRow(opts, allKeys) {
    const row = h('div', 'lib-list-row');
    if (opts.tileKind) row.dataset.tileKind = opts.tileKind;
    if (opts.playlistId) row.dataset.playlistId = opts.playlistId;
    const art = h('div', 'lib-list-art');
    const grad = mosaicGrad(opts.name || '');
    if (opts.cover) {
      art.style.backgroundImage = 'url("' + coverUrl(opts.cover).replace(/"/g, '%22') + '"), linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
    } else {
      art.style.backgroundImage = 'linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
      const ic = svgIcon(opts.icon || 'music'); ic.style.width = '24px'; ic.style.height = '24px'; ic.style.color = '#fff';
      art.appendChild(ic);
    }
    const copy = h('div', 'lib-list-copy');
    copy.append(h('strong', '', opts.name), h('small', '', opts.countText + ' · ' + opts.detail));
    row.append(art, copy, h('span', 'lib-list-chevron', '›'));
    row.onclick = opts.onClick;
    row.oncontextmenu = ev => {
      ev.preventDefault();
      openLibraryPopupMenu(ev, [
        { label: '置顶到首位', onClick: () => pinLibraryTileTop(opts.tileKey, allKeys) },
        { label: '曲库布局 DIY（排序）…', onClick: openLibraryDiyModal },
        { label: '切换为拼贴模式', onClick: () => { S.libraryViewMode = 'mosaic'; saveStore(); renderLibrary(); } }
      ]);
    };
    return row;
  }
  const repairedPlaylistIds = new Set();
  async function repairLibraryMosaicCovers(libraryItems, grid) {
    const updateTileArt = (selector, nextCover, seedName) => {
      if (!grid || !grid.isConnected || !nextCover) return;
      const tileArt = grid.querySelector(selector + ' .art');
      if (!tileArt) return;
      const grad = mosaicGrad(seedName || '');
      tileArt.replaceChildren();
      tileArt.style.backgroundImage = 'url("' + coverUrl(nextCover).replace(/"/g, '%22') + '"), linear-gradient(135deg,' + grad[0] + ',' + grad[1] + ')';
    };
    if (S.favorites.length && !S.favorites.some(s => rawCoverOf(s))) {
      await hydrateCovers(S.favorites.slice(0, 6), () => {
        const covered = S.favorites.find(s => rawCoverOf(s));
        if (covered) updateTileArt('.mosaic-tile[data-tile-kind="favorites"]', rawCoverOf(covered), '我的收藏');
      });
    }
    if (S.recentlyPlayed.length && !S.recentlyPlayed.some(s => rawCoverOf(s))) {
      await hydrateCovers(S.recentlyPlayed.slice(0, 6), () => {
        const covered = S.recentlyPlayed.find(s => rawCoverOf(s));
        if (covered) updateTileArt('.mosaic-tile[data-tile-kind="recent"]', rawCoverOf(covered), '最近播放');
      });
    }
    if (!window.desktopWindow || typeof window.desktopWindow.readBuiltInPlaylist !== 'function') return;
    for (const pl of Array.isArray(libraryItems) ? libraryItems : []) {
      if (!pl || pl.cover || !(pl.trackCount > 0) || repairedPlaylistIds.has(pl.id)) continue;
      repairedPlaylistIds.add(pl.id);
      try {
        const page = await window.desktopWindow.readBuiltInPlaylist(pl.id, { offset: 0, limit: 24 });
        const tracks = (page && Array.isArray(page.tracks)) ? page.tracks : [];
        if (!tracks.length) continue;
        let found = rawCoverOf(tracks.find(t => rawCoverOf(t)));
        if (!found && window.lxMusic && typeof window.lxMusic.songCovers === 'function') {
          const urls = await window.lxMusic.songCovers(tracks.slice(0, 6));
          const hitIdx = Array.isArray(urls) ? urls.findIndex(u => String(u || '').trim()) : -1;
          if (hitIdx >= 0) {
            found = String(urls[hitIdx]).trim();
            const updatedTrack = Object.assign({}, tracks[hitIdx], { cover: found, coverUrl: found });
            if (typeof window.lxMusic.replacePlaylistTrack === 'function') {
              await window.lxMusic.replacePlaylistTrack({ playlistId: pl.id, index: hitIdx, track: updatedTrack }).catch(() => {});
            }
          }
        }
        if (found) {
          pl.cover = found;
          updateTileArt('.mosaic-tile[data-playlist-id="' + pl.id + '"]', found, pl.name);
        }
      } catch (_) {}
    }
  }
  function layoutMosaic(grid) {
    const width = grid.clientWidth;
    if (!width) return;
    const cols = width >= 1500 ? 6 : width >= 1100 ? 5 : width >= 760 ? 4 : width >= 560 ? 3 : 2;
    const gap = 14;
    const cell = (width - (cols - 1) * gap) / cols;
    grid.style.gridTemplateColumns = 'repeat(' + cols + ', minmax(0,1fr))';
    grid.style.gridAutoRows = Math.max(120, Math.round(cell * 0.72)) + 'px';
  }
  function refreshMosaic() {
    S.mosaicSeed = Math.floor(Math.random() * 0x7fffffff) + 1;
    S.libraryOrder = [];
    S.libraryShapes = {};
    saveStore();
    renderLibrary();
    notify('曲库排列已刷新');
  }
  function renderLibrary() {
    if (deferPageRefresh()) return;
    S.tab = 'library';
    setBodyMode('tab');
    const activePlatform = ['lm', ...ACCOUNT_PLATFORM_ORDER].includes(S.libraryPlatformTab) ? S.libraryPlatformTab : 'lm';
    S.libraryPlatformTab = activePlatform;
    const { tiles, libraryItems } = buildLibraryTiles(activePlatform);
    const tabSubtitle = activePlatform === 'lm'
      ? `${libraryItems.length} 个本地歌单`
      : `${ACCOUNT_PLATFORM_INFO[activePlatform].name} · ${tiles.length} 个歌单`;
    let refreshLibraryContent = () => {};
    const toggleLibraryFloatSearch = (ev) => {
      if (isPageFloatSearchOpen()) {
        closePageFloatSearch({ clearQuery: true });
        return;
      }
      openPageFloatSearch({
        anchor: (ev && ev.currentTarget) || null,
        query: S.libraryQuery || '',
        placeholder: '搜索当前曲库歌单或歌曲',
        onChange: (val) => {
          S.libraryQuery = val;
          refreshLibraryContent();
        },
        onClose: () => {
          if (S.libraryQuery) {
            S.libraryQuery = '';
            refreshLibraryContent();
          }
        },
      });
    };
    setHeader('曲库', tabSubtitle, {
      actions: [
        { icon: 'search', label: '搜索曲库歌单与歌曲', onClick: toggleLibraryFloatSearch },
        { icon: S.libraryViewMode === 'list' ? 'viewGrid' : 'viewList', label: S.libraryViewMode === 'list' ? '切换为卡片视图' : '切换为列表视图', onClick: () => {
          S.libraryViewMode = S.libraryViewMode === 'list' ? 'mosaic' : 'list';
          saveStore();
          renderLibrary();
        } },
        { icon: 'refresh', label: '曲库布局与 DIY', onClick: (ev) => {
          const anchor = (ev && ev.currentTarget) || ev;
          openLibraryPopupMenu(anchor, [
            { label: S.libraryViewMode === 'list' ? '切换为卡片拼贴视图' : '切换为常规列表视图', onClick: () => { S.libraryViewMode = S.libraryViewMode === 'list' ? 'mosaic' : 'list'; saveStore(); renderLibrary(); } },
            { label: 'DIY 排序与变形…', onClick: openLibraryDiyModal },
            { label: '随机排列', onClick: refreshMosaic },
            { label: '恢复默认列表布局', onClick: () => { S.libraryViewMode = 'list'; S.libraryOrder = []; S.libraryShapes = {}; saveStore(); renderLibrary(); notify('已恢复默认列表曲库布局'); } }
          ]);
        } },
        { icon: 'download', label: '下载管理', onClick: () => pushView({ name: 'downloads', title: '下载', main: true }) },
        { icon: 'import', label: '导入歌单', onClick: openImportPlaylist },
        { icon: 'plus', label: '新建歌单', onClick: () => openCreatePlaylist(activePlatform) }
      ]
    });
    const root = mainRoot();
    // 顶部平台切换胶囊栏（对齐首页快捷胶囊栏风格）
    const chipsRow = h('div', 'home-chips lib-platform-chips');
    const platformTabs = [
      { id: 'lm', label: 'LxMine', img: './lxmine/logo-lm.png' },
      ...ACCOUNT_PLATFORM_ORDER.map(p => ({ id: p, label: ACCOUNT_PLATFORM_INFO[p].name, img: ACCOUNT_PLATFORM_INFO[p].icon }))
    ];
    platformTabs.forEach(tabItem => {
      const chip = h('button', 'home-chip glass light' + (activePlatform === tabItem.id ? ' active' : ''));
      chip.type = 'button';
      if (tabItem.img) {
        const iconImg = h('img', 'home-chip-icon');
        iconImg.src = tabItem.img;
        iconImg.alt = tabItem.label;
        chip.appendChild(iconImg);
      } else {
        chip.appendChild(svgIcon(tabItem.svg));
      }
      chip.appendChild(h('span', 'home-chip-label', tabItem.label));
      chip.onclick = () => {
        if (S.libraryPlatformTab === tabItem.id) return;
        S.libraryPlatformTab = tabItem.id;
        renderLibrary();
      };
      chipsRow.appendChild(chip);
    });
    root.appendChild(chipsRow);
    root.appendChild(h('div', 'home-chips-space'));

    if (activePlatform !== 'lm') {
      const info = ACCOUNT_PLATFORM_INFO[activePlatform];
      const loggedIn = isPlatformLoggedIn(activePlatform);
      const banner = h('div', 'lib-plat-banner');
      const left = h('div', 'lib-plat-banner-left');
      const bIcon = h('img', 'lib-plat-banner-icon');
      bIcon.src = info.icon;
      bIcon.alt = info.name;
      const bCopy = h('div', 'lib-plat-banner-copy');
      if (loggedIn) {
        if (activePlatform === 'hw') {
          const hw = S.huaweiStatus || {};
          const accName = (hw.account && hw.account.displayName) || '已登录华为账号';
          const vipStr = (hw.membership && hw.membership.summaryText) || '已登录';
          bCopy.append(h('strong', '', `${info.name} · ${accName}`), h('small', '', `${vipStr} · 收藏与自建歌单支持双向同步`));
        } else {
          const rec = S.accountsStatus?.accounts?.[activePlatform] || {};
          bCopy.append(h('strong', '', `${info.name} · ${rec.nickname || '已登录'}`), h('small', '', `${rec.vipLabel || '普通账号'} · 收藏与自建歌单支持双向同步`));
        }
      } else {
        bCopy.append(h('strong', '', `${info.name}未登录`), h('small', '', `登录后自动同步${info.name}会员状态、收藏喜欢与歌单`));
      }
      left.append(bIcon, bCopy);
      const acts = h('div', 'lib-plat-banner-acts');
      if (loggedIn) {
        const syncBtn = h('button', 'pill-btn accent', '立即同步');
        syncBtn.type = 'button';
        syncBtn.onclick = async () => {
          syncBtn.disabled = true; syncBtn.textContent = '同步中…';
          try {
            if (activePlatform === 'hw') {
              const res = await window.lxMusic.huaweiSync({});
              if (res && res.status) S.huaweiStatus = res.status;
              await syncHuaweiCachedTracks(true);
            } else {
              await window.lxMusic.accountsSync(activePlatform);
              await syncAccountCachedFavorites(true);
            }
            await loadHome(true);
            notify(`${info.name}歌单与会员已同步`);
          } catch (error) {
            notify('同步失败：' + error.message);
          } finally {
            renderLibrary();
          }
        };
        const createBtn = h('button', 'pill-btn', '新建歌单');
        createBtn.type = 'button';
        createBtn.onclick = () => openCreatePlaylist(activePlatform);
        const cfgBtn = h('button', 'pill-btn', '账号管理');
        cfgBtn.type = 'button';
        cfgBtn.onclick = () => {
          S.selectedAccountTab = activePlatform;
          pushView({ name: 'settings-accounts', title: '音乐平台账号', main: false });
        };
        acts.append(syncBtn, createBtn, cfgBtn);
      } else {
        const loginNowBtn = h('button', 'pill-btn accent', '网页登录');
        loginNowBtn.type = 'button';
        loginNowBtn.onclick = async () => {
          loginNowBtn.disabled = true; loginNowBtn.textContent = '等待登录…';
          try {
            if (activePlatform === 'hw') {
              notify('此版本未安装华为音乐接入模块');
            } else {
              const res = await window.lxMusic.accountsBrowserLogin(activePlatform);
              await refreshAccountsStatus(true);
              await syncAccountCachedFavorites(true);
              await loadHome(true);
              if (res && res.ok) notify(`${info.name}登录成功（${(res.account && res.account.vipLabel) || '已验证'}）`);
              else if (res && res.message) notify(res.message);
            }
          } catch (error) {
            notify('登录失败：' + error.message);
          } finally {
            renderLibrary();
          }
        };
        const goCfgBtn = h('button', 'pill-btn', '前往设置');
        goCfgBtn.type = 'button';
        goCfgBtn.onclick = () => {
          S.selectedAccountTab = activePlatform;
          pushView({ name: 'settings-accounts', title: '音乐平台账号', main: false });
        };
        acts.append(loginNowBtn, goCfgBtn);
      }
      banner.append(left, acts);
      root.appendChild(banner);
    }

    const ordered = activePlatform === 'lm' ? resolveOrderedLibraryTiles(tiles) : tiles;
    const allKeys = ordered.map(t => t.tileKey);
    const contentHost = h('div', 'lib-content-host');
    root.appendChild(contentHost);

    const collectTabSearchSongs = () => {
      const pool = [];
      const seenSongs = new Set();
      const pushList = (arr) => {
        if (!Array.isArray(arr)) return;
        for (const s of arr) {
          if (!s) continue;
          const k = identity(s);
          if (!k || seenSongs.has(k)) continue;
          seenSongs.add(k);
          pool.push(s);
        }
      };
      if (activePlatform === 'lm') {
        pushList(displayFavorites());
        pushList(displayRecent());
        pushList(S.localTracks);
      } else {
        pushList(platformFavoritesOf(activePlatform));
        pushList(platformRecentOf(activePlatform));
      }
      libraryItems.forEach(pl => {
        if (Array.isArray(pl.items)) pushList(pl.items);
      });
      return pool;
    };

    refreshLibraryContent = () => {
      contentHost.replaceChildren();
      const q = String(S.libraryQuery || '').trim().toLowerCase();
      const filteredTiles = q
        ? ordered.filter(t => `${t.name || ''} ${t.detail || ''}`.toLowerCase().includes(q))
        : ordered;
      const matchedSongs = q
        ? collectTabSearchSongs().filter(s => `${s.name || ''} ${s.artist || s.singer || ''} ${s.albumName || s.album || ''}`.toLowerCase().includes(q)).slice(0, 60)
        : [];
      if (isPageFloatSearchOpen()) {
        updatePageFloatSearchCount(q ? `${filteredTiles.length} 个歌单 · ${matchedSongs.length} 首` : `${ordered.length} 个歌单`);
      }
      if (q && filteredTiles.length) {
        contentHost.appendChild(h('div', 'lib-search-section-title', `匹配歌单（${filteredTiles.length}）`));
      }
      if (filteredTiles.length) {
        if (S.libraryViewMode === 'list' || q) {
          const listWrap = h('div', 'lib-list-wrap');
          filteredTiles.forEach(opts => listWrap.appendChild(libraryListRow(opts, allKeys)));
          contentHost.appendChild(listWrap);
        } else {
          const grid = h('div', 'playlist-mosaic');
          const maxCols = currentLibraryCols();
          const total = filteredTiles.length;
          filteredTiles.forEach((opts, index) => grid.appendChild(libraryCard(opts, index, total, maxCols, allKeys)));
          contentHost.appendChild(grid);
          requestAnimationFrame(() => layoutMosaic(grid));
          void repairLibraryMosaicCovers(libraryItems, grid);
        }
      }
      if (q && matchedSongs.length) {
        contentHost.appendChild(h('div', 'lib-search-section-title', `匹配歌曲（${matchedSongs.length}）`));
        contentHost.appendChild(songListCard(matchedSongs, matchedSongs));
      }
      if (q && !filteredTiles.length && !matchedSongs.length) {
        const hint = h('div', 'empty-hint', `当前曲库中没有匹配「${S.libraryQuery.trim()}」的歌单或歌曲`);
        hint.style.marginTop = '18px';
        contentHost.appendChild(hint);
        return;
      }
      if (!q && activePlatform === 'lm' && !libraryItems.length) {
        const hint = h('div', 'empty-hint', '还没有本地自建歌单。点击右上角导入歌单或新建歌单。');
        hint.style.marginTop = '18px';
        contentHost.appendChild(hint);
      } else if (!q && activePlatform !== 'lm' && !ordered.length) {
        const info = ACCOUNT_PLATFORM_INFO[activePlatform];
        const hint = h('div', 'empty-hint', isPlatformLoggedIn(activePlatform)
          ? `暂无已同步的${info.name}歌单，点击上方「立即同步」或「新建歌单」。`
          : `登录${info.name}账号后即可在此查看和双向管理该平台歌单。`);
        hint.style.marginTop = '18px';
        contentHost.appendChild(hint);
      }
    };
    refreshLibraryContent();
  }
  function iconGlyph(name) {
    const box = h('div', '');
    box.style.width = '54px'; box.style.height = '54px'; box.style.color = 'var(--accent)';
    const svg = svgIcon(name); svg.style.width = '54px'; svg.style.height = '54px';
    box.appendChild(svg); return box;
  }

  async function openImportPlaylist() {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '导入歌单'));
    box.appendChild(h('p', 'muted', '支持网易云、QQ、酷我、酷狗、汽水的分享内容和 LX 的 .lxmc / JSON 文件。汽水歌曲播放时匹配同名同歌手版本。'));
    const input = h('textarea');
    input.placeholder = 'https://music.163.com/playlist?id=... 或 LX JSON';
    const actions = h('div', 'modal-actions');
    const cancel = h('button', 'pill-btn', '取消'); cancel.onclick = () => closeModal(backdrop);
    const confirm = h('button', 'pill-btn accent', '导入');
    const chooseFile = h('button', 'pill-btn', '选择歌单文件');
    chooseFile.onclick = async () => {
      chooseFile.disabled = true;
      try {
        const result = await window.lxMusic.importPlaylistFile();
        if (!result) return;
        notify(['已导入 ' + result.importedLists + ' 个歌单，共 ' + result.imported + ' 首', ...(result.warnings || [])].join('\n'));
        window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
        closeModal(backdrop);
        await loadHome(true);
        if (S.tab === 'library') renderLibrary();
      } catch (error) { notify('导入失败：' + error.message); }
      finally { chooseFile.disabled = false; }
    };
    confirm.onclick = async () => {
      const value = input.value.trim();
      if (!value) return notify('请先粘贴歌单链接或 JSON');
      confirm.disabled = true; confirm.textContent = '导入中…';
      try {
        const result = await window.lxMusic.importPlaylist(value);
        notify(['已导入 ' + result.importedLists + ' 个歌单，共 ' + result.imported + ' 首', ...(result.warnings || [])].join('\n'));
        window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
        closeModal(backdrop);
        await loadHome(true);
        if (S.tab === 'library') renderLibrary();
      } catch (error) {
        notify('导入失败：' + error.message);
        confirm.disabled = false; confirm.textContent = '导入';
      }
    };
    actions.append(chooseFile, cancel, confirm);
    box.append(input, actions);
    backdrop.appendChild(box);
  }
  async function openCreatePlaylist(defaultPlatform) {
    const loggedIn = loggedInAccountPlatforms();
    let targetPlatform = (defaultPlatform && loggedIn.includes(defaultPlatform)) ? defaultPlatform : 'lm';
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '新建歌单'));
    if (loggedIn.length) {
      const pickWrap = h('div', 'batch-collect-targets');
      const chips = [];
      const refreshChips = () => chips.forEach(c => c.btn.classList.toggle('accent', c.id === targetPlatform));
      const addTarget = (id, label) => {
        const btn = h('button', 'pill-btn' + (targetPlatform === id ? ' accent' : ''), label);
        btn.type = 'button';
        btn.onclick = () => { targetPlatform = id; refreshChips(); };
        pickWrap.appendChild(btn);
        chips.push({ id, btn });
      };
      addTarget('lm', 'LxMine 本地');
      loggedIn.forEach(p => addTarget(p, ACCOUNT_PLATFORM_INFO[p].shortName));
      box.appendChild(pickWrap);
    }
    const input = h('input'); input.type = 'text'; input.placeholder = '歌单名称';
    const actions = h('div', 'modal-actions');
    const cancel = h('button', 'pill-btn', '取消'); cancel.onclick = () => closeModal(backdrop);
    const confirm = h('button', 'pill-btn accent', '创建');
    confirm.onclick = async () => {
      const name = input.value.trim();
      if (!name) return notify('请输入歌单名称');
      confirm.disabled = true; confirm.textContent = '创建中…';
      try {
        if (targetPlatform !== 'lm' && window.lxMusic?.accountsPlaylistCreate) {
          const res = await window.lxMusic.accountsPlaylistCreate({ platform: targetPlatform, name });
          if (res && res.ok === false) throw new Error(res.error || '创建失败');
          const pName = ACCOUNT_PLATFORM_INFO[targetPlatform]?.name || targetPlatform;
          window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
          closeModal(backdrop);
          await loadHome(true);
          if (S.tab === 'library') renderLibrary();
          notify(`已创建「${name}」` + (res && res.cloudSynced ? `（已同步至${pName}云端）` : (res && res.note ? `（${res.note}）` : '')));
        } else {
          await window.desktopWindow.createBuiltInPlaylist(name);
          window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
          closeModal(backdrop);
          await loadHome(true);
          if (S.tab === 'library') renderLibrary();
          notify('已创建「' + name + '」');
        }
      } catch (error) {
        notify('创建失败：' + error.message);
        confirm.disabled = false; confirm.textContent = '创建';
      }
    };
    actions.append(cancel, confirm);
    box.append(input, actions);
    backdrop.appendChild(box);
    setTimeout(() => input.focus(), 30);
  }

  /* ---------------- playlist detail ---------------- */
  async function loadPlaylistTracks(view) {
    if (view.kind === 'favorites') return displayFavorites();
    if (view.kind === 'recent') return displayRecent();
    if (view.kind === 'platform-favorites') return platformFavoritesOf(view.platform).slice();
    if (view.kind === 'platform-recent') return platformRecentOf(view.platform).slice();
    if (view.kind === 'builtin') {
      const result=await window.LxPagination.collectAll(async(page,limit)=>{
        const data=await window.desktopWindow.readBuiltInPlaylist(view.id,{offset:(page-1)*limit,limit});
        if(!data||data.ok===false)throw new Error(data?.error||'歌单不可用');
        return {...data,items:data.tracks||[]};
      },{limit:500});
      return result.items;
    }
    if (view.kind === 'local') return S.localTracks.slice();
    if (view.id === 'daily-30' && S.feed && S.feed.dailySongs) return S.feed.dailySongs;
    if (view.feedItem && view.feedItem.parts && view.feedItem.parts.length) {
      // 大融合榜单：并行拉取各部分、按标称数量截断后交错，保证与卡片数量一致。
      const parts = view.feedItem.parts;
      const settled = await Promise.all(parts.map(part => window.lxMusic.feedTracks(part).then(r => r.items).catch(() => [])));
      const out = [], seen = new Set();
      for (let i = 0; i < settled.length; i++) {
        const part = parts[i], items = settled[i];
        if (!items.length) continue;
        const cap = part.count > 0 ? part.count : items.length;
        for (const song of items.slice(0, cap)) {
          const k = song.source + ':' + song.id;
          if (!seen.has(k)) { seen.add(k); out.push(song); }
        }
      }
      return out;
    }
    if(view.feedItem?.source){const r=await window.lxMusic.feedTracks(view.feedItem);view.warning=r.warning;return r.items;}
    const result = await getJson('/api/playlist/tracks?id=' + encodeURIComponent(view.id));
    if(result.unavailable)view.warning=result.unavailable+' 首歌曲的平台资料暂不可获取，已显示其余全部歌曲';
    return result.tracks || [];
  }
  /* ---------------- list tools: search / sort / manual order ---------------- */
  // 与移动端同一套列表工具：搜索只作用于当前列表；排序只改变展示顺序，不改原歌单。
  const listCollator = new Intl.Collator('zh-Hans-CN', { sensitivity: 'base' });
  function arrangeSongs(songs, state) {
    const tools = state || {};
    const query = String(tools.query || '').trim().toLowerCase();
    let list = query
      ? songs.filter(song => ((song.name || '') + ' ' + (song.artist || song.singer || '') + ' ' + (song.album || '')).toLowerCase().includes(query))
      : songs.slice();
    if (tools.mode === 'name') list.sort((a, b) => listCollator.compare(a.name || '', b.name || ''));
    else if (tools.mode === 'artist') list.sort((a, b) => listCollator.compare(a.artist || a.singer || '', b.artist || b.singer || '') || listCollator.compare(a.name || '', b.name || ''));
    else if (tools.mode === 'album') list.sort((a, b) => listCollator.compare(a.album || '', b.album || '') || listCollator.compare(a.name || '', b.name || ''));
    else if (tools.mode === 'manual' && tools.manual && tools.manual.length) {
      const rank = new Map();
      tools.manual.forEach((key, index) => rank.set(key, index));
      list.sort((a, b) => (rank.has(identity(a)) ? rank.get(identity(a)) : 999999) - (rank.has(identity(b)) ? rank.get(identity(b)) : 999999));
    }
    return list;
  }
  function openListSortMenu(anchor, songs, state, refresh, onPersistManual) {
    const choice = (mode, label) => ({
      label, checked: state.mode === mode,
      action: () => { state.mode = mode; refresh(); }
    });
    openAnchoredMenu(anchor, [
      choice('added', '添加顺序'),
      choice('name', '歌名首字母'),
      choice('artist', '歌手名'),
      choice('album', '专辑名首字'),
      { label: '自定义顺序（拖动）', checked: state.mode === 'manual', action: () => {
        showManualOrderDialog(arrangeSongs(songs, { mode: state.mode, manual: state.manual, query: '' }), async (keys, orderedSongs) => {
          if (typeof onPersistManual === 'function') {
            await onPersistManual(orderedSongs, keys);
            return;
          }
          state.manual = keys; state.mode = 'manual'; refresh();
        });
      } }
    ]);
  }
  async function executeBatchDownload(songs) {
    const downloadable = (Array.isArray(songs) ? songs : []).filter(item => item && item.source !== 'local' && item.provider !== 'local');
    if (!downloadable.length) return notify('请至少选择 1 首可下载的在线歌曲');
    if (window.lxMusic?.downloadBatch) {
      notify('请选择批量下载保存文件夹…');
      try {
        const dlPrefs = getQualityPrefs();
        const res = await window.lxMusic.downloadBatch(downloadable, dlPrefs.lx || S.quality, { qualityPrefs: dlPrefs, syncLyrics: S.downloadSyncLyrics === true });
        if (!res || res.canceled) return;
        refreshDownloads();
        notify(`已加入下载队列 ${res.started} 首` + (res.skipped ? `，跳过已存在 ${res.skipped} 首` : '') + (res.failed ? `，失败 ${res.failed} 首` : ''));
      } catch (error) { notify('批量下载失败：' + error.message); }
      return;
    }
    downloadable.forEach(song => downloadCurrent(song));
  }
  function downloadBatchSongs(songs, title) {
    const downloadable = (Array.isArray(songs) ? songs : []).filter(item => item && item.source !== 'local' && item.provider !== 'local');
    if (!downloadable.length) return notify('没有可下载的在线歌曲');
    const selected = new Set(downloadable.map((s, idx) => identity(s) || ('idx-' + idx)));
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '选择要下载的歌曲' + (title ? ' · ' + title : '')));
    const bar = h('div', 'batch-dl-bar');
    const allLabel = h('label', '');
    allLabel.style.display = 'inline-flex'; allLabel.style.alignItems = 'center'; allLabel.style.gap = '8px'; allLabel.style.cursor = 'pointer';
    const allCheck = h('input'); allCheck.type = 'checkbox'; allCheck.checked = true;
    const allSpan = h('span', '', `全选（已选 ${selected.size} / ${downloadable.length} 首）`);
    allLabel.append(allCheck, allSpan);
    const invertBtn = h('button', 'pill-btn', '反选'); invertBtn.type = 'button';
    bar.append(allLabel, invertBtn);
    box.appendChild(bar);
    const listWrap = h('div', 'batch-dl-list');
    const checks = [];
    const syncBar = () => {
      allSpan.textContent = `全选（已选 ${selected.size} / ${downloadable.length} 首）`;
      allCheck.checked = selected.size === downloadable.length;
      confirmBtn.textContent = `下载所选 (${selected.size})`;
      confirmBtn.disabled = selected.size === 0;
    };
    downloadable.forEach((song, idx) => {
      const k = identity(song) || ('idx-' + idx);
      const row = h('label', 'batch-dl-row');
      const ck = h('input'); ck.type = 'checkbox'; ck.checked = true;
      ck.onchange = () => { if (ck.checked) selected.add(k); else selected.delete(k); syncBar(); };
      const copy = h('div', 'copy');
      copy.append(h('strong', '', song.name || '未知歌曲'), h('small', '', (song.artist || song.singer || '未知歌手') + (song.album || song.albumName ? ' · ' + (song.album || song.albumName) : '')));
      row.append(ck, copy);
      listWrap.appendChild(row);
      checks.push({ k, ck });
    });
    allCheck.onchange = () => {
      checks.forEach(({ k, ck }) => { ck.checked = allCheck.checked; if (allCheck.checked) selected.add(k); else selected.delete(k); });
      syncBar();
    };
    invertBtn.onclick = () => {
      checks.forEach(({ k, ck }) => { ck.checked = !ck.checked; if (ck.checked) selected.add(k); else selected.delete(k); });
      syncBar();
    };
    box.appendChild(listWrap);
    const actions = h('div', 'modal-actions');
    const cancelBtn = h('button', 'pill-btn', '取消'); cancelBtn.type = 'button'; cancelBtn.onclick = () => closeModal(backdrop);
    const confirmBtn = h('button', 'pill-btn accent', `下载所选 (${selected.size})`); confirmBtn.type = 'button';
    confirmBtn.onclick = () => {
      const chosen = downloadable.filter((song, idx) => selected.has(identity(song) || ('idx-' + idx)));
      closeModal(backdrop);
      if (chosen.length) void executeBatchDownload(chosen);
    };
    actions.append(cancelBtn, confirmBtn);
    box.appendChild(actions);
    backdrop.appendChild(box);
  }
  async function executeBatchCollect(songs, target) {
    const clean = [];
    const seen = new Set();
    for (const s of (Array.isArray(songs) ? songs : [])) {
      if (!s) continue;
      const k = identity(s);
      if (k && seen.has(k)) continue;
      if (k) seen.add(k);
      clean.push(s);
    }
    if (!clean.length) return;
    if (!target || target.type === 'favorites') {
      const existing = new Set((S.favorites || []).map(identity));
      const fresh = clean.filter(s => !existing.has(identity(s)));
      const skipped = clean.length - fresh.length;
      if (fresh.length) {
        S.favorites = [...fresh, ...(S.favorites || [])];
        saveStore();
        syncAllLikeStates();
        await persistFavoritesToLibrary(true);
        if (S.currentView && S.currentView.name === 'playlist' && S.currentView.kind === 'favorites') {
          S.currentView.tracks = S.favorites.slice();
          renderPlaylist(S.currentView);
        }
      }
      notify(fresh.length ? (`已收藏 ${fresh.length} 首到「我的收藏」` + (skipped ? `（跳过 ${skipped} 首重复）` : '')) : '所选歌曲均已在「我的收藏」中');
      return;
    }
    try {
      let targetId = target.id;
      let targetName = target.name || '歌单';
      if (target.type === 'new') {
        const cleanName = String(target.name || '').trim();
        if (!cleanName) { notify('请输入新歌单名称'); return; }
        const created = await window.desktopWindow.createBuiltInPlaylist(cleanName);
        if (!created || created.ok === false || !created.playlist?.id) {
          notify('新建歌单失败：' + (created?.error || '请稍后重试'));
          return;
        }
        targetId = created.playlist.id;
        targetName = created.playlist.name || cleanName;
      }
      let added = 0;
      let skipped = 0;
      if (window.desktopWindow?.addBuiltInPlaylistTracks) {
        const res = await window.desktopWindow.addBuiltInPlaylistTracks(targetId, clean);
        if (res && res.ok === false) { notify('收藏失败：' + res.error); return; }
        added = Number(res?.addedCount) || 0;
        skipped = Number(res?.skippedCount) || 0;
      } else {
        for (const s of clean) {
          const r = await window.desktopWindow.addBuiltInPlaylistTrack(targetId, s);
          if (r?.added) added += 1;
          else skipped += 1;
        }
      }
      const targetPl = (S.library || []).find(p => p && p.id === targetId);
      let cloudAdded = 0;
      if (targetPl && platformOfPlaylist(targetPl) !== 'lm' && window.lxMusic?.accountsPlaylistSong) {
        for (const s of clean) {
          const cr = await window.lxMusic.accountsPlaylistSong({ playlistId: targetId, song: s, add: true }).catch(() => null);
          if (cr && cr.cloudSynced) cloudAdded += 1;
        }
      }
      window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
      await loadHome(true);
      if (S.currentView && S.currentView.name === 'playlist' && S.currentView.id === targetId) {
        const refreshed = await window.desktopWindow.readBuiltInPlaylist(targetId, { offset: 0, limit: 10000 });
        if (refreshed && refreshed.ok !== false && Array.isArray(refreshed.tracks)) {
          S.currentView.tracks = refreshed.tracks;
          renderPlaylist(S.currentView);
        }
      }
      const cloudNote = cloudAdded > 0 ? `，已双向同步 ${cloudAdded} 首至平台云端` : '';
      notify(added > 0 ? (`已收藏 ${added} 首到「${targetName}」` + (skipped ? `（跳过 ${skipped} 首重复）` : '') + cloudNote) : `所选歌曲均已在「${targetName}」中`);
    } catch (error) {
      notify('批量收藏失败：' + (error?.message || '请稍后重试'));
    }
  }
  function openBatchCollectModal(songs, title) {
    const items = [];
    const seen = new Set();
    for (const item of (Array.isArray(songs) ? songs : [])) {
      if (!item) continue;
      const k = identity(item);
      if (k && seen.has(k)) continue;
      if (k) seen.add(k);
      items.push(item);
    }
    if (!items.length) return notify('当前列表没有可收藏的歌曲');
    const selected = new Set(items.map((s, idx) => identity(s) || ('idx-' + idx)));
    const favKeys = new Set((S.favorites || []).map(identity));
    const customLists = (S.library || []).filter(item => item && item.isFavorite !== true);
    let targetMode = 'favorites';
    let targetPlaylistId = '';
    let targetPlaylistName = '我的收藏';
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '批量收藏' + (title ? ' · ' + title : '')));
    const targetWrap = h('div', 'batch-collect-targets');
    const newRow = h('div', 'batch-collect-new-row');
    newRow.style.display = 'none';
    const newInput = h('input');
    newInput.type = 'text';
    newInput.placeholder = '输入新歌单名称';
    newInput.maxLength = 40;
    newRow.appendChild(newInput);
    const targetChips = [];
    const syncTargetUi = () => {
      targetChips.forEach(c => c.btn.classList.toggle('accent', c.isActive()));
      newRow.style.display = targetMode === 'new' ? 'flex' : 'none';
      if (targetMode === 'new') setTimeout(() => newInput.focus(), 30);
      syncBar();
    };
    const addChip = (label, isActive, onClick) => {
      const btn = h('button', 'pill-btn' + (isActive() ? ' accent' : ''), label);
      btn.type = 'button';
      btn.onclick = () => { onClick(); syncTargetUi(); };
      targetWrap.appendChild(btn);
      targetChips.push({ btn, isActive });
    };
    addChip('我的收藏', () => targetMode === 'favorites', () => { targetMode = 'favorites'; targetPlaylistId = ''; targetPlaylistName = '我的收藏'; });
    customLists.forEach(pl => {
      addChip(pl.name || '未命名歌单', () => targetMode === 'builtin' && targetPlaylistId === pl.id, () => {
        targetMode = 'builtin'; targetPlaylistId = pl.id; targetPlaylistName = pl.name || '歌单';
      });
    });
    addChip('+ 新建歌单', () => targetMode === 'new', () => { targetMode = 'new'; targetPlaylistId = ''; targetPlaylistName = ''; });
    box.append(targetWrap, newRow);

    const bar = h('div', 'batch-dl-bar');
    const allLabel = h('label', '');
    allLabel.style.display = 'inline-flex'; allLabel.style.alignItems = 'center'; allLabel.style.gap = '8px'; allLabel.style.cursor = 'pointer';
    const allCheck = h('input'); allCheck.type = 'checkbox'; allCheck.checked = true;
    const allSpan = h('span', '', `全选（已选 ${selected.size} / ${items.length} 首）`);
    allLabel.append(allCheck, allSpan);
    const invertBtn = h('button', 'pill-btn', '反选'); invertBtn.type = 'button';
    bar.append(allLabel, invertBtn);
    box.appendChild(bar);

    const listWrap = h('div', 'batch-dl-list');
    const checks = [];
    const actions = h('div', 'modal-actions');
    const cancelBtn = h('button', 'pill-btn', '取消'); cancelBtn.type = 'button'; cancelBtn.onclick = () => closeModal(backdrop);
    const confirmBtn = h('button', 'pill-btn accent', `收藏所选 (${selected.size})`); confirmBtn.type = 'button';
    const syncBar = () => {
      allSpan.textContent = `全选（已选 ${selected.size} / ${items.length} 首）`;
      allCheck.checked = selected.size === items.length;
      const label = targetMode === 'new' ? '新建并收藏' : (targetMode === 'favorites' ? '收藏到我喜欢的' : `收藏到「${targetPlaylistName}」`);
      confirmBtn.textContent = `${label} (${selected.size})`;
      confirmBtn.disabled = selected.size === 0;
    };
    items.forEach((song, idx) => {
      const k = identity(song) || ('idx-' + idx);
      const row = h('label', 'batch-dl-row');
      const ck = h('input'); ck.type = 'checkbox'; ck.checked = true;
      ck.onchange = () => { if (ck.checked) selected.add(k); else selected.delete(k); syncBar(); };
      const copy = h('div', 'copy');
      copy.append(h('strong', '', song.name || '未知歌曲'), h('small', '', (song.artist || song.singer || '未知歌手') + (song.album || song.albumName ? ' · ' + (song.album || song.albumName) : '')));
      row.append(ck, copy);
      if (favKeys.has(k)) row.appendChild(h('span', 'dup-tag', '已收藏'));
      listWrap.appendChild(row);
      checks.push({ k, ck });
    });
    allCheck.onchange = () => {
      checks.forEach(({ k, ck }) => { ck.checked = allCheck.checked; if (allCheck.checked) selected.add(k); else selected.delete(k); });
      syncBar();
    };
    invertBtn.onclick = () => {
      checks.forEach(({ k, ck }) => { ck.checked = !ck.checked; if (ck.checked) selected.add(k); else selected.delete(k); });
      syncBar();
    };
    confirmBtn.onclick = () => {
      const chosen = items.filter((song, idx) => selected.has(identity(song) || ('idx-' + idx)));
      if (!chosen.length) return;
      if (targetMode === 'new' && !String(newInput.value || '').trim()) {
        notify('请输入新歌单名称');
        newInput.focus();
        return;
      }
      const target = targetMode === 'favorites'
        ? { type: 'favorites', name: '我的收藏' }
        : (targetMode === 'new'
          ? { type: 'new', name: String(newInput.value || '').trim() }
          : { type: 'builtin', id: targetPlaylistId, name: targetPlaylistName });
      closeModal(backdrop);
      void executeBatchCollect(chosen, target);
    };
    actions.append(cancelBtn, confirmBtn);
    box.append(listWrap, actions);
    backdrop.appendChild(box);
    syncBar();
  }
  function openPlaylistCoverPicker(view, onUpdated) {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '自定义歌单封面'));
    box.appendChild(h('p', 'muted', '可从本歌单歌曲中选取一张封面，或上传本地自定义图片。'));
    const topActs = h('div', 'fx-chip-wrap');
    const localBtn = h('button', 'pill-btn accent', '选择本地图片'); localBtn.type = 'button';
    const resetBtn = h('button', 'pill-btn', '恢复默认封面'); resetBtn.type = 'button';
    const applyCover = async (coverVal, tip) => {
      try {
        let targetId = view.id;
        if (view.kind === 'favorites') {
          S.favoriteCustomCover = coverVal || '';
          saveStore();
          await persistFavoritesToLibrary(false);
          const favBuiltIn = (S.library || []).find(p => p && p.isFavorite === true);
          if (favBuiltIn && favBuiltIn.id) targetId = favBuiltIn.id;
        }
        if (targetId && targetId !== 'favorites' && window.desktopWindow?.setBuiltInPlaylistCover) {
          const res = await window.desktopWindow.setBuiltInPlaylistCover(targetId, coverVal);
          if (res && res.ok === false) throw new Error(res.error || '设置封面失败');
          view.cover = (res && res.playlist && res.playlist.cover) || coverVal || '';
          const inLib = (S.library || []).find(p => p.id === targetId);
          if (inLib) { inLib.cover = view.cover; inLib.customCover = coverVal || ''; }
        } else {
          view.cover = coverVal || '';
        }
        window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
        closeModal(backdrop);
        notify(tip || '已更新歌单封面');
        if (onUpdated) onUpdated(view.cover);
      } catch (err) { notify('设置封面失败：' + err.message); }
    };
    localBtn.onclick = () => {
      const input = document.createElement('input');
      input.type = 'file'; input.accept = 'image/*';
      input.onchange = () => {
        const file = input.files && input.files[0];
        if (!file) return;
        const reader = new FileReader();
        reader.onload = () => {
          const raw = String(reader.result || '');
          const img = new Image();
          img.onload = () => {
            try {
              const size = Math.min(640, Math.max(img.width || 1, img.height || 1));
              const scale = size / Math.max(img.width || 1, img.height || 1);
              const canvas = document.createElement('canvas');
              canvas.width = Math.max(1, Math.round((img.width || 1) * scale));
              canvas.height = Math.max(1, Math.round((img.height || 1) * scale));
              canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
              void applyCover(canvas.toDataURL('image/jpeg', 0.86), '已使用本地图片作为歌单封面');
            } catch (_) { void applyCover(raw, '已使用本地图片作为歌单封面'); }
          };
          img.onerror = () => notify('图片读取失败');
          img.src = raw;
        };
        reader.readAsDataURL(file);
      };
      input.click();
    };
    resetBtn.onclick = () => void applyCover('', '已恢复默认歌单封面');
    topActs.append(localBtn, resetBtn);
    box.appendChild(topActs);
    const seen = new Set();
    const candidates = (view.tracks || []).filter(t => {
      const c = rawCoverOf(t);
      if (!c || seen.has(c)) return false;
      seen.add(c); return true;
    }).slice(0, 32);
    if (candidates.length) {
      const label = h('small', 'muted', '从歌单歌曲封面中选择');
      label.style.display = 'block'; label.style.marginTop = '12px';
      box.appendChild(label);
      const grid = h('div', 'cover-pick-grid');
      candidates.forEach(t => {
        const c = rawCoverOf(t);
        const btn = h('button', 'cover-pick-item' + (view.cover === c ? ' active' : ''));
        btn.type = 'button';
        const img = document.createElement('img');
        img.src = coverUrl(c); img.alt = t.name || '';
        btn.append(img, h('span', '', t.name || ''));
        btn.onclick = () => void applyCover(c, '已将「' + (t.name || '歌曲') + '」封面设为歌单封面');
        grid.appendChild(btn);
      });
      box.appendChild(grid);
    }
    const actions = h('div', 'modal-actions');
    const closeBtn = h('button', 'pill-btn', '关闭'); closeBtn.type = 'button'; closeBtn.onclick = () => closeModal(backdrop);
    actions.appendChild(closeBtn);
    box.appendChild(actions);
    backdrop.appendChild(box);
  }
  function openRenamePlaylistModal(view, onRenamed) {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '重命名歌单'));
    const input = h('input'); input.type = 'text'; input.value = view.title || ''; input.placeholder = '输入新的歌单名称';
    const actions = h('div', 'modal-actions');
    const cancel = h('button', 'pill-btn', '取消'); cancel.onclick = () => closeModal(backdrop);
    const confirm = h('button', 'pill-btn accent', '保存');
    const submit = async () => {
      const nextName = input.value.trim();
      if (!nextName) return notify('歌单名称不能为空');
      confirm.disabled = true;
      try {
        const res = await window.desktopWindow.renameBuiltInPlaylist(view.id, nextName);
        if (res && res.ok === false) throw new Error(res.error || '重命名失败');
        window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
        view.title = nextName;
        closeModal(backdrop);
        await loadHome(true);
        if (onRenamed) onRenamed(nextName);
        notify('已重命名为「' + nextName + '」');
      } catch (error) { confirm.disabled = false; notify('重命名失败：' + error.message); }
    };
    input.onkeydown = e => { if (e.key === 'Enter') { e.preventDefault(); submit(); } };
    confirm.onclick = submit;
    actions.append(cancel, confirm);
    box.append(input, actions);
    backdrop.appendChild(box);
    setTimeout(() => { input.focus(); input.select(); }, 30);
  }
  function openEditPlaylistDialog(view, onSaved) {
    const list = (view.tracks || []).slice();
    const selected = new Set();
    const backdrop = h('div', 'manual-order-backdrop');
    const box = h('div', 'manual-order-box glass');
    const head = h('div', 'manual-order-head');
    const copy = h('div', '');
    copy.append(h('strong', '', '编辑歌单'), h('small', '', '可修改歌单名、勾选批量收藏/删除/下载，或拖动 ≡ 调整自定义顺序'));
    const closeBtn = h('button', 'manual-order-close', '关闭');
    head.append(copy, closeBtn);
    const nameInput = h('input', 'playlist-edit-name');
    nameInput.type = 'text'; nameInput.value = view.title || ''; nameInput.placeholder = '歌单名称';
    const allBar = h('label', 'local-scan-all');
    const allCheck = h('input'); allCheck.type = 'checkbox';
    const allLabel = h('span', '', '全选（已选 0 首）');
    allBar.append(allCheck, allLabel);
    const body = h('div', 'manual-order-list');
    const foot = h('div', 'manual-order-foot');
    const collectSelected = h('button', 'pill-btn', '批量收藏');
    const removeSelected = h('button', 'pill-btn', '移除所选');
    const downloadSelected = h('button', 'pill-btn', '下载所选');
    const cancel = h('button', 'pill-btn', '取消');
    const save = h('button', 'pill-btn accent', '保存');
    const countText = h('span', 'manual-order-count', list.length + ' 首');
    if (view.kind === 'favorites') {
      foot.append(countText, removeSelected, downloadSelected, cancel, save);
    } else {
      foot.append(countText, collectSelected, removeSelected, downloadSelected, cancel, save);
    }
    let cleanupSortable = () => {};
    const close = () => { cleanupSortable(); backdrop.remove(); };
    const updateCounts = () => {
      countText.textContent = list.length + ' 首';
      allLabel.textContent = `全选（已选 ${selected.size} 首）`;
      allCheck.checked = list.length > 0 && selected.size === list.length;
      collectSelected.disabled = selected.size === 0;
      removeSelected.disabled = selected.size === 0;
      downloadSelected.disabled = selected.size === 0;
    };
    const draw = () => {
      body.replaceChildren();
      list.forEach((song, index) => {
        const key = identity(song) || ('idx-' + index);
        const row = h('div', 'manual-order-row');
        const check = h('input'); check.type = 'checkbox'; check.checked = selected.has(key);
        check.onclick = event => event.stopPropagation();
        check.onchange = () => { if (check.checked) selected.add(key); else selected.delete(key); updateCounts(); };
        row.appendChild(check);
        row.appendChild(h('span', 'manual-order-handle sortable-handle', '≡'));
        row.appendChild(h('span', 'manual-order-index', String(index + 1).padStart(2, '0')));
        const main = h('div', 'manual-order-main');
        main.append(h('strong', '', song.name || '未知歌曲'), h('small', '', song.artist || song.singer || '未知歌手'));
        const singleDel = h('button', 'row-act row-remove');
        singleDel.type = 'button'; singleDel.title = '移除这首歌'; singleDel.appendChild(svgIcon('trash'));
        singleDel.onclick = event => {
          event.stopPropagation();
          selected.delete(key);
          list.splice(index, 1);
          draw();
        };
        row.append(main, singleDel);
        row.onclick = () => { check.checked = !check.checked; check.onchange(); };
        body.appendChild(row);
      });
      updateCounts();
    };
    cleanupSortable = installSortableList(body, {
      rowSelector: '.manual-order-row',
      handleSelector: '.sortable-handle',
      onMove: (from, to) => {
        const [moved] = list.splice(from, 1);
        list.splice(to, 0, moved);
        draw();
      }
    });
    allCheck.onchange = () => {
      selected.clear();
      if (allCheck.checked) list.forEach((song, idx) => selected.add(identity(song) || ('idx-' + idx)));
      draw();
    };
    removeSelected.onclick = () => {
      if (!selected.size) return;
      for (let i = list.length - 1; i >= 0; i -= 1) {
        const key = identity(list[i]) || ('idx-' + i);
        if (selected.has(key)) list.splice(i, 1);
      }
      selected.clear();
      draw();
    };
    collectSelected.onclick = () => {
      const chosen = list.filter((song, idx) => selected.has(identity(song) || ('idx-' + idx)));
      collectSongsBatch(chosen);
    };
    downloadSelected.onclick = () => {
      const chosen = list.filter((song, idx) => selected.has(identity(song) || ('idx-' + idx)));
      void executeBatchDownload(chosen);
    };
    closeBtn.onclick = close; cancel.onclick = close;
    save.onclick = async () => {
      const nextName = nameInput.value.trim() || view.title || '我的歌单';
      save.disabled = true;
      try {
        if (nextName !== view.title) await window.desktopWindow.renameBuiltInPlaylist(view.id, nextName);
        const res = await window.desktopWindow.replaceBuiltInPlaylistTracks(view.id, list);
        if (res && res.ok === false) throw new Error(res.error || '保存失败');
        window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
        view.title = nextName;
        view.tracks = list.slice();
        view.count = list.length;
        close();
        await loadHome(true);
        if (onSaved) onSaved();
        notify('歌单已保存');
      } catch (error) { save.disabled = false; notify('保存失败：' + error.message); }
    };
    box.append(head, nameInput, allBar, body, foot);
    backdrop.appendChild(box);
    backdrop.onclick = event => { if (event.target === backdrop) close(); };
    document.body.appendChild(backdrop);
    draw();
  }
  function showManualOrderDialog(songs, onDone) {
    const list = songs.slice();
    const backdrop = h('div', 'manual-order-backdrop');
    const box = h('div', 'manual-order-box glass');
    const head = h('div', 'manual-order-head');
    const copy = h('div', '');
    copy.append(h('strong', '', '手动排列'), h('small', '', '按住歌曲拖动到目标位置，松手即可排序'));
    const closeBtn = h('button', 'manual-order-close', '关闭');
    head.append(copy, closeBtn);
    const body = h('div', 'manual-order-list');
    const foot = h('div', 'manual-order-foot');
    const cancel = h('button', 'pill-btn', '取消');
    const done = h('button', 'pill-btn accent', '完成');
    foot.append(h('span', 'manual-order-count', list.length + ' 首'), cancel, done);
    let cleanupSortable = () => {};
    const close = () => { cleanupSortable(); backdrop.remove(); };
    const draw = () => {
      body.replaceChildren();
      list.forEach((song, index) => {
        const row = h('div', 'manual-order-row');
        row.dataset.index = String(index);
        row.appendChild(h('span', 'manual-order-handle sortable-handle', '≡'));
        row.appendChild(h('span', 'manual-order-index', String(index + 1).padStart(2, '0')));
        const main = h('div', 'manual-order-main');
        main.append(h('strong', '', song.name || '未知歌曲'), h('small', '', song.artist || song.singer || '未知歌手'));
        row.appendChild(main);
        body.appendChild(row);
      });
    };
    cleanupSortable = installSortableList(body, {
      rowSelector: '.manual-order-row',
      handleSelector: '.sortable-handle',
      onMove: (from, to) => {
        const [moved] = list.splice(from, 1);
        list.splice(to, 0, moved);
        draw();
      }
    });
    closeBtn.onclick = close; cancel.onclick = close;
    done.onclick = () => { close(); onDone(list.map(identity), list.slice()); };
    box.append(head, body, foot);
    backdrop.appendChild(box);
    backdrop.onclick = event => { if (event.target === backdrop) close(); };
    document.body.appendChild(backdrop);
    draw();
  }
  // 歌单/本地/搜索结果共用的列表工具条。返回 { node, setCount, input, toggleSearch, refresh }。
  function createListBar(songs, state, refresh) {
    const node = h('div', 'list-tools');
    const count = h('span', 'list-tools-count', songs.length + ' 首');
    const label = h('span', 'list-tools-label', '本列表');
    const search = h('button', 'list-tools-search-btn');
    search.type = 'button'; search.setAttribute('aria-label', '搜索本列表');
    search.appendChild(svgIcon('search'));
    search.onclick = () => {
      state.searchOpen = !state.searchOpen;
      if (!state.searchOpen) state.query = '';
      if (input) { input.value = state.query; input.classList.toggle('hidden', !state.searchOpen); }
      search.classList.toggle('active', state.searchOpen);
      if (state.searchOpen && input) input.focus();
      refresh();
    };
    const input = h('input', 'list-tools-input hidden');
    input.type = 'search'; input.placeholder = '搜索本列表'; input.value = state.query || '';
    input.oninput = () => { state.query = input.value; refresh(); };
    node.append(label, count, h('span', 'list-tools-spacer'), input, search);
    return {
      node, input,
      setCount: value => { count.textContent = value + ' 首'; },
      setSearchOpen: value => {
        state.searchOpen = value;
        input.classList.toggle('hidden', !value);
        search.classList.toggle('active', value);
        if (value) input.focus();
      }
    };
  }

  function isCollectionSavedToLibrary(title) {
    const clean = String(title || '').trim();
    if (!clean) return false;
    return (S.library || []).some(item => item && !item.isFavorite && String(item.name || '').trim() === clean);
  }
  async function saveCollectionToLibrary(title, tracks, cover) {
    const clean = String(title || '').trim() || '收藏歌单';
    const list = Array.isArray(tracks) ? tracks.filter(Boolean) : [];
    if (!list.length) throw new Error('暂无可收藏的歌曲');
    if (isCollectionSavedToLibrary(clean)) return { already: true };
    const created = await window.desktopWindow.createBuiltInPlaylist(clean);
    if (!created || created.ok === false) throw new Error((created && created.error) || '创建歌单失败');
    const newId = (created.playlist && created.playlist.id) || created.id;
    if (!newId) throw new Error('歌单 ID 无效');
    const replaced = await window.desktopWindow.replaceBuiltInPlaylistTracks(newId, list);
    if (replaced && replaced.ok === false) throw new Error(replaced.error || '写入歌曲失败');
    const cleanCover = String(cover || rawCoverOf(list.find(t => rawCoverOf(t))) || '').trim();
    if (cleanCover && window.desktopWindow.setBuiltInPlaylistCover) {
      await window.desktopWindow.setBuiltInPlaylistCover(newId, cleanCover).catch(() => {});
    }
    window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
    await loadHome(true);
    return { ok: true, id: newId, count: list.length };
  }

  async function renderPlaylist(view) {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    const tools = view.tools || (view.tools = { query: '', mode: 'added', manual: null, searchOpen: false });
    let toggleListSearch = null;
    let refreshList = () => {};
    setHeader(view.title || '歌单', '', { back: goBack, actions: [
      { icon: 'search', label: '搜索本列表', onClick: (ev) => { if (toggleListSearch) toggleListSearch(ev && ev.currentTarget); } }
    ] });
    const root = mainRoot();
    if (!view.tracks) {
      root.appendChild(h('div', 'empty-hint', '正在读取歌单…'));
      try {
        view.tracks = await loadPlaylistTracks(view);
      } catch (error) {
        view.tracks = [];
        view.error = error.message;
      }
      if (S.currentView !== view) return;
      const done = renderPlaylist(view);
      if (view.autoplay && view.tracks.length) playSong(view.tracks[0], view.tracks);
      return done;
    }
    const hero = h('div', 'playlist-hero');
    const favBuiltInHero = view.kind === 'favorites' ? (S.library || []).find(p => p && p.isFavorite === true) : null;
    const heroCover = view.cover || (favBuiltInHero && (favBuiltInHero.customCover || favBuiltInHero.cover)) || (view.kind === 'favorites' ? (S.favoriteCustomCover || '') : '') || rawCoverOf(view.tracks.find(t => rawCoverOf(t))) || '';
    if (heroCover) {
      hero.style.setProperty('--hero-cover', 'url("' + coverUrl(heroCover).replace(/"/g, '%22') + '")');
      hero.classList.add('has-ambient');
    }
    const art = h('div', 'art');
    const heroGrad = mosaicGrad(view.title || '歌单');
    if (heroCover) {
      art.style.backgroundImage = 'url("' + coverUrl(heroCover).replace(/"/g, '%22') + '"), linear-gradient(135deg,' + heroGrad[0] + ',' + heroGrad[1] + ')';
    } else {
      art.style.backgroundImage = 'linear-gradient(135deg,' + heroGrad[0] + ',' + heroGrad[1] + ')';
      art.appendChild(iconGlyph(view.kind === 'favorites' ? 'heartFill' : 'music'));
    }
    const copy = h('div', 'hero-copy');
    const heroBadgeLabel = view.id === 'daily-30'
      ? (S.feed && S.feed.personalized ? '专属每日定制' : '每日精选')
      : view.kind === 'builtin' ? '曲库歌单'
      : view.kind === 'favorites' ? '我的收藏'
      : view.kind === 'recent' ? '听歌足迹'
      : '精选歌单';
    const heroBadge = h('span', 'hero-kicker', heroBadgeLabel);
    const titleHeading = h('h2', '', view.title || '歌单');
    const countLine = h('p', '', (view.tracks.length || view.count || 0) + ' 首歌曲 · ' + (view.kind === 'builtin' ? 'LxMine 歌单' : view.kind === 'favorites' ? '我的收藏' : view.kind === 'recent' ? '最近播放' : '网络歌单'));
    copy.append(heroBadge, titleHeading, countLine);
    const actions = h('div', 'hero-actions');
    const play = h('button', 'pill-btn accent', '播放全部');
    play.onclick = () => {
      const fullQueue = arrangeSongs(view.tracks, Object.assign({}, tools, { query: '' }));
      if (fullQueue.length) playSong(fullQueue[0], fullQueue);
    };
    actions.appendChild(play);
    const persistManual = (view.kind === 'builtin' || view.kind === 'favorites') ? async (orderedSongs) => {
      if (view.kind === 'favorites') {
        S.favorites = orderedSongs.slice();
        saveStore();
        await persistFavoritesToLibrary(true);
      } else {
        const res = await window.desktopWindow.replaceBuiltInPlaylistTracks(view.id, orderedSongs);
        if (res && res.ok === false) { notify('保存顺序失败：' + res.error); return; }
        window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
      }
      view.tracks = orderedSongs.slice();
      tools.mode = 'added';
      tools.manual = null;
      refreshList();
      await loadHome(true);
      notify('已保存自定义歌曲顺序');
    } : null;
    const sortBtn = h('button', 'pill-btn', '排列');
    sortBtn.onclick = () => openListSortMenu(sortBtn, view.tracks, tools, () => refreshList(), persistManual);
    actions.appendChild(sortBtn);
    if (view.tracks.length) {
      const batchCol = h('button', 'pill-btn', '批量收藏');
      batchCol.onclick = () => openBatchCollectModal(arrangeSongs(view.tracks, tools), view.title);
      actions.appendChild(batchCol);
    }
    if (view.kind !== 'local' && view.tracks.some(item => item && item.source !== 'local' && item.provider !== 'local')) {
      const batchDl = h('button', 'pill-btn', '批量下载');
      batchDl.onclick = () => downloadBatchSongs(arrangeSongs(view.tracks, tools), view.title);
      actions.appendChild(batchDl);
    }
    if ((view.kind === 'feed' || view.kind === 'entity' || view.kind === 'similar') && view.tracks.length) {
      const defaultCollectLabel = view.entityKind === 'album' ? '收藏专辑' : '收藏到曲库';
      const savedNow = isCollectionSavedToLibrary(view.title);
      const save = h('button', 'pill-btn' + (savedNow ? ' accent' : ''), savedNow ? '已收藏' : defaultCollectLabel);
      save.disabled = savedNow;
      save.onclick = async () => {
        if (save.disabled) return;
        save.disabled = true;
        save.textContent = '收藏中…';
        try {
          const result = await saveCollectionToLibrary(view.title, view.tracks, heroCover);
          save.textContent = '已收藏';
          save.classList.add('accent');
          notify(result && result.already ? ('「' + view.title + '」已在曲库中') : ('已收藏「' + view.title + '」到曲库'));
        } catch (error) {
          save.disabled = false;
          save.textContent = defaultCollectLabel;
          notify('收藏失败：' + (error && error.message ? error.message : '请稍后重试'));
        }
      };
      actions.appendChild(save);
    }
    if (view.kind === 'recent' && view.tracks.length) {
      const clearBtn = h('button', 'pill-btn', '清空最近播放');
      clearBtn.onclick = () => {
        if (!confirm(`确定清空全部 ${view.tracks.length} 条最近播放记录？`)) return;
        S.recentlyPlayed = [];
        saveStore();
        view.tracks = [];
        view.count = 0;
        renderPlaylist(view);
        notify('已清空最近播放记录');
      };
      actions.appendChild(clearBtn);
    }
    if (view.kind === 'favorites') {
      const coverBtn = h('button', 'pill-btn', '自定义封面');
      coverBtn.onclick = () => openPlaylistCoverPicker(view, () => renderPlaylist(view));
      actions.appendChild(coverBtn);
    }
    if (view.kind === 'builtin' && !view.favorite) {
      const coverBtn = h('button', 'pill-btn', '自定义封面');
      coverBtn.onclick = () => openPlaylistCoverPicker(view, () => renderPlaylist(view));
      actions.appendChild(coverBtn);
      const editBtn = h('button', 'pill-btn', '编辑歌单');
      editBtn.onclick = () => openEditPlaylistDialog(view, () => renderPlaylist(view));
      actions.appendChild(editBtn);
      const renameBtn = h('button', 'pill-btn', '重命名');
      renameBtn.onclick = () => openRenamePlaylistModal(view, nextName => {
        titleHeading.textContent = nextName;
        setHeader(nextName, '', { back: goBack, actions: [{ icon: 'search', label: '搜索本列表', onClick: (ev) => { if (toggleListSearch) toggleListSearch(ev && ev.currentTarget); } }] });
      });
      actions.appendChild(renameBtn);
      const remove = h('button', 'pill-btn', '删除歌单');
      remove.onclick = async () => {
        if (!confirm('删除「' + view.title + '」？若为已同步的平台自建歌单也将同步删除云端歌单。')) return;
        try {
          const cloudRes = window.lxMusic?.accountsPlaylistDelete
            ? await window.lxMusic.accountsPlaylistDelete({ playlistId: view.id }).catch(e => ({ ok: false, note: e.message }))
            : null;
          await window.desktopWindow.deleteBuiltInPlaylist(view.id);
          window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
          await loadHome(true); goBack();
          if (cloudRes && cloudRes.cloudSynced) notify('已删除歌单并同步至平台云端');
          else if (cloudRes && cloudRes.note) notify('已删除本地歌单（' + cloudRes.note + '）');
        } catch (error) { notify('删除失败：' + error.message); }
      };
      actions.appendChild(remove);
    }
    copy.appendChild(actions);
    hero.append(art, copy);
    root.appendChild(hero);
    const removeSingleSong = (view.kind === 'builtin' || view.kind === 'favorites' || view.kind === 'recent' || view.kind === 'platform-favorites') ? async (song) => {
      const key = identity(song);
      if (view.kind === 'recent') {
        S.recentlyPlayed = (S.recentlyPlayed || []).filter(item => identity(item) !== key);
        saveStore();
        view.tracks = S.recentlyPlayed.slice();
        view.count = view.tracks.length;
        countLine.textContent = view.tracks.length + ' 首歌曲 · 最近播放';
        refreshList();
        notify('已从「最近播放」移除');
        return;
      }
      if (view.kind === 'favorites') {
        toggleFavorite(song);
        view.tracks = displayFavorites();
        view.count = view.tracks.length;
        countLine.textContent = view.tracks.length + ' 首歌曲 · 我的收藏';
        refreshList();
        return;
      }
      if (view.kind === 'platform-favorites' && view.platform) {
        try {
          await togglePlatformFavoriteDirect(view.platform, song, false, false);
          view.tracks = platformFavoritesOf(view.platform).slice();
          view.count = view.tracks.length;
          countLine.textContent = view.tracks.length + ' 首歌曲 · ' + (ACCOUNT_PLATFORM_INFO[view.platform]?.name || '');
          refreshList();
        } catch (error) { notify('移出失败：' + error.message); }
        return;
      }
      const rawIndex = view.tracks.findIndex(item => identity(item) === key);
      if (rawIndex < 0) return;
      try {
        const cloudRes = window.lxMusic?.accountsPlaylistSong
          ? await window.lxMusic.accountsPlaylistSong({ playlistId: view.id, song, add: false }).catch(e => ({ ok: false, note: e.message }))
          : null;
        const res = await window.desktopWindow.removeBuiltInPlaylistTrack(view.id, rawIndex);
        if (res && res.ok === false) throw new Error(res.error || '移除失败');
        window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
        view.tracks.splice(rawIndex, 1);
        view.count = view.tracks.length;
        countLine.textContent = view.tracks.length + ' 首歌曲 · LxMine 歌单';
        refreshList();
        await loadHome(true);
        const suffix = cloudRes && cloudRes.cloudSynced ? '（已同步云端移除）' : (cloudRes && cloudRes.note ? `（${cloudRes.note}）` : '');
        notify('已从歌单移除「' + (song.name || '歌曲') + '」' + suffix);
      } catch (error) { notify('移除失败：' + error.message); }
    } : null;
    if (view.error) root.appendChild(h('div', 'empty-hint', view.error));
    else if (!view.tracks.length) root.appendChild(h('div', 'empty-hint', '这个歌单还没有歌曲'));
    else {
      const listBar = createListBar(view.tracks, tools, () => refreshList());
      toggleListSearch = (anchorEl) => {
        if (isPageFloatSearchOpen()) {
          closePageFloatSearch({ clearQuery: true });
          return;
        }
        openPageFloatSearch({
          anchor: anchorEl || null,
          query: tools.query || '',
          placeholder: `搜索「${view.title || '本歌单'}」歌曲、歌手或专辑`,
          countText: `${arrangeSongs(view.tracks, tools).length} 首`,
          onChange: (val) => {
            tools.query = val;
            if (listBar.input) listBar.input.value = val;
            refreshList();
            updatePageFloatSearchCount(`${arrangeSongs(view.tracks, tools).length} 首`);
          },
          onClose: () => {
            if (tools.query) {
              tools.query = '';
              if (listBar.input) listBar.input.value = '';
              refreshList();
            }
          },
        });
      };
      const listHost = h('div', 'list-tools-host');
      root.append(listBar.node, listHost);
      const canSwitchInPlaylist = view.kind === 'builtin' || view.kind === 'favorites' || view.kind === 'recent';
      const switchSongInPlaylist = canSwitchInPlaylist ? (song) => {
        openSwitchPlatformModal(song, {
          mode: 'playlist',
          playlistView: view,
          onReplaced: () => {
            countLine.textContent = (view.tracks.length || view.count || 0) + ' 首歌曲 · ' + (view.kind === 'builtin' ? 'LxMine 歌单' : view.kind === 'favorites' ? '我的收藏' : '最近播放');
            const nextHeroCover = view.cover || rawCoverOf(view.tracks.find(t => rawCoverOf(t))) || '';
            if (nextHeroCover && hero.isConnected) {
              hero.style.setProperty('--hero-cover', 'url("' + coverUrl(nextHeroCover).replace(/"/g, '%22') + '")');
              hero.classList.add('has-ambient');
              art.replaceChildren();
              art.style.backgroundImage = 'url("' + coverUrl(nextHeroCover).replace(/"/g, '%22') + '"), linear-gradient(135deg,' + heroGrad[0] + ',' + heroGrad[1] + ')';
            }
            refreshList();
          }
        });
      } : null;
      refreshList = () => {
        const list = arrangeSongs(view.tracks, tools);
        // 歌单内搜索点击歌曲时，队列始终保留完整歌单（按当前排序），而非仅限搜索结果
        const fullQueue = arrangeSongs(view.tracks, Object.assign({}, tools, { query: '' }));
        listBar.setCount(list.length);
        listHost.replaceChildren();
        if (list.length) {
          listHost.appendChild(songListCard(list, fullQueue, {
            preserveQueue: !!view.preserveQueue,
            onRemove: removeSingleSong,
            removeLabel: view.kind === 'recent' ? '从最近播放移除' : (view.kind === 'favorites' ? '取消收藏' : '从歌单移除'),
            onSwitchPlatform: switchSongInPlaylist,
            switchContext: canSwitchInPlaylist ? { mode: 'playlist', playlistView: view, onReplaced: () => refreshList() } : null,
            onLikeChanged: view.kind === 'favorites' ? () => {
              view.tracks = displayFavorites();
              countLine.textContent = view.tracks.length + ' 首歌曲 · 我的收藏';
              refreshList();
            } : null,
          }));
          if (!view.scrolledToPlaying && S.current && !S.scrollMemory[scrollKey(view)]) {
            const activeIndex = list.findIndex(item => identity(item) === identity(S.current));
            if (activeIndex >= 0) {
              view.scrolledToPlaying = true;
              setTimeout(() => {
                const playingNode = listHost.querySelector('.song-row.playing');
                if (playingNode) playingNode.scrollIntoView({ block: 'center', behavior: 'smooth' });
                else if (activeIndex > 4) {
                  const appEl = $('#app');
                  if (appEl) appEl.scrollTo({ top: Math.max(0, listHost.offsetTop + activeIndex * 68 - appEl.clientHeight * 0.4), behavior: 'smooth' });
                }
              }, 160);
            }
          }
        }
        else listHost.appendChild(h('div', 'empty-hint', '没有匹配的歌曲'));
      };
      refreshList();
      void hydrateCovers(view.tracks, () => {
        if (!heroCover && hero.isConnected) {
          const foundCover = rawCoverOf(view.tracks.find(t => rawCoverOf(t)));
          if (foundCover) {
            view.cover = foundCover;
            hero.style.setProperty('--hero-cover', 'url("' + coverUrl(foundCover).replace(/"/g, '%22') + '")');
            hero.classList.add('has-ambient');
            art.replaceChildren();
            art.style.backgroundImage = 'url("' + coverUrl(foundCover).replace(/"/g, '%22') + '"), linear-gradient(135deg,' + heroGrad[0] + ',' + heroGrad[1] + ')';
          }
        }
        if (view.kind === 'builtin' && window.desktopWindow?.replaceBuiltInPlaylistTracks) {
          clearTimeout(view.persistCoversTimer);
          view.persistCoversTimer = setTimeout(() => {
            window.desktopWindow.replaceBuiltInPlaylistTracks(view.id, view.tracks).then(res => {
              if (res && Array.isArray(res.playlists)) S.library = res.playlists;
            }).catch(() => {});
          }, 900);
        }
      });
    }
    if(view.warning)root.appendChild(h('div','empty-hint',view.warning));
  }

  /* ---------------- settings ---------------- */
  function settingSelect(title, detail, items, value, onChange, onRefresh) {
    const row = h('div', 'setting-row');
    const copy = h('div', 'copy'); copy.appendChild(h('strong', '', title)); if (detail) copy.appendChild(h('small', '', detail));
    let current = value;
    const labelFor = value => (items.find(item => item[0] === value) || [value, value])[1];
    const trigger = h('button', 'setting-select-trigger glass light');
    trigger.type = 'button'; trigger.setAttribute('aria-label', title);
    const valueText = h('span', 'value', labelFor(current));
    trigger.append(valueText);
    trigger.onclick = () => {
      const rows = items.map(item => ({
        label: item[1], checked: item[0] === current,
        action: () => {
          if (onRefresh) return onChange(item[0]);
          current = item[0]; valueText.textContent = labelFor(current); onChange(item[0]);
        }
      }));
      openAnchoredMenu(trigger, rows);
    };
    row.appendChild(copy);
    if (onRefresh) row.appendChild(iconButton('refresh', '刷新' + title + '音质', onRefresh));
    row.appendChild(trigger);
    return row;
  }
  function settingSwitch(title, detail, value, onChange) {
    const row = h('div', 'setting-row');
    const copy = h('div', 'copy'); copy.appendChild(h('strong', '', title)); if (detail) copy.appendChild(h('small', '', detail));
    const btn = h('button', 'switch' + (value ? ' on' : ''));
    btn.type = 'button'; btn.setAttribute('aria-label', title);
    btn.onclick = () => { const next = !btn.classList.contains('on'); btn.classList.toggle('on', next); onChange(next); };
    row.append(copy, btn); return row;
  }
  function settingLinkRow(title, detail, trailing, onClick) {
    const row = h('div', 'setting-row setting-link-row');
    const copy = h('div', 'copy');
    copy.appendChild(h('strong', '', title));
    if (detail) copy.appendChild(h('small', '', detail));
    const right = h('span', 'value', trailing || '›');
    row.append(copy, right);
    row.onclick = onClick;
    return row;
  }
  function renderSettings() {
    if (deferPageRefresh()) return;
    S.tab = 'settings';
    setBodyMode('tab');
    setHeader('设置', '', { actions: [] });
    const root = mainRoot();
    const curBucket = activeQualityBucket();
    const qualityShort = `${QUALITY_BUCKET_LABELS[curBucket]} ${qualityShortLabelFor(curBucket)}`;
    const themeShort = S.appearance === 'light' ? '浅色' : S.appearance === 'dark' ? '深色' : '跟随系统';
    const styleLabel = (MINE_STYLES.find(item => item[0] === S.styleName) || [])[1] || '默认动效';
    const scalePct = Math.round((Number(S.lyricFontSize) || 1) * 100);
    const spacingPct = Math.round((Number(S.lyricLineSpacing) || 1.2) * 100);
    const limitLabel = S.lyricMaxLines > 0 ? (S.lyricMaxLines + ' 行') : '铺满';

    root.appendChild(h('div', 'setting-title', '账号与音源'));
    const sourceCard = h('div', 'settings-card');
    sourceCard.appendChild(settingLinkRow(
      '音乐平台账号',
      accountsSummaryDetail(),
      '›',
      () => pushView({ name: 'settings-accounts', title: '音乐平台账号', main: false })
    ));
    const active = (S.sources || []).find(item => item.id === S.activeSourceId) || S.sources[0];
    sourceCard.appendChild(settingLinkRow(
      active ? active.name : '未添加音源',
      (S.sources.length || 0) + ' 个音源 · 当前使用',
      '›',
      () => pushView({ name: 'sources', title: '音源', main: true })
    ));
    root.appendChild(sourceCard);

    root.appendChild(h('div', 'setting-title', '个性化与播放'));
    const personalCard = h('div', 'settings-card');
    personalCard.appendChild(settingLinkRow(
      '播放与音效',
      `${qualityShort} · ${audioFxSummary()}${S.autoMixEnabled ? ' · 混韵天成' : ''}`,
      '›',
      () => pushView({ name: 'settings-playback', title: '播放与音效', main: false })
    ));
    personalCard.appendChild(settingLinkRow(
      '外观与背景',
      `${themeShort} · ${styleLabel}${S.pageBgImage ? ' · 自定义页面背景' : ''}`,
      '›',
      () => pushView({ name: 'settings-appearance', title: '外观与背景', main: false })
    ));
    personalCard.appendChild(settingLinkRow(
      '歌词设置',
      `字号 ${scalePct}% · 行距 ${spacingPct}% · ${limitLabel}`,
      '›',
      () => pushView({ name: 'lyrics-settings', title: '歌词设置', main: false })
    ));
    root.appendChild(personalCard);

    root.appendChild(h('div', 'setting-title', '系统与互联'));
    const systemCard = h('div', 'settings-card');
    systemCard.appendChild(settingLinkRow(
      '下载管理',
      downloadSummaryDetail(),
      '查看',
      () => pushView({ name: 'downloads', title: '下载', main: true })
    ));
    systemCard.appendChild(settingLinkRow(
      '局域网同步',
      S.lanAutoSync ? '信任圈自动同步已开启 · 跨设备接续播放' : '设备信任圈 · 跨设备接续播放 · 同步歌单、音源与设置',
      '管理',
      openSyncPanel
    ));
    systemCard.appendChild(settingLinkRow(
      '自组声场 Beta',
      window.LxMineSoundfieldUI ? window.LxMineSoundfieldUI.summaryText() : '多设备协同 · 拖拽摆位与声学校准',
      '配置',
      () => window.LxMineSoundfieldUI?.openStudioModal?.(() => { if (S.currentView?.name === 'settings') renderSettings(); })
    ));
    systemCard.appendChild(settingLinkRow(
      '快捷键',
      S.globalShortcutsEnabled !== false ? '已开启全局快捷键 · 支持自定义按键' : '仅应用内快捷键 · 支持自定义按键',
      '›',
      () => pushView({ name: 'settings-shortcuts', title: '快捷键', main: false })
    ));
    systemCard.appendChild(settingLinkRow(
      '通用与交互',
      '启动行为、托盘、壁纸模式 (Beta) 与不感兴趣管理',
      '›',
      () => pushView({ name: 'settings-general', title: '通用与交互', main: false })
    ));
    root.appendChild(systemCard);

    root.appendChild(h('div', 'setting-title', '关于'));
    const about = h('div', 'settings-card');
    const aboutRow = settingLinkRow('LxMine', '软件介绍与开发者信息', S.appVersion || '›',
      () => pushView({ name: 'settings-developer', title: '关于 LxMine', main: false }));
    aboutRow.tabIndex = 0;
    aboutRow.setAttribute('role', 'button');
    aboutRow.onkeydown = event => {
      if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); aboutRow.click(); }
    };
    const versionBadge = aboutRow.querySelector('.value');
    if (!S.appVersion && typeof window.lxMusic?.version === 'function') {
      window.lxMusic.version().then((ver) => {
        if (ver) { S.appVersion = String(ver); versionBadge.textContent = S.appVersion; }
      }).catch(() => {});
    }
    about.appendChild(aboutRow);
    const updateRow = h('div', 'setting-row');
    const updateCopy = h('div', 'copy');
    updateCopy.appendChild(h('strong', '', '检查更新'));
    updateCopy.appendChild(h('small', '', '自动通过国内加速镜像获取 GitHub 最新版本并覆盖升级'));
    const updateBtn = h('button', 'pill-btn accent', '检查');
    updateBtn.onclick = () => checkAppUpdate(false, updateBtn);
    updateRow.append(updateCopy, updateBtn);
    about.appendChild(updateRow);
    root.appendChild(about);
  }

  function renderDeveloperSettings() {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    setHeader('关于 LxMine', S.appVersion || '', { back: goBack });
    const root = mainRoot();
    const card = h('div', 'settings-card');
    function info(title, detail) {
      const row = h('div', 'setting-row');
      const copy = h('div', 'copy');
      const text = h('small', '', detail);
      Object.assign(text.style, {
        userSelect: 'text', whiteSpace: 'pre-line', overflowWrap: 'anywhere', display: 'block',
        fontSize: '14px', lineHeight: '22px', maxWidth: '46em', marginTop: '6px',
      });
      copy.append(h('strong', '', title), text);
      row.appendChild(copy);
      card.appendChild(row);
    }
    info('LxMine', 'LxMine 是一款跨设备音乐播放器，支持 Windows、Android 和 HarmonyOS。你可以在同一个曲库里管理本地音乐，以及来自华为音乐、QQ 音乐、网易云音乐、酷狗音乐和酷我音乐的收藏与歌单。\n\n在几个平台收藏了同一首歌？你可以把重复的收藏合并起来，选择常用的平台播放。录音室版和现场版各有味道，也可以分开保留，随时切换。\n\n听到喜欢的那一句，点一下歌词就能重听。你可以安静地看逐字歌词，也可以打开随音乐变化的 3D 舞台。电脑和手机连在同一局域网时，轻点手机上的接续提示，就能从电脑刚刚播到的地方继续听。');
    info('开发者', '咩霸01');
    info('GitHub 项目地址', 'https://github.com/YuriLin1028/LxMine');
    info('QQ 群', '569560804');
    info('抖音', '@咩霸01');
    info('抖音号', 'mieba01');
    root.appendChild(card);
  }

  function accountsSummaryDetail() {
    const tags = [];
    if (S.huaweiStatus && S.huaweiStatus.loggedIn) {
      const hm = S.huaweiStatus.membership;
      const hwVip = hm && (hm.isSuperDiamond || (hm.tier || 0) >= 3) ? '超钻'
        : (hm && (hm.isSvip || (hm.tier || 0) >= 2) ? '超级会员' : (hm && hm.isVip ? 'VIP' : '已登录'));
      tags.push(`华为(${hwVip})`);
    }
    const accMap = S.accountsStatus && S.accountsStatus.accounts;
    const names = { tx: 'QQ音乐', wy: '网易云', kg: '酷狗', kw: '酷我' };
    for (const p of ['tx', 'wy', 'kg', 'kw']) {
      const a = accMap && accMap[p];
      if (a && a.loggedIn) {
        const vipTag = a.isSvip ? 'SVIP' : (a.isVip ? 'VIP' : '普通');
        tags.push(`${names[p]}(${vipTag})`);
      }
    }
    if (tags.length) {
      const vipOn = !(S.accountsStatus && S.accountsStatus.settings && S.accountsStatus.settings.accountVipPriority === false);
      return `已登录 ${tags.join(' · ')}${vipOn ? ' · 会员优先竞速' : ''}`;
    }
    return '未登录 · 支持QQ、网易云、酷狗、酷我账号同步歌单与会员优先播放';
  }

  async function syncAccountCachedFavorites(refreshLibraryList = false) {
    if (!window.lxMusic?.accountsCachedFavorites) return;
    try {
      const [favMap, recMap] = await Promise.all([
        window.lxMusic.accountsCachedFavorites().catch(() => ({})),
        window.lxMusic.accountsCachedRecent ? window.lxMusic.accountsCachedRecent().catch(() => ({})) : Promise.resolve({}),
      ]);
      S.accountFavorites = favMap && typeof favMap === 'object' ? favMap : {};
      S.accountRecent = recMap && typeof recMap === 'object' ? recMap : {};
      if (refreshLibraryList && window.desktopWindow?.listBuiltInPlaylists) {
        const lib = await window.desktopWindow.listBuiltInPlaylists().catch(() => null);
        if (lib && Array.isArray(lib.playlists)) S.library = lib.playlists;
      }
      syncAllLikeStates();
      updateDock();
      if (S.currentView?.name === 'playlist' && (S.currentView.kind === 'favorites' || S.currentView.kind === 'recent')) {
        S.currentView.tracks = S.currentView.kind === 'favorites' ? displayFavorites() : displayRecent();
        renderPlaylist(S.currentView);
      } else if (S.currentView?.name === 'playlist' && (S.currentView.kind === 'platform-favorites' || S.currentView.kind === 'platform-recent')) {
        S.currentView.tracks = S.currentView.kind === 'platform-favorites'
          ? platformFavoritesOf(S.currentView.platform).slice()
          : platformRecentOf(S.currentView.platform).slice();
        renderPlaylist(S.currentView);
      } else if (S.tab === 'library' && S.currentView?.name === 'library') {
        renderLibrary();
      }
    } catch (_) {}
  }

  function refreshAccountsStatus(silent = true) {
    if (!window.lxMusic?.accountsStatus) return Promise.resolve(null);
    return window.lxMusic.accountsStatus().then(async status => {
      S.accountsStatus = status || null;
      await syncAccountCachedFavorites(false);
      if (S.currentView?.name === 'settings') renderSettings();
      else if (S.currentView?.name === 'settings-playback') renderPlaybackSettings();
      else if (S.currentView?.name === 'settings-accounts' || S.currentView?.name === 'settings-huawei') renderAccountsSettings();
      return status;
    }).catch(error => {
      if (!silent) notify('获取平台账号状态失败：' + error.message);
      return null;
    });
  }

  function openAccountCookieModal(platform) {
    const labelMap = { tx: 'QQ 音乐', wy: '网易云音乐', kg: '酷狗音乐', kw: '酷我音乐' };
    const hintMap = {
      tx: '请粘贴包含 uin=... 与 qm_keyst=... 的 QQ 音乐网页版 Cookie（仅保存在本机）。',
      wy: '请粘贴包含 MUSIC_U=... 的网易云网页版 Cookie（仅保存在本机）。',
      kg: '请粘贴包含 userid=... 与 token/t=... 的酷狗网页版 Cookie（仅保存在本机）。',
      kw: '请粘贴包含 userid=... 或 kw_token=... 的酷我网页版 Cookie（仅保存在本机）。',
    };
    const placeholderMap = {
      tx: 'uin=...; qm_keyst=...',
      wy: 'MUSIC_U=...',
      kg: 'userid=...; token=...',
      kw: 'userid=...; websid=...; kw_token=...',
    };
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', `${labelMap[platform] || platform} · Cookie 登录`));
    box.appendChild(h('p', 'muted', hintMap[platform] || '请粘贴浏览器 Cookie'));
    const input = h('textarea');
    input.placeholder = placeholderMap[platform] || 'Cookie...';
    const actions = h('div', 'modal-actions');
    const cancel = h('button', 'pill-btn', '取消'); cancel.onclick = () => closeModal(backdrop);
    const confirm = h('button', 'pill-btn accent', '保存并登录');
    confirm.onclick = async () => {
      const val = input.value.trim();
      if (!val) return notify('请先粘贴 Cookie');
      confirm.disabled = true; confirm.textContent = '验证中…';
      try {
        const account = await window.lxMusic.accountsCookieLogin(platform, val);
        await refreshAccountsStatus(true);
        await syncAccountCachedFavorites(true);
        await loadHome(true);
        closeModal(backdrop);
        notify(`${labelMap[platform]}登录成功（${(account && account.vipLabel) || '已验证'}），已自动同步歌单与会员`);
        if (S.currentView?.name === 'settings-accounts') renderAccountsSettings();
      } catch (error) {
        notify('登录失败：' + error.message);
        confirm.disabled = false; confirm.textContent = '保存并登录';
      }
    };
    actions.append(cancel, confirm);
    box.append(input, actions);
    backdrop.appendChild(box);
  }

  function renderAccountsSettings() {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    setHeader('音乐平台账号', '登录QQ、网易云、酷狗、酷我账号，支持歌单双向同步与会员优先竞速播放', { back: goBack });
    const root = mainRoot();
    if (!S.accountsStatus && window.lxMusic?.accountsStatus) refreshAccountsStatus(true);
    if (!S.huaweiStatus && window.lxMusic?.huaweiStatus) refreshHuaweiStatus(true);

    const activeTab = ACCOUNT_PLATFORM_ORDER.includes(S.selectedAccountTab) ? S.selectedAccountTab : 'hw';
    S.selectedAccountTab = activeTab;
    const accState = S.accountsStatus || { settings: { accountVipPriority: true, mergeFavorites: false, mergeRecent: false }, accounts: {} };
    const accMap = accState.accounts || {};
    const hw = S.huaweiStatus || {};

    const grid = h('div', 'home-chips acct-platform-chips');
    const platforms = [
      {
        id: 'hw', name: '华为音乐', icon: 'lxmine/logo-hw.png',
        loggedIn: Boolean(hw && hw.loggedIn),
        isVip: Boolean(hw && hw.loggedIn && hw.membership && hw.membership.isVip),
        badge: hw && hw.loggedIn && hw.membership && hw.membership.isVip
          ? ((hw.membership.isSuperDiamond || (hw.membership.tier || 0) >= 3) ? '超钻' : ((hw.membership.isSvip || (hw.membership.tier || 0) >= 2) ? '超级' : 'VIP'))
          : '',
      },
      {
        id: 'tx', name: 'QQ 音乐', icon: 'lxmine/logo-tx.png',
        loggedIn: Boolean(accMap.tx && accMap.tx.loggedIn),
        isVip: Boolean(accMap.tx && accMap.tx.isVip),
        badge: accMap.tx && accMap.tx.loggedIn && accMap.tx.isVip ? (accMap.tx.isSvip ? 'SVIP' : 'VIP') : '',
      },
      {
        id: 'wy', name: '网易云音乐', icon: 'lxmine/logo-wy.png',
        loggedIn: Boolean(accMap.wy && accMap.wy.loggedIn),
        isVip: Boolean(accMap.wy && accMap.wy.isVip),
        badge: accMap.wy && accMap.wy.loggedIn && accMap.wy.isVip ? (accMap.wy.isSvip ? 'SVIP' : 'VIP') : '',
      },
      {
        id: 'kg', name: '酷狗音乐', icon: 'lxmine/logo-kg.png',
        loggedIn: Boolean(accMap.kg && accMap.kg.loggedIn),
        isVip: Boolean(accMap.kg && accMap.kg.isVip),
        badge: accMap.kg && accMap.kg.loggedIn && accMap.kg.isVip ? (accMap.kg.isSvip ? 'SVIP' : 'VIP') : '',
      },
      {
        id: 'kw', name: '酷我音乐', icon: 'lxmine/logo-kw.png',
        loggedIn: Boolean(accMap.kw && accMap.kw.loggedIn),
        isVip: Boolean(accMap.kw && accMap.kw.isVip),
        badge: accMap.kw && accMap.kw.loggedIn && accMap.kw.isVip ? (accMap.kw.isSvip ? 'SVIP' : 'VIP') : '',
      },
    ];
    for (const item of platforms) {
      const chip = h('button', 'home-chip glass light' + (activeTab === item.id ? ' active' : ''));
      chip.type = 'button';
      const icon = h('img', 'home-chip-icon'); icon.src = item.icon; icon.alt = item.name;
      chip.appendChild(icon);
      chip.appendChild(h('span', 'home-chip-label', item.name));
      if (item.badge) {
        chip.appendChild(h('span', 'acct-chip-badge', item.badge));
      } else if (item.loggedIn) {
        chip.appendChild(h('span', 'acct-chip-dot'));
      }
      chip.onclick = () => {
        if (S.selectedAccountTab === item.id) return;
        S.selectedAccountTab = item.id;
        renderAccountsSettings();
      };
      grid.appendChild(chip);
    }
    root.appendChild(grid);

    const appendStrategyCard = () => {
      root.appendChild(h('div', 'setting-title', '播放竞速与曲库融合'));
      const strategyCard = h('div', 'settings-card');
      strategyCard.appendChild(settingSwitch(
        '会员账号优先播放',
        '开启后按真实会员权限优先走官方账号播放；无会员或歌曲受限时与已导入音源并发竞速无缝切换',
        accState.settings?.accountVipPriority !== false,
        async (v) => {
          S.accountsStatus = await window.lxMusic.accountsUpdateSettings({ accountVipPriority: v });
          notify(v ? '已开启会员账号优先并发竞速' : '已切换为第三方音源优先');
          renderAccountsSettings();
        }
      ));
      strategyCard.appendChild(settingSwitch(
        '合并各平台「我的收藏」',
        '开启后实时并入「我的收藏」并双向同步云端；关闭后拆分为独立平台收藏歌单，点击爱心可弹窗选择要收藏到哪个平台',
        isHuaweiMergeFavorites(),
        async (v) => {
          S.accountsStatus = await window.lxMusic.accountsUpdateSettings({ mergeFavorites: v });
          if (window.lxMusic?.huaweiStatus) S.huaweiStatus = await window.lxMusic.huaweiStatus();
          await syncAccountCachedFavorites(true);
          await syncHuaweiCachedTracks(true);
          notify(v ? '已合并各平台收藏（实时生效）' : '已拆分为独立平台收藏歌单（实时生效）');
          renderAccountsSettings();
        }
      ));
      strategyCard.appendChild(settingSwitch(
        '合并各平台「最近播放」',
        '开启后与本机最近播放实时合并；关闭后拆分为独立平台最近播放歌单',
        isHuaweiMergeRecent(),
        async (v) => {
          S.accountsStatus = await window.lxMusic.accountsUpdateSettings({ mergeRecent: v });
          if (window.lxMusic?.huaweiStatus) S.huaweiStatus = await window.lxMusic.huaweiStatus();
          await syncAccountCachedFavorites(true);
          await syncHuaweiCachedTracks(true);
          notify(v ? '已合并各平台最近播放（实时生效）' : '已拆分为独立平台最近播放歌单（实时生效）');
          renderAccountsSettings();
        }
      ));
      strategyCard.appendChild(settingSwitch(
        '合并多平台同名歌曲',
        '合并收藏与最近播放时，将多个平台同名同歌手歌曲自动去重合并为 1 条（自动区分 Live、伴奏等版本）',
        isMergeDuplicateSongsEnabled(),
        async (v) => {
          S.accountsStatus = await window.lxMusic.accountsUpdateSettings({ mergeDuplicateSongs: v });
          notify(v ? '已开启多平台同名歌曲去重合并' : '已关闭同名歌曲去重合并');
          renderAccountsSettings();
        }
      ));
      strategyCard.appendChild(settingSelect(
        '优先播放平台',
        '合并同名歌曲选主源与在线播放时优先使用该已登录平台，无版权或不可播时自动切换其他平台',
        [
          ['', '自动（按歌曲原平台）'],
          ['hw', '华为音乐'],
          ['tx', 'QQ 音乐'],
          ['wy', '网易云音乐'],
          ['kg', '酷狗音乐'],
          ['kw', '酷我音乐'],
        ],
        preferredPlayPlatformOf(),
        async (v) => {
          S.accountsStatus = await window.lxMusic.accountsUpdateSettings({ preferredPlayPlatform: v });
          const names = { '': '自动', hw: '华为音乐', tx: 'QQ 音乐', wy: '网易云音乐', kg: '酷狗音乐', kw: '酷我音乐' };
          notify(`优先播放平台已设为：${names[v] || '自动'}`);
          renderAccountsSettings();
        }
      ));
      strategyCard.appendChild(settingSwitch(
        '同步听歌时长到原平台',
        '累计实听满 30 秒，或实听满 15 秒后自然播完，仅向该歌曲所属的已登录平台同步一次（QQ 音乐、网易云音乐）',
        !(S.accountsStatus && S.accountsStatus.settings && S.accountsStatus.settings.scrobbleEnabled === false),
        async (v) => {
          S.accountsStatus = await window.lxMusic.accountsUpdateSettings({ scrobbleEnabled: v });
          notify(v ? '已开启听歌时长上报至原平台' : '已关闭听歌时长上报');
          renderAccountsSettings();
        }
      ));
      root.appendChild(strategyCard);
    };

    if (activeTab === 'hw') {
      renderHuaweiSettingsSections(root);
      appendStrategyCard();
      return;
    }

    // Selected playback platform detail card (tx / wy / kg / kw) — placed at top right below platform selector
    const pName = ACCOUNT_PLATFORM_INFO[activeTab]?.name || activeTab;
    const rec = accMap[activeTab] || { loggedIn: false, vipLabel: '未登录', syncOptions: {} };
    const syncOpts = Object.assign({ syncFavorites: true, syncPlaylists: true, syncRecent: true, autoSyncOnLogin: true }, rec.syncOptions || {});
    root.appendChild(h('div', 'setting-title', `${pName}账号与会员`));
    const card = h('div', 'settings-card');
    const row = h('div', 'hw-status-row');
    const copy = h('div', 'hw-status-copy');
    copy.appendChild(h('strong', '', rec.loggedIn ? `${rec.nickname || pName}${rec.userId ? ` (ID: ${rec.userId})` : ''}` : `未登录${pName}账号`));
    const descLines = [];
    if (rec.loggedIn) {
      const expText = rec.expiresAt > Date.now() ? ` · 有效期至 ${new Date(rec.expiresAt).toLocaleDateString()}` : '';
      descLines.push(`会员权益：${rec.vipLabel || '普通账号'}${expText}${rec.playbackReady ? ' · 支持官方播放竞速' : ' · 缺少播放凭证，建议重新登录'}`);
      if (rec.lastSyncAt) {
        const dt = new Date(rec.lastSyncAt);
        const ts = `${dt.getFullYear()}-${String(dt.getMonth() + 1).padStart(2, '0')}-${String(dt.getDate()).padStart(2, '0')} ${String(dt.getHours()).padStart(2, '0')}:${String(dt.getMinutes()).padStart(2, '0')}`;
        descLines.push(`上次同步（${ts}）：共 ${rec.syncedLists || 0} 个歌单（${rec.syncedTracks || 0} 首）`);
      }
    } else {
      descLines.push(`登录本人${pName}账号后自动同步会员状态、喜欢收藏与歌单（支持双向同步），并按真实会员权益优先竞速播放。`);
    }
    copy.appendChild(h('small', '', descLines.join('\n')));
    const badge = h('span', 'hw-vip-badge' + (rec.loggedIn && rec.isVip ? ' vip' : ''), rec.loggedIn ? (rec.vipLabel || '普通账号') : '未登录');
    row.append(copy, badge);
    card.appendChild(row);
    if (rec.lastError) card.appendChild(h('div', 'hw-error-banner', rec.lastError));

    const actBar = h('div', 'hw-actions-bar acct-actions-row');
    const doWebLogin = async () => {
      try {
        const res = await window.lxMusic.accountsBrowserLogin(activeTab);
        await refreshAccountsStatus(true);
        await syncAccountCachedFavorites(true);
        await loadHome(true);
        if (res && res.ok) {
          notify(`${pName}登录成功（${(res.account && res.account.vipLabel) || '已验证'}），已自动同步歌单与会员`);
        } else if (res && res.message) {
          notify(res.message);
        }
      } catch (error) {
        notify('登录失败：' + error.message);
      } finally {
        if (S.currentView?.name === 'settings-accounts') renderAccountsSettings();
      }
    };
    if (rec.loggedIn) {
      const syncBtn = h('button', 'pill-btn accent acct-btn-main', '同步歌单与会员');
      syncBtn.type = 'button';
      syncBtn.onclick = async () => {
        syncBtn.disabled = true; syncBtn.textContent = '同步中…';
        try {
          const res = await window.lxMusic.accountsSync(activeTab);
          await syncAccountCachedFavorites(true);
          await loadHome(true);
          notify(`已同步 ${res.syncedLists || 0} 个${pName}歌单（共 ${res.syncedTracks || 0} 首）`);
        } catch (error) {
          notify('同步失败：' + error.message);
        } finally {
          if (S.currentView?.name === 'settings-accounts') renderAccountsSettings();
        }
      };
      const moreBtn = h('button', 'pill-btn acct-btn-main', '更多操作');
      moreBtn.type = 'button';
      moreBtn.onclick = () => {
        openAnchoredMenu(moreBtn, [
          {
            label: '刷新会员状态',
            action: async () => {
              try {
                const acc = await window.lxMusic.accountsRefresh(activeTab);
                await refreshAccountsStatus(true);
                notify(acc?.membershipVerified && !acc.lastError
                  ? `${pName}状态已刷新：${acc.vipLabel}` : '会员权益未能核实，请检查登录状态和网络后重试');
              } catch (error) {
                notify('刷新失败：' + error.message);
              } finally {
                if (S.currentView?.name === 'settings-accounts') renderAccountsSettings();
              }
            },
          },
          { label: '重新网页登录', action: () => { void doWebLogin(); } },
          { label: 'Cookie 登录 / 更新', action: () => openAccountCookieModal(activeTab) },
          {
            label: '退出登录',
            danger: true,
            action: async () => {
              S.accountsStatus = await window.lxMusic.accountsLogout(activeTab);
              await syncAccountCachedFavorites(true);
              await loadHome(true);
              notify(`已退出${pName}登录`);
              renderAccountsSettings();
            },
          },
        ]);
      };
      actBar.append(syncBtn, moreBtn);
    } else {
      const webBtn = h('button', 'pill-btn accent acct-btn-main', '官方网页登录');
      webBtn.type = 'button';
      webBtn.onclick = async () => {
        webBtn.disabled = true; webBtn.textContent = '等待登录…';
        await doWebLogin();
      };
      const cookieBtn = h('button', 'pill-btn acct-btn-main', 'Cookie 登录');
      cookieBtn.type = 'button';
      cookieBtn.onclick = () => openAccountCookieModal(activeTab);
      actBar.append(webBtn, cookieBtn);
    }
    card.appendChild(actBar);
    card.appendChild(h('div', 'hw-note', '安全与竞速说明：全部平台均采用官方网页登录，凭证仅隔离保存在本机应用目录，绝不上传至任何第三方服务器；仅按账号真实会员权益解析音质，非会员或受限曲目自动与已导入音源无缝并发竞速。'));
    root.appendChild(card);

    root.appendChild(h('div', 'setting-title', '曲库同步选项'));
    const platSyncCard = h('div', 'settings-card');
    const savePlatSync = (key, value, label) => {
      window.lxMusic.accountsUpdateSyncOptions(activeTab, { [key]: value }).then(async status => {
        S.accountsStatus = status;
        notify((value ? '已开启' : '已关闭') + `${pName}「${label}」`);
        if (S.currentView?.name === 'settings-accounts') renderAccountsSettings();
      }).catch(error => notify('保存失败：' + error.message));
    };
    platSyncCard.appendChild(settingSwitch('同步收藏歌曲', `同步${pName}云端「我喜欢」曲目，并支持双向增删同步`, syncOpts.syncFavorites !== false, v => savePlatSync('syncFavorites', v, '同步收藏歌曲')));
    platSyncCard.appendChild(settingSwitch('同步自建与收藏歌单', `按原歌单结构同步至曲库「${ACCOUNT_PLATFORM_INFO[activeTab].name}」页签，自建歌单支持双向同步`, syncOpts.syncPlaylists !== false, v => savePlatSync('syncPlaylists', v, '同步自建与收藏歌单')));
    platSyncCard.appendChild(settingSwitch('同步最近播放', `同步${pName}云端最近播放记录`, syncOpts.syncRecent !== false, v => savePlatSync('syncRecent', v, '同步最近播放')));
    platSyncCard.appendChild(settingSwitch('登录后自动同步', `完成${pName}网页登录后自动拉取会员信息与歌单`, syncOpts.autoSyncOnLogin !== false, v => savePlatSync('autoSyncOnLogin', v, '登录后自动同步')));
    root.appendChild(platSyncCard);
    appendStrategyCard();
  }

  function huaweiSummaryDetail() {
    const st = S.huaweiStatus;
    if (!st || !st.loggedIn) {
      return '此版本未安装华为音乐接入模块';
    }
    const vipText = (st.membership && st.membership.summaryText) ? st.membership.summaryText : '已登录华为账号';
    const stats = st.syncStats;
    if (stats && stats.lastSyncAt) {
      return `${vipText} · 已同步 ${stats.syncedLists || 0} 个歌单（${stats.syncedTracks || 0} 首）`;
    }
    return `${vipText} · 点击同步歌单与收藏`;
  }

  async function syncHuaweiCachedTracks(refreshLibraryList = false) {
    if (!window.lxMusic?.huaweiCachedTracks) return;
    try {
      const cached = await window.lxMusic.huaweiCachedTracks();
      S.huaweiFavoriteTracks = Array.isArray(cached && cached.favorites) ? cached.favorites : [];
      S.huaweiRecentTracks = Array.isArray(cached && cached.recent) ? cached.recent : [];
      if (refreshLibraryList && window.desktopWindow?.listBuiltInPlaylists) {
        const lib = await window.desktopWindow.listBuiltInPlaylists().catch(() => null);
        if (lib && Array.isArray(lib.playlists)) S.library = lib.playlists;
      }
      syncAllLikeStates();
      updateDock();
      if (S.currentView?.name === 'playlist' && (S.currentView.kind === 'favorites' || S.currentView.kind === 'recent')) {
        S.currentView.tracks = S.currentView.kind === 'favorites' ? displayFavorites() : displayRecent();
        renderPlaylist(S.currentView);
      } else if (S.currentView?.name === 'playlist' && S.currentView.platform === 'hw') {
        S.currentView.tracks = S.currentView.kind === 'platform-favorites' ? platformFavoritesOf('hw').slice() : platformRecentOf('hw').slice();
        renderPlaylist(S.currentView);
      } else if (S.tab === 'library' && S.currentView?.name === 'library') {
        renderLibrary();
      }
    } catch (_) {}
  }

  function refreshHuaweiStatus(silent = true) {
    if (!window.lxMusic?.huaweiStatus) return Promise.resolve(null);
    return window.lxMusic.huaweiStatus().then(async status => {
      S.huaweiStatus = status || null;
      await syncHuaweiCachedTracks(false);
      if (S.currentView?.name === 'settings') renderSettings();
      else if (S.currentView?.name === 'settings-playback') renderPlaybackSettings();
      else if (S.currentView?.name === 'settings-accounts' || S.currentView?.name === 'settings-huawei') renderAccountsSettings();
      return status;
    }).catch(error => {
      if (!silent) notify('获取华为音乐状态失败：' + error.message);
      return null;
    });
  }

  function renderHuaweiSettings() {
    S.selectedAccountTab = 'hw';
    return renderAccountsSettings();
  }

  function renderHuaweiSettingsSections(root) {
    root.appendChild(h('p', 'muted', '此版本未安装华为音乐接入模块'));
  }

  function buildAudioFxEditor(onChanged) {
    const wrap = h('div', '');
    wrap.style.display = 'flex';
    wrap.style.flexDirection = 'column';
    wrap.style.gap = '12px';
    const presets = (window.LxMineAudioFx && window.LxMineAudioFx.PRESETS) || [];
    const bandLabels = (window.LxMineAudioFx && window.LxMineAudioFx.BAND_LABELS) || ['60Hz', '230Hz', '910Hz', '3.6kHz', '14kHz'];

    const renderBody = () => {
      wrap.replaceChildren();
      const norm = window.LxMineAudioFx ? window.LxMineAudioFx.normalizeConfig(S.audioFx) : S.audioFx;
      const chips = h('div', 'fx-chip-wrap');
      presets.forEach(p => {
        const chip = h('button', 'fx-chip' + (norm.preset === p.id ? ' active' : ''), p.label);
        chip.type = 'button';
        chip.onclick = () => {
          applyAudioFx({
            preset: p.id,
            customBands: p.id === 'custom' ? (norm.customBands || [0,0,0,0,0]) : p.bands.slice(),
            spatial: p.spatial,
            reverb: p.reverb
          });
          renderBody();
          if (onChanged) onChanged();
        };
        chips.appendChild(chip);
      });
      wrap.appendChild(chips);

      const spRow = h('div', 'fx-inline-row');
      const spCopy = h('div', 'fx-inline-copy');
      spCopy.append(h('strong', '', '3D 空间环绕'), h('small', '', 'Mid-Side 立体声拓宽 + 双耳 Haas 延迟，声场立体感更明显'));
      const spBtn = h('button', 'switch' + (norm.spatial ? ' on' : ''));
      spBtn.type = 'button';
      spBtn.setAttribute('aria-label', '3D 空间环绕');
      spBtn.onclick = () => {
        applyAudioFx(Object.assign({}, norm, { spatial: !norm.spatial }));
        renderBody();
        if (onChanged) onChanged();
      };
      spRow.append(spCopy, spBtn);
      wrap.appendChild(spRow);

      const spatialAudioRow = h('div', 'fx-inline-row has-chips');
      const saCopy = h('div', 'fx-inline-copy');
      saCopy.append(h('strong', '', '空间音频（Spatial Audio）'), h('small', '', '适配空间音频耳机与 Windows Sonic / Dolby Atmos / DTS'));
      const saChips = h('div', 'fx-chip-wrap');
      const curSpMode = (S.audioFx && S.audioFx.spatialMode) || 'off';
      [['off', '关闭'], ['hrtf', '双耳 HRTF'], ['system', '系统直通']].forEach(([id, label]) => {
        const b = h('button', 'fx-chip' + (curSpMode === id ? ' active' : ''), label);
        b.type = 'button';
        b.onclick = () => {
          applyAudioFx(Object.assign({}, norm, { spatialMode: id }));
          renderBody();
          if (onChanged) onChanged();
        };
        saChips.appendChild(b);
      });
      spatialAudioRow.append(saCopy, saChips);
      wrap.appendChild(spatialAudioRow);

      const revRow = h('div', 'fx-inline-row has-chips');
      revRow.appendChild(h('span', '', '空间混响'));
      const revChips = h('div', 'fx-chip-wrap');
      [['none', '无混响'], ['small', '室内混响'], ['hall', '音乐厅']].forEach(([id, label]) => {
        const b = h('button', 'fx-chip' + (norm.reverb === id ? ' active' : ''), label);
        b.type = 'button';
        b.onclick = () => {
          applyAudioFx(Object.assign({}, norm, { reverb: id }));
          renderBody();
          if (onChanged) onChanged();
        };
        revChips.appendChild(b);
      });
      revRow.appendChild(revChips);
      wrap.appendChild(revRow);

      const eqTitle = h('div', 'fx-inline-row');
      eqTitle.appendChild(h('small', 'muted', '5 段均衡器（-12dB ~ +12dB）'));
      if (norm.preset === 'custom') {
        const tag = h('small', '', '已自定义');
        tag.style.color = 'var(--accent)';
        eqTitle.appendChild(tag);
      }
      wrap.appendChild(eqTitle);

      const bands = (norm.bands || [0,0,0,0,0]).slice(0, 5);
      bandLabels.forEach((label, idx) => {
        const row = h('div', 'fx-eq-row');
        row.appendChild(h('span', 'fx-eq-label', label));
        const slider = h('input');
        slider.type = 'range'; slider.min = '-12'; slider.max = '12'; slider.step = '1';
        slider.value = String(bands[idx] || 0);
        const val = h('span', 'fx-eq-val', (bands[idx] > 0 ? '+' : '') + (bands[idx] || 0) + 'dB');
        const eqReset = makeSliderResetBtn(label + ' 增益', () => {
          const next = bands.slice();
          next[idx] = 0;
          bands[idx] = 0;
          slider.value = '0';
          val.textContent = '0dB';
          eqReset.classList.remove('modified');
          const allZero = next.every(v => !v);
          applyAudioFx(Object.assign({}, norm, { preset: allZero && norm.preset === 'custom' ? 'off' : 'custom', customBands: next }), true);
          if (onChanged) onChanged();
          renderBody();
        }, (bands[idx] || 0) !== 0);
        slider.oninput = () => {
          const next = bands.slice();
          next[idx] = Math.max(-12, Math.min(12, Math.round(Number(slider.value) || 0)));
          bands[idx] = next[idx];
          val.textContent = (next[idx] > 0 ? '+' : '') + next[idx] + 'dB';
          eqReset.classList.toggle('modified', next[idx] !== 0);
          applyAudioFx(Object.assign({}, norm, { preset: 'custom', customBands: next }), false);
          if (onChanged) onChanged();
        };
        slider.onchange = () => { saveStore(); renderBody(); };
        row.append(slider, val, eqReset);
        wrap.appendChild(row);
      });
    };
    renderBody();
    return wrap;
  }

  function renderPlaybackSettings() {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    setHeader('播放与音效', '音质、混韵天成、音量与均衡器', { back: goBack });
    const root = mainRoot();
    root.appendChild(h('div', 'setting-title', '分源音质设置'));
    const qualityCard = h('div', 'settings-card');
    const qPrefs = getQualityPrefs();
    QUALITY_BUCKETS.forEach(bucket => {
      const bLabel = QUALITY_BUCKET_LABELS[bucket];
      const maxTier = entitlementTierForBucket(bucket);
      const desc = bucketQualityDetail(bucket);
      const opts = qualityOptionsFor(bucket, maxTier).map(([v, l]) => [v, l]);
      qualityCard.appendChild(settingSelect(bLabel, desc, opts, qPrefs[bucket], async value => {
        await switchQuality(value, qualityLabelFor(bucket, value), bucket);
        if (S.currentView?.name === 'settings-playback') renderPlaybackSettings();
      }, () => refreshQualityOptions(bucket)));
    });
    root.appendChild(qualityCard);

    root.appendChild(h('div', 'setting-title', '播放选项'));
    const card = h('div', 'settings-card');
    card.appendChild(settingSelect('播放顺序', '列表循环 / 单曲 / 随机 / 顺序', [['列表循环', '列表循环'], ['单曲循环', '单曲循环'], ['随机播放', '随机播放'], ['顺序播放', '顺序播放']], S.mode, value => { S.mode = value; if (S.mode === '随机播放') resetShuffleState(S.current ? identity(S.current) : ''); saveStore(); updateDock(); }));
    card.appendChild(settingSwitch('启动时继续播放上次内容', '默认关闭，保留上次歌曲和进度，打开软件保持暂停', S.resumeOnStartup === true, value => { S.resumeOnStartup = value; saveStore(); }));
    card.appendChild(settingSwitch('下载音乐同步下载歌词', '下载歌曲时自动在同目录保存同名 .lrc 歌词文件（含翻译）', S.downloadSyncLyrics === true, value => {
      S.downloadSyncLyrics = value;
      saveStore();
      window.lxMusic?.setDownloadSyncLyrics?.(value).catch?.(() => {});
    }));
    const volRow = h('div', 'setting-row');
    const volCopy = h('div', 'copy');
    volCopy.append(h('strong', '', '播放音量'), h('small', '', '全局音频输出音量（0%–100%）'));
    const volCtrl = h('div', 'bg-opacity-ctrl');
    const volSlider = h('input', 'bg-opacity-slider');
    volSlider.type = 'range'; volSlider.min = '0'; volSlider.max = '100'; volSlider.step = '1';
    volSlider.value = String(Math.round(S.volume * 100));
    const volVal = h('span', 'bg-opacity-val', Math.round(S.volume * 100) + '%');
    const volReset = makeSliderResetBtn('播放音量', () => {
      setVolume(defaults.volume, true);
      volSlider.value = String(Math.round(defaults.volume * 100));
      volVal.textContent = Math.round(defaults.volume * 100) + '%';
      volReset.classList.remove('modified');
    }, Math.abs(S.volume - defaults.volume) > 0.005);
    volSlider.oninput = () => {
      const pct = Math.round(Number(volSlider.value) || 0);
      setVolume(pct / 100, false);
      volVal.textContent = pct + '%';
      volReset.classList.toggle('modified', Math.abs(S.volume - defaults.volume) > 0.005);
    };
    volSlider.onchange = () => saveStore();
    volCtrl.append(volSlider, volVal, volReset);
    volRow.append(volCopy, volCtrl);
    card.appendChild(volRow);

    const transRow = h('div', 'setting-row');
    const transCopy = h('div', 'copy');
    const transTitleWrap = h('div', 'setting-row-title-wrap');
    transTitleWrap.appendChild(h('strong', '', '混韵天成'));
    const transTipBtn = h('button', 'smart-info-btn', '!');
    transTipBtn.type = 'button';
    transTipBtn.setAttribute('aria-label', '混韵天成说明');
    transTipBtn.onclick = e => { e.stopPropagation(); openPlayTransitionInfoModal(); };
    transTitleWrap.appendChild(transTipBtn);
    transCopy.append(transTitleWrap, h('small', '', '自动分析队列相邻歌曲节奏与尾奏/前奏，平滑淡出淡入衔接'));
    const transSw = h('button', 'switch' + (S.autoMixEnabled === true ? ' on' : ''));
    transSw.type = 'button';
    transSw.setAttribute('aria-label', '混韵天成');
    transSw.onclick = () => {
      const next = !transSw.classList.contains('on');
      transSw.classList.toggle('on', next);
      S.autoMixEnabled = next;
      if (!next) cancelAutoMix();
      else refreshAutoMixPlan();
      saveStore();
      notify(next ? '已开启混韵天成' : '已关闭混韵天成');
    };
    transRow.append(transCopy, transSw);
    card.appendChild(transRow);

    card.appendChild(settingSwitch('播放/暂停淡入淡出', '开始播放与暂停时声音平滑渐强、渐弱过渡，避免戛然而止', S.playPauseFadeEnabled !== false, value => {
      S.playPauseFadeEnabled = value;
      saveStore();
      notify(value ? '已开启播放/暂停淡入淡出' : '已关闭播放/暂停淡入淡出');
    }));
    card.appendChild(settingSwitch('切歌自动归位舞台视角', '开启后每次切歌将 360° 舞台视角平滑回正；关闭则保持上一首的旋转角度', S.stageResetCameraOnSong !== false, value => {
      S.stageResetCameraOnSong = value;
      saveStore();
      pushStageMetadata();
      notify(value ? '已开启切歌自动归位舞台视角' : '已关闭切歌自动归位舞台视角');
    }));
    root.appendChild(card);

    root.appendChild(h('div', 'setting-title', '多设备声场'));
    const sfCard = h('div', 'settings-card');
    sfCard.appendChild(settingLinkRow(
      '自组声场 Beta',
      window.LxMineSoundfieldUI ? window.LxMineSoundfieldUI.summaryText() : '将同局域网多台设备组成 2.0 / 2.1 / 环绕空间声场',
      '打开',
      () => window.LxMineSoundfieldUI?.openStudioModal?.(() => { if (S.currentView?.name === 'settings-playback') renderPlaybackSettings(); })
    ));
    root.appendChild(sfCard);

    root.appendChild(h('div', 'setting-title', '音效与均衡器'));
    const fxCard = h('div', 'settings-card');
    const fxPad = h('div', '');
    fxPad.style.padding = '16px 18px';
    const fxHead = h('div', 'fx-inline-row');
    fxHead.style.marginBottom = '12px';
    const fxHeadCopy = h('div', 'fx-inline-copy');
    fxHeadCopy.append(h('strong', '', '当前音效'), h('small', '', '可在播控栏「更多」中随时快速切换'));
    const fxHeadVal = h('span', '', audioFxSummary());
    fxHeadVal.style.color = 'var(--accent)';
    fxHeadVal.style.fontSize = '13px';
    fxHead.append(fxHeadCopy, fxHeadVal);
    fxPad.append(fxHead, buildAudioFxEditor(() => { fxHeadVal.textContent = audioFxSummary(); }));
    fxCard.appendChild(fxPad);
    root.appendChild(fxCard);
  }

  function renderAppearanceSettings() {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    setHeader('外观与背景', '深浅色主题、MineRadio 动效与自定义背景', { back: goBack });
    const root = mainRoot();
    root.appendChild(h('div', 'setting-title', '主题与动效'));
    const themeCard = h('div', 'settings-card');
    themeCard.appendChild(settingSelect('外观', '全局深浅色配色，页面自定义背景蒙层自动适配可读性', [['dark', '深色'], ['light', '浅色'], ['system', '跟随系统']], S.appearance, value => {
      S.appearance = value; saveStore(); applyAppearance();
    }));

    const styleRow = h('div', 'setting-row');
    const styleCopy = h('div', 'copy');
    const titleWrap = h('div', 'setting-row-title-wrap');
    titleWrap.appendChild(h('strong', '', 'MineRadio 动效'));
    const styleSub = h('small', '', S.styleName === SMART_MODE_ID && resolvedStyleLabel()
      ? ('随声绘色已开启 · 当前匹配：' + resolvedStyleLabel())
      : '仅播放页生效；选「随声绘色」由 AI 按歌曲内容与封面自动匹配');
    styleCopy.append(titleWrap, styleSub);
    const styleTrigger = h('button', 'setting-select-trigger glass light');
    styleTrigger.type = 'button'; styleTrigger.setAttribute('aria-label', 'MineRadio 动效');
    const styleVal = h('span', 'value', (MINE_STYLES.find(item => item[0] === S.styleName) || [])[1] || '音域回响 · 地形');
    styleTrigger.appendChild(styleVal);
    styleTrigger.onclick = () => openAnchoredMenu(styleTrigger, MINE_STYLES.map(([value, label]) => {
      const entry = {
        label,
        checked: S.styleName === value,
        action: () => {
          S.styleName = value;
          if (value === SMART_MODE_ID) updateSmartStage(false);
          saveStore(); pushStageMetadata();
          styleVal.textContent = label;
          styleSub.textContent = value === SMART_MODE_ID && resolvedStyleLabel()
            ? ('随声绘色已开启 · 当前匹配：' + resolvedStyleLabel())
            : '仅播放页生效；选「随声绘色」由 AI 按歌曲内容与封面自动匹配';
          notify('动效：' + label);
        }
      };
      if (value === SMART_MODE_ID) {
        const infoBtn = h('button', 'smart-info-btn', '!');
        infoBtn.type = 'button'; infoBtn.setAttribute('aria-label', '什么是随声绘色');
        infoBtn.onclick = ev => { ev.stopPropagation(); openSmartStageInfoModal(); };
        entry.trailingNode = infoBtn;
      }
      return entry;
    }));
    styleRow.append(styleCopy, styleTrigger);
    themeCard.appendChild(styleRow);
    root.appendChild(themeCard);

    const appendWallpaperTuningRows = (card, cfg) => {
      const modeRow = settingSelect(
        '壁纸显示模式',
        bgModeDesc(cfg.getMode()),
        BG_MODE_META.map(([id, label]) => [id, label]),
        cfg.getMode(),
        value => {
          cfg.setMode(value);
          const small = modeRow.querySelector('.copy small');
          if (small) small.textContent = bgModeDesc(value);
          blurTitleEl.textContent = value === 'depth' ? '景深虚化强度' : '背景模糊';
          scaleDescEl.textContent = value === 'tile' ? '调节平铺纹理的单块尺寸与重复密度' : '微调背景图画面放大比例（100%–160%）';
          saveStore();
          cfg.apply();
        }
      );
      card.appendChild(modeRow);

      const blurRow = h('div', 'setting-row');
      const blurCopy = h('div', 'copy');
      const blurTitleEl = h('strong', '', cfg.getMode() === 'depth' ? '景深虚化强度' : '背景模糊');
      blurCopy.append(blurTitleEl, h('small', '', '柔化背景细节、提升前景歌词与文字可读性（景深模式下控制外围虚化与柔焦）'));
      const blurCtrl = h('div', 'bg-opacity-ctrl');
      const fmtBlur = v => v <= 0 ? '关闭' : `${Math.round(v)} px`;
      const blurVal = h('span', 'bg-opacity-val', fmtBlur(cfg.getBlur()));
      const blurSlider = h('input', 'bg-opacity-slider');
      blurSlider.type = 'range'; blurSlider.min = '0'; blurSlider.max = '24'; blurSlider.step = '1';
      blurSlider.value = String(Math.round(cfg.getBlur()));
      const blurResetBtn = makeSliderResetBtn('背景模糊', () => {
        cfg.setBlur(0);
        blurSlider.value = '0';
        blurVal.textContent = fmtBlur(0);
        blurResetBtn.classList.remove('modified');
        saveStore();
        cfg.apply();
      }, cfg.getBlur() > 0);
      blurSlider.oninput = () => {
        const v = Math.max(0, Math.min(24, Math.round(Number(blurSlider.value) || 0)));
        cfg.setBlur(v);
        blurVal.textContent = fmtBlur(v);
        blurResetBtn.classList.toggle('modified', v > 0);
        cfg.apply();
      };
      blurSlider.onchange = () => saveStore();
      blurCtrl.append(blurSlider, blurVal, blurResetBtn);
      blurRow.append(blurCopy, blurCtrl);
      card.appendChild(blurRow);

      const scaleRow = h('div', 'setting-row');
      const scaleCopy = h('div', 'copy');
      const scaleDescEl = h('small', '', cfg.getMode() === 'tile' ? '调节平铺纹理的单块尺寸与重复密度' : '微调背景图画面放大比例（100%–160%）');
      scaleCopy.append(h('strong', '', '画面缩放'), scaleDescEl);
      const scaleCtrl = h('div', 'bg-opacity-ctrl');
      const scaleVal = h('span', 'bg-opacity-val', Math.round(cfg.getScale() * 100) + '%');
      const scaleSlider = h('input', 'bg-opacity-slider');
      scaleSlider.type = 'range'; scaleSlider.min = '100'; scaleSlider.max = '160'; scaleSlider.step = '2';
      scaleSlider.value = String(Math.round(cfg.getScale() * 100));
      const scaleResetBtn = makeSliderResetBtn('画面缩放', () => {
        cfg.setScale(1.0);
        scaleSlider.value = '100';
        scaleVal.textContent = '100%';
        scaleResetBtn.classList.remove('modified');
        saveStore();
        cfg.apply();
      }, Math.abs(cfg.getScale() - 1.0) > 0.005);
      scaleSlider.oninput = () => {
        const v = Math.max(1.0, Math.min(1.6, Number(scaleSlider.value) / 100));
        cfg.setScale(v);
        scaleVal.textContent = Math.round(v * 100) + '%';
        scaleResetBtn.classList.toggle('modified', Math.abs(v - 1.0) > 0.005);
        cfg.apply();
      };
      scaleSlider.onchange = () => saveStore();
      scaleCtrl.append(scaleSlider, scaleVal, scaleResetBtn);
      scaleRow.append(scaleCopy, scaleCtrl);
      card.appendChild(scaleRow);
    };

    root.appendChild(h('div', 'setting-title', '播放页背景'));
    const stageBgCard = h('div', 'settings-card');
    const bgImgRow = h('div', 'setting-row');
    const bgImgCopy = h('div', 'copy');
    bgImgCopy.appendChild(h('strong', '', '播放页自定义背景图'));
    const bgImgSub = h('small', '', S.stageBgImage ? '已启用自定义背景图（所有播放页模式生效）' : '默认跟随当前歌曲专辑封面');
    bgImgCopy.appendChild(bgImgSub);
    const bgImgActs = h('div', 'bg-img-actions');
    const bgPickBtn = h('button', 'pill-btn accent', '选择图片');
    bgPickBtn.type = 'button';
    const bgResetBtn = h('button', 'pill-btn', '恢复默认');
    bgResetBtn.type = 'button';
    bgResetBtn.style.display = S.stageBgImage ? '' : 'none';
    bgPickBtn.onclick = () => pickStageBgImage(() => renderAppearanceSettings());
    bgResetBtn.onclick = () => {
      saveStageBgImage('');
      notify('已恢复默认专辑封面背景');
      renderAppearanceSettings();
    };
    bgImgActs.append(bgPickBtn, bgResetBtn);
    bgImgRow.append(bgImgCopy, bgImgActs);
    stageBgCard.appendChild(bgImgRow);

    if (S.stageBgImage) {
      appendWallpaperTuningRows(stageBgCard, {
        getMode: () => S.stageBgMode,
        setMode: v => { S.stageBgMode = normalizeBgMode(v); },
        getBlur: () => S.stageBgBlur,
        setBlur: v => { S.stageBgBlur = v; },
        getScale: () => S.stageBgScale,
        setScale: v => { S.stageBgScale = v; },
        apply: () => pushStageBackground()
      });
    }

    const bgOpRow = h('div', 'setting-row');
    const bgOpCopy = h('div', 'copy');
    bgOpCopy.appendChild(h('strong', '', '播放页背景透明度'));
    bgOpCopy.appendChild(h('small', '', '实时调节封面或自定义背景图的透明程度，所有动效模式生效'));
    const bgOpCtrl = h('div', 'bg-opacity-ctrl');
    const bgOpVal = h('span', 'bg-opacity-val', Math.round(S.stageBgOpacity * 100) + '%');
    const bgOpSlider = h('input', 'bg-opacity-slider');
    bgOpSlider.type = 'range'; bgOpSlider.min = '0'; bgOpSlider.max = '100'; bgOpSlider.step = '1';
    bgOpSlider.value = String(Math.round(S.stageBgOpacity * 100));
    const bgOpResetBtn = makeSliderResetBtn('播放页背景透明度', () => {
      S.stageBgOpacity = defaults.stageBgOpacity;
      bgOpSlider.value = String(Math.round(S.stageBgOpacity * 100));
      bgOpVal.textContent = Math.round(S.stageBgOpacity * 100) + '%';
      bgOpResetBtn.classList.remove('modified');
      saveStore();
      pushStageBackground();
      notify('已恢复默认背景透明度');
    }, Math.abs(S.stageBgOpacity - defaults.stageBgOpacity) > 0.005);
    bgOpSlider.oninput = () => {
      S.stageBgOpacity = Math.max(0, Math.min(1, Number(bgOpSlider.value) / 100));
      bgOpVal.textContent = Math.round(S.stageBgOpacity * 100) + '%';
      bgOpResetBtn.classList.toggle('modified', Math.abs(S.stageBgOpacity - defaults.stageBgOpacity) > 0.005);
      pushStageBackground();
    };
    bgOpSlider.onchange = () => saveStore();
    bgOpCtrl.append(bgOpSlider, bgOpVal, bgOpResetBtn);
    bgOpRow.append(bgOpCopy, bgOpCtrl);
    stageBgCard.appendChild(bgOpRow);
    root.appendChild(stageBgCard);

    root.appendChild(h('div', 'setting-title', '非播放页背景'));
    const pageBgCard = h('div', 'settings-card');
    const pImgRow = h('div', 'setting-row');
    const pImgCopy = h('div', 'copy');
    pImgCopy.appendChild(h('strong', '', '页面自定义背景图'));
    const pImgSub = h('small', '', S.pageBgImage ? '已启用自定义背景，自动适配深浅色可读蒙层' : '默认使用纯净深浅主题底色');
    pImgCopy.appendChild(pImgSub);
    const pImgActs = h('div', 'bg-img-actions');
    const pPickBtn = h('button', 'pill-btn accent', '选择图片');
    pPickBtn.type = 'button';
    const pResetBtn = h('button', 'pill-btn', '恢复默认');
    pResetBtn.type = 'button';
    pResetBtn.style.display = S.pageBgImage ? '' : 'none';
    pPickBtn.onclick = () => pickPageBgImage(() => renderAppearanceSettings());
    pResetBtn.onclick = () => {
      savePageBgImage('');
      notify('已恢复默认页面背景');
      renderAppearanceSettings();
    };
    pImgActs.append(pPickBtn, pResetBtn);
    pImgRow.append(pImgCopy, pImgActs);
    pageBgCard.appendChild(pImgRow);

    if (S.pageBgImage) {
      appendWallpaperTuningRows(pageBgCard, {
        getMode: () => S.pageBgMode,
        setMode: v => { S.pageBgMode = normalizeBgMode(v); },
        getBlur: () => S.pageBgBlur,
        setBlur: v => { S.pageBgBlur = v; },
        getScale: () => S.pageBgScale,
        setScale: v => { S.pageBgScale = v; },
        apply: () => applyPageCustomBg()
      });
      const pOpRow = h('div', 'setting-row');
      const pOpCopy = h('div', 'copy');
      pOpCopy.append(h('strong', '', '背景显示强度'), h('small', '', '深浅模式下自动叠加文字可读保护蒙层（10%–85%）'));
      const pOpCtrl = h('div', 'bg-opacity-ctrl');
      const pOpVal = h('span', 'bg-opacity-val', Math.round(S.pageBgOpacity * 100) + '%');
      const pOpSlider = h('input', 'bg-opacity-slider');
      pOpSlider.type = 'range'; pOpSlider.min = '10'; pOpSlider.max = '85'; pOpSlider.step = '1';
      pOpSlider.value = String(Math.round(S.pageBgOpacity * 100));
      const pOpResetBtn = makeSliderResetBtn('背景显示强度', () => {
        S.pageBgOpacity = defaults.pageBgOpacity;
        pOpSlider.value = String(Math.round(S.pageBgOpacity * 100));
        pOpVal.textContent = Math.round(S.pageBgOpacity * 100) + '%';
        pOpResetBtn.classList.remove('modified');
        saveStore();
        applyPageCustomBg();
      }, Math.abs(S.pageBgOpacity - defaults.pageBgOpacity) > 0.005);
      pOpSlider.oninput = () => {
        S.pageBgOpacity = Math.max(0.10, Math.min(0.85, Number(pOpSlider.value) / 100));
        pOpVal.textContent = Math.round(S.pageBgOpacity * 100) + '%';
        pOpResetBtn.classList.toggle('modified', Math.abs(S.pageBgOpacity - defaults.pageBgOpacity) > 0.005);
        applyPageCustomBg();
      };
      pOpSlider.onchange = () => saveStore();
      pOpCtrl.append(pOpSlider, pOpVal, pOpResetBtn);
      pOpRow.append(pOpCopy, pOpCtrl);
      pageBgCard.appendChild(pOpRow);
    }
    root.appendChild(pageBgCard);
  }

  function renderGeneralSettings() {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    setHeader('通用与交互', '启动行为、窗口与推荐管理', { back: goBack });
    const root = mainRoot();
    root.appendChild(h('div', 'setting-title', '行为与交互'));
    const card = h('div', 'settings-card');
    card.appendChild(settingSwitch('双击刷新同步重算推荐', '双击首页左上角标题刷新时，同时重洗猜你喜欢与每日推荐算法内容', S.refreshAlgoOnDoubleTap !== false, value => {
      S.refreshAlgoOnDoubleTap = value; saveStore();
      notify(value ? '已开启双击刷新同步重算推荐' : '双击刷新将仅更新常规首页板块');
    }));
    card.appendChild(settingSwitch('关闭窗口后留在托盘', '关闭主窗口时继续在后台播放', S.closeToTray, value => {
      S.closeToTray = value; saveStore();
      if (window.desktopWindow && window.desktopWindow.setCloseBehavior) window.desktopWindow.setCloseBehavior(value ? 'tray' : 'exit').catch(() => {});
      notify(value ? '关闭窗口后将继续在托盘运行' : '关闭窗口将退出应用');
    }));
    card.appendChild(settingSwitch('开机自动启动', '登录 Windows 后自动启动 LxMine', S.launchAtStartup, value => {
      S.launchAtStartup = value; saveStore();
      if (window.desktopWindow && window.desktopWindow.setLaunchAtStartup) window.desktopWindow.setLaunchAtStartup(value).then(result => { if (result && result.ok === false) notify('设置失败：' + (result.error || '系统不允许')); }).catch(error => notify('设置失败：' + error.message));
    }));
    const wpRow = h('div', 'setting-row');
    const wpCopy = h('div', 'copy');
    const wpTitleWrap = h('div', 'setting-row-title-wrap');
    wpTitleWrap.append(h('strong', '', '壁纸模式'), h('span', 'beta-pill', 'Beta'));
    wpCopy.append(wpTitleWrap, h('small', '', '半透明叠加铺满桌面（支持与 Wallpaper Engine 共存、无动效与随声绘色）；在此或托盘菜单关闭'));
    const wpSw = h('button', 'switch' + (S.wallpaperMode ? ' on' : ''));
    wpSw.type = 'button';
    wpSw.setAttribute('aria-label', '壁纸模式');
    wpSw.dataset.settingId = 'wallpaper-mode';
    wpSw.onclick = () => {
      const next = !wpSw.classList.contains('on');
      wpSw.classList.toggle('on', next);
      applyWallpaperMode(next);
    };
    wpRow.append(wpCopy, wpSw);
    card.appendChild(wpRow);
    const wpBgOpRow = h('div', 'setting-row');
    const wpBgCopy = h('div', 'copy');
    const wpBgPct = Math.round(S.wallpaperBgOpacity * 100);
    const wpBgTitle = h('strong', '', '壁纸背景不透明度 · ' + wpBgPct + '%');
    wpBgCopy.append(wpBgTitle, h('small', '', '0% 为完全透明（直接透出桌面/Wallpaper Engine，仅浮现动效与歌词），调高则增加封面雾化底色'));
    const wpBgCtrl = h('div', 'bg-opacity-ctrl');
    const wpBgSlider = h('input', 'bg-opacity-slider'); wpBgSlider.type = 'range'; wpBgSlider.min = '0'; wpBgSlider.max = '100'; wpBgSlider.step = '1'; wpBgSlider.value = String(wpBgPct);
    const wpBgReset = makeSliderResetBtn('壁纸背景不透明度', () => {
      S.wallpaperBgOpacity = defaults.wallpaperBgOpacity;
      const pct = Math.round(S.wallpaperBgOpacity * 100);
      wpBgSlider.value = String(pct);
      wpBgTitle.textContent = '壁纸背景不透明度 · ' + pct + '%';
      wpBgReset.classList.remove('modified');
      saveStore();
      pushStageMetadata();
    }, Math.abs(S.wallpaperBgOpacity - defaults.wallpaperBgOpacity) > 0.005);
    wpBgSlider.oninput = () => {
      const pct = Math.max(0, Math.min(100, Math.round(Number(wpBgSlider.value) || 0)));
      S.wallpaperBgOpacity = pct / 100;
      wpBgTitle.textContent = '壁纸背景不透明度 · ' + pct + '%';
      wpBgReset.classList.toggle('modified', Math.abs(S.wallpaperBgOpacity - defaults.wallpaperBgOpacity) > 0.005);
      scheduleSaveStore();
      scheduleStageMetadataPush();
    };
    wpBgSlider.onchange = () => { saveStore(); pushStageMetadata(); };
    wpBgCtrl.append(wpBgSlider, wpBgReset);
    wpBgOpRow.append(wpBgCopy, wpBgCtrl);
    card.appendChild(wpBgOpRow);

    const wpAllOpRow = h('div', 'setting-row');
    const wpAllCopy = h('div', 'copy');
    const wpAllPct = Math.round(S.wallpaperOverallOpacity * 100);
    const wpAllTitle = h('strong', '', '壁纸前景不透明度 · ' + wpAllPct + '%');
    wpAllCopy.append(wpAllTitle, h('small', '', '调整桌面壁纸层中 3D 动效与歌词的整体可见度'));
    const wpAllCtrl = h('div', 'bg-opacity-ctrl');
    const wpAllSlider = h('input', 'bg-opacity-slider'); wpAllSlider.type = 'range'; wpAllSlider.min = '25'; wpAllSlider.max = '100'; wpAllSlider.step = '1'; wpAllSlider.value = String(wpAllPct);
    const wpAllReset = makeSliderResetBtn('壁纸前景不透明度', () => {
      S.wallpaperOverallOpacity = defaults.wallpaperOverallOpacity;
      const pct = Math.round(S.wallpaperOverallOpacity * 100);
      wpAllSlider.value = String(pct);
      wpAllTitle.textContent = '壁纸前景不透明度 · ' + pct + '%';
      wpAllReset.classList.remove('modified');
      saveStore();
      pushStageMetadata();
    }, Math.abs(S.wallpaperOverallOpacity - defaults.wallpaperOverallOpacity) > 0.005);
    wpAllSlider.oninput = () => {
      const pct = Math.max(25, Math.min(100, Math.round(Number(wpAllSlider.value) || 25)));
      S.wallpaperOverallOpacity = pct / 100;
      wpAllTitle.textContent = '壁纸前景不透明度 · ' + pct + '%';
      wpAllReset.classList.toggle('modified', Math.abs(S.wallpaperOverallOpacity - defaults.wallpaperOverallOpacity) > 0.005);
      scheduleSaveStore();
      scheduleStageMetadataPush();
    };
    wpAllSlider.onchange = () => { saveStore(); pushStageMetadata(); };
    wpAllCtrl.append(wpAllSlider, wpAllReset);
    wpAllOpRow.append(wpAllCopy, wpAllCtrl);
    card.appendChild(wpAllOpRow);

    card.appendChild(settingSwitch('同局域网自动同步歌单', '仅与已加入「设备信任圈」且开启自动同步的设备双向合并歌单与收藏', S.lanAutoSync === true, async value => {
      S.lanAutoSync = value; saveStore();
      if (value) await persistFavoritesToLibrary(false);
      window.lxMusic?.syncSetAuto?.(value).catch?.(() => {});
      notify(value ? '已开启同局域网歌单自动同步（仅限信任圈）' : '已关闭同局域网歌单自动同步');
    }));
    const disCount = dislikedSongsCount();
    card.appendChild(settingLinkRow(
      '清空「不感兴趣」屏蔽列表',
      disCount ? `已屏蔽 ${disCount} 首歌曲，点击恢复推荐` : '暂无屏蔽歌曲',
      disCount ? '清空' : '无',
      () => { if (disCount) { clearDislikedSongs(); renderGeneralSettings(); } }
    ));
    const blockedCount = (S.blockedArtists || []).length;
    card.appendChild(settingLinkRow(
      '屏蔽歌手管理',
      blockedCount ? `已屏蔽 ${blockedCount} 位歌手，点击管理或恢复` : '暂无屏蔽歌手',
      blockedCount ? '管理' : '无',
      () => { if (blockedCount) openBlockedArtistsModal(() => renderGeneralSettings()); }
    ));
    root.appendChild(card);

    root.appendChild(h('div', 'settings-title', '首页板块显示'));
    const homeSecCard = h('div', 'settings-card');
    HOME_CHIP_SPECS.forEach(([label, id]) => {
      const visible = !isHomeSectionHidden(id);
      homeSecCard.appendChild(settingSwitch(
        label,
        visible ? '在首页与快捷置顶栏显示此板块' : '已隐藏，开启后恢复显示',
        visible,
        val => {
          setHomeSectionVisible(id, val);
          renderGeneralSettings();
        }
      ));
    });
    root.appendChild(homeSecCard);
  }

  /* ---------------- PC Keyboard Shortcuts Management (#4) ---------------- */
  function normalizeShortcutString(raw) {
    return String(raw || '').trim().replace(/\s+/g, '');
  }
  function shortcutEventToCombo(event) {
    const key = String(event.key || '');
    if (['Control', 'Alt', 'Shift', 'Meta', 'OS'].includes(key)) return '';
    const parts = [];
    if (event.ctrlKey || event.metaKey) parts.push('Ctrl');
    if (event.altKey) parts.push('Alt');
    if (event.shiftKey) parts.push('Shift');
    let main = key;
    if (key === ' ') main = 'Space';
    else if (key === 'ArrowUp') main = 'Up';
    else if (key === 'ArrowDown') main = 'Down';
    else if (key === 'ArrowLeft') main = 'Left';
    else if (key === 'ArrowRight') main = 'Right';
    else if (key.length === 1) main = key.toUpperCase();
    parts.push(main);
    return parts.join('+');
  }
  function toElectronAccelerator(combo) {
    const s = normalizeShortcutString(combo);
    if (!s || s === 'Space' || s === 'F11') return '';
    if (!/(Ctrl|Alt|Shift|CommandOrControl)\+/i.test(s)) return '';
    return s.replace(/^Ctrl\+/i, 'CommandOrControl+').replace(/\+Ctrl\+/i, '+CommandOrControl+');
  }
  function syncGlobalShortcuts() {
    if (!window.desktopWindow || !window.desktopWindow.configureGlobalHotkeys) return;
    if (S.globalShortcutsEnabled === false) {
      window.desktopWindow.configureGlobalHotkeys([]).catch(() => {});
      return;
    }
    const map = Object.assign({}, DEFAULT_SHORTCUTS, S.shortcuts || {});
    const bindings = [];
    SHORTCUT_META.forEach(([action, , , allowGlobal]) => {
      if (!allowGlobal) return;
      const acc = toElectronAccelerator(map[action]);
      if (acc) bindings.push({ action, accelerator: acc });
    });
    window.desktopWindow.configureGlobalHotkeys(bindings).catch(() => {});
  }
  let mutedPrevVolume = 0.8;
  function dispatchShortcutAction(action) {
    if (action === 'toggle') togglePlayback();
    else if (action === 'prev') nextSong(-1);
    else if (action === 'next') nextSong(1);
    else if (action === 'volUp') { setVolume(Math.min(1, S.volume + 0.05), true); notify('音量 ' + Math.round(S.volume * 100) + '%'); }
    else if (action === 'volDown') { setVolume(Math.max(0, S.volume - 0.05), true); notify('音量 ' + Math.round(S.volume * 100) + '%'); }
    else if (action === 'mute') {
      if (S.volume > 0.001) { mutedPrevVolume = S.volume; setVolume(0, true); notify('已静音'); }
      else { setVolume(Math.max(0.1, mutedPrevVolume || 0.8), true); notify('已取消静音'); }
    }
    else if (action === 'like') { if (S.current) toggleFavorite(S.current); }
    else if (action === 'detail') { if (S.detailOpen) closeDetail(); else openDetail(); }
    else if (action === 'immersive') { if (S.detailOpen) setDetailImmersive(!document.body.classList.contains('detail-immersive')); }
    else if (action === 'search') openSearch();
    else if (action === 'desktopLyrics') applyDesktopLyrics(!S.desktopLyrics);
    else if (action === 'lockLyrics') {
      S.desktopLyricsLocked = !S.desktopLyricsLocked; saveStore();
      window.desktopWindow?.setDesktopLyricsLocked?.(S.desktopLyricsLocked);
      notify(S.desktopLyricsLocked ? '已锁定桌面歌词' : '已解锁桌面歌词');
    }
    else if (action === 'cycleMode') cycleMode();
  }
  let shortcutRecorderCleanup = null;
  function renderShortcutSettings() {
    if (deferPageRefresh()) return;
    if (shortcutRecorderCleanup) { shortcutRecorderCleanup(); shortcutRecorderCleanup = null; }
    setBodyMode('secondary');
    setHeader('快捷键', '自定义应用内与 Windows 全局快捷键', { back: goBack });
    const root = mainRoot();
    const map = Object.assign({}, DEFAULT_SHORTCUTS, S.shortcuts || {});
    S.shortcuts = map;

    root.appendChild(h('div', 'setting-title', '全局快捷键'));
    const topCard = h('div', 'settings-card');
    topCard.appendChild(settingSwitch(
      '启用 Windows 全局快捷键',
      '带 Ctrl / Alt / Shift 组合的播放控制键在软件后台或最小化时也可响应',
      S.globalShortcutsEnabled !== false,
      value => {
        S.globalShortcutsEnabled = value;
        saveStore();
        syncGlobalShortcuts();
        notify(value ? '已开启全局快捷键' : '已关闭全局快捷键（仅应用内生效）');
      }
    ));
    const resetAllRow = settingLinkRow('恢复全部默认快捷键', '重置所有快捷键为初始方案', '全部重置', () => {
      S.shortcuts = Object.assign({}, DEFAULT_SHORTCUTS);
      saveStore();
      syncGlobalShortcuts();
      renderShortcutSettings();
      notify('已恢复全部默认快捷键');
    });
    topCard.appendChild(resetAllRow);
    root.appendChild(topCard);

    root.appendChild(h('div', 'setting-title', '按键列表（点击按键录制，按 Esc 取消，Backspace 清除）'));
    const listCard = h('div', 'settings-card');
    let recordingAction = '';
    SHORTCUT_META.forEach(([action, label, desc]) => {
      const row = h('div', 'setting-row');
      const copy = h('div', 'copy');
      copy.append(h('strong', '', label), h('small', '', desc));
      const acts = h('div', 'shortcut-actions');
      const cap = h('button', 'shortcut-cap', map[action] || '未绑定');
      cap.type = 'button';
      const resetOne = h('button', 'pill-btn', '恢复');
      resetOne.type = 'button';
      resetOne.onclick = () => {
        S.shortcuts[action] = DEFAULT_SHORTCUTS[action];
        saveStore(); syncGlobalShortcuts(); renderShortcutSettings();
      };
      cap.onclick = () => {
        if (shortcutRecorderCleanup) { shortcutRecorderCleanup(); shortcutRecorderCleanup = null; }
        if (recordingAction === action) { recordingAction = ''; cap.classList.remove('recording'); cap.textContent = S.shortcuts[action] || '未绑定'; return; }
        recordingAction = action;
        cap.classList.add('recording');
        cap.textContent = '请按下按键…';
        const onKey = ev => {
          ev.preventDefault(); ev.stopPropagation();
          if (ev.key === 'Escape') { cleanup(); cap.textContent = S.shortcuts[action] || '未绑定'; return; }
          if (ev.key === 'Backspace' && !ev.ctrlKey && !ev.altKey && !ev.shiftKey) {
            S.shortcuts[action] = ''; saveStore(); syncGlobalShortcuts(); cleanup(); renderShortcutSettings(); return;
          }
          const combo = shortcutEventToCombo(ev);
          if (!combo) return;
          const dup = Object.keys(S.shortcuts).find(k => k !== action && S.shortcuts[k] === combo);
          if (dup) {
            const dupName = (SHORTCUT_META.find(m => m[0] === dup) || [])[1] || dup;
            notify(`快捷键 ${combo} 已被「${dupName}」占用`);
            return;
          }
          S.shortcuts[action] = combo;
          saveStore(); syncGlobalShortcuts(); cleanup(); renderShortcutSettings();
          notify(`已将「${label}」设为 ${combo}`);
        };
        const cleanup = () => {
          document.removeEventListener('keydown', onKey, true);
          recordingAction = '';
          cap.classList.remove('recording');
          shortcutRecorderCleanup = null;
        };
        shortcutRecorderCleanup = cleanup;
        document.addEventListener('keydown', onKey, true);
      };
      acts.append(cap, resetOne);
      row.append(copy, acts);
      listCard.appendChild(row);
    });
    root.appendChild(listCard);
  }

  let updateModalEl = null;
  let updateChecking = false;
  function closeUpdateModal() {
    if (updateModalEl) {
      const target = updateModalEl;
      updateModalEl = null;
      closeModal(target);
    }
  }
  function formatUpdateMb(bytes) {
    const n = Number(bytes) || 0;
    return n > 0 ? (n / 1048576).toFixed(1) + ' MB' : '';
  }
  function showUpdateModal(options) {
    closeUpdateModal();
    const backdrop = modal(null);
    const box = h('div', 'modal glass update-modal');
    const title = h('h2', '', options.title || '版本更新');
    const sub = h('p', 'muted update-modal-sub', options.subtitle || '');
    box.append(title);
    if (options.subtitle) box.append(sub);
    if (options.body) {
      const notes = h('div', 'update-modal-notes', options.body);
      box.append(notes);
    }
    const progressWrap = h('div', 'update-modal-progress hidden');
    const progressBar = h('div', 'update-modal-bar');
    const progressFill = h('div', 'update-modal-fill');
    progressBar.appendChild(progressFill);
    const progressText = h('div', 'update-modal-progress-text', '');
    progressWrap.append(progressBar, progressText);
    box.append(progressWrap);

    const actions = h('div', 'modal-actions');
    const secondaryBtn = h('button', 'pill-btn', options.secondaryLabel || '关闭');
    secondaryBtn.type = 'button';
    secondaryBtn.onclick = () => {
      if (options.onSecondary) options.onSecondary();
      else closeUpdateModal();
    };
    actions.appendChild(secondaryBtn);

    let primaryBtn = null;
    if (options.primaryLabel) {
      primaryBtn = h('button', 'pill-btn accent', options.primaryLabel);
      primaryBtn.type = 'button';
      primaryBtn.onclick = () => {
        if (options.onPrimary) {
          options.onPrimary({ primaryBtn, secondaryBtn, progressWrap, progressFill, progressText });
        }
      };
      actions.appendChild(primaryBtn);
    }
    box.append(actions);
    backdrop.appendChild(box);
    updateModalEl = backdrop;
    return { backdrop, primaryBtn, secondaryBtn, progressWrap, progressFill, progressText };
  }

  async function checkAppUpdate(silent = false, triggerBtn = null) {
    if (updateChecking || !window.lxMusic || typeof window.lxMusic.checkUpdate !== 'function') return;
    updateChecking = true;
    const origText = triggerBtn ? triggerBtn.textContent : '';
    if (triggerBtn) { triggerBtn.disabled = true; triggerBtn.textContent = '检测中…'; }
    try {
      const info = await window.lxMusic.checkUpdate();
      if (!info || !info.ok) throw new Error('更新接口返回异常');
      if (!info.hasUpdate) {
        if (!silent) {
          showUpdateModal({
            title: '已是最新版本',
            subtitle: `当前版本 v${info.currentVersion} 已是最新，无需更新。`,
            secondaryLabel: '知道了',
          });
        }
        return;
      }
      const sizeStr = info.asset && info.asset.size ? ` · ${formatUpdateMb(info.asset.size)}` : '';
      const dateStr = info.publishedAt ? ` · ${String(info.publishedAt).slice(0, 10)}` : '';
      showUpdateModal({
        title: info.isHotfix ? `发现热修更新 v${info.latestVersion}` : `发现新版本 v${info.latestVersion}`,
        subtitle: info.isHotfix
          ? `v${info.latestVersion} 热修补丁${sizeStr}${dateStr}`
          : `v${info.currentVersion} → v${info.latestVersion}${sizeStr}${dateStr}`,
        body: info.notes || '包含最新功能优化与问题修复，支持在线下载并直接覆盖安装升级。',
        secondaryLabel: '稍后再说',
        primaryLabel: info.asset ? '立即更新并覆盖安装' : '前往发布页',
        onPrimary: async (ui) => {
          if (!info.asset) {
            if (window.desktopWindow && window.desktopWindow.openUpdatePage) window.desktopWindow.openUpdatePage(info.releaseUrl);
            closeUpdateModal();
            return;
          }
          let unsub = null;
          if (updateModalEl) updateModalEl.dataset.busy = '1';
          ui.primaryBtn.disabled = true;
          ui.primaryBtn.textContent = '正在下载…';
          ui.secondaryBtn.textContent = '取消下载';
          ui.secondaryBtn.onclick = async () => {
            try { await window.lxMusic.cancelUpdate(); } catch (_) {}
            if (unsub) unsub();
            closeUpdateModal();
          };
          ui.progressWrap.classList.remove('hidden');
          ui.progressFill.style.width = '4%';
          ui.progressText.textContent = '正在连接高速镜像通道…';
          unsub = window.lxMusic.onUpdateProgress((p) => {
            const pct = Math.max(0, Math.min(100, Number(p.percent) || 0));
            ui.progressFill.style.width = `${pct}%`;
            if (p.stage === 'installing') {
              ui.progressText.textContent = '下载完成，正在覆盖安装并自动重启…';
              ui.primaryBtn.textContent = '正在安装…';
              ui.secondaryBtn.disabled = true;
            } else {
              const recv = formatUpdateMb(p.received);
              const tot = formatUpdateMb(p.total);
              const mirrorTag = p.mirror ? `[${p.mirror}] ` : '';
              ui.progressText.textContent = `${mirrorTag}已下载 ${pct}%${tot ? `（${recv} / ${tot}）` : ''}`;
            }
          });
          try {
            await window.lxMusic.startUpdate(info.asset);
          } catch (err) {
            if (unsub) unsub();
            if (updateModalEl) delete updateModalEl.dataset.busy;
            ui.primaryBtn.disabled = false;
            ui.primaryBtn.textContent = '重试更新';
            ui.secondaryBtn.textContent = '关闭';
            ui.secondaryBtn.onclick = closeUpdateModal;
            ui.progressText.textContent = (err && err.message) ? err.message : '更新下载失败，请稍后重试';
          }
        },
      });
    } catch (err) {
      if (!silent) {
        showUpdateModal({
          title: '检查更新失败',
          subtitle: (err && err.message) ? `无法获取最新版本信息（${err.message}）` : '无法连接更新服务器，请检查网络后重试。',
          secondaryLabel: '关闭',
          primaryLabel: '重试',
          onPrimary: () => { closeUpdateModal(); checkAppUpdate(false, triggerBtn); },
        });
      }
    } finally {
      updateChecking = false;
      if (triggerBtn) { triggerBtn.disabled = false; triggerBtn.textContent = origText || '检查'; }
    }
  }
  setTimeout(() => { checkAppUpdate(true).catch(() => {}); }, 5500);

  function hsvToHex(h, s, v) {
    const c = v * s;
    const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
    const m = v - c;
    let r = 0, g = 0, b = 0;
    if (h < 60) { r = c; g = x; }
    else if (h < 120) { r = x; g = c; }
    else if (h < 180) { g = c; b = x; }
    else if (h < 240) { g = x; b = c; }
    else if (h < 300) { r = x; b = c; }
    else { r = c; b = x; }
    const toHex = n => Math.max(0, Math.min(255, Math.round((n + m) * 255))).toString(16).padStart(2, '0');
    return '#' + toHex(r) + toHex(g) + toHex(b);
  }
  function hexToHsvColor(hex) {
    const clean = normalizeHexColor(hex, '#7dd3fc').slice(1);
    const r = parseInt(clean.slice(0, 2), 16) / 255;
    const g = parseInt(clean.slice(2, 4), 16) / 255;
    const b = parseInt(clean.slice(4, 6), 16) / 255;
    const max = Math.max(r, g, b), min = Math.min(r, g, b), d = max - min;
    let h = 0;
    if (d > 1e-6) {
      if (max === r) h = 60 * (((g - b) / d) % 6);
      else if (max === g) h = 60 * (((b - r) / d) + 2);
      else h = 60 * (((r - g) / d) + 4);
      if (h < 0) h += 360;
    }
    return { h, s: max > 1e-6 ? d / max : 0, v: max };
  }
  const GLASS_COLOR_SWATCHES = ['#7dd3fc', '#38bdf8', '#a5b4fc', '#c084fc', '#f472b6', '#fb7185', '#fb923c', '#facc15', '#4ade80', '#2dd4bf', '#ffffff', '#1e293b'];
  function openGlassColorPicker(title, initialHex, onSelect) {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', title || '选择颜色'));
    let hsv = hexToHsvColor(initialHex);
    const svWrap = h('div', 'cp-sv-wrap');
    const canvas = document.createElement('canvas');
    canvas.width = 320; canvas.height = 188;
    const cursor = h('div', 'cp-cursor');
    svWrap.append(canvas, cursor);
    const hueWrap = h('div', 'cp-hue-wrap');
    const hueInput = h('input', 'cp-hue');
    hueInput.type = 'range'; hueInput.min = '0'; hueInput.max = '359'; hueInput.step = '1';
    hueInput.value = String(Math.round(hsv.h));
    hueWrap.appendChild(hueInput);
    const swatches = h('div', 'cp-swatches');
    const hexRow = h('div', 'cp-hex-row');
    const preview = h('div', 'cp-preview');
    const hexInput = h('input'); hexInput.type = 'text'; hexInput.maxLength = 7; hexInput.spellcheck = false;
    hexRow.append(preview, hexInput);

    const drawSv = () => {
      const ctx = canvas.getContext('2d');
      const w = canvas.width, ht = canvas.height;
      ctx.fillStyle = hsvToHex(hsv.h, 1, 1);
      ctx.fillRect(0, 0, w, ht);
      const wg = ctx.createLinearGradient(0, 0, w, 0);
      wg.addColorStop(0, '#ffffff'); wg.addColorStop(1, 'rgba(255,255,255,0)');
      ctx.fillStyle = wg; ctx.fillRect(0, 0, w, ht);
      const bg = ctx.createLinearGradient(0, 0, 0, ht);
      bg.addColorStop(0, 'rgba(0,0,0,0)'); bg.addColorStop(1, '#000000');
      ctx.fillStyle = bg; ctx.fillRect(0, 0, w, ht);
    };
    const syncUi = (emit) => {
      const hex = hsvToHex(hsv.h, hsv.s, hsv.v);
      drawSv();
      cursor.style.left = (hsv.s * 100).toFixed(2) + '%';
      cursor.style.top = ((1 - hsv.v) * 100).toFixed(2) + '%';
      preview.style.background = hex;
      hexInput.value = hex.toUpperCase();
      hueInput.value = String(Math.round(hsv.h));
      swatches.querySelectorAll('.cp-swatch').forEach(sw => sw.classList.toggle('active', sw.dataset.hex === hex.toLowerCase()));
      if (emit && onSelect) onSelect(hex);
    };
    const pickFromPointer = ev => {
      const r = svWrap.getBoundingClientRect();
      hsv.s = Math.max(0, Math.min(1, (ev.clientX - r.left) / Math.max(1, r.width)));
      hsv.v = Math.max(0, Math.min(1, 1 - (ev.clientY - r.top) / Math.max(1, r.height)));
      syncUi(true);
    };
    svWrap.onpointerdown = ev => {
      svWrap.setPointerCapture?.(ev.pointerId);
      pickFromPointer(ev);
      const onMove = e => pickFromPointer(e);
      const onUp = () => { svWrap.removeEventListener('pointermove', onMove); svWrap.removeEventListener('pointerup', onUp); };
      svWrap.addEventListener('pointermove', onMove);
      svWrap.addEventListener('pointerup', onUp);
    };
    hueInput.oninput = () => { hsv.h = Number(hueInput.value) || 0; syncUi(true); };
    hexInput.onchange = () => {
      const clean = hexInput.value.trim();
      if (/^#?[0-9a-f]{6}$/i.test(clean)) {
        hsv = hexToHsvColor(clean.startsWith('#') ? clean : '#' + clean);
        syncUi(true);
      } else {
        syncUi(false);
      }
    };
    GLASS_COLOR_SWATCHES.forEach(hex => {
      const btn = h('button', 'cp-swatch');
      btn.type = 'button'; btn.dataset.hex = hex; btn.style.background = hex;
      btn.setAttribute('aria-label', hex);
      btn.onclick = () => { hsv = hexToHsvColor(hex); syncUi(true); };
      swatches.appendChild(btn);
    });
    const actions = h('div', 'modal-actions');
    const done = h('button', 'pill-btn accent', '完成'); done.type = 'button';
    done.onclick = () => { saveStore(); closeModal(backdrop); };
    actions.appendChild(done);
    box.append(svWrap, hueWrap, swatches, hexRow, actions);
    backdrop.appendChild(box);
    syncUi(false);
  }
  function lyricColorRow(title, detail, kind, modeKey, colorKey, color2Key) {
    const row = h('div', 'setting-row lyric-color-row');
    const copy = h('div', 'copy');
    copy.appendChild(h('strong', '', title));
    if (detail) copy.appendChild(h('small', '', detail));
    const controls = h('div', 'lyric-color-controls');
    const swatch = h('span', 'lyric-color-swatch');
    swatch.dataset.preview = kind;
    controls.appendChild(swatch);
    const mode = S[modeKey];
    if (mode === 'custom-solid' || mode === 'custom-gradient') {
      const makeChip = (label, key, fallback) => {
        const cur = normalizeHexColor(S[key], fallback);
        const btn = h('button', 'color-chip-btn');
        btn.type = 'button';
        const dot = h('span', 'color-chip-dot'); dot.style.background = cur;
        const txt = h('span', '', cur.toUpperCase());
        btn.append(dot, txt);
        btn.onclick = () => openGlassColorPicker(title + ' · ' + label, S[key] || fallback, nextHex => {
          S[key] = nextHex;
          dot.style.background = nextHex;
          txt.textContent = nextHex.toUpperCase();
          applyLyricTheme();
        });
        return btn;
      };
      controls.appendChild(makeChip('主色', colorKey, '#7dd3fc'));
      if (mode === 'custom-gradient') {
        controls.appendChild(makeChip('辅色', color2Key, '#a5b4fc'));
      }
    } else {
      const second = h('span', 'lyric-color-swatch secondary');
      second.dataset.preview = kind;
      controls.appendChild(second);
    }
    row.append(copy, controls);
    return row;
  }
  function lyricOffsetRow() {
    const row = h('div', 'setting-row');
    const copy = h('div', 'copy');
    copy.appendChild(h('strong', '', '歌词时间偏移'));
    copy.appendChild(h('small', '', '正值提前显示，负值延后显示'));
    const controls = h('div', 'offset-row');
    const input = h('input'); input.type = 'number'; input.min = '-10000'; input.max = '10000'; input.step = '50'; input.value = String(S.lyricOffset);
    const range = h('input'); range.type = 'range'; range.min = '-10000'; range.max = '10000'; range.step = '50'; range.value = String(S.lyricOffset);
    let reset = null;
    const apply = (value, commit) => {
      const snapped = Math.round((Number(value) || 0) / 50) * 50;
      S.lyricOffset = Math.max(-10000, Math.min(10000, snapped));
      input.value = String(S.lyricOffset);
      if (commit) range.value = String(S.lyricOffset);
      if (reset) reset.classList.toggle('modified', S.lyricOffset !== 0);
      if (commit) saveStore(); else scheduleSaveStore();
      syncLyric(true); pushDesktopLyrics(true); pushStageMetadata();
    };
    reset = makeSliderResetBtn('歌词时间偏移', () => apply(0, true), S.lyricOffset !== 0);
    input.onchange = () => apply(input.value, true);
    range.oninput = () => apply(range.value, false);
    range.onchange = () => apply(range.value, true);
    controls.append(input, range, reset);
    row.append(copy, controls);
    return row;
  }
  function lyricPreviewCard() {
    const card = h('div', 'lyric-settings-preview glass');
    const head = h('div', 'preview-head');
    head.appendChild(h('span', '', '实时预览'));
    head.appendChild(h('span', 'preview-note', '颜色会同步到详情页光效与桌面歌词'));
    card.appendChild(head);
    const detail = h('div', 'preview-row');
    detail.appendChild(h('span', 'preview-label', '详情页'));
    const detailLine = h('div', 'preview-line preview-detail-line');
    detailLine.appendChild(h('span', 'preview-main', '走进一层更深的蓝'));
    detailLine.appendChild(h('span', 'preview-sub', 'Into a deeper blue'));
    detail.appendChild(detailLine);
    const desktop = h('div', 'preview-row');
    desktop.appendChild(h('span', 'preview-label', '桌面歌词'));
    const desktopLine = h('div', 'preview-line preview-desktop-line');
    desktopLine.appendChild(h('span', 'preview-main', '夢ならばどれほどよかったでしょう'));
    if (S.desktopLyricShowTranslation !== false) {
      desktopLine.appendChild(h('span', 'preview-sub', '如果这一切都是梦境该有多好'));
    }
    if (S.desktopLyricShowRomaji !== false) {
      desktopLine.appendChild(h('span', 'preview-sub', 'yu me na ra ba do re ho do yo ka tta de sho u'));
    }
    desktop.appendChild(desktopLine);
    card.append(detail, desktop);
    updateLyricPreview(card);
    return card;
  }
  function renderLyricsSettings() {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    setHeader('歌词设置', '详情页歌词与桌面歌词', { back: goBack });
    const root = mainRoot();
    root.appendChild(lyricPreviewCard());

    root.appendChild(h('div', 'setting-title', '播放详情页歌词'));
    const detailCard = h('div', 'settings-card');
    detailCard.appendChild(settingSelect('颜色来源', '封面取色或自定义；渐变会作用于详情页光效', LYRIC_COLOR_MODES, S.lyricColorMode, value => {
      S.lyricColorMode = value; saveStore(); applyLyricTheme(); renderLyricsSettings();
    }));
    detailCard.appendChild(lyricColorRow('详情页颜色', '封面主色 / 辅色或自定义颜色', 'detail', 'lyricColorMode', 'lyricColor', 'lyricColor2'));
    const detailSizeRow = h('div', 'setting-row');
    const detailSizeCopy = h('div', 'copy');
    detailSizeCopy.appendChild(h('strong', '', '歌词字体大小'));
    detailSizeCopy.appendChild(h('small', '', '播放页歌词字号，支持调小至 55%–150%'));
    const detailSizeControls = h('div', 'lyric-size-controls');
    const detailSizeRange = h('input'); detailSizeRange.type = 'range'; detailSizeRange.min = '55'; detailSizeRange.max = '150'; detailSizeRange.step = '1'; detailSizeRange.value = String(Math.round((Number(S.lyricFontSize) || 1) * 100));
    const detailSizeValue = h('span', 'value', Math.round((Number(S.lyricFontSize) || 1) * 100) + '%');
    const detailSizeReset = makeSliderResetBtn('歌词字体大小', () => {
      S.lyricFontSize = defaults.lyricFontSize;
      const pct = Math.round(defaults.lyricFontSize * 100);
      detailSizeRange.value = String(pct);
      detailSizeValue.textContent = pct + '%';
      detailSizeReset.classList.remove('modified');
      saveStore(); renderDetailLyrics(); syncLyric(true); pushStageMetadata();
    }, Math.abs((Number(S.lyricFontSize) || 1) - defaults.lyricFontSize) > 0.005);
    detailSizeRange.oninput = () => {
      const pct = Math.max(55, Math.min(150, Math.round(Number(detailSizeRange.value) || 100)));
      S.lyricFontSize = pct / 100;
      detailSizeValue.textContent = pct + '%';
      detailSizeReset.classList.toggle('modified', Math.abs(S.lyricFontSize - defaults.lyricFontSize) > 0.005);
      scheduleSaveStore(); renderDetailLyrics(); syncLyric(true); scheduleStageMetadataPush();
    };
    detailSizeRange.onchange = () => { saveStore(); pushStageMetadata(); };
    detailSizeControls.append(detailSizeRange, detailSizeValue, detailSizeReset);
    detailSizeRow.append(detailSizeCopy, detailSizeControls);
    detailCard.appendChild(detailSizeRow);

    const spacingRow = h('div', 'setting-row');
    const spacingCopy = h('div', 'copy');
    spacingCopy.append(h('strong', '', '歌词行间距'), h('small', '', '英文与大字号下加大行距更舒展（85%–180%，默认 120%）'));
    const spacingControls = h('div', 'lyric-size-controls');
    const spacingRange = h('input'); spacingRange.type = 'range'; spacingRange.min = '85'; spacingRange.max = '180'; spacingRange.step = '1'; spacingRange.value = String(Math.round((Number(S.lyricLineSpacing) || 1.2) * 100));
    const spacingValue = h('span', 'value', Math.round((Number(S.lyricLineSpacing) || 1.2) * 100) + '%');
    const spacingReset = makeSliderResetBtn('歌词行间距', () => {
      S.lyricLineSpacing = defaults.lyricLineSpacing;
      const pct = Math.round(defaults.lyricLineSpacing * 100);
      spacingRange.value = String(pct);
      spacingValue.textContent = pct + '%';
      spacingReset.classList.remove('modified');
      saveStore(); pushStageMetadata();
    }, Math.abs((Number(S.lyricLineSpacing) || 1.2) - defaults.lyricLineSpacing) > 0.005);
    spacingRange.oninput = () => {
      const pct = Math.max(85, Math.min(180, Math.round(Number(spacingRange.value) || 120)));
      S.lyricLineSpacing = pct / 100;
      spacingValue.textContent = pct + '%';
      spacingReset.classList.toggle('modified', Math.abs(S.lyricLineSpacing - defaults.lyricLineSpacing) > 0.005);
      scheduleSaveStore(); scheduleStageMetadataPush();
    };
    spacingRange.onchange = () => { saveStore(); pushStageMetadata(); };
    spacingControls.append(spacingRange, spacingValue, spacingReset);
    spacingRow.append(spacingCopy, spacingControls);
    detailCard.appendChild(spacingRow);

    const maxLinesRow = h('div', 'setting-row');
    maxLinesRow.style.flexWrap = 'wrap';
    const maxLinesCopy = h('div', 'copy');
    maxLinesCopy.append(h('strong', '', '同时显示行数'), h('small', '', '默认铺满屏幕，也可固定单行或 3 / 5 / 7 / 9 行聚焦显示'));
    const maxLinesChips = h('div', 'lyric-lines-wrap');
    [[0, '铺满屏幕'], [1, '1 行'], [3, '3 行'], [5, '5 行'], [7, '7 行'], [9, '9 行']].forEach(([cnt, label]) => {
      const chip = h('button', 'lyric-line-chip' + (S.lyricMaxLines === cnt ? ' active' : ''), label);
      chip.type = 'button';
      chip.onclick = () => {
        S.lyricMaxLines = cnt;
        saveStore(); pushStageMetadata();
        maxLinesChips.querySelectorAll('.lyric-line-chip').forEach((n, i) => n.classList.toggle('active', [0,1,3,5,7,9][i] === cnt));
      };
      maxLinesChips.appendChild(chip);
    });
    maxLinesRow.append(maxLinesCopy, maxLinesChips);
    detailCard.appendChild(maxLinesRow);

    detailCard.appendChild(settingSwitch('显示翻译', '自动跨平台补齐外语歌曲中文翻译歌词', S.lyricShowTranslation, value => {
      S.lyricShowTranslation = value; S.desktopLyricShowTranslation = value; saveStore(); renderDetailLyrics(); syncLyric(true); pushStageMetadata(); pushDesktopLyrics(true);
      if (value && S.current && !S.lyrics.some(l => l.translation)) loadLyrics(S.current, S.resolveToken, true);
    }));
    detailCard.appendChild(settingSwitch('显示音译 / 罗马音', '日韩及粤语等歌曲存在官方音译 / 罗马音时同步显示', S.lyricShowRomaji, value => {
      S.lyricShowRomaji = value; S.desktopLyricShowRomaji = value; saveStore(); renderDetailLyrics(); syncLyric(true); pushStageMetadata(); pushDesktopLyrics(true);
      if (value && S.current && !S.lyrics.some(l => l.romaji)) loadLyrics(S.current, S.resolveToken, true);
    }));
    root.appendChild(detailCard);

    const desktopTitle = h('div', 'setting-title', '桌面歌词');
    desktopTitle.id = 'settings-desktop-lyrics-section';
    root.appendChild(desktopTitle);
    const desktopCard = h('div', 'settings-card');
    desktopCard.id = 'settings-desktop-lyrics-card';
    desktopCard.appendChild(settingSwitch('显示桌面歌词', '在 Windows 桌面显示当前歌词', S.desktopLyrics, value => applyDesktopLyrics(value)));
    desktopCard.appendChild(settingSwitch('桌面歌词显示翻译', '当前歌曲有翻译歌词时单独占用一行显示', S.desktopLyricShowTranslation !== false, value => {
      S.desktopLyricShowTranslation = value; saveStore(); pushDesktopLyrics(true); renderLyricsSettings();
    }));
    desktopCard.appendChild(settingSwitch('桌面歌词显示音译 / 罗马音', '当前歌曲有音译 / 罗马音时单独占用一行显示', S.desktopLyricShowRomaji !== false, value => {
      S.desktopLyricShowRomaji = value; saveStore(); pushDesktopLyrics(true); renderLyricsSettings();
    }));
    desktopCard.appendChild(settingSelect('歌词行数', '当前行 + 翻译/音译行 + 上下文行', [[1, '1 行'], [2, '2 行'], [3, '3 行'], [5, '5 行']], S.desktopLyricLines, value => {
      S.desktopLyricLines = Number(value); saveStore(); pushDesktopLyrics(true);
    }));
    const sizeRow = h('div', 'setting-row');
    const sizeCopy = h('div', 'copy');
    sizeCopy.appendChild(h('strong', '', '字体大小'));
    sizeCopy.appendChild(h('small', '', '桌面歌词字号，72%–155%'));
    const sizeControls = h('div', 'lyric-size-controls');
    const sizeRange = h('input'); sizeRange.type = 'range'; sizeRange.min = '72'; sizeRange.max = '155'; sizeRange.step = '1'; sizeRange.value = String(Math.round(S.desktopLyricSize * 100));
    const sizeValue = h('span', 'value', Math.round(S.desktopLyricSize * 100) + '%');
    const sizeReset = makeSliderResetBtn('桌面歌词字号', () => {
      S.desktopLyricSize = defaults.desktopLyricSize;
      const pct = Math.round(defaults.desktopLyricSize * 100);
      sizeRange.value = String(pct);
      sizeValue.textContent = pct + '%';
      sizeReset.classList.remove('modified');
      saveStore(); pushDesktopLyrics(true);
    }, Math.abs(S.desktopLyricSize - defaults.desktopLyricSize) > 0.005);
    sizeRange.oninput = () => {
      const pct = Math.max(72, Math.min(155, Math.round(Number(sizeRange.value) || 100)));
      S.desktopLyricSize = pct / 100;
      sizeValue.textContent = pct + '%';
      sizeReset.classList.toggle('modified', Math.abs(S.desktopLyricSize - defaults.desktopLyricSize) > 0.005);
      scheduleSaveStore(); pushDesktopLyrics(true);
    };
    sizeRange.onchange = () => { saveStore(); pushDesktopLyrics(true); };
    sizeControls.append(sizeRange, sizeValue, sizeReset);
    sizeRow.append(sizeCopy, sizeControls);
    desktopCard.appendChild(sizeRow);
    desktopCard.appendChild(settingSelect('颜色来源', '封面取色或自定义；纯色/渐变', LYRIC_COLOR_MODES, S.desktopLyricColorMode, value => {
      S.desktopLyricColorMode = value; saveStore(); applyLyricTheme(); renderLyricsSettings();
    }));
    desktopCard.appendChild(lyricColorRow('桌面歌词颜色', '封面主色 / 辅色或自定义颜色', 'desktop', 'desktopLyricColorMode', 'desktopLyricColor', 'desktopLyricColor2'));
    root.appendChild(desktopCard);

    root.appendChild(h('div', 'setting-title', '时间'));
    const offsetCard = h('div', 'settings-card');
    offsetCard.appendChild(lyricOffsetRow());
    root.appendChild(offsetCard);
  }

  /* ---------------- sources / downloads / local ---------------- */
  function renderSources() {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    setHeader('音源', (S.sources.length + ' 个音源'), { back: goBack });
    const root = mainRoot();
    const actions = h('div', 'page-head-actions');
    const fileBtn = h('button', 'pill-btn accent', '批量导入音源');
    fileBtn.onclick = async () => {
      try {
        fileBtn.disabled = true;
        const result = await window.lxMusic.importSourceFile();
        if (!result) return;
        await refreshSources();
        const summary = `已导入 ${result.imported} 个音源，跳过 ${result.skipped} 个重复，${result.failed.length} 个失败`;
        notify(summary, 5000);
        if (result.failed.length) {
          const backdrop = modal(null), box = h('div', 'modal glass');
          const details = h('p', '', result.failed.map(item => item.file + '：' + item.message).join('\n'));
          details.style.cssText = 'white-space:pre-wrap;max-height:45vh;overflow:auto;overflow-wrap:anywhere';
          const done = h('button', 'pill-btn accent', '完成'); done.onclick = () => closeModal(backdrop);
          box.append(h('h2', '', '音源导入结果'), h('p', 'muted', summary), details, done);
          backdrop.appendChild(box);
        }
      }
      catch (error) { notify('导入失败：' + error.message); }
      finally { fileBtn.disabled = false; }
    };
    const pasteBtn = h('button', 'pill-btn', '粘贴脚本');
    pasteBtn.onclick = openSourcePaste;
    actions.append(fileBtn, pasteBtn, h('div', 'spacer'));
    root.appendChild(actions);
    const card = h('div', 'settings-card');
    (S.sources || []).forEach(source => {
      const row = h('div', 'setting-row');
      const radio = h('input'); radio.type = 'radio'; radio.name = 'lxsource'; radio.checked = source.id === S.activeSourceId;
      radio.onchange = async () => {
        try { await window.lxMusic.activateSource(source.id); S.activeSourceId = source.id; notify('已启用「' + source.name + '」'); }
        catch (error) { notify('启用失败：' + error.message); }
        refreshSources();
      };
      const copy = h('div', 'copy'); copy.appendChild(h('strong', '', source.name)); copy.appendChild(h('small', '', source.version || source.author || (source.id === S.activeSourceId ? '当前使用' : '自定义音源')));
      const del = h('button', 'plain-btn', '删除');
      del.onclick = async () => {
        if (!confirm('移除音源「' + source.name + '」？')) return;
        try { await window.lxMusic.removeSource(source.id); await refreshSources(); }
        catch (error) { notify('移除失败：' + error.message); }
      };
      row.append(radio, copy, del);
      card.appendChild(row);
    });
    if (!S.sources.length) card.appendChild(h('div', 'empty-hint', S.sourcesLoading ? '正在载入…' : '还没有音源'));
    root.appendChild(card);
    root.appendChild(h('div', 'empty-hint', '播放使用你启用的音源；某个音源失败会自动尝试后续可用源。'));
  }
  function openSourcePaste() {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '粘贴 LX 音源脚本'));
    box.appendChild(h('p', 'muted', '粘贴完整 JS 脚本，保存后会出现在音源列表。'));
    const input = h('textarea'); input.placeholder = '/* LX 音源脚本 */';
    const actions = h('div', 'modal-actions');
    const cancel = h('button', 'pill-btn', '取消'); cancel.onclick = () => closeModal(backdrop);
    const confirm = h('button', 'pill-btn accent', '保存');
    confirm.onclick = async () => {
      if (!input.value.trim()) return notify('请粘贴脚本');
      try { await window.lxMusic.importSource(input.value); closeModal(backdrop); await refreshSources(); notify('音源已添加'); }
      catch (error) { notify('添加失败：' + error.message); }
    };
    actions.append(cancel, confirm); box.append(input, actions); backdrop.appendChild(box);
  }
  function formatDownloadSpeed(bps) {
    const rate = Number(bps) || 0;
    if (rate <= 0) return '';
    if (rate >= 1048576) return (rate / 1048576).toFixed(1) + ' MB/s';
    return Math.max(1, Math.round(rate / 1024)) + ' KB/s';
  }
  function formatDownloadSize(bytes) {
    return (Math.max(0, Number(bytes) || 0) / 1048576).toFixed(1) + ' MB';
  }
  function downloadSummaryDetail() {
    const list = Array.isArray(S.downloads) ? S.downloads : [];
    const active = list.filter(j => j && j.state === 'downloading').length;
    const queued = list.filter(j => j && j.state === 'queued').length;
    const paused = list.filter(j => j && (j.state === 'paused' || j.state === 'interrupted')).length;
    const done = list.filter(j => j && j.state === 'complete').length;
    if (active > 0 || queued > 0) {
      const totalSpeed = list.reduce((sum, j) => sum + (j && j.state === 'downloading' ? (Number(j.speedBytesPerSec) || 0) : 0), 0);
      const spd = formatDownloadSpeed(totalSpeed);
      return `下载中 ${active} 首${queued > 0 ? ` · 排队 ${queued} 首` : ''}${spd ? ' · ' + spd : ''}`;
    }
    if (paused > 0) return `已暂停 ${paused} 首 · ${done} 首已完成`;
    return `${done} 首已完成`;
  }
  function formatDownloadStatusText(job) {
    const artist = job.artist ? (job.artist + ' · ') : '';
    const percent = job.total ? Math.min(100, Math.round(job.received / job.total * 100)) : 0;
    if (job.state === 'complete') return artist + '已完成';
    if (job.state === 'downloading') {
      const spd = formatDownloadSpeed(job.speedBytesPerSec);
      const sizePart = job.total > 0 ? `${formatDownloadSize(job.received)} / ${formatDownloadSize(job.total)} (${percent}%)` : formatDownloadSize(job.received);
      return artist + '下载中 · ' + sizePart + (spd ? ' · ' + spd : '');
    }
    if (job.state === 'queued') return artist + '排队等待中';
    if (job.state === 'paused' || job.state === 'interrupted') {
      return artist + (job.received > 0 ? `已暂停 · ${formatDownloadSize(job.received)}${job.total > 0 ? ' / ' + formatDownloadSize(job.total) + ' (' + percent + '%)' : ''}` : (job.error || '已暂停 · 点击继续'));
    }
    if (job.state === 'cancelled') return artist + '已取消';
    return artist + (job.error || '下载失败');
  }
  function openDeleteDownloadsModal(targetJobs) {
    const list = Array.isArray(targetJobs) ? targetJobs.filter(Boolean) : [];
    if (!list.length) return;
    let deleteFile = false;
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', list.length > 1 ? '批量删除下载' : '删除下载任务'));
    box.appendChild(h('p', 'muted', list.length > 1
      ? `确认删除已选的 ${list.length} 项下载任务吗？`
      : `确认删除「${list[0].name || '未知歌曲'}」吗？`));
    const optRow = h('div', 'dl-delete-opt');
    const chk = h('span', 'box', '✓');
    const copy = h('div', 'copy');
    copy.appendChild(h('strong', '', '同时删除本地音频源文件'));
    copy.appendChild(h('small', '', '勾选后一并清理本地音频文件；不勾选仅移除下载记录'));
    optRow.append(chk, copy);
    const actions = h('div', 'modal-actions');
    const cancelBtn = h('button', 'pill-btn', '取消');
    cancelBtn.type = 'button';
    cancelBtn.onclick = () => closeModal(backdrop);
    const confirmBtn = h('button', 'pill-btn', '仅移除记录');
    confirmBtn.type = 'button';
    confirmBtn.style.background = 'rgba(255, 92, 108, 0.88)';
    confirmBtn.style.color = '#ffffff';
    optRow.onclick = () => {
      deleteFile = !deleteFile;
      chk.classList.toggle('checked', deleteFile);
      confirmBtn.textContent = deleteFile ? '删除记录与源文件' : '仅移除记录';
    };
    confirmBtn.onclick = async () => {
      const ids = list.map(j => String(j.id));
      closeModal(backdrop);
      try {
        // 若正在播放待删除的本地源文件，先释放 <audio> 文件句柄，避免 Windows 文件锁导致删不掉
        if (deleteFile) {
          const targetPaths = new Set(list.map(j => String(j?.filePath || '').toLowerCase()).filter(Boolean));
          const curPath = String(S.current?.filePath || S.current?.path || '').toLowerCase();
          const playingSrc = String(audio?.currentSrc || audio?.src || '').toLowerCase();
          const playingTarget = (curPath && targetPaths.has(curPath))
            || list.some(j => j?.filePath && playingSrc.includes(encodeURIComponent(String(j.filePath).split(/[\\/]/).pop() || '').toLowerCase()));
          if (playingTarget || (S.current?.provider === 'local' && targetPaths.size > 0)) {
            try { audio.pause(); audio.removeAttribute('src'); audio.load(); } catch (_) {}
            try { if (audioB) { audioB.pause(); audioB.removeAttribute('src'); audioB.load(); } } catch (_) {}
            S.playing = false;
            await new Promise(resolve => setTimeout(resolve, 140));
          }
        }
        const res = window.lxMusic.removeDownloadsBatch
          ? await window.lxMusic.removeDownloadsBatch(ids, { deleteFile })
          : await Promise.all(ids.map(id => window.lxMusic.removeDownload(id, { deleteFile })));
        const failedPaths = Array.isArray(res?.failedPaths) ? res.failedPaths : [];
        const deletedPaths = Array.isArray(res?.deletedPaths) ? res.deletedPaths : [];
        if (S.downloadSelectedIds instanceof Set) {
          ids.forEach(id => S.downloadSelectedIds.delete(id));
          if (!S.downloadSelectedIds.size && ids.length >= (S.downloads || []).length) {
            S.downloadBatchMode = false;
          }
        }
        if (deleteFile && deletedPaths.length && Array.isArray(S.localTracks)) {
          const normSet = new Set(deletedPaths.map(p => String(p || '').toLowerCase()));
          S.localTracks = S.localTracks.filter(t => !normSet.has(String(t?.filePath || t?.path || '').toLowerCase()));
        }
        const label = ids.length > 1 ? `${ids.length} 项下载` : '下载任务';
        if (!deleteFile) {
          notify(`已移除${label}记录`);
        } else if (failedPaths.length > 0) {
          const names = failedPaths.slice(0, 2).map(f => f?.name || f?.path || '文件').join('、');
          notify(`部分源文件未能删除（正被占用或无权限）：${names}`, 3600);
        } else {
          notify(`已删除${label}及本地源文件`);
        }
        renderDownloads();
      } catch (error) {
        notify('删除失败：' + (error?.message || error));
      }
    };
    actions.append(cancelBtn, confirmBtn);
    box.append(optRow, actions);
    backdrop.appendChild(box);
  }
  function renderDownloads(isLiveUpdate = false) {
    if (deferPageRefresh()) return;
    const jobs = Array.isArray(S.downloads) ? S.downloads : [];
    if (!(S.downloadSelectedIds instanceof Set)) S.downloadSelectedIds = new Set();
    if (!S.downloadFilterTab) S.downloadFilterTab = 'all';
    const filterTab = S.downloadFilterTab;
    if (!jobs.length) {
      S.downloadBatchMode = false;
      S.downloadSelectedIds.clear();
    } else {
      const validIds = new Set(jobs.map(j => String(j.id)));
      for (const id of Array.from(S.downloadSelectedIds)) {
        if (!validIds.has(id)) S.downloadSelectedIds.delete(id);
      }
    }
    const batchMode = !!S.downloadBatchMode;
    const downloadingCount = jobs.filter(j => j.state === 'downloading').length;
    const queuedCount = jobs.filter(j => j.state === 'queued').length;
    const pausedCount = jobs.filter(j => j.state === 'paused' || j.state === 'interrupted').length;
    const failedCount = jobs.filter(j => j.state === 'failed' || j.state === 'cancelled').length;
    const completedCount = jobs.filter(j => j.state === 'complete').length;
    const totalSpeed = jobs.reduce((sum, j) => sum + (j.state === 'downloading' ? (Number(j.speedBytesPerSec) || 0) : 0), 0);
    const visibleJobs = filterTab === 'active'
      ? jobs.filter(j => j.state !== 'complete')
      : (filterTab === 'complete' ? jobs.filter(j => j.state === 'complete') : jobs);
    const nextSig = `${batchMode ? 1 : 0}|${filterTab}|` + visibleJobs.map(j => `${j.id}:${j.state}:${S.downloadSelectedIds.has(String(j.id)) ? 1 : 0}`).join('|');
    const existingList = isLiveUpdate ? document.querySelector('#view .downloads-list-host') : null;
    if (existingList) {
      const existingSig = existingList.dataset.jobSig || '';
      if (existingSig === nextSig && jobs.length) {
        // 原地更新进度文案、进度条与总速度，绝不重建 DOM 或重放入场淡入动画，彻底杜绝闪烁！
        const speedEl = document.querySelector('#view [data-dl-summary-speed="1"]');
        if (speedEl) {
          speedEl.textContent = totalSpeed > 0
            ? `实时总速度 ${formatDownloadSpeed(totalSpeed)} · 智能限流 2 线程防卡顿`
            : '应用内支持单曲暂停、断点续传、插队优先与失败重试';
        }
        visibleJobs.forEach(job => {
          const esc = CSS.escape(String(job.id));
          const el = existingList.querySelector(`[data-dl-status="${esc}"]`);
          if (el) el.textContent = formatDownloadStatusText(job);
          const bar = existingList.querySelector(`[data-dl-bar="${esc}"]`);
          if (bar) {
            const pct = job.total > 0 ? Math.max(0, Math.min(100, (job.received / job.total) * 100)) : 0;
            bar.style.width = pct.toFixed(1) + '%';
          }
        });
        return;
      }
    }
    setBodyMode('secondary');
    setHeader('下载', jobs.length ? (jobs.length + ' 项任务') : '', { back: goBack });
    const root = mainRoot('', isLiveUpdate);
    if (jobs.length && (downloadingCount > 0 || queuedCount > 0 || pausedCount > 0 || failedCount > 0)) {
      const summary = h('div', 'dl-summary-card');
      const copy = h('div', 'dl-summary-copy');
      const titleText = downloadingCount > 0
        ? `正在下载 ${downloadingCount} 首${queuedCount > 0 ? ` · 排队 ${queuedCount} 首` : ''}`
        : (queuedCount > 0 ? `排队等待 ${queuedCount} 首` : (pausedCount > 0 ? `已暂停 ${pausedCount} 首` : `有 ${failedCount} 首下载未完成`));
      copy.appendChild(h('strong', '', titleText));
      const spdSub = h('small', 'muted', totalSpeed > 0
        ? `实时总速度 ${formatDownloadSpeed(totalSpeed)} · 智能限流 2 线程防卡顿`
        : '应用内支持单曲暂停、断点续传、插队优先与失败重试');
      spdSub.dataset.dlSummarySpeed = '1';
      copy.appendChild(spdSub);
      const ctrl = h('div', 'download-actions');
      if (downloadingCount > 0 || queuedCount > 0) {
        const b = h('button', 'pill-btn', '全部暂停');
        b.type = 'button';
        b.onclick = () => window.lxMusic?.pauseAllDownloads?.();
        ctrl.appendChild(b);
      }
      if (pausedCount > 0) {
        const b = h('button', 'pill-btn accent', '全部继续');
        b.type = 'button';
        b.onclick = () => window.lxMusic?.resumeAllDownloads?.();
        ctrl.appendChild(b);
      }
      if (failedCount > 0) {
        const b = h('button', 'pill-btn accent', '重试失败');
        b.type = 'button';
        b.onclick = () => window.lxMusic?.retryFailedDownloads?.();
        ctrl.appendChild(b);
      }
      summary.append(copy, ctrl);
      root.appendChild(summary);
    }
    if (jobs.length) {
      const bar = h('div', 'batch-dl-bar');
      if (batchMode) {
        const left = h('div', 'download-actions');
        const allSelected = visibleJobs.length > 0 && S.downloadSelectedIds.size === visibleJobs.length;
        const selAllBtn = h('button', 'pill-btn', allSelected ? '取消全选' : '全选');
        selAllBtn.type = 'button';
        selAllBtn.onclick = () => {
          if (allSelected) S.downloadSelectedIds.clear();
          else visibleJobs.forEach(j => S.downloadSelectedIds.add(String(j.id)));
          renderDownloads();
        };
        const countSpan = h('span', 'muted', `已选 ${S.downloadSelectedIds.size} 项`);
        countSpan.style.fontSize = '13px';
        left.append(selAllBtn, countSpan);

        const right = h('div', 'download-actions');
        const completedSelectedIds = jobs.filter(j => S.downloadSelectedIds.has(String(j.id)) && j.state === 'complete').map(j => String(j.id));
        const saveBatchBtn = h('button', 'pill-btn accent', '另存为');
        saveBatchBtn.type = 'button';
        saveBatchBtn.disabled = completedSelectedIds.length === 0;
        if (!completedSelectedIds.length) saveBatchBtn.style.opacity = '0.42';
        saveBatchBtn.onclick = async () => {
          if (!completedSelectedIds.length || !window.lxMusic?.saveDownloadsBatchAs) return;
          try {
            const res = await window.lxMusic.saveDownloadsBatchAs(completedSelectedIds);
            if (res && !res.canceled) {
              notify(res.saved > 1 ? `已批量另存 ${res.saved} 首歌曲到所选目录` : '已保存到系统所选位置');
            }
          } catch (error) {
            notify('另存为失败：' + (error?.message || error));
          }
        };

        const delBatchBtn = h('button', 'pill-btn', '删除');
        delBatchBtn.type = 'button';
        delBatchBtn.style.color = '#ff6b76';
        delBatchBtn.disabled = S.downloadSelectedIds.size === 0;
        if (!S.downloadSelectedIds.size) delBatchBtn.style.opacity = '0.42';
        delBatchBtn.onclick = () => {
          const chosen = jobs.filter(j => S.downloadSelectedIds.has(String(j.id)));
          openDeleteDownloadsModal(chosen);
        };

        const doneBtn = h('button', 'pill-btn', '完成');
        doneBtn.type = 'button';
        doneBtn.onclick = () => {
          S.downloadBatchMode = false;
          S.downloadSelectedIds.clear();
          renderDownloads();
        };
        right.append(saveBatchBtn, delBatchBtn, doneBtn);
        bar.append(left, right);
      } else {
        const filters = h('div', 'download-actions');
        [
          ['all', `全部 ${jobs.length}`],
          ['active', `进行中 ${jobs.length - completedCount}`],
          ['complete', `已完成 ${completedCount}`],
        ].forEach(([tabId, label]) => {
          const btn = h('button', 'pill-btn' + (filterTab === tabId ? ' accent' : ''), label);
          btn.type = 'button';
          btn.onclick = () => { S.downloadFilterTab = tabId; renderDownloads(); };
          filters.appendChild(btn);
        });
        const rightTools = h('div', 'download-actions');
        const lrcSyncBtn = h('button', 'pill-btn' + (S.downloadSyncLyrics ? ' accent' : ''), S.downloadSyncLyrics ? '同步下歌词：开' : '同步下歌词：关');
        lrcSyncBtn.type = 'button';
        lrcSyncBtn.onclick = () => {
          S.downloadSyncLyrics = !S.downloadSyncLyrics;
          saveStore();
          window.lxMusic?.setDownloadSyncLyrics?.(S.downloadSyncLyrics).catch?.(() => {});
          notify(S.downloadSyncLyrics ? '已开启：下载音乐同步保存 .lrc 歌词' : '已关闭：下载音乐不同步下载歌词');
          renderDownloads();
        };
        const enterBatchBtn = h('button', 'pill-btn', '批量管理');
        enterBatchBtn.type = 'button';
        enterBatchBtn.style.color = 'var(--accent)';
        enterBatchBtn.onclick = () => {
          S.downloadBatchMode = true;
          S.downloadSelectedIds.clear();
          renderDownloads();
        };
        rightTools.append(lrcSyncBtn, enterBatchBtn);
        bar.append(filters, rightTools);
      }
      root.appendChild(bar);
    }
    const card = h('div', 'song-list downloads-list-host');
    card.dataset.jobSig = nextSig;
    const lookupDownloadCover = (job) => {
      const direct = rawCoverOf(job) || rawCoverOf(job.song);
      if (direct) return direct;
      const pools = [S.favorites, S.recentlyPlayed, S.queue, S.localTracks, S.feed?.newSongs, S.feed?.forYou, S.feed?.dailySongs];
      const targetId = String(job.songId || '');
      const targetName = String(job.name || '').trim().toLowerCase();
      for (const pool of pools) {
        if (!Array.isArray(pool)) continue;
        for (const s of pool) {
          if (!s) continue;
          const cov = rawCoverOf(s);
          if (!cov) continue;
          if ((targetId && String(s.id || s.mid || s.hash || '') === targetId) ||
              (targetName && String(s.name || '').trim().toLowerCase() === targetName)) {
            return cov;
          }
        }
      }
      return '';
    };
    const missingCoverJobs = [];
    visibleJobs.forEach(job => {
      const jobId = String(job.id);
      const selected = batchMode && S.downloadSelectedIds.has(jobId);
      const row = h('div', 'song-row download-row' + (batchMode ? ' selectable' : '') + (selected ? ' selected' : ''));
      const art = h('div', 'row-art');
      art.dataset.dlCoverId = jobId;
      const foundCover = lookupDownloadCover(job);
      if (foundCover && !rawCoverOf(job)) {
        job.cover = foundCover; job.coverUrl = foundCover;
        window.lxMusic?.updateDownloadCover?.(job.id, foundCover).catch?.(() => {});
      } else if (!foundCover && job.name) {
        missingCoverJobs.push({ job, art });
      }
      applyArtSurface(art, foundCover, job.name || job.artist || '', 'download');
      const main = h('div', 'row-main');
      main.appendChild(h('strong', '', job.name || '未知歌曲'));
      const statusEl = h('small', '', formatDownloadStatusText(job));
      statusEl.dataset.dlStatus = jobId;
      if (job.state === 'failed') statusEl.style.color = '#ff7a85';
      main.appendChild(statusEl);
      if (job.state === 'downloading' || ((job.state === 'paused' || job.state === 'interrupted') && job.total > 0 && job.received > 0)) {
        const track = h('div', 'dl-progress-track');
        const fill = h('div', 'dl-progress-fill' + (job.state === 'downloading' ? '' : ' paused'));
        fill.dataset.dlBar = jobId;
        const pct = job.total > 0 ? Math.max(0, Math.min(100, (job.received / job.total) * 100)) : 0;
        fill.style.width = pct.toFixed(1) + '%';
        track.appendChild(fill);
        main.appendChild(track);
      }
      if (job.state === 'complete' && job.filePath) {
        main.appendChild(h('small', 'muted', job.filePath));
      }
      const album = h('div', 'album', job.quality || '');
      if (batchMode) {
        const check = h('span', 'dl-check-circle' + (selected ? ' checked' : ''), '✓');
        row.onclick = () => {
          if (S.downloadSelectedIds.has(jobId)) S.downloadSelectedIds.delete(jobId);
          else S.downloadSelectedIds.add(jobId);
          renderDownloads();
        };
        row.append(check, art, main, album);
      } else {
        const actions = h('div', 'download-actions');
        if (job.state === 'downloading') {
          const pauseBtn = h('button', 'pill-btn accent', '暂停');
          pauseBtn.type = 'button';
          pauseBtn.onclick = e => { e.stopPropagation(); window.lxMusic?.pauseDownload?.(job.id); };
          const cancel = h('button', 'pill-btn', '取消');
          cancel.type = 'button';
          cancel.onclick = e => { e.stopPropagation(); window.lxMusic?.cancelDownload?.(job.id); };
          actions.append(pauseBtn, cancel);
        } else if (job.state === 'queued') {
          const prio = h('button', 'pill-btn accent', '优先');
          prio.type = 'button';
          prio.onclick = e => { e.stopPropagation(); window.lxMusic?.prioritizeDownload?.(job.id); };
          const pauseBtn = h('button', 'pill-btn', '暂停');
          pauseBtn.type = 'button';
          pauseBtn.onclick = e => { e.stopPropagation(); window.lxMusic?.pauseDownload?.(job.id); };
          actions.append(prio, pauseBtn);
        } else if (job.state === 'paused' || job.state === 'interrupted') {
          const resBtn = h('button', 'pill-btn accent', '继续');
          resBtn.type = 'button';
          resBtn.onclick = e => { e.stopPropagation(); window.lxMusic?.resumeDownload?.(job.id); };
          const del = h('button', 'pill-btn', '删除');
          del.type = 'button';
          del.style.color = '#ff6b76';
          del.onclick = e => { e.stopPropagation(); openDeleteDownloadsModal([job]); };
          actions.append(resBtn, del);
        } else if (job.state === 'failed' || job.state === 'cancelled') {
          const retryBtn = h('button', 'pill-btn accent', '重试');
          retryBtn.type = 'button';
          retryBtn.onclick = e => { e.stopPropagation(); window.lxMusic?.resumeDownload?.(job.id); };
          const del = h('button', 'pill-btn', '删除');
          del.type = 'button';
          del.style.color = '#ff6b76';
          del.onclick = e => { e.stopPropagation(); openDeleteDownloadsModal([job]); };
          actions.append(retryBtn, del);
        } else if (job.state === 'complete') {
          if (window.lxMusic?.saveDownloadAs) {
            const saveAs = h('button', 'pill-btn accent', '另存为');
            saveAs.type = 'button';
            saveAs.onclick = e => {
              e.stopPropagation();
              window.lxMusic.saveDownloadAs(job.id)
                .then(res => { if (res && !res.canceled) notify('已保存到系统所选位置'); })
                .catch(error => notify(error.message));
            };
            actions.appendChild(saveAs);
          }
          const reveal = h('button', 'pill-btn', '打开位置');
          reveal.type = 'button';
          reveal.onclick = e => { e.stopPropagation(); window.lxMusic.revealDownload(job.id).catch(error => notify(error.message)); };
          const del = h('button', 'pill-btn', '删除');
          del.type = 'button';
          del.style.color = '#ff6b76';
          del.onclick = e => { e.stopPropagation(); openDeleteDownloadsModal([job]); };
          actions.append(reveal, del);
        }
        row.append(art, main, album, actions);
        if (job.state === 'complete') {
          row.style.cursor = 'pointer';
          row.onclick = () => {
            const track = {
              id: job.songId || job.id,
              name: job.name || '未知歌曲',
              artist: job.artist || '',
              singer: job.artist || '',
              album: job.album || '',
              albumName: job.album || '',
              cover: rawCoverOf(job) || foundCover || '',
              coverUrl: rawCoverOf(job) || foundCover || '',
              source: job.source || 'kw',
              lxSource: job.source || 'kw',
              filePath: job.filePath || ''
            };
            playSong(track, [track]);
          };
        }
      }
      card.appendChild(row);
    });
    if (!jobs.length) card.appendChild(h('div', 'empty-hint', '还没有下载任务'));
    else if (!visibleJobs.length) card.appendChild(h('div', 'empty-hint', filterTab === 'active' ? '当前没有进行中的下载任务' : '还没有已完成的下载歌曲'));
    root.appendChild(card);
    if (missingCoverJobs.length && window.lxMusic && typeof window.lxMusic.songCovers === 'function') {
      const queries = missingCoverJobs.slice(0, 30).map(({ job }) => ({
        id: job.songId || job.id,
        source: job.source || 'wy',
        name: job.name || '',
        singer: job.artist || '',
      }));
      window.lxMusic.songCovers(queries).then(urls => {
        if (!Array.isArray(urls)) return;
        urls.forEach((u, idx) => {
          const clean = String(u || '').trim();
          if (!clean) return;
          const entry = missingCoverJobs[idx];
          if (!entry) return;
          entry.job.cover = clean;
          entry.job.coverUrl = clean;
          if (entry.art && entry.art.isConnected) {
            applyArtSurface(entry.art, clean, entry.job.name || entry.job.artist || '', 'download');
          }
          window.lxMusic?.updateDownloadCover?.(entry.job.id, clean).catch?.(() => {});
        });
      }).catch(() => {});
    }
  }
  function normalizeLocalTracks(tracks) {
    return (tracks || []).map(track => Object.assign({}, track, {
      source: 'local', singer: track.artist || track.singer || '本地文件',
      durationMs: Number(track.durationMs != null ? track.durationMs : track.duration) || 0,
      coverUrl: track.coverUrl || track.cover || ''
    }));
  }
  async function refreshLocalTracks() {
    if (!window.desktopWindow || !window.desktopWindow.listLocalMusicLibrary) return;
    const local = await window.desktopWindow.listLocalMusicLibrary();
    if (local && local.ok !== false) S.localTracks = normalizeLocalTracks(local.tracks);
  }
  function renderLocal() {
    if (deferPageRefresh()) return;
    setBodyMode('secondary');
    const tools = S.localTools || (S.localTools = { query: '', mode: 'added', manual: null, searchOpen: false });
    let toggleListSearch = null;
    let refreshList = () => {};
    setHeader('本地音乐', (S.localTracks.length + ' 首'), { back: goBack, actions: [
      { icon: 'sparkle', label: '智能识别电脑里的音频', onClick: scanLocalAudio },
      { icon: 'import', label: '导入本地音频', onClick: importLocalFiles },
      { icon: 'search', label: '搜索本列表', onClick: (ev) => { if (toggleListSearch) toggleListSearch(ev && ev.currentTarget); } }
    ] });
    const root = mainRoot();
    const bar = createListBar(S.localTracks, tools, () => refreshList());
    toggleListSearch = (anchorEl) => {
      if (isPageFloatSearchOpen()) {
        closePageFloatSearch({ clearQuery: true });
        return;
      }
      openPageFloatSearch({
        anchor: anchorEl || null,
        query: tools.query || '',
        placeholder: '搜索本地歌曲、歌手或专辑',
        countText: `${arrangeSongs(S.localTracks, tools).length} 首`,
        onChange: (val) => {
          tools.query = val;
          if (bar.input) bar.input.value = val;
          refreshList();
          updatePageFloatSearchCount(`${arrangeSongs(S.localTracks, tools).length} 首`);
        },
        onClose: () => {
          if (tools.query) {
            tools.query = '';
            if (bar.input) bar.input.value = '';
            refreshList();
          }
        },
      });
    };
    const play = h('button', 'list-tools-play', '播放全部');
    play.onclick = () => {
      const fullSorted = arrangeSongs(S.localTracks, Object.assign({}, tools, { query: '' }));
      if (fullSorted.length) playSong(fullSorted[0], fullSorted);
    };
    const sort = h('button', 'list-tools-sort', '排列');
    sort.onclick = () => openListSortMenu(sort, S.localTracks, tools, () => refreshList());
    const batchCol = h('button', 'list-tools-sort', '批量收藏');
    batchCol.onclick = () => openBatchCollectModal(arrangeSongs(S.localTracks, tools), '本地音乐');
    const removeLocalTrack = async (song) => {
      if (!song || !window.desktopWindow || !window.desktopWindow.removeLocalMusicTracks) return;
      const trackId = song.localFileId || song.id;
      if (!trackId) return;
      try {
        const res = await window.desktopWindow.removeLocalMusicTracks([trackId]);
        if (res && res.ok !== false && Array.isArray(res.tracks)) S.localTracks = normalizeLocalTracks(res.tracks);
        else await refreshLocalTracks();
        notify(`已从本地音乐移除「${song.name || '未知歌曲'}」（不会删除电脑原文件）`);
        if (S.currentView && S.currentView.name === 'local') renderLocal();
      } catch (err) {
        notify('移除失败：' + (err && err.message ? err.message : err));
      }
    };
    const openBatchRemoveLocalModal = () => {
      const candidates = arrangeSongs(S.localTracks, tools);
      if (!candidates.length) return notify('当前没有可移除的本地歌曲');
      const selected = new Set();
      const backdrop = modal(null);
      const box = h('div', 'modal glass');
      box.appendChild(h('h2', '', '批量移除本地音乐'));
      box.appendChild(h('p', 'muted', '仅从 LxMine 本地音乐列表移除记录，不会删除你电脑硬盘里的原始音频文件。'));
      const bBar = h('div', 'batch-dl-bar');
      const allLabel = h('label', '');
      allLabel.style.display = 'inline-flex'; allLabel.style.alignItems = 'center'; allLabel.style.gap = '8px'; allLabel.style.cursor = 'pointer';
      const allCheck = h('input'); allCheck.type = 'checkbox'; allCheck.checked = false;
      const allSpan = h('span', '', `全选（已选 0 / ${candidates.length} 首）`);
      allLabel.append(allCheck, allSpan);
      const invertBtn = h('button', 'pill-btn', '反选'); invertBtn.type = 'button';
      bBar.append(allLabel, invertBtn);
      box.appendChild(bBar);
      const listWrap = h('div', 'batch-dl-list');
      const checks = [];
      const confirmBtn = h('button', 'pill-btn', '移除所选 (0)');
      confirmBtn.type = 'button'; confirmBtn.style.color = '#ff6b76'; confirmBtn.disabled = true;
      const syncSel = () => {
        allSpan.textContent = `全选（已选 ${selected.size} / ${candidates.length} 首）`;
        allCheck.checked = selected.size === candidates.length;
        confirmBtn.textContent = `移除所选 (${selected.size})`;
        confirmBtn.disabled = selected.size === 0;
      };
      candidates.forEach(song => {
        const tid = String(song.localFileId || song.id || '');
        if (!tid) return;
        const row = h('label', 'batch-dl-row');
        const ck = h('input'); ck.type = 'checkbox'; ck.checked = false;
        ck.onchange = () => { if (ck.checked) selected.add(tid); else selected.delete(tid); syncSel(); };
        const copy = h('div', 'copy');
        copy.append(h('strong', '', song.name || '未知歌曲'), h('small', '', (song.artist || song.singer || '本地文件') + (song.album ? ' · ' + song.album : '')));
        row.append(ck, copy);
        listWrap.appendChild(row);
        checks.push({ ck, tid });
      });
      allCheck.onchange = () => {
        selected.clear();
        checks.forEach(({ ck, tid }) => { ck.checked = allCheck.checked; if (allCheck.checked) selected.add(tid); });
        syncSel();
      };
      invertBtn.onclick = () => {
        checks.forEach(({ ck, tid }) => { ck.checked = !ck.checked; if (ck.checked) selected.add(tid); else selected.delete(tid); });
        syncSel();
      };
      box.appendChild(listWrap);
      const act = h('div', 'modal-actions');
      const cancelBtn = h('button', 'pill-btn', '取消'); cancelBtn.type = 'button';
      cancelBtn.onclick = () => backdrop.remove();
      confirmBtn.onclick = async () => {
        const ids = Array.from(selected);
        backdrop.remove();
        if (!ids.length || !window.desktopWindow?.removeLocalMusicTracks) return;
        try {
          const res = await window.desktopWindow.removeLocalMusicTracks(ids);
          if (res && res.ok !== false && Array.isArray(res.tracks)) S.localTracks = normalizeLocalTracks(res.tracks);
          else await refreshLocalTracks();
          notify(`已从本地音乐移除 ${ids.length} 首歌曲（保留硬盘原文件）`);
          if (S.currentView && S.currentView.name === 'local') renderLocal();
        } catch (err) {
          notify('批量移除失败：' + (err && err.message ? err.message : err));
        }
      };
      act.append(cancelBtn, confirmBtn);
      box.appendChild(act);
      backdrop.appendChild(box);
    };
    const openClearLocalModal = () => {
      if (!S.localTracks.length) return notify('本地音乐列表已经是空的');
      const backdrop = modal(null);
      const box = h('div', 'modal glass');
      box.appendChild(h('h2', '', '清空本地音乐列表？'));
      box.appendChild(h('p', 'muted', `将移除全部 ${S.localTracks.length} 首本地音乐记录，不会删除你电脑硬盘里的原始音频文件。`));
      const act = h('div', 'modal-actions');
      const cancelBtn = h('button', 'pill-btn', '取消'); cancelBtn.type = 'button';
      cancelBtn.onclick = () => backdrop.remove();
      const okBtn = h('button', 'pill-btn', '清空列表'); okBtn.type = 'button'; okBtn.style.color = '#ff6b76';
      okBtn.onclick = async () => {
        backdrop.remove();
        try {
          if (window.desktopWindow?.clearLocalMusicLibrary) {
            const res = await window.desktopWindow.clearLocalMusicLibrary();
            if (res && res.ok !== false && Array.isArray(res.tracks)) S.localTracks = normalizeLocalTracks(res.tracks);
            else await refreshLocalTracks();
          } else {
            S.localTracks = [];
          }
          notify('已清空本地音乐列表（原音频文件未受影响）');
          if (S.currentView && S.currentView.name === 'local') renderLocal();
        } catch (err) {
          notify('清空失败：' + (err && err.message ? err.message : err));
        }
      };
      act.append(cancelBtn, okBtn);
      box.appendChild(act);
      backdrop.appendChild(box);
    };
    const batchRemove = h('button', 'list-tools-sort', '批量移除');
    batchRemove.onclick = openBatchRemoveLocalModal;
    const clearAll = h('button', 'list-tools-sort', '清空');
    clearAll.style.color = '#ff6b76';
    clearAll.onclick = openClearLocalModal;
    bar.node.prepend(play, sort, batchCol, batchRemove, clearAll);
    const host = h('div', 'list-tools-host');
    root.append(bar.node, host);
    refreshList = () => {
      const list = arrangeSongs(S.localTracks, tools);
      const fullQueue = arrangeSongs(S.localTracks, Object.assign({}, tools, { query: '' }));
      bar.setCount(list.length);
      host.replaceChildren();
      if (list.length) host.appendChild(songListCard(list, fullQueue, { onRemove: removeLocalTrack, removeLabel: '从本地音乐移除' }));
      else if (S.localTracks.length) host.appendChild(h('div', 'empty-hint', '没有匹配的歌曲'));
      else host.appendChild(h('div', 'empty-hint', '还没有本地歌曲。点击右上角“智能识别”或“导入”添加电脑里的音频。'));
    };
    refreshList();
  }
  async function handleLocalImport(result) {
    if (!result || result.ok !== true) throw new Error((result && result.error) || '导入失败');
    await refreshLocalTracks();
    if (S.currentView && S.currentView.name === 'local') renderLocal();
    notify(`已添加 ${result.count || 0} 首本地音乐`);
  }
  function importLocalFiles() {
    const input = document.createElement('input');
    input.type = 'file'; input.multiple = true;
    input.accept = 'audio/*,.mp3,.flac,.wav,.ogg,.m4a,.aac,.opus';
    input.style.display = 'none';
    input.onchange = async () => {
      try {
        if (!input.files || !input.files.length) return;
        notify('正在导入本地音频…');
        const result = await window.desktopWindow.importLocalMusicFiles(input.files);
        await handleLocalImport(result);
      } catch (error) { notify('导入失败：' + error.message); }
      finally { input.remove(); }
    };
    document.body.appendChild(input);
    input.click();
  }
  async function importLocalMusicPaths(paths) {
    try {
      notify('正在添加本地音频…');
      const result = await window.desktopWindow.importLocalMusicPaths(paths);
      await handleLocalImport(result);
    } catch (error) { notify('添加失败：' + error.message); }
  }
  async function scanLocalAudio() {
    try {
      notify('正在识别电脑里的音频…');
      const result = await window.desktopWindow.scanLocalMusic();
      if (!result || result.ok !== true) throw new Error((result && result.error) || '识别失败');
      const files = result.files || [];
      if (!files.length) { notify('音乐/下载目录里没有找到音频，请用右上角“导入”手动选择'); return; }
      showLocalScanDialog(files);
    } catch (error) { notify('识别失败：' + error.message); }
  }
  function showLocalScanDialog(files) {
    const backdrop = modal(null);
    const box = h('div', 'modal glass local-scan-modal');
    box.appendChild(h('h2', '', `识别到 ${files.length} 个本地音频`));
    box.appendChild(h('p', 'muted', '勾选要添加的音频；可一键全选。'));
    const allRow = h('label', 'local-scan-all');
    const all = document.createElement('input'); all.type = 'checkbox'; all.checked = true;
    allRow.append(all, h('span', '', '全选'));
    const list = h('div', 'local-scan-list');
    const selected = new Set(files.map(file => file.path));
    files.forEach(file => {
      const row = h('label', 'local-scan-row');
      const check = document.createElement('input'); check.type = 'checkbox'; check.checked = true;
      const copy = h('div', 'copy');
      copy.append(h('strong', '', file.name || '未知音频'), h('small', '', file.path || ''));
      row.append(check, copy);
      check.onchange = () => {
        if (check.checked) selected.add(file.path); else selected.delete(file.path);
        all.checked = selected.size === files.length;
        updateAdd();
      };
      list.appendChild(row);
    });
    const actions = h('div', 'modal-actions');
    const cancel = h('button', 'pill-btn', '取消'); cancel.onclick = () => closeModal(backdrop);
    const add = h('button', 'pill-btn accent', `添加选中（${selected.size}）`);
    const updateAdd = () => {
      add.textContent = `添加选中（${selected.size}）`;
      add.disabled = selected.size === 0;
    };
    add.onclick = () => {
      if (!selected.size) return;
      const paths = Array.from(selected);
      closeModal(backdrop);
      importLocalMusicPaths(paths);
    };
    all.onchange = () => {
      const on = all.checked;
      selected.clear();
      if (on) files.forEach(file => selected.add(file.path));
      list.querySelectorAll('input[type=checkbox]').forEach(input => { input.checked = on; });
      updateAdd();
    };
    actions.append(cancel, add);
    box.append(allRow, list, actions);
    backdrop.appendChild(box);
    updateAdd();
  }
  /* ---------------- search ---------------- */
  function updateSearchInsets() {
    if (!S.searchOpen) return;
    const chips = $('#search-chips');
    $('#search-overlay').style.setProperty('--search-content-top', (chips.offsetTop + chips.offsetHeight + 18) + 'px');
  }
  function openSearch(opts) {
    const entry = document.querySelector('.search-entry');
    S.searchOriginRect = entry ? entry.getBoundingClientRect() : null;
    S.searchReturnToPlayer = Boolean(opts && opts.returnToPlayer);
    S.searchOpen = true;
    S.search = Object.assign(S.search, { open: true, query: '', results: [], entities: [], page: 1, hasMore: false, loading: false, historyOnly: true });
    $('#search-input').value = '';
    $('#search-overlay').classList.remove('hidden');
    setBodyMode('search');
    renderSearchChips();
    renderSearchLanding();
    setTimeout(() => $('#search-input').focus(), 40);
    requestAnimationFrame(() => requestAnimationFrame(() => morphSearchOpen()));
  }
  function morphSearchOpen() {
    const from = S.searchOriginRect; const box = $('#search-box');
    if (!from || !box) return;
    const to = box.getBoundingClientRect();
    if (!to.width || !to.height) return;
    const dx = from.left - to.left, dy = from.top - to.top;
    const sx = Math.max(.05, from.width / to.width), sy = Math.max(.05, from.height / to.height);
    try {
      box.animate([
        { transformOrigin: 'top left', transform: `translate(${dx}px, ${dy}px) scale(${sx}, ${sy})`, borderRadius: '21px', opacity: .55 },
        { transformOrigin: 'top left', transform: 'none', borderRadius: '21px', opacity: 1 }
      ], { duration: 460, easing: 'cubic-bezier(.22,1.08,.32,1)' });
      $('#search-head').animate([{ opacity: 0, transform: 'translateY(-6px)' }, { opacity: 1, transform: 'none' }], { duration: 380, delay: 60, easing: 'ease-out', fill: 'both' });
    } catch (_) {}
  }
  function morphSearchClose() {
    const from = S.searchOriginRect; const box = $('#search-box');
    if (!from || !box) return null;
    const rect = box.getBoundingClientRect();
    if (!rect.width || !rect.height) return null;
    const dx = from.left - rect.left, dy = from.top - rect.top;
    const sx = Math.max(.05, from.width / rect.width), sy = Math.max(.05, from.height / rect.height);
    try {
      return box.animate([
        { transformOrigin: 'top left', transform: 'none', borderRadius: '21px', opacity: 1 },
        { transformOrigin: 'top left', transform: `translate(${dx}px, ${dy}px) scale(${sx}, ${sy})`, borderRadius: '21px', opacity: .4 }
      ], { duration: 460, easing: 'cubic-bezier(.4,0,.6,1)', fill: 'forwards' });
    } catch (_) { return null; }
  }
  function closeSearch(opts) {
    const returnToPlayer = !(opts && opts.suppressReturnToPlayer) && !!S.searchReturnToPlayer;
    S.searchReturnToPlayer = false;
    searchRun++;
    S.search.loading = false;
    S.searchOpen = false;
    S.search.open = false;
    const overlay = $('#search-overlay');
    const animation = morphSearchClose();
    document.body.classList.add('search-closing');
    overlay.classList.add('closing');
    setTimeout(() => {
      overlay.classList.add('hidden'); overlay.classList.remove('closing');
      document.body.classList.remove('search-closing');
      try { if (animation) animation.cancel(); } catch (_) {}
      flushPageRefresh();
    }, 460);
    setBodyMode(S.currentView && S.currentView.main && (S.currentView.name === 'home' || S.currentView.name === 'library' || S.currentView.name === 'settings') ? 'tab' : 'secondary');
    if (returnToPlayer && S.current) {
      openDetail();
    }
  }
  function huaweiSearchEnabled() {
    return Boolean(S.huaweiStatus && S.huaweiStatus.digestConfigured);
  }
  function renderSearchChips() {
    const root = $('#search-chips');
    root.replaceChildren();
    const platforms = h('div', ''); platforms.style.display = 'flex'; platforms.style.gap = '8px'; platforms.style.flexWrap = 'wrap';
    const platformList = huaweiSearchEnabled()
      ? [PLATFORMS[0], ['hw', '华为音乐', 'huawei'], ...PLATFORMS.slice(1)]
      : PLATFORMS;
    if (S.search.platform === 'hw' && !huaweiSearchEnabled()) S.search.platform = 'all';
    platformList.forEach(([id, label]) => {
      const chip = h('button', 'chip' + (S.search.platform === id ? ' active' : ''), label);
      chip.onclick = () => { S.search.platform = id; S.search.page = 1; renderSearchChips(); if (S.search.query) performSearch(false); else renderSearchLanding(); };
      platforms.appendChild(chip);
    });
    const kinds = h('div', ''); kinds.style.display = 'flex'; kinds.style.gap = '8px'; kinds.style.flexWrap = 'wrap'; kinds.style.marginLeft = 'auto';
    KIND_TABS.forEach(([id, label]) => {
      const chip = h('button', 'chip' + (S.search.kind === id ? ' active' : ''), label);
      chip.onclick = () => { S.search.kind = id; S.search.page = 1; renderSearchChips(); if (S.search.query) performSearch(false); else renderSearchLanding(); };
      kinds.appendChild(chip);
    });
    root.append(platforms, kinds);
    updateSearchInsets();
  }
  let searchHistoryManage = false;
  let searchHistorySelected = new Set();
  function removeSearchHistory(words) {
    const drop = new Set((Array.isArray(words) ? words : [words]).filter(Boolean));
    if (!drop.size) return;
    S.searchHistory = (S.searchHistory || []).filter(item => !drop.has(item));
    drop.forEach(w => searchHistorySelected.delete(w));
    if (!S.searchHistory.length) { searchHistoryManage = false; searchHistorySelected.clear(); }
    saveStore();
    renderSearchLanding();
  }
  function renderSearchLanding() {
    const results = $('#search-results');
    results.replaceChildren();
    const block = h('div', 'history-block');
    const head = h('div', 'history-head');
    head.appendChild(h('h3', '', '搜索历史'));
    if (S.searchHistory.length) {
      const actions = h('div', 'history-actions');
      if (searchHistoryManage) {
        const allSelected = searchHistorySelected.size === S.searchHistory.length;
        const selAll = h('button', 'history-action', allSelected ? '取消全选' : '全选');
        selAll.type = 'button';
        selAll.onclick = () => {
          if (allSelected) searchHistorySelected.clear();
          else searchHistorySelected = new Set(S.searchHistory);
          renderSearchLanding();
        };
        const delSel = h('button', 'history-action danger', `删除所选${searchHistorySelected.size ? '（' + searchHistorySelected.size + '）' : ''}`);
        delSel.type = 'button';
        delSel.disabled = !searchHistorySelected.size;
        delSel.onclick = () => {
          const n = searchHistorySelected.size;
          removeSearchHistory(Array.from(searchHistorySelected));
          notify(`已删除 ${n} 条搜索记录`);
        };
        const clearAll = h('button', 'history-action danger', '清空');
        clearAll.type = 'button';
        clearAll.onclick = () => {
          removeSearchHistory(S.searchHistory.slice());
          notify('已清空搜索记录');
        };
        const done = h('button', 'history-action accent', '完成');
        done.type = 'button';
        done.onclick = () => { searchHistoryManage = false; searchHistorySelected.clear(); renderSearchLanding(); };
        actions.append(selAll, delSel, clearAll, done);
      } else {
        const manage = h('button', 'history-action', '管理');
        manage.type = 'button';
        manage.onclick = () => { searchHistoryManage = true; searchHistorySelected.clear(); renderSearchLanding(); };
        actions.appendChild(manage);
      }
      head.appendChild(actions);
    }
    block.appendChild(head);
    const chips = h('div', 'history-chips');
    if (S.searchHistory.length) {
      S.searchHistory.forEach(value => {
        const selected = searchHistoryManage && searchHistorySelected.has(value);
        const chip = h('button', 'chip history-chip' + (selected ? ' active' : '') + (searchHistoryManage ? ' managing' : ''));
        chip.type = 'button';
        chip.appendChild(h('span', 'history-chip-text', value));
        if (searchHistoryManage) {
          const del = h('span', 'history-chip-del', '×');
          del.setAttribute('role', 'button');
          del.setAttribute('aria-label', '删除搜索记录：' + value);
          del.onclick = ev => { ev.stopPropagation(); removeSearchHistory([value]); };
          chip.appendChild(del);
          chip.onclick = () => {
            if (searchHistorySelected.has(value)) searchHistorySelected.delete(value);
            else searchHistorySelected.add(value);
            renderSearchLanding();
          };
        } else {
          chip.onclick = () => { $('#search-input').value = value; performSearch(false); };
        }
        chip.oncontextmenu = ev => {
          ev.preventDefault();
          ev.stopPropagation();
          openAnchoredMenu(chip, [
            { label: '删除此记录', action: () => removeSearchHistory([value]) },
            { label: '批量管理', action: () => { searchHistoryManage = true; searchHistorySelected = new Set([value]); renderSearchLanding(); } },
            { label: '清空全部', action: () => { removeSearchHistory(S.searchHistory.slice()); notify('已清空搜索记录'); } },
          ]);
        };
        chips.appendChild(chip);
      });
    } else chips.appendChild(h('span', 'search-status', '搜索历史会出现在这里'));
    block.appendChild(chips);
    const rec = h('div', 'history-block');
    rec.appendChild(h('h3', '', '推荐搜索'));
    const recChips = h('div', 'history-chips');
    ['华语流行', '周杰伦', '林俊杰', '邓紫棋', '陈奕迅', '薛之谦', '经典老歌', '纯音乐', '粤语', '轻音乐'].forEach(value => {
      const chip = h('button', 'chip', value);
      chip.onclick = () => { $('#search-input').value = value; performSearch(false); };
      recChips.appendChild(chip);
    });
    rec.appendChild(recChips);
    results.append(block, rec);
  }
  function searchStatus(text) {
    const results = $('#search-results');
    let status = results.querySelector('.search-status.live');
    if (!status) { status = h('div', 'search-status live'); results.appendChild(status); }
    status.textContent = text;
  }
  let searchRun = 0;
  async function appendRowsInFrames(root, items, render, current = () => root.isConnected) {
    const total = items.length;
    const initialLimit = total > 200 ? 120 : total;
    let index = 0;
    const flushUntil = async (limit) => {
      while (index < limit && current()) {
        const fragment = document.createDocumentFragment(), start = performance.now();
        do { fragment.appendChild(render(items[index], index)); index++; } while (index < limit && performance.now() - start < 4);
        root.appendChild(fragment);
        if (index < limit) await new Promise(requestAnimationFrame);
      }
    };
    await flushUntil(initialLimit);
    if (index >= total || !current()) return;
    const sentinel = document.createElement('div');
    sentinel.className = 'song-list-sentinel';
    sentinel.style.height = '1px';
    root.appendChild(sentinel);
    let loadingMore = false;
    const loadMore = async () => {
      if (loadingMore || !current() || index >= total) return;
      loadingMore = true;
      sentinel.remove();
      await flushUntil(Math.min(total, index + 100));
      if (index < total && current()) {
        root.appendChild(sentinel);
        observer.observe(sentinel);
      } else {
        observer.disconnect();
      }
      loadingMore = false;
    };
    const observer = new IntersectionObserver(entries => {
      if (entries.some(e => e.isIntersecting)) void loadMore();
    }, { rootMargin: '600px 0px' });
    observer.observe(sentinel);
  }
  async function performSearch() {
    const query = $('#search-input').value.trim();
    const resultsRoot = $('#search-results');
    if (!query) { ++searchRun; S.search.query = ''; S.search.loading=false; renderSearchLanding(); return; }
    const run=++searchRun,kind=S.search.kind,platform=S.search.platform;
    const current=()=>run===searchRun&&S.searchOpen&&S.search.kind===kind&&S.search.platform===platform&&S.search.query===query;
    S.search.query=query;S.search.results=[];S.search.entities=[];S.search.page=1;S.search.hasMore=false;
    S.searchTools = { query: '', mode: 'added', manual: null, searchOpen: false };
    S.search.loading = true;
    {
      S.searchHistory = [query, ...S.searchHistory.filter(item => item !== query)].slice(0, 10);
      saveStore();
      resultsRoot.replaceChildren();
      searchStatus('正在搜索…');
    }
    const includeHw = huaweiSearchEnabled();
    const sourceIds = platform === 'all'
      ? (kind === 'music'
          ? (includeHw ? [...SEARCH_SOURCES, 'hw'] : SEARCH_SOURCES.slice())
          : kind === 'songlist'
            ? SEARCH_SOURCES.slice()
            : kind === 'lyric'
              ? ['wy', 'tx']
              : (kind === 'album' || kind === 'artist')
                ? (includeHw ? ['wy', 'tx', 'hw'] : ['wy', 'tx'])
                : ['wy'])
      : [platform];
    const type = S.search.kind === 'music' ? 'music' : S.search.kind;
    const all = type === 'music' ? S.search.results : S.search.entities;
    const seen=new Set();
    const tools = S.searchTools;
    const displayed = [];
    const rows = new Map();
    const musicList = type === 'music' ? h('div', 'song-list search-song-host') : null;
    let renderVersion = 0;
    let bar = null;
    async function refreshMusicRows() {
      const version = ++renderVersion;
      const list = arrangeSongs(all, tools);
      displayed.length = 0;
      for (const song of list) displayed.push(song);
      bar.setCount(list.length);
      const keys = new Set(list.map(identity));
      for (const [key, row] of rows) {
        if (!keys.has(key)) { row.remove(); rows.delete(key); }
      }
      musicList.querySelector('.empty-hint')?.remove();
      let started = performance.now();
      for (let index = 0; index < list.length; index++) {
        if (!current() || version !== renderVersion) return;
        const song = list[index], key = identity(song);
        let row = rows.get(key);
        if (!row) {
          row = songRow(song, displayed, index, { openDetail: true, fromSearch: true });
          rows.set(key, row);
        }
        if (row.dataset.searchIndex !== String(index)) {
          row.querySelector('.row-main strong').textContent = String(index + 1).padStart(2, '0') + '  ' + (song.name || '未知歌曲');
          row.dataset.searchIndex = String(index);
        }
        if (musicList.children[index] !== row) musicList.insertBefore(row, musicList.children[index] || null);
        if (performance.now() - started >= 4) {
          await new Promise(requestAnimationFrame);
          started = performance.now();
        }
      }
      if (!list.length) musicList.appendChild(h('div', 'empty-hint', '没有匹配的歌曲'));
    }
    if (musicList) {
      bar = createListBar(all, tools, refreshMusicRows);
      const play = h('button', 'list-tools-play', '播放全部');
      play.onclick = () => { if (displayed.length) playSong(displayed[0], displayed, { fromSearch: true, playAllSearch: true }); };
      const sort = h('button', 'list-tools-sort', '排列');
      sort.onclick = () => openListSortMenu(sort, all, tools, refreshMusicRows);
      const batchCol = h('button', 'list-tools-sort', '批量收藏');
      batchCol.onclick = () => openBatchCollectModal(arrangeSongs(all, tools), '搜索结果');
      bar.node.prepend(play, sort, batchCol);
      resultsRoot.append(bar.node, musicList);
    }
    const settled=await Promise.allSettled(sourceIds.map(source=>window.LxPagination.collectAll(
      (page,limit)=>window.lxMusic.search({query,source,type,page,limit}),{
        limit:type==='music'?50:30,cancelled:()=>!current(),
        onPage:async ({added})=>{
          if(!current())return;
          const fresh=added.filter(item=>{const key=[item.source||item.provider||source,item.kind||type,item.id||item.name].join(':');if(seen.has(key))return false;seen.add(key);return true;});
          if(!fresh.length)return;
          all.push(...fresh);
          if (musicList) void hydrateCovers(fresh);
          searchStatus('已获取 '+all.length+' 条，正在自动获取其余结果…');
          if (musicList) await refreshMusicRows();
          else await appendRowsInFrames(resultsRoot, fresh, searchEntityRow, current);
        }
      })));
    if(!current())return;
    S.search.loading=false;S.search.hasMore=false;
    const warnings=settled.flatMap(result=>result.status==='rejected'?['部分平台暂时不可用']:result.value.warning?[result.value.warning]:[]);
    searchStatus('共 '+all.length+' 条结果'+(warnings.length?' · '+[...new Set(warnings)].join('；'):''));
    if (!all.length) {
      searchStatus(warnings.length?'搜索源暂时不可用，请稍后重试':'没有找到相关结果');
      return;
    }
    if (musicList) await refreshMusicRows();
  }

  function searchEntityRow(item) {
    const row = h('div', 'search-row');
    const art = h('div', 'art');
    applyArtSurface(art, rawCoverOf(item), item.name || item.artist || '', item.kind === 'songlist' ? 'library' : 'music');
    const badge = srcBadge(item.source || SOURCE_OF_PROVIDER[item.provider]);
    if (badge) art.appendChild(badge);
    const main = h('div', 'main');
    main.appendChild(h('strong', '', item.name || '未命名'));
    main.appendChild(h('small', '', [item.artist, item.count ? item.count + ' 首歌曲' : '', item.kind === 'songlist' ? '歌单' : item.kind || ''].filter(Boolean).join(' · ')));
    row.append(art, main, h('div', 'go', item.kind === 'songlist' ? '打开 ›' : '查看 ›'));
    row.onclick = async () => {
      const returnToPlayer = !!S.searchReturnToPlayer;
      if (item.kind === 'songlist') {
        const source = item.source || SOURCE_OF_PROVIDER[item.provider] || 'wy';
        $('#search-overlay').classList.add('hidden');
        await openFeedPlaylist({ id: item.id, name: item.name, cover: item.cover, count: item.count, trackCount: item.count, source }, false, { returnToPlayer, returnToSearch: true });
        return;
      }
      if(item.song){const song=Object.assign({},item.song,{provider:item.source,artist:item.song.singer,cover:item.song.coverUrl});playSong(song,[song],{fromSearch:true});openDetail();return;}
      try {
        notify('正在获取全部歌曲…');
        const result=await window.lxMusic.entityTracks({id:item.id,source:item.source||'wy',kind:item.kind});
        $('#search-overlay').classList.add('hidden');
        pushView({name:'playlist',kind:'entity',entityKind:item.kind,id:item.id,title:item.name,cover:item.cover,tracks:result.items,warning:result.warning,main:false,returnToPlayer,returnToSearch:true});
      }catch(error){notify('读取失败：'+error.message);}
    };
    return row;
  }

  /* ---------------- detail / comments ---------------- */
  let detailRevealTimer = 0, detailCloseHoldTimer = 0, detailCloseTimer = 0;
  function openDetail() {
    if (!S.current) return;
    clearTimeout(detailRevealTimer); clearTimeout(detailCloseHoldTimer); clearTimeout(detailCloseTimer);
    S.detailOpen = true;
    pushStagePresentation();
    S.detailFromSearch = isSearchVisible();
    document.body.classList.remove('detail-leaving');
    setDetailImmersive(false);
    document.body.classList.add('detail-entering');
    $('#search-overlay').classList.add('hidden');
    $('#detail-overlay').classList.remove('hidden', 'closing');
    setBodyMode('detail');
    syncRoamUi();
    updateHomeCompact();
    $('#timeline').classList.remove('hidden');
    updateProgress();
    renderDetailLyrics();
    syncLyric(true);
    pushDesktopLyrics(true);
    setStageSong(S.current, true);
    // The capsule reaches the centre first; hold a beat, then let the blurred
    // stage underneath resolve into the playback background.
    detailRevealTimer = setTimeout(() => document.body.classList.remove('detail-entering'), 620);
  }
  function closeDetail(opts) {
    const restoreSearch = !(opts && opts.suppressRestoreSearch) && !!S.detailFromSearch && !!S.searchOpen;
    S.detailOpen = false;
    pushStagePresentation();
    clearTimeout(detailRevealTimer); clearTimeout(detailCloseHoldTimer); clearTimeout(detailCloseTimer);
    document.body.classList.remove('detail-entering');
    setDetailImmersive(false);
    const overlay = $('#detail-overlay');
    overlay.classList.add('closing');
    // Hold first, restore Search underneath before the stage fades so Home/Library never flashes through.
    detailCloseHoldTimer = setTimeout(() => {
      if (restoreSearch && S.searchOpen && !S.detailOpen) {
        $('#search-overlay').classList.remove('hidden');
        setBodyMode('search');
      }
      document.body.classList.add('detail-leaving');
    }, 140);
    detailCloseTimer = setTimeout(() => {
      overlay.classList.add('hidden'); overlay.classList.remove('closing');
      document.body.classList.remove('detail-leaving');
      $('#timeline').classList.add('hidden');
      if (restoreSearch && S.searchOpen) { $('#search-overlay').classList.remove('hidden'); setBodyMode('search'); }
      else setBodyMode(S.currentView && S.currentView.main && ['home','roam','library','settings'].includes(S.currentView.name) ? 'tab' : 'secondary');
      updateHomeCompact();
      flushPageRefresh();
    }, 620);
    pushDesktopLyrics(true);
  }
  function openAnchoredMenu(anchor, items) {
    const rect = anchor ? anchor.getBoundingClientRect() : null;
    const backdrop = h('div', 'menu-backdrop');
    const menu = h('div', 'popover anchored-menu glass');
    if (anchor && anchor.closest && anchor.closest('.modal-backdrop')) {
      backdrop.style.zIndex = '180';
      menu.style.zIndex = '181';
    }
    menu.style.visibility='hidden';
    let escapeHandler = null;
    const close = () => {
      if (!menu.isConnected || menu.classList.contains('closing')) return Promise.resolve();
      menu.classList.add('closing');
      if (backdrop) backdrop.remove();
      if (escapeHandler) document.removeEventListener('keydown', escapeHandler, true);
      return Promise.resolve(window.LxPopupMotion.close(menu)).finally(()=>{lastUiPopupClosedAt=performance.now();menu.remove();});
    };
    items.forEach(item => {
      const row = h('div', 'menu-row' + (item.checked ? ' checked' : ''));
      const labelEl = h('span', 'menu-label', item.label);
      if (item.danger) labelEl.style.color = document.body.classList.contains('light-theme') ? '#dc2626' : '#ff6b6b';
      row.appendChild(labelEl);
      if (item.trailingNode) row.appendChild(item.trailingNode);
      row.onclick = () => { close().then(() => item.action()); };
      menu.appendChild(row);
    });
    document.body.append(backdrop, menu);
    // Chromium rounds fractional borders to physical pixels. Keep each edge's
    // total border + padding at 4px so the three 48px rows remain 152px tall.
    menu.style.paddingBlock=`calc(4px - ${getComputedStyle(menu).borderTopWidth})`;
    if (rect) {
      const size = {width:menu.offsetWidth,height:menu.offsetHeight};
      const gap = 8;
      let top = rect.bottom + gap;
      let above = false;
      if (top + size.height > window.innerHeight - 12) {
        top = Math.max(12, rect.top - gap - size.height);
        above = true;
      }
      const left = Math.max(16,Math.min(rect.left,window.innerWidth-16-size.width));
      menu.style.top = top + 'px';
      menu.style.left = left + 'px';
      menu.style.right = 'auto';
      menu.classList.toggle('above', above);
      const originX=rect.left+rect.width/2-left,originY=rect.top+rect.height/2-top;
      menu.style.transformOrigin=`${originX}px ${originY}px`;
      menu.dataset.popupOriginX=String(originX/size.width);
    } else {
      menu.style.top = '110px'; menu.style.right = '40px';
    }
    window.LxGlass.prepare(menu);
    menu.style.visibility='';
    window.LxPopupMotion.open(menu);
    backdrop.onclick = close;
    escapeHandler = event => { if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); close(); } };
    document.addEventListener('keydown', escapeHandler, true);
  }
  const refreshingQuality = new Set();
  async function refreshQualityOptions(bucket, update) {
    if (refreshingQuality.has(bucket)) return;
    refreshingQuality.add(bucket);
    try {
      const label = QUALITY_BUCKET_LABELS[bucket];
      if (bucket === 'lx') {
        const snapshot = await window.lxMusic.sources();
        S.sources = snapshot?.sources || [];
        S.activeSourceId = snapshot?.activeId || '';
        if (!S.sources.length) return notify('当前没有可查询的在线音源');
        notify('音源列表已刷新，实际音质以播放结果为准');
      } else {
        if (bucket === 'hw') {
          if (!S.huaweiStatus?.loggedIn) return notify('此版本未安装华为音乐接入模块');
          const result = await window.lxMusic.huaweiRefreshMembership();
          if (!result?.status) throw new Error();
          S.huaweiStatus = result.status;
        } else {
          if (!S.accountsStatus?.accounts?.[bucket]?.loggedIn) return notify('请先登录' + label);
          const rec = await window.lxMusic.accountsRefresh(bucket);
          S.accountsStatus = await window.lxMusic.accountsStatus();
          if (!rec?.loggedIn || rec.lastError || !rec.membershipVerified) return notify('会员权益未能核实，请稍后重试');
        }
        const options = qualityOptionsFor(bucket, entitlementTierForBucket(bucket));
        notify(label + '音质已刷新 · ' + options.map(o => o[2]).join('、'), 2500);
      }
    } catch (_) {
      notify('音质刷新失败，请检查登录状态和网络后重试');
    } finally {
      refreshingQuality.delete(bucket);
      if (S.currentView?.name === 'settings-playback') renderPlaybackSettings();
      updateDock();
      if (update) update();
    }
  }
  function openQualityMenu() {
    const bucket = activeQualityBucket();
    const curVal = qualityForBucket(bucket);
    const channelLabel = activeQualityChannelLabel(bucket);
    const qBtn = $('#quality-btn');
    if (qBtn) qBtn.title = `音质（当前通道：${channelLabel}）`;
    openAnchoredMenu(qBtn, qualityOptionsFor(bucket, entitlementTierForBucket(bucket)).map(([value, label]) => ({
      label,
      checked: curVal === value,
      action: () => { switchQuality(value, label, bucket); }
    })));
  }
  function openStyleMenu() {
    openAnchoredMenu($('#style-btn'), MINE_STYLES.map(([value, label]) => {
      const entry = {
        label,
        checked: S.styleName === value,
        action: () => {
          S.styleName = value;
          if (value === SMART_MODE_ID) updateSmartStage(false);
          saveStore(); pushStageMetadata();
          notify('动效：' + label + (value === SMART_MODE_ID && resolvedStyleLabel() ? ('（' + resolvedStyleLabel() + '）') : ''));
        }
      };
      if (value === SMART_MODE_ID) {
        const infoBtn = h('button', 'smart-info-btn', '!');
        infoBtn.type = 'button';
        infoBtn.setAttribute('aria-label', '什么是随声绘色');
        infoBtn.onclick = ev => { ev.stopPropagation(); openSmartStageInfoModal(); };
        entry.trailingNode = infoBtn;
      }
      return entry;
    }));
  }
  async function openComments() {
    if (!S.current) return;
    S.commentsOpen = true;
    pushStagePresentation();
    $('#comments-overlay').classList.remove('hidden');
    setBodyMode('comments');
    $('#comments-title').textContent = S.current.name || '评论';
    $('#comments-subtitle').textContent = (S.current.artist || S.current.singer || '') + ' · 正在读取…';
    const body = $('#comments-body');
    body.replaceChildren(h('div', 'search-status', '正在读取评论…'));
    const token = ++S.commentToken;
    try {
      const data = await getJson('/api/comments?source=' + encodeURIComponent(songSource(S.current) || '') +
        '&id=' + encodeURIComponent(S.current.id || '') + '&name=' + encodeURIComponent(S.current.name || '') +
        '&singer=' + encodeURIComponent(S.current.artist || S.current.singer || ''));
      if (token !== S.commentToken) return;
      $('#comments-subtitle').textContent = (S.current.artist || S.current.singer || '') + ' · ' + (data.platform || '网络平台');
      body.replaceChildren();
      body.appendChild(h('div', 'comment-notice', '评论来自' + (data.platform || '网络平台') + '，仅供浏览；发表评论请前往原平台。'));
      const total = Number(data.total || 0);
      if (data.hot && data.hot.length) {
        body.appendChild(h('div', 'comment-section-title', '热门评论'));
        data.hot.forEach(comment => body.appendChild(commentRow(comment)));
      }
      body.appendChild(h('div', 'comment-section-title', '最新评论'));
      if (!data.latest || !data.latest.length) body.appendChild(h('div', 'search-status', '还没有评论'));
      else data.latest.forEach(comment => body.appendChild(commentRow(comment)));
      body.appendChild(h('div', 'search-status', '共 ' + total + ' 条公开评论'));
    } catch (error) {
      if (token !== S.commentToken) return;
      const errWrap = h('div', 'search-status');
      errWrap.append(h('div', '', '评论读取失败：' + error.message));
      const retry = h('button', 'pill-btn accent', '重试');
      retry.type = 'button';
      retry.style.marginTop = '12px';
      retry.onclick = () => openComments();
      errWrap.appendChild(retry);
      body.replaceChildren(errWrap);
    }
  }
  function closeComments() {
    S.commentsOpen = false;
    pushStagePresentation();
    const overlay = $('#comments-overlay');
    overlay.classList.add('closing');
    setTimeout(() => {
      overlay.classList.add('hidden'); overlay.classList.remove('closing');
      setBodyMode(S.detailOpen ? 'detail' : 'tab');
      flushPageRefresh();
    }, 300);
  }
  function relativeTime(ms) {
    if (!Number.isFinite(ms) || ms <= 0) return '';
    const diff = Date.now() - ms;
    if (diff < 60000) return '刚刚';
    if (diff < 3600000) return Math.floor(diff / 60000) + ' 分钟前';
    if (diff < 86400000) return Math.floor(diff / 3600000) + ' 小时前';
    if (diff < 604800000) return Math.floor(diff / 86400000) + ' 天前';
    const date = new Date(ms);
    return date.getFullYear() + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
  }
  function commentRow(comment) {
    const row = h('div', 'comment-row');
    const avatar = h('div', 'comment-avatar');
    if (comment.avatar) avatar.style.backgroundImage = 'url("' + coverUrl(comment.avatar).replace(/"/g, '%22') + '")';
    else avatar.textContent = (comment.nick || '评')[0];
    const main = h('div', 'comment-main');
    const top = h('div', 'comment-top');
    top.appendChild(h('strong', '', comment.nick || '用户'));
    top.appendChild(h('time', '', relativeTime(comment.time)));
    main.append(top, h('p', '', (comment.content || '').trim() || '（图片评论）'));
    const meta = h('div', 'comment-meta');
    meta.appendChild(h('span', '', comment.location || ''));
    meta.appendChild(h('span', 'likes', Number(comment.liked) > 0 ? ('♥ ' + Number(comment.liked)) : '赞'));
    main.appendChild(meta);
    row.append(avatar, main);
    return row;
  }

  /* ---------------- modal / queue / sync ---------------- */
  function modal(content) {
    const backdrop = h('div', 'modal-backdrop');
    if (content) backdrop.appendChild(content);
    backdrop.addEventListener('click', event => {
      if (event.target === backdrop && !backdrop.dataset.busy) closeModal(backdrop);
    });
    $('#modal-root').appendChild(backdrop);
    return backdrop;
  }
  function closeModal(backdrop) {
    if (!backdrop || !backdrop.parentNode || backdrop.classList.contains('closing')) return;
    backdrop.style.pointerEvents = 'none';
    backdrop.classList.add('closing');
    setTimeout(() => { if (backdrop.parentNode) backdrop.remove(); }, 250);
  }
  async function applySwitchedPlatformSong(oldSong, candidate, contextOpts) {
    if (!oldSong || !candidate) return;
    const opts = contextOpts || {};
    const oldKey = identity(oldSong);
    const nextSongObj = Object.assign({}, candidate);
    if (!rawCoverOf(nextSongObj) && rawCoverOf(oldSong)) {
      nextSongObj.cover = rawCoverOf(oldSong);
      nextSongObj.coverUrl = rawCoverOf(oldSong);
    }
    if (oldSong.recommendReason && !nextSongObj.recommendReason) {
      nextSongObj.recommendReason = oldSong.recommendReason;
    }
    const wasCurrent = Boolean(S.current && identity(S.current) === oldKey);
    const wasPlayingOrRequested = Boolean(S.playing || S.playRequested);
    const resumePos = Math.max(0, Number(S.position) || 0);

    // 1) 若来自曲库歌单（内置/导入歌单、我喜欢的、最近播放），原地替换并立即持久化
    if (opts.mode === 'playlist' && opts.playlistView && Array.isArray(opts.playlistView.tracks)) {
      const view = opts.playlistView;
      const targetIdx = Number.isInteger(opts.index) && opts.index >= 0 && opts.index < view.tracks.length && identity(view.tracks[opts.index]) === oldKey
        ? opts.index
        : view.tracks.findIndex(item => identity(item) === oldKey);
      if (targetIdx >= 0) {
        view.tracks[targetIdx] = nextSongObj;
        view.tracks = view.tracks.filter((item, idx) => idx === targetIdx || identity(item) !== identity(nextSongObj));
        view.count = view.tracks.length;
        if (targetIdx === 0 && rawCoverOf(nextSongObj)) view.cover = rawCoverOf(nextSongObj);
        if (view.kind === 'favorites') {
          S.favorites = view.tracks.slice();
          saveStore();
          syncAllLikeStates();
          await persistFavoritesToLibrary(true);
        } else if (view.kind === 'recent') {
          S.recentlyPlayed = view.tracks.slice();
          saveStore();
        } else if (view.kind === 'builtin') {
          if (window.lxMusic && typeof window.lxMusic.replacePlaylistTrack === 'function') {
            const res = await window.lxMusic.replacePlaylistTrack({ playlistId: view.id, index: targetIdx, track: nextSongObj });
            if (res && res.ok === false && window.desktopWindow?.replaceBuiltInPlaylistTracks) {
              await window.desktopWindow.replaceBuiltInPlaylistTracks(view.id, view.tracks);
            } else if (res && Array.isArray(res.playlists)) {
              S.library = res.playlists;
            }
          } else if (window.desktopWindow?.replaceBuiltInPlaylistTracks) {
            const res = await window.desktopWindow.replaceBuiltInPlaylistTracks(view.id, view.tracks);
            if (res && Array.isArray(res.playlists)) S.library = res.playlists;
          }
          window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
        }
      }
    }

    // 2) 同步替换播放队列中的对应项（无论是从播放队列打开还是从歌单打开）
    let queueTouched = false;
    if (Array.isArray(S.queue) && S.queue.length) {
      if (opts.mode === 'queue' && Number.isInteger(opts.index) && opts.index >= 0 && opts.index < S.queue.length) {
        S.queue[opts.index] = nextSongObj;
        queueTouched = true;
      } else {
        S.queue.forEach((item, idx) => {
          if (identity(item) === oldKey) {
            S.queue[idx] = nextSongObj;
            queueTouched = true;
          }
        });
      }
    }
    if (queueTouched) savePlayback();

    // 3) 若正是当前选中/播放曲目，无缝切换到新平台版本并立即起播、刷新歌词与封面
    if (wasCurrent) {
      const nextQueue = S.queue.length ? S.queue : [nextSongObj];
      void playSong(nextSongObj, nextQueue, { autoPlay: true, startMs: wasPlayingOrRequested ? resumePos : 0 });
    } else if (opts.mode === 'standalone') {
      void playSong(nextSongObj, [nextSongObj], { autoPlay: true });
    }
    if (opts.mode !== 'playlist') {
      void persistAutoMatchedSong(oldSong, nextSongObj);
    }

    if (typeof opts.onReplaced === 'function') {
      try { opts.onReplaced(nextSongObj); } catch (_) {}
    }
    updateDock();
    notify('已切换为 ' + platformName(nextSongObj) + ' 版本「' + (nextSongObj.name || '') + '」');
  }

  function bestQualityLabel(song) {
    const qs = Array.isArray(song && song.qualitys) ? song.qualitys : [];
    const types = (song && song._types) || {};
    if (qs.includes('flac24bit') || types.flac24bit) return 'Hi-Res';
    if (qs.includes('flac') || types.flac || song?.sqHash) return 'FLAC';
    if (qs.includes('320k') || types['320k'] || song?.hqHash) return '320K';
    return '128K';
  }

  function openSwitchPlatformModal(song, contextOpts) {
    if (!song || song.source === 'local' || song.provider === 'local') {
      notify('本地音频不支持切换在线平台');
      return;
    }
    const backdrop = modal(null);
    const box = h('div', 'modal glass switch-platform-modal');
    box.appendChild(h('h2', '', '切换歌曲平台'));

    const curCard = h('div', 'sp-current-card');
    const curArt = h('div', 'sp-current-art');
    applyArtSurface(curArt, rawCoverOf(song), song.name || song.artist || '', 'music', identity(song));
    const curCopy = h('div', 'sp-current-copy');
    curCopy.append(
      h('strong', '', song.name || '未知歌曲'),
      h('small', '', (song.artist || song.singer || '未知歌手') + (song.album ? ' · ' + song.album : ''))
    );
    const curBadge = h('span', 'sp-source-tag', '当前 · ' + platformName(song));
    curCard.append(curArt, curCopy, curBadge);
    box.appendChild(curCard);

    const filterBar = h('div', 'sp-filter-bar');
    const filterItems = [
      ['all', '全部推荐'],
      ['hw', '华为音乐'],
      ['tx', 'QQ 音乐'],
      ['wy', '网易云'],
      ['kg', '酷狗'],
      ['kw', '酷我']
    ];
    let activeFilter = 'all';
    let candidates = [];
    let loading = true;
    let loadErr = '';
    const listHost = h('div', 'sp-cand-list');

    const renderCandidates = () => {
      listHost.replaceChildren();
      if (loading) {
        const spinRow = h('div', 'loading-row');
        spinRow.append(h('span', 'loading-spin'), h('span', '', '正在并发检索五大平台同名版本…'));
        listHost.appendChild(spinRow);
        return;
      }
      if (loadErr) {
        listHost.appendChild(h('div', 'empty-hint', '检索失败：' + loadErr));
        return;
      }
      const filtered = activeFilter === 'all'
        ? candidates
        : candidates.filter(cand => songSource(cand) === activeFilter);
      if (!filtered.length) {
        listHost.appendChild(h('div', 'empty-hint', activeFilter === 'all' ? '暂未检索到其他平台的同名可播版本' : '该平台暂未找到匹配版本，可切换「全部推荐」查看'));
        return;
      }
      const curKey = identity(song);
      filtered.forEach(cand => {
        const isCurrent = identity(cand) === curKey;
        const row = h('div', 'sp-cand-row' + (isCurrent ? ' is-current' : ''));
        const art = h('div', 'sp-cand-art');
        applyArtSurface(art, rawCoverOf(cand), cand.name || cand.artist || '', 'music', identity(cand));
        const badge = srcBadge(songSource(cand) || cand.source);
        if (badge) art.appendChild(badge);
        const copy = h('div', 'sp-cand-copy');
        copy.append(
          h('strong', '', cand.name || '未知歌曲'),
          h('small', '', (cand.artist || cand.singer || '未知歌手') + (cand.album ? ' · ' + cand.album : ''))
        );
        const meta = h('div', 'sp-cand-meta');
        const dur = durationOf(cand);
        if (dur > 0) meta.appendChild(h('span', 'sp-cand-dur', fmtTime(dur)));
        meta.appendChild(h('span', 'sp-quality-tag', bestQualityLabel(cand)));
        meta.appendChild(h('span', 'sp-source-tag', isCurrent ? ('当前 · ' + platformName(cand)) : platformName(cand)));
        row.append(art, copy, meta);
        row.onclick = async () => {
          closeModal(backdrop);
          await applySwitchedPlatformSong(song, cand, contextOpts);
        };
        listHost.appendChild(row);
      });
    };

    let fetchToken = 0;
    const fetchCandidates = async (targetFilter) => {
      const myToken = ++fetchToken;
      loading = true;
      loadErr = '';
      renderCandidates();
      try {
        if (!window.lxMusic || typeof window.lxMusic.platformCandidates !== 'function') {
          throw new Error('当前环境不支持跨平台检索');
        }
        const sources = targetFilter && targetFilter !== 'all' ? [targetFilter] : ['hw', 'tx', 'wy', 'kg', 'kw'];
        const list = await window.lxMusic.platformCandidates(song, sources);
        if (myToken !== fetchToken || !backdrop.isConnected) return;
        candidates = Array.isArray(list) ? list : [];
        loading = false;
        renderCandidates();
        void hydrateCovers(candidates, () => {
          if (myToken === fetchToken && backdrop.isConnected) renderCandidates();
        });
      } catch (error) {
        if (myToken !== fetchToken || !backdrop.isConnected) return;
        loading = false;
        loadErr = error && error.message ? error.message : String(error);
        renderCandidates();
      }
    };

    filterItems.forEach(([id, label]) => {
      const pill = h('button', 'sp-filter-pill' + (id === activeFilter ? ' active' : ''), label);
      pill.type = 'button';
      pill.onclick = () => {
        if (activeFilter === id && !loadErr) return;
        activeFilter = id;
        filterBar.querySelectorAll('.sp-filter-pill').forEach(node => node.classList.toggle('active', node.dataset.filterId === id));
        void fetchCandidates(id);
      };
      pill.dataset.filterId = id;
      filterBar.appendChild(pill);
    });

    const actions = h('div', 'modal-actions');
    const closeBtn = h('button', 'pill-btn', '关闭');
    closeBtn.type = 'button';
    closeBtn.onclick = () => closeModal(backdrop);
    actions.appendChild(closeBtn);

    box.append(filterBar, listHost, actions);
    backdrop.appendChild(box);
    renderCandidates();

    void fetchCandidates('all');
  }

  function openQueue() {
    const backdrop = modal(null);
    backdrop.classList.add('sheet-backdrop');
    const box = h('div', 'modal glass sheet');
    let sortMode = false;
    let dragFromIndex = -1;

    const headRow = h('div', 'sheet-sticky-head');
    const heading = h('h2', '', '播放队列');
    heading.style.margin = '0';
    const headActs = h('div', 'queue-actions');
    const sortToggleBtn = h('button', 'pill-btn', '排序');
    sortToggleBtn.type = 'button';
    const doneBtn = h('button', 'pill-btn', '完成');
    doneBtn.type = 'button';
    doneBtn.onclick = () => closeModal(backdrop);
    headActs.append(sortToggleBtn, doneBtn);
    headRow.append(heading, headActs);

    const hintEl = h('p', 'muted', '拖动歌曲行或点击上下箭头即可调整播放队列顺序');
    hintEl.style.margin = '0 0 10px';
    hintEl.style.fontSize = '12px';
    hintEl.style.display = 'none';

    const scrollBody = h('div', 'sheet-scroll-body');
    const listWrap = h('div', '');
    scrollBody.append(hintEl, listWrap);
    box.append(headRow, scrollBody);

    const syncQueueIndexToCurrent = () => {
      const curKey = S.current ? identity(S.current) : '';
      if (!curKey) { S.queueIndex = 0; return; }
      const idx = S.queue.findIndex(item => identity(item) === curKey);
      S.queueIndex = idx >= 0 ? idx : Math.max(0, Math.min(S.queueIndex, S.queue.length - 1));
    };

    const moveQueueItem = (fromIdx, toIdx) => {
      if (fromIdx === toIdx || fromIdx < 0 || toIdx < 0 || fromIdx >= S.queue.length || toIdx >= S.queue.length) return;
      const moved = S.queue.splice(fromIdx, 1)[0];
      S.queue.splice(toIdx, 0, moved);
      nextShuffleKey = '';
      syncQueueIndexToCurrent();
      if (typeof cancelAutoMix === 'function') cancelAutoMix();
      if (typeof refreshAutoMixPlan === 'function') refreshAutoMixPlan();
      savePlayback();
      renderQueueList();
    };

    const removeQueueItem = (index) => {
      if (index < 0 || index >= S.queue.length) return;
      const target = S.queue[index];
      const wasCurrent = S.current && identity(target) === identity(S.current) && index === S.queueIndex;
      S.queue.splice(index, 1);
      nextShuffleKey = '';
      if (typeof cancelAutoMix === 'function') cancelAutoMix();
      if (!S.queue.length) {
        S.queueIndex = 0;
        S.current = null;
        try { audio.pause(); audio.removeAttribute('src'); audio.load(); } catch (_) {}
        setPlaying(false);
        updateDock();
      } else if (wasCurrent) {
        const nextIdx = Math.min(index, S.queue.length - 1);
        S.queueIndex = nextIdx;
        playSong(S.queue[nextIdx], S.queue, { autoPlay: S.playing });
      } else {
        syncQueueIndexToCurrent();
        if (typeof refreshAutoMixPlan === 'function') refreshAutoMixPlan();
        savePlayback();
      }
      notify('已从播放队列移除「' + (target?.name || '歌曲') + '」');
      renderQueueList();
    };

    sortToggleBtn.onclick = () => {
      sortMode = !sortMode;
      sortToggleBtn.textContent = sortMode ? '完成排序' : '排序';
      sortToggleBtn.classList.toggle('accent', sortMode);
      hintEl.style.display = sortMode ? 'block' : 'none';
      renderQueueList();
    };

    const renderQueueList = () => {
      listWrap.replaceChildren();
      const roamSingle = S.roamMode && S.current;
      sortToggleBtn.style.display = (!roamSingle && S.queue.length > 1) ? '' : 'none';
      if (roamSingle) {
        hintEl.style.display = 'none';
        const banner = h('div', 'roam-queue-banner');
        banner.append(h('span', 'roam-dot'), h('span', '', '随心听模式 · 无限推荐，点击下一首即可持续发现'));
        listWrap.appendChild(banner);
        const song = S.current;
        const songKey = identity(song);
        const isOnline = song && song.source !== 'local' && song.provider !== 'local';
        const row = h('div', 'queue-row playing');
        if (songKey) row.dataset.songKey = songKey;
        const art = h('div', 'art');
        applyArtSurface(art, rawCoverOf(song), song.name || song.artist || '', 'music', songKey);
        const badge = srcBadge(songSource(song) || song.source);
        if (badge) art.appendChild(badge);
        const copy = h('div', 'copy');
        copy.appendChild(h('strong', '', song.name || '未知歌曲'));
        copy.appendChild(h('small', '', (song.artist || song.singer || '未知歌手') + (isOnline ? ' · ' + platformName(song) : '')));
        const rowActs = h('div', 'queue-actions');
        const likeBtn = h('button', 'row-act row-like');
        likeBtn.type = 'button';
        if (songKey) likeBtn.dataset.likeKey = songKey;
        renderLikeButton(likeBtn, isFavorite(song), false);
        likeBtn.onclick = event => {
          event.stopPropagation();
          toggleFavorite(song);
          renderLikeButton(likeBtn, isFavorite(song), true);
        };
        rowActs.appendChild(likeBtn);
        row.append(art, copy, rowActs);
        row.onclick = () => { closeModal(backdrop); openDetail(); };
        row.oncontextmenu = event => {
          event.preventDefault();
          openSongContextMenu(event, song, { allowDislike: true, hidePlayNext: true });
        };
        listWrap.appendChild(row);
        return;
      }
      if (!S.queue.length) {
        hintEl.style.display = 'none';
        listWrap.appendChild(h('p', 'muted', '队列还是空的，先播放一首歌。'));
        return;
      }
      S.queue.forEach((song, index) => {
        const songKey = identity(song);
        const isOnline = song && song.source !== 'local' && song.provider !== 'local';
        const row = h('div', 'queue-row' + (index === S.queueIndex ? ' playing' : ''));
        if (songKey) row.dataset.songKey = songKey;
        if (sortMode && S.queue.length > 1) {
          row.appendChild(h('span', 'manual-order-handle sortable-handle', '≡'));
        }
        const art = h('div', 'art');
        applyArtSurface(art, rawCoverOf(song), song.name || song.artist || '', 'music', songKey);
        const badge = srcBadge(songSource(song) || song.source);
        if (badge) art.appendChild(badge);
        const copy = h('div', 'copy');
        copy.appendChild(h('strong', '', song.name || '未知歌曲'));
        copy.appendChild(h('small', '', (song.artist || song.singer || '未知歌手') + (isOnline ? ' · ' + platformName(song) : '')));
        const rowActs = h('div', 'queue-actions');
        if (sortMode) {
          const upBtn = h('button', 'row-act', '↑');
          upBtn.type = 'button';
          upBtn.title = '上移一位';
          upBtn.disabled = index === 0;
          upBtn.onclick = event => { event.stopPropagation(); moveQueueItem(index, index - 1); };
          const downBtn = h('button', 'row-act', '↓');
          downBtn.type = 'button';
          downBtn.title = '下移一位';
          downBtn.disabled = index >= S.queue.length - 1;
          downBtn.onclick = event => { event.stopPropagation(); moveQueueItem(index, index + 1); };
          rowActs.append(upBtn, downBtn);
        } else {
          if (isOnline) {
            const switchBtn = h('button', 'row-act row-switch');
            switchBtn.type = 'button';
            switchBtn.setAttribute('aria-label', '切换歌曲平台');
            switchBtn.title = '切换歌曲平台';
            switchBtn.appendChild(svgIcon('switchPlatform'));
            switchBtn.onclick = event => {
              event.stopPropagation();
              openSwitchPlatformModal(song, {
                mode: 'queue',
                index,
                onReplaced: () => { if (backdrop.isConnected) renderQueueList(); }
              });
            };
            rowActs.appendChild(switchBtn);
          }
          const likeBtn = h('button', 'row-act row-like');
          likeBtn.type = 'button';
          if (songKey) likeBtn.dataset.likeKey = songKey;
          renderLikeButton(likeBtn, isFavorite(song), false);
          likeBtn.onclick = event => {
            event.stopPropagation();
            toggleFavorite(song);
            renderLikeButton(likeBtn, isFavorite(song), true);
          };
          rowActs.appendChild(likeBtn);
          if (index !== S.queueIndex) {
            const nextBtn = h('button', 'row-act row-play-next');
            nextBtn.type = 'button';
            nextBtn.setAttribute('aria-label', '下一首播放');
            nextBtn.title = '下一首播放';
            nextBtn.appendChild(svgIcon('playNext'));
            nextBtn.onclick = event => {
              event.stopPropagation();
              playNextSong(song);
              if (backdrop.isConnected) renderQueueList();
            };
            rowActs.appendChild(nextBtn);
          }
        }
        const delBtn = h('button', 'row-act');
        delBtn.type = 'button';
        delBtn.setAttribute('aria-label', '从队列移除');
        delBtn.title = '从队列移除';
        delBtn.appendChild(svgIcon('trash'));
        delBtn.onclick = event => {
          event.stopPropagation();
          removeQueueItem(index);
        };
        rowActs.appendChild(delBtn);
        row.append(art, copy, rowActs);
        row.onclick = () => { if (sortMode) return; S.queueIndex = index; playSong(song, S.queue); closeModal(backdrop); };
        row.oncontextmenu = event => {
          event.preventDefault();
          openSongContextMenu(event, song, {
            hidePlayNext: index === S.queueIndex,
            removeLabel: '从队列移除',
            onRemove: () => removeQueueItem(index),
            onPlay: () => { S.queueIndex = index; playSong(song, S.queue); closeModal(backdrop); }
          });
        };
        listWrap.appendChild(row);
      });
    };
    renderQueueList();
    installSortableList(listWrap, {
      rowSelector: '.queue-row',
      handleSelector: '.sortable-handle',
      isEnabled: () => S.queue.length > 1,
      onMove: (from, to) => moveQueueItem(from, to)
    });
    backdrop.appendChild(box);
    void hydrateCovers(S.queue);
    requestAnimationFrame(() => {
      const currentRow = box.querySelector('.queue-row.playing');
      if (currentRow) currentRow.scrollIntoView({ block: 'center', behavior: 'smooth' });
    });
  }
  let activeSongCtxCleanup = null;
  function closeSongContextMenu() {
    if (typeof activeSongCtxCleanup === 'function') {
      const fn = activeSongCtxCleanup;
      activeSongCtxCleanup = null;
      fn();
    }
  }
  function openSongContextMenu(event, song, opts) {
    closeSongContextMenu();
    if (!song) return;
    const isOnline = song.source !== 'local' && song.provider !== 'local';
    const menu = h('div', 'song-ctx-menu glass popover');
    const addItem = (label, fn, extraClass) => {
      const btn = h('button', 'song-ctx-item' + (extraClass ? ' ' + extraClass : ''), label);
      btn.type = 'button';
      btn.onclick = e => { e.stopPropagation(); closeSongContextMenu(); fn(); };
      menu.appendChild(btn);
    };
    if (typeof opts?.onPlay === 'function') addItem('立即播放', opts.onPlay);
    if (!opts?.hidePlayNext) addItem('下一首播放', () => playNextSong(song));
    addItem(isFavorite(song) ? '取消收藏' : '收藏到我喜欢的', () => {
      toggleFavorite(song);
      if (typeof opts?.onLikeChanged === 'function') opts.onLikeChanged(song, isFavorite(song));
    });
    addItem('添加到歌单…', () => openAddMenu(song, opts));
    if (isOnline) addItem('下载歌曲', () => downloadCurrent(song));
    if (opts?.allowDislike || !isSongInUserLibrary(song)) {
      addItem('不感兴趣', () => dislikeSong(song));
    }
    if (splitArtists(song.artist || song.singer).length) {
      addItem('屏蔽歌手', () => requestBlockArtistForSong(song));
    }
    if (typeof opts?.onRemove === 'function') addItem(opts.removeLabel || '从歌单移除', () => opts.onRemove(song), 'danger');
    document.body.appendChild(menu);
    const rect = menu.getBoundingClientRect();
    const x = Math.max(8, Math.min(window.innerWidth - rect.width - 8, (event?.clientX || 120)));
    const y = Math.max(8, Math.min(window.innerHeight - rect.height - 8, (event?.clientY || 120)));
    menu.style.left = x + 'px';
    menu.style.top = y + 'px';
    const onPointerDown = e => { if (!menu.contains(e.target)) closeSongContextMenu(); };
    const onKeyDown = e => { if (e.key === 'Escape') closeSongContextMenu(); };
    setTimeout(() => {
      document.addEventListener('pointerdown', onPointerDown, true);
      document.addEventListener('keydown', onKeyDown, true);
    }, 0);
    activeSongCtxCleanup = () => {
      document.removeEventListener('pointerdown', onPointerDown, true);
      document.removeEventListener('keydown', onKeyDown, true);
      menu.remove();
    };
  }
  function isAddTargetPlaylist(playlist) {
    if (!playlist || playlist.isFavorite === true) return false;
    if (playlist.kind && playlist.kind !== 'lx') return false;
    const rawIds = [String(playlist.id || ''), String(playlist.portableId || '')];
    for (const raw of rawIds) {
      const id = raw.trim().toLowerCase();
      if (!id) continue;
      if (id === 'huawei-favorites' || id === 'huawei-recent') return false;
      if (id.endsWith(':fav') || id.endsWith(':recent')) return false;
    }
    return true;
  }
  function openAddMenu(song, opts) {
    if (!song) return;
    const backdrop = modal(null);
    backdrop.classList.add('sheet-backdrop');
    const box = h('div', 'modal glass add-playlist-sheet');
    let selectedPlatform = '';

    const allTargets = (S.library || []).filter(isAddTargetPlaylist);
    const platformMeta = (pid) => {
      if (pid === 'lm') return { id: 'lm', name: 'LxMine 本地歌单', icon: './lxmine/logo-lm.png' };
      const info = ACCOUNT_PLATFORM_INFO[pid];
      return { id: pid, name: (info && info.name) || pid, icon: (info && info.icon) || './lxmine/logo-lm.png' };
    };
    const playlistsFor = (pid) => allTargets.filter(pl => platformOfPlaylist(pl) === pid);
    const onKeyDown = (event) => {
      if (event.key === 'Escape' && selectedPlatform) {
        event.preventDefault();
        event.stopImmediatePropagation();
        selectedPlatform = '';
        renderStep();
      }
    };
    window.addEventListener('keydown', onKeyDown, true);
    const cleanupAndClose = () => {
      window.removeEventListener('keydown', onKeyDown, true);
      closeModal(backdrop);
    };
    backdrop.addEventListener('click', event => {
      if (event.target === backdrop) {
        window.removeEventListener('keydown', onKeyDown, true);
      }
    });

    const head = h('div', 'ap-head');
    const body = h('div', 'ap-body');
    // 严格复用 #back-btn 同款沉浸光感液态玻璃返回球（icon-btn glass light + ic_back）
    const backBtn = iconButton('back', '返回选择平台', () => {
      if (!selectedPlatform) return;
      navigateStep('', 'back');
    }, 'ap-back-btn back-off');
    backBtn.setAttribute('aria-hidden', 'true');
    backBtn.tabIndex = -1;
    const copy = h('div', 'ap-head-copy');
    const titleEl = h('h2', '', '添加到歌单');
    const subEl = h('p', 'muted', '');
    copy.append(titleEl, subEl);
    const closeBtn = h('button', 'ap-close-btn', '关闭');
    closeBtn.type = 'button';
    closeBtn.onclick = () => cleanupAndClose();
    head.append(backBtn, copy, closeBtn);
    box.append(head, body);

    const songTitle = song.name || '未知歌曲';
    const songArtist = song.singer || song.artist || '';
    let activePane = null;
    let stepTimer = null;

    function buildStepPane(pid) {
      const pane = h('div', 'ap-step-pane');
      if (!pid) {
        const order = ['lm', ...ACCOUNT_PLATFORM_ORDER];
        order.forEach(itemPid => {
          const lists = playlistsFor(itemPid);
          const logged = itemPid === 'lm' || isPlatformLoggedIn(itemPid);
          if (itemPid !== 'lm' && !logged && lists.length === 0) return;
          const meta = platformMeta(itemPid);
          const card = h('button', 'ap-platform-row');
          card.type = 'button';
          const iconWrap = h('span', 'ap-plat-icon');
          const img = document.createElement('img');
          img.src = meta.icon;
          img.alt = '';
          iconWrap.appendChild(img);
          const infoCopy = h('span', 'ap-row-copy');
          infoCopy.append(
            h('strong', '', meta.name),
            h('small', '', lists.length > 0
              ? (itemPid === 'lm' ? `${lists.length} 个自建歌单` : `${lists.length} 个歌单 · 支持云端双向同步`)
              : (itemPid === 'lm' ? '暂无自建歌单，可先在曲库新建' : '暂无可添加歌单，可先在曲库新建或同步'))
          );
          const arrow = h('span', 'ap-arrow', '›');
          card.append(iconWrap, infoCopy, arrow);
          card.onclick = () => navigateStep(itemPid, 'forward');
          pane.appendChild(card);
        });
        return pane;
      }

      const lists = playlistsFor(pid);
      if (!lists.length) {
        const empty = h('div', 'ap-empty');
        const img = document.createElement('img');
        img.src = platformMeta(pid).icon;
        img.alt = '';
        empty.append(
          img,
          h('strong', '', `「${platformMeta(pid).name}」下暂无可添加的歌单`),
          h('p', 'muted', '（已自动过滤收藏与最近播放，可在曲库对应平台中新建或同步歌单）')
        );
        const backPill = h('button', 'pill-btn accent', '返回选择其他平台');
        backPill.type = 'button';
        backPill.onclick = () => navigateStep('', 'back');
        empty.appendChild(backPill);
        pane.appendChild(empty);
        return pane;
      }

      const key = identity(song);
      lists.forEach(playlist => {
        const row = h('button', 'ap-playlist-row');
        row.type = 'button';
        const coverBox = h('span', 'ap-pl-cover');
        const coverUrl = String(playlist.customCover || playlist.cover || '').trim();
        if (coverUrl) {
          const img = document.createElement('img');
          img.src = coverUrl;
          img.alt = '';
          img.onerror = () => { img.remove(); };
          coverBox.appendChild(img);
        } else {
          coverBox.appendChild(h('span', 'ap-pl-glyph', '♪'));
        }
        const infoCopy = h('span', 'ap-row-copy');
        infoCopy.append(
          h('strong', '', playlist.name || '未命名歌单'),
          h('small', '', `${playlist.trackCount || (Array.isArray(playlist.tracks) ? playlist.tracks.length : 0)} 首歌曲`)
        );
        const exists = Array.isArray(playlist.tracks) && playlist.tracks.some(t => identity(t) === key);
        const tag = h('span', 'ap-action-tag' + (exists ? ' exists' : ''), exists ? '已在歌单' : '添加');
        row.append(coverBox, infoCopy, tag);
        row.onclick = async () => {
          try {
            await window.desktopWindow.addBuiltInPlaylistTrack(playlist.id, song);
            const cloudRes = window.lxMusic?.accountsPlaylistSong
              ? await window.lxMusic.accountsPlaylistSong({ playlistId: playlist.id, song, add: true }).catch(e => ({ ok: false, note: e.message }))
              : null;
            window.lxMusic?.syncTriggerAuto?.().catch?.(() => {});
            const fromSearch = !!S.searchOpen || (S.current && identity(S.current) === key && S.playingFromSearch);
            if (key && fromSearch) {
              const target = { type: 'builtin', id: playlist.id, name: playlist.name };
              S.searchAddedPlaylistMap[key] = target;
              if (S.current && identity(S.current) === key && S.playingFromSearch) {
                void switchSearchQueueToTarget(key, target);
              }
            }
            const suffix = cloudRes && cloudRes.cloudSynced ? '（已双向同步至平台云端）' : (cloudRes && cloudRes.note ? `（${cloudRes.note}）` : '');
            cleanupAndClose();
            notify('已添加到「' + playlist.name + '」' + suffix);
            await loadHome(true);
          } catch (error) { notify('添加失败：' + error.message); }
        };
        pane.appendChild(row);
      });
      return pane;
    }

    function navigateStep(nextPid, dir) {
      selectedPlatform = nextPid || '';
      const hasBack = !!selectedPlatform;
      backBtn.classList.toggle('back-off', !hasBack);
      backBtn.setAttribute('aria-hidden', hasBack ? 'false' : 'true');
      backBtn.tabIndex = hasBack ? 0 : -1;
      titleEl.textContent = hasBack ? platformMeta(selectedPlatform).name : '添加到歌单';
      subEl.textContent = hasBack
        ? `选择要加入的歌单 · ${songTitle}`
        : `先选择平台 · ${songTitle}${songArtist ? ' - ' + songArtist : ''}`;
      if (dir) {
        copy.classList.remove('ap-copy-swap');
        void copy.offsetWidth;
        copy.classList.add('ap-copy-swap');
      }

      const nextPane = buildStepPane(selectedPlatform);
      if (stepTimer) { clearTimeout(stepTimer); stepTimer = null; }
      if (!activePane || !dir) {
        body.replaceChildren(nextPane);
        activePane = nextPane;
      } else {
        const prevPane = activePane;
        prevPane.classList.add('ap-pane-leaving', dir === 'forward' ? 'ap-leave-left' : 'ap-leave-right');
        nextPane.classList.add(dir === 'forward' ? 'ap-enter-right' : 'ap-enter-left');
        body.appendChild(nextPane);
        body.scrollTop = 0;
        activePane = nextPane;
        stepTimer = setTimeout(() => {
          stepTimer = null;
          if (prevPane.parentNode === body) prevPane.remove();
          nextPane.classList.remove('ap-enter-right', 'ap-enter-left');
        }, 290);
      }
      if (window.LxGlass && typeof window.LxGlass.refresh === 'function') {
        requestAnimationFrame(() => {
          window.LxGlass.refresh();
          setTimeout(() => window.LxGlass && window.LxGlass.refresh && window.LxGlass.refresh(), 220);
        });
      }
    }

    const renderStep = () => navigateStep(selectedPlatform, 'back');
    navigateStep('', '');
    backdrop.appendChild(box);
  }
  function openAudioFxSheet(onChanged) {
    const backdrop = modal(null);
    backdrop.classList.add('sheet-backdrop');
    const box = h('div', 'modal glass sheet');
    const head = h('div', 'sheet-sticky-head');
    const titleCol = h('div', '');
    const title = h('h2', '', '音效');
    title.style.margin = '0';
    const summaryEl = h('small', '', audioFxSummary());
    summaryEl.style.color = 'var(--accent)';
    summaryEl.style.fontSize = '12px';
    titleCol.append(title, summaryEl);
    const doneBtn = h('button', 'pill-btn', '完成');
    doneBtn.type = 'button';
    doneBtn.onclick = () => closeModal(backdrop);
    head.append(titleCol, doneBtn);
    const editorWrap = h('div', 'sheet-scroll-body');
    editorWrap.appendChild(buildAudioFxEditor(() => {
      summaryEl.textContent = audioFxSummary();
      if (typeof onChanged === 'function') onChanged();
    }));
    box.append(head, editorWrap);
    backdrop.appendChild(box);
  }
  function openSleepTimerSheet(onChanged) {
    const backdrop = modal(null);
    backdrop.classList.add('sheet-backdrop');
    const box = h('div', 'modal glass sheet');
    const head = h('div', 'sheet-sticky-head');
    const titleCol = h('div', '');
    const title = h('h2', '', '定时关闭');
    title.style.margin = '0';
    const statusEl = h('small', '', '');
    statusEl.style.fontSize = '12px';
    titleCol.append(title, statusEl);
    const doneBtn = h('button', 'pill-btn', '完成');
    doneBtn.type = 'button';
    doneBtn.onclick = () => closeModal(backdrop);
    head.append(titleCol, doneBtn);
    const body = h('div', 'sheet-scroll-body');
    box.append(head, body);

    const renderSleep = () => {
      body.replaceChildren();
      if (S.sleepMode === 'off') {
        statusEl.textContent = '当前未开启定时关闭';
        statusEl.style.color = 'var(--muted)';
        delete statusEl.dataset.sleepLive;
      } else if (S.sleepMode === 'song') {
        statusEl.textContent = '将在本首歌曲播放完成后自动暂停';
        statusEl.style.color = 'var(--accent)';
        delete statusEl.dataset.sleepLive;
      } else {
        statusEl.textContent = S.sleepRemainingText || '已开启';
        statusEl.style.color = 'var(--accent)';
        statusEl.dataset.sleepLive = '1';
      }
      const panel = h('div', 'more-sheet-panel');
      const chips = h('div', 'sleep-chip-wrap');
      [['off', '关闭', 0], ['song', '本首播完', -1], ['10', '10 分钟', 10], ['30', '30 分钟', 30], ['45', '45 分钟', 45], ['60', '60 分钟', 60], ['90', '90 分钟', 90]].forEach(([id, label, mins]) => {
        const c = h('button', 'sleep-chip' + (S.sleepMode === id ? ' active' : ''), label);
        c.type = 'button';
        c.onclick = () => {
          setSleepTimer(id, mins);
          renderSleep();
          if (typeof onChanged === 'function') onChanged();
        };
        chips.appendChild(c);
      });
      panel.appendChild(chips);
      const customRow = h('div', 'sleep-custom-row');
      const input = h('input'); input.type = 'number'; input.min = '1'; input.max = '480'; input.placeholder = '自定义分钟（1–480）';
      const setBtn = h('button', 'pill-btn accent', '设定');
      setBtn.type = 'button';
      setBtn.onclick = () => {
        const mins = parseInt(input.value, 10);
        if (mins >= 1 && mins <= 480) {
          setSleepTimer('custom', mins);
          input.value = '';
          renderSleep();
          if (typeof onChanged === 'function') onChanged();
        } else {
          notify('请输入 1–480 之间的分钟数');
        }
      };
      customRow.append(input, setBtn);
      panel.appendChild(customRow);
      const finRow = h('div', 'sleep-inline-row');
      const finCopy = h('div', 'sleep-inline-copy');
      finCopy.append(h('strong', '', '倒计时结束后播完整首'), h('small', '', '开启后等待当前歌曲自然播完再暂停'));
      const finSw = h('button', 'switch' + (S.sleepFinishSong ? ' on' : ''));
      finSw.type = 'button'; finSw.setAttribute('aria-label', '倒计时结束后播完整首');
      finSw.onclick = () => {
        S.sleepFinishSong = !S.sleepFinishSong;
        saveStore();
        renderSleep();
        if (typeof onChanged === 'function') onChanged();
      };
      finRow.append(finCopy, finSw);
      panel.appendChild(finRow);
      body.appendChild(panel);
    };
    renderSleep();
    backdrop.appendChild(box);
  }
  function openPlaybackMoreSheet() {
    const backdrop = modal(null);
    backdrop.classList.add('sheet-backdrop');
    const box = h('div', 'modal glass sheet');
    const sheetHeadRow = h('div', 'sheet-sticky-head');
    const heading = h('h2', '', '更多');
    heading.style.margin = '0';
    const doneBtn = h('button', 'pill-btn', '完成');
    doneBtn.type = 'button';
    doneBtn.onclick = () => closeModal(backdrop);
    sheetHeadRow.append(heading, doneBtn);
    box.appendChild(sheetHeadRow);

    const bodyHost = h('div', 'sheet-scroll-body');
    box.appendChild(bodyHost);

    const renderSheet = () => {
      bodyHost.replaceChildren();
      const song = S.current;
      const liked = song && isFavorite(song);
      const inLibrary = isSongInUserLibrary(song);
      const curQBucket = activeQualityBucket();
      const curQVal = qualityForBucket(curQBucket);
      const curQBucketLabel = QUALITY_BUCKET_LABELS[curQBucket] || '第三方音源';
      const qualityLabel = qualityLabelFor(curQBucket, curQVal);
      const artistRaw = song && (song.artist || song.singer || '');
      const artistDisplay = (artistRaw && artistRaw !== '未知歌手') ? artistRaw : '未知艺人';
      const albumDisplay = (song && (song.album || song.albumName)) || (song && song.name) || '当前单曲';
      const sleepTrailing = S.sleepMode === 'off' ? '未开启' : S.sleepMode === 'song' ? '播完本首关闭' : (S.sleepRemainingText || '已开启');

      if (song) {
        const songHead = h('div', 'more-sheet-head');
        const art = h('div', 'more-sheet-art');
        applyArtSurface(art, rawCoverOf(song), song.name || artistDisplay, 'music', identity(song));
        const copy = h('div', 'more-sheet-copy');
        copy.append(
          h('strong', '', song.name || '尚未播放'),
          h('small', '', artistDisplay + (song.album || song.albumName ? (' · ' + (song.album || song.albumName)) : ''))
        );
        songHead.append(art, copy);
        bodyHost.appendChild(songHead);
      }

      const group = h('div', 'more-sheet-group');
      const addItem = ({ icon, title, subtitle, trailing, accent, heartActive, chevron, sleepLive, infoLabel, onInfo, onClick }) => {
        const btn = h('button', 'more-sheet-row' + (heartActive ? ' is-heart' : (accent ? ' is-accent' : '')));
        btn.type = 'button';
        btn.appendChild(svgIcon(icon));
        const copy = h('div', 'more-sheet-row-copy');
        if (typeof onInfo === 'function') {
          const titleWrap = h('div', 'more-sheet-title-wrap');
          titleWrap.appendChild(h('strong', '', title));
          const infoBtn = h('span', 'smart-info-btn', '!');
          infoBtn.setAttribute('role', 'button');
          infoBtn.setAttribute('tabindex', '0');
          infoBtn.setAttribute('aria-label', infoLabel || (title + '说明'));
          infoBtn.onclick = ev => { ev.stopPropagation(); ev.preventDefault(); onInfo(); };
          titleWrap.appendChild(infoBtn);
          copy.appendChild(titleWrap);
        } else {
          copy.appendChild(h('strong', '', title));
        }
        if (subtitle) copy.appendChild(h('small', '', subtitle));
        btn.appendChild(copy);
        if (trailing) {
          const t = h('span', 'more-sheet-trailing', trailing);
          if (sleepLive) t.dataset.sleepLive = '1';
          btn.appendChild(t);
        }
        if (chevron) {
          const chev = h('span', 'more-sheet-trailing', '›');
          chev.style.fontSize = '18px';
          chev.style.lineHeight = '1';
          btn.appendChild(chev);
        }
        btn.onclick = onClick;
        group.appendChild(btn);
        return btn;
      };

      // 1. 添加至歌单
      addItem({
        icon: 'plus', title: '添加至歌单',
        onClick: () => { if (!song) return notify('请先播放歌曲'); closeModal(backdrop); openAddMenu(song); }
      });
      // 2. 切换歌曲平台（三端统一排序）
      if (song && song.source !== 'local' && song.provider !== 'local') {
        addItem({
          icon: 'switchPlatform', title: '切换歌曲平台',
          subtitle: '当前：' + platformName(song) + ' · 搜索华为 / QQ / 网易云 / 酷狗 / 酷我同名版本',
          trailing: platformName(song),
          onClick: () => {
            closeModal(backdrop);
            openSwitchPlatformModal(song, { mode: 'queue', index: S.queueIndex });
          }
        });
      }
      // 3. 评论
      addItem({
        icon: 'comment', title: '评论',
        onClick: () => { if (!song) return notify('请先播放歌曲'); closeModal(backdrop); openComments(); }
      });
      // 4. 收藏
      addItem({
        icon: liked ? 'heartFill' : 'heart',
        title: liked ? '已收藏' : '收藏',
        heartActive: !!liked,
        onClick: () => { if (!song) return notify('请先播放歌曲'); toggleFavorite(song); renderSheet(); }
      });
      // 5. 下载歌曲
      addItem({
        icon: 'download', title: '下载歌曲',
        subtitle: song && (song.source === 'local' || song.provider === 'local') ? '当前已是本地音频' : `按当前音质（${qualityLabel}）下载保存`,
        onClick: () => { if (!song) return notify('请先播放歌曲'); closeModal(backdrop); downloadCurrent(song); }
      });
      // 6. 音质（按当前实际播放的官方平台或第三方音源与账号真实会员等级过滤可选音质）
      const qualityOptions = qualityOptionsFor(curQBucket, entitlementTierForBucket(curQBucket));
      const qualitySelectLabel = qualityLabel;
      const channelDesc = activeQualityChannelLabel(curQBucket);
      const qualityItem = h('div', 'more-sheet-row');
      qualityItem.appendChild(svgIcon('music'));
      const qualityCopy = h('div', 'more-sheet-row-copy');
      qualityCopy.appendChild(h('strong', '', '音质'));
      qualityCopy.appendChild(h('small', '', `当前通道：${channelDesc}`));
      const qualityTrigger = h('button', 'setting-select-trigger glass light');
      qualityTrigger.type = 'button';
      qualityTrigger.setAttribute('aria-label', `音质（${channelDesc}）`);
      qualityTrigger.appendChild(h('span', 'value', qualitySelectLabel));
      const openMoreQualityMenu = ev => {
        if (ev) ev.stopPropagation();
        openAnchoredMenu(qualityTrigger, qualityOptions.map(([value, label]) => ({
          label,
          checked: curQVal === value,
          action: async () => {
            await switchQuality(value, label, curQBucket);
            if (bodyHost.isConnected && !backdrop.classList.contains('closing')) renderSheet();
          }
        })));
      };
      const refreshQuality = iconButton('refresh', '刷新音质', ev => {
        ev.stopPropagation();
        refreshQualityOptions(curQBucket, () => {
          if (bodyHost.isConnected && !backdrop.classList.contains('closing')) renderSheet();
        });
      });
      qualityTrigger.onclick = openMoreQualityMenu;
      qualityItem.onclick = openMoreQualityMenu;
      qualityItem.append(qualityCopy, refreshQuality, qualityTrigger);
      group.appendChild(qualityItem);

      // 6. 音效（独立原生窗口）
      const fxNorm = window.LxMineAudioFx ? window.LxMineAudioFx.normalizeConfig(S.audioFx) : S.audioFx;
      addItem({
        icon: 'sparkle', title: '音效',
        subtitle: '16 种风格预设 · 5 段均衡器 · 空间环绕与混响',
        trailing: audioFxSummary(fxNorm),
        accent: !!(fxNorm && fxNorm.active),
        chevron: true,
        onClick: () => openAudioFxSheet(() => renderSheet())
      });
      // 6.5 自组声场（多设备协同空间声场）
      if (window.LxMineSoundfieldUI) {
        addItem({
          icon: 'roam', title: '自组声场 Beta',
          subtitle: '将局域网多台设备组成 2.0 / 2.1 / 环绕空间声场',
          trailing: window.LxMineSoundfieldUI.summaryText(),
          accent: window.LxMineSoundfieldUI.isActive(),
          chevron: true,
          onClick: () => window.LxMineSoundfieldUI.openStudioModal(() => renderSheet())
        });
      }

      // 7. 查看艺人
      addItem({
        icon: 'search', title: '查看艺人：' + artistDisplay,
        onClick: () => { closeModal(backdrop); viewCurrentArtist(); }
      });
      // 8. 查看专辑
      addItem({
        icon: 'library', title: '查看专辑：' + albumDisplay,
        onClick: () => { closeModal(backdrop); viewCurrentAlbum(); }
      });
      // 9. 混韵天成（直控开关）
      const mixOn = !!S.autoMixEnabled;
      const mixItem = h('div', 'more-sheet-row' + (mixOn ? ' is-accent' : ''));
      mixItem.appendChild(svgIcon('styleWand'));
      const mixCopy = h('div', 'more-sheet-row-copy');
      const mixTitleWrap = h('div', 'more-sheet-title-wrap');
      mixTitleWrap.appendChild(h('strong', '', '混韵天成'));
      const mixInfoBtn = h('button', 'smart-info-btn', '!');
      mixInfoBtn.type = 'button';
      mixInfoBtn.setAttribute('aria-label', '混韵天成说明');
      mixInfoBtn.title = '混韵天成说明';
      mixInfoBtn.onclick = ev => { ev.stopPropagation(); openPlayTransitionInfoModal(); };
      mixTitleWrap.appendChild(mixInfoBtn);
      mixCopy.append(
        mixTitleWrap,
        h('small', '', mixOn ? (S.autoMixPreview || '自动分析前后首节奏与尾奏/前奏，平滑衔接下一首') : '自动分析队列相邻歌曲的节奏与尾奏/前奏，平滑衔接下一首')
      );
      const mixSw = h('button', 'switch' + (mixOn ? ' on' : ''));
      mixSw.type = 'button';
      mixSw.setAttribute('aria-label', '混韵天成开关');
      const toggleAutoMix = ev => {
        if (ev) ev.stopPropagation();
        S.autoMixEnabled = !mixOn;
        if (!S.autoMixEnabled) cancelAutoMix();
        else refreshAutoMixPlan();
        saveStore();
        renderSheet();
      };
      mixSw.onclick = toggleAutoMix;
      mixItem.onclick = toggleAutoMix;
      mixItem.append(mixCopy, mixSw);
      group.appendChild(mixItem);

      // 9.5 播放/暂停淡入淡出
      const fadeOn = S.playPauseFadeEnabled !== false;
      const fadeItem = h('div', 'more-sheet-row' + (fadeOn ? ' is-accent' : ''));
      fadeItem.appendChild(svgIcon('volume'));
      const fadeCopy = h('div', 'more-sheet-row-copy');
      fadeCopy.append(h('strong', '', '播放/暂停淡入淡出'), h('small', '', '开始播放时渐强、暂停时渐弱，避免声音戛然而止'));
      const fadeSw = h('button', 'switch' + (fadeOn ? ' on' : ''));
      fadeSw.type = 'button';
      fadeSw.setAttribute('aria-label', '播放/暂停淡入淡出开关');
      const toggleFade = ev => {
        if (ev) ev.stopPropagation();
        S.playPauseFadeEnabled = !fadeOn;
        saveStore();
        renderSheet();
      };
      fadeSw.onclick = toggleFade;
      fadeItem.onclick = toggleFade;
      fadeItem.append(fadeCopy, fadeSw);
      group.appendChild(fadeItem);

      // 10. 不感兴趣（在自己曲库中不出现）
      if (song && !inLibrary) {
        addItem({
          icon: 'close', title: '不感兴趣',
          subtitle: '减少相似推荐并立即切至下一首',
          onClick: () => { closeModal(backdrop); dislikeCurrentSong(); }
        });
      }

      // 10b. 屏蔽歌手
      if (song && splitArtists(song.artist || song.singer).length) {
        addItem({
          icon: 'close', title: '屏蔽歌手：' + artistDisplay,
          subtitle: '推荐与随心听不再出现该歌手的作品',
          onClick: () => { closeModal(backdrop); requestBlockArtistForSong(song); }
        });
      }

      // 11. 相似歌曲
      addItem({
        icon: 'sparkle', title: '相似歌曲',
        subtitle: '发现与当前曲目同风格的好歌',
        onClick: () => { closeModal(backdrop); void openSimilarSongs(); }
      });

      // 12. 定时关闭（独立原生窗口）
      addItem({
        icon: 'clock', title: '定时关闭',
        trailing: sleepTrailing, accent: S.sleepMode !== 'off',
        chevron: true, sleepLive: true,
        onClick: () => openSleepTimerSheet(() => renderSheet())
      });

      bodyHost.appendChild(group);

      // PC 快捷音量与桌面歌词控制条（不占用 6 键播控栏，方便桌面快速调节）
      const pcStrip = h('div', 'more-pc-strip');
      const volLine = h('div', 'more-pc-vol');
      volLine.appendChild(h('span', '', '音量'));
      const volInput = h('input'); volInput.type = 'range'; volInput.min = '0'; volInput.max = '100'; volInput.step = '1';
      volInput.value = String(Math.round(S.volume * 100));
      const volText = h('span', '', Math.round(S.volume * 100) + '%');
      volText.style.textAlign = 'right';
      const volReset = makeSliderResetBtn('音量', () => {
        setVolume(defaults.volume, true);
        const pct = Math.round(defaults.volume * 100);
        volInput.value = String(pct);
        volText.textContent = pct + '%';
        volReset.classList.remove('modified');
      }, Math.abs(S.volume - defaults.volume) > 0.005);
      volInput.oninput = () => {
        const pct = Math.round(Number(volInput.value) || 0);
        setVolume(pct / 100, false);
        volText.textContent = pct + '%';
        volReset.classList.toggle('modified', Math.abs(S.volume - defaults.volume) > 0.005);
      };
      volInput.onchange = () => saveStore();
      volLine.append(volInput, volText, volReset);
      const pcBtnRow = h('div', 'fx-chip-wrap');
      const transChip = h('button', 'fx-chip' + (S.lyricShowTranslation ? ' active' : ''), S.lyricShowTranslation ? '翻译：开' : '翻译：关');
      transChip.type = 'button';
      transChip.onclick = () => {
        S.lyricShowTranslation = !S.lyricShowTranslation;
        S.desktopLyricShowTranslation = S.lyricShowTranslation;
        saveStore();
        renderDetailLyrics(); syncLyric(true); pushStageMetadata(); pushDesktopLyrics(true); renderSheet();
      };
      const romaChip = h('button', 'fx-chip' + (S.lyricShowRomaji ? ' active' : ''), S.lyricShowRomaji ? '音译：开' : '音译：关');
      romaChip.type = 'button';
      romaChip.onclick = () => {
        S.lyricShowRomaji = !S.lyricShowRomaji;
        S.desktopLyricShowRomaji = S.lyricShowRomaji;
        saveStore();
        renderDetailLyrics(); syncLyric(true); pushStageMetadata(); pushDesktopLyrics(true); renderSheet();
      };
      const dlBtn = h('button', 'fx-chip' + (S.desktopLyrics ? ' active' : ''), S.desktopLyrics ? '桌面歌词：开' : '桌面歌词：关');
      dlBtn.type = 'button';
      dlBtn.onclick = () => { applyDesktopLyrics(!S.desktopLyrics); renderSheet(); };
      const lockBtn = h('button', 'fx-chip' + (S.desktopLyricsLocked ? ' active' : ''), S.desktopLyricsLocked ? '已锁定桌面歌词' : '锁定桌面歌词');
      lockBtn.type = 'button';
      lockBtn.onclick = () => {
        S.desktopLyricsLocked = !S.desktopLyricsLocked; saveStore();
        window.desktopWindow?.setDesktopLyricsLocked?.(S.desktopLyricsLocked);
        renderSheet();
      };
      pcBtnRow.append(transChip, romaChip, dlBtn, lockBtn);
      pcStrip.append(volLine, pcBtnRow);
      bodyHost.appendChild(pcStrip);
    };

    renderSheet();
    backdrop.appendChild(box);
  }
  function openPlaybackMenu() { openPlaybackMoreSheet(); }
  function generateSyncPairCode() {
    try {
      const arr = new Uint32Array(1);
      crypto.getRandomValues(arr);
      return String(100000 + (arr[0] % 900000));
    } catch (_) {
      return String(100000 + Math.floor(Math.random() * 900000));
    }
  }
  function formatSyncPairCode(code) {
    const clean = String(code || '').replace(/\D/g, '');
    return clean.length === 6 ? clean.slice(0, 3) + ' ' + clean.slice(3) : clean;
  }
  function syncPlatformLabel(platform) {
    if (platform === 'harmony') return 'HarmonyOS';
    if (platform === 'android') return 'Android';
    if (platform === 'win32' || platform === 'windows') return 'Windows';
    if (platform === 'darwin' || platform === 'macos') return 'macOS';
    if (platform === 'linux') return 'Linux';
    return platform || '设备';
  }
  function renderHandoffSettings(root) {
    root.replaceChildren(h('div', 'setting-title', '跨设备接续播放'));
    const islandCard = h('div', 'settings-card');
    islandCard.appendChild(settingSwitch('接续播放提醒', '局域网内其他 LxMine 设备播放或暂停歌曲时，顶部弹出灵动岛提示一键接续', S.lanHandoffEnabled !== false, value => {
      S.lanHandoffEnabled = value;
      if (!value && hiPreviewActive) hiPreviewActive = false;
      saveStore();
      refreshLanHandoffCandidate();
      notify(value ? '已开启跨设备接续灵动岛' : '已关闭跨设备接续灵动岛');
      renderHandoffSettings(root);
    }));

    if (S.lanHandoffEnabled !== false) {
      const ip = S.islandPrefs = normalizeIslandPrefs(S.islandPrefs);
      const isIslandModified = () => ip.align !== 'auto' || ip.widthDelta !== 0 || ip.heightDelta !== 0 || ip.offsetX !== 0 || ip.offsetY !== 0;
      const fmtDelta = (val, pos = '+', neg = '-') => val === 0 ? '默认' : (val > 0 ? `${pos}${val} px` : `${neg}${Math.abs(val)} px`);
      const ensurePreview = () => {
        if (S.lanHandoffEnabled !== false && !hiActivePeers.length && !hiPreviewActive) {
          hiPreviewActive = true;
          refreshLanHandoffCandidate();
          if (previewBtn) {
            previewBtn.textContent = '结束预览';
            previewBtn.classList.add('accent');
          }
        }
      };

      const topRow = h('div', 'setting-row');
      const topCopy = h('div', 'copy');
      topCopy.append(h('strong', '', '缩小态实时校准与复原'), h('small', '', '开启预览或拖动下方滑块即可实时微调缩小态停靠位置、长度、宽度与偏移'));
      const topActs = h('div', 'hi-setting-actions');
      const previewBtn = h('button', 'pill-btn' + (hiPreviewActive ? ' accent' : ''), hiPreviewActive ? '结束预览' : '预览');
      previewBtn.type = 'button';
      previewBtn.onclick = () => {
        hiPreviewActive = !hiPreviewActive;
        previewBtn.textContent = hiPreviewActive ? '结束预览' : '预览';
        previewBtn.classList.toggle('accent', hiPreviewActive);
        refreshLanHandoffCandidate();
      };
      const resetAllBtn = h('button', 'pill-btn', '恢复默认');
      resetAllBtn.type = 'button';
      resetAllBtn.disabled = !isIslandModified();
      resetAllBtn.onclick = () => {
        S.islandPrefs = normalizeIslandPrefs(null);
        saveStore();
        applyHandoffIslandPrefs(false);
        notify('已恢复灵动岛默认设置');
        renderHandoffSettings(root);
      };
      topActs.append(previewBtn, resetAllBtn);
      topRow.append(topCopy, topActs);
      islandCard.appendChild(topRow);

      const alignRow = h('div', 'setting-row hi-align-row');
      const alignCopy = h('div', 'copy');
      alignCopy.append(h('strong', '', '停靠位置（左 / 中 / 右）'), h('small', '', '自动模式默认顶部居中；可手动切换至左侧、居中或右侧停靠'));
      const alignSeg = h('div', 'hi-align-seg');
      const alignButtons = [];
      [['auto', '自动'], ['left', '左侧'], ['center', '居中'], ['right', '右侧']].forEach(([id, label]) => {
        const b = h('button', 'hi-align-pill' + (ip.align === id ? ' active' : ''), label);
        b.type = 'button';
        b.onclick = () => {
          ip.align = id;
          alignButtons.forEach(([bid, btn]) => btn.classList.toggle('active', bid === id));
          resetAllBtn.disabled = !isIslandModified();
          ensurePreview();
          applyHandoffIslandPrefs(false);
          saveStore();
        };
        alignButtons.push([id, b]);
        alignSeg.appendChild(b);
      });
      alignRow.append(alignCopy, alignSeg);
      islandCard.appendChild(alignRow);

      const addIslandSlider = (label, desc, key, min, max, posPrefix, negPrefix) => {
        const row = h('div', 'setting-row');
        const copy = h('div', 'copy');
        const titleEl = h('strong', '', `${label} · ${fmtDelta(ip[key], posPrefix, negPrefix)}`);
        copy.append(titleEl, h('small', '', desc));
        const ctrl = h('div', 'slider-ctrl-wrap');
        const input = document.createElement('input');
        input.type = 'range';
        input.className = 'volume-range';
        input.min = String(min);
        input.max = String(max);
        input.step = '1';
        input.value = String(ip[key]);
        const syncUi = (live) => {
          titleEl.textContent = `${label} · ${fmtDelta(ip[key], posPrefix, negPrefix)}`;
          resetBtn.classList.toggle('modified', ip[key] !== 0);
          resetAllBtn.disabled = !isIslandModified();
          applyHandoffIslandPrefs(live);
        };
        const resetBtn = makeSliderResetBtn(label, () => {
          ip[key] = 0;
          input.value = '0';
          syncUi(false);
          saveStore();
        }, ip[key] !== 0);
        input.oninput = () => {
          ip[key] = Math.max(min, Math.min(max, Math.round(Number(input.value) || 0)));
          ensurePreview();
          syncUi(true);
          scheduleSaveStore();
        };
        input.onchange = () => {
          applyHandoffIslandPrefs(false);
          saveStore();
        };
        ctrl.append(input, resetBtn);
        row.append(copy, ctrl);
        islandCard.appendChild(row);
      };

      addIslandSlider('长度（横向）', '微调缩小态胶囊的横向长度', 'widthDelta', -40, 120, '+', '-');
      addIslandSlider('宽度（纵向粗细）', '微调缩小态胶囊的纵向高度，封面与音波条尺寸按比例同步缩放', 'heightDelta', -8, 24, '+', '-');
      addIslandSlider('水平位置偏移', '向左或向右微调灵动岛水平位置', 'offsetX', -80, 80, '右 +', '左 -');
      addIslandSlider('垂直位置偏移', '向上或向下微调灵动岛垂直位置', 'offsetY', -16, 40, '下 +', '上 -');
    }
    root.appendChild(islandCard);
    if (root.isConnected) window.LxGlass?.refresh?.();
  }

  function openSyncPanel() {
    const backdrop = modal(null);
    const box = h('div', 'modal glass');
    box.appendChild(h('h2', '', '局域网同步'));
    box.appendChild(h('p', 'muted', '仅已加入「设备信任圈」的设备可互相发送或自动同步数据，防止同 Wi-Fi 下陌生设备误同步。'));
    const autoRow = settingSwitch('同局域网自动同步歌单', '仅与信任圈内同样开启此项的设备自动合并歌单与收藏', S.lanAutoSync === true, async value => {
      S.lanAutoSync = value; saveStore();
      if (value) await persistFavoritesToLibrary(false);
      window.lxMusic?.syncSetAuto?.(value).catch?.(() => {});
    });
    const transitiveRow = settingSwitch(
      '信任圈成员互通',
      '开启后，配对新设备时自动同步对方信任圈里的设备并互相引荐；关闭则仅拉入当前配对设备',
      true,
      async value => {
        try {
          await window.lxMusic?.syncSetTransitive?.(value);
          notify(value ? '已开启信任圈成员互通' : '已关闭信任圈成员互通（仅拉入当前配对设备）');
        } catch (_) {}
      }
    );
    const transitiveInput = transitiveRow.querySelector('input[type="checkbox"]');
    box.append(autoRow, transitiveRow);
    if (window.LxMineSoundfieldUI) {
      const sfBanner = h('div', 'sf-sync-banner');
      const sfCopy = h('div', '');
      sfCopy.append(h('strong', '', '自组空间声场'), h('small', '', window.LxMineSoundfieldUI.summaryText()));
      const sfBtn = h('button', 'pill-btn accent', '打开工作台');
      sfBtn.onclick = () => {
        closeModal(backdrop);
        window.LxMineSoundfieldUI.openStudioModal();
      };
      sfBanner.append(sfCopy, sfBtn);
      box.appendChild(sfBanner);
    }
    const handoffSettings = h('div', 'handoff-settings');
    renderHandoffSettings(handoffSettings);
    box.appendChild(handoffSettings);
    const watchClose = new MutationObserver(() => {
      if (backdrop.isConnected && !backdrop.classList.contains('closing')) return;
      watchClose.disconnect();
      if (hiPreviewActive) {
        hiPreviewActive = false;
        refreshLanHandoffCandidate();
      }
    });
    watchClose.observe(backdrop, { attributes: true, attributeFilter: ['class'] });
    watchClose.observe(backdrop.parentNode, { childList: true });
    const status = h('p', 'muted', '正在读取设备…');
    const trustedHead = h('div', 'sync-section-head');
    const trustedList = h('div', '');
    const nearbyHead = h('div', 'sync-section-head');
    nearbyHead.appendChild(h('span', '', '附近未信任设备'));
    const list = h('div', '');
    const directRow = h('div', 'sync-direct-row');
    const directInput = h('input'); directInput.type = 'text'; directInput.placeholder = '广播隔离时手动直连：输入对端 IP:端口（如 192.168.1.20:41300）';
    const directBtn = h('button', 'pill-btn', '直连');
    directBtn.onclick = async () => {
      const target = directInput.value.trim();
      if (!target) return notify('请输入对端 IP 地址');
      const code = generateSyncPairCode();
      directBtn.disabled = true; directBtn.textContent = '连接中…';
      status.textContent = '正在连接 ' + target + '（若未信任将请求加入信任圈，验证码：' + formatSyncPairCode(code) + '）…';
      try {
        await persistFavoritesToLibrary();
        const result = await window.lxMusic.syncSendDirect(target, code);
        if (result?.mode === 'pair') {
          const extra = result.introducedCount > 0 ? `，并同步加入对方信任圈内 ${result.introducedCount} 台设备` : '';
          status.textContent = result.accepted
            ? '已将「' + (result.peerName || target) + '」加入信任圈' + extra + '，请在上方信任圈中发送同步'
            : '对方未接受信任请求：' + (result.message || '已拒绝');
          if (result.accepted) refresh();
        } else {
          status.textContent = result?.accepted
            ? '已直连同步到「' + (result.peerName || target) + '」'
            : '对方未接受：' + (result?.message || '已拒绝');
        }
      } catch (error) { status.textContent = '直连失败：' + error.message; }
      directBtn.disabled = false; directBtn.textContent = '直连';
    };
    directRow.append(directInput, directBtn);
    box.append(status, trustedHead, trustedList, nearbyHead, list, directRow);
    backdrop.appendChild(box);
    const confirmRemoveTrusted = (item) => {
      const confirmBackdrop = modal(null);
      const confirmBox = h('div', 'modal glass');
      confirmBox.appendChild(h('h2', '', '移出信任圈'));
      confirmBox.appendChild(h('p', 'muted', '确定将「' + (item.name || '设备') + '」移出设备信任圈吗？移出后双方将无法手动发送或自动同步数据。'));
      const actions = h('div', 'modal-actions');
      const cancelBtn = h('button', 'pill-btn', '取消');
      const okBtn = h('button', 'pill-btn accent', '确认移出');
      cancelBtn.onclick = () => closeModal(confirmBackdrop);
      okBtn.onclick = async () => {
        cancelBtn.disabled = okBtn.disabled = true;
        try {
          await window.lxMusic.syncRemoveTrusted(item.id);
          closeModal(confirmBackdrop);
          notify('已将「' + (item.name || '设备') + '」移出信任圈');
          refresh();
        } catch (error) {
          closeModal(confirmBackdrop);
          status.textContent = '移除失败：' + error.message;
        }
      };
      actions.append(cancelBtn, okBtn);
      confirmBox.appendChild(actions);
      confirmBackdrop.appendChild(confirmBox);
    };
    let refreshSeq = 0;
    const refresh = async () => {
      const seq = ++refreshSeq;
      try {
        const [state, devices, trusted] = await Promise.all([
          window.lxMusic.syncStatus(),
          window.lxMusic.syncDevices(),
          window.lxMusic.syncTrusted ? window.lxMusic.syncTrusted() : Promise.resolve([]),
        ]);
        if (seq !== refreshSeq || !box.isConnected) return;
        if (transitiveInput && typeof state?.trustCircleTransitive === 'boolean') {
          transitiveInput.checked = state.trustCircleTransitive;
        }
        const addrText = Array.isArray(state.addresses) && state.addresses.length && state.port
          ? `（${state.addresses[0]}:${state.port}）`
          : '';
        status.textContent = '本机：' + (state.deviceName || 'LxMine PC') + addrText;
        const trustedArr = Array.isArray(trusted) ? trusted : [];
        const trustedIds = new Set(trustedArr.map(item => item.id));
        const onlineMap = new Map((devices || []).map(item => [item.id, item]));

        trustedHead.replaceChildren(h('span', '', '设备信任圈（' + trustedArr.length + ' 台）'));
        trustedList.replaceChildren();
        if (!trustedArr.length) {
          trustedList.appendChild(h('p', 'muted', '当前信任圈为空：请先在下方「附近未信任设备」点击「加入信任圈」，对方确认验证码后即可在此发送同步。'));
        } else {
          trustedArr.forEach(item => {
            const online = onlineMap.get(item.id);
            const row = h('div', 'queue-row sync-device-row');
            const copy = h('div', 'copy');
            const title = h('strong', '', item.name || '设备');
            const badge = h('span', 'sync-trust-tag ' + (online ? 'trusted' : 'untrusted'), online ? '在线' : '离线');
            title.appendChild(badge);
            const meta = [syncPlatformLabel(item.platform)];
            if (online) meta.push(online.address + ':' + online.port);
            if (online?.autoSyncPlaylists) meta.push('自动同步已开启');
            copy.append(title, h('small', '', meta.join(' · ')));
            const actions = h('div', 'sync-row-actions');
            const sendBtn = h('button', 'pill-btn' + (online ? ' accent' : ''), online ? '发送同步' : '离线');
            sendBtn.disabled = !online;
            sendBtn.onclick = async () => {
              if (!online) return;
              sendBtn.disabled = true; sendBtn.textContent = '等待对方确认…';
              try {
                await persistFavoritesToLibrary();
                const result = await window.lxMusic.syncSend(online.id);
                if (result?.code === 'UNTRUSTED') {
                  status.textContent = '「' + item.name + '」已将本机移出信任圈，请先移除再重新加入信任圈';
                } else {
                  status.textContent = result?.accepted ? '已保存到「' + item.name + '」' : '对方未接受：' + (result?.message || '已拒绝');
                }
              } catch (error) { status.textContent = '同步失败：' + error.message; }
              sendBtn.disabled = false; sendBtn.textContent = '发送同步';
            };
            const removeBtn = h('button', 'pill-btn', '移除');
            removeBtn.onclick = () => confirmRemoveTrusted(item);
            actions.append(sendBtn, removeBtn);
            row.append(copy, actions);
            trustedList.appendChild(row);
          });
        }

        list.replaceChildren();
        const allDevices = Array.isArray(devices) ? devices : [];
        const untrustedDevices = allDevices
          .filter(device => !trustedIds.has(device.id))
          .sort((a, b) => String(a.name || '').localeCompare(String(b.name || '')));
        if (!allDevices.length) {
          list.appendChild(h('p', 'muted', '还没有自动发现其他设备，确认连接同一 Wi-Fi 或使用下方 IP 直连。'));
        } else if (!untrustedDevices.length) {
          list.appendChild(h('p', 'muted', '附近发现的 ' + allDevices.length + ' 台设备均已在上方信任圈内，请在信任圈中发送或管理。'));
        } else {
          untrustedDevices.forEach(device => {
            const row = h('div', 'queue-row sync-device-row');
            const metaParts = [syncPlatformLabel(device.platform), (device.address || '') + (device.port ? ':' + device.port : '')];
            if (device.autoSyncPlaylists) metaParts.push('自动同步已开启');
            const copy = h('div', 'copy');
            const title = h('strong', '', device.name || '设备');
            title.appendChild(h('span', 'sync-trust-tag untrusted', '未信任'));
            copy.append(title, h('small', '', metaParts.filter(Boolean).join(' · ')));
            const pairBtn = h('button', 'pill-btn accent', '加入信任圈');
            pairBtn.onclick = async () => {
              const code = generateSyncPairCode();
              pairBtn.disabled = true; pairBtn.textContent = '等待确认…';
              status.textContent = '等待「' + device.name + '」确认加入信任圈（核对验证码：' + formatSyncPairCode(code) + '）…';
              try {
                const result = await window.lxMusic.syncPair(device.id, code);
                const extra = result?.introducedCount > 0 ? `（并同步加入对方信任圈内 ${result.introducedCount} 台设备）` : '';
                status.textContent = result?.accepted
                  ? '已将「' + (result.peerName || device.name) + '」加入信任圈' + extra
                  : '对方未接受：' + (result?.message || '已拒绝');
                if (result?.accepted) refresh();
              } catch (error) { status.textContent = '加入信任圈失败：' + error.message; }
              pairBtn.disabled = false; pairBtn.textContent = '加入信任圈';
            };
            row.append(copy, pairBtn);
            list.appendChild(row);
          });
        }
      } catch (error) { status.textContent = '读取失败：' + error.message; }
    };
    refresh();
    const unsubDevices = window.lxMusic?.onSyncEvent?.('devices-changed', () => {
      if (!box.isConnected) { unsubDevices?.(); return; }
      refresh();
    });
    const unsubTrusted = window.lxMusic?.onSyncEvent?.('trusted-changed', () => {
      if (!box.isConnected) { unsubTrusted?.(); return; }
      refresh();
    });
    const refreshBtn = h('button', 'pill-btn', '刷新设备');
    refreshBtn.onclick = refresh;
    box.appendChild(h('div', 'modal-actions')).appendChild(refreshBtn);
    checkPendingSync();
  }
  let checkingPendingSync = false;
  async function checkPendingSync() {
    if (!window.lxMusic || !window.lxMusic.syncPending) return;
    if (checkingPendingSync) return;
    checkingPendingSync = true;
    try {
      const pending = await window.lxMusic.syncPending();
      const existing = document.querySelector('.sync-incoming-modal');
      if (existing && pending?.some(item => item.pendingId === existing.dataset.pendingId)) return;
      if (existing) { existing.classList.remove('sync-incoming-modal'); closeModal(existing.parentElement); }
      if (!pending || !pending.length) return;
      const incoming = pending[0];
      const isPair = incoming.kind === 'pair';
      const backdrop = modal(null);
      const box = h('div', 'modal glass sync-incoming-modal');
      box.dataset.pendingId = incoming.pendingId;
      const peerName = (incoming.peer && incoming.peer.name) || '另一台设备';
      if (isPair) {
        box.appendChild(h('h2', '', '信任圈加入请求'));
        box.appendChild(h('p', 'muted', '「' + peerName + '」（' + syncPlatformLabel(incoming.peer?.platform) + '）请求加入您的设备信任圈。请核对对方屏幕上的验证码，确认后可与本机互相发送及自动同步歌单：'));
        box.appendChild(h('div', 'sync-pair-code', formatSyncPairCode(incoming.code)));
        if (incoming.transitive) {
          box.appendChild(h('p', 'muted', '对方已开启「信任圈成员互通」：若本机也开启此开关，确认后双方信任圈内已有设备将自动互相加入。'));
        }
      } else {
        box.appendChild(h('h2', '', '接收同步'));
        const summary = incoming.summary || {};
        box.appendChild(h('p', 'muted', '已信任设备「' + peerName + '」将发送 ' +
          (summary.playlists || 0) + ' 个歌单、' + (summary.sources || 0) + ' 个音源及设置，覆盖本机数据。'));
      }
      const status = h('p', 'muted', incoming.lastError || '');
      const actions = h('div', 'modal-actions');
      const reject = h('button', 'pill-btn', '拒绝');
      const accept = h('button', 'pill-btn accent', isPair ? '信任此设备' : '接收并覆盖');
      const respond = async accepted => {
        reject.disabled = accept.disabled = true;
        status.textContent = accepted ? (isPair ? '正在加入信任圈…' : '正在保存…') : '正在拒绝…';
        try {
          const result = await window.lxMusic.syncRespond(incoming.pendingId, accepted);
          if (!result || result.ok !== true) {
            if (result?.code === 'PENDING_NOT_FOUND') { closeModal(backdrop); notify(result.message); checkPendingSync(); return; }
            throw new Error(result?.message || '操作未能保存，请重试');
          }
          closeModal(backdrop);
          if (accepted) {
            if (isPair) notify('已将「' + peerName + '」加入设备信任圈');
            else await refreshSyncedLibrary();
          }
        } catch (error) { status.textContent = error.message; reject.disabled = accept.disabled = false; }
      };
      reject.onclick = () => respond(false); accept.onclick = () => respond(true);
      actions.append(reject, accept);
      box.append(status, actions);
      backdrop.appendChild(box);
      const expiryWatch = setInterval(() => { if (!box.isConnected) clearInterval(expiryWatch); else checkPendingSync(); }, 2000);
    } catch (_) {} finally { checkingPendingSync = false; }
  }

  /* ---------------- dock / input wiring ---------------- */
  function bindDock() {
    $('#dock-cover').onclick = openDetail;
    $('#dock-copy').onclick = openDetail;
    $('#dock-controls').addEventListener('click', event => {
      const button = event.target.closest('[data-action]');
      if (!button) return;
      const action = button.dataset.action;
      if (action === 'toggle') togglePlayback();
      else if (action === 'prev') nextSong(-1);
      else if (action === 'next') nextSong(1);
      else if (action === 'like') toggleFavorite(S.current);
      else if (action === 'mode') cycleMode();
      else if (action === 'download') downloadCurrent();
      else if (action === 'queue') openQueue();
      else if (action === 'more') openPlaybackMenu();
      else if (action === 'volume') openVolumePopover(button);
    });
    // Capture the lyrics button before any other click handler can navigate.
    // This is deliberately a document capture listener: the only allowed
    // outcome of this button is toggling the overlay, never switching tabs.
    document.addEventListener('click', event => {
      const button = event.target && event.target.closest
        ? event.target.closest('#dock-controls [data-action="desktop-lyrics"]')
        : null;
      if (!button) return;
      event.preventDefault(); event.stopImmediatePropagation();
      applyDesktopLyrics(!S.desktopLyrics);
    }, true);
    const lyricsButton = $('#dock-controls [data-action="desktop-lyrics"]');
    if (lyricsButton) {
      lyricsButton.oncontextmenu=event=>{event.preventDefault();S.desktopLyricsLocked=!S.desktopLyricsLocked;saveStore();window.desktopWindow?.setDesktopLyricsLocked?.(S.desktopLyricsLocked);notify(S.desktopLyricsLocked?'桌面歌词已锁定':'桌面歌词已解锁');};
    }
    const seek = $('#seek');
    const timelineEl = $('#timeline');
    let seekPointerId = null;
    let seekDragRect = null;
    let seekLastPreviewVal = 0;
    let lastSeekPointerCommitAt = 0;
    const resolveSeekDurationMs = () => {
      const audioDur = (Number.isFinite(audio.duration) && audio.duration > 0) ? Math.round(audio.duration * 1000) : 0;
      const stateDur = Number(S.duration) > 0 ? Math.round(Number(S.duration)) : 0;
      const metaDur = S.current ? Math.round(durationOf(S.current) || 0) : 0;
      const attrMax = Number(seek.max) > 1 ? Math.round(Number(seek.max)) : 0;
      return Math.max(audioDur, stateDur, metaDur, attrMax);
    };
    const captureUnscaledSeekRect = () => {
      const r = seek.getBoundingClientRect();
      if (!r || r.width <= 0) return null;
      const scaleNow = parseFloat(getComputedStyle(seek).scale) || 1;
      if (Math.abs(scaleNow - 1) > 0.002) {
        const w = r.width / scaleNow;
        const cx = r.left + r.width * 0.5;
        return { left: cx - w * 0.5, width: w };
      }
      return { left: r.left, width: r.width };
    };
    const seekValueFromClientX = (clientX) => {
      const rect = seekDragRect || captureUnscaledSeekRect() || seek.getBoundingClientRect();
      const maxVal = Math.max(1, resolveSeekDurationMs());
      if (!rect || rect.width <= 0) return Number(seek.value) || 0;
      const thumbHalf = 6;
      const usable = Math.max(1, rect.width - thumbHalf * 2);
      const ratio = Math.max(0, Math.min(1, (clientX - rect.left - thumbHalf) / usable));
      return Math.round(ratio * maxVal);
    };
    const previewSeekValue = (val) => {
      const maxVal = Math.max(1, resolveSeekDurationMs());
      const maxStr = String(maxVal);
      if (seek.max !== maxStr) seek.max = maxStr;
      const clamped = Math.max(0, Math.min(maxVal, Math.round(Number(val) || 0)));
      seekLastPreviewVal = clamped;
      seek.value = String(clamped);
      const pctStr = Math.max(0, Math.min(100, (clamped / maxVal) * 100)).toFixed(3) + '%';
      seek.style.setProperty('--seek-pct', pctStr);
      _progCache.seekPct = pctStr;
      const nowStr = fmtTime(clamped);
      $('#time-now').textContent = nowStr;
      _progCache.nowText = nowStr;
      return clamped;
    };
    // 阻止 Chromium 对 <input type="range"> 启动原生鼠标拖动，避免与指针接管双触发 seekTo 导致进度条回弹或点不动。
    seek.addEventListener('mousedown', event => {
      if (event.button !== 0) return;
      if (!S.current || resolveSeekDurationMs() <= 0) return;
      event.preventDefault();
    });
    const beginSeekPointer = (event) => {
      if (event.pointerType === 'mouse' && event.button !== 0) return;
      const dur = resolveSeekDurationMs();
      if (!S.current || dur <= 0) return;
      if (S.duration <= 0) S.duration = dur;
      event.preventDefault();
      seekDragRect = captureUnscaledSeekRect();
      seek.dataset.drag = '1';
      seekPointerId = event.pointerId;
      try { seek.setPointerCapture(event.pointerId); } catch (_) {}
      previewSeekValue(seekValueFromClientX(event.clientX));
    };
    seek.addEventListener('pointerdown', beginSeekPointer);
    if (timelineEl) {
      timelineEl.addEventListener('pointerdown', event => {
        if (event.target === seek) return;
        if (event.target && event.target.closest && event.target.closest('#time-now,#time-total')) return;
        beginSeekPointer(event);
      });
    }
    const moveSeekPointer = (event) => {
      if (seek.dataset.drag !== '1' || (seekPointerId !== null && event.pointerId !== undefined && event.pointerId !== seekPointerId)) return;
      previewSeekValue(seekValueFromClientX(event.clientX));
    };
    seek.addEventListener('pointermove', moveSeekPointer);
    window.addEventListener('pointermove', moveSeekPointer, { passive: true });
    const commitSeekPointer = (event, commit) => {
      if (seek.dataset.drag !== '1') return;
      if (seekPointerId !== null && event && event.pointerId !== undefined && event.pointerId !== seekPointerId) return;
      const target = (event && Number.isFinite(event.clientX))
        ? previewSeekValue(seekValueFromClientX(event.clientX))
        : previewSeekValue(seekLastPreviewVal);
      seek.dataset.drag = '';
      seekDragRect = null;
      if (seekPointerId !== null) {
        try { seek.releasePointerCapture(seekPointerId); } catch (_) {}
        seekPointerId = null;
      }
      lastSeekPointerCommitAt = Date.now();
      if (commit) {
        seekGuardTarget = target;
        seekGuardUntil = Date.now() + 2600;
        seekTo(target);
      } else {
        _progCache.seekPct = '';
        _progCache.nowText = '';
        updateProgress();
      }
      try { seek.blur(); } catch (_) {}
    };
    seek.addEventListener('pointerup', event => commitSeekPointer(event, true));
    seek.addEventListener('pointercancel', event => commitSeekPointer(event, false));
    seek.addEventListener('lostpointercapture', () => {
      if (seek.dataset.drag === '1') commitSeekPointer(null, true);
    });
    window.addEventListener('pointerup', event => {
      if (seek.dataset.drag === '1') commitSeekPointer(event, true);
    }, true);
    window.addEventListener('pointercancel', event => {
      if (seek.dataset.drag === '1') commitSeekPointer(event, false);
    }, true);
    window.addEventListener('blur', () => {
      if (seek.dataset.drag === '1') commitSeekPointer(null, true);
    });
    window.addEventListener('lxmine-pointer-release', () => {
      if (seek.dataset.drag === '1') commitSeekPointer(null, true);
    });
    seek.addEventListener('input', () => {
      if (seek.dataset.drag === '1' || Date.now() - lastSeekPointerCommitAt < 350) return;
      previewSeekValue(Number(seek.value) || 0);
    });
    seek.addEventListener('change', () => {
      if (seek.dataset.drag === '1' || Date.now() - lastSeekPointerCommitAt < 350) return;
      const target = previewSeekValue(Number(seek.value) || 0);
      seekGuardTarget = target;
      seekGuardUntil = Date.now() + 2600;
      seekTo(target);
    });

    // 全局平滑滑动条增强：所有 input[type=range]（进度条除外）拖动期临时切换连续 step='any' 消除跳格顿挫，
    // 按屏幕刷新率节流派发 input，松手精确回弹步进并提交 change。
    if (!document.documentElement.dataset.lxSmoothRangeBound) {
      document.documentElement.dataset.lxSmoothRangeBound = '1';
      document.addEventListener('pointerdown', event => {
        if (event.pointerType === 'mouse' && event.button !== 0) return;
        const el = event.target;
        if (!(el instanceof HTMLInputElement) || el.type !== 'range' || el.id === 'seek' || el.disabled) return;
        const min = Number.isFinite(Number(el.min)) && el.min !== '' ? Number(el.min) : 0;
        const max = Number.isFinite(Number(el.max)) && el.max !== '' ? Number(el.max) : 100;
        if (max <= min) return;
        const logicalStepStr = el.dataset.logicalStep || el.getAttribute('step') || '1';
        el.dataset.logicalStep = logicalStepStr;
        const logicalStep = logicalStepStr === 'any' ? 0 : (Number(logicalStepStr) || 0);
        event.preventDefault();
        el.step = 'any';
        const pointerId = event.pointerId;
        try { el.setPointerCapture(pointerId); } catch (_) {}
        const calcRaw = (clientX) => {
          const rect = el.getBoundingClientRect();
          const thumbHalf = 7;
          const usable = Math.max(1, rect.width - thumbHalf * 2);
          const ratio = Math.max(0, Math.min(1, (clientX - rect.left - thumbHalf) / usable));
          return min + (max - min) * ratio;
        };
        const snapFinal = (raw) => {
          const clamped = Math.max(min, Math.min(max, raw));
          if (logicalStep > 0) {
            const snapped = min + Math.round((clamped - min) / logicalStep) * logicalStep;
            return Math.max(min, Math.min(max, Math.round(snapped * 10000) / 10000));
          }
          return clamped;
        };
        let pendingRaf = 0;
        let lastRaw = calcRaw(event.clientX);
        el.value = String(lastRaw);
        el.dispatchEvent(new Event('input', { bubbles: true }));
        const onMove = (moveEv) => {
          if (moveEv.pointerId !== pointerId) return;
          lastRaw = calcRaw(moveEv.clientX);
          el.value = String(lastRaw);
          if (!pendingRaf) {
            pendingRaf = requestAnimationFrame(() => {
              pendingRaf = 0;
              el.dispatchEvent(new Event('input', { bubbles: true }));
            });
          }
        };
        const cleanup = (endEv, commit) => {
          if (endEv.pointerId !== pointerId) return;
          el.removeEventListener('pointermove', onMove);
          el.removeEventListener('pointerup', onUp);
          el.removeEventListener('pointercancel', onCancel);
          if (pendingRaf) { cancelAnimationFrame(pendingRaf); pendingRaf = 0; }
          try { el.releasePointerCapture(pointerId); } catch (_) {}
          el.step = logicalStepStr;
          if (commit) {
            const finalVal = snapFinal(calcRaw(endEv.clientX));
            el.value = String(finalVal);
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
          }
        };
        const onUp = (upEv) => cleanup(upEv, true);
        const onCancel = (cancelEv) => cleanup(cancelEv, false);
        el.addEventListener('pointermove', onMove);
        el.addEventListener('pointerup', onUp);
        el.addEventListener('pointercancel', onCancel);
      }, true);
    }
    const nav = $('#nav');
    let navDown = false, navDragged = false, navStart = 0, navLast = 0;
    nav.addEventListener('pointerdown', event => { if (document.body.classList.contains('phone-compact')) return; navDown = true; navDragged = false; navStart = event.clientX; navLast = event.clientX; }, { passive: true });
    nav.addEventListener('pointermove', event => {
      if (!navDown) return;
      navLast = event.clientX;
      if (Math.abs(navLast - navStart) > 10) navDragged = true;
      if (!navDragged) return;
      const rect = nav.getBoundingClientRect();
      if (event.clientY < rect.top - 48 || event.clientY > rect.bottom + 48) return;
      const tabs = ['home', 'roam', 'library', 'settings'];
      const index = Math.max(0, Math.min(tabs.length - 1, Math.floor((navLast - rect.left) / (rect.width / tabs.length))));
      if (tabs[index] !== S.tab) setTab(tabs[index]);
    }, { passive: true });
    const navUp = () => { navDown = false; setTimeout(() => { navDragged = false; }, 0); };
    window.addEventListener('pointerup', navUp, { passive: true });
    window.addEventListener('pointercancel', navUp, { passive: true });
    window.addEventListener('blur', navUp);
    document.addEventListener('lxmine-pointer-release', navUp);
    $$('#nav .nav-item').forEach(button => {
      button.onclick = () => {
        if (document.body.classList.contains('phone-compact') && button.dataset.tab === S.tab) { S.phoneExpanded = true; S.scrollTravel = 0; S.dockCompact = false; updateHomeCompact(); return; }
        setTab(button.dataset.tab);
      };
    });
  }
  function bindSearch() {
    const input = $('#search-input');
    let timer = 0;
    input.addEventListener('input', () => {
      $('#search-clear').classList.toggle('hidden', !input.value);
      clearTimeout(timer);
      const value = input.value.trim();
      if (!value) { S.search.query = ''; renderSearchLanding(); return; }
      timer = setTimeout(() => performSearch(false), 380);
    });
    input.addEventListener('keydown', event => {
      if (event.key === 'Enter') { event.preventDefault(); clearTimeout(timer); performSearch(false); }
      if (event.key === 'Escape') { event.preventDefault(); closeSearch(); }
    });
    $('#search-submit').onclick = () => performSearch(false);
    $('#search-clear').onclick = () => { input.value = ''; S.search.query = ''; $('#search-clear').classList.add('hidden'); renderSearchLanding(); input.focus(); };
    $('#search-back').onclick = closeSearch;
    const pfsInput = $('#page-float-search-input');
    const pfsClear = $('#page-float-search-clear');
    const pfsClose = $('#page-float-search-close');
    if (pfsInput) {
      pfsInput.addEventListener('input', () => {
        if (pfsClear) pfsClear.classList.toggle('hidden', !pfsInput.value);
        if (pageFloatSearchSession && typeof pageFloatSearchSession.onChange === 'function') {
          pageFloatSearchSession.onChange(pfsInput.value);
        }
      });
      pfsInput.addEventListener('keydown', (event) => {
        if (event.key === 'Escape') {
          event.preventDefault();
          closePageFloatSearch({ clearQuery: true });
        }
      });
    }
    if (pfsClear) {
      pfsClear.onclick = () => {
        if (pfsInput) { pfsInput.value = ''; pfsInput.focus(); }
        pfsClear.classList.add('hidden');
        if (pageFloatSearchSession && typeof pageFloatSearchSession.onChange === 'function') {
          pageFloatSearchSession.onChange('');
        }
      };
    }
    if (pfsClose) pfsClose.onclick = () => closePageFloatSearch({ clearQuery: true });
  }
  function bindDetail() {
    $('#detail-back').onclick = closeDetail;
    const sfBtn = $('#soundfield-btn'); if (sfBtn) sfBtn.onclick = () => window.LxMineSoundfieldUI?.openStudioModal?.();
    const earBtn = $('#ear-monitor-btn'); if (earBtn) earBtn.onclick = openEarMonitorSheet;
    const cBtn = $('#comments-btn'); if (cBtn) cBtn.onclick = openComments;
    const qBtn = $('#quality-btn'); if (qBtn) qBtn.onclick = openQualityMenu;
    $('#style-btn').onclick = openStyleMenu;
    // 沉浸模式：点击后按钮连同顶栏一起消失；鼠标移入窗口右上角热区后从右侧滑出，移出热区/移入舞台 iframe 后即时收回。
    const immBtn = $('#immersive-btn');
    if (immBtn) {
      immBtn.onclick = () => { setDetailImmersive(!document.body.classList.contains('detail-immersive')); };
      immBtn.addEventListener('pointerenter', () => {
        if (S.detailOpen && document.body.classList.contains('detail-immersive') && !immersiveRequireLeave) {
          setImmersiveEdgePeek(true);
        }
      });
      immBtn.addEventListener('pointerleave', (ev) => {
        if (!S.detailOpen || !document.body.classList.contains('detail-immersive')) return;
        const farOutside = !isInImmersiveEdgeHotZone(ev.clientX, ev.clientY);
        scheduleImmersiveEdgeHide(farOutside ? 0 : 90);
      });
    }
    const detailHead = $('#detail-head');
    if (detailHead) {
      detailHead.addEventListener('pointerleave', (ev) => {
        if (!S.detailOpen || !document.body.classList.contains('detail-immersive')) return;
        if (!isInImmersiveEdgeHotZone(ev.clientX, ev.clientY)) {
          scheduleImmersiveEdgeHide(0);
        } else {
          scheduleImmersiveEdgeHide(90);
        }
      });
    }
    const winControls = $('#window-controls');
    if (winControls) {
      winControls.addEventListener('pointerenter', () => {
        if (document.body.classList.contains('immersive-edge-peek')) {
          setImmersiveEdgePeek(false);
        }
      });
    }
    window.addEventListener('pointermove', (ev) => {
      handleImmersiveEdgePointer(ev.clientX, ev.clientY);
    }, { passive: true });
    document.addEventListener('mouseleave', () => {
      if (document.body.classList.contains('immersive-edge-peek')) {
        setImmersiveEdgePeek(false);
      }
    });
    window.addEventListener('blur', () => {
      if (document.body.classList.contains('immersive-edge-peek')) {
        setImmersiveEdgePeek(false);
      }
    });
    updateEarMonitorButton();
  }
  function bindComments() {
    $('#comments-back').onclick = closeComments;
  }
  let lastSearchGeomKey = '';
  let lastSearchCollapsed = false;
  let homeSectionOffsets = [];
  let homeSectionOffsetsDirty = true;
  function refreshHomeSectionOffsets() {
    const appEl = $('#app');
    homeSectionOffsetsDirty = false;
    if (!appEl) { homeSectionOffsets = []; return; }
    const appTop = appEl.getBoundingClientRect().top;
    const scroll = appEl.scrollTop || 0;
    const sections = document.querySelectorAll('.section[data-section]');
    const next = [];
    for (let i = 0; i < sections.length; i += 1) {
      const block = sections[i];
      const id = block.dataset && block.dataset.section;
      if (!id) continue;
      next.push({ id, top: block.getBoundingClientRect().top - appTop + scroll });
    }
    homeSectionOffsets = next;
  }
  let searchMorphGlassTimer = 0;
  function updateSearchNodeGeometry(phone, scroll) {
    const entry = $('#search-node');
    if (!entry) return;
    // 离散两态（展开 0 / 收起 1）滞回切换 + CSS 弹簧平滑过渡，避免滚轮每帧重算玻璃法线贴图。
    const collapseAt = phone ? 64 : 44;
    const expandAt = phone ? 24 : 16;
    const collapsed = scroll > collapseAt ? true : (scroll < expandAt ? false : lastSearchCollapsed);
    const prevCollapsed = lastSearchCollapsed;
    lastSearchCollapsed = collapsed;
    const t = collapsed ? 1 : 0;
    const w = innerWidth;
    const geomKey = (phone ? '1:' : '0:') + w + ':' + t;
    if (geomKey === lastSearchGeomKey) return;
    const isInitial = !lastSearchGeomKey;
    lastSearchGeomKey = geomKey;
    const header = getComputedStyle($('#app-header'));
    const height = parseFloat(header.getPropertyValue('--page-control'));
    const rightPad = parseFloat(header.paddingRight);
    const baseWidth = phone ? Math.max(height, w - 2 * rightPad) : Math.max(height, Math.min(340, w - 300));
    const width = collapsed ? height : baseWidth;
    const left = w - rightPad - width;
    if (isInitial) entry.style.transition = 'none';
    entry.style.setProperty('--sr', String(t));
    entry.classList.toggle('collapsed', collapsed);
    entry.style.top = phone && !collapsed ? 'calc(var(--page-top) + 56px)' : 'var(--page-top)';
    entry.style.left = Math.round(left) + 'px';
    entry.style.right = 'auto';
    entry.style.width = Math.round(width) + 'px';
    entry.style.height = height + 'px';
    entry.style.borderRadius = '21px';
    entry.style.justifyContent = '';
    entry.style.padding = '';
    entry.style.gap = '';
    if (isInitial) {
      void entry.offsetWidth;
      entry.style.transition = '';
    } else if (collapsed !== prevCollapsed && !document.body.classList.contains('is-resizing')) {
      clearTimeout(searchMorphGlassTimer);
      searchMorphGlassTimer = setTimeout(() => {
        searchMorphGlassTimer = 0;
        try { if (window.LxGlass && typeof window.LxGlass.prepare === 'function') window.LxGlass.prepare(entry); } catch (_) {}
      }, 460);
    }
  }
  // 横向行出血：先清掉旧偏移量测出真实位置，再把行左右推到窗口边缘、内容缩回对齐。
  function syncRowBleed() {
    const w = window.innerWidth;
    const rows = [...document.querySelectorAll('.row-scroll')].filter(row => row.dataset.bleedW !== String(w));
    rows.forEach(row => {
      row.dataset.bleedW = String(w);
      row.style.marginLeft = ''; row.style.marginRight = '';
      row.style.paddingLeft = ''; row.style.paddingRight = '';
    });
    const insets = rows.map(row => Math.max(26, row.getBoundingClientRect().left));
    rows.forEach((row, index) => {
      const inset = insets[index];
      row.style.marginLeft = -inset + 'px'; row.style.marginRight = -inset + 'px';
      row.style.paddingLeft = inset + 'px'; row.style.paddingRight = inset + 'px';
    });
  }
  function setProgressiveBlurProgress(blurEl, scrollTop) {
    if (!blurEl) return;
    const raw = Math.max(0, Math.min(1, (Number(scrollTop || 0) - 4) / 44));
    const idle = raw <= 0.001;
    const nextVal = idle ? '0' : (raw * raw * (3 - 2 * raw)).toFixed(3);
    if (blurEl.dataset.pblurVal === nextVal) return;
    blurEl.dataset.pblurVal = nextVal;
    blurEl.classList.toggle('pblur-idle', idle);
    blurEl.style.setProperty('--pblur-progress', nextVal);
  }
  function updateHomeCompact() {
    // Phase 1: batch all DOM layout reads before any writes to avoid layout thrashing during scroll/resize.
    const appEl = $('#app');
    const scroll = appEl ? (appEl.scrollTop || 0) : 0;
    const phone = window.innerWidth < 760 || (window.innerWidth / Math.max(1, window.innerHeight) < 0.87);
    const searchVisible = isSearchVisible();
    let activeChip = null;
    if (appEl && S.tab === 'home' && !S.detailOpen && !searchVisible && !S.commentsOpen) {
      if (homeSectionOffsetsDirty || !homeSectionOffsets.length) refreshHomeSectionOffsets();
      let active = '';
      const barLine = 210;
      for (let i = 0; i < homeSectionOffsets.length; i += 1) {
        const entry = homeSectionOffsets[i];
        if (entry.top - scroll <= barLine) active = entry.id;
      }
      // 页底强制高亮最后一个可见板块：按页面真实顺序取最后可见板块。
      if (scroll + appEl.clientHeight >= appEl.scrollHeight - 90 && homeSectionOffsets.length) {
        active = homeSectionOffsets[homeSectionOffsets.length - 1].id;
      }
      activeChip = active;
    }

    // Phase 2: apply state & DOM writes cleanly in one pass.
    setProgressiveBlurProgress($('#top-progressive-blur'), scroll);
    document.body.classList.toggle('page-scrolled', scroll > 18);
    // 窄屏底部一栏/两栏统一由用户手势方向（滚轮/拖动，与随心听完全对齐）控制，
    // 绝不在滚动触底回弹时误翻回两栏。
    if (S.phoneExpanded) S.dockCompact = false;
    S.homeCompact = scroll >= (phone ? 100 : 70);
    document.body.classList.toggle('phone-layout', phone);
    updateSearchNodeGeometry(phone, scroll);
    const firstLevel = ['home','roam','library','settings'].includes(S.tab) && (!S.currentView || S.currentView.main);
    const compact = phone && S.dockCompact && firstLevel && !searchVisible && !S.detailOpen && !S.commentsOpen;
    document.body.classList.toggle('phone-compact', compact);
    const entry = $('#search-node');
    if (entry) {
      const homeLevel = S.tab === 'home' && (!S.currentView || S.currentView.name === 'home');
      const show = homeLevel && !S.detailOpen && !searchVisible && !S.commentsOpen;
      entry.classList.toggle('off', !show);
    }
    // 快捷胶囊高亮跟随滚动：始终取最后一个滚过胶囊栏的板块，页底也保持
    // "分类"高亮（用户已确认删除"页底无高亮"规则）；点击后 800ms 内不抢。
    if (activeChip !== null && Date.now() > (S.homeChipHoldUntil || 0) && S.homeChipAnchor !== activeChip) {
      S.homeChipAnchor = activeChip;
      document.querySelectorAll('.home-chip').forEach(node => node.classList.toggle('active', node.dataset.anchor === activeChip));
    }
    if (appEl && !appEl._lxUnifiedDockSwipeBound) {
      appEl._lxUnifiedDockSwipeBound = true;
      let wheelTravel = 0, panActive = false, panLastY = 0, panLastX = 0, panTravel = 0, rubberDragY = 0;
      const isPrimaryNarrow = () => document.body.classList.contains('phone-layout')
        && ['home', 'roam', 'library', 'settings'].includes(S.tab)
        && (!S.currentView || S.currentView.main)
        && !S.detailOpen && !isSearchVisible() && !S.commentsOpen;
      const setDockFromGesture = (compactNext) => {
        if (S.dockCompact === compactNext) return;
        S.dockCompact = compactNext;
        if (compactNext) S.phoneExpanded = false;
        S.homeChipHoldUntil = Date.now() + 700;
        updateHomeCompact();
      };
      appEl.addEventListener('wheel', event => {
        if (!isPrimaryNarrow()) return;
        const dy = Number(event.deltaY) || 0;
        if (Math.abs(dy) < 2) return;
        if (wheelTravel !== 0 && (dy > 0) !== (wheelTravel > 0)) wheelTravel = 0;
        wheelTravel += dy;
        if (wheelTravel > 28) { wheelTravel = 0; setDockFromGesture(true); }
        else if (wheelTravel < -28) { wheelTravel = 0; setDockFromGesture(false); }
      }, { passive: true });
      const resetViewRubber = () => {
        if (!panActive) return;
        panActive = false; panTravel = 0; rubberDragY = 0;
        const v = $('#view');
        if (v && v._lxRubberActive) {
          v._lxRubberActive = false;
          v.style.transition = 'transform .34s cubic-bezier(.22,1,.36,1)';
          v.style.transform = '';
        }
      };
      appEl.addEventListener('pointerdown', event => {
        if (!isPrimaryNarrow() || (event.button !== 0 && event.pointerType === 'mouse')) return;
        panActive = true; panLastY = event.clientY; panLastX = event.clientX; panTravel = 0; rubberDragY = 0;
      }, { passive: true });
      appEl.addEventListener('pointermove', event => {
        if (!panActive || !isPrimaryNarrow()) return;
        const dy = event.clientY - panLastY;
        const dx = event.clientX - panLastX;
        panLastY = event.clientY; panLastX = event.clientX;
        if (Math.abs(dy) <= Math.abs(dx) || Math.abs(dy) < 0.5) return;
        if (appEl.scrollHeight <= appEl.clientHeight + 8 && S.tab !== 'roam') {
          const v = $('#view');
          if (v) {
            v._lxRubberActive = true;
            v.style.transition = 'none';
            rubberDragY = Math.max(-120, Math.min(120, rubberDragY + dy));
            v.style.transform = `translateY(${(Math.tanh(rubberDragY / 85) * 20).toFixed(1)}px)`;
          }
        }
        const travelDelta = -dy;
        if (panTravel !== 0 && (travelDelta > 0) !== (panTravel > 0)) panTravel = 0;
        panTravel += travelDelta;
        if (panTravel > 36) { panTravel = 0; setDockFromGesture(true); }
        else if (panTravel < -36) { panTravel = 0; setDockFromGesture(false); }
      }, { passive: true });
      appEl.addEventListener('pointerup', resetViewRubber, { passive: true });
      appEl.addEventListener('pointercancel', resetViewRubber, { passive: true });
      appEl.addEventListener('pointerleave', resetViewRubber, { passive: true });
    }
    const back = $('#floating-back');
    if (back) {
      // #app-header 已全页吸顶，#back-btn 始终在 (40px, 38px) 42×42 一镜到底停留；
      // 仅当 #back-btn 不在视口时才启用尺寸与坐标完全一致的 #floating-back，避免双球叠加。
      const backBtn = $('#back-btn');
      const stickyBackVisible = Boolean(backBtn && !backBtn.classList.contains('hidden') && !backBtn.classList.contains('back-off') && backBtn.getBoundingClientRect().bottom > 8);
      const view = S.currentView;
      const canBack = !stickyBackVisible && !!view && !['home','roam','library','settings'].includes(view.name) && scroll > 90 && !S.detailOpen && !searchVisible && !S.commentsOpen;
      back.classList.toggle('off', !canBack);
    }
    if (isPageFloatSearchOpen()) {
      const pfs = $('#page-float-search');
      if (pfs) applyPageFloatSearchRect(pfs, computePageFloatSearchTargetRect(pageFloatSearchSession && pageFloatSearchSession.originRect));
    }
  }
  function bindDragDeform() {
    window.LxGlass.bindInteractions();
    const animations = new WeakMap();
    let pressed = null;
    const selector = 'button,select,[role="button"],[role="tab"],[role="switch"],.menu-row,input[type="checkbox"],input[type="radio"],input[type="range"]';
    function controlFrom(target) {
      if (!(target instanceof Element) || target.closest('textarea,input:not([type="checkbox"]):not([type="radio"]):not([type="range"]),[contenteditable="true"]')) return null;
      // The dock spring scales its skin and content together; avoid a second
      // per-button scale multiplying the shared press amplitude.
      if (target.closest('#dock,#nav')) return null;
      for (let node = target; node && node !== document.body; node = node.parentElement) {
        if ((node.matches(selector) || typeof node.onclick === 'function') && !node.disabled && node.getAttribute('aria-disabled') !== 'true') return node;
      }
      return null;
    }
    function animateScale(node, value) {
      // The material spring transforms glass controls with their foreground.
      if (node.matches('.glass:not(.modal):not(.popover)')) return;
      const scale = parseFloat(getComputedStyle(node).scale) || 1;
      animations.get(node)?.cancel();
      const animation = node.animate([{ scale }, { scale: value }], { duration: 160, easing: 'cubic-bezier(.2,.8,.2,1)', fill: 'forwards' });
      animations.set(node, animation);
      if (value === 1) animation.finished.then(() => {
        if (animations.get(node) === animation) { animation.cancel(); animations.delete(node); }
      }).catch(() => {});
    }
    function release() {
      if (!pressed) return;
      pressed.classList.remove('control-pressed');
      animateScale(pressed, 1); pressed = null;
    }
    function press(node) {
      release();
      if (!node) return;
      pressed = node; node.classList.add('control-pressed'); animateScale(node, 1.03);
    }
    document.addEventListener('pointerdown', event => {
      if (event.button === 0 && event.isPrimary !== false) press(controlFrom(event.target));
    }, true);
    document.addEventListener('keydown', event => {
      if (!event.repeat && (event.key === ' ' || event.key === 'Enter')) press(controlFrom(event.target));
    }, true);
    document.addEventListener('keyup', event => { if (event.key === ' ' || event.key === 'Enter') release(); }, true);
    window.addEventListener('pointerup', release, true);
    window.addEventListener('pointercancel', release, true);
    window.addEventListener('blur', release);
    document.addEventListener('visibilitychange', () => { if (document.hidden) release(); });
    // Pointer events released over the playback iframe do not bubble to this
    // document. Clear both feedback layers there without changing click targets.
    function releaseAcrossFrames() {
      release(); window.LxGlass.release();
      document.dispatchEvent(new Event('lxmine-pointer-release'));
    }
    for (const frame of document.querySelectorAll('iframe')) {
      const bind = () => {
        try {
          frame.contentWindow.addEventListener('pointerup', releaseAcrossFrames, true);
          frame.contentWindow.addEventListener('pointercancel', releaseAcrossFrames, true);
        } catch (_) {}
      };
      frame.addEventListener('load', bind); bind();
    }
  }
  function bindAudio() {
    audio.addEventListener('timeupdate', () => {
      if (S.resolving || !audio.duration) return;
      if (audioBuffering && audio.readyState >= 3 && !audio.seeking) {
        audioBuffering = false;
        audioStallRecoverCount = 0;
        clearAudioStallWatchdog();
      }
      if (S.playing && listenTrackSong) {
        const now = Date.now();
        if (listenTrackLastTickAt > 0) {
          listenTrackAccumMs += Math.min(2500, Math.max(0, now - listenTrackLastTickAt));
        }
        listenTrackLastTickAt = now;
        const dur = Math.max(Number(S.duration) || 0, durationOf(listenTrackSong));
        reportListenTime(listenTrackSong, dur, false);
        if (!listenTrackCommitted && (listenTrackAccumMs >= 90000 || (dur > 30000 && listenTrackAccumMs >= dur * 0.65))) {
          flushListenHabit(false);
        }
      }
      updateProgress();
      if (Date.now() - (bindAudio.lastSave || 0) > 5000) { bindAudio.lastSave = Date.now(); savePlayback(); }
    });
    audio.addEventListener('seeked', () => {
      const curMs = (audio.currentTime || 0) * 1000;
      if (pendingStartSeekMs > 0 && pendingStartSeekToken === S.resolveToken) {
        if (Math.abs(curMs - pendingStartSeekMs) <= 2500) {
          pendingStartSeekMs = 0;
          pendingStartSeekToken = 0;
          seekGuardUntil = 0;
          seekGuardTarget = -1;
        }
      } else if (seekGuardTarget < 0 || Math.abs(curMs - seekGuardTarget) <= 2500 || Date.now() >= seekGuardUntil) {
        seekGuardUntil = 0;
        seekGuardTarget = -1;
      }
      if (!S.resolving && audio.duration) updateProgress();
    });
    audio.addEventListener('loadedmetadata', () => {
      applyPendingStartSeek();
      updateProgress();
      if (S.autoMixEnabled) refreshAutoMixPlan();
    });
    audio.addEventListener('canplay', () => {
      applyPendingStartSeek();
    });
    audio.addEventListener('waiting', () => {
      audioBuffering = true;
      pushStageClock(true);
      scheduleAudioStallWatchdog();
    });
    audio.addEventListener('stalled', () => {
      if (!audio.paused && audio.readyState < 3) {
        audioBuffering = true;
        pushStageClock(true);
        scheduleAudioStallWatchdog();
      }
    });
    audio.addEventListener('canplaythrough', () => {
      if (audioBuffering) {
        audioBuffering = false;
        clearAudioStallWatchdog();
        pushStageClock(true);
      }
    });
    audio.addEventListener('play', () => { if (playPauseFadeMode !== 'out') setPlaying(true); });
    audio.addEventListener('playing', () => {
      audioBuffering = false;
      audioStallRecoverCount = 0;
      clearAudioStallWatchdog();
      applyPendingStartSeek();
      if (typeof audioFxGraph !== 'undefined' && audioFxGraph && audioFxGraph.ctx && audioFxGraph.ctx.state !== 'running') {
        try { audioFxGraph.ctx.resume().catch(() => {}); } catch (_) {}
      }
      if (!S.autoMixActive && !autoMixHandoffActive && playPauseFadeMode === '' && S.volume > 0.02 && audio.volume < 0.01) {
        try { audio.volume = Math.max(0, Math.min(1, Number(S.volume) || 0)); } catch (_) {}
      }
      pushStageClock(true);
      S.consecutiveAutoSkipCount = 0;
      if (!S.current) return;
      S.recentlyPlayed = [Object.assign({}, S.current), ...S.recentlyPlayed.filter(song => identity(song) !== identity(S.current))];
      scheduleSaveStore(400);
      if (S.currentView.name === 'library' && !S.detailOpen && !isSearchVisible()) renderLibrary();
    });
    audio.addEventListener('pause', () => {
      listenTrackLastTickAt = 0;
      audioBuffering = false;
      clearAudioStallWatchdog();
      if (autoMixHandoffActive || window.__lxSfBarrierHold) return;
      if (S.playRequested && !audio.ended && !S.resolving && playPauseFadeMode !== 'out') {
        externalCallPaused = true;
      }
      if (playPauseFadeMode !== 'out') setPlaying(false);
    });
    audio.addEventListener('ended', () => {
      if (S.autoMixActive || autoMixHandoffActive || S.previewRecovering) return;
      const song = S.current;
      const expectedMs = song ? effectiveExpectedDurationMs(song) : 0;
      const endedAtMs = Math.max(Number(S.position) || 0, (audio.currentTime || 0) * 1000);
      const isPrematureVip = Boolean(
        song && !song.localUrl && song.provider !== 'local' &&
        expectedMs >= 75000 && endedAtMs >= 2500 &&
        endedAtMs < expectedMs * 0.72 && (expectedMs - endedAtMs) >= 22000
      );
      if (isPrematureVip) {
        const recovered = recoverVipPreviewOrShortStream(Math.max(0, endedAtMs - 1200), 'preview', () => {
          if (S.mode === '单曲循环') { seekTo(0); audio.play().catch(() => {}); return; }
          const last = S.queueIndex >= S.queue.length - 1;
          if (S.mode === '顺序播放' && last) { setPlaying(false); return; }
          nextSong(1, { fromAutoAdvance: true });
        });
        if (recovered) return;
      }
      setPlaying(false);
      flushListenHabit(true);
      if (S.sleepMode === 'song' || S.sleepPendingStop) {
        clearSleepTimer(true);
        notify('定时关闭已到，当前歌曲已播完暂停');
        return;
      }
      if (S.mode === '单曲循环') { seekTo(0); audio.play().catch(() => {}); return; }
      if (S.roamMode) {
        void advanceRoam(1, { fromAutoAdvance: true });
        return;
      }
      const last = S.queueIndex >= S.queue.length - 1;
      if (S.mode === '顺序播放' && last) return;
      nextSong(1, { fromAutoAdvance: true });
    });
    audio.addEventListener('loadedmetadata', () => {
      if (S.resolving || S.previewRecovering || autoMixHandoffActive) return;
      const song = S.current;
      const actualMs = Number.isFinite(audio.duration) ? audio.duration * 1000 : 0;
      const mismatch = classifyStreamDurationMismatch(song, actualMs);
      if (mismatch !== 'ok') {
        audio.pause();
        const token = S.resolveToken;
        const stopExhausted = () => handleMismatchExhausted(token, mismatch);
        const started = recoverVipPreviewOrShortStream(0, mismatch, stopExhausted);
        if (!started && !S.previewRecovering) stopExhausted();
      }
    });
    audio.addEventListener('error', () => {
      if (S.resolving || !audio.getAttribute('src') || !S.playbackUrl) return;
      const song = S.current;
      const key = song ? identity(song) : '';
      const isOnlineTrack = song && !song.localUrl && song.source !== 'local' && song.provider !== 'local';
      if (isOnlineTrack && typeof navigator !== 'undefined' && navigator.onLine === false) {
        cancelPlayPauseFade(false);
        audio.pause();
        audio.removeAttribute('src');
        S.playbackUrl = '';
        S.loadedSongKey = '';
        setPlaying(false);
        notify('当前网络已断开，无法播放未缓存的在线歌曲');
        return;
      }
      if (song && !song.localUrl && S.previewRetryKey !== key) {
        S.previewRetryKey = key;
        const token = S.resolveToken;
        resolveWithFallback(song, { forceResolve: true, raceAll: true, excludeSourceIds: S.activeSourceId ? [S.activeSourceId] : [] })
          .then(resolved => {
            if (token !== S.resolveToken || !resolved || !resolved.url) return;
            S.playbackUrl = resolved.url;
            S.currentResolvedSourceId = resolved.sourceId || S.activeSourceId || '';
            S.currentResolvedSourceName = String(resolved.sourceName || '');
            setDeckSource(audio, resolved.url);
            S.loadedSongKey = key;
            if (S.playRequested) resumeWithFade(true).catch(() => {});
          })
          .catch(() => {
            if (token === S.resolveToken) {
              audio.pause();
              audio.removeAttribute('src');
              S.playbackUrl = '';
              S.loadedSongKey = '';
              setPlaying(false);
              if (typeof navigator !== 'undefined' && navigator.onLine === false) {
                notify('当前网络已断开，无法播放未缓存的在线歌曲');
              }
            }
          });
        return;
      }
      setPlaying(false);
    });
    audio.volume = S.volume;
    updateVolumeUI();
    function resumeAfterCallOrSession() {
      externalCallPaused = false;
      clearTimeout(externalCallResumeTimer);
      S.playRequested = true;
      if (S.resolving || !S.current) return;
      const curKey = identity(S.current);
      if (!audio.getAttribute('src') || !S.playbackUrl || S.loadedSongKey !== curKey || audio.error) {
        playSong(S.current, S.queue, { startMs: S.position, fromSearch: S.playingFromSearch });
      } else {
        resumeWithFade(false).catch(() => {
          if (S.current) playSong(S.current, S.queue, { startMs: S.position, fromSearch: S.playingFromSearch });
        });
      }
    }
    let bluetoothHandsFreeActive = false;
    async function detectHandsFreeCallDevice() {
      try {
        if (!navigator.mediaDevices?.enumerateDevices) return false;
        const list = await navigator.mediaDevices.enumerateDevices();
        return list.some(d => d && d.kind === 'audiooutput' && /hands-?free|ag audio|hfp|communications/i.test(String(d.label || '')));
      } catch (_) {
        return false;
      }
    }
    if (navigator.mediaDevices?.addEventListener) {
      navigator.mediaDevices.addEventListener('devicechange', async () => {
        const nowHfp = await detectHandsFreeCallDevice();
        const wasHfp = bluetoothHandsFreeActive;
        bluetoothHandsFreeActive = nowHfp;
        if (!nowHfp && (wasHfp || externalCallPaused) && externalCallPaused && !S.playing && S.current) {
          clearTimeout(externalCallResumeTimer);
          externalCallResumeTimer = setTimeout(() => {
            if (externalCallPaused && !S.playing && S.current) resumeAfterCallOrSession();
          }, 480);
        }
      });
    }
    if ('mediaSession' in navigator) {
      try {
        navigator.mediaSession.setActionHandler('play', () => {
          resumeAfterCallOrSession();
        });
        navigator.mediaSession.setActionHandler('pause', async () => {
          const wasPlayingNow = !!(S.playing || S.playRequested);
          pauseWithFade(true);
          if (wasPlayingNow) {
            const hfp = await detectHandsFreeCallDevice();
            if (hfp) {
              bluetoothHandsFreeActive = true;
              externalCallPaused = true;
            } else {
              externalCallPaused = false;
            }
          }
        });
        navigator.mediaSession.setActionHandler('previoustrack', () => nextSong(-1));
        navigator.mediaSession.setActionHandler('nexttrack', () => nextSong(1));
        navigator.mediaSession.setActionHandler('seekto', details => { if (details && Number.isFinite(details.seekTime)) seekTo(details.seekTime * 1000); });
      } catch (_) {}
    }
  }
  function bindKeyboard() {
    document.addEventListener('keydown', event => {
      if (shortcutRecorderCleanup) return;
      if (S.roamIpodMode && S.roamIpodLocked && !event.target.closest?.('.roam-ipod-lock-btn')) { event.preventDefault(); return; }
      const target = event.target;
      if (target && (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.tagName === 'SELECT' || target.isContentEditable)) return;
      if ((event.key === ' ' || event.key === 'Enter') && target?.closest('button,[role="button"],[role="tab"],[role="switch"]')) return;
      if (event.key === 'Escape') { goBack(); return; }
      const combo = shortcutEventToCombo(event);
      if (!combo) return;
      const map = Object.assign({}, DEFAULT_SHORTCUTS, S.shortcuts || {});
      const matched = Object.keys(map).find(action => map[action] && map[action] === combo);
      if (matched) {
        event.preventDefault();
        dispatchShortcutAction(matched);
      }
    });
  }
  let downloadsRefreshTimer = 0;
  function bindIpcEvents() {
    window.addEventListener('focus', checkPendingSync);
    window.lxMusic?.onHuaweiChanged?.(async status => {
      const hadPrev = Boolean(S.huaweiStatus);
      const prevLogged = Boolean(S.huaweiStatus && S.huaweiStatus.loggedIn);
      const prevDigest = Boolean(S.huaweiStatus && S.huaweiStatus.digestConfigured);
      S.huaweiStatus = status || null;
      await syncHuaweiCachedTracks(true);
      if (S.currentView?.name === 'settings') renderSettings();
      else if (S.currentView?.name === 'settings-playback') renderPlaybackSettings();
      else if (S.currentView?.name === 'settings-accounts' || S.currentView?.name === 'settings-huawei') renderAccountsSettings();
      if (S.searchOpen) renderSearchChips();
      if (hadPrev && (Boolean(status && status.loggedIn) !== prevLogged || Boolean(status && status.digestConfigured) !== prevDigest)) {
        loadHome(true).catch(() => {});
      }
    });
    window.lxMusic?.onAccountsChanged?.(async status => {
      S.accountsStatus = status || null;
      await syncAccountCachedFavorites(true);
      if (S.currentView?.name === 'settings') renderSettings();
      else if (S.currentView?.name === 'settings-playback') renderPlaybackSettings();
      else if (S.currentView?.name === 'settings-accounts' || S.currentView?.name === 'settings-huawei') renderAccountsSettings();
    });
    window.desktopWindow?.onGlobalHotkey?.(payload => {
      if (payload && payload.action) dispatchShortcutAction(payload.action);
    });
    window.desktopWindow?.onDesktopLyricsEnabledState?.(data=>{S.desktopLyrics=!!data.enabled;saveStore();updateDesktopLyricsButton();if(S.desktopLyrics)pushDesktopLyrics(true);if(S.currentView?.name==='lyrics-settings')renderLyricsSettings();});
    window.desktopWindow?.onDesktopLyricsLockState?.(data=>{S.desktopLyricsLocked=!!data.locked;saveStore();if(S.currentView?.name==='lyrics-settings')renderLyricsSettings();});
    function openDesktopLyricsSettingsFromOverlay() {
      document.querySelectorAll('.modal-backdrop,.menu-backdrop').forEach(node => { try { node.remove(); } catch (_) {} });
      if (S.detailOpen) closeDetail({ suppressRestoreSearch: true });
      if (S.commentsOpen) { S.commentsOpen = false; $('#comments-overlay')?.classList.add('hidden'); }
      if (S.searchOpen) { S.searchOpen = false; $('#search-overlay')?.classList.add('hidden'); }
      $('#timeline')?.classList.add('hidden');
      setTab('settings');
      if (S.currentView?.name !== 'lyrics-settings') {
        pushView({ name: 'lyrics-settings', title: '歌词设置', main: false });
      } else {
        renderLyricsSettings();
      }
      const scrollToDesktop = () => {
        const anchor = document.getElementById('settings-desktop-lyrics-section') || document.getElementById('settings-desktop-lyrics-card');
        const scroller = $('#app');
        if (anchor && scroller) {
          const top = Math.max(0, anchor.getBoundingClientRect().top - scroller.getBoundingClientRect().top + scroller.scrollTop - 104);
          scroller.scrollTo({ top, behavior: 'smooth' });
        }
      };
      requestAnimationFrame(() => setTimeout(scrollToDesktop, 120));
    }
    window.desktopWindow?.onDesktopLyricsAction?.(action=>{
      if(action==='prev')nextSong(-1);
      else if(action==='next')nextSong(1);
      else if(action==='toggle')togglePlayback();
      else if(action==='open-lyrics-settings')openDesktopLyricsSettingsFromOverlay();
    });
    if (window.lxMusic && window.lxMusic.onDownloadsChanged) window.lxMusic.onDownloadsChanged(jobs => {
      S.downloads = Array.isArray(jobs) ? jobs : [];
      if (S.currentView.name === 'downloads') {
        clearTimeout(downloadsRefreshTimer);
        downloadsRefreshTimer = setTimeout(() => {
          if (S.currentView.name === 'downloads') renderDownloads(true);
        }, 120);
      }
    });
    const syncEvents = ['devices-changed', 'incoming', 'applied', 'handoff-claimed'];
    syncEvents.forEach(name => {
      if (!window.lxMusic || !window.lxMusic.onSyncEvent) return;
      try {
        window.lxMusic.onSyncEvent(name, async data => {
          if (name === 'devices-changed') { S.devices = data || []; refreshLanHandoffCandidate(); }
          else if (name === 'incoming') checkPendingSync();
          else if (name === 'applied') { await refreshSyncedLibrary(data); }
          else if (name === 'handoff-claimed') { handleIncomingLanHandoffClaimed(data); }
        });
      } catch (_) {}
    });
    initHandoffIsland();
    if (window.LxMineSoundfieldUI) {
      let sfBarrierResumeTimer = 0;
      let sfPeerTickTimer = 0;
      let sfPeerSyncedSongKey = '';
      let sfPeerAnchor = null;

      function updateSoundfieldButton() {
        const btn = $('#soundfield-btn');
        if (!btn) return;
        const active = Boolean(window.LxMineSoundfieldUI && window.LxMineSoundfieldUI.isActive());
        btn.classList.toggle('active', active);
        btn.setAttribute('aria-pressed', String(active));
      }

      function tickPeerPlayerClock() {
        if (!sfPeerAnchor || !window.LxMineSoundfieldUI?.isSlaveMode?.()) return;
        const a = sfPeerAnchor;
        let nextPos = a.posMs;
        if (a.playing && a.posAtLocalMs > 0) {
          nextPos = Math.max(0, a.posMs + (Date.now() - a.posAtLocalMs));
          if (S.duration > 0) nextPos = Math.min(S.duration, nextPos);
        }
        S.position = nextPos;
        S.playing = Boolean(a.playing);
        updateProgress(nextPos);
        syncLyric(false);
        pushStageClock(false);
        if (S.desktopLyrics) pushDesktopLyrics(false);
      }

      function syncPeerPlayerFromSoundfield(snap) {
        const sl = snap && snap.slave;
        if (!sl) return;
        if (S.playing || !audio.paused) {
          try { audio.pause(); } catch (_) {}
        }
        const song = sl.song;
        if (song && (song.id || song.name)) {
          const syncedSong = buildPlayableSongFromSoundfield(song);
          const key = `${syncedSong.source}:${syncedSong.id}:${syncedSong.name}`;
          if (key !== sfPeerSyncedSongKey) {
            sfPeerSyncedSongKey = key;
            // Clear stale local audio state so clicking Play after dissolve cleanly resolves this song!
            if (audio.getAttribute('src')) {
              try { audio.pause(); audio.removeAttribute('src'); audio.load(); } catch (_) {}
            }
            S.playbackUrl = '';
            S.loadedSongKey = '';
            S.resolving = false;
            S.current = syncedSong;
            S.duration = syncedSong.durationMs || 0;
            S.position = Number(sl.posMs) || 0;
            S.lyrics = [];
            S.lyricIndex = -1;
            const tok = ++S.resolveToken;
            setStageSong(syncedSong, true);
            updateDock();
            renderDetailLyrics();
            pushStageMetadata();
            // 优先从主控局域网 HTTP 零延迟拉取主控已加载的完整歌词包；失败再走本地/在线多平台歌词检索
            const applyLeaderOrOnlineLyrics = async () => {
              let appliedFromLeader = false;
              if (window.soundfield && typeof window.soundfield.fetchLeaderLyrics === 'function') {
                try {
                  const res = await window.soundfield.fetchLeaderLyrics();
                  if (tok === S.resolveToken && res && res.ok && Array.isArray(res.lines) && res.lines.length > 0) {
                    const tMap = new Map();
                    (Array.isArray(res.translation) ? res.translation : []).forEach(t => {
                      if (t && t.text) tMap.set(Math.floor((Number(t.timeMs) || 0) / 250), String(t.text));
                    });
                    const rMap = new Map();
                    (Array.isArray(res.romaji) ? res.romaji : []).forEach(r => {
                      if (r && r.text) rMap.set(Math.floor((Number(r.timeMs) || 0) / 250), String(r.text));
                    });
                    S.lyrics = res.lines.map(l => {
                      const tms = Math.max(0, Math.round(Number(l.timeMs) || 0));
                      const bk = Math.floor(tms / 250);
                      return {
                        time: tms,
                        timeMs: tms,
                        text: String(l.text || ''),
                        words: Array.isArray(l.words) ? l.words : [],
                        translation: tMap.get(bk) || tMap.get(bk - 1) || tMap.get(bk + 1) || '',
                        romaji: rMap.get(bk) || rMap.get(bk - 1) || rMap.get(bk + 1) || '',
                      };
                    });
                    S.lyricIndex = -1;
                    appliedFromLeader = true;
                    renderDetailLyrics();
                    pushStageMetadata();
                    syncLyric(true);
                  }
                } catch (_) {}
              }
              if (!appliedFromLeader && tok === S.resolveToken) {
                loadLyrics(syncedSong, tok);
              }
            };
            void applyLeaderOrOnlineLyrics();
          } else if (syncedSong.durationMs > 0 && S.duration !== syncedSong.durationMs) {
            S.duration = syncedSong.durationMs;
          }
        }
        // 若完整歌词尚未加载完成，先用主控实时广播的当前/下一句歌词即时展示，彻底避免空白歌词
        if ((!Array.isArray(S.lyrics) || S.lyrics.length === 0) && sl.lyricLine) {
          const curMs = Math.max(0, Number(sl.posMs) || 0);
          const preview = [{ time: Math.max(0, curMs - 500), timeMs: Math.max(0, curMs - 500), text: String(sl.lyricLine), translation: String(sl.lyricTrans || ''), romaji: '', words: [], _sfPreview: true }];
          if (sl.lyricNext) preview.push({ time: curMs + 3500, timeMs: curMs + 3500, text: String(sl.lyricNext), translation: '', romaji: '', words: [], _sfPreview: true });
          S.lyrics = preview;
          S.lyricIndex = 0;
          renderDetailLyrics();
          pushStageMetadata();
        } else if (Array.isArray(S.lyrics) && S.lyrics.length > 0 && S.lyrics[0]._sfPreview && sl.lyricLine && S.lyrics[0].text !== sl.lyricLine) {
          const curMs = Math.max(0, Number(sl.posMs) || 0);
          const preview = [{ time: Math.max(0, curMs - 500), timeMs: Math.max(0, curMs - 500), text: String(sl.lyricLine), translation: String(sl.lyricTrans || ''), romaji: '', words: [], _sfPreview: true }];
          if (sl.lyricNext) preview.push({ time: curMs + 3500, timeMs: curMs + 3500, text: String(sl.lyricNext), translation: '', romaji: '', words: [], _sfPreview: true });
          S.lyrics = preview;
          S.lyricIndex = 0;
          renderDetailLyrics();
          pushStageMetadata();
        }
        const wasPlaying = S.playing;
        S.playing = Boolean(sl.playing);
        const posAtLocalMs = (Number(sl.posAtMasterMs) || Date.now()) + (Number(sl.clockOffsetMs) || 0);
        sfPeerAnchor = {
          playing: Boolean(sl.playing),
          posMs: Number(sl.posMs) || 0,
          posAtLocalMs,
        };
        if (wasPlaying !== S.playing) {
          updateDock();
          pushStageClock(true);
        }
        if (!sfPeerTickTimer) {
          sfPeerTickTimer = setInterval(tickPeerPlayerClock, 200);
        }
        tickPeerPlayerClock();
      }

      function exitPeerPlayerFromSoundfield() {
        sfPeerAnchor = null;
        sfPeerSyncedSongKey = '';
        if (sfPeerTickTimer) { clearInterval(sfPeerTickTimer); sfPeerTickTimer = 0; }
        S.resolving = false;
        // If the synced track was never loaded into the local <audio> element, ensure loadedSongKey stays cleared
        // so tapping Play immediately triggers full online/local resolution instead of resuming stale audio.
        if (!S.playbackUrl || !audio.getAttribute('src')) {
          S.loadedSongKey = '';
        }
        if (S.current && (S.current.source === 'local' || S.current.provider === 'local') && !S.current.localUrl) {
          // Leader's local file does not exist on this PC: allow seamless online cross-platform match when user taps Play.
          S.current = Object.assign({}, S.current, { source: 'wy', lxSource: 'wy', provider: 'netease', id: `sf-${S.current.name || ''}` });
        }
        S.playing = !audio.paused;
        updateDock();
        pushStageClock(true);
      }

      window.LxMineSoundfieldUI.init({
        modal,
        closeModal,
        notify,
        ensureAudioFxGraph,
        pushPlaybackMeta: pushSoundfieldMeta,
        pauseLocalForSlave: () => {
          if (S.playing || !audio.paused) {
            try { pauseWithFade(true); } catch (_) { try { audio.pause(); } catch (_) {} }
          }
        },
        syncPeerPlayer: syncPeerPlayerFromSoundfield,
        exitPeerPlayer: exitPeerPlayerFromSoundfield,
        onLeaderBarrierHold: (payload) => {
          clearTimeout(sfBarrierResumeTimer);
          window.LxMineSoundfieldAudio?.setMasterBarrierHold?.(true);
          if (payload && payload.wantPlaying && !audio.paused) {
            window.__lxSfBarrierHold = true;
            try { audio.pause(); } catch (_) {}
          }
        },
        onLeaderBarrierCommit: (payload) => {
          clearTimeout(sfBarrierResumeTimer);
          ensureAudioFxGraph();
          if (!payload) {
            window.__lxSfBarrierHold = false;
            window.LxMineSoundfieldAudio?.setMasterBarrierHold?.(false);
            return;
          }
          if (window.LxMineSoundfieldAudio?.setMasterBarrierCompensation) {
            window.LxMineSoundfieldAudio.setMasterBarrierCompensation(Number(payload.masterLatencyCompMs) || 0);
          }
          if (!payload.wantPlaying) {
            window.__lxSfBarrierHold = false;
            window.LxMineSoundfieldAudio?.setMasterBarrierHold?.(false);
            return;
          }
          const targetSec = Math.max(0, (Number(payload.targetPosMs) || 0) / 1000);
          const leadMs = Number(window.LxMineSoundfieldUI.getState?.()?.leadMs) || 180;
          const releaseAt = Math.max(Date.now(), (Number(payload.startAtMasterMs) || Date.now()) - leadMs);
          const waitMs = Math.max(0, releaseAt - Date.now());
          sfBarrierResumeTimer = setTimeout(() => {
            window.__lxSfBarrierHold = false;
            if (!S.current) {
              window.LxMineSoundfieldAudio?.setMasterBarrierHold?.(false);
              return;
            }
            ensureAudioFxGraph();
            if (Number.isFinite(audio.duration) && audio.duration > 0 && Math.abs((audio.currentTime || 0) - targetSec) > 0.08) {
              try { audio.currentTime = targetSec; } catch (_) {}
            }
            // Release PCM tap right as audio resumes so zero silence packets prime peer buffers early!
            window.LxMineSoundfieldAudio?.setMasterBarrierHold?.(false);
            if (audio.paused) {
              audio.play().catch(() => {});
            }
            S.playing = true;
            updateDock();
            pushSoundfieldMeta(true, { fromBarrier: true, playing: true });
          }, waitMs);
        },
        onRemotePlaybackCmd: (cmd) => {
          if (!cmd) return;
          if (cmd.action === 'playback') {
            const op = String(cmd.op || 'toggle');
            if (op === 'toggle') togglePlayback();
            else if (op === 'play') { if (audio.paused) togglePlayback(); }
            else if (op === 'pause') { if (!audio.paused) togglePlayback(); }
            else if (op === 'seek') seekTo(Number(cmd.posMs) || 0);
            else if (op === 'next') nextSong(1, { fromSoundfieldRemote: true });
            else if (op === 'prev') nextSong(-1, { fromSoundfieldRemote: true });
          } else if (cmd.action === 'play-song' && cmd.song) {
            const playable = buildPlayableSongFromSoundfield(cmd.song);
            if (playable) playSong(playable, S.queue, { fromSoundfieldRemote: true, preserveQueue: true });
          }
        },
        onSummaryChanged: () => {
          updateSoundfieldButton();
          if (S.currentView?.name === 'settings') renderSettings();
        },
      });
      updateSoundfieldButton();
    }
  }
  /* ---------------- 跨设备局域网接续灵动岛（Windows 顶部中央一镜到底） ---------------- */
  let _lanPbLastSentKey = '';
  let _lanPbLastQueueRef = null;
  let _lanPbLastQueueLen = -1;
  function pushLanHandoffPlayback(force = false) {
    if (!window.lxMusic || typeof window.lxMusic.syncUpdatePlayback !== 'function') return;
    if (!S.current) {
      if (_lanPbLastSentKey) {
        _lanPbLastSentKey = '';
        _lanPbLastQueueRef = null;
        _lanPbLastQueueLen = -1;
        window.lxMusic.syncUpdatePlayback(null).catch(() => {});
      }
      return;
    }
    const wireSong = buildSoundfieldWireSong(S.current);
    if (!wireSong || !wireSong.id || wireSong.source === 'local') {
      if (_lanPbLastSentKey) {
        _lanPbLastSentKey = '';
        window.lxMusic.syncUpdatePlayback(null).catch(() => {});
      }
      return;
    }
    const curMs = (!S.resolving && audio && audio.readyState >= 1 && Number.isFinite(audio.currentTime))
      ? Math.max(0, Math.round(audio.currentTime * 1000))
      : Math.max(0, Math.round(Number(S.position) || 0));
    const payload = {
      song: wireSong,
      positionMs: curMs,
      playing: S.playing === true,
      force: Boolean(force),
    };
    const qArr = Array.isArray(S.queue) ? S.queue : [];
    const curKey = `${wireSong.source}:${wireSong.id}`;
    if (force || curKey !== _lanPbLastSentKey || qArr !== _lanPbLastQueueRef || qArr.length !== _lanPbLastQueueLen) {
      _lanPbLastSentKey = curKey;
      _lanPbLastQueueRef = qArr;
      _lanPbLastQueueLen = qArr.length;
      const curIdx = Math.max(0, qArr.findIndex(item => item && identity(item) === identity(S.current)));
      const start = Math.max(0, curIdx - 20);
      payload.queue = qArr.slice(start, start + 40).map(buildSoundfieldWireSong).filter(item => item && item.id && item.source !== 'local');
    }
    window.lxMusic.syncUpdatePlayback(payload).catch(() => {});
  }

  function handleIncomingLanHandoffClaimed(data) {
    if (S.playing || (audio && !audio.paused)) {
      try {
        if (typeof pauseWithFade === 'function') pauseWithFade(true);
        else audio.pause();
      } catch (_) {
        try { audio.pause(); } catch (_) {}
      }
      setPlaying(false);
      savePlayback();
      notify(`已接续至「${(data && data.peerName) || '其他设备'}」播放`, 2200);
    }
  }

  const handoffDismissed = new Map();
  const handoffClaimedGuard = new Map();
  let hiStage = 0;
  let hiActivePeers = [];
  let hiSelectedPeerId = '';
  let hiActivePeer = null;
  let hiHoverExpandTimer = 0;
  let hiHoverFoldTimer = 0;
  let hiTickTimer = 0;
  let hiHideTimer = 0;
  let hiSuccessTimer = 0;
  let hiBound = false;

  function handoffDismissToken(pb) {
    return `${pb.songKey}|${pb.playing ? 1 : 0}`;
  }
  function handoffLivePosMs(pb) {
    if (!pb) return 0;
    let pos = Math.max(0, Number(pb.positionMs) || 0);
    if (pb.playing) {
      const recv = Number(pb.receivedAt || pb.updatedAt || Date.now());
      const age = Math.max(0, Number(pb.peerClockAgeMs) || 0) + Math.max(0, Date.now() - recv);
      pos += age;
    }
    const dur = Math.max(0, Number(pb.durationMs) || 0);
    return dur > 0 ? Math.min(dur, Math.round(pos)) : Math.round(pos);
  }
  function formatIslandClock(ms) {
    const totalSec = Math.max(0, Math.floor((Number(ms) || 0) / 1000));
    const min = Math.floor(totalSec / 60);
    const sec = totalSec % 60;
    return `${min}:${sec < 10 ? '0' : ''}${sec}`;
  }
  function selectHandoffPeer(peerId) {
    const chosen = hiActivePeers.find(d => d && d.id === peerId && d.playback);
    if (!chosen) return;
    hiSelectedPeerId = chosen.id;
    hiActivePeer = chosen;
    updateHandoffIslandDom(chosen);
  }
  let hiPreviewActive = false;
  function buildIslandPreviewPeer() {
    const song = S.current;
    const now = Date.now();
    return {
      id: '__island_preview__',
      name: '本机校准预览',
      platform: 'win32',
      address: '127.0.0.1',
      port: 0,
      lastSeen: now,
      autoSyncPlaylists: false,
      playback: {
        songKey: '__island_preview__',
        id: '__island_preview__',
        source: (song && song.source) || 'lm',
        name: (song && song.name) || '灵动岛位置预览',
        singer: (song && (song.singer || song.artist)) || '拖动设置滑块实时校准',
        album: (song && song.album) || '',
        coverUrl: (song && rawCoverOf(song)) || '',
        durationMs: Math.max(1000, Number((song && song.durationMs) || 240000)),
        positionMs: Number(audio && audio.currentTime ? audio.currentTime * 1000 : 65000),
        playing: true,
        rev: 1,
        updatedAt: now,
        receivedAt: now,
        peerClockAgeMs: 0,
      },
    };
  }
  function applyHandoffIslandPrefs(liveTuning) {
    const root = $('#handoff-island');
    if (!root) return;
    const ip = S.islandPrefs = normalizeIslandPrefs(S.islandPrefs);
    const maxW = Math.max(160, (window.innerWidth || 1200) - 32);
    const compactH = Math.max(24, Math.min(58, 36 + ip.heightDelta));
    const eqScale = Math.max(0.72, Math.min(1.85, compactH / 36));
    const rootScale = Math.sqrt(eqScale);
    const coverSize = Math.max(14, Math.min(42, Math.round(compactH * 0.68)));
    const minW = Math.max(140, Math.round(coverSize + 18 * eqScale + 92));
    const compactW = Math.max(minW, Math.min(maxW, 260 + ip.widthDelta));
    const topY = Math.max(0, Math.min(120, 6 + ip.offsetY));
    const padL = Math.max(4, Math.round((compactH - coverSize) / 2));
    const padR = Math.max(9, Math.round(11 * rootScale));
    const gapPx = Math.max(7, Math.round(9 * rootScale));
    const titlePx = Math.max(10.5, Math.min(14, Math.round(12 * rootScale * 2) / 2));
    const subPx = Math.max(8.5, Math.min(11.5, Math.round(10 * rootScale * 2) / 2));
    const badgePx = Math.max(8.5, Math.min(13, Math.round(10 * rootScale * 2) / 2));
    const eqH = Math.max(10, Math.round(14 * eqScale));
    const eqBarW = Math.max(1.5, Math.round(2.5 * eqScale * 2) / 2);
    const eqGap = Math.max(1.5, Math.round(2.5 * eqScale * 2) / 2);
    const eqPausedH = Math.max(6, Math.round(9 * eqScale));
    const eqMinH = Math.max(3, Math.round(4 * eqScale));
    const eqMaxH = Math.max(9, Math.round(13 * eqScale));
    const eqEndH = Math.max(4, Math.round(6 * eqScale));
    root.style.setProperty('--hi-compact-w', `${compactW}px`);
    root.style.setProperty('--hi-compact-h', `${compactH}px`);
    root.style.setProperty('--hi-compact-inner-h', `${Math.max(20, compactH - 2)}px`);
    root.style.setProperty('--hi-compact-radius', `${Math.round(compactH / 2)}px`);
    root.style.setProperty('--hi-cover-sm', `${coverSize}px`);
    root.style.setProperty('--hi-pad-l', `${padL}px`);
    root.style.setProperty('--hi-pad-r', `${padR}px`);
    root.style.setProperty('--hi-compact-gap', `${gapPx}px`);
    root.style.setProperty('--hi-title-sz', `${titlePx}px`);
    root.style.setProperty('--hi-sub-sz', `${subPx}px`);
    root.style.setProperty('--hi-badge-sz', `${badgePx}px`);
    root.style.setProperty('--hi-eq-h', `${eqH}px`);
    root.style.setProperty('--hi-eq-bar-w', `${eqBarW}px`);
    root.style.setProperty('--hi-eq-gap', `${eqGap}px`);
    root.style.setProperty('--hi-eq-paused-h', `${eqPausedH}px`);
    root.style.setProperty('--hi-eq-min-h', `${eqMinH}px`);
    root.style.setProperty('--hi-eq-max-h', `${eqMaxH}px`);
    root.style.setProperty('--hi-eq-end-h', `${eqEndH}px`);
    root.style.setProperty('--hi-top', `${topY}px`);
    root.style.setProperty('--hi-offset-x', `${ip.offsetX}px`);
    root.classList.toggle('align-left', ip.align === 'left');
    root.classList.toggle('align-right', ip.align === 'right');
    root.classList.toggle('live-tuning', !!liveTuning);
  }
  function updateHandoffIslandDom(peer) {
    const root = $('#handoff-island');
    if (!root || !peer || !peer.playback) return;
    applyHandoffIslandPrefs(false);
    const pb = peer.playback;
    const hasMulti = hiActivePeers.length > 1;
    root.classList.toggle('is-playing', pb.playing === true);
    root.classList.toggle('has-multi', hasMulti);
    const stateText = pb.playing ? '正在播放' : '已暂停';
    const platLabel = syncPlatformLabel(peer.platform);
    const songTitle = pb.name || '未知歌曲';
    const singerText = pb.singer || '未知歌手';
    const peerSub = `${peer.name || 'LxMine'} · ${stateText}`;
    const sourceLabel = hasMulti
      ? `多设备可接续 · ${hiActivePeers.length} 台在线`
      : `来自 ${peer.name || 'LxMine'} (${platLabel}) · ${stateText}`;
    root.querySelectorAll('.hi-song-title').forEach(el => { el.textContent = songTitle; });
    const subEl = root.querySelector('.hi-peer-sub');
    if (subEl) subEl.textContent = peerSub;
    const srcEl = root.querySelector('.hi-source-label');
    if (srcEl) srcEl.textContent = sourceLabel;
    const singerEl = root.querySelector('.hi-singer');
    if (singerEl) singerEl.textContent = singerText;

    const multiBadge = root.querySelector('.hi-multi-badge');
    if (multiBadge) {
      multiBadge.classList.toggle('hidden', !hasMulti);
      if (hasMulti) multiBadge.textContent = `${hiActivePeers.length}台`;
    }
    const tabsEl = root.querySelector('.hi-device-tabs');
    if (tabsEl) {
      tabsEl.classList.toggle('hidden', !hasMulti);
      if (hasMulti) {
        tabsEl.textContent = '';
        for (const dev of hiActivePeers) {
          const tab = document.createElement('button');
          tab.type = 'button';
          tab.className = 'hi-device-tab' + (dev.id === peer.id ? ' active' : '') + (dev.playback && dev.playback.playing ? ' playing' : '');
          tab.setAttribute('role', 'tab');
          tab.setAttribute('aria-selected', dev.id === peer.id ? 'true' : 'false');
          const dot = document.createElement('span');
          dot.className = 'hi-tab-dot';
          const label = document.createElement('span');
          label.className = 'hi-tab-name';
          label.textContent = dev.name || syncPlatformLabel(dev.platform);
          tab.append(dot, label);
          tab.onclick = event => {
            event.stopPropagation();
            selectHandoffPeer(dev.id);
          };
          tabsEl.appendChild(tab);
        }
      } else {
        tabsEl.textContent = '';
      }
    }

    const coverUrl = /^https?:\/\//i.test(String(pb.coverUrl || '')) ? String(pb.coverUrl) : '';
    root.querySelectorAll('.hi-cover').forEach(box => {
      const img = box.querySelector('.hi-cover-img');
      if (!img) return;
      if (!coverUrl) {
        box.classList.remove('has-img');
        img.removeAttribute('src');
        return;
      }
      if (img.dataset.hiSrc !== coverUrl) {
        img.dataset.hiSrc = coverUrl;
        box.classList.remove('has-img');
        img.onload = () => { if (img.dataset.hiSrc === coverUrl) box.classList.add('has-img'); };
        img.onerror = () => { if (img.dataset.hiSrc === coverUrl) box.classList.remove('has-img'); };
        img.src = coverUrl;
      }
    });
    updateHandoffIslandProgress(pb);
  }
  function updateHandoffIslandProgress(pb) {
    const root = $('#handoff-island');
    if (!root || !pb) return;
    const dur = Math.max(0, Number(pb.durationMs) || 0);
    const pos = handoffLivePosMs(pb);
    const timeEl = root.querySelector('.hi-time');
    const trackEl = root.querySelector('.hi-progress-track');
    const fillEl = root.querySelector('.hi-progress-fill');
    if (dur > 0) {
      if (timeEl) {
        timeEl.textContent = `${formatIslandClock(pos)} / ${formatIslandClock(dur)}`;
        timeEl.style.display = '';
      }
      if (trackEl) trackEl.style.display = '';
      if (fillEl) fillEl.style.width = `${Math.max(0, Math.min(100, (pos / dur) * 100)).toFixed(2)}%`;
    } else {
      if (timeEl) timeEl.style.display = 'none';
      if (trackEl) trackEl.style.display = 'none';
    }
  }
  function setHandoffIslandStage(nextStage) {
    const root = $('#handoff-island');
    const scrim = $('#handoff-island-scrim');
    if (!root) return;
    const prev = hiStage;
    hiStage = nextStage;
    const isFolding = nextStage < prev && nextStage !== 3;
    root.classList.toggle('folding', isFolding);
    root.classList.remove('stage-0', 'stage-1', 'stage-2', 'stage-3');
    root.classList.add(`stage-${nextStage}`);
    root.setAttribute('aria-hidden', nextStage === 0 ? 'true' : 'false');
    if (scrim) scrim.classList.toggle('open', nextStage === 2);

    clearInterval(hiTickTimer);
    hiTickTimer = 0;
    if (nextStage === 2 && hiActivePeer && hiActivePeer.playback) {
      updateHandoffIslandProgress(hiActivePeer.playback);
      hiTickTimer = setInterval(() => {
        if (hiStage === 2 && hiActivePeer && hiActivePeer.playback) {
          updateHandoffIslandProgress(hiActivePeer.playback);
        }
      }, 420);
    }
  }
  function dismissLanHandoff(peers) {
    const list = Array.isArray(peers) ? peers : (hiActivePeers.length ? hiActivePeers : (hiActivePeer ? [hiActivePeer] : []));
    let previewDismissed = false;
    for (const target of list) {
      if (target && target.id === '__island_preview__') {
        previewDismissed = true;
        continue;
      }
      if (target && target.playback) {
        handoffDismissed.set(target.id, handoffDismissToken(target.playback));
      }
    }
    if (previewDismissed) hiPreviewActive = false;
    clearTimeout(hiHoverExpandTimer);
    clearTimeout(hiHoverFoldTimer);
    setHandoffIslandStage(0);
    clearTimeout(hiHideTimer);
    hiHideTimer = setTimeout(() => {
      if (hiStage === 0) {
        hiActivePeers = [];
        hiSelectedPeerId = '';
        hiActivePeer = null;
      }
    }, 360);
    refreshLanHandoffCandidate();
  }
  async function acceptLanHandoff(peer) {
    const target = peer || hiActivePeer;
    const pb = target && target.playback;
    if (!target || !pb || hiStage === 3) return;
    if (target.id === '__island_preview__') {
      hiPreviewActive = false;
      setHandoffIslandStage(0);
      refreshLanHandoffCandidate();
      notify('已结束灵动岛校准预览');
      return;
    }
    clearTimeout(hiHoverExpandTimer);
    clearTimeout(hiHoverFoldTimer);
    clearTimeout(hiHideTimer);
    clearTimeout(hiSuccessTimer);
    handoffClaimedGuard.set(`${target.id}|${pb.songKey}`, Date.now() + 5000);
    handoffDismissed.set(target.id, `${pb.songKey}|0`);
    setHandoffIslandStage(3);
    hiSuccessTimer = setTimeout(() => {
      setHandoffIslandStage(0);
      clearTimeout(hiHideTimer);
      hiHideTimer = setTimeout(() => {
        if (hiStage === 0) {
          hiActivePeers = [];
          hiSelectedPeerId = '';
          hiActivePeer = null;
        }
      }, 360);
    }, 960);

    const fallbackPosMs = handoffLivePosMs(pb);
    const fallbackSong = buildPlayableSongFromSoundfield(pb);
    let claimed = null;
    try {
      if (window.lxMusic && typeof window.lxMusic.syncClaimHandoff === 'function') {
        claimed = await window.lxMusic.syncClaimHandoff(target.id, pb.songKey);
      }
    } catch (_) {}
    const targetSong = (claimed && claimed.accepted && claimed.song && claimed.song.id)
      ? buildPlayableSongFromSoundfield(claimed.song)
      : fallbackSong;
    const rawQueue = (claimed && claimed.accepted && Array.isArray(claimed.queue) && claimed.queue.length)
      ? claimed.queue.map(buildPlayableSongFromSoundfield).filter(Boolean)
      : (targetSong ? [targetSong] : []);
    const targetQueue = rawQueue.length ? rawQueue : (targetSong ? [targetSong] : []);
    const targetPosMs = (claimed && claimed.accepted && Number.isFinite(Number(claimed.positionMs)) && Number(claimed.positionMs) >= 0)
      ? Math.round(Number(claimed.positionMs))
      : fallbackPosMs;
    refreshLanHandoffCandidate();
    if (targetSong) {
      await playSong(targetSong, targetQueue, { startMs: targetPosMs, autoPlay: true, forceResolve: true });
    }
  }
  function refreshLanHandoffCandidate() {
    if (hiStage === 3) return;
    const sfActive = Boolean(window.LxMineSoundfieldUI && window.LxMineSoundfieldUI.isActive && window.LxMineSoundfieldUI.isActive());
    if (S.lanHandoffEnabled === false || sfActive) {
      if (hiStage !== 0) {
        setHandoffIslandStage(0);
        clearTimeout(hiHideTimer);
        hiHideTimer = setTimeout(() => {
          if (hiStage === 0) {
            hiActivePeers = [];
            hiSelectedPeerId = '';
            hiActivePeer = null;
          }
        }, 360);
      }
      return;
    }
    const now = Date.now();
    const onlineIds = new Set();
    const candidates = [];
    for (const dev of (Array.isArray(S.devices) ? S.devices : [])) {
      if (!dev || !dev.id) continue;
      onlineIds.add(dev.id);
      const pb = dev.playback;
      if (!pb || !pb.id || !pb.name) continue;
      const guardUntil = handoffClaimedGuard.get(`${dev.id}|${pb.songKey}`) || 0;
      if (guardUntil > now) continue;
      const dismissed = handoffDismissed.get(dev.id);
      if (dismissed && dismissed === handoffDismissToken(pb)) continue;
      if (dismissed) handoffDismissed.delete(dev.id);
      candidates.push(dev);
    }
    for (const k of Array.from(handoffDismissed.keys())) {
      if (!onlineIds.has(k)) handoffDismissed.delete(k);
    }
    if (!candidates.length) {
      if (hiPreviewActive) {
        candidates.push(buildIslandPreviewPeer());
      } else {
        if (hiStage !== 0) {
          clearTimeout(hiHoverExpandTimer);
          clearTimeout(hiHoverFoldTimer);
          setHandoffIslandStage(0);
          clearTimeout(hiHideTimer);
          hiHideTimer = setTimeout(() => {
            if (hiStage === 0) {
              hiActivePeers = [];
              hiSelectedPeerId = '';
              hiActivePeer = null;
            }
          }, 360);
        }
        return;
      }
    }
    candidates.sort((a, b) => {
      const ap = a.playback && a.playback.playing === true ? 1 : 0;
      const bp = b.playback && b.playback.playing === true ? 1 : 0;
      if (ap !== bp) return bp - ap;
      const revDiff = (Number(b.playback && b.playback.rev) || 0) - (Number(a.playback && a.playback.rev) || 0);
      if (revDiff !== 0) return revDiff;
      return String(a.id).localeCompare(String(b.id));
    });
    const wasHidden = hiStage === 0 || !hiActivePeer;
    clearTimeout(hiHideTimer);
    hiActivePeers = candidates;
    if (!hiSelectedPeerId || !candidates.some(d => d.id === hiSelectedPeerId)) {
      hiSelectedPeerId = candidates[0].id;
    }
    const chosen = candidates.find(d => d.id === hiSelectedPeerId) || candidates[0];
    hiActivePeer = chosen;
    updateHandoffIslandDom(chosen);
    if (wasHidden) {
      requestAnimationFrame(() => {
        if (hiActivePeer && hiStage === 0) setHandoffIslandStage(1);
      });
    }
  }
  function initHandoffIsland() {
    if (hiBound) return;
    const root = $('#handoff-island');
    const scrim = $('#handoff-island-scrim');
    if (!root) return;
    hiBound = true;
    applyHandoffIslandPrefs(false);
    window.addEventListener('resize', () => applyHandoffIslandPrefs(false));
    root.addEventListener('pointerenter', () => {
      clearTimeout(hiHoverFoldTimer);
      if (hiStage === 1) {
        clearTimeout(hiHoverExpandTimer);
        hiHoverExpandTimer = setTimeout(() => {
          if (hiStage === 1 && hiActivePeer) setHandoffIslandStage(2);
        }, 140);
      }
    });
    root.addEventListener('pointerleave', () => {
      clearTimeout(hiHoverExpandTimer);
      if (hiStage === 2) {
        clearTimeout(hiHoverFoldTimer);
        hiHoverFoldTimer = setTimeout(() => {
          if (hiStage === 2) setHandoffIslandStage(1);
        }, 280);
      }
    });
    root.addEventListener('click', event => {
      if (hiStage === 1 && hiActivePeer) {
        clearTimeout(hiHoverExpandTimer);
        setHandoffIslandStage(2);
        event.stopPropagation();
      }
    });
    const acceptBtn = root.querySelector('.hi-btn-primary');
    if (acceptBtn) {
      acceptBtn.addEventListener('click', event => {
        event.stopPropagation();
        void acceptLanHandoff(hiActivePeer);
      });
    }
    root.querySelectorAll('.hi-btn-ghost, .hi-close-x').forEach(btn => {
      btn.addEventListener('click', event => {
        event.stopPropagation();
        dismissLanHandoff(hiActivePeer);
      });
    });
    if (scrim) {
      scrim.addEventListener('click', () => {
        if (hiStage === 2) setHandoffIslandStage(1);
      });
    }
  }

  let _pbSongRef = null, _pbSongJson = 'null', _pbQueueRef = null, _pbQueueLen = -1, _pbQueueHeadKey = '', _pbQueueJson = '[]';
  function savePlayback() {
    try {
      if (S.current !== _pbSongRef) {
        _pbSongRef = S.current;
        _pbSongJson = JSON.stringify(S.current || null);
      }
      const qLen = Array.isArray(S.queue) ? S.queue.length : 0;
      const qHeadKey = qLen > 0 ? identity(S.queue[0]) + '|' + identity(S.queue[qLen - 1]) : '';
      if (S.queue !== _pbQueueRef || qLen !== _pbQueueLen || qHeadKey !== _pbQueueHeadKey) {
        _pbQueueRef = S.queue;
        _pbQueueLen = qLen;
        _pbQueueHeadKey = qHeadKey;
        _pbQueueJson = JSON.stringify(Array.isArray(S.queue) ? S.queue : []);
      }
      const posNum = Number.isFinite(Number(S.position)) ? Math.round(Number(S.position)) : 0;
      const idxNum = Number.isFinite(Number(S.queueIndex)) ? Number(S.queueIndex) : -1;
      localStorage.setItem(STORE_KEY + '.playback', `{"song":${_pbSongJson},"queue":${_pbQueueJson},"index":${idxNum},"position":${posNum}}`);
    } catch (_) {}
    pushLanHandoffPlayback(false);
  }
  function restorePlayback() {
    try {
      const saved = JSON.parse(localStorage.getItem(STORE_KEY + '.playback') || 'null');
      if (!saved || !saved.song) return;
      const sanitizeRestoredTrack = (track) => {
        if (!track || typeof track !== 'object') return track;
        if (!track.localUrl && track.source !== 'local' && track.provider !== 'local' && track.url) {
          const copy = Object.assign({}, track);
          delete copy.url;
          return copy;
        }
        return track;
      };
      S.current = sanitizeRestoredTrack(saved.song);
      S.queue = Array.isArray(saved.queue) ? saved.queue.map(sanitizeRestoredTrack) : [S.current];
      S.queueIndex = Math.max(0, Math.min(S.queue.length - 1, Number(saved.index) || 0));
      S.duration = durationOf(S.current);
      const rawPos = Math.max(0, Number(saved.position) || 0);
      S.position = (S.duration > 5000 && rawPos >= S.duration - 2500) ? 0 : rawPos;
      setStageSong(S.current); updateDock();
      loadLyrics(S.current, ++S.resolveToken).catch(() => {});
      updateProgress(S.position);
      pushLanHandoffPlayback(true);
      if (S.resumeOnStartup === true) {
        const restored = S.current;
        refreshSources(true).then(() => {
          if (S.current === restored && !S.playing && !audio.src) {
            playSong(restored, S.queue, { startMs: S.position, forceResolve: true });
          }
        });
      }
    } catch (_) {}
  }
  function restoreToggle() {
    togglePlayback();
  }

  function boot() {
    initStage();
    setTimeout(() => {
      const bootStyle = effectiveStyleName();
      S.plainStageMounted = true;
      if (bootStyle !== 'off' && !S.stageGraphicsFailed) {
        if (String(bootStyle).startsWith('folia-')) S.foliaStageMounted = true;
        else S.mineStageMounted = true;
        S.dynamicStageMounted = true;
      }
      pushStagePresentation(); pushStageMetadata();
    }, 350);
    showSplash();
    bindWindowChrome();
    $('#search-node').onclick = openSearch;
    $('#floating-back').onclick = goBack;
    bindDock();
    bindSearch();
    bindDetail();
    bindComments();
    // Optical surfaces supply local press light without a clipped ripple layer.
    bindDragDeform();
    installGlassDecorator();
    let appScrollRaf = 0;
    $('#app').addEventListener('scroll', () => {
      if (appScrollRaf) return;
      appScrollRaf = requestAnimationFrame(() => {
        appScrollRaf = 0;
        updateHomeCompact();
      });
    }, { passive: true });
    $('#search-body')?.addEventListener('scroll', () => {
      setProgressiveBlurProgress($('#search-top-blur'), $('#search-body')?.scrollTop || 0);
    }, { passive: true });
    $('#comments-body')?.addEventListener('scroll', () => {
      setProgressiveBlurProgress($('#comments-top-blur'), $('#comments-body')?.scrollTop || 0);
    }, { passive: true });
    setProgressiveBlurProgress($('#search-top-blur'), 0);
    setProgressiveBlurProgress($('#comments-top-blur'), 0);
    let winResizeRaf = 0;
    let winResizeClassTimer = 0;
    window.addEventListener('resize', () => {
      lastWinResizeAt = performance.now();
      clearTimeout(winResizeRefreshTimer);
      winResizeRefreshTimer = setTimeout(() => { winResizeRefreshTimer = 0; flushPageRefresh(); }, 950);
      document.body.classList.add('is-resizing');
      clearTimeout(winResizeClassTimer);
      winResizeClassTimer = setTimeout(() => { document.body.classList.remove('is-resizing'); }, 120);
      if (winResizeRaf) return;
      winResizeRaf = requestAnimationFrame(() => {
        winResizeRaf = 0;
        document.querySelectorAll('.row-scroll').forEach(row => { delete row.dataset.bleedW; });
        document.querySelectorAll('.playlist-mosaic').forEach(layoutMosaic);
        updateSearchInsets();
        homeSectionOffsetsDirty = true;
        updateHomeCompact();
        if (S.detailOpen) syncLyric(true);
      });
    });
    updateHomeCompact();
    bindAudio();
    bindKeyboard();
    bindIpcEvents();
    syncGlobalShortcuts();
    initRetainedPcModes();
    applyPageCustomBg();
    navigator.mediaDevices?.addEventListener?.('devicechange', recheckHuaweiSpatial);
    window.addEventListener('focus', recheckHuaweiSpatial);
    void recheckHuaweiSpatial();
    if (S.audioFx && (S.audioFx.active || (S.audioFx.spatialMode && S.audioFx.spatialMode !== 'off'))) applyAudioFx(S.audioFx, false);
    if (S.styleName === SMART_MODE_ID) updateSmartStage(false);
    applyLyricTheme();
    updateDock();
    setTab('home');
    restorePlayback();
    refreshSources(true);
    refreshHuaweiStatus(true).then(st => {
      if (st && st.loggedIn && window.lxMusic?.huaweiRefreshMembership) {
        setTimeout(() => {
          window.lxMusic.huaweiRefreshMembership().then(result => {
            if (result?.status && S.huaweiStatus?.loggedIn) S.huaweiStatus = result.status;
          }).catch(() => {});
        }, 1600);
      }
    });
    refreshAccountsStatus(true).then(st => {
      if (st && st.accounts && window.lxMusic?.accountsRefresh) {
        const logged = ['tx', 'wy', 'kg', 'kw'].filter(p => st.accounts[p] && st.accounts[p].loggedIn);
        if (logged.length) {
          setTimeout(() => {
            logged.forEach(p => { window.lxMusic.accountsRefresh(p).catch(() => {}); });
          }, 1900);
        }
      }
    });
    loadHome(true).catch(error => notify('首页加载失败：' + error.message));
    loadSyncDevices();
    if (S.lanAutoSync) persistFavoritesToLibrary(false).then(() => window.lxMusic?.syncSetAuto?.(true)).catch?.(() => {});
    window.lxMusic?.setDownloadSyncLyrics?.(S.downloadSyncLyrics === true).catch?.(() => {});
    checkPendingSync();
    if (S.desktopLyrics) setTimeout(() => {if(S.desktopLyrics)applyDesktopLyrics(true);}, 1200);
    if (S.closeToTray && window.desktopWindow && window.desktopWindow.setCloseBehavior) window.desktopWindow.setCloseBehavior('tray').catch(() => {});
    if (S.launchAtStartup && window.desktopWindow && window.desktopWindow.setLaunchAtStartup) window.desktopWindow.setLaunchAtStartup(true).catch(() => {});
    syncWallpaperUi();
  }

  let booted = false;
  window.__lxmine = {
    S, playSong, setTab, openSearch, openDetail, openQueue, openSwitchPlatformModal, applySwitchedPlatformSong,
    toggleFavorite, syncAllLikeStates, hydrateCovers, refreshHomeByDoubleTap,
    notify, checkPendingSync, pushStageMetadata, buildListeningProfile, enrichFeedWithHabits
  };
  document.addEventListener('DOMContentLoaded', () => { if (!booted) { booted = true; boot(); } });
  if (document.readyState !== 'loading' && !booted) { booted = true; boot(); }
})();




