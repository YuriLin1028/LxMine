'use strict';

const fs = require('node:fs');
const { ipcMain, dialog, shell } = require('electron');
const { createLxManager, defaultLxSourcesPath } = require('./lx/manager.cjs');
const { searchKuwo } = require('./lx/kw.cjs');
const { searchKugou } = require('./lx/kg.cjs');
const { searchNetease, searchNeteaseLyrics } = require('./lx/wy.cjs');
const { searchQQ, searchQQLyrics } = require('./lx/tx.cjs');
const { importPlaylist, resolveImportedSong, songAssets, songCovers, platformCandidates } = require('./lx/playlist.cjs');
const { hasLyrics, isLyricConsistentWithSong, lyricsContentMatches } = require('../shared/lx-song-assets.cjs');
const { sourceOf, toMineTrack, toLxRequest } = require('../shared/lxmine-track.cjs');
const { searchEntities, entityTracks, discovery } = require('./lx/catalogue.cjs');
const path = require('node:path');
const { app } = require('electron');
const { MusicDownloads } = require('./downloads.cjs');
const { decodePlaylistFile, MAX_PLAYLIST_BYTES } = require('../shared/lx-playlist-file.cjs');
const { importSourceFiles } = require('./lx/import-files.cjs');
const updater = require('./updater.cjs');
const { HuaweiMusicService } = require('./huawei-music.cjs');
const { PlatformAccountsService, accountEntitledVip } = require('./platform-accounts.cjs');
const { raceAccountAndLx } = require('../shared/playback-racer.cjs');
const { QUALITY_BUCKETS, normalizeQualityBucket, clampQualityForTier, qualityForBucket, isLosslessQuality } = require('../shared/quality-catalog.cjs');

