import {
  releaseApi,
  detectPlatform,
  platforms,
  normalizeRelease,
  selectAsset,
  releaseForPlatform,
  makeDownloadUrl,
  formatSize,
} from './releases.js?release=143c';

const el = (id) => document.getElementById(id);

const releases = [];
let currentRelease = null;
const devicePlatform = detectPlatform(navigator);
let currentPlatform = linkedPlatform() || devicePlatform;
let currentVariant = 'setup';
let currentSource = 'gh-proxy';

function linkedPlatform() {
  const key = location.hash.slice(1);
  return Object.hasOwn(platforms, key) && platforms[key].appleFile ? key : null;
}

function updateHeroCta(apple, pending) {
  const label = el('hero-download-label');
  const appleTab = apple ? currentPlatform : platforms[devicePlatform].appleFile ? devicePlatform : 'ios';
  const tag = currentRelease?.tag || el('release-tag').textContent;
  const target = apple ? '#' + currentPlatform : '#download';
  el('apple-nav').href = '#' + appleTab;
  el('hero-download').href = target;
  el('topbar-cta').href = target;
  el('topbar-cta').textContent = pending ? '查看苹果端' : '获取 ' + tag;
  el('hero-version').textContent = tag;
  el('hero-edition').textContent = '当前公开版';
  if (apple) {
    const name = { macos: 'Mac', ios: 'iPhone', ipados: 'iPad' }[currentPlatform];
    label.textContent = pending ? '查看 ' + name + ' 版说明' : '下载 ' + name + ' 版';
    if (pending) {
      el('hero-version').textContent = name;
      el('hero-edition').textContent = el('apple-status').textContent;
    }
  } else if (currentPlatform === 'android') label.textContent = '下载 Android 版';
  else if (currentPlatform === 'harmony') label.textContent = '获取 HarmonyOS 版';
  else label.textContent = '下载 Windows 版';
}

function renderDownloadConsole() {
  currentRelease = releaseForPlatform(releases, currentPlatform, currentVariant);
  applyReleaseHeader();
  const meta = platforms[currentPlatform] || platforms.windows;
  el('platform-name').textContent = meta.name;
  el('platform-req').textContent = meta.requirements;
  el('platform-note').textContent = meta.note;

  document.querySelectorAll('.platform-tab').forEach((btn) => {
    const active = btn.dataset.platform === currentPlatform;
    btn.classList.toggle('is-active', active);
    btn.setAttribute('aria-selected', String(active));
    btn.tabIndex = active ? 0 : -1;
  });

  const variantsEl = el('windows-variants');
  variantsEl.classList.toggle('is-hidden', currentPlatform !== 'windows');
  document.querySelectorAll('.variant-chip').forEach((btn) => {
    btn.classList.toggle('is-active', btn.dataset.variant === currentVariant);
  });

  document.querySelectorAll('.mirror-pill').forEach((btn) => {
    const active = btn.dataset.source === currentSource;
    btn.classList.toggle('is-active', active);
    btn.setAttribute('aria-checked', String(active));
  });

  const asset = currentRelease && selectAsset(currentRelease, currentPlatform, currentVariant);
  const apple = Boolean(meta.appleFile);
  const pending = apple && !asset;
  const guide = meta.appleFile === 'iOS.ipa';
  el('harmony-invite-card').hidden = apple;
  el('apple-info').hidden = !apple;
  el('release-facts').hidden = pending;
  el('ipa-guide').hidden = !guide;
  el('apple-status').hidden = !pending;
  if (apple) {
    el('apple-feature').textContent = guide ? '从 iPhone 换到 iPad' : '把歌词留在桌面';
    el('apple-description').textContent = guide
      ? '在同一局域网内配对设备，选择正在播放的设备，即可从上次的进度继续听。'
      : '收起窗口后，从菜单栏控制播放。在桌面上查看滚动歌词，切换应用也能跟上进度。';
    const firstVersion = !currentRelease || /^v1\.4\.[012]$/.test(currentRelease.tag);
    el('apple-status').textContent = firstVersion ? '1.4.3 准备中' : '暂未开放下载';
    if (pending && !guide) el('platform-note').textContent = 'Mac 安装包发布后，可在这里下载并核对 SHA-256 校验值。';
  }
  updateHeroCta(apple, pending);
  const btn = el('download-button');
  const btnLabel = el('download-button-label');
  const sizeEl = el('asset-size');
  const nameEl = el('asset-name');
  const digestEl = el('asset-digest');

  const available = Boolean(asset);
  el('mirror-group').hidden = !available;
  el('checksum-box').hidden = !available;
  el('release-page-link').removeAttribute('href');
  btn.hidden = !available && (apple || !currentRelease);
  sizeEl.hidden = !available;
  if (asset) {
    el('release-page-link').href = currentRelease.url;
    btn.href = makeDownloadUrl(asset, currentSource);
    const actionLabel = currentPlatform === 'windows' && currentVariant === 'portable'
      ? '下载 Windows 便携版'
      : meta.action;
    btnLabel.textContent = actionLabel;
    sizeEl.textContent = formatSize(asset.size);
    nameEl.textContent = asset.name;
    digestEl.textContent = asset.digest || '未提供校验值';
  } else {
    if (btn.hidden) btn.removeAttribute('href');
    else btn.href = currentRelease.url;
    btnLabel.textContent = btn.hidden ? '' : '前往 GitHub Releases';
    sizeEl.textContent = '—';
    nameEl.textContent = '—';
    digestEl.textContent = '—';
  }
}

