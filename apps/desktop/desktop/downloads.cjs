'use strict';
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { isLosslessQuality } = require('../shared/quality-catalog.cjs');
const { Readable, Transform } = require('node:stream');
const { pipeline } = require('node:stream/promises');

const MAX_CONCURRENT_DOWNLOADS = 2;
const PROGRESS_EMIT_INTERVAL_MS = 500;

class MusicDownloads {
  constructor({ userDataPath, onChange = () => {}, resolveUrl = null }) {
    this.file = path.join(userDataPath, 'lxmine-downloads.json');
    this.onChange = onChange;
    this.resolveUrl = resolveUrl;
    this.jobs = [];
    this.active = new Map();
    this.activeMeta = new Map(); // id -> { reason: 'pause' | 'cancel' | '' }
    this.speedWindows = new Map();
    this.lastEmitAt = 0;
    this.pendingEmitTimer = null;
    this.saveTimer = null;
    if (fs.existsSync(this.file)) {
      try {
        const saved = JSON.parse(fs.readFileSync(this.file, 'utf8'));
        if (Array.isArray(saved)) this.jobs = saved;
      } catch (error) {
        fs.copyFileSync(this.file, this.file + '.corrupt-' + Date.now());
      }
    }
    for (const job of this.jobs) {
      job.speedBytesPerSec = 0;
      if (job.state === 'downloading' || job.state === 'queued') {
        job.state = 'paused';
        job.error = '上次下载已暂停，可点击继续';
      }
    }
  }

  snapshot() {
    return this.jobs.map(job => ({ ...job }));
  }

  emitNow() {
    if (this.pendingEmitTimer) {
      clearTimeout(this.pendingEmitTimer);
      this.pendingEmitTimer = null;
    }
    this.lastEmitAt = Date.now();
    this.onChange(this.snapshot());
  }

  emitProgressCoalesced() {
    const now = Date.now();
    const elapsed = now - this.lastEmitAt;
    if (elapsed >= PROGRESS_EMIT_INTERVAL_MS) {
      this.emitNow();
      return;
    }
    if (!this.pendingEmitTimer) {
      this.pendingEmitTimer = setTimeout(() => {
        this.pendingEmitTimer = null;
        this.emitNow();
      }, Math.max(80, PROGRESS_EMIT_INTERVAL_MS - elapsed));
    }
  }

  persistNow() {
    try {
      fs.mkdirSync(path.dirname(this.file), { recursive: true });
      const serializable = this.jobs.map(job => ({ ...job, speedBytesPerSec: 0 }));
      fs.writeFileSync(this.file + '.tmp', JSON.stringify(serializable, null, 2));
      fs.renameSync(this.file + '.tmp', this.file);
    } catch (_) {}
  }

  save(immediate = false) {
    if (immediate) {
      if (this.saveTimer) { clearTimeout(this.saveTimer); this.saveTimer = null; }
      this.persistNow();
    } else if (!this.saveTimer) {
      this.saveTimer = setTimeout(() => {
        this.saveTimer = null;
        this.persistNow();
      }, 240);
    }
    this.emitNow();
  }

  tempPathFor(job) {
    return job.filePath + '.' + job.id + '.part';
  }

