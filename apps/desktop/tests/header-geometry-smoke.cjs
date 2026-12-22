// Run separately from the exclusive material gate with node tests/header-geometry-smoke.cjs.
const { _electron } = require('playwright');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const os = require('node:os');
const path = require('node:path');

async function main() {
  const root = path.resolve(__dirname, '..');
  const profile = await fs.mkdtemp(path.join(os.tmpdir(), 'lxmine-header-'));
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
    // Use the real Electron layout. Temporarily expose the other overlay headers
    // in the same frame without triggering remote comments, search or music playback.
    await page.addStyleTag({ content: '*, *::before, *::after { animation: none !important; transition: none !important; }' });
    await page.evaluate(() => {
      const s = __lxmine.S;
      s.appearance = 'dark';
      s.roamMode = true;
      s.current = { name: '本机检查', singer: '本地', id: 'local-test', source: 'local', durationMs: 60000 };
      __lxmine.setTab('roam');
    });
    await page.locator('[title*="iPod"]').first().click();
    await page.locator('.roam-ipod-overlay.open').waitFor();
    await page.evaluate(() => __lxmine.setTab('library'));
    await page.locator('#header-actions button').first().waitFor();
    // Tab changes close the overlay. Keep its original display state for actual hit testing.
    await page.evaluate(() => {
      const el = document.querySelector('.roam-ipod-overlay');
      el.classList.remove('hidden');
      el.classList.add('open');
    });
    const session = await page.context().newCDPSession(page);
    for (const [width, height, title] of [[1920, 1080, 34], [1480, 900, 34], [1050, 740, 34], [760, 560, 48], [440, 790, 34], [360, 340, 50]]) {
      await session.send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: width === 1920 ? 1.5 : 1, mobile: false });
      await page.waitForTimeout(700);
      const report = await page.evaluate(title => {
        document.documentElement.style.setProperty('--win-overlay-height', title + 'px');
        const query = selector => document.querySelector(selector);
        const rect = el => {
          const box = el.getBoundingClientRect();
          return [box.x, box.y, box.width, box.height].map(Math.round);
        };
        const ipod = query('.roam-ipod-overlay');
        ipod.classList.remove('hidden');
        ipod.classList.add('open');
        const [back,lock] = ipod.querySelectorAll('.roam-ipod-topbar button');
        const hit = [back,lock].every(btn => {
          const [x,y,w,h] = rect(btn);
          return document.elementFromPoint(x+w/2,y+h/2)?.closest('button') === btn;
        });
        const buttons = { ipod: rect(back), lock: rect(lock) };
        const top = rect(query('.roam-ipod-chassis'))[1];
        const actions = Array.from(document.querySelectorAll('#header-actions button'),rect);
        const header = query('#back-btn');
        const original = header.className;
        header.classList.remove('back-off', 'hidden');
        buttons.main = rect(header);
        header.className = original;
        for (const name of ['search', 'comments', 'detail']) {
          const overlay = query('#'+name+'-overlay');
          const saved = overlay.className;
          overlay.classList.remove('hidden');
          buttons[name] = rect(query('#'+name+'-back'));
          if (name === 'detail') buttons.immersive = rect(query('#immersive-btn'));
          overlay.className = saved;
        }
        return { width: innerWidth, height: innerHeight, phone: document.body.classList.contains('phone-layout'),
          title: rect(query('#window-drag'))[3], buttons, actions, hit, top };
      }, title);
      console.log(JSON.stringify(report));
      if (width === 1920 && process.env.LXMINE_HEADER_PREVIEW) {
        await page.screenshot({ path: process.env.LXMINE_HEADER_PREVIEW, scale: 'css', style: '.handoff-island, .handoff-island-scrim { visibility: hidden !important; }' });
      }
      const edge = report.phone ? 20 : report.width <= 1120 ? 26 : 40;
      const y = Math.max(38, title + 4);
      assert.equal(report.width, width);
      assert.equal(report.height, height);
      assert.equal(report.title, title);
      assert.equal(report.hit, true);
      assert.ok(report.top >= y + 42);
      for (const [key, value] of Object.entries(report.buttons)) {
        const x = ['lock','immersive'].includes(key) ? report.width - edge - 42 : edge;
        assert.deepEqual(value, [x, y, 42, 42], key);
      }
      assert.ok(report.actions.length >= 5);
      assert.equal(report.actions.at(-1)[0], report.width - edge - 42);
      for (const action of report.actions) assert.deepEqual(action.slice(1), [y,42,42]);
    }
    console.log('Header alignment PASS');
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
