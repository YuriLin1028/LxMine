export interface QualityOptionItem {
  value: string;
  label: string;
  shortLabel: string;
  minTier?: number;
}

export const QUALITY_BUCKETS: string[] = ['hw', 'tx', 'wy', 'kg', 'kw', 'lx'];

export function qualityBucketLabel(bucket: string): string {
  const b = normalizeQualityBucket(bucket);
  if (b === 'hw') return '华为音乐';
  if (b === 'tx') return 'QQ 音乐';
  if (b === 'wy') return '网易云音乐';
  if (b === 'kg') return '酷狗音乐';
  if (b === 'kw') return '酷我音乐';
  return '第三方音源';
}

export function normalizeQualityBucket(raw: string): string {
  const s = (raw || '').trim().toLowerCase();
  if (s === 'hw' || s === 'huawei' || s === 'account:hw') return 'hw';
  if (s === 'tx' || s === 'qq' || s === 'qqmusic' || s === 'account:tx') return 'tx';
  if (s === 'wy' || s === 'netease' || s === 'cloud' || s === 'account:wy') return 'wy';
  if (s === 'kg' || s === 'kugou' || s === 'account:kg') return 'kg';
  if (s === 'kw' || s === 'kuwo' || s === 'account:kw') return 'kw';
  return 'lx';
}

export function qualityOptionsForBucket(bucket: string, maxTier: number = 99): QualityOptionItem[] {
  const b = normalizeQualityBucket(bucket);
  let all: QualityOptionItem[];
  if (b === 'hw') {
    all = [
      { value: '128k', label: '标准 128k', shortLabel: '标准', minTier: 0 },
      { value: '320k', label: '高清 HQ', shortLabel: '高清', minTier: 1 },
      { value: 'flac', label: '无损 SQ', shortLabel: '无损', minTier: 1 },
      { value: 'flac24bit', label: 'Hi-Res 无损', shortLabel: 'Hi-Res', minTier: 1 },
      { value: 'spatial', label: '空间音频', shortLabel: '空间音频', minTier: 3 },
      { value: 'ultrahd', label: '超高清音频', shortLabel: '超高清', minTier: 3 },
    ];
  } else if (b === 'tx') {
    all = [
      { value: '128k', label: '标准品质', shortLabel: '标准', minTier: 0 },
      { value: '320k', label: 'HQ 高品质', shortLabel: 'HQ', minTier: 1 },
      { value: 'flac', label: 'SQ 无损', shortLabel: 'SQ无损', minTier: 1 },
      { value: 'flac24bit', label: 'Hi-Res', shortLabel: 'Hi-Res', minTier: 2 },
      { value: 'master', label: '臻品母带', shortLabel: '母带', minTier: 2 },
    ];
  } else if (b === 'wy') {
    all = [
      { value: '128k', label: '标准', shortLabel: '标准', minTier: 0 },
      { value: '320k', label: '极高 (HQ)', shortLabel: '极高', minTier: 0 },
      { value: 'flac', label: '无损 (SQ)', shortLabel: '无损', minTier: 1 },
      { value: 'flac24bit', label: 'Hi-Res', shortLabel: 'Hi-Res', minTier: 1 },
      { value: 'jyeffect', label: '高清臻音', shortLabel: '臻音', minTier: 2 },
      { value: 'sky', label: '沉浸环绕声', shortLabel: '环绕声', minTier: 2 },
      { value: 'jymaster', label: '超清母带', shortLabel: '母带', minTier: 2 },
    ];
  } else if (b === 'kg') {
    all = [
      { value: '128k', label: '标准音质', shortLabel: '标准', minTier: 0 },
      { value: '320k', label: '高品 320k', shortLabel: '高品', minTier: 1 },
      { value: 'flac', label: '无损 FLAC', shortLabel: '无损', minTier: 1 },
      { value: 'flac24bit', label: 'Hi-Res / 蝰蛇母带', shortLabel: '母带', minTier: 2 },
    ];
  } else if (b === 'kw') {
    all = [
      { value: '128k', label: '标准音质', shortLabel: '标准', minTier: 0 },
      { value: '320k', label: '超品 320k', shortLabel: '超品', minTier: 1 },
      { value: 'flac', label: '无损 FLAC', shortLabel: '无损', minTier: 1 },
      { value: 'flac24bit', label: '至臻母带', shortLabel: '母带', minTier: 2 },
    ];
  } else {
    all = [
      { value: '128k', label: '标准 128k', shortLabel: '标准', minTier: 0 },
      { value: '320k', label: '高品质 320k', shortLabel: '高品质', minTier: 0 },
      { value: 'flac', label: '无损 FLAC', shortLabel: '无损', minTier: 0 },
      { value: 'flac24bit', label: 'Hi-Res 无损', shortLabel: 'Hi-Res', minTier: 0 },
    ];
  }
  if (maxTier >= 99) return all;
  const cap = Math.max(0, maxTier);
  const filtered: QualityOptionItem[] = [];
  for (let i = 0; i < all.length; i += 1) {
    if ((all[i].minTier ?? 0) <= cap) filtered.push(all[i]);
  }
  return filtered.length > 0 ? filtered : [all[0]];
}