async function loadInvite() {
  try {
    const res = await fetch('./store-release.json', { cache: 'no-cache' });
    if (res.ok) {
      const storeData = await res.json();
      if (storeData && typeof storeData.invite_url === 'string' && (storeData.invite_url.startsWith('https://appgallery.huawei.com/apptest/') || storeData.invite_url.startsWith('https://appgallery.huawei.com/link/invite-test-wap'))) {
        const inviteBtn = el('harmony-invite');
        if (inviteBtn) inviteBtn.href = storeData.invite_url;
      }
    }
  } catch (_) {}
}

async function loadSnapshot(url, platform) {
  try {
    const res = await fetch(url, url === releaseApi
      ? { headers: { Accept: 'application/vnd.github+json' } }
      : { cache: 'no-cache' });
    if (!res.ok) return;
    const raw = await res.json();
    if (platform && raw.platform !== platform) return;
    releases.push({ release: normalizeRelease(raw), platform, live: url === releaseApi });
    renderDownloadConsole();
  } catch (_) {}
}

function loadRelease() {
  loadInvite();
  loadSnapshot('./release.json');
  loadSnapshot('./windows-release.json', 'windows');
  loadSnapshot(releaseApi);
}

function applyReleaseHeader() {
  if (!currentRelease) return;
  const tag = currentRelease.tag;
  el('release-tag').textContent = tag;
  el('release-date').textContent = String(currentRelease.publishedAt || '').slice(0, 10) || '—';
}

function bindEvents() {
  const topbar = el('topbar');
  const onScroll = () => topbar.classList.toggle('is-scrolled', window.scrollY > 12);
  window.addEventListener('scroll', onScroll, { passive: true });
  onScroll();

  window.addEventListener('hashchange', () => {
    const platform = linkedPlatform();
    if (platform) {
      currentPlatform = platform;
      renderDownloadConsole();
    }
  });

  const tabs = Array.from(document.querySelectorAll('.platform-tab'));
  tabs.forEach((btn, index) => {
    btn.addEventListener('click', () => {
      currentPlatform = btn.dataset.platform;
      const fragment = platforms[currentPlatform].appleFile ? '#' + currentPlatform : '#download';
      history.replaceState(null, '', fragment);
      renderDownloadConsole();
    });
    btn.addEventListener('keydown', (event) => {
      const offsets = { ArrowRight: 1, ArrowLeft: -1, ArrowUp: -3, ArrowDown: 3 };
      if (!Object.hasOwn(offsets, event.key)) return;
      event.preventDefault();
      const next = tabs[(index + offsets[event.key] + tabs.length) % tabs.length];
      next.focus();
      next.click();
    });
  });

  document.querySelectorAll('.variant-chip').forEach((btn) => {
    btn.addEventListener('click', () => {
      currentVariant = btn.dataset.variant;
      renderDownloadConsole();
    });
  });

  document.querySelectorAll('.mirror-pill').forEach((btn) => {
    btn.addEventListener('click', () => {
      currentSource = btn.dataset.source;
      renderDownloadConsole();
    });
  });

  document.querySelectorAll('.theme-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      const mode = btn.dataset.winTheme;
      document.querySelectorAll('.theme-btn').forEach((b) => b.classList.toggle('is-active', b === btn));
      el('win-preview-dark').classList.toggle('is-visible', mode === 'dark');
      el('win-preview-light').classList.toggle('is-visible', mode === 'light');
    });
  });

  const video = el('product-demo');
  const toggleBtn = el('demo-toggle');
  if (video && toggleBtn) {
    toggleBtn.addEventListener('click', () => {
      if (video.paused) {
        video.play().catch(() => {});
        toggleBtn.textContent = '暂停';
      } else {
        video.pause();
        toggleBtn.textContent = '播放';
      }
    });
  }

  const copyBtn = el('copy-digest');
  if (copyBtn) {
    copyBtn.addEventListener('click', async () => {
      const text = el('asset-digest').textContent.trim();
      if (!text || text === '—' || text.includes('未提供')) return;
      try {
        await navigator.clipboard.writeText(text);
        copyBtn.textContent = '已复制';
        setTimeout(() => { copyBtn.textContent = '复制 SHA-256'; }, 1800);
      } catch (_) {}
    });
  }

  const observer = new IntersectionObserver((entries) => {
    entries.forEach((entry) => {
      if (entry.isIntersecting) {
        entry.target.classList.add('is-in');
        observer.unobserve(entry.target);
      }
    });
  }, { threshold: 0.12 });

  document.querySelectorAll('.reveal').forEach((node) => observer.observe(node));
}

renderDownloadConsole();
bindEvents();
loadRelease();
