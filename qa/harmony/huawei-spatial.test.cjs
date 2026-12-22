const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('../../packages/folia-stage/node_modules/typescript');
const root = path.resolve(__dirname, '../../apps/harmony/entry/src/main/ets');
function extract(file, from, to) {
  const src = fs.readFileSync(path.join(root, file + '.ets'), 'utf8');
  const start = src.indexOf(from), stop = src.indexOf(to, start);
  assert.ok(start >= 0 && stop > start);
  return src.slice(start, stop);
}
const methods = extract('pages/Index', '  private setPlaybackFx(', '  private uniqueDislikedCount(');
const route = extract('services/PlayerService', '  canUseHuaweiSpatial(', '  onSpatialAudioChange(');
function setup() {
  let devices = [{ deviceType: 8, displayName: 'HUAWEI FreeBuds Pro 4' }];
  const ctx = {
    normalizeQualityBucket: b => b, normalizeQualityPrefsMap: prefs => ({...prefs}),
    qualityBucketLabel: () => '华为音乐', qualityLabelForBucket: (_, q) => q,
    clampQualityForTier: (_, q, tier) => tier === 3 ? q : '128k',
    defaultAudioFxConfig: () => ({ preset:'off', spatial:false, spatialMode:'system', reverb:'none' }),
    audio: { DeviceType: { BLUETOOTH_A2DP:8 },
      getAudioManager: () => ({getRoutingManager: () => ({ getPreferredOutputDeviceForRendererInfoSync: () => devices })}) },
  };
  vm.runInNewContext(ts.transpile('class Player {' + route + '} class Page {' + methods +
    '} this.page = new Page(); this.page.player = new Player();', {target:ts.ScriptTarget.ES2022}),ctx);
  const page = ctx.page;
  Object.assign(page, {
    hwQualityReset:0, qualityPrefs: {hw:'flac24bit',tx:'320k'}, audioFx: {preset:'rock',spatialMode:'system',spatial:true,customBands:[1,2,3,4,5]},
    save(){}, scheduleSave(){}, notify(m){this.message=m;}, entitlementTierForBucket:()=>3, activeQualityBucket:()=> 'hw',
  });
  Object.assign(page.player, { isSystemSpatialAudioActive:()=>true, setAudioEffect(v){this.fx=v;} });
  return {page, setDevices: d => { devices = d; }};
}

test('Huawei spatial rejects speakers, unsupported or hidden endpoints and disabled system rendering without changing preferences', () => {
  const {page:p,setDevices} = setup();
  for (const dev of [[], [{deviceType:2,displayName:'FreeBuds Pro 4'}], [{deviceType:8,displayName:'FreeBuds 5i'}], [{deviceType:8,displayName:''}]]) {
    setDevices(dev);
    p.applyQuality('spatial',true,'hw');
    assert.match(p.message,/指定耳机/);
    assert.equal(p.qualityPrefs.hw,'flac24bit');
    assert.equal(p.audioFx.preset,'rock');
  }
  assert.equal(p.hwQualityReset,4);
  setDevices([{deviceType:8,displayName:'FreeClip 2'}]);
  p.player.isSystemSpatialAudioActive=()=>false;
  p.applyQuality('spatial',true,'hw');
  assert.equal(p.qualityPrefs.hw,'flac24bit');
});

test('Huawei and LxMine spatial are mutually exclusive on selection and route changes', () => {
  const {page:p,setDevices} = setup();
  p.applyQuality('spatial',true,'hw');
  assert.equal(p.qualityPrefs.hw,'spatial');
  assert.equal(p.player.fx.spatialMode,'off');
  assert.equal(p.player.fx.spatial,false);
  assert.equal(p.player.fx.preset,'off');
  assert.deepEqual(p.audioFx.customBands,[1,2,3,4,5]);
  p.setPlaybackFx({...p.audioFx,spatialMode:'system'});
  assert.equal(p.qualityPrefs.hw,'flac');
  assert.equal(p.qualityPrefs.tx,'320k');
  assert.equal(p.player.fx.spatialMode,'system');
  p.applyQuality('spatial',true,'hw');
  setDevices([]);
  p.checkSpatialRoute();
  assert.equal(p.qualityPrefs.hw,'flac');
  assert.equal(p.player.fx.spatialMode,'off');
});

