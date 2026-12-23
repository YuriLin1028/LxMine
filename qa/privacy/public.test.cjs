'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '../..');
const android = 'apps/android/app/src/main/java/com/lxlia/player/lx/HuaweiMusicService.kt';
const harmony = 'apps/harmony/entry/src/main/ets/services/HuaweiMusicService.ets';
const desktop = 'apps/desktop/desktop/huawei-music.cjs';

test('Public account adapter stays offline and does not accept credentials', async () => {
  const { HuaweiMusicService } = require(path.join(root, desktop));
  const adapter = new HuaweiMusicService();
  const status = await adapter.saveConfig({ mergeFavorites: true, loggedIn: true, password: 'fixture' });
  assert.equal(status.loggedIn, false);
  assert.equal(status.config.mergeFavorites, true);
  assert.equal(status.config.password, undefined);
  assert.equal(adapter.startBrowserLogin, undefined);
  assert.equal(adapter.isVipEntitled(), false);
  assert.equal(await adapter.resolvePlaybackUrl(), null);
  assert.deepEqual((await adapter.search()).items, []);
  await assert.rejects(adapter.syncLibrary(), /未安装/);
  await assert.rejects(adapter.refreshMembership(), /未安装/);
});

test('Public provider files contain no account transport or storage implementation', () => {
  for (const file of [android, harmony, desktop]) {
    const source = fs.readFileSync(path.join(root, file), 'utf8');
    assert.match(source, /未安装华为音乐接入模块/);
    assert.doesNotMatch(source, /https?:\/\/|fetch\(|\bhttp\.|HttpURLConnection|KeyStore|cryptoFramework|require\(|\bWebView\b|readSavedCredential|savePasswordCredential/i);
  }
  assert.equal(fs.existsSync(path.join(root, 'apps/desktop/shared/huawei-music-catalog.cjs')), false);
});


test('Apple public login excludes the offline provider from navigation and persistent storage', () => {
  const source = fs.readFileSync(path.join(root, 'apps/apple/Sources/Accounts.swift'), 'utf8');
  assert.match(source, /未安装华为音乐接入模块/);
  for (const property of ['officialPage', 'webPartition']) {
    const implementation = source.split('var ' + property + ':')[1].split('\n    }')[0];
    assert.match(implementation, /case \.lm, \.hw: return nil/);
  }
  assert.doesNotMatch(source, /https?:\/\/[^/\s"]*huawei|hms:\/\//i);
});