  start({ url = '', song, quality = '128k', filePath }) {
    if (!path.isAbsolute(filePath)) throw new Error('保存路径无效');
    if (url && !/^https?:\/\//i.test(url)) throw new Error('下载地址无效');
    const id = crypto.randomUUID();
    const coverUrl = String(song.coverUrl || song.cover || '').trim();
    const job = {
      id,
      name: song.name,
      artist: song.artist || song.singer || '',
      album: song.albumName || song.album || '',
      cover: coverUrl,
      coverUrl,
      songId: String(song.id || ''),
      source: song.lxSource || song.source || 'kw',
      songSnapshot: {
        id: song.id,
        mid: song.mid,
        hash: song.hash,
        name: song.name,
        artist: song.artist || song.singer || '',
        singer: song.singer || song.artist || '',
        albumName: song.albumName || song.album || '',
        source: song.source || song.lxSource || 'kw',
        lxSource: song.lxSource || song.source || 'kw',
        coverUrl,
        durationMs: Number(song.durationMs || song.duration || 0) || 0,
      },
      quality,
      filePath,
      sourceUrl: url || '',
      exportedPaths: [],
      state: 'queued',
      received: 0,
      total: 0,
      speedBytesPerSec: 0,
      createdAt: Date.now(),
      error: '',
    };
    this.jobs.unshift(job);
    this.save(false);
    this.pumpQueue();
    return { ...job };
  }

  enqueueBatch(entries) {
    if (!Array.isArray(entries) || !entries.length) return 0;
    const inserted = [];
    for (const entry of entries) {
      if (!entry || !entry.song || !entry.filePath || !path.isAbsolute(entry.filePath)) continue;
      const song = entry.song;
      const coverUrl = String(song.coverUrl || song.cover || '').trim();
      const id = crypto.randomUUID();
      inserted.push({
        id,
        name: song.name,
        artist: song.artist || song.singer || '',
        album: song.albumName || song.album || '',
        cover: coverUrl,
        coverUrl,
        songId: String(song.id || ''),
        source: song.lxSource || song.source || 'kw',
        songSnapshot: {
          id: song.id,
          mid: song.mid,
          hash: song.hash,
          name: song.name,
          artist: song.artist || song.singer || '',
          singer: song.singer || song.artist || '',
          albumName: song.albumName || song.album || '',
          source: song.source || song.lxSource || 'kw',
          lxSource: song.lxSource || song.source || 'kw',
          coverUrl,
          durationMs: Number(song.durationMs || song.duration || 0) || 0,
        },
        quality: entry.quality || '128k',
        qualityPrefs: entry.qualityPrefs && typeof entry.qualityPrefs === 'object' ? entry.qualityPrefs : null,
        filePath: entry.filePath,
        sourceUrl: entry.url || '',
        exportedPaths: [],
        state: 'queued',
        received: 0,
        total: 0,
        speedBytesPerSec: 0,
        createdAt: Date.now(),
        error: '',
      });
    }
    if (!inserted.length) return 0;
    this.jobs = inserted.concat(this.jobs);
    this.save(false);
    this.pumpQueue();
    return inserted.length;
  }

  pumpQueue() {
    while (this.active.size < MAX_CONCURRENT_DOWNLOADS) {
      const next = this.jobs.find(item => item.state === 'queued');
      if (!next) break;
      const controller = new AbortController();
      next.state = 'downloading';
      next.error = '';
      next.speedBytesPerSec = 0;
      this.active.set(next.id, controller);
      this.activeMeta.set(next.id, { reason: '' });
      this.save(false);
      this.run(next, controller).catch(() => {});
    }
  }

  pause(id) {
    const job = this.jobs.find(item => String(item.id) === String(id));
    if (!job) return false;
    if (job.state === 'queued') {
      job.state = 'paused';
      job.error = '';
      job.speedBytesPerSec = 0;
      this.save(false);
      return true;
    }
    if (job.state !== 'downloading') return false;
    job.state = 'paused';
    job.error = '';
    job.speedBytesPerSec = 0;
    const meta = this.activeMeta.get(job.id);
    if (meta) meta.reason = 'pause';
    this.active.get(job.id)?.abort();
    this.save(false);
    return true;
  }

  resume(id) {
    const job = this.jobs.find(item => String(item.id) === String(id));
    if (!job) return false;
    if (!['paused', 'failed', 'interrupted', 'cancelled'].includes(job.state)) return false;
    if (job.state === 'failed' || job.state === 'cancelled') {
      job.sourceUrl = '';
      job.received = 0;
      job.total = 0;
      const temp = this.tempPathFor(job);
      if (fs.existsSync(temp)) { try { fs.unlinkSync(temp); } catch (_) {} }
    }
    job.state = 'queued';
    job.error = '';
    job.speedBytesPerSec = 0;
    this.save(false);
    this.pumpQueue();
    return true;
  }

  prioritize(id) {
    const idx = this.jobs.findIndex(item => String(item.id) === String(id));
    if (idx <= 0) return false;
    const job = this.jobs[idx];
    if (job.state !== 'queued' && job.state !== 'paused') return false;
    if (job.state === 'paused') {
      job.state = 'queued';
      job.error = '';
    }
    this.jobs.splice(idx, 1);
    const firstNonActive = this.jobs.findIndex(item => item.state !== 'downloading');
    if (firstNonActive < 0) this.jobs.push(job);
    else this.jobs.splice(firstNonActive, 0, job);
    this.save(false);
    this.pumpQueue();
    return true;
  }

  pauseAll() {
    let changed = false;
    for (const job of this.jobs) {
      if (job.state === 'queued' || job.state === 'downloading') {
        const wasActive = job.state === 'downloading';
        job.state = 'paused';
        job.error = '';
        job.speedBytesPerSec = 0;
        changed = true;
        if (wasActive) {
          const meta = this.activeMeta.get(job.id);
          if (meta) meta.reason = 'pause';
          this.active.get(job.id)?.abort();
        }
      }
    }
    if (changed) this.save(false);
    return changed;
  }

  resumeAll() {
    let changed = false;
    for (const job of this.jobs) {
      if (job.state === 'paused' || job.state === 'interrupted') {
        job.state = 'queued';
        job.error = '';
        job.speedBytesPerSec = 0;
        changed = true;
      }
    }
    if (changed) {
      this.save(false);
      this.pumpQueue();
    }
    return changed;
  }

  retryFailed() {
    let changed = false;
    for (const job of this.jobs) {
      if (job.state === 'failed' || job.state === 'interrupted' || job.state === 'cancelled') {
        job.sourceUrl = '';
        job.received = 0;
        job.total = 0;
        job.state = 'queued';
        job.error = '';
        job.speedBytesPerSec = 0;
        const temp = this.tempPathFor(job);
        if (fs.existsSync(temp)) { try { fs.unlinkSync(temp); } catch (_) {} }
        changed = true;
      }
    }
    if (changed) {
      this.save(false);
      this.pumpQueue();
    }
    return changed;
  }

  updateCover(id, coverUrl) {
    const clean = String(coverUrl || '').trim();
    if (!clean) return false;
    const job = this.jobs.find(item => item.id === id);
    if (!job || job.coverUrl === clean) return false;
    job.cover = clean;
    job.coverUrl = clean;
    this.save(false);
    return true;
  }

  recordExportedPath(id, exportedPath) {
    const clean = String(exportedPath || '').trim();
    if (!clean || !path.isAbsolute(clean)) return false;
    const job = this.jobs.find(item => String(item.id) === String(id));
    if (!job) return false;
    const list = Array.isArray(job.exportedPaths) ? job.exportedPaths.slice() : [];
    const norm = path.resolve(clean).toLowerCase();
    if (!list.some(p => path.resolve(String(p)).toLowerCase() === norm)) {
      list.push(clean);
      job.exportedPaths = list;
      this.save(false);
    }
    return true;
  }

  cancel(id) {
    const job = this.jobs.find(item => String(item.id) === String(id));
    if (!job) return;
    if (job.state === 'queued' || job.state === 'paused') {
      job.state = 'cancelled';
      job.error = '已取消';
      job.speedBytesPerSec = 0;
      const temp = this.tempPathFor(job);
      if (fs.existsSync(temp)) { try { fs.unlinkSync(temp); } catch (_) {} }
      this.save(false);
      this.pumpQueue();
      return;
    }
    const meta = this.activeMeta.get(job.id);
    if (meta) meta.reason = 'cancel';
    this.active.get(job.id)?.abort();
  }

  async deleteFileVerified(targetPath, trashFallback) {
    if (!targetPath || !path.isAbsolute(targetPath)) return { status: 'missing' };
    if (!fs.existsSync(targetPath)) return { status: 'missing' };
    try { fs.chmodSync(targetPath, 0o666); } catch (_) {}
    try {
      fs.rmSync(targetPath, { force: true, maxRetries: 6, retryDelay: 80 });
    } catch (_) {}
    if (!fs.existsSync(targetPath)) return { status: 'deleted' };
    if (typeof trashFallback === 'function') {
      try { await trashFallback(targetPath); } catch (_) {}
    }
    if (!fs.existsSync(targetPath)) return { status: 'deleted' };
    return { status: 'failed', reason: '文件正被占用或无删除权限' };
  }

  async remove(id, opts = {}) {
    return this.removeBatch([id], opts);
  }

  async removeBatch(ids, opts = {}) {
    const list = Array.isArray(ids) ? ids.map(String) : [];
    const targetSet = new Set(list);
    if (!targetSet.size) return { removed: 0, deletedPaths: [], failedPaths: [] };
    const deleteFile = Boolean(opts && opts.deleteFile);
    const trashFallback = opts && typeof opts.trashFallback === 'function' ? opts.trashFallback : null;
    const deletedPaths = [];
    const failedPaths = [];
    let removed = 0;
    let abortedAny = false;
    for (const id of targetSet) {
      if (this.active.has(id)) {
        const meta = this.activeMeta.get(id);
        if (meta) meta.reason = 'cancel';
        this.active.get(id)?.abort();
        abortedAny = true;
      }
    }
    if (abortedAny) {
      await new Promise(resolve => setTimeout(resolve, 100));
    }
    const nextJobs = [];
    for (const job of this.jobs) {
      if (!targetSet.has(String(job.id))) {
        nextJobs.push(job);
        continue;
      }
      const temp = this.tempPathFor(job);
      if (fs.existsSync(temp)) { try { fs.unlinkSync(temp); } catch (_) {} }
      let primaryFailed = false;
      if (deleteFile) {
        const seen = new Set();
        const candidates = [];
        if (job.filePath && path.isAbsolute(job.filePath)) {
          const norm = path.resolve(job.filePath).toLowerCase();
          seen.add(norm);
          candidates.push({ filePath: job.filePath, primary: true });
        }
        if (Array.isArray(job.exportedPaths)) {
          for (const extra of job.exportedPaths) {
            if (!extra || !path.isAbsolute(extra)) continue;
            const norm = path.resolve(extra).toLowerCase();
            if (seen.has(norm)) continue;
            seen.add(norm);
            candidates.push({ filePath: extra, primary: false });
          }
        }
        for (const entry of candidates) {
          const outcome = await this.deleteFileVerified(entry.filePath, trashFallback);
          if (outcome.status === 'deleted') {
            deletedPaths.push(entry.filePath);
          } else if (outcome.status === 'failed') {
            failedPaths.push({ path: entry.filePath, name: path.basename(entry.filePath), reason: outcome.reason || '无法删除' });
            if (entry.primary) primaryFailed = true;
          }
        }
      }
      if (primaryFailed) {
        nextJobs.push(job);
      } else {
        removed += 1;
      }
    }
    this.jobs = nextJobs;
    if (removed > 0) this.save(true);
    this.pumpQueue();
    return { removed, deletedPaths, failedPaths };
  }

  async run(job, controller) {
    const temp = this.tempPathFor(job);
    let output;
    try {
      let url = String(job.sourceUrl || '').trim();
      if ((!url || !/^https?:\/\//i.test(url)) && typeof this.resolveUrl === 'function') {
        const resolved = await this.resolveUrl(job.songSnapshot || {
          id: job.songId, name: job.name, artist: job.artist, singer: job.artist, source: job.source,
        }, job.quality || '128k', { qualityPrefs: job.qualityPrefs || null });
        if (controller.signal.aborted) throw new Error('ABORTED');
        url = String((resolved && resolved.url) || '').trim();
        if (!url || !/^https?:\/\//i.test(url)) throw new Error('未获取到有效下载地址');
        job.sourceUrl = url;
        if (resolved && resolved.type) {
          job.quality = resolved.type;
          const wantExt = isLosslessQuality(resolved.type) ? '.flac' : '.mp3';
          if (job.filePath && !job.filePath.toLowerCase().endsWith(wantExt)) {
            job.filePath = job.filePath.replace(/\.[^.]+$/, wantExt);
          }
        }
      }
      if (!url || !/^https?:\/\//i.test(url)) throw new Error('下载地址无效');

      let resumeOffset = 0;
      if (fs.existsSync(temp)) {
        try {
          const st = fs.statSync(temp);
          if (st.size > 0) resumeOffset = st.size;
        } catch (_) {}
      }

      const headers = {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
      };
      if (resumeOffset > 0) headers.Range = `bytes=${resumeOffset}-`;

      const response = await fetch(url, {
        signal: controller.signal,
        redirect: 'follow',
        headers,
      });
      if (response.status === 416 && resumeOffset > 0) {
        try { fs.unlinkSync(temp); } catch (_) {}
        job.received = 0;
        job.total = 0;
        throw new Error('断点位置失效，请重试');
      }
      if (!response.ok || !response.body) throw new Error('下载失败：HTTP ' + response.status);
      const type = response.headers.get('content-type') || '';
      if (/text\/html|application\/json/i.test(type)) throw new Error('音源返回的不是音频文件');

      const isPartial = response.status === 206 && resumeOffset > 0;
      if (!isPartial) {
        resumeOffset = 0;
        job.received = 0;
      }
      const contentLen = Number(response.headers.get('content-length')) || 0;
      const contentRange = response.headers.get('content-range') || '';
      if (isPartial && contentRange.includes('/')) {
        const totalParsed = Number(contentRange.split('/').pop()) || 0;
        job.total = totalParsed > 0 ? totalParsed : (resumeOffset + contentLen);
      } else {
        job.total = contentLen > 0 ? (resumeOffset + contentLen) : job.total;
      }
      job.received = resumeOffset;
      const encoded = Boolean(response.headers.get('content-encoding') && response.headers.get('content-encoding') !== 'identity');
      fs.mkdirSync(path.dirname(job.filePath), { recursive: true });
      output = fs.createWriteStream(temp, { flags: isPartial ? 'a' : 'w' });
      this.speedWindows.set(job.id, { at: Date.now(), bytes: job.received, rate: 0 });

      const meter = new Transform({
        transform: (chunk, encoding, callback) => {
          job.received += chunk.length;
          const now = Date.now();
          const win = this.speedWindows.get(job.id);
          if (win && now - win.at >= 450) {
            const dt = (now - win.at) / 1000;
            const instant = dt > 0 ? Math.max(0, (job.received - win.bytes) / dt) : 0;
            win.rate = win.rate > 0 ? (win.rate * 0.45 + instant * 0.55) : instant;
            win.at = now;
            win.bytes = job.received;
            job.speedBytesPerSec = Math.round(win.rate);
          }
          this.emitProgressCoalesced();
          callback(null, chunk);
        },
      });
      await pipeline(Readable.fromWeb(response.body), meter, output, { signal: controller.signal });
      if (!job.received || (!encoded && job.total && job.received < job.total)) throw new Error('下载文件不完整');
      fs.renameSync(temp, job.filePath);
      job.state = 'complete';
      job.speedBytesPerSec = 0;
      job.error = '';
      job.completedAt = Date.now();
    } catch (error) {
      output?.destroy();
      const meta = this.activeMeta.get(job.id);
      const isPause = (meta && meta.reason === 'pause') || job.state === 'paused';
      if (isPause) {
        job.state = 'paused';
        job.error = '';
        job.speedBytesPerSec = 0;
      } else if (controller.signal.aborted) {
        if (fs.existsSync(temp)) { try { fs.unlinkSync(temp); } catch (_) {} }
        job.state = 'cancelled';
        job.error = '已取消';
        job.speedBytesPerSec = 0;
      } else {
        job.sourceUrl = '';
        job.state = 'failed';
        job.error = (error && error.message) || '下载失败';
        job.speedBytesPerSec = 0;
      }
    } finally {
      this.active.delete(job.id);
      this.activeMeta.delete(job.id);
      this.speedWindows.delete(job.id);
      this.save(false);
      this.pumpQueue();
    }
  }

  dispose() {
    if (this.pendingEmitTimer) { clearTimeout(this.pendingEmitTimer); this.pendingEmitTimer = null; }
    if (this.saveTimer) { clearTimeout(this.saveTimer); this.saveTimer = null; }
    for (const [id, controller] of this.active.entries()) {
      const meta = this.activeMeta.get(id);
      if (meta) meta.reason = 'pause';
      controller.abort();
    }
    this.persistNow();
  }
}

module.exports = { MusicDownloads };
