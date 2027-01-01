export const releaseApi = 'https://api.github.com/repos/YuriLin1028/LxMine/releases/latest';

export const downloadSources = Object.freeze({
  'gh-proxy': 'https://gh-proxy.org/',
  ghfast: 'https://ghfast.top/',
  github: '',
});

export function detectPlatform({ userAgent = '', platform = '', maxTouchPoints = 0 }) {
  if (/HarmonyOS|OpenHarmony/i.test(userAgent)) return 'harmony';
  if (/Android/i.test(userAgent)) return 'android';
  if (/iPhone|iPod/i.test(userAgent)) return 'ios';
  if (/iPad/i.test(userAgent)) return 'ipados';
  // iPad Safari can request the desktop site with a Macintosh user agent.
  if (/Macintosh/i.test(userAgent) || /^Mac/i.test(platform)) {
    return maxTouchPoints > 1 ? 'ipados' : 'macos';
  }
  return 'windows';
}

export const platforms = Object.freeze({
  windows: {
    name: 'LxMine for Windows',
    requirements: 'Windows 10 / 11 · x64',
    note: '安装版和便携版均未进行代码签名，Windows 可能显示“未知发布者”。',
    action: '下载 Windows 安装版',
  },
  android: {
    name: 'LxMine for Android',
    requirements: 'Android 8.0 及以上 · APK',
    note: '首次安装时，请允许浏览器安装应用。Android 13 及以上支持液态玻璃交互。',
    action: '下载 Android 版',
  },
  harmony: {
    name: 'LxMine for HarmonyOS',
    requirements: '手机 / 平板 / 车机 · HiCar HAP',
    note: '此 HiCar 兼容包需自行签名，可能与咪咕音乐的包名冲突。手机和平板推荐使用上方华为应用市场邀请测试。',
    action: '下载未签名 HAP',
  },
  macos: {
    name: 'LxMine for Mac',
    requirements: 'macOS 14 或更高版本 · DMG',
    note: '未公证、仅供测试。支持 Apple 芯片和 Intel。打开磁盘映像，将 LxMine 拖到“应用程序”文件夹。',
    action: '下载 Mac 版',
    appleFile: 'macOS.dmg',
  },
  ios: {
    name: 'LxMine for iPhone',
    requirements: 'iOS 17 或更高版本 · 通用 IPA',
    note: 'iPhone 与 iPad 共用一个 IPA 文件，每台设备都需要单独签名安装。',
    action: '下载通用 IPA',
    appleFile: 'iOS.ipa',
  },
  ipados: {
    name: 'LxMine for iPad',
    requirements: 'iPadOS 17 或更高版本 · 通用 IPA',
    note: 'iPhone 与 iPad 共用一个 IPA 文件，每台设备都需要单独签名安装。',
    action: '下载通用 IPA',
    appleFile: 'iOS.ipa',
  },
});

export function validateAssetUrl(value) {
  try {
    const url = new URL(value);
    decodeURIComponent(url.pathname);
    return url.origin === 'https://github.com'
      && url.pathname.startsWith('/YuriLin1028/LxMine/releases/download/')
      && url.pathname.split('/').length === 7
      && !url.username && !url.password && !url.search && !url.hash;
  } catch {
    return false;
  }
}

