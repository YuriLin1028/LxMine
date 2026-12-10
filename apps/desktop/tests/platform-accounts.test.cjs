'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const os = require('node:os');
const path = require('node:path');
const fs = require('node:fs');

const { raceAccountAndLx, normalizeAccountPlatform } = require('../shared/playback-racer.cjs');
const {
  PlatformAccountsService,
  accountEntitledVip,
  accountEntitledSvip,
  normalizeNeteaseMembership,
} = require('../desktop/platform-accounts.cjs');

function delay(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

test('normalizeAccountPlatform maps all 5 platform aliases cleanly', () => {
  assert.equal(normalizeAccountPlatform('hw'), 'hw');
  assert.equal(normalizeAccountPlatform('huawei'), 'hw');
  assert.equal(normalizeAccountPlatform('tx'), 'tx');
  assert.equal(normalizeAccountPlatform('qq'), 'tx');
  assert.equal(normalizeAccountPlatform('wy'), 'wy');
  assert.equal(normalizeAccountPlatform('netease'), 'wy');
  assert.equal(normalizeAccountPlatform('kg'), 'kg');
  assert.equal(normalizeAccountPlatform('kugou'), 'kg');
  assert.equal(normalizeAccountPlatform('kw'), 'kw');
  assert.equal(normalizeAccountPlatform('kuwo'), 'kw');
  assert.equal(normalizeAccountPlatform('unknown'), '');
});

test('VIP account wins over faster LX source within grace window', async () => {
  const events = [];
  const res = await raceAccountAndLx({
    song: { id: '1001', source: 'wy', name: '夜曲', singer: '周杰伦', durationMs: 220000 },
    quality: 'flac',
    options: { vipGraceMs: 400 },
    accountResolver: {
      isLoggedIn: (p) => p === 'wy',
      isVip: (p) => p === 'wy',
      vipPlatforms: () => ['wy'],
      resolveNative: async () => {
        await delay(90);
        events.push('account-done');
        return { url: 'https://cdn.163.com/vip.flac', origin: 'account', sourceId: 'account:wy', sourceName: '网易云会员账号' };
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        await delay(20);
        events.push('lx-done');
        return { url: 'https://lx.example/track.mp3', origin: 'lx', sourceId: 'lx-1', sourceName: 'LX源' };
      },
    },
  });
  assert.equal(res.origin, 'account');
  assert.equal(res.sourceId, 'account:wy');
  assert.deepEqual(events, ['lx-done', 'account-done']);
});

test('VIP account failure falls back seamlessly to already-racing LX source without waiting full grace', async () => {
  const start = Date.now();
  const res = await raceAccountAndLx({
    song: { id: '1002', source: 'wy', name: '付费专辑', singer: '歌手', durationMs: 210000 },
    quality: 'flac',
    options: { vipGraceMs: 1200 },
    accountResolver: {
      isLoggedIn: (p) => p === 'wy',
      isVip: (p) => p === 'wy',
      vipPlatforms: () => ['wy'],
      resolveNative: async () => {
        await delay(50);
        return null; // trial rejected / digital album
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        await delay(30);
        return { url: 'https://lx.example/fallback.mp3', origin: 'lx', sourceId: 'lx-1', sourceName: 'LX源' };
      },
    },
  });
  const elapsed = Date.now() - start;
  assert.equal(res.origin, 'lx');
  assert.equal(res.url, 'https://lx.example/fallback.mp3');
  assert.ok(elapsed < 400, `Expected immediate fallback upon account settle, got ${elapsed}ms`);
});

test('VIP account timeout falls back smoothly to LX source after grace budget', async () => {
  const start = Date.now();
  const res = await raceAccountAndLx({
    song: { id: '1003', source: 'tx', name: '超时曲目', singer: '歌手', durationMs: 200000 },
    quality: '320k',
    options: { vipGraceMs: 120 },
    accountResolver: {
      isLoggedIn: (p) => p === 'tx',
      isVip: (p) => p === 'tx',
      vipPlatforms: () => ['tx'],
      resolveNative: async () => {
        await delay(800);
        return { url: 'https://slow.qq.com/late.mp3', origin: 'account', sourceId: 'account:tx' };
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        await delay(15);
        return { url: 'https://lx.example/fast.mp3', origin: 'lx', sourceId: 'lx-fast' };
      },
    },
  });
  const elapsed = Date.now() - start;
  assert.equal(res.origin, 'lx');
  assert.ok(elapsed < 450, `Grace budget should cap wait cleanly, got ${elapsed}ms`);
});

test('Non-VIP ordinary account races head-to-head with LX sources (0ms grace delay)', async () => {
  const start = Date.now();
  const res = await raceAccountAndLx({
    song: { id: '1004', source: 'wy', name: '普通账号测试', singer: '歌手', durationMs: 200000 },
    quality: '320k',
    options: { vipGraceMs: 1500 },
    accountResolver: {
      isLoggedIn: (p) => p === 'wy',
      isVip: () => false,
      vipPlatforms: () => [],
      resolveNative: async () => {
        await delay(500);
        return null;
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        await delay(25);
        return { url: 'https://lx.example/nonvip-fast.mp3', origin: 'lx', sourceId: 'lx-1' };
      },
    },
  });
  const elapsed = Date.now() - start;
  assert.equal(res.origin, 'lx');
  assert.ok(elapsed < 250, `Non-VIP should NOT wait VIP grace window, got ${elapsed}ms`);
});

test('Huawei track uses cross-platform QQ VIP account when available and beats LX within grace', async () => {
  let crossPlatformsCalled = null;
  const res = await raceAccountAndLx({
    song: { id: 'hw-99', source: 'hw', name: '晴天', singer: '周杰伦', durationMs: 269000 },
    quality: 'flac',
    options: { vipGraceMs: 300 },
    accountResolver: {
      isLoggedIn: (p) => p === 'tx',
      isVip: (p) => p === 'tx',
      vipPlatforms: () => ['tx'],
      resolveNative: async () => null,
      resolveCrossPlatform: async (platforms) => {
        crossPlatformsCalled = platforms;
        await delay(40);
        return {
          url: 'https://stream.qqmusic.qq.com/vip.flac',
          origin: 'account',
          sourceId: 'account:tx',
          sourceName: 'QQ 音乐会员账号',
          switched: true,
          switchedPlatform: 'tx',
        };
      },
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        await delay(15);
        return { url: 'https://lx.example/hw.mp3', origin: 'lx', sourceId: 'lx-1' };
      },
    },
  });
  assert.deepEqual(crossPlatformsCalled, ['tx']);
  assert.equal(res.origin, 'account');
  assert.equal(res.sourceId, 'account:tx');
});

