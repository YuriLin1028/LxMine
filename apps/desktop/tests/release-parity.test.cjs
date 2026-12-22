'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { readFlacInfo, inferActualQualityFromStream } = require('../shared/quality-catalog.cjs');
const { PlatformAccountsService } = require('../desktop/platform-accounts.cjs');
const read = f => fs.readFileSync(path.join(__dirname, f), 'utf8');
const app = read('../public/lxmine/app.js');
function section(start, end) {
  const from = app.indexOf(start);
  const to = app.indexOf(end, from + 1);
  assert.ok(from >= 0 && to > from);
  return app.slice(from, to);
}

test('FLAC STREAMINFO reads all 36 sample-count bits, including low-bitrate audio', () => {
  const header = Buffer.alloc(42);
  header.write('fLaC');
  header[7] = 34;
  const count = 96000n * 50000n;
  header.writeBigUInt64BE((96000n << 44n) | (1n << 41n) | (23n << 36n) | count, 18);
  assert.deepEqual(readFlacInfo(header), { sampleRate: 96000, bits: 24, durationMs: 50000000 });
  assert.equal(readFlacInfo(header.subarray(0, 41)), null);
  header[7] = 0;
  assert.equal(readFlacInfo(header), null);
  assert.equal(inferActualQualityFromStream('tx', '320k', 'track', '', 63000000, 240000), '320k');
});

test('listen time is actual elapsed time; one report per track, with shorter natural endings only', () => {
  const sent = [];
  const ctx = { S: { accountsStatus: { settings: { scrobbleEnabled: true } } },
    listenTrackScrobbled: false, listenTrackAccumMs: 0,
    window: { lxMusic: { accountsReportPlayback: async data => sent.push(data) } } };
  vm.runInNewContext(section('function reportListenTime(', 'function flushListenHabit('), ctx);
  const song = { id: 1, source: 'wy' };
  const tick = (ms, ended) => { ctx.listenTrackAccumMs = ms; ctx.reportListenTime(song, 240000, ended); };
  tick(14999, true); tick(29999, false);
  assert.equal(sent.length, 0);
  tick(30000, false); tick(91000, false); tick(150000, true);
  assert.deepEqual(sent.map(p => p.playedMs), [30000]);
  ctx.listenTrackScrobbled = false;
  tick(17500, true);
  assert.equal(sent[1].playedMs, 17500);
  ctx.listenTrackScrobbled = false;
  ctx.S.accountsStatus.settings.scrobbleEnabled = false;
  tick(32000, false);
  assert.equal(sent.length, 2);
});

test('a merged track cannot report to a different service through its alternates', async () => {
  const service = { state: { settings: { scrobbleEnabled: true },
    accounts: new Proxy({}, { get() { throw Error('unexpected alternate account lookup'); } }) } };
  const result = await PlatformAccountsService.prototype.reportPlayback.call(service,
    { source: 'hw', altSongs: [{ source: 'wy', id: 42 }] }, 35000, 120000);
  assert.equal(result.skipped, true);
});

test('single, batch and clear operations remove only selected history and persist each change', () => {
  const saved = [];
  const ctx = { S: { searchHistory: ['甲','乙','丙','丁'] }, searchHistorySelected: new Set(['乙','丁']),
    searchHistoryManage: true, saveStore() { saved.push([...ctx.S.searchHistory]); }, renderSearchLanding() {} };
  vm.runInNewContext(section('function removeSearchHistory(', 'function renderSearchLanding('), ctx);
  ctx.removeSearchHistory(['甲']);
  ctx.removeSearchHistory([...ctx.searchHistorySelected]);
  ctx.removeSearchHistory(['丙']);
  assert.deepEqual(saved, [['乙','丙','丁'],['丙'],[]]);
  assert.equal(ctx.searchHistorySelected.size, 0);
  assert.equal(ctx.searchHistoryManage, false);
});

