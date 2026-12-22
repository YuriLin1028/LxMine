'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const qualityCatalog = require('../shared/quality-catalog.cjs');
const { normalizeQQVipPayload } = require('../qq-vip-api.js');
const { qualityOf } = require('../shared/lxmine-track.cjs');
const { PlatformAccountsService, normalizeNeteaseMembership } = require('../desktop/platform-accounts.cjs');

test('QualityCatalog filters options strictly by entitlement tier across all 6 buckets', () => {
  // Huawei Music: 4 tiers (0=free, 1=VIP, 2=SVIP, 3=SuperDiamond)
  assert.deepEqual(qualityCatalog.qualityOptionsFor('hw', 0).map(o => o.value), ['128k']);
  assert.deepEqual(qualityCatalog.qualityOptionsFor('hw', 1).map(o => o.value), ['128k', '320k', 'flac', 'flac24bit']);
  assert.deepEqual(qualityCatalog.qualityOptionsFor('hw', 2).map(o => o.value), ['128k', '320k', 'flac', 'flac24bit']);
  assert.deepEqual(qualityCatalog.qualityOptionsFor('hw', 3).map(o => o.value), ['128k', '320k', 'flac', 'flac24bit', 'spatial', 'ultrahd']);
  // Non-SuperDiamond Huawei MUST NOT see ultrahd and MUST clamp ultrahd down to Hi-Res/128k
  assert.equal(qualityCatalog.clampQualityForTier('hw', 'ultrahd', 2), 'flac24bit');
  assert.equal(qualityCatalog.clampQualityForTier('hw', 'ultrahd', 1), 'flac24bit');
  assert.equal(qualityCatalog.clampQualityForTier('hw', 'ultrahd', 0), '128k');

  // QQ Music: 0=128k, 1=+320k/flac, 2=+flac24bit/master
  assert.deepEqual(qualityCatalog.qualityOptionsFor('tx', 0).map(o => o.value), ['128k']);
  assert.deepEqual(qualityCatalog.qualityOptionsFor('tx', 1).map(o => o.value), ['128k', '320k', 'flac']);
  assert.deepEqual(qualityCatalog.qualityOptionsFor('tx', 2).map(o => o.value), ['128k', '320k', 'flac', 'flac24bit', 'master']);

  // NetEase: 0=128k/320k, 1=+flac/flac24bit, 2=+jyeffect/sky/jymaster
  assert.deepEqual(qualityCatalog.qualityOptionsFor('wy', 0).map(o => o.value), ['128k', '320k']);
  assert.deepEqual(qualityCatalog.qualityOptionsFor('wy', 1).map(o => o.value), ['128k', '320k', 'flac', 'flac24bit']);
  assert.deepEqual(qualityCatalog.qualityOptionsFor('wy', 2).map(o => o.value), ['128k', '320k', 'flac', 'flac24bit', 'jyeffect', 'sky', 'jymaster']);

  // Kugou & Kuwo: 0=128k, 1=+320k/flac, 2=+flac24bit
  assert.deepEqual(qualityCatalog.qualityOptionsFor('kg', 1).map(o => o.value), ['128k', '320k', 'flac']);
  assert.deepEqual(qualityCatalog.qualityOptionsFor('kw', 1).map(o => o.value), ['128k', '320k', 'flac']);

  // Third-party LX: unrestricted at all tiers
  assert.deepEqual(qualityCatalog.qualityOptionsFor('lx', 0).map(o => o.value), ['128k', '320k', 'flac', 'flac24bit']);
});

test('QQ Music luxury green diamond (豪华绿钻) is regular VIP, not SVIP', () => {
  const res = normalizeQQVipPayload({
    req_0: {
      data: {
        uin: '123456',
        luxuryvip: 1,
        isluxuryvip: 1,
        vip: 1,
        svip: 0,
        vip_end_time: Math.floor(Date.now() / 1000) + 86400 * 30,
      },
    },
  }, { expectedUin: '123456' });
  assert.equal(res.isVip, true);
  assert.equal(res.isSvip, false);
});

test('inferActualQualityFromStream detects fake-FLAC MP3 downgrades and true lossless bitrates', () => {
  // Requested FLAC, server returned 128k MP3 (3.8MB for 240s => ~127kbps)
  assert.equal(
    qualityCatalog.inferActualQualityFromStream('lx', 'flac', 'https://cdn.example/track.mp3', 'audio/mpeg', 3_840_000, 240_000),
    '128k'
  );
  // Requested FLAC, server returned 320k MP3 (9.6MB for 240s => ~320kbps)
  assert.equal(
    qualityCatalog.inferActualQualityFromStream('tx', 'flac', 'https://cdn.example/M800abc.mp3', 'audio/mpeg', 9_600_000, 240_000),
    '320k'
  );
  // Requested ultrahd, server returned standard 16-bit FLAC (~850kbps -> downgraded to flac)
  assert.equal(
    qualityCatalog.inferActualQualityFromStream('hw', 'ultrahd', 'https://cdn.example/song.flac', 'audio/flac', 25_500_000, 240_000),
    'flac'
  );
  // Requested ultrahd, server returned true Hi-Res/UltraHD FLAC (~2100kbps -> kept as ultrahd)
  assert.equal(
    qualityCatalog.inferActualQualityFromStream('hw', 'ultrahd', 'https://cdn.example/song.flac', 'audio/flac', 63_000_000, 240_000),
    'ultrahd'
  );
});