test('Account-only playback works cleanly even with zero imported LX sources', async () => {
  const res = await raceAccountAndLx({
    song: { id: '2001', source: 'wy', name: '免费曲', singer: '歌手' },
    quality: '128k',
    accountResolver: {
      isLoggedIn: (p) => p === 'wy',
      isVip: () => false,
      vipPlatforms: () => [],
      resolveNative: async () => ({ url: 'https://m7.music.126.net/free.mp3', origin: 'account', sourceId: 'account:wy' }),
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => false,
      resolve: async () => null,
    },
  });
  assert.equal(res.origin, 'account');
  assert.equal(res.url, 'https://m7.music.126.net/free.mp3');
});

test('Entitlement boundaries reject unverified, expired, or non-playbackReady accounts', () => {
  const now = Date.now();
  assert.equal(accountEntitledVip({ loggedIn: true, playbackReady: true, membershipVerified: false, isVip: true }, now), false);
  assert.equal(accountEntitledVip({ loggedIn: true, playbackReady: false, membershipVerified: true, isVip: true }, now), false);
  assert.equal(accountEntitledVip({ loggedIn: true, playbackReady: true, membershipVerified: true, isVip: true, expiresAt: now - 1000 }, now), false);
  assert.equal(accountEntitledVip({ loggedIn: true, playbackReady: true, membershipVerified: true, isVip: true, expiresAt: now + 60000 }, now), true);
  assert.equal(accountEntitledSvip({ loggedIn: true, playbackReady: true, membershipVerified: true, isVip: true, isSvip: true, expiresAt: now + 60000 }, now), true);
  assert.equal(accountEntitledSvip({ loggedIn: true, playbackReady: true, membershipVerified: true, isVip: true, isSvip: false, expiresAt: now + 60000 }, now), false);

  const expiredNetease = normalizeNeteaseMembership({ userId: 1, vipType: 11 }, {}, {
    data: { associator: { vipLevel: 5, expireTime: now - 10_000 } },
  }, now);
  assert.equal(expiredNetease.isVip, false);
  assert.equal(expiredNetease.vipLevel, 'none');

  const activeSvipNetease = normalizeNeteaseMembership({ userId: 1, vipType: 11 }, {}, {
    data: { redplus: { vipLevel: 7, expireTime: now + 86_400_000 } },
  }, now);
  assert.equal(activeSvipNetease.isVip, true);
  assert.equal(activeSvipNetease.isSvip, true);
  assert.equal(activeSvipNetease.vipLevel, 'svip');
});

