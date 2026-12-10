export interface QualityOptionItem {
  value: string;
  label: string;
  shortLabel: string;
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

export function qualityOptionsForBucket(bucket: string): QualityOptionItem[] {
  const b = normalizeQualityBucket(bucket);
  if (b === 'hw') {
    return [
      { value: '128k', label: '标准 128k', shortLabel: '标准' },
      { value: '320k', label: '高清 HQ', shortLabel: '高清' },
      { value: 'flac', label: '无损 SQ', shortLabel: '无损' },
      { value: 'flac24bit', label: 'Hi-Res 无损', shortLabel: 'Hi-Res' },
      { value: 'spatial', label: '空间音频', shortLabel: '空间音频' },
    ];
  }
  if (b === 'tx') {
    return [
      { value: '128k', label: '标准品质', shortLabel: '标准' },
      { value: '320k', label: 'HQ 高品质', shortLabel: 'HQ' },
      { value: 'flac', label: 'SQ 无损', shortLabel: 'SQ无损' },
      { value: 'flac24bit', label: 'Hi-Res', shortLabel: 'Hi-Res' },
      { value: 'master', label: '臻品母带', shortLabel: '母带' },
    ];
  }
  if (b === 'wy') {
    return [
      { value: '128k', label: '标准', shortLabel: '标准' },
      { value: '320k', label: '极高 (HQ)', shortLabel: '极高' },
      { value: 'flac', label: '无损 (SQ)', shortLabel: '无损' },
      { value: 'flac24bit', label: 'Hi-Res', shortLabel: 'Hi-Res' },
      { value: 'jyeffect', label: '高清臻音', shortLabel: '臻音' },
      { value: 'sky', label: '沉浸环绕声', shortLabel: '环绕声' },
      { value: 'jymaster', label: '超清母带', shortLabel: '母带' },
    ];
  }
  if (b === 'kg') {
    return [
      { value: '128k', label: '标准音质', shortLabel: '标准' },
      { value: '320k', label: '高品 320k', shortLabel: '高品' },
      { value: 'flac', label: '无损 FLAC', shortLabel: '无损' },
      { value: 'flac24bit', label: 'Hi-Res / 蝰蛇母带', shortLabel: '母带' },
    ];
  }
  if (b === 'kw') {
    return [
      { value: '128k', label: '标准音质', shortLabel: '标准' },
      { value: '320k', label: '超品 320k', shortLabel: '超品' },
      { value: 'flac', label: '无损 FLAC', shortLabel: '无损' },
      { value: 'flac24bit', label: '至臻母带', shortLabel: '母带' },
    ];
  }
  return [
    { value: '128k', label: '标准 128k', shortLabel: '标准' },
    { value: '320k', label: '高品质 320k', shortLabel: '高品质' },
    { value: 'flac', label: '无损 FLAC', shortLabel: '无损' },
    { value: 'flac24bit', label: 'Hi-Res 无损', shortLabel: 'Hi-Res' },
  ];
}

export function normalizeQualityForBucket(bucket: string, raw: string, fallback: string = 'flac'): string {
  const opts = qualityOptionsForBucket(bucket);
  const v = (raw || '').trim().toLowerCase();
  const alias = v === 'lossless' ? 'flac'
    : (v === 'hires' ? 'flac24bit'
      : (v === 'exhigh' || v === 'hq' ? '320k'
        : (v === 'standard' ? '128k' : v)));
  for (let i = 0; i < opts.length; i += 1) {
    if (opts[i].value === alias) return alias;
  }
  const fb = (fallback || 'flac').trim().toLowerCase();
  for (let i = 0; i < opts.length; i += 1) {
    if (opts[i].value === fb) return fb;
  }
  return opts[Math.min(2, opts.length - 1)].value;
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
    v === 'spatial' || v === 'master' || v === 'jyeffect' || v === 'sky' || v === 'jymaster';
}
