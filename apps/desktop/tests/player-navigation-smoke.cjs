// Run separately from the exclusive material gate with node tests/player-navigation-smoke.cjs.
const { _electron } = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');

async function main() {
  const root = path.resolve(__dirname, '..');
  const profile = await fs.mkdtemp(path.join(os.tmpdir(), 'lxmine-navigation-'));
  const env = {
    ...process.env,
    MINERADIO_STARTUP_QA_HIDDEN: '1',
    MINERADIO_STARTUP_QA_USER_DATA: profile,
    MINERADIO_NO_DESKTOP_SHORTCUT: '1',
    MINERADIO_DISABLE_SYSTEM_MEMORY_PURGE: '1',
  };
  delete env.ELECTRON_RUN_AS_NODE;
  let app;
  try {
    app = await _electron.launch({
      executablePath: require('electron'),
      args: [root, '--disable-features=CalculateNativeWinOcclusion', '--force-device-scale-factor=1'],
      env,
    });
    assert.equal(await app.evaluate(({ app }) => app.getPath('userData')), profile);
    const page = await app.firstWindow();
    page.setDefaultTimeout(12000);
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    await app.evaluate(({ BrowserWindow }) => {
      const win = BrowserWindow.getAllWindows()[0];
      win.setSize(1050, 740);
      win.setOpacity(0);
      win.webContents.setBackgroundThrottling(false);
      win.showInactive();
    });
    async function ready() {
      await page.waitForFunction(() => window.__lxmine && document.getElementById('dock-copy'));
      await page.evaluate(() => {
        document.getElementById('splash')?.remove();
        __lxmine.S.styleName = 'off';
      });
    }
    await ready();
    await page.evaluate(() => __lxmine.setTab('settings'));
    const about = page.getByText('软件介绍与开发者信息', { exact: true });
    await about.click();
    await page.getByText('https://github.com/YuriLin1028/LxMine', { exact: true }).waitFor();
    const description = page.locator('#view small').filter({ hasText: '跨设备音乐播放器' });
    const intro = await description.innerText();
    assert.match(intro, /同一个曲库/);
    assert.match(intro, /录音室版和现场版/);
    assert.match(intro, /同一局域网/);
    assert.equal(await description.evaluate(el => el.scrollHeight <= el.clientHeight + 1), true);
    assert.match(await page.locator('#view').innerText(), /569560804/);
    await page.locator('#back-btn').click();
    await about.waitFor();
    console.log('Developer navigation PASS');

    await page.evaluate(() => {
      __lxmine.S.searchHistory = ['短词', '单删', '批量甲', '批量乙'];
      __lxmine.openSearch();
    });
    const history = page.locator('#search-results .history-block').first();
    await history.getByText('管理', { exact: true }).click();
    await history.locator('[aria-label="删除搜索记录：单删"]').click();
    await history.getByText('批量甲', { exact: true }).click();
    await history.getByText('批量乙', { exact: true }).click();
    await history.getByText('删除所选（2）', { exact: true }).click();
    assert.deepEqual(await page.evaluate(() => __lxmine.S.searchHistory), ['短词']);
    await page.reload();
    await ready();
    assert.deepEqual(await page.evaluate(() => __lxmine.S.searchHistory), ['短词']);
    await page.evaluate(() => __lxmine.openSearch());
    await history.getByText('管理', { exact: true }).click();
    await history.getByText('清空', { exact: true }).click();
    await page.reload();
    await ready();
    assert.deepEqual(await page.evaluate(() => __lxmine.S.searchHistory), []);
    console.log('Search history single / batch / clear / reload PASS');

    await page.evaluate(() => {
      const state = __lxmine.S;
      state.roamMode = true;
      state.volume = 0.6;
      state.duration = 60000;
      state.position = 0;
      state.current = { name: '本机检查', singer: '本地', id: 'local-test', source: 'local', durationMs: 60000 };
      __lxmine.setTab('roam', { silentRoam: true });
    });
    const actions = page.locator('.roam-icon-btn.glass');
    await actions.first().waitFor();
    await page.waitForTimeout(500);
    const icons = await actions.evaluateAll(nodes => nodes.map(n => [n.title, ...Array.from(n.children, c => c.tagName)]));
    assert.equal(icons.filter(parts => parts.includes('svg')).length, 4, JSON.stringify(icons));
    assert.equal(await actions.evaluateAll(nodes => nodes.filter(n => n.hasAttribute('data-like-key')).length), 1);
    for (const action of await actions.all()) {
      const centers = () => action.evaluate(btn => {
        const x = el => { const rect = el.getBoundingClientRect(); return rect.left + rect.width / 2; };
        return [x(btn), x(btn.querySelector('svg')), x(btn.querySelector('.glass-surface'))];
      });
      const initial = await centers();
      const bounds = await action.boundingBox();
      await page.mouse.move(initial[0], bounds.y + bounds.height / 2);
      await page.mouse.down();
      try {
        await page.mouse.move(initial[0] + 80, bounds.y - 30, { steps: 5 });
        await page.waitForTimeout(250);
        const shifts = (await centers()).map((x, i) => x - initial[i]);
        assert.ok(shifts[0] > 1 && shifts.every(dx => Math.abs(dx - shifts[0]) < 0.5),
          'Roam button, icon and glass must move together: ' + shifts.join(', '));
      } finally {
        await page.mouse.up();
      }
    }
    console.log('Roam glass buttons / icon drag PASS');
    await page.locator('[title*="iPod"]').first().click();
    const lock = page.locator('.roam-ipod-lock-btn');
    const wheel = page.locator('.roam-ipod-wheel');
    const label = page.locator('.roam-ipod-status-left');
    const slider = page.locator('.roam-ipod-slider');
    await page.waitForTimeout(500);
    const box = await wheel.boundingBox();
    const turn = async direction => {
      const point = i => {
        const theta = (175 + direction * i * 10) * Math.PI / 180;
        return [box.x + box.width * (.5 + .34 * Math.cos(theta)), box.y + box.height * (.5 + .34 * Math.sin(theta))];
      };
      await page.mouse.move(...point(0));
      await page.mouse.down();
      for (let i = 1; i <= 8; i++) await page.mouse.move(...point(i));
      await page.mouse.up();
    };
    await turn(1);
    const volume = await page.evaluate(() => __lxmine.S.volume);
    assert.ok(volume > .65 && volume < .78, 'clockwise volume ' + volume);
    await turn(-1);
    assert.ok(Math.abs(await page.evaluate(() => __lxmine.S.volume) - .6) < .03);
    const center = page.locator('.roam-ipod-center');
    await center.hover();
    await page.mouse.down();
    await page.waitForTimeout(570);
    await page.mouse.up();
    assert.match(await label.innerText(), /进度/);
    assert.equal(await page.evaluate(() => __lxmine.S.playing), false);
    await turn(1);
    assert.ok(await page.evaluate(() => __lxmine.S.position >= 10000 && __lxmine.S.position <= 16000));
    const rect = await slider.boundingBox();
    await page.mouse.click(rect.x + rect.width * .5, rect.y + rect.height / 2);
    assert.ok(await page.evaluate(() => Math.abs(__lxmine.S.position - 30000) < 1500));
    await page.mouse.move(rect.x + rect.width / 2, rect.y + rect.height / 2);
    await page.mouse.down();
    await page.mouse.move(rect.x + rect.width * .75, rect.y + rect.height / 2, { steps: 8 });
    await page.mouse.up();
    assert.ok(await page.evaluate(() => Math.abs(__lxmine.S.position - 45000) < 2000));
    await wheel.focus();
    await page.keyboard.press('ArrowLeft');
    assert.ok(await page.evaluate(() => Math.abs(__lxmine.S.position - 43000) < 2000));
    await label.click();
    assert.match(await label.innerText(), /切歌/);
    await label.click();
    assert.match(await label.innerText(), /音量/);
    await wheel.hover();
    const level = await page.evaluate(() => __lxmine.S.volume);
    await page.mouse.wheel(0, -100);
    await page.waitForFunction(previous => __lxmine.S.volume > previous, level);
    console.log('iPod dial direction / wrap / hold / tap and drag / mode / keyboard / scroll PASS');
    await lock.click();
    assert.equal(await page.evaluate(() => __lxmine.S.roamIpodLocked), true);
    const beforeLock = await page.evaluate(() => __lxmine.S.volume);
    await turn(1);
    assert.equal(await page.evaluate(() => __lxmine.S.volume), beforeLock);
    assert.equal(await slider.isDisabled(), true);
    await page.keyboard.press('Escape');
    assert.equal(await page.evaluate(() => __lxmine.S.roamIpodMode), true);
    await lock.click();
    await page.locator('.roam-ipod-topbar .icon-btn').first().click();
    await page.waitForFunction(() => !__lxmine.S.roamIpodMode);
    console.log('iPod lock / unlock / back PASS');
    assert.deepEqual(errors, []);
  } finally {
    await app?.close();
    await fs.rm(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 });
  }
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
