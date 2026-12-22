import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { Song } from '../model/Song';
import { songKey } from './MusicLibrary';
import { isLosslessQualityValue, readFlacInfo } from './QualityCatalog';

export interface MusicDownload {
  id: string;
  song: Song;
  quality: string;
  state: string; // 'queued' | 'downloading' | 'paused' | 'complete' | 'failed' | 'interrupted' | 'cancelled'
  received: number;
  total: number;
  speedBytesPerSec?: number;
  path: string;
  error: string;
  sourceUrl?: string;
  exportUri?: string;
  exportDirPath?: string;
  exportFileName?: string;
  exportedPaths?: string[];
  exported?: boolean;
  exportError?: string;
  lyricPath?: string;
}

export interface DownloadResolvedUrl {
  url: string;
  quality?: string;
}

export interface DownloadEnqueueSpec {
  song: Song;
  quality: string;
  url?: string;
  exportUri?: string;
  exportDirPath?: string;
  exportFileName?: string;
}

export interface DownloadRemoveResult {
  removedPaths: string[];
  removedSongKeys: string[];
  deletedSourceCount: number;
  failedExportFiles: string[];
}

interface SpeedWindow {
  at: number;
  bytes: number;
  rate: number;
}

interface WriteGuard {
  error: string;
}

const MAX_CONCURRENT_DOWNLOADS = 2;
const PROGRESS_EMIT_INTERVAL_MS = 550;
const WRITE_COALESCE_BYTES = 131072; // 128 KB async write coalescing

export class MusicDownloads {
  private context: common.UIAbilityContext | null = null;
  private items: MusicDownload[] = [];
  private activeIds: Set<string> = new Set();
  private streams: Map<string, http.HttpRequest> = new Map();
  private streamEnds: Map<string, (error?: Error) => void> = new Map();
  private exporting: Set<string> = new Set();
  private lastProgressEmitAt: number = 0;
  private pendingProgressTimer: number = -1;
  private persistTimer: number = -1;
  private speedWindows: Map<string, SpeedWindow> = new Map();

  onChange: (items: MusicDownload[]) => void = () => {};
  onError: (message: string) => void = () => {};
  urlResolver: ((song: Song, quality: string) => Promise<DownloadResolvedUrl>) | null = null;
  lyricResolver: ((song: Song) => Promise<string>) | null = null;
  syncLyricsEnabled: boolean = false;

  initialize(context: common.UIAbilityContext): void {
    this.context = context;
    try {
      if (!fileIo.accessSync(`${context.filesDir}/Downloads`)) fileIo.mkdirSync(`${context.filesDir}/Downloads`, true);
    } catch (error) {
      this.onError(`下载目录不可用：${(error as Error).message}`);
      return;
    }
    try {
      const saved = fileIo.readTextSync(`${context.filesDir}/Downloads/index.json`);
      this.items = JSON.parse(saved) as MusicDownload[];
      for (const item of this.items) {
        item.speedBytesPerSec = 0;
        if (item.state === 'downloading' || item.state === 'queued') {
          item.state = 'paused';
          item.error = '上次下载已暂停，可点击继续';
        }
      }
    } catch (_) {
      this.items = [];
    }
    this.emitNow();
  }

  private cloneSnapshot(): MusicDownload[] {
    return this.items.map((item: MusicDownload): MusicDownload => ({
      id: item.id,
      song: item.song,
      quality: item.quality,
      state: item.state,
      received: item.received,
      total: item.total,
      speedBytesPerSec: item.speedBytesPerSec ?? 0,
      path: item.path,
      error: item.error,
      sourceUrl: item.sourceUrl,
      exportUri: item.exportUri,
      exportDirPath: item.exportDirPath,
      exportFileName: item.exportFileName,
      exportedPaths: item.exportedPaths ? item.exportedPaths.slice() : undefined,
      exported: item.exported,
      exportError: item.exportError,
      lyricPath: item.lyricPath
    }));
  }

  private emitNow(): void {
    if (this.pendingProgressTimer >= 0) {
      clearTimeout(this.pendingProgressTimer);
      this.pendingProgressTimer = -1;
    }
    this.lastProgressEmitAt = Date.now();
    this.onChange(this.cloneSnapshot());
  }

  private emitProgressCoalesced(): void {
    const now = Date.now();
    const elapsed = now - this.lastProgressEmitAt;
    if (elapsed >= PROGRESS_EMIT_INTERVAL_MS) {
      this.emitNow();
      return;
    }
    if (this.pendingProgressTimer < 0) {
      this.pendingProgressTimer = setTimeout(() => {
        this.pendingProgressTimer = -1;
        this.emitNow();
      }, Math.max(80, PROGRESS_EMIT_INTERVAL_MS - elapsed));
    }
  }