test('PlaybackRacer extends VIP grace when account session is actively refreshing', async () => {
  const res = await raceAccountAndLx({
    song: { id: 'hw-101', source: 'hw', name: '晴天', singer: '周杰伦', durationMs: 269000 },
    quality: 'flac',
    accountResolver: {
      isLoggedIn: (p) => p === 'hw',
      isVip: (p) => p === 'hw',
      vipPlatforms: () => ['hw'],
      needsRefresh: (p) => p === 'hw',
      resolveNative: async () => {
        await delay(2600);
        return { url: 'https://cdn.dbankcdn.cn/refreshed-hw.flac', origin: 'account', sourceId: 'account:hw', sourceName: '华为音乐会员账号' };
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        await delay(30);
        return { url: 'https://lx.example/fast.mp3', origin: 'lx', sourceId: 'lx-1' };
      },
    },
  });
  assert.equal(res.origin, 'account');
  assert.equal(res.sourceId, 'account:hw');
});

test('PlaybackRacer VIP head-start skips spawning LX sources when VIP resolves quickly', async () => {
  let lxInvocations = 0;
  const res = await raceAccountAndLx({
    song: { id: 'hw-202', source: 'hw', name: 'Solar Eclipse', singer: 'Drake', durationMs: 210000 },
    quality: 'flac',
    accountResolver: {
      isLoggedIn: (p) => p === 'hw',
      isVip: (p) => p === 'hw',
      vipPlatforms: () => ['hw'],
      needsRefresh: () => false,
      resolveNative: async () => {
        await delay(60);
        return { url: 'https://music-common-drcn.dbankcdn.cn/full.flac', origin: 'account', sourceId: 'account:hw', sourceName: '华为音乐会员账号', switched: false };
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        lxInvocations += 1;
        return { url: 'https://lx.example/fallback.mp3', origin: 'lx', sourceId: 'lx-1' };
      },
    },
  });
  assert.equal(res.origin, 'account');
  assert.equal(res.switched, false);
  assert.equal(lxInvocations, 0, 'fast VIP resolution must not spawn background LX source storms');
});