test('the developer page and song matching runtime are aligned on three platforms', () => {
  const android = read('../../android/app/src/main/java/com/lxlia/player/ui/SettingsPage.kt');
  const harmony = read('../../harmony/entry/src/main/ets/components/AlignedSettings.ets');
  const description = app.match(/info\('LxMine', '(LxMine 是一款跨设备音乐播放器[^']+)'\)/)?.[1];
  assert.ok(description && description.split('\\n\\n').length === 3);
  for (const code of [android, harmony, app]) {
    assert.doesNotMatch(code, /https:\/\/github\.com\/YuriLin1028['"]/);
    for (const field of [description,'GitHub 项目地址','软件介绍与开发者信息','https://github.com/YuriLin1028/LxMine','569560804','@咩霸01','mieba01']) {
      assert.ok(code.includes(field), field);
    }
  }
  for (const name of ['lx-playlists','lx-song-assets']) {
    const expected = read('../shared/' + name + '.cjs');
    assert.equal(read('../../android/app/src/main/assets/lx-runtime/' + name + '.js'), expected);
    assert.equal(read('../../harmony/entry/src/main/resources/rawfile/lx-runtime/' + name + '.js'), expected);
  }
});

test('resume a previously played radio track without bypassing artist exclusions', async () => {
  const calls = [];
  const current = { id: '1', singer: '甲' };
  const ctx = { S: { roamLastSong: current, roamLastPositionMs: 5100, blockedArtists: ['乙'] },
    syncRoamUi() {}, ensureRoamPool() {}, splitArtists: name => [name], normArtistToken: name => name,
    playSong: async (song, list, opts) => calls.push([song.id, opts.startMs]),
    advanceRoam: async () => calls.push('next') };
  vm.runInNewContext(section('function blockedArtistNormSet(', 'function dislikedSongsCount(') +
    section('async function startRoamMode(', 'function renderRoam('), ctx);
  await ctx.startRoamMode(false);
  ctx.S.roamMode = false;
  ctx.S.blockedArtists = ['甲'];
  await ctx.startRoamMode(false);
  assert.deepEqual(calls, [['1', 5100], 'next']);
  assert.equal(ctx.S.roamLastSong, null);
});

test('batch favorites refresh once, deduplicate, and preserve existing songs', async () => {
  const calls = [];
  const ctx = { S: { favorites: [{ id: 'old' }], currentView: { name: 'playlist', kind: 'favorites' } },
    identity: song => song.id, saveStore: () => calls.push('save'), syncAllLikeStates: () => calls.push('icons'),
    persistFavoritesToLibrary: async () => calls.push('persist'), renderPlaylist: () => calls.push('render'), notify() {} };
  const start = app.indexOf('async function executeBatchCollect(');
  const end = app.indexOf('\n  }', start);
  vm.runInNewContext(app.slice(start, end + 4), ctx);
  await ctx.executeBatchCollect([{ id: 'new' }, { id: 'new' }, { id: 'old' }], { type: 'favorites' });
  assert.deepEqual(Array.from(ctx.S.currentView.tracks, song => song.id), ['new','old']);
  assert.deepEqual(calls, ['save','icons','persist','render']);
});

test('dislike filters a recommendation playlist and refreshes its actual view', () => {
  let refreshes = 0;
  const ctx = { S: { currentView: { name: 'playlist', id: 'daily-30', tracks: [{id:'1'},{id:'2'}] },
    dislikedKeys: ['1'] }, blockedArtistNormSet: () => new Set(),
    isSongHidden: (song, ids) => ids.has(song.id), renderCurrent: () => refreshes++ };
  vm.runInNewContext(section('function purgeHiddenFromFeedsAndRecent(', 'function dislikeSong('), ctx);
  ctx.purgeHiddenFromFeedsAndRecent();
  assert.equal(ctx.S.currentView.count, 1);
  assert.equal(ctx.S.currentView.tracks[0].id, '2');
  assert.equal(refreshes, 1);
});