export function normalizeQualityForBucket(bucket: string, raw: string, fallback: string = 'flac'): string {
  const opts = qualityOptionsForBucket(bucket);
  const v = (raw || '').trim().toLowerCase();
  const alias = v === 'lossless' ? 'flac'
    : (v === 'hires' ? 'flac24bit'
      : (v === 'uhd' ? 'ultrahd'
        : (v === 'exhigh' || v === 'hq' ? '320k'
          : (v === 'standard' ? '128k' : v))));
  for (let i = 0; i < opts.length; i += 1) {
    if (opts[i].value === alias) return alias;
  }
  const fb = (fallback || 'flac').trim().toLowerCase();
  for (let i = 0; i < opts.length; i += 1) {
    if (opts[i].value === fb) return fb;
  }
  return opts[Math.min(2, opts.length - 1)].value;
}

export function clampQualityForTier(bucket: string, raw: string, maxTier: number = 99, fallback: string = '128k'): string {
  const allowed = qualityOptionsForBucket(bucket, maxTier);
  const norm = normalizeQualityForBucket(bucket, raw, fallback);
  for (let i = 0; i < allowed.length; i += 1) {
    if (allowed[i].value === norm) return norm;
  }
  return allowed[allowed.length - 1].value;
}

export function defaultQualityPrefs(legacyQuality: string = 'flac'): Record<string, string> {
  const base = (legacyQuality || 'flac').trim().toLowerCase() || 'flac';
  const out: Record<string, string> = {};
  for (let i = 0; i < QUALITY_BUCKETS.length; i += 1) {
    const b = QUALITY_BUCKETS[i];
    out[b] = normalizeQualityForBucket(b, base, base);
  }
  return out;
}

export function normalizeQualityPrefsMap(raw: Record<string, string> | null | undefined, legacyQuality: string = 'flac'): Record<string, string> {
  const base = (legacyQuality || 'flac').trim().toLowerCase() || 'flac';
  const out: Record<string, string> = {};
  for (let i = 0; i < QUALITY_BUCKETS.length; i += 1) {
    const b = QUALITY_BUCKETS[i];
    const v = raw && typeof raw[b] === 'string' ? raw[b] : base;
    out[b] = normalizeQualityForBucket(b, v, base);
  }
  return out;
}

export function qualityValueForBucket(prefs: Record<string, string> | null | undefined, bucket: string, fallback: string = 'flac'): string {
  const b = normalizeQualityBucket(bucket);
  const raw = prefs && typeof prefs[b] === 'string' ? prefs[b] : fallback;
  return normalizeQualityForBucket(b, raw, fallback);
}

export function qualityLabelForBucket(bucket: string, value: string): string {
  const opts = qualityOptionsForBucket(bucket);
  const norm = normalizeQualityForBucket(bucket, value);
  for (let i = 0; i < opts.length; i += 1) {
    if (opts[i].value === norm) return opts[i].label;
  }
  return opts[0].label;
}