test('Quality catalog and PlaybackRacer dispatch independent per-platform and third-party qualities with official-priority fast-fail', async () => {
  const qc = require('../shared/quality-catalog.cjs');
  assert.deepEqual(qc.QUALITY_BUCKETS, ['hw', 'tx', 'wy', 'kg', 'kw', 'lx']);
  assert.equal(qc.qualityOptionsFor('wy').some((o) => o.value === 'jymaster'), true);
  assert.equal(qc.qualityOptionsFor('tx').some((o) => o.value === 'master'), true);
  assert.equal(qc.qualityOptionsFor('hw').some((o) => o.value === 'spatial'), true);
  assert.equal(qc.qualityOptionsFor('lx').some((o) => o.value === 'jymaster'), false);

  const prefs = { hw: 'spatial', tx: 'master', wy: 'jymaster', kg: 'flac24bit', kw: 'flac24bit', lx: '320k' };
  let capturedWyQuality = '';
  let capturedLxQuality = '';
  let lxCalls = 0;

  // 1) Ordinary logged-in official account with accountVipPriority=true gets official head-start for free songs (zero LX spawn)
  const freeHit = await raceAccountAndLx({
    song: { id: '186016', source: 'wy', name: '免费单曲', singer: '歌手', durationMs: 200000 },
    quality: '128k',
    options: { accountVipPriority: true, qualityPrefs: prefs },
    accountResolver: {
      isLoggedIn: (p) => p === 'wy',
      isVip: () => false,
      vipPlatforms: () => [],
      resolveNative: async (p, _s, q) => {
        capturedWyQuality = q;
        await delay(50);
        return { url: 'https://m7.music.126.net/free.mp3', origin: 'account', sourceId: 'account:wy', sourceName: '网易云音乐账号', switched: false };
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        lxCalls += 1;
        return { url: 'https://lx.example/track.mp3', origin: 'lx', sourceId: 'lx-1' };
      },
    },
  });
  assert.equal(freeHit.origin, 'account');
  assert.equal(capturedWyQuality, 'jymaster');
  assert.equal(lxCalls, 0);

  // 2) Restricted VIP song fast-fails official in 40ms -> immediately switches to LX using lx bucket quality ('320k')!
  const t0 = Date.now();
  const restrictedHit = await raceAccountAndLx({
    song: { id: '186017', source: 'wy', name: '会员单曲', singer: '歌手', durationMs: 200000 },
    quality: 'flac',
    options: { accountVipPriority: true, qualityPrefs: prefs },
    accountResolver: {
      isLoggedIn: (p) => p === 'wy',
      isVip: () => false,
      vipPlatforms: () => [],
      resolveNative: async () => {
        await delay(40);
        return null;
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async (_s, q) => {
        capturedLxQuality = q;
        await delay(30);
        return { url: 'https://lx.example/320.mp3', origin: 'lx', sourceId: 'lx-1', sourceName: '第三方音源' };
      },
    },
  });
  assert.equal(restrictedHit.origin, 'lx');
  assert.equal(capturedLxQuality, '320k');
  assert.ok(Date.now() - t0 < 400, 'restricted official track should switch to LX immediately upon fast-fail');
});

test('Kugou search preserves mixSongId / albumAudioId for official playback resolution', () => {
  const { mapKugouItems } = require('../desktop/lx/kg.cjs');
  const mapped = mapKugouItems([{
    FileHash: 'ABC123',
    HQFileHash: 'HQ123',
    SQFileHash: 'SQ123',
    SongName: '小星星',
    SingerName: '歌手',
    AlbumName: '专辑',
    AlbumID: '37376237',
    MixSongID: '174452241',
    Audioid: 250005,
    Duration: '196',
  }]);
  assert.equal(mapped.length, 1);
  assert.equal(mapped[0].mixSongId, '174452241');
  assert.equal(mapped[0].albumAudioId, '174452241');
});

test('PlatformAccountsService persists settings and never exposes raw cookies in public status', async () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'lxmine-acc-'));
  try {
    const svc = new PlatformAccountsService({ userDataPath: tmpDir });
    svc.state.accounts.wy.loggedIn = true;
    svc.state.accounts.wy.playbackReady = true;
    svc.state.accounts.wy.cookie = 'MUSIC_U=secret_token_value';
    svc.state.accounts.wy.membershipVerified = true;
    svc.state.accounts.wy.isVip = true;
    svc._save();

    const status = svc.getStatus();
    assert.equal(status.accounts.wy.cookie, undefined);
    assert.equal(status.accounts.wy.hasCookie, true);
    assert.deepEqual(status.vipPlatforms, ['wy']);

    await svc.updateSettings({ accountVipPriority: false, mergeFavorites: true, mergeRecent: true });
    await svc.updateSyncOptions('kw', { syncRecent: false, autoSyncOnLogin: false });
    const reloaded = new PlatformAccountsService({ userDataPath: tmpDir });
    assert.equal(reloaded.getStatus().settings.accountVipPriority, false);
    assert.equal(reloaded.getStatus().settings.mergeFavorites, true);
    assert.equal(reloaded.getStatus().settings.mergeRecent, true);
    assert.equal(reloaded.getStatus().accounts.kw.syncOptions.syncRecent, false);
    assert.equal(reloaded.getStatus().accounts.kw.syncOptions.autoSyncOnLogin, false);
    assert.deepEqual(reloaded.getVipPlatforms(), ['wy']);
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});