test('lxmine-track qualityOf handles case-insensitive tokens and platform high-tier aliases', () => {
  assert.equal(qualityOf('FLAC'), 'flac');
  assert.equal(qualityOf('ULTRAHD'), 'flac24bit');
  assert.equal(qualityOf('jymaster'), 'flac24bit');
  assert.equal(qualityOf('master'), 'flac24bit');
  assert.equal(qualityOf('exhigh'), '320k');
  assert.equal(qualityOf('HQ'), '320k');
});

test('NetEase static vipCode with expireTime=0 does NOT grant VIP or SVIP', () => {
  const free = normalizeNeteaseMembership(
    { vipType: 0 },
    { vipType: 0 },
    {
      data: {
        associator: { vipCode: 100, expireTime: 0 },
        redplus: { vipCode: 300, expireTime: 0 },
        musicPackage: { vipCode: 200, expireTime: 0 },
        redVipLevel: 0,
      },
    },
  );
  assert.equal(free.isVip, false);
  assert.equal(free.isSvip, false);

  const future = Date.now() + 86400_000 * 30;
  const vip = normalizeNeteaseMembership(
    { vipType: 11 },
    { vipType: 11 },
    {
      data: {
        associator: { vipCode: 100, expireTime: future },
        redplus: { vipCode: 300, expireTime: 0 },
        redVipLevel: 3,
      },
    },
  );
  assert.equal(vip.isVip, true);
  assert.equal(vip.isSvip, false);

  const svip = normalizeNeteaseMembership(
    { vipType: 11 },
    { vipType: 11 },
    {
      data: {
        associator: { vipCode: 100, expireTime: future },
        redplus: { vipCode: 300, expireTime: future },
        redVipLevel: 7,
      },
    },
  );
  assert.equal(svip.isVip, true);
  assert.equal(svip.isSvip, true);
});

test('all four other account snapshots suppress expired and unverified VIP badges', () => {
  const svc = new PlatformAccountsService();
  for (const provider of ['tx','kg','kw','wy']) {
    const rec = svc.state.accounts[provider];
    Object.assign(rec, { loggedIn: true, playbackReady: true, membershipVerified: true, isVip: true, isSvip: true, expiresAt: Date.now() - 10 });
    assert.equal(svc.getStatus().accounts[provider].isVip, false);
    rec.expiresAt = Date.now() + 60000;
    rec.membershipVerified = false;
    assert.equal(svc.getStatus().accounts[provider].isSvip, false);
    rec.membershipVerified = true;
    assert.equal(svc.getStatus().accounts[provider].isSvip, true);
  }
});

test('Huawei spatial audio validates the active output and enforces exclusive FX', async () => {
  const src = fs.readFileSync(path.join(__dirname, '../public/lxmine/app.js'), 'utf8');
  const section = src.slice(src.indexOf('  function huaweiSpatialOutput('), src.indexOf('  function setDeckSource('));
  const fx = src.slice(src.indexOf('  function applyAudioFx('), src.indexOf('    const earActive =', src.indexOf('  function applyAudioFx(')));
  const S = { audioFx: {spatialMode:'hrtf'}, qualityPrefs: {hw:'flac24bit',tx:'320k'} };
  const outputs = [{deviceId:'default',kind:'audiooutput',label:'Speakers'}, {deviceId:'bt',kind:'audiooutput',label:'HUAWEI FreeBuds Pro 4'}];
  const ctx = {S, window:{}, navigator:{mediaDevices:{enumerateDevices:async()=>outputs}}, audio:{}, hwSpatialGeneration:0,
    getRawQualityPrefs:()=>({...S.qualityPrefs}), normalizeQualityBucket:b=>b, activeQualityBucket:()=> 'hw',
    entitlementTierForBucket:()=>3, clampQualityForTier:qualityCatalog.clampQualityForTier, qualityLabelFor:qualityCatalog.qualityLabelFor,
    QUALITY_BUCKET_LABELS:{hw:'华为音乐'}, saveStore(){}, notify(){} };
  require('node:vm').runInNewContext(section + fx + '}', ctx);
  assert.equal(ctx.huaweiSpatialOutput(outputs, 'bt'), true);
  for (const label of ['', 'FreeBuds 5i', 'HUAWEI FreeBuds Pro 4 Hands-Free', 'Speakers']) {
    outputs[0].label = label;
    await ctx.switchQuality('spatial', '', 'hw');
    assert.equal(S.qualityPrefs.hw, 'flac24bit');
    assert.equal(S.audioFx.spatialMode, 'hrtf');
  }
  outputs[0].label = '默认 - 耳机 (HUAWEI FreeClip 2)';
  await ctx.switchQuality('spatial', '', 'hw');
  assert.equal(S.qualityPrefs.hw, 'spatial');
  assert.equal(S.audioFx.spatialMode, 'off');
  ctx.applyAudioFx({spatialMode:'system'});
  assert.equal(S.qualityPrefs.hw, 'flac');
  assert.equal(S.qualityPrefs.tx, '320k');
  await ctx.switchQuality('spatial', '', 'hw');
  outputs[0].label = 'Speakers';
  await ctx.recheckHuaweiSpatial();
  assert.equal(S.qualityPrefs.hw, 'flac');
});

