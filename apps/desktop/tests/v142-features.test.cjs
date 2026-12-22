'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const { dedupeMergedSongs, extractVersionBucket, normalizeDedupeTitle } = require('../shared/song-dedupe.cjs');
const { raceAccountAndLx } = require('../shared/playback-racer.cjs');
const { PlatformAccountsService } = require('../desktop/platform-accounts.cjs');
const { formatStandardLrc } = require('../desktop/downloads.cjs');

test('song-dedupe merges duplicate same-name songs across platforms while separating Live and Instrumental', () => {
  const input = [
    { source: 'wy', id: 'wy1', name: '晴天', singer: '周杰伦', durationMs: 269000, coverUrl: '' },
    { source: 'tx', id: 'tx1', name: '晴天', singer: '周杰伦', durationMs: 270000, coverUrl: 'https://qq.example/qt.jpg', albumName: '叶惠美' },
    { source: 'wy', id: 'wy2', name: '晴天 (Live)', singer: '周杰伦', durationMs: 285000, coverUrl: 'https://wy.example/live.jpg' },
    { source: 'tx', id: 'tx2', name: '晴天 (伴奏)', singer: '周杰伦', durationMs: 269000, coverUrl: 'https://qq.example/inst.jpg' },
    { source: 'hw', id: 'hw1', name: '晴天', singer: '周杰伦', durationMs: 269500, coverUrl: 'https://hw.example/qt.jpg' },
  ];

  // Explicit preferredPlatform = 'tx' should pick QQ Music as winner and attach wy & hw as altSongs
  const merged = dedupeMergedSongs(input, {
    preferredPlatform: 'tx',
    loggedInPlatforms: ['wy', 'tx', 'hw'],
    vipPlatforms: ['wy', 'tx'],
  });

  assert.equal(merged.length, 3);
  assert.equal(merged[0].source, 'tx');
  assert.equal(merged[0].id, 'tx1');
  assert.equal(merged[0].coverUrl, 'https://qq.example/qt.jpg');
  assert.equal(merged[0].altSongs.length, 2);
  assert.deepEqual(merged[0].altSongs.map((s) => s.source).sort(), ['hw', 'wy']);
  assert.equal(merged[1].id, 'wy2');
  assert.equal(merged[2].id, 'tx2');

  // Switching preferredPlatform = 'wy' picks NetEase as winner AND backfills cover/album from tx/hw
  const mergedWy = dedupeMergedSongs(input, {
    preferredPlatform: 'wy',
    loggedInPlatforms: ['wy', 'tx', 'hw'],
    vipPlatforms: ['wy', 'tx'],
  });
  assert.equal(mergedWy[0].source, 'wy');
  assert.equal(mergedWy[0].id, 'wy1');
  assert.ok(mergedWy[0].coverUrl.startsWith('https://'));
  assert.equal(mergedWy[0].albumName, '叶惠美');
  assert.equal(mergedWy[0].altSongs.length, 2);

  assert.equal(extractVersionBucket('夜曲 (Live版)'), 'live');
  assert.equal(extractVersionBucket('夜曲 - 伴奏'), 'inst');
  assert.equal(normalizeDedupeTitle('晴天（电影插曲）'), '晴天');
});

test('PlaybackRacer prefers explicit preferredPlatform using direct altSongs before falling back', async () => {
  const calls = [];
  const mergedSong = {
    source: 'wy',
    id: 'wy-100',
    name: '七里香',
    singer: '周杰伦',
    durationMs: 299000,
    altSongs: [
      { source: 'tx', id: 'tx-200', name: '七里香', singer: '周杰伦', durationMs: 299000 },
    ],
  };

  const hit = await raceAccountAndLx({
    song: mergedSong,
    quality: 'flac',
    options: { preferredPlatform: 'tx', vipGraceMs: 400 },
    accountResolver: {
      isLoggedIn: (p) => p === 'wy' || p === 'tx',
      isVip: (p) => p === 'wy' || p === 'tx',
      vipPlatforms: () => ['tx', 'wy'],
      resolveNative: async (plat, target) => {
        calls.push(`${plat}:${target.id}`);
        if (plat === 'tx' && target.id === 'tx-200') {
          return { url: 'https://qq.cdn/qlx.flac', origin: 'account', sourceId: 'account:tx', sourceName: 'QQ 音乐会员' };
        }
        return { url: 'https://wy.cdn/qlx.flac', origin: 'account', sourceId: 'account:wy', sourceName: '网易云会员' };
      },
      resolveCrossPlatform: async () => {
        calls.push('cross-should-not-run');
        return null;
      },
    },
    lxResolver: { hasSources: () => false, resolve: async () => null },
  });

  assert.equal(hit.sourceId, 'account:tx');
  assert.equal(hit.switched, true);
  assert.equal(hit.matchedSong.id, 'tx-200');
  assert.deepEqual(calls, ['tx:tx-200']);
});