function registerLxMineIpc({ userDataPath, trusted, library, localMusicLibrary }) {
  const sourcesPath = defaultLxSourcesPath(userDataPath);
  const manager = createLxManager({ filePath: sourcesPath });
  const huaweiMusic = new HuaweiMusicService();
  const platformAccounts = new PlatformAccountsService({
    userDataPath,
    library,
    onChange: (status) => {
      for (const window of require('electron').BrowserWindow.getAllWindows()) {
        if (!window.isDestroyed()) window.webContents.send('lxmine-accounts-changed', status);
      }
    },
  });
  const searches = { kw: searchKuwo, kg: searchKugou, wy: searchNetease, tx: searchQQ };
  const downloads = new MusicDownloads({
    userDataPath,
    resolveUrl: (song, quality, opts) => resolveDownloadTrack(song, quality, opts || {}),
    resolveLyric: (song) => songAssets({
      ...song,
      source: sourceOf(song) || String(song.lxSource || song.source || '').trim(),
      singer: song.singer || song.artist || '',
    }).catch(() => ({})),
    onChange: jobs => {
      for (const window of require('electron').BrowserWindow.getAllWindows()) {
        if (!window.isDestroyed()) window.webContents.send('lxmine-downloads-changed', jobs);
      }
    },
  });
  async function pruneDeletedLocalTracks(deletedPaths) {
    if (!localMusicLibrary || !Array.isArray(deletedPaths) || !deletedPaths.length) return;
    try {
      const deletedNorms = new Set(deletedPaths.map(p => path.resolve(String(p || '')).toLowerCase()));
      const snap = localMusicLibrary.listTracksSync();
      const matchedIds = (snap && Array.isArray(snap.tracks) ? snap.tracks : [])
        .filter(t => t && t.filePath && deletedNorms.has(path.resolve(String(t.filePath)).toLowerCase()))
        .map(t => t.id);
      if (matchedIds.length) await localMusicLibrary.removeTracks(matchedIds);
    } catch (_) {}
  }
  const trashFallback = targetPath => shell.trashItem(targetPath);
  handle('downloads', () => downloads.snapshot());
  handle('download-sync-lyrics-set', enabled => downloads.setSyncLyricsEnabled(Boolean(enabled)));
  handle('cancel-download', id => downloads.cancel(String(id)));
  handle('pause-download', id => downloads.pause(String(id)));
  handle('resume-download', id => downloads.resume(String(id)));
  handle('prioritize-download', id => downloads.prioritize(String(id)));
  handle('pause-all-downloads', () => downloads.pauseAll());
  handle('resume-all-downloads', () => downloads.resumeAll());
  handle('retry-failed-downloads', () => downloads.retryFailed());
  handle('remove-download', async (id, opts) => {
    const res = await downloads.remove(String(id), { ...(opts || {}), trashFallback });
    if (res && res.deletedPaths && res.deletedPaths.length) await pruneDeletedLocalTracks(res.deletedPaths);
    return res;
  });
  handle('remove-downloads-batch', async (ids, opts) => {
    const res = await downloads.removeBatch(Array.isArray(ids) ? ids.map(String) : [], { ...(opts || {}), trashFallback });
    if (res && res.deletedPaths && res.deletedPaths.length) await pruneDeletedLocalTracks(res.deletedPaths);
    return res;
  });
  handle('reveal-download', id => {
    const job = downloads.snapshot().find(item => item.id === id && item.state === 'complete');
    if (!job || !fs.existsSync(job.filePath)) throw new Error('下载文件已被移动或删除');
    shell.showItemInFolder(job.filePath);
  });
  handle('save-download-as', async id => {
    const job = downloads.snapshot().find(item => item.id === String(id) && item.state === 'complete');
    if (!job || !job.filePath || !fs.existsSync(job.filePath)) throw new Error('下载源文件不存在或已被移动');
    const ext = path.extname(job.filePath).replace(/^\./, '').toLowerCase() || (isLosslessQuality(job.quality) ? 'flac' : 'mp3');
    const base = `${job.artist || ''} - ${job.name || ''}`.replace(/[<>:"/\\|?*\x00-\x1f]/g, '_').replace(/^\s*-\s*/, '').slice(0, 170) || 'song';
    const win = ownerWindow();
    const saveOpts = {
      title: '另存为音频文件',
      defaultPath: path.join(app.getPath('downloads'), `${base}.${ext}`),
      filters: [{ name: '音频文件', extensions: [ext] }],
    };
    const save = win ? await dialog.showSaveDialog(win, saveOpts) : await dialog.showSaveDialog(saveOpts);
    if (save.canceled || !save.filePath) return { canceled: true };
    if (path.resolve(save.filePath) !== path.resolve(job.filePath)) {
      await fs.promises.mkdir(path.dirname(save.filePath), { recursive: true });
      await fs.promises.copyFile(job.filePath, save.filePath);
      downloads.recordExportedPath(job.id, save.filePath);
      const srcLrc = job.lyricPath && fs.existsSync(job.lyricPath) ? job.lyricPath : job.filePath.replace(/\.[^.]+$/, '.lrc');
      if (srcLrc && srcLrc !== job.filePath && fs.existsSync(srcLrc)) {
        const destLrc = save.filePath.replace(/\.[^.]+$/, '.lrc');
        if (destLrc !== save.filePath) {
          await fs.promises.copyFile(srcLrc, destLrc).catch(() => {});
        }
      }
    }
    return { canceled: false, filePath: save.filePath };
  });
  handle('save-downloads-batch-as', async ids => {
    const idSet = new Set((Array.isArray(ids) ? ids : []).map(String));
    const jobs = downloads.snapshot().filter(item => idSet.has(String(item.id)) && item.state === 'complete' && item.filePath && fs.existsSync(item.filePath));
    if (!jobs.length) throw new Error('所选任务中没有可另存的已完成文件');
    const win = ownerWindow();
    if (jobs.length === 1) {
      const job = jobs[0];
      const ext = path.extname(job.filePath).replace(/^\./, '').toLowerCase() || (isLosslessQuality(job.quality) ? 'flac' : 'mp3');
      const base = `${job.artist || ''} - ${job.name || ''}`.replace(/[<>:"/\\|?*\x00-\x1f]/g, '_').replace(/^\s*-\s*/, '').slice(0, 170) || 'song';
      const saveOpts = {
        title: '另存为音频文件',
        defaultPath: path.join(app.getPath('downloads'), `${base}.${ext}`),
        filters: [{ name: '音频文件', extensions: [ext] }],
      };
      const save = win ? await dialog.showSaveDialog(win, saveOpts) : await dialog.showSaveDialog(saveOpts);
      if (save.canceled || !save.filePath) return { canceled: true, saved: 0 };
      if (path.resolve(save.filePath) !== path.resolve(job.filePath)) {
        await fs.promises.mkdir(path.dirname(save.filePath), { recursive: true });
        await fs.promises.copyFile(job.filePath, save.filePath);
        downloads.recordExportedPath(job.id, save.filePath);
      }
      return { canceled: false, saved: 1 };
    }
    const openOpts = {
      title: '选择批量另存为目录',
      defaultPath: app.getPath('downloads'),
      properties: ['openDirectory', 'createDirectory'],
    };
    const picked = win ? await dialog.showOpenDialog(win, openOpts) : await dialog.showOpenDialog(openOpts);
    if (picked.canceled || !picked.filePaths || !picked.filePaths[0]) return { canceled: true, saved: 0 };
    const folder = picked.filePaths[0];
    const usedNames = new Set();
    let saved = 0;
    for (const job of jobs) {
      try {
        const ext = path.extname(job.filePath).replace(/^\./, '').toLowerCase() || (isLosslessQuality(job.quality) ? 'flac' : 'mp3');
        const base = `${job.artist || ''} - ${job.name || ''}`.replace(/[<>:"/\\|?*\x00-\x1f]/g, '_').replace(/^\s*-\s*/, '').slice(0, 160) || 'song';
        let fileName = `${base}.${ext}`;
        let seq = 2;
        while (usedNames.has(fileName.toLowerCase()) || (fs.existsSync(path.join(folder, fileName)) && path.resolve(path.join(folder, fileName)) !== path.resolve(job.filePath))) {
          fileName = `${base} (${seq++}).${ext}`;
        }
        usedNames.add(fileName.toLowerCase());
        const dest = path.join(folder, fileName);
        if (path.resolve(dest) !== path.resolve(job.filePath)) {
          await fs.promises.copyFile(job.filePath, dest);
          downloads.recordExportedPath(job.id, dest);
          const srcLrc = job.lyricPath && fs.existsSync(job.lyricPath) ? job.lyricPath : job.filePath.replace(/\.[^.]+$/, '.lrc');
          if (srcLrc && srcLrc !== job.filePath && fs.existsSync(srcLrc)) {
            const destLrc = dest.replace(/\.[^.]+$/, '.lrc');
            if (destLrc !== dest) {
              await fs.promises.copyFile(srcLrc, destLrc).catch(() => {});
            }
          }
        }
        saved += 1;
      } catch (_) {}
    }
    return { canceled: false, saved };
  });
  async function resolveViaLxSources(song, quality = '128k', options = {}) {
    const opts = options && typeof options === 'object' ? options : {};
    const isCancelled = typeof opts.isCancelled === 'function' ? opts.isCancelled : () => false;
    const deadline = Date.now() + 11500;
    const remainMs = () => Math.max(0, deadline - Date.now());
    if (isCancelled()) return null;
    const portable = song.lxSource === 'qishui' || song.provider === 'qishui'
      ? { ...song, source: 'qishui', singer: song.singer || song.artist }
      : (song.lxSource === 'hw' || song.provider === 'huawei' || song.source === 'huawei' || song.source === 'hw'
          ? { ...song, source: 'hw', singer: song.singer || song.artist }
          : (song.lxSource === 'mg' || song.provider === 'migu' ? { ...song, source: 'mg', singer: song.singer || song.artist } : song));
    const expectedDurationMs = Number(song.durationMs || song.duration || 0) || 0;
    const needsAutoPlatform = portable.source === 'qishui' || portable.source === 'mg' || portable.source === 'hw';
    let baseTrack = portable;
    if (needsAutoPlatform) {
      const supported = await manager.supportedSources('musicUrl').catch(() => ['wy', 'tx', 'kg', 'kw']);
      const pref = Array.isArray(supported) && supported.length ? supported : ['wy', 'tx', 'kg', 'kw'];
      try {
        baseTrack = await resolveImportedSong(portable, pref);
      } catch (_) {
        baseTrack = portable;
      }
    }
    if (isCancelled() || remainMs() < 1200) return null;
    const info = toLxRequest(baseTrack, quality);
    const canTryDirect = !opts.preferCrossPlatform && baseTrack.source !== 'qishui' && baseTrack.source !== 'hw';
    if (canTryDirect) {
      try {
        const hit = await manager.raceMusicUrl(info, {
          expectedDurationMs,
          excludeSourceIds: opts.excludeSourceIds,
          excludeUrls: opts.excludeUrls,
          forceResolve: opts.forceResolve === true,
          raceAll: true,
          maxTotalMs: Math.min(7200, remainMs()),
          isCancelled,
        });
        if (hit && hit.url) {
          const autoMatched = needsAutoPlatform && baseTrack.source && baseTrack.source !== portable.source;
          return {
            url: hit.url,
            provider: song.provider,
            source: info.source,
            level: hit.type || quality || 'standard',
            lxSource: true,
            origin: 'lx',
            sourceId: hit.sourceId,
            sourceName: hit.sourceName,
            switched: !!hit.switched || autoMatched,
            ...(autoMatched ? { switchedPlatform: info.source, matchedSong: toMineTrack(baseTrack, info.source) } : {}),
          };
        }
      } catch (_) {}
    }
    if (isCancelled() || remainMs() < 1800) return null;
    const origSource = info.source || '';
    const altPlatforms = ['wy', 'tx', 'kg', 'kw'].filter(p => p !== origSource || needsAutoPlatform);
    try {
      const cands = await platformCandidates({
        name: song.name || '',
        singer: song.singer || song.artist || '',
        albumName: song.albumName || song.album || '',
        source: origSource,
        id: song.id || '',
        durationMs: expectedDurationMs,
      }, altPlatforms);
      if (isCancelled() || remainMs() < 1500) return null;
      const validStrict = (cands || []).filter(cand => (
        expectedDurationMs > 0
          ? (cand.durationMs > 0 && Math.abs(cand.durationMs - expectedDurationMs) <= 5500)
          : true
      ));
      const tierA = (expectedDurationMs > 0
        ? validStrict.filter(cand => Math.abs(cand.durationMs - expectedDurationMs) <= 3000)
        : validStrict).slice(0, 3);
      const tierB = (expectedDurationMs > 0
        ? validStrict.filter(cand => Math.abs(cand.durationMs - expectedDurationMs) > 3000)
        : []).slice(0, 2);
      const usedSet = new Set([...tierA, ...tierB].map(c => `${c.source}:${c.id}`));
      const tierC = (cands || []).filter(c => !usedSet.has(`${c.source}:${c.id}`)).slice(0, 2);
      const raceTier = async (tierList) => {
        if (!tierList.length || isCancelled() || remainMs() < 1400) return null;
        let tierWon = false;
        const tierBudget = Math.min(4200, remainMs());
        return Promise.any(tierList.map(async cand => {
          const candInfo = toLxRequest(cand, quality);
          const candDur = Number(cand.durationMs || expectedDurationMs) || expectedDurationMs;
          const hit = await manager.raceMusicUrl(candInfo, {
            expectedDurationMs: candDur,
            excludeSourceIds: opts.excludeSourceIds,
            excludeUrls: opts.excludeUrls,
            forceResolve: opts.forceResolve === true,
            raceAll: true,
            maxTotalMs: tierBudget,
            isCancelled: () => tierWon || isCancelled(),
          });
          if (!hit || !hit.url) throw new Error('no_url');
          tierWon = true;
          return { cand, candInfo, hit };
        })).catch(() => null);
      };
      const winner = (await raceTier(tierA)) || (await raceTier(tierB)) || (await raceTier(tierC));
      if (winner && winner.hit && winner.hit.url) {
        return {
          url: winner.hit.url,
          provider: song.provider,
          source: winner.candInfo.source,
          level: winner.hit.type || quality || 'standard',
          lxSource: true,
          origin: 'lx',
          sourceId: winner.hit.sourceId,
          sourceName: winner.hit.sourceName,
          switched: true,
          switchedPlatform: winner.candInfo.source,
          matchedSong: toMineTrack(winner.cand, winner.candInfo.source),
        };
      }
    } catch (_) {}
    if (opts.preferCrossPlatform && !isCancelled() && remainMs() >= 1800 && info.source !== 'hw' && info.source !== 'qishui') {
      try {
        const fallbackHit = await manager.raceMusicUrl(info, {
          expectedDurationMs,
          excludeSourceIds: opts.excludeSourceIds,
          excludeUrls: opts.excludeUrls,
          forceResolve: true,
          raceAll: true,
          maxTotalMs: Math.min(4200, remainMs()),
          isCancelled,
        });
        if (fallbackHit && fallbackHit.url) {
          return {
            url: fallbackHit.url,
            provider: song.provider,
            source: info.source,
            level: fallbackHit.type || quality || 'standard',
            lxSource: true,
            origin: 'lx',
            sourceId: fallbackHit.sourceId,
            sourceName: fallbackHit.sourceName,
            switched: !!fallbackHit.switched,
          };
        }
      } catch (_) {}
    }
    return null;
  }

  function createUnifiedAccountResolver() {
    const base = platformAccounts.createAccountResolver();
    return {
      isLoggedIn: (platform) => (platform === 'hw' ? Boolean(huaweiMusic.getStatus().loggedIn) : base.isLoggedIn(platform)),
      isVip: (platform) => (platform === 'hw' ? huaweiMusic.isVipEntitled() : base.isVip(platform)),
      needsRefresh: (platform) => (platform === 'hw' ? huaweiMusic.needsSessionRefresh() : false),
      vipPlatforms: () => [
        ...(huaweiMusic.isVipEntitled() ? ['hw'] : []),
        ...base.vipPlatforms(),
      ],
      resolveNative: (platform, song, quality, opts) => (
        platform === 'hw'
          ? huaweiMusic.resolvePlaybackUrl(song, quality, opts)
          : base.resolveNative(platform, song, quality, opts)
      ),
      resolveCrossPlatform: async (platforms, song, quality, opts) => {
        const list = Array.isArray(platforms) ? platforms : [];
        const includeHw = list.includes('hw');
        const others = list.filter((p) => p !== 'hw');
        const tasks = [];
        if (includeHw) {
          const hwQ = opts && opts.qualityPrefs ? qualityForBucket(opts.qualityPrefs, 'hw', quality) : quality;
          tasks.push(huaweiMusic.resolvePlaybackUrl(song, hwQ, { ...opts, allowCrossPlatform: true }).then((h) => {
            if (!h || !h.url) throw new Error('no_hw');
            return h;
          }));
        }
        if (others.length) {
          tasks.push(base.resolveCrossPlatform(others, song, quality, opts).then((h) => {
            if (!h || !h.url) throw new Error('no_other');
            return h;
          }));
        }
        if (!tasks.length) return null;
        try {
          return await Promise.any(tasks);
        } catch (_) {
          return null;
        }
      },
    };
  }

  function entitlementTierForBucket(bucket) {
    const b = normalizeQualityBucket(bucket);
    if (b === 'lx') return 3;
    if (b === 'hw') {
      const hw = huaweiMusic.getStatus();
      if (!hw || !hw.loggedIn) return 0;
      const m = hw.membership;
      if (!m || !m.isVip || (m.expireMs > 0 && m.expireMs <= Date.now())) return 0;
      if (m.isSuperDiamond === true || (Number(m.tier) || 0) >= 3) return 3;
      if (m.isSvip === true || (Number(m.tier) || 0) >= 2) return 2;
      if (m.isVip === true || (Number(m.tier) || 0) >= 1) return 1;
      return 0;
    }
    const status = platformAccounts.getStatus();
    const rec = status && status.accounts && status.accounts[b];
    if (!accountEntitledVip(rec)) return 0;
    if (rec.isSvip) return 2;
    if (rec.isVip) return 1;
    return 0;
  }

  function clampedQualityPrefs(rawPrefs, fallbackQuality) {
    const out = {};
    for (const b of QUALITY_BUCKETS) {
      const raw = (rawPrefs && typeof rawPrefs === 'object' && rawPrefs[b]) || fallbackQuality || '128k';
      out[b] = clampQualityForTier(b, raw, entitlementTierForBucket(b), '128k');
    }
    return out;
  }

  async function resolveTrackUnified(song, quality = '128k', options = {}) {
    const opts = options && typeof options === 'object' ? options : {};
    const status = platformAccounts.getStatus();
    const safePrefs = clampedQualityPrefs(opts.qualityPrefs, quality);
    const songBucket = normalizeQualityBucket(song && (song.lxSource || song.source || song.provider));
    const safeQuality = clampQualityForTier(songBucket, quality, entitlementTierForBucket(songBucket), '128k');
    return raceAccountAndLx({
      song,
      quality: safeQuality,
      options: {
        ...opts,
        qualityPrefs: safePrefs,
        accountVipPriority: status.settings.accountVipPriority !== false,
        preferredPlatform: status.settings.preferredPlayPlatform || '',
      },
      accountResolver: createUnifiedAccountResolver(),
      lxResolver: {
        hasSources: () => manager.list().length > 0,
        resolve: (s, q, o) => resolveViaLxSources(s, q, o),
      },
    });
  }

  async function resolveDownloadTrack(song, quality = '128k', opts = {}) {
    const hit = await resolveTrackUnified(song, quality, opts);
    if (hit && hit.url) return { url: hit.url, type: hit.level || quality };
    throw new Error('音源未返回可下载地址');
  }
  function ownerWindow() {
    const { BrowserWindow } = require('electron');
    return BrowserWindow.getFocusedWindow() || BrowserWindow.getAllWindows().find(w => !w.isDestroyed()) || undefined;
  }
  handle('download', async (song, quality = '128k', options = {}) => {
    const resolved = await resolveDownloadTrack(song, quality, options || {});
    const extension = isLosslessQuality(resolved.type) ? 'flac' : 'mp3';
    const name = `${song.artist || song.singer || ''} - ${song.name}`.replace(/[<>:"/\\|?*\x00-\x1f]/g, '_').replace(/^\s*-\s*/, '').slice(0, 170) || 'song';
    const win = ownerWindow();
    const saveOpts = { title: '下载歌曲', defaultPath: path.join(app.getPath('downloads'), name + '.' + extension),
      filters: [{ name: '音频文件', extensions: [extension] }] };
    const save = win ? await dialog.showSaveDialog(win, saveOpts) : await dialog.showSaveDialog(saveOpts);
    if (save.canceled || !save.filePath) return null;
    return downloads.start({
      url: resolved.url,
      song,
      quality: resolved.type || quality,
      qualityPrefs: options && options.qualityPrefs ? options.qualityPrefs : null,
      filePath: save.filePath,
      syncLyrics: options && options.syncLyrics !== undefined ? Boolean(options.syncLyrics) : undefined,
    });
  });
  handle('download-batch', async (songs, quality = '128k', options = {}) => {
    const dlOpts = options && typeof options === 'object' ? options : {};
    const list = (Array.isArray(songs) ? songs : []).filter(item => item && item.provider !== 'local' && item.source !== 'local');
    if (!list.length) return { canceled: false, started: 0, skipped: 0, failed: 0 };
    const win = ownerWindow();
    const openOpts = {
      title: `选择批量下载保存目录（共 ${list.length} 首）`,
      defaultPath: app.getPath('downloads'),
      properties: ['openDirectory', 'createDirectory'],
    };
    const picked = win ? await dialog.showOpenDialog(win, openOpts) : await dialog.showOpenDialog(openOpts);
    if (picked.canceled || !picked.filePaths?.[0]) return { canceled: true, started: 0, skipped: 0, failed: 0 };
    const folder = picked.filePaths[0];
    const safePrefs = clampedQualityPrefs(dlOpts.qualityPrefs, quality);
    let skipped = 0;
    const usedNames = new Set();
    const entries = [];
    for (const song of list) {
      const songBucket = normalizeQualityBucket(song.lxSource || song.source || song.provider);
      const songQ = qualityForBucket(safePrefs, songBucket, quality);
      const extension = isLosslessQuality(songQ) ? 'flac' : 'mp3';
      const baseName = `${song.artist || song.singer || ''} - ${song.name}`.replace(/[<>:"/\\|?*\x00-\x1f]/g, '_').replace(/^\s*-\s*/, '').slice(0, 160) || 'song';
      let fileName = `${baseName}.${extension}`;
      let suffix = 1;
      while (usedNames.has(fileName.toLowerCase()) || fs.existsSync(path.join(folder, fileName))) {
        if (fs.existsSync(path.join(folder, `${baseName}.${extension}`)) && suffix === 1) {
          skipped += 1;
          fileName = '';
          break;
        }
        fileName = `${baseName} (${++suffix}).${extension}`;
      }
      if (!fileName) continue;
      usedNames.add(fileName.toLowerCase());
      entries.push({
        song,
        quality: songQ,
        qualityPrefs: safePrefs,
        syncLyrics: dlOpts.syncLyrics !== undefined ? Boolean(dlOpts.syncLyrics) : undefined,
        url: '',
        filePath: path.join(folder, fileName),
      });
    }
    const started = downloads.enqueueBatch(entries);
    return { canceled: false, started, skipped, failed: 0, folder };
  });
  function handle(name, fn) {
    ipcMain.handle('lxmine-' + name, (event, ...args) => {
      if (!trusted(event)) throw new Error('不受信任的调用页面');
      return fn(...args);
    });
  }
  handle('sources', () => {
    try { manager.warmUp(); } catch (_) {}
    return { sources: manager.list(), activeId: manager.getActiveId() };
  });
  handle('home', async source => {
    if (source === 'hw') {
      const hw = await huaweiMusic.buildHomeFeed();
      if (!hw) return { source: 'hw', sections: [], newSongs: [] };
      return {
        source: 'hw',
        sections: [
          { id: 'playlists', title: '推荐歌单', kind: 'playlist', items: hw.recommend || [] },
          { id: 'charts', title: '排行榜', kind: 'playlist', items: hw.charts || [] },
          { id: 'hot', title: '热门歌单', kind: 'playlist', items: hw.hot || [] },
          { id: 'newSongs', title: '新歌速递', kind: 'song', items: hw.newSongs || [] },
        ],
        newSongs: hw.newSongs || [],
      };
    }
    const feed = await discovery.home(source);
    for (const s of feed.sections) if (s.kind === 'song') s.items = s.items.map(song => toMineTrack(song, source));
    feed.newSongs = feed.sections.find(s => s.id === 'newSongs').items;
    return feed;
  });
  handle('home-lite', async source => {
    if (source === 'hw') return huaweiMusic.buildHomeFeed();
    const feed = await discovery.homeLite(source);
    if (feed.newSongs.length) feed.newSongs = feed.newSongs.map(song => toMineTrack(song, source));
    return feed;
  });
  handle('home-section', params => discovery.section(params));
  handle('feed-tracks', async item => {
    if (item && (item.source === 'hw' || item.provider === 'huawei')) {
      return huaweiMusic.entityTracks({ id: item.id, kind: item.hwKind || item.kind || 'album' });
    }
    const r = await discovery.tracks(item);
    return { ...r, items: r.items.map(song => toMineTrack(song, song.source || item.source)) };
  });
  handle('similar-songs', async song=>{
    const safeSong = song && typeof song === 'object' ? song : {};
    const r = await discovery.similarSongs({
      ...safeSong,
      source: sourceOf(safeSong) || String(safeSong.lxSource || safeSong.source || 'wy'),
      singer: safeSong.singer || safeSong.artist || '',
    }, safeSong.excludeKeys, safeSong.blockedArtists);
    return { ...r, items: (r.items || []).map(item => toMineTrack(item, item.source || 'wy')) };
  });
  handle('personalized-mix', async ({ seeds, excludeKeys, dislikedKeys, blockedArtists, artistScores, limit, exploreRatio, seedOffset, batchSeed } = {}) => {
    const safeSeeds = (Array.isArray(seeds) ? seeds : []).map(s => ({
      ...s,
      source: sourceOf(s) || String(s?.lxSource || s?.source || 'wy'),
      singer: s?.singer || s?.artist || '',
    }));
    const mergedExclude = [].concat(Array.isArray(excludeKeys) ? excludeKeys : []).concat(Array.isArray(dislikedKeys) ? dislikedKeys : []);
    const effSeed = seedOffset != null ? seedOffset : (batchSeed != null ? batchSeed : 0);
    const r = await discovery.personalizedMix(safeSeeds, mergedExclude, {
      blockedArtists: Array.isArray(blockedArtists) ? blockedArtists : [],
      artistScores: artistScores && typeof artistScores === 'object' ? artistScores : undefined,
      limit,
      exploreRatio,
      seedOffset: effSeed,
    });
    return {
      ...r,
      items: (r.items || []).map(item => {
        const reason = item.recommendationReason || item.recommendReason || '';
        return Object.assign(toMineTrack(item, item.source || 'wy'), reason ? { recommendationReason: reason, recommendReason: reason } : {});
      }),
    };
  });
  handle('roam-batch', async ({ seeds, excludeKeys, dislikedKeys, blockedArtists, artistScores, limit, exploreRatio, seedOffset, batchSeed } = {}) => {
    const safeSeeds = (Array.isArray(seeds) ? seeds : []).map(s => ({
      ...s,
      source: sourceOf(s) || String(s?.lxSource || s?.source || 'wy'),
      singer: s?.singer || s?.artist || '',
    }));
    const effSeed = seedOffset != null ? seedOffset : (batchSeed != null ? batchSeed : 0);
    const r = await discovery.roamBatch({
      seeds: safeSeeds,
      excludeKeys: Array.isArray(excludeKeys) ? excludeKeys : [],
      dislikedKeys: Array.isArray(dislikedKeys) ? dislikedKeys : [],
      blockedArtists: Array.isArray(blockedArtists) ? blockedArtists : [],
      artistScores: artistScores && typeof artistScores === 'object' ? artistScores : undefined,
      limit,
      exploreRatio,
      seedOffset: effSeed,
    });
    return {
      ...r,
      items: (r.items || []).map(item => {
        const reason = item.recommendationReason || item.recommendReason || '';
        return Object.assign(toMineTrack(item, item.source || 'wy'), reason ? { recommendationReason: reason, recommendReason: reason } : {});
      }),
    };
  });
  handle('import-source', script => manager.importScript(String(script || '')));
  handle('import-source-file', async () => {
    const result = await dialog.showOpenDialog({ title: '批量导入 LX 音源', properties: ['openFile', 'multiSelections'], filters: [{ name: 'LX 音源脚本', extensions: ['js', 'txt'] }] });
    if (result.canceled || !result.filePaths.length) return null;
    return importSourceFiles(manager, result.filePaths);
  });
  handle('activate-source', id => manager.setActive(String(id)));
  handle('remove-source', id => manager.remove(String(id)));
  function normalizeSearchToken(text) {
    return String(text || '').toLowerCase().replace(/[\s\-_.,，。！？!?()（）【】\[\]「」『』《》'"·•~～]+/g, '');
  }
  function shouldRunLyricSupplement(query) {
    const clean = normalizeSearchToken(query);
    return clean.length >= 4 || /\s+/.test(String(query || '').trim());
  }
  function mergeAndRankSongSearch(query, primaryItems, lyricItems) {
    const qNorm = normalizeSearchToken(query);
    const seen = new Set();
    const combined = [];
    const pushItem = (item, fromLyric, orderIdx) => {
      if (!item || !item.id || !item.name) return;
      const key = `${item.source || ''}:${item.id}`;
      if (seen.has(key)) return;
      seen.add(key);
      const nameNorm = normalizeSearchToken(item.name);
      const singerNorm = normalizeSearchToken(item.singer || item.artist || '');
      let score = 0;
      if (qNorm && nameNorm === qNorm) score += 120;
      else if (qNorm && nameNorm.startsWith(qNorm)) score += 90;
      else if (qNorm && nameNorm.includes(qNorm)) score += 70;
      else if (qNorm && `${nameNorm}${singerNorm}`.includes(qNorm)) score += 55;
      else if (qNorm && `${singerNorm}${nameNorm}`.includes(qNorm)) score += 55;
      if (fromLyric) {
        // 当搜索词像是一句歌词（歌名/歌手里未直接包含该词）时，歌词匹配结果显著提权到最前
        score += (qNorm && !nameNorm.includes(qNorm) && !singerNorm.includes(qNorm)) ? 68 : 28;
      } else {
        score += Math.max(0, 24 - orderIdx * 0.5);
      }
      combined.push({ item, score, orderIdx: fromLyric ? 1000 + orderIdx : orderIdx });
    };
    (primaryItems || []).forEach((item, i) => pushItem(item, false, i));
    (lyricItems || []).forEach((item, i) => pushItem(item, true, i));
    combined.sort((a, b) => (b.score - a.score) || (a.orderIdx - b.orderIdx));
    return combined.map(x => x.item);
  }
  handle('search', async ({ query, source = 'kw', page = 1, limit = 24, type = 'music' } = {}) => {
    query = String(query || '').trim();
    page = Math.max(1, Math.floor(Number(page) || 1)); limit = Math.min(50, Math.max(1, Math.floor(Number(limit) || 24)));
    if (source === 'hw') {
      if (!query) return { items: [], total: 0, page, limit, hasMore: false, source: 'hw' };
      return huaweiMusic.search({ query, type, page, limit });
    }
    if (!searches[source]) throw new Error('不支持的搜索平台');
    if (!query) return { items: [], total: 0, page, limit, source };
    if (type !== 'music') return searchEntities({ query, source, type, page, limit });
    const searchOpts = { query, page, limit };
    if (source === 'tx') {
      const txCookie = platformAccounts && platformAccounts.getCookie ? platformAccounts.getCookie('tx') : '';
      if (txCookie) searchOpts.cookie = txCookie;
    }
    const wantLyric = page === 1 && shouldRunLyricSupplement(query) && (source === 'wy' || source === 'tx');
    const lyricPromise = wantLyric
      ? (source === 'tx'
          ? searchQQLyrics({ query, page: 1, limit: 12, cookie: searchOpts.cookie || '' }).catch(() => ({ items: [] }))
          : searchNeteaseLyrics({ query, page: 1, limit: 12 }).catch(() => ({ items: [] })))
      : Promise.resolve({ items: [] });
    const [result, lyricRes] = await Promise.all([searches[source](searchOpts), lyricPromise]);
    const mergedItems = (lyricRes && Array.isArray(lyricRes.items) && lyricRes.items.length > 0)
      ? mergeAndRankSongSearch(query, result.items, lyricRes.items)
      : result.items;
    return {
      ...result,
      total: Math.max(Number(result.total) || 0, mergedItems.length),
      source,
      items: mergedItems.map(track => toMineTrack(track, source)),
    };
  });
  handle('entity-tracks', async params => {
    if (params && (params.source === 'hw' || params.provider === 'huawei')) {
      return huaweiMusic.entityTracks({ id: params.id, kind: params.kind || 'album' });
    }
    const result = await entityTracks({ ...params, all: true });
    return { ...result, items: result.items.map(track => toMineTrack(track, track.source || params.source)) };
  });
  handle('resolve', async (song, quality, options) => resolveTrackUnified(song, quality || '128k', options || {}));
  handle('song-assets', async song => {
    const safeSong = song && typeof song === 'object' ? song : {};
    const src = sourceOf(safeSong) || String(safeSong.lxSource || safeSong.source || '').trim();
    let coverHint = safeSong.coverUrl || safeSong.cover || '';
    if (src === 'hw' && safeSong.id && !coverHint) {
      try {
        const detail = await huaweiMusic.songDetail(safeSong.id);
        if (detail && detail.song && (detail.song.cover || detail.song.coverUrl)) {
          coverHint = detail.song.cover || detail.song.coverUrl;
        }
      } catch (_) {}
    }
    const base = await songAssets({
      ...safeSong,
      source: src,
      singer: safeSong.singer || safeSong.artist || '',
      coverUrl: coverHint,
    });
    return coverHint && base && !base.coverUrl ? { ...base, coverUrl: coverHint } : base;
  });
  handle('song-covers', songs => songCovers(Array.isArray(songs) ? songs : []));
  handle('download-update-cover', (id, coverUrl) => downloads.updateCover(id, coverUrl));
  handle('platform-candidates', async (song, sources) => {
    const safeSong = song && typeof song === 'object' ? song : {};
    const requested = Array.isArray(sources) && sources.length ? sources.map(String) : ['hw', 'tx', 'wy', 'kg', 'kw'];
    const wantHw = requested.includes('hw');
    const lxSources = requested.filter(s => s !== 'hw');
    const name = String(safeSong.name || safeSong.title || '').trim();
    const rawArtist = String(safeSong.singer || safeSong.artist || '').replace(/未知歌手|本地文件/g, '').trim();
    const primaryArtist = rawArtist.split(/[、,&/;，]/)[0].trim();
    const hwQuery = `${name} ${primaryArtist}`.trim();

    const [lxRes, hwRes] = await Promise.all([
      lxSources.length ? platformCandidates(safeSong, lxSources).catch(() => []) : Promise.resolve([]),
      wantHw && hwQuery
        ? huaweiMusic.search({ query: hwQuery, type: 'music', page: 1, limit: lxSources.length ? 10 : 20 })
            .then(r => (Array.isArray(r && r.items) ? r.items : []))
            .catch(() => [])
        : Promise.resolve([]),
    ]);

    const seen = new Set();
    const out = [];
    const pushTrack = (cand, srcOverride) => {
      if (!cand) return;
      try {
        const track = toMineTrack(cand, srcOverride || cand.source || cand.lxSource);
        const key = `${track.lxSource || track.source}:${track.id}`;
        if (!seen.has(key)) {
          seen.add(key);
          out.push(track);
        }
      } catch (_) {}
    };

    const norm = (s) => String(s || '').toLowerCase().replace(/[\s\-_()（）【】[\]·.,'"]+/g, '');
    const targetName = norm(name);
    const targetArtist = norm(primaryArtist);
    const targetDur = Number(safeSong.durationMs || safeSong.dt || 0) || 0;
    const hwRanked = hwRes.slice().sort((a, b) => {
      const score = (c) => {
        const cn = norm(c.name);
        const ca = norm(c.singer || c.artist);
        let sc = 0;
        if (targetName && cn === targetName) sc += 60;
        else if (targetName && (cn.includes(targetName) || targetName.includes(cn))) sc += 32;
        if (targetArtist && ca.includes(targetArtist)) sc += 25;
        if (targetDur > 0 && c.durationMs > 0) {
          const diff = Math.abs(Number(c.durationMs) - targetDur);
          if (diff <= 3000) sc += 18;
          else if (diff <= 8000) sc += 8;
        }
        return sc;
      };
      return score(b) - score(a);
    });

    if (!lxSources.length) {
      hwRanked.forEach(c => pushTrack(c, 'hw'));
    } else {
      const hwBest = hwRanked.slice(0, 3);
      const lxList = Array.isArray(lxRes) ? lxRes : [];
      const maxLen = Math.max(lxList.length, hwBest.length);
      for (let i = 0; i < maxLen; i += 1) {
        if (i < hwBest.length) pushTrack(hwBest[i], 'hw');
        if (i < lxList.length) pushTrack(lxList[i]);
      }
      hwRanked.slice(3).forEach(c => pushTrack(c, 'hw'));
    }
    return out;
  });
  handle('replace-playlist-track', async ({ playlistId, index, track } = {}) => {
    if (!library || typeof library.replaceTrackAt !== 'function') {
      return { ok: false, error: 'BUILT_IN_PLAYLIST_LIBRARY_UNAVAILABLE' };
    }
    try {
      return await library.replaceTrackAt(playlistId, index, track);
    } catch (error) {
      return { ok: false, error: error && (error.code || error.message) || 'BUILT_IN_PLAYLIST_MUTATION_FAILED' };
    }
  });
  handle('lyric', async (song, quality) => {
    const safeSong = song && typeof song === 'object' ? song : {};
    const src = sourceOf(safeSong) || String(safeSong.lxSource || safeSong.source || '').trim();
    const portable = {
      ...safeSong,
      source: src,
      singer: safeSong.singer || safeSong.artist || '',
      coverUrl: safeSong.coverUrl || safeSong.cover || '',
    };
    const canCustom = Boolean(sourceOf(portable));
    let canCustomLyric = false;
    if (canCustom) {
      try {
        const supported = await manager.supportedSources('lyric');
        canCustomLyric = Array.isArray(supported) && supported.length > 0;
      } catch (_) {
        canCustomLyric = true;
      }
    }
    const publicPromise = songAssets(portable).catch(() => ({}));
    let customTimer = null;
    const customPromise = canCustomLyric
      ? Promise.race([
          resolveImportedSong(portable)
            .then(resolved => manager.getLyric(toLxRequest(resolved, quality)))
            .catch(() => ({}))
            .finally(() => { if (customTimer) { clearTimeout(customTimer); customTimer = null; } }),
          new Promise(resolve => { customTimer = setTimeout(() => { customTimer = null; resolve({}); }, 2800); }),
        ])
      : Promise.resolve({});
    const hasWordTiming = value => /[<(]\d+,\d+(?:,\d+)?[>)]|<\d{1,3}:\d{2}/.test(String(value || ''));
    const fallback = (await publicPromise) || {};
    let provided = {};
    if (canCustomLyric) {
      const publicHasBase = Boolean(hasLyrics(fallback.lyric));
      const publicComplete = Boolean(fallback.exactIdMatch && publicHasBase && hasWordTiming(fallback.lyric));
      if (publicComplete) {
        if (customTimer) { clearTimeout(customTimer); customTimer = null; }
      } else if (publicHasBase) {
        provided = (await Promise.race([
          customPromise,
          new Promise(resolve => setTimeout(() => resolve({}), 850)),
        ])) || {};
      } else {
        provided = (await customPromise) || {};
      }
    }
    const data = typeof provided === 'string' ? { lyric: provided } : (provided || {});
    if (!fallback.coverUrl && canCustom) {
      try {
        const resolved = await resolveImportedSong(portable);
        if ((await manager.supportedSources('pic')).includes(resolved.source)) {
          const picture = await manager.getPic(toLxRequest(resolved, quality));
          const url = typeof picture === 'string' ? picture : picture?.url;
          if (/^https?:\/\//i.test(url || '')) fallback.coverUrl = url.replace(/^http:/i, 'https:');
        }
      } catch (_) {}
    }
    const rawCustomLyric = data.lxlyric || data.lyric || '';
    const customConsistent = hasLyrics(rawCustomLyric) && isLyricConsistentWithSong(rawCustomLyric, portable);
    const customLyric = customConsistent ? rawCustomLyric : '';
    let chosenLyric = '';
    let chosenExact = Boolean(fallback.exactIdMatch && hasLyrics(fallback.lyric));
    if (chosenExact) {
      if (customLyric && hasWordTiming(customLyric) && !hasWordTiming(fallback.lyric) && lyricsContentMatches(fallback.lyric, customLyric)) {
        chosenLyric = customLyric;
      } else {
        chosenLyric = fallback.lyric;
      }
    } else {
      if (customLyric && hasWordTiming(customLyric) && (!hasLyrics(fallback.lyric) || (!hasWordTiming(fallback.lyric) && lyricsContentMatches(fallback.lyric, customLyric)))) {
        chosenLyric = customLyric;
      } else {
        chosenLyric = hasLyrics(fallback.lyric) ? fallback.lyric : (customLyric || '');
      }
    }
    const chosenTlyric = chosenExact
      ? (fallback.tlyric || (customConsistent && lyricsContentMatches(fallback.lyric, customLyric || fallback.lyric) ? data.tlyric : '') || '')
      : (fallback.tlyric || (customConsistent ? data.tlyric : '') || '');
    const chosenRoma = chosenExact
      ? (fallback.romalrc || (customConsistent && lyricsContentMatches(fallback.lyric, customLyric || fallback.lyric) ? (data.romalrc || data.rlyric) : '') || '')
      : (fallback.romalrc || (customConsistent ? (data.romalrc || data.rlyric) : '') || '');
    return {
      ...fallback,
      ...data,
      coverUrl: fallback.coverUrl || data.coverUrl || portable.coverUrl || '',
      lyric: chosenLyric,
      tlyric: chosenTlyric,
      romalrc: chosenRoma,
      instrumental: Boolean(fallback.instrumental),
      exactIdMatch: chosenExact,
    };
  });
  handle('import-playlist', async (input, source) => {
    const portable = await importPlaylist(String(input || ''), source);
    const result = library.importLists(portable.map(list => ({ name: list.name, tracks: list.songs.map(song => toMineTrack(song, song.source)) })));
    return { ...result, warnings: portable.map(list => list.warning).filter(Boolean) };
  });
  handle('import-playlist-file', async () => {
    const selected = await dialog.showOpenDialog({ title: '导入歌单文件', properties: ['openFile'],
      filters: [{ name: 'LX 歌单备份', extensions: ['lxmc', 'json'] }, { name: '所有文件', extensions: ['*'] }] });
    if (selected.canceled || !selected.filePaths[0]) return null;
    const filePath = selected.filePaths[0];
    if (fs.statSync(filePath).size > MAX_PLAYLIST_BYTES) throw new Error('歌单文件超过 32 MB');
    const text = await decodePlaylistFile(await fs.promises.readFile(filePath));
    const portable = await importPlaylist(text);
    const result = library.importLists(portable.map(list => ({ name: list.name, tracks: list.songs.map(song => toMineTrack(song, song.source)) })));
    return { ...result, warnings: portable.map(list => list.warning).filter(Boolean) };
  });
  handle('version', () => (typeof app?.getVersion === 'function' ? app.getVersion() : '1.3.0'));
  handle('check-update', async () => {
    const version = typeof app?.getVersion === 'function' ? app.getVersion() : '1.3.0';
    return updater.checkForUpdate(version);
  });
  handle('start-update', async (asset) => {
    const sendProgress = (payload) => {
      for (const win of require('electron').BrowserWindow.getAllWindows()) {
        try { win.webContents.send('lxmine-update-progress', payload); } catch (_) {}
      }
    };
    return updater.downloadAndLaunchInstaller(asset, sendProgress, app);
  });
  handle('cancel-update', () => updater.cancelActiveDownload());
  handle('huawei-status', () => huaweiMusic.getStatus());
  handle('huawei-save-config', async (patch) => {
    const res = await huaweiMusic.saveConfig(patch || {});
    const mirror = {};
    if (patch && patch.mergeFavorites !== undefined) mirror.mergeFavorites = patch.mergeFavorites === true;
    if (patch && patch.mergeRecent !== undefined) mirror.mergeRecent = patch.mergeRecent === true;
    if (Object.keys(mirror).length) {
      await platformAccounts.updateSettings(mirror).catch(() => {});
    }
    return res;
  });
  handle('huawei-refresh-membership', () => huaweiMusic.refreshMembership());
  handle('huawei-sync', (options) => huaweiMusic.syncLibrary(options || {}));
  handle('huawei-cached-tracks', () => huaweiMusic.getCachedTracks());
  handle('huawei-toggle-favorite', (song, want) => huaweiMusic.toggleHuaweiFavoriteLocal(song, typeof want === 'boolean' ? want : undefined));
  handle('huawei-favorite-exists', (songCode) => huaweiMusic.favoriteExists(songCode));
  handle('huawei-logout', (opts) => huaweiMusic.logout(opts || {}));

  // Multi-platform music accounts (Huawei / QQ / NetEase / Kugou / Kuwo)
  handle('accounts-status', () => platformAccounts.getStatus());
  handle('accounts-cached-favorites', () => platformAccounts.getCachedFavorites());
  handle('accounts-cached-recent', () => platformAccounts.getCachedRecent());
  handle('accounts-update-settings', async (patch) => {
    const res = await platformAccounts.updateSettings(patch || {});
    const mirror = {};
    if (patch && patch.mergeFavorites !== undefined) mirror.mergeFavorites = patch.mergeFavorites === true;
    if (patch && patch.mergeRecent !== undefined) mirror.mergeRecent = patch.mergeRecent === true;
    if (Object.keys(mirror).length) {
      await huaweiMusic.saveConfig(mirror).catch(() => {});
    }
    return res;
  });
  handle('accounts-update-sync-options', async (platform, patch) => {
    const p = String(platform || '').trim();
    if (p === 'hw') return huaweiMusic.saveConfig(patch || {});
    return platformAccounts.updateSyncOptions(p, patch || {});
  });
  handle('accounts-browser-login', (platform) => {
    const p = String(platform || '').trim();
    if (p === 'hw') throw new Error('此版本未安装华为音乐接入模块');
    return platformAccounts.startBrowserLogin(p, ownerWindow());
  });
  handle('accounts-cookie-login', (platform, cookie) => {
    const p = String(platform || '').trim();
    if (p === 'hw') throw new Error('此版本未安装华为音乐接入模块');
    return platformAccounts.loginWithCookie(p, String(cookie || ''));
  });
  handle('accounts-refresh', (platform) => {
    const p = String(platform || '').trim();
    if (p === 'hw') return huaweiMusic.refreshMembership();
    return p ? platformAccounts.refreshAccount(p) : platformAccounts.refreshAllAccounts();
  });
  handle('accounts-sync', (platform) => {
    const p = String(platform || '').trim();
    if (p === 'hw') return huaweiMusic.syncLibrary({});
    return platformAccounts.syncAccount(p);
  });
  handle('accounts-logout', (platform) => {
    const p = String(platform || '').trim();
    if (p === 'hw') return huaweiMusic.logout();
    return platformAccounts.logout(p);
  });
  handle('accounts-report-playback', (payload) => {
    const p = payload && typeof payload === 'object' ? payload : {};
    return platformAccounts.reportPlayback(p.song || null, Number(p.playedMs) || 0, Number(p.totalMs) || 0, Boolean(p.completed));
  });
  handle('accounts-toggle-favorite', async ({ platform, song, want } = {}) => {
    const p = String(platform || '').trim();
    const wantVal = typeof want === 'boolean' ? want : undefined;
    if (p === 'hw') return huaweiMusic.toggleHuaweiFavoriteLocal(song, wantVal);
    return platformAccounts.togglePlatformFavorite(p, song, wantVal);
  });
  handle('accounts-playlist-create', async ({ platform, name, songs } = {}) => {
    const p = String(platform || '').trim();
    if (p === 'hw') return huaweiMusic.createOwnedPlaylist(name, songs || []);
    return platformAccounts.createPlatformPlaylist(p, name, songs || []);
  });
  handle('accounts-playlist-delete', async ({ playlistId, portableId } = {}) => {
    const pl = playlistId && library && typeof library.findById === 'function' ? library.findById(playlistId) : null;
    const pid = String(portableId || (pl && pl.portableId) || '').trim();
    if (pid.startsWith('huawei-owned-')) {
      return huaweiMusic.deleteOwnedPlaylist(pid.slice('huawei-owned-'.length));
    }
    const m = pid.match(/^(wy|tx|kg|kw):owned:(.+)$/);
    if (m) {
      return platformAccounts.deletePlatformPlaylist(m[1], m[2]);
    }
    return { ok: true, cloudSynced: false };
  });
  handle('accounts-playlist-song', async ({ playlistId, portableId, song, add } = {}) => {
    const pl = playlistId && library && typeof library.findById === 'function' ? library.findById(playlistId) : null;
    const pid = String(portableId || (pl && pl.portableId) || '').trim();
    if (!pid || !song) return { ok: true, cloudSynced: false };
    const isAdd = add !== false;
    if (pid === 'huawei-favorites') {
      return huaweiMusic.toggleHuaweiFavoriteLocal(song, isAdd);
    }
    if (pid.startsWith('huawei-owned-')) {
      return huaweiMusic.changeOwnedPlaylistSong(pid.slice('huawei-owned-'.length), song, isAdd);
    }
    if (pid.startsWith('huawei-saved-')) {
      return { ok: false, cloudSynced: false, note: '该华为歌单为收藏歌单，仅自建歌单支持云端增删' };
    }
    const favMatch = pid.match(/^(wy|tx|kg|kw):fav$/);
    if (favMatch) {
      return platformAccounts.togglePlatformFavorite(favMatch[1], song, isAdd);
    }
    const ownedMatch = pid.match(/^(wy|tx|kg|kw):(?:owned|pl):(.+)$/);
    if (ownedMatch) {
      return platformAccounts.changePlatformPlaylistSong(ownedMatch[1], ownedMatch[2], song, isAdd);
    }
    if (/^(wy|tx|kg|kw):saved:/.test(pid)) {
      return { ok: false, cloudSynced: false, note: '该歌单为收藏的他人歌单，仅自建歌单支持云端同步修改' };
    }
    return { ok: true, cloudSynced: false };
  });

  return { ...manager, dispose() { platformAccounts.dispose(); huaweiMusic.dispose(); updater.cancelActiveDownload(); downloads.dispose(); manager.dispose(); } };
}

module.exports = { registerLxMineIpc };