export function qualityShortLabelForBucket(bucket: string, value: string): string {
  const opts = qualityOptionsForBucket(bucket);
  const norm = normalizeQualityForBucket(bucket, value);
  for (let i = 0; i < opts.length; i += 1) {
    if (opts[i].value === norm) return opts[i].shortLabel;
  }
  return opts[0].shortLabel;
}

export function isLosslessQualityValue(value: string): boolean {
  const v = (value || '').trim().toLowerCase();
  return v === 'flac' || v === 'flac24bit' || v === 'hires' || v === 'lossless' ||
    v === 'spatial' || v === 'ultrahd' || v === 'master' || v === 'jyeffect' || v === 'sky' || v === 'jymaster';
}

export function inferActualQualityFromStream(
  bucket: string,
  reportedQuality: string,
  url: string,
  contentType: string,
  totalBytes: number,
  durationMs: number
): string {
  const b = normalizeQualityBucket(bucket);
  const rep = normalizeQualityForBucket(b, reportedQuality || '128k', '128k');
  const u = (url || '').trim().toLowerCase();
  const qIdx = u.indexOf('?');
  const pathPart = qIdx >= 0 ? u.substring(0, qIdx) : u;
  const ct = (contentType || '').trim().toLowerCase();
  const kbps = (totalBytes > 0 && durationMs >= 15000) ? Math.round((totalBytes * 8) / durationMs) : 0;

  const isLosslessExt = /\.(flac|wav|alac|ape|aiff)$/.test(pathPart) ||
    ct.indexOf('audio/flac') >= 0 || ct.indexOf('audio/x-flac') >= 0 || ct.indexOf('audio/wav') >= 0;
  const isSpatialHw = b === 'hw' && rep === 'spatial' && (
    u.indexOf('vivid') >= 0 || u.indexOf('spatial') >= 0 || u.indexOf('atmos') >= 0 || /\.(mp4|m4a|ec3|eac3)$/.test(pathPart)
  );
  const isLossyExt = !isSpatialHw && (
    /\.(mp3|m4a|aac|ogg|opus|wma)$/.test(pathPart) ||
    ct.indexOf('audio/mpeg') >= 0 || ct.indexOf('audio/mp3') >= 0 ||
    ct.indexOf('audio/aac') >= 0 || ct.indexOf('audio/mp4') >= 0 || ct.indexOf('audio/ogg') >= 0
  );

  if (isLossyExt || (!isLosslessExt && !isSpatialHw && kbps >= 20 && kbps < 450)) {
    if (kbps >= 230) return '320k';
    if (kbps > 0 && kbps < 230) return '128k';
    if (/320k|m800|[-_]320[-_]|hq\b|exhigh/.test(u) || rep === '320k') return '320k';
    return '128k';
  }
  if (isLosslessExt) {
    if (!isLosslessQualityValue(rep)) {
      return 'flac';
    }
    if ((rep === 'ultrahd' || rep === 'master' || rep === 'jymaster' || rep === 'flac24bit') && kbps > 0 && kbps < 1050) {
      return 'flac';
    }
    return rep;
  }
  return rep;
}

export interface FlacInfo {
  sampleRate: number;
  bits: number;
  durationMs: number;
}

export function readFlacInfo(b: Uint8Array): FlacInfo | null {
  if (b.length < 42 || b[0] !== 102 || b[1] !== 76 || b[2] !== 97 || b[3] !== 67 ||
      (b[4] & 127) !== 0 || b[5] !== 0 || b[6] !== 0 || b[7] !== 34) return null;
  const sampleRate = b[18] * 4096 + b[19] * 16 + (b[20] >> 4);
  const bits = ((b[20] & 1) << 4) + (b[21] >> 4) + 1;
  if (sampleRate === 0 || bits < 4) return null;
  let samples = b[21] & 15;
  for (let i = 22; i <= 25; i++) samples = samples * 256 + b[i];
  return { sampleRate, bits, durationMs: Math.round(samples * 1000 / sampleRate) };
}