test('PlaybackRacer falls back cleanly from preferredPlatform to native VIP when preferredPlatform fails', async () => {
  const calls = [];
  const mergedSong = {
    source: 'wy',
    id: 'wy-101',
    name: '晴天',
    singer: '周杰伦',
    durationMs: 269000,
    altSongs: [
      { source: 'tx', id: 'tx-201', name: '晴天', singer: '周杰伦', durationMs: 269000 },
    ],
  };

  const hit = await raceAccountAndLx({
    song: mergedSong,
    quality: 'flac',
    options: { preferredPlatform: 'tx', vipGraceMs: 400 },
    accountResolver: {
      isLoggedIn: (p) => p === 'wy' || p === 'tx',
      isVip: (p) => p === 'wy' || p === 'tx',
      vipPlatforms: () => ['tx', 'wy'],
      resolveNative: async (plat, target) => {
        calls.push(`${plat}:${target.id}`);
        if (plat === 'tx') return null; // unavailable on QQ
        return { url: 'https://wy.cdn/qt.flac', origin: 'account', sourceId: 'account:wy', sourceName: '网易云会员' };
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: { hasSources: () => false, resolve: async () => null },
  });

  assert.equal(hit.sourceId, 'account:wy');
  assert.deepEqual(calls, ['tx:tx-201', 'wy:wy-101']);
});

test('PlatformAccountsService persists mergeDuplicateSongs, preferredPlayPlatform, and scrobbleEnabled', async () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-v142-acc-'));
  try {
    const svc = new PlatformAccountsService({ userDataPath: tmpDir });
    assert.equal(svc.getStatus().settings.mergeDuplicateSongs, true);
    assert.equal(svc.getStatus().settings.preferredPlayPlatform, '');
    assert.equal(svc.getStatus().settings.scrobbleEnabled, true);

    await svc.updateSettings({
      mergeDuplicateSongs: false,
      preferredPlayPlatform: 'tx',
      scrobbleEnabled: false,
    });
    const st1 = svc.getStatus().settings;
    assert.equal(st1.mergeDuplicateSongs, false);
    assert.equal(st1.preferredPlayPlatform, 'tx');
    assert.equal(st1.scrobbleEnabled, false);

    // Reload from disk
    const svc2 = new PlatformAccountsService({ userDataPath: tmpDir });
    const st2 = svc2.getStatus().settings;
    assert.equal(st2.mergeDuplicateSongs, false);
    assert.equal(st2.preferredPlayPlatform, 'tx');
    assert.equal(st2.scrobbleEnabled, false);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('downloads formatStandardLrc merges original and translation cleanly', () => {
  const out = formatStandardLrc(
    { name: '夜曲', artist: '周杰伦', albumName: '十一月的萧邦' },
    {
      lyric: '[00:01.00]一群嗜血的蚂蚁\n[00:05.50]被腐肉所吸引',
      tlyric: '[00:01.00]A swarm of ants',
    }
  );
  assert.ok(out.includes('[ti:夜曲]'));
  assert.ok(out.includes('[ar:周杰伦]'));
  assert.ok(out.includes('[00:01.00]一群嗜血的蚂蚁'));
  assert.ok(out.includes('[00:01.00]A swarm of ants'));
  assert.ok(out.includes('[00:05.50]被腐肉所吸引'));
});