export function normalizeRelease(data) {
  if (!data || data.draft || data.prerelease || !Array.isArray(data.assets)) {
    throw new Error('Invalid stable release');
  }
  if (typeof data.tag_name !== 'string' || !/^v?\d+\.\d+\.\d+(?:\.\d+)?(?:[-+][\w.-]+)?$/.test(data.tag_name)) {
    throw new Error('Invalid release version');
  }
  const baseTagMatch = data.tag_name.match(/^v?(\d+\.\d+\.\d+)/i);
  const baseTag = baseTagMatch ? `v${baseTagMatch[1]}` : data.tag_name;
  const releaseUrl = new URL(data.html_url);
  if (releaseUrl.origin !== 'https://github.com'
      || (releaseUrl.pathname !== `/YuriLin1028/LxMine/releases/tag/${data.tag_name}` && releaseUrl.pathname !== `/YuriLin1028/LxMine/releases/tag/${baseTag}`)
      || releaseUrl.username || releaseUrl.password || releaseUrl.search || releaseUrl.hash) {
    throw new Error('Invalid release page');
  }
  const assets = data.assets.filter((asset) => {
    if (typeof asset?.name !== 'string' || !validateAssetUrl(asset.browser_download_url)) return false;
    const url = new URL(asset.browser_download_url);
    const urlTag = decodeURIComponent(url.pathname.split('/').at(-2));
    return decodeURIComponent(url.pathname.split('/').at(-1)) === asset.name
      && (urlTag === data.tag_name || urlTag === baseTag)
      && Number.isSafeInteger(asset.size) && asset.size > 0;
  }).map((asset) => ({
    name: asset.name,
    size: asset.size,
    updatedAt: Date.parse(asset.updated_at) || 0,
    browser_download_url: asset.browser_download_url,
    digest: /^sha256:[a-f\d]{64}$/i.test(asset.digest || '') ? asset.digest.slice(7).toLowerCase() : null,
  }));
  return { tag: baseTag, sourceTag: data.tag_name, url: releaseUrl.href, publishedAt: data.published_at, assets };
}

export function selectAsset(release, platform, variant = 'setup') {
  const appleFile = platforms[platform]?.appleFile;
  if (appleFile) {
    // Existing clients accept revision aliases. Public Apple downloads require a single
    // exact stable release asset, its own SHA-256 and a matching canonical URL.
    const tag = release.sourceTag;
    if (!/^v?\d+\.\d+\.\d+$/.test(tag) || release.tag !== 'v' + tag.replace(/^v/, '')) return null;
    const base = 'https://github.com/YuriLin1028/LxMine/releases';
    if (release.url !== `${base}/tag/${tag}`) return null;
    const name = `LxMine-${release.tag.slice(1)}-${appleFile}`;
    const matches = release.assets.filter(asset => asset.name === name);
    const file = matches[0];
    return matches.length === 1 && /^[a-f\d]{64}$/.test(file.digest)
      && file.browser_download_url === `${base}/download/${tag}/${name}` ? file : null;
  }
  const suffixes = {
    windows: variant === 'portable' ? 'Portable.exe' : 'Setup.exe',
    android: 'Android.apk',
    harmony: 'HiCar-unsigned.hap',
  };
  const suffix = suffixes[platform];
  if (!suffix || !release.tag) return null;
  const version = release.tag.replace(/^v/, '');
  const filename = `LxMine-${version}-${suffix}`.toLowerCase();
  return release.assets.find((asset) => asset.name.toLowerCase() === filename) ?? null;
}

// A release may ship in stages. Keep the version, links and hashes together.
export function releaseForPlatform(snapshots, platform, variant = 'setup') {
  const candidates = snapshots
    .filter(item => !item.platform || item.platform === platform)
    .map(({ release, live }) => ({ release, live, asset: selectAsset(release, platform, variant) }))
    .sort((a, b) => b.release.tag.localeCompare(a.release.tag, 'en', { numeric: true })
      || (b.asset?.updatedAt || 0) - (a.asset?.updatedAt || 0)
      || Number(Boolean(a.live)) - Number(Boolean(b.live)));
  return (candidates.find(item => item.asset) ?? candidates[0])?.release ?? null;
}

export function makeDownloadUrl(asset, source) {
  if (!validateAssetUrl(asset?.browser_download_url)) throw new Error('Invalid download URL');
  if (!Object.hasOwn(downloadSources, source)) throw new Error('Unknown download source');
  return downloadSources[source] + asset.browser_download_url;
}

export function formatSize(bytes) {
  return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
}