test('PlaybackRacer preferredBucket locks quality switches to the active channel without jumping platforms', async () => {
  let txCalled = 0;
  let hwCalled = 0;
  let lxCalled = 0;

  // 1) Switching quality while on third-party LX stays on LX even when official VIP accounts are logged in!
  const lxHit = await raceAccountAndLx({
    song: { id: 'tx-100', source: 'tx', name: '青花瓷', singer: '周杰伦', durationMs: 239000 },
    quality: 'flac',
    options: {
      accountVipPriority: true,
      preferredBucket: 'lx',
      qualityPrefs: { hw: 'spatial', tx: 'master', lx: 'flac24bit' },
    },
    accountResolver: {
      isLoggedIn: (p) => p === 'tx' || p === 'hw',
      isVip: (p) => p === 'tx' || p === 'hw',
      vipPlatforms: () => ['hw', 'tx'],
      resolveNative: async () => { txCalled++; return { url: 'https://qq.example/master.flac', origin: 'account', sourceId: 'account:tx' }; },
      resolveCrossPlatform: async () => { hwCalled++; return { url: 'https://hw.example/spatial.flac', origin: 'account', sourceId: 'account:hw' }; },
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async (_s, q) => {
        lxCalled++;
        assert.equal(q, 'flac24bit');
        return { url: 'https://lx.example/hires.flac', origin: 'lx', sourceId: 'lx-1', sourceName: '测试音源' };
      },
    },
  });
  assert.equal(lxHit.origin, 'lx');
  assert.equal(lxCalled, 1);
  assert.equal(txCalled, 0);
  assert.equal(hwCalled, 0);

  // 2) Switching quality while on Huawei official stays locked on Huawei even if slow (>2s), never jumping to TX or LX!
  const hwHit = await raceAccountAndLx({
    song: { id: 'tx-100', source: 'tx', name: '青花瓷', singer: '周杰伦', durationMs: 239000 },
    quality: 'spatial',
    options: {
      accountVipPriority: true,
      preferredBucket: 'hw',
      qualityPrefs: { hw: 'spatial', tx: 'master', lx: '320k' },
    },
    accountResolver: {
      isLoggedIn: (p) => p === 'tx' || p === 'hw',
      isVip: (p) => p === 'tx' || p === 'hw',
      vipPlatforms: () => ['hw', 'tx'],
      resolveNative: async () => { txCalled++; return { url: 'https://qq.example/master.flac', origin: 'account', sourceId: 'account:tx' }; },
      resolveCrossPlatform: async (plats, _s, q) => {
        hwCalled++;
        assert.deepEqual(plats, ['hw']);
        assert.equal(q, 'spatial');
        await delay(50);
        return { url: 'https://hw.example/spatial.flac', origin: 'account', sourceId: 'account:hw', sourceName: '华为音乐会员账号' };
      },
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => { lxCalled++; return { url: 'https://lx.example/fast.mp3', origin: 'lx', sourceId: 'lx-1' }; },
    },
  });
  assert.equal(hwHit.sourceId, 'account:hw');
  assert.equal(hwCalled, 1);
  assert.equal(txCalled, 0);
  assert.equal(lxCalled, 1);
});
