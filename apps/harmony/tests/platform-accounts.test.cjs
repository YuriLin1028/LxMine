'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const ts = require(
  process.env.HARMONY_TYPESCRIPT ||
  'D:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'
);

function loadEts(name, imports = {}) {
  const module = { exports: {} };
  const file = path.resolve(__dirname, '../entry/src/main/ets/services', `${name}.ets`);
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  vm.runInNewContext(code, {
    module,
    exports: module.exports,
    require: (n) => {
      if (imports[n]) return imports[n];
      throw new Error(`Unexpected dependency ${n}`);
    },
    console,
    ArrayBuffer,
    Uint8Array,
    Date,
    Map,
    Set,
    Promise,
    setTimeout,
    clearTimeout,
    encodeURIComponent,
    decodeURIComponent,
  }, { filename: file });
  return module.exports;
}

const racer = loadEts('PlaybackRacer');
const accounts = loadEts('PlatformAccountsService', {
  './PlaybackRacer': racer,
  './HuaweiMusicService': { huaweiMusic: { isLoggedIn: () => false, isVipEntitled: () => false } },
  '@kit.NetworkKit': { http: { RequestMethod: { GET: 'GET', POST: 'POST' }, HttpDataType: { STRING: 0 }, createHttp: () => ({ request: async () => ({ responseCode: 200, result: '{}', header: {} }), destroy: () => {} }) } },
  '@kit.CryptoArchitectureKit': { cryptoFramework: {} },
  '@kit.ArkData': { preferences: {} },
  '@kit.AbilityKit': {},
  '@kit.ArkTS': { buffer: Buffer },
});

const delay = (ms) => new Promise((r) => setTimeout(r, ms));

test('Harmony PlaybackRacer prefers VIP account over faster LX source within grace', async () => {
  const hit = await racer.raceAccountAndLx({
    song: { id: '1001', name: '夜曲', singer: '周杰伦', source: 'wy', durationMs: 220000, qualitys: ['128k', '320k', 'flac'] },
    quality: 'flac',
    excludeSourceIds: [],
    excludeUrls: [],
    raceAll: true,
    forceResolve: false,
    preferCrossPlatform: false,
    accountVipPriority: true,
    vipGraceMs: 400,
    accountResolver: {
      isLoggedIn: (p) => p === 'wy',
      isVip: (p) => p === 'wy',
      vipPlatforms: () => ['wy'],
      resolveNative: async () => {
        await delay(70);
        return { url: 'https://cdn.163.com/vip.flac', origin: 'account', sourceId: 'account:wy', sourceName: '网易云音乐会员账号', switched: false };
      },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => {
        await delay(15);
        return { url: 'https://lx.example/fast.mp3', origin: 'lx', sourceId: 'lx-1', sourceName: 'LX源', switched: false };
      },
    },
  });
  assert.equal(hit.origin, 'account');
  assert.equal(hit.sourceId, 'account:wy');
});

test('Harmony PlaybackRacer falls back to LX immediately when VIP account rejects', async () => {
  const t0 = Date.now();
  const hit = await racer.raceAccountAndLx({
    song: { id: '1002', name: '数字专辑', singer: '歌手', source: 'wy', durationMs: 200000, qualitys: ['128k'] },
    quality: 'flac',
    excludeSourceIds: [],
    excludeUrls: [],
    raceAll: true,
    forceResolve: false,
    preferCrossPlatform: false,
    accountVipPriority: true,
    vipGraceMs: 1200,
    accountResolver: {
      isLoggedIn: (p) => p === 'wy',
      isVip: (p) => p === 'wy',
      vipPlatforms: () => ['wy'],
      resolveNative: async () => { await delay(40); return null; },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => { await delay(20); return { url: 'https://lx.example/fallback.mp3', origin: 'lx', sourceId: 'lx-1', sourceName: 'LX源', switched: false }; },
    },
  });
  const elapsed = Date.now() - t0;
  assert.equal(hit.origin, 'lx');
  assert.ok(elapsed < 400, `Expected immediate fallback, got ${elapsed}ms`);
});

test('Harmony PlaybackRacer non-VIP races head-to-head without waiting grace window', async () => {
  const t0 = Date.now();
  const hit = await racer.raceAccountAndLx({
    song: { id: '1003', name: '普通用户', singer: '歌手', source: 'tx', durationMs: 200000, qualitys: ['128k'] },
    quality: '320k',
    excludeSourceIds: [],
    excludeUrls: [],
    raceAll: true,
    forceResolve: false,
    preferCrossPlatform: false,
    accountVipPriority: true,
    vipGraceMs: 1800,
    accountResolver: {
      isLoggedIn: (p) => p === 'tx',
      isVip: () => false,
      vipPlatforms: () => [],
      resolveNative: async () => { await delay(500); return null; },
      resolveCrossPlatform: async () => null,
    },
    lxResolver: {
      hasSources: () => true,
      resolve: async () => { await delay(15); return { url: 'https://lx.example/nonvip.mp3', origin: 'lx', sourceId: 'lx-1', sourceName: 'LX源', switched: false }; },
    },
  });
  assert.equal(hit.origin, 'lx');
  assert.ok(Date.now() - t0 < 250);
});

test('Harmony PlatformAccountsService enforces strict VIP boundaries', () => {
  const now = 1800000000000;
  const expiredWy = accounts.evaluateNeteaseMembershipObj({ userId: 1, vipType: 11 }, {}, { data: { associator: { vipLevel: 5, expireTime: now - 1000 } } }, now);
  assert.equal(expiredWy.isVip, false);
  const svipWy = accounts.evaluateNeteaseMembershipObj({ userId: 1, vipType: 11 }, {}, { data: { redplus: { vipLevel: 7, expireTime: now + 86400000 } } }, now);
  assert.equal(svipWy.isVip, true);
  assert.equal(svipWy.isSvip, true);
  const qqVip = accounts.evaluateQQVipObj({ data: { map_uin_vip: { '999': { is_vip: 1, vip_end_time: (now + 86400000) / 1000 } } } }, '999', true, now);
  assert.equal(qqVip.isVip, true);
  assert.equal(qqVip.vipLabel, '绿钻会员');
  const kgEmpty = accounts.evaluateKugouRoleObj({ data: {} }, true, now);
  assert.equal(kgEmpty.isVip, false);
  assert.equal(kgEmpty.membershipKnown, false);
  const kgSvip = accounts.evaluateKugouRoleObj({ data: { role: 11, vip_end_time: (now + 86400000) / 1000 } }, true, now);
  assert.equal(kgSvip.isVip, true);
  assert.equal(kgSvip.isSvip, true);
  assert.equal(racer.normalizeAccountPlatform('hw'), 'hw');
  assert.equal(racer.normalizeAccountPlatform('kw'), 'kw');
  assert.equal(accounts.ACCOUNT_PLATFORMS.includes('kw'), true);
});