  private schedulePersist(immediate: boolean = false): void {
    if (!this.context) return;
    if (immediate) {
      if (this.persistTimer >= 0) {
        clearTimeout(this.persistTimer);
        this.persistTimer = -1;
      }
      this.persistNow();
      return;
    }
    if (this.persistTimer >= 0) return;
    this.persistTimer = setTimeout(() => {
      this.persistTimer = -1;
      this.persistNow();
    }, 260);
  }

  private persistNow(): void {
    if (!this.context) return;
    try {
      const manifest = `${this.context.filesDir}/Downloads/index.json`;
      const serializable = this.items.map((item: MusicDownload): MusicDownload => ({
        id: item.id,
        song: item.song,
        quality: item.quality,
        state: item.state,
        received: item.received,
        total: item.total,
        speedBytesPerSec: 0,
        path: item.path,
        error: item.error,
        sourceUrl: item.sourceUrl,
        exportUri: item.exportUri,
        exportDirPath: item.exportDirPath,
        exportFileName: item.exportFileName,
        exportedPaths: item.exportedPaths,
        exported: item.exported,
        exportError: item.exportError,
        lyricPath: item.lyricPath
      }));
      const file = fileIo.openSync(`${manifest}.tmp`, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, JSON.stringify(serializable));
      } finally {
        fileIo.closeSync(file);
      }
      fileIo.renameSync(`${manifest}.tmp`, manifest);
    } catch (error) {
      this.onError(`下载记录保存失败：${(error as Error).message}`);
    }
  }

  private publish(persist: boolean = false, immediatePersist: boolean = false): void {
    if (persist) this.schedulePersist(immediatePersist);
    this.emitNow();
  }

  private tempPathFor(id: string): string {
    return `${this.context?.cacheDir || ''}/lxmine-download-${id}.part`;
  }

  offline(song: Song): string {
    const item = this.items.find((entry: MusicDownload) => songKey(entry.song) === songKey(song) && entry.state === 'complete');
    if (!item || !this.context || !item.path.startsWith(`${this.context.filesDir}/Downloads/`)) return '';
    try { return fileIo.accessSync(item.path) ? item.path : ''; } catch (_) { return ''; }
  }

  isDownloadedOrActive(song: Song): boolean {
    if (this.offline(song).length > 0) return true;
    const key = songKey(song);
    return this.items.some((entry: MusicDownload) =>
      songKey(entry.song) === key && (entry.state === 'downloading' || entry.state === 'queued')
    );
  }

  async start(
    song: Song,
    quality: string,
    url: string,
    exportUri: string = '',
    exportDirPath: string = '',
    exportFileName: string = ''
  ): Promise<void> {
    if (!this.context) throw new Error('无法开始下载');
    if (url && !/^https?:\/\//i.test(url)) throw new Error('无法开始下载');
    const key = songKey(song);
    if (this.items.some((entry: MusicDownload) =>
      songKey(entry.song) === key && (entry.state === 'downloading' || entry.state === 'queued')
    )) {
      throw new Error('这首歌曲已在下载队列中');
    }
    this.enqueueBatch([{ song, quality, url, exportUri, exportDirPath, exportFileName }]);
  }

  enqueueBatch(specs: DownloadEnqueueSpec[]): number {
    if (!this.context || !specs.length) return 0;
    let added = 0;
    const toInsert: MusicDownload[] = [];
    for (const spec of specs) {
      const key = songKey(spec.song);
      const alreadyActive = this.items.some((entry: MusicDownload) =>
        songKey(entry.song) === key && (entry.state === 'downloading' || entry.state === 'queued')
      );
      if (alreadyActive) continue;
      // 如果已有失败/取消/暂停记录，直接复位复用，避免同一首歌堆出多条重复卡片
      const reusable = this.items.find((entry: MusicDownload) =>
        songKey(entry.song) === key &&
        (entry.state === 'paused' || entry.state === 'failed' || entry.state === 'interrupted' || entry.state === 'cancelled')
      );
      if (reusable) {
        reusable.state = 'queued';
        reusable.error = '';
        reusable.speedBytesPerSec = 0;
        if (spec.url) reusable.sourceUrl = spec.url;
        if (spec.quality) reusable.quality = spec.quality;
        if (spec.exportUri) reusable.exportUri = spec.exportUri;
        if (spec.exportDirPath) reusable.exportDirPath = spec.exportDirPath;
        if (spec.exportFileName) reusable.exportFileName = spec.exportFileName;
        added += 1;
        continue;
      }
      const id = `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
      const extension = isLosslessQualityValue(spec.quality || '128k') ? 'flac' : 'mp3';
      toInsert.push({
        id,
        song: spec.song,
        quality: spec.quality || '128k',
        state: 'queued',
        received: 0,
        total: 0,
        speedBytesPerSec: 0,
        path: `${this.context.filesDir}/Downloads/${id}.${extension}`,
        error: '',
        sourceUrl: spec.url || '',
        exportUri: spec.exportUri || '',
        exportDirPath: spec.exportDirPath || '',
        exportFileName: spec.exportFileName || '',
        exported: false
      });
      added += 1;
    }
    if (toInsert.length > 0) {
      this.items = toInsert.concat(this.items);
    }
    if (added > 0) {
      this.publish(true, false);
      this.pumpQueue();
    }
    return added;
  }

  private pumpQueue(): void {
    if (!this.context) return;
    while (this.activeIds.size < MAX_CONCURRENT_DOWNLOADS) {
      const next = this.items.find((entry: MusicDownload) => entry.state === 'queued');
      if (!next) break;
      this.launchTask(next);
    }
  }

  private launchTask(item: MusicDownload): void {
    if (!this.context || this.activeIds.has(item.id)) return;
    item.state = 'downloading';
    item.error = '';
    item.speedBytesPerSec = 0;
    this.activeIds.add(item.id);
    this.publish(true, false);
    this.runTask(item).catch(() => {});
  }

  private async runTask(item: MusicDownload): Promise<void> {
    const id = item.id;
    const temp = this.tempPathFor(id);
    try {
      let url = (item.sourceUrl || '').trim();
      if (!url || !/^https?:\/\//i.test(url)) {
        if (!this.urlResolver) throw new Error('暂未获取到有效下载地址');
        const resolved = await this.urlResolver(item.song, item.quality);
        if (item.state !== 'downloading') return;
        url = (resolved.url || '').trim();
        if (!url || !/^https?:\/\//i.test(url)) throw new Error('暂未获取到有效下载地址');
        item.sourceUrl = url;
        if (resolved.quality) {
          item.quality = resolved.quality;
          const nextExt = isLosslessQualityValue(resolved.quality) ? 'flac' : 'mp3';
          if (this.context && !item.path.endsWith(`.${nextExt}`)) {
            item.path = `${this.context.filesDir}/Downloads/${item.id}.${nextExt}`;
          }
        }
      }
      await this.streamDownloadAsync(item, temp, url);
    } catch (error) {
      const msg = (error as Error)?.message || '下载失败';
      if (item.state === 'downloading') {
        if (msg === '__PAUSED__') {
          item.state = 'paused';
          item.error = '';
          item.speedBytesPerSec = 0;
        } else if (msg === '__CANCELLED__') {
          item.state = 'cancelled';
          item.error = '已取消';
          item.speedBytesPerSec = 0;
          this.cleanTemp(temp);
        } else {
          // 链接过期或失败时清掉旧 sourceUrl，重试时自动重新解析直链
          item.sourceUrl = '';
          item.state = 'failed';
          item.error = msg;
          item.speedBytesPerSec = 0;
          this.onError(`下载失败（${item.song.name}）：${msg}`);
        }
        this.publish(true, false);
      }
    } finally {
      this.activeIds.delete(id);
      this.speedWindows.delete(id);
      this.streams.delete(id);
      this.streamEnds.delete(id);
      this.pumpQueue();
    }
  }

  private async streamDownloadAsync(item: MusicDownload, temp: string, url: string): Promise<void> {
    let resumeOffset = 0;
    try {
      if (fileIo.accessSync(temp)) {
        const st = fileIo.statSync(temp);
        if (st.size > 0) resumeOffset = st.size;
      }
    } catch (_) {
      resumeOffset = 0;
    }

    const client = http.createHttp();
    this.streams.set(item.id, client);
    let file: fileIo.File | null = null;
    let fileReady = false;
    let writeChain: Promise<void> = Promise.resolve();
    const writeGuard: WriteGuard = { error: '' };
    let pendingChunks: Uint8Array[] = [];
    let pendingBytes = 0;
    let received = resumeOffset;
    let expectedTotal = item.total > 0 ? item.total : 0;
    let contentEncoded = false;
    let headersHandled = false;
    let statusCode = 0;

    const openTarget = async (appendMode: boolean): Promise<void> => {
      if (fileReady && file) return;
      const flags = appendMode
        ? (fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.APPEND)
        : (fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      file = await fileIo.open(temp, flags);
      fileReady = true;
    };

    const flushBufferAsync = (force: boolean = false): void => {
      if (pendingBytes <= 0 || (!force && pendingBytes < WRITE_COALESCE_BYTES)) return;
      const chunks = pendingChunks;
      const totalLen = pendingBytes;
      pendingChunks = [];
      pendingBytes = 0;
      const merged = new Uint8Array(totalLen);
      let off = 0;
      for (const c of chunks) {
        merged.set(c, off);
        off += c.byteLength;
      }
      const appendNow = resumeOffset > 0;
      writeChain = writeChain.then(async () => {
        if (writeGuard.error.length > 0) return;
        await openTarget(appendNow);
        if (file) {
          await fileIo.write(file.fd, merged.buffer);
        }
      }).catch((err: Error) => {
        writeGuard.error = err?.message || '下载写入磁盘失败';
        this.streamEnds.get(item.id)?.(err);
        try { client.destroy(); } catch (_) {}
      });
    };

    const initWin: SpeedWindow = { at: Date.now(), bytes: received, rate: 0 };
    this.speedWindows.set(item.id, initWin);

    const ended = new Promise<void>((resolve, reject) => {
      this.streamEnds.set(item.id, (error?: Error) => {
        if (error) reject(error);
        else resolve();
      });
      client.on('dataEnd', () => resolve());
    });
    ended.catch(() => {});

    client.on('headersReceive', (raw: Object) => {
      if (headersHandled) return;
      headersHandled = true;
      const headers = raw as Record<string, string>;
      const lower: Record<string, string> = {};
      if (headers) {
        Object.keys(headers).forEach((k: string) => {
          lower[k.toLowerCase()] = String(headers[k] ?? '');
        });
      }
      const contentType = lower['content-type'] || '';
      if (/text\/html|application\/json/i.test(contentType)) {
        this.streamEnds.get(item.id)?.(new Error('音源返回了错误页面，未保存为歌曲'));
        try { client.destroy(); } catch (_) {}
        return;
      }
      contentEncoded = Boolean(lower['content-encoding'] && lower['content-encoding'] !== 'identity');
      const contentRange = lower['content-range'] || '';
      const contentLen = Number(lower['content-length'] || 0) || 0;
      if (resumeOffset > 0 && contentRange.startsWith('bytes ')) {
        const slashIdx = contentRange.indexOf('/');
        const fullSize = slashIdx >= 0 ? Number(contentRange.slice(slashIdx + 1)) || 0 : 0;
        expectedTotal = fullSize > 0 ? fullSize : (resumeOffset + contentLen);
      } else {
        // 服务器不支持 Range（返回完整 200），从头覆写避免拼接错乱
        resumeOffset = 0;
        received = 0;
        expectedTotal = contentLen > 0 ? contentLen : 0;
      }
      item.received = received;
      if (expectedTotal > 0) item.total = expectedTotal;
      const resetWin: SpeedWindow = { at: Date.now(), bytes: received, rate: 0 };
      this.speedWindows.set(item.id, resetWin);
    });

    client.on('dataReceive', (bytes: ArrayBuffer) => {
      if (item.state !== 'downloading' || writeGuard.error.length > 0) return;
      const copy = new Uint8Array(bytes.byteLength);
      copy.set(new Uint8Array(bytes));
      pendingChunks.push(copy);
      pendingBytes += copy.byteLength;
      received += copy.byteLength;
      item.received = received;
      if (expectedTotal > 0) item.total = expectedTotal;

      const win = this.speedWindows.get(item.id);
      const now = Date.now();
      if (win && now - win.at >= 450) {
        const dt = (now - win.at) / 1000;
        const instant = dt > 0 ? Math.max(0, (received - win.bytes) / dt) : 0;
        win.rate = win.rate > 0 ? (win.rate * 0.45 + instant * 0.55) : instant;
        win.at = now;
        win.bytes = received;
        item.speedBytesPerSec = Math.round(win.rate);
      }
      flushBufferAsync(false);
      this.emitProgressCoalesced();
    });

    const reqHeaders: Record<string, string> = {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
      'Accept-Encoding': 'identity'
    };
    const lowUrl = url.toLowerCase();
    if (lowUrl.indexOf('163.com') >= 0 || lowUrl.indexOf('126.net') >= 0) reqHeaders['Referer'] = 'https://music.163.com/';
    else if (lowUrl.indexOf('qq.com') >= 0 || lowUrl.indexOf('qqmusic') >= 0) reqHeaders['Referer'] = 'https://y.qq.com/';
    else if (lowUrl.indexOf('kugou.com') >= 0) reqHeaders['Referer'] = 'https://www.kugou.com/';
    else if (lowUrl.indexOf('kuwo.cn') >= 0 || lowUrl.indexOf('kwcdn') >= 0) reqHeaders['Referer'] = 'https://www.kuwo.cn/';
    if (resumeOffset > 0) {
      reqHeaders['Range'] = `bytes=${resumeOffset}-`;
    }

    try {
      statusCode = await client.requestInStream(url, {
        method: http.RequestMethod.GET,
        header: reqHeaders,
        usingCache: false,
        connectTimeout: 15000,
        readTimeout: 120000
      });
      if (statusCode === 416 && resumeOffset > 0) {
        // 断点偏移超出文件长度，清空残片后重下
        this.cleanTemp(temp);
        item.received = 0;
        item.total = 0;
        throw new Error('断点位置失效，请重试');
      }
      if (statusCode !== 200 && statusCode !== 206) {
        throw new Error(`音源服务器返回 HTTP ${statusCode}`);
      }
      await ended;
      flushBufferAsync(true);
      await writeChain;
      if (writeGuard.error.length > 0) throw new Error(writeGuard.error);
      if (item.state !== 'downloading') return;
      if (received <= 0 || (!contentEncoded && expectedTotal > 0 && received < expectedTotal)) {
        throw new Error('下载文件不完整');
      }
    } finally {
      flushBufferAsync(true);
      try { await writeChain; } catch (_) {}
      if (file) {
        try { await fileIo.close(file); } catch (_) {}
        file = null;
      }
      try { client.destroy(); } catch (_) {}
      this.streams.delete(item.id);
      this.streamEnds.delete(item.id);
    }

    if (item.state !== 'downloading') return;
    const probe = await fileIo.open(temp, fileIo.OpenMode.READ_ONLY);
    const bytes = new ArrayBuffer(Math.min(64, received));
    try {
      await fileIo.read(probe.fd, bytes);
    } finally {
      try { await fileIo.close(probe); } catch (_) {}
    }
    const rawArr = new Uint8Array(bytes);
    const prefixRaw = Array.from(rawArr).map((b: number) => String.fromCharCode(b)).join('');
    const prefix = prefixRaw.trim().toLowerCase();
    if (prefix.startsWith('<!doctype') || prefix.startsWith('<html') || prefix.startsWith('{') || prefix.startsWith('[')) {
      this.cleanTemp(temp);
      throw new Error('音源返回了错误页面，未保存为歌曲');
    }
    let realExt = 'mp3';
    if (prefixRaw.startsWith('fLaC')) realExt = 'flac';
    else if (prefixRaw.startsWith('OggS')) realExt = 'ogg';
    else if (prefixRaw.startsWith('RIFF') && prefixRaw.slice(8, 12) === 'WAVE') realExt = 'wav';
    else if (prefixRaw.length >= 8 && prefixRaw.slice(4, 8) === 'ftyp') realExt = 'm4a';
    else if (prefixRaw.startsWith('ID3') || (rawArr.length >= 2 && rawArr[0] === 0xff && (rawArr[1] & 0xe0) === 0xe0)) realExt = 'mp3';
    else {
      this.cleanTemp(temp);
      throw new Error('无法验证音频格式，请切换音质或平台重试');
    }
    const flac = readFlacInfo(rawArr);
    if (realExt === 'flac' && !flac) {
      this.cleanTemp(temp);
      throw new Error('无损音频文件头损坏，请切换音质或平台重试');
    }
    const durMs = item.song.durationMs;
    if (received < 16384 || (durMs >= 45000 && (flac && flac.durationMs > 0
      ? flac.durationMs < durMs * 0.85 : received < Math.floor(durMs * 8)))) {
      this.cleanTemp(temp);
      throw new Error('下载到的音频疑似试听片段或已损坏，请切换音质或平台重试');
    }
    if (flac) {
      item.quality = flac.bits >= 24 && flac.sampleRate >= 44100 ? 'flac24bit' : 'flac';
    } else if (realExt === 'wav') {
      item.quality = 'flac';
    } else if (isLosslessQualityValue(item.quality)) {
      item.quality = durMs > 0 && Math.round(received * 8 / durMs) >= 230 ? '320k' : '128k';
    }
    if (this.context) {
      const finalPath = `${this.context.filesDir}/Downloads/${item.id}.${realExt}`;
      if (finalPath !== item.path) {
        item.path = finalPath;
      }
    }
    fileIo.renameSync(temp, item.path);
    if (this.syncLyricsEnabled && this.lyricResolver && this.context) {
      try {
        const lrcText = (await this.lyricResolver(item.song) || '').trim();
        if (lrcText.length > 0) {
          const lrcPath = `${this.context.filesDir}/Downloads/${item.id}.lrc`;
          const lf = fileIo.openSync(lrcPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
          try {
            fileIo.writeSync(lf.fd, lrcText);
          } finally {
            fileIo.closeSync(lf);
          }
          item.lyricPath = lrcPath;
        }
      } catch (_) {}
    }
    item.received = received;
    item.total = received;
    item.speedBytesPerSec = 0;
    item.state = 'complete';
    item.error = '';
    this.publish(true, false);

    if (item.exportUri) {
      await this.exportFile(item.id, item.exportUri).catch((e: Error) => this.onError(e.message));
    } else if (item.exportDirPath) {
      await this.exportToDir(item.id, item.exportDirPath, item.exportFileName || '').catch((e: Error) => this.onError(e.message));
    }
  }

  pause(id: string): void {
    const item = this.items.find((entry: MusicDownload) => entry.id === id);
    if (!item) return;
    if (item.state === 'queued') {
      item.state = 'paused';
      item.error = '';
      item.speedBytesPerSec = 0;
      this.publish(true, false);
      return;
    }
    if (item.state !== 'downloading') return;
    item.state = 'paused';
    item.error = '';
    item.speedBytesPerSec = 0;
    this.streamEnds.get(id)?.(new Error('__PAUSED__'));
    try { this.streams.get(id)?.destroy(); } catch (_) {}
    this.publish(true, false);
    this.pumpQueue();
  }

  resume(id: string): void {
    const item = this.items.find((entry: MusicDownload) => entry.id === id);
    if (!item) return;
    if (item.state !== 'paused' && item.state !== 'failed' && item.state !== 'interrupted' && item.state !== 'cancelled') return;
    if (item.state === 'failed' || item.state === 'cancelled') {
      item.sourceUrl = '';
      item.received = 0;
      item.total = 0;
      this.cleanTemp(this.tempPathFor(id));
    }
    item.state = 'queued';
    item.error = '';
    item.speedBytesPerSec = 0;
    this.publish(true, false);
    this.pumpQueue();
  }

  prioritize(id: string): void {
    const idx = this.items.findIndex((entry: MusicDownload) => entry.id === id);
    if (idx <= 0) return;
    const item = this.items[idx];
    if (item.state !== 'queued' && item.state !== 'paused') return;
    if (item.state === 'paused') {
      item.state = 'queued';
      item.error = '';
    }
    this.items.splice(idx, 1);
    const firstNonActive = this.items.findIndex((entry: MusicDownload) => entry.state !== 'downloading');
    if (firstNonActive < 0) this.items.push(item);
    else this.items.splice(firstNonActive, 0, item);
    this.publish(true, false);
    this.pumpQueue();
  }

  pauseAll(): void {
    let changed = false;
    for (const item of this.items) {
      if (item.state === 'queued' || item.state === 'downloading') {
        const wasActive = item.state === 'downloading';
        item.state = 'paused';
        item.error = '';
        item.speedBytesPerSec = 0;
        changed = true;
        if (wasActive) {
          this.streamEnds.get(item.id)?.(new Error('__PAUSED__'));
          try { this.streams.get(item.id)?.destroy(); } catch (_) {}
        }
      }
    }
    if (changed) this.publish(true, false);
  }

  resumeAll(): void {
    let changed = false;
    for (const item of this.items) {
      if (item.state === 'paused' || item.state === 'interrupted') {
        item.state = 'queued';
        item.error = '';
        item.speedBytesPerSec = 0;
        changed = true;
      }
    }
    if (changed) {
      this.publish(true, false);
      this.pumpQueue();
    }
  }

  retryFailed(): void {
    let changed = false;
    for (const item of this.items) {
      if (item.state === 'failed' || item.state === 'interrupted' || item.state === 'cancelled') {
        item.sourceUrl = '';
        item.received = 0;
        item.total = 0;
        item.state = 'queued';
        item.error = '';
        item.speedBytesPerSec = 0;
        this.cleanTemp(this.tempPathFor(item.id));
        changed = true;
      }
    }
    if (changed) {
      this.publish(true, false);
      this.pumpQueue();
    }
  }

  async exportFile(id: string, uri: string): Promise<void> {
    const item = this.items.find((entry: MusicDownload) => entry.id === id && entry.state === 'complete');
    if (!item || this.exporting.has(id)) return;
    this.exporting.add(id);
    let source: fileIo.File | null = null;
    let destination: fileIo.File | null = null;
    try {
      source = await fileIo.open(item.path, fileIo.OpenMode.READ_ONLY);
      destination = await fileIo.open(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      await fileIo.copyFile(source.fd, destination.fd);
      await fileIo.fsync(destination.fd);
      item.exportUri = uri;
      item.exported = true;
      item.exportError = '';
      this.recordExportedPath(item, uri);
    } catch (error) {
      item.exportError = `保存到系统失败：${(error as Error).message}`;
      throw new Error(item.exportError);
    } finally {
      if (source) { try { fileIo.closeSync(source.fd); } catch (_) {} }
      if (destination) { try { fileIo.closeSync(destination.fd); } catch (_) {} }
      this.exporting.delete(id);
      this.publish(true, false);
    }
  }

  async exportToDir(id: string, dirPath: string, fileName: string): Promise<void> {
    const item = this.items.find((entry: MusicDownload) => entry.id === id && entry.state === 'complete');
    if (!item || !dirPath || this.exporting.has(id)) return;
    this.exporting.add(id);
    let source: fileIo.File | null = null;
    let destination: fileIo.File | null = null;
    try {
      const dotIdx = item.path.lastIndexOf('.');
      const ext = dotIdx > 0 ? item.path.slice(dotIdx + 1).toLowerCase() : 'mp3';
      const rawBase = (fileName || `${item.song.singer} - ${item.song.name}`)
        .replace(/[\\/:*?"<>|\x00-\x1f]/g, '_').replace(/^\s*-\s*/, '').trim().slice(0, 120) || item.id;
      const baseNoExt = rawBase.replace(/\.(?:flac|mp3|m4a|ogg|wav)$/i, '');
      const cleanDir = dirPath.endsWith('/') ? dirPath.slice(0, -1) : dirPath;
      let finalName = `${baseNoExt}.${ext}`;
      let targetPath = `${cleanDir}/${finalName}`;
      const existingOwnPath = this.resolveFsPath(item.exportUri || '');
      let seq = 2;
      while (targetPath !== existingOwnPath && this.pathExists(targetPath) && seq <= 50) {
        finalName = `${baseNoExt} (${seq++}).${ext}`;
        targetPath = `${cleanDir}/${finalName}`;
      }
      source = await fileIo.open(item.path, fileIo.OpenMode.READ_ONLY);
      destination = await fileIo.open(targetPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      await fileIo.copyFile(source.fd, destination.fd);
      await fileIo.fsync(destination.fd);
      item.exportUri = targetPath;
      item.exportDirPath = cleanDir;
      item.exportFileName = finalName;
      item.exported = true;
      item.exportError = '';
      this.recordExportedPath(item, targetPath);
      const sandboxLrc = this.resolveSandboxLyricPath(item);
      if (sandboxLrc) {
        try {
          const lrcTarget = `${cleanDir}/${finalName.replace(/\.(?:flac|mp3|m4a|ogg|wav)$/i, '')}.lrc`;
          const lrcSrc = fileIo.openSync(sandboxLrc, fileIo.OpenMode.READ_ONLY);
          const lrcDst = fileIo.openSync(lrcTarget, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
          try {
            await fileIo.copyFile(lrcSrc.fd, lrcDst.fd);
            await fileIo.fsync(lrcDst.fd);
            this.recordExportedPath(item, lrcTarget);
          } finally {
            try { fileIo.closeSync(lrcSrc.fd); } catch (_) {}
            try { fileIo.closeSync(lrcDst.fd); } catch (_) {}
          }
        } catch (_) {}
      }
    } catch (error) {
      item.exportError = `导出到系统目录失败：${(error as Error).message}`;
      throw new Error(item.exportError);
    } finally {
      if (source) { try { fileIo.closeSync(source.fd); } catch (_) {} }
      if (destination) { try { fileIo.closeSync(destination.fd); } catch (_) {} }
      this.exporting.delete(id);
      this.publish(true, false);
    }
  }

  async exportOfflineSong(song: Song, targetUri: string = '', dirPath: string = '', fileName: string = ''): Promise<boolean> {
    const item = this.items.find((entry: MusicDownload) => songKey(entry.song) === songKey(song) && entry.state === 'complete');
    if (!item || !this.pathExists(item.path)) return false;
    if (targetUri) { await this.exportFile(item.id, targetUri); return true; }
    if (dirPath) { await this.exportToDir(item.id, dirPath, fileName); return true; }
    return false;
  }

  private cleanTemp(path: string): void {
    if (!path) return;
    try { if (fileIo.accessSync(path)) fileIo.unlinkSync(path); } catch (_) {}
  }

  async cancel(id: string): Promise<void> {
    const item = this.items.find((entry: MusicDownload) => entry.id === id);
    if (!item || (item.state !== 'downloading' && item.state !== 'queued' && item.state !== 'paused')) return;
    const wasActive = item.state === 'downloading';
    item.state = 'cancelled';
    item.error = '已取消';
    item.speedBytesPerSec = 0;
    this.publish(true, false);
    if (wasActive) {
      this.streamEnds.get(id)?.(new Error('__CANCELLED__'));
      try { this.streams.get(id)?.destroy(); } catch (_) {}
    }
    this.cleanTemp(this.tempPathFor(id));
    this.pumpQueue();
  }

  updateCovers(covers: Map<string, string>): void {
    let changed = false;
    for (const item of this.items) {
      if (item.song.coverUrl) continue;
      const found = covers.get(songKey(item.song)) ?? '';
      if (found) {
        const copy = JSON.parse(JSON.stringify(item.song)) as Song;
        copy.coverUrl = found;
        item.song = copy;
        changed = true;
      }
    }
    if (changed) this.publish(true, false);
  }

  private resolveSandboxLyricPath(item: MusicDownload): string {
    if (item.lyricPath && this.pathExists(item.lyricPath)) return item.lyricPath;
    if (this.context) {
      const fallback = `${this.context.filesDir}/Downloads/${item.id}.lrc`;
      if (this.pathExists(fallback)) return fallback;
    }
    return '';
  }

  readLyricText(item: MusicDownload): string {
    const p = this.resolveSandboxLyricPath(item);
    if (!p) return '';
    try { return fileIo.readTextSync(p); } catch (_) { return ''; }
  }

  findByIds(ids: string[]): MusicDownload[] {
    if (!ids.length) return [];
    const targetIds = new Set<string>(ids);
    return this.items.filter((item: MusicDownload) => targetIds.has(item.id));
  }

  private pathExists(fsPath: string): boolean {
    if (!fsPath) return false;
    try { return fileIo.accessSync(fsPath); } catch (_) { return false; }
  }

  private resolveFsPath(uriOrPath: string): string {
    if (!uriOrPath) return '';
    if (uriOrPath.startsWith('file://')) {
      try { return new fileUri.FileUri(uriOrPath).path; } catch (_) { return ''; }
    }
    return uriOrPath;
  }

  private recordExportedPath(item: MusicDownload, uriOrPath: string): void {
    if (!uriOrPath) return;
    const list = Array.isArray(item.exportedPaths) ? item.exportedPaths.slice() : [];
    if (!list.includes(uriOrPath)) list.push(uriOrPath);
    item.exportedPaths = list;
  }

  private deleteFileVerified(fsPath: string): string {
    if (!fsPath) return 'missing';
    if (!this.pathExists(fsPath)) return 'missing';
    try {
      fileIo.unlinkSync(fsPath);
    } catch (_) {}
    return this.pathExists(fsPath) ? 'failed' : 'deleted';
  }

  async remove(id: string, deleteSourceFile: boolean = false): Promise<DownloadRemoveResult> {
    return this.removeBatch([id], deleteSourceFile);
  }

  async removeBatch(ids: string[], deleteSourceFile: boolean = false): Promise<DownloadRemoveResult> {
    const empty: DownloadRemoveResult = { removedPaths: [], removedSongKeys: [], deletedSourceCount: 0, failedExportFiles: [] };
    if (!ids.length) return empty;
    const targetIds = new Set<string>(ids);
    const removedPaths: string[] = [];
    const removedSongKeys: string[] = [];
    const failedExportFiles: string[] = [];
    let deletedSourceCount = 0;
    for (const item of this.items) {
      if (!targetIds.has(item.id)) continue;
      if (item.state === 'downloading' || item.state === 'queued' || item.state === 'paused') {
        await this.cancel(item.id);
      }
      this.cleanTemp(this.tempPathFor(item.id));
      removedSongKeys.push(songKey(item.song));
      if (deleteSourceFile) {
        if (this.context && item.path && item.path.startsWith(this.context.filesDir + '/Downloads/')) {
          const sandboxOutcome = this.deleteFileVerified(item.path);
          if (sandboxOutcome === 'deleted') deletedSourceCount += 1;
          if (sandboxOutcome !== 'failed') removedPaths.push(item.path);
        }
        const sandboxLrc = this.resolveSandboxLyricPath(item);
        if (sandboxLrc && this.context && sandboxLrc.startsWith(this.context.filesDir + '/Downloads/')) {
          this.deleteFileVerified(sandboxLrc);
        }
        const candidates = new Set<string>();
        if (item.exportDirPath && item.exportFileName) {
          const cleanDir = item.exportDirPath.endsWith('/') ? item.exportDirPath.slice(0, -1) : item.exportDirPath;
          candidates.add(`${cleanDir}/${item.exportFileName}`);
        }
        if (item.exportUri) {
          const resolved = this.resolveFsPath(item.exportUri);
          if (resolved) candidates.add(resolved);
        }
        if (Array.isArray(item.exportedPaths)) {
          for (const extra of item.exportedPaths) {
            const resolved = this.resolveFsPath(extra);
            if (resolved) candidates.add(resolved);
          }
        }
        candidates.forEach((extPath: string) => {
          if (!extPath || extPath === item.path) return;
          const outcome = this.deleteFileVerified(extPath);
          if (outcome === 'deleted') {
            deletedSourceCount += 1;
            removedPaths.push(extPath);
          } else if (outcome === 'failed') {
            const slash = extPath.lastIndexOf('/');
            failedExportFiles.push(slash >= 0 ? extPath.substring(slash + 1) : (item.song.name || extPath));
          }
        });
      }
    }
    this.items = this.items.filter((entry: MusicDownload) => !targetIds.has(entry.id));
    this.publish(true, true);
    this.pumpQueue();
    return { removedPaths, removedSongKeys, deletedSourceCount, failedExportFiles };
  }
}
