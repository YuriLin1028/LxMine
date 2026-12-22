/* Public artwork and lyrics for the identified recording. Playback remains with the user's source. */
(function (root) {
  'use strict';
  const cache = new Map();
  const coverCache = new Map();
  const decode = text => String(text || '')
    .replace(/&#(\d+);/g, (_, code) => String.fromCodePoint(Number(code)))
    .replace(/&#x([0-9a-f]+);/gi, (_, code) => String.fromCodePoint(parseInt(code, 16)))
    .replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>');
  const cover = value => {
    const raw = decode(value).trim().replace('{size}', '400').replace(/^\/\//, 'https://').replace(/^http:/, 'https:');
    return /^https?:\/\//i.test(raw) || /^data:image\//i.test(raw) || /^file:\/\//i.test(raw) ? raw : '';
  };
  const hasLyrics = value => /\[\d{1,3}:\d{2}|\[\d+,\d+\]/.test(value || '');
  const hasWordTiming = value => /\[\d+,\d+\]\s*(?:<\d+,\d+|\(\d+,\d+)|\[\d{1,3}:\d{2}[.:]\d{1,3}\][^[\n]*<-?\d+,\d+(?:,\d+)?>|\[\d+,\d+\][^[\n]*\(\d+,\d+\)/.test(value || '');
  const isInstrumentalText = value => /纯音乐[，,\s]*请欣赏|此歌曲为没有填词的纯音乐|纯音乐无歌词|instrumental/i.test(String(value || ''));
  const INSTRUMENTAL_LRC = '[00:00.00]纯音乐，请欣赏';

  function stripLyricTags(raw) {
    return String(raw || '')
      .replace(/\[[^\]]*\]/g, ' ')
      .replace(/[<(]\d+,\d+(?:,\d+)?[>)]/g, '')
      .replace(/<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>/g, '')
      .trim();
  }
  function isForeignLyric(raw) {
    const plain = stripLyricTags(raw);
    if (!plain) return false;
    const kana = (plain.match(/[\u3040-\u30ff]/g) || []).length;
    const hangul = (plain.match(/[\uac00-\ud7af]/g) || []).length;
    if (kana >= 4 || hangul >= 4) return true;
    const latin = (plain.match(/[A-Za-z]/g) || []).length;
    const cjk = (plain.match(/[\u4e00-\u9fff]/g) || []).length;
    const cyrillic = (plain.match(/[\u0400-\u04ff]/g) || []).length;
    if (cyrillic >= 6) return true;
    return latin >= 24 && latin > cjk * 1.4;
  }
  function needsRomajiScript(raw) {
    const plain = stripLyricTags(raw);
    if (!plain) return false;
    const kana = (plain.match(/[\u3040-\u30ff]/g) || []).length;
    const hangul = (plain.match(/[\uac00-\ud7af]/g) || []).length;
    if (kana >= 3 || hangul >= 3) return true;
    // Only trigger Cantonese Jyutping upstream lookup for genuine Cantonese text, not every Mandarin song.
    const cantonese = (plain.match(/[唔係嘅啲咗喺冇佢咁點咩搵睇講俾嚟緊啩喎㗎嘞囉乜嘢]/g) || []).length;
    return cantonese >= 2;
  }

  function formatMsTag(timeMs) {
    const ms = Math.max(0, Math.round(Number(timeMs) || 0));
    const m = String(Math.floor(ms / 60000)).padStart(2, '0');
    const s = String(Math.floor(ms / 1000) % 60).padStart(2, '0');
    const frac = String(ms % 1000).padStart(3, '0');
    return '[' + m + ':' + s + '.' + frac + ']';
  }

  function base64ToBytes(raw) {
    const cleaned = String(raw || '').replace(/\s+/g, '');
    if (!cleaned) return new Uint8Array(0);
    try {
      if (typeof Buffer !== 'undefined') return new Uint8Array(Buffer.from(cleaned, 'base64'));
    } catch (_) {}
    try {
      const bin = atob(cleaned);
      const out = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
      return out;
    } catch (_) {}
    return new Uint8Array(0);
  }

  function hexToBytes(raw) {
    const cleaned = String(raw || '').trim();
    if (!cleaned || cleaned.length % 2 !== 0 || !/^[0-9a-fA-F]+$/.test(cleaned)) return new Uint8Array(0);
    const out = new Uint8Array(cleaned.length >> 1);
    for (let i = 0; i < out.length; i++) out[i] = parseInt(cleaned.slice(i * 2, i * 2 + 2), 16);
    return out;
  }

  async function inflateUtf8(bytes) {
    if (!bytes || !bytes.length) return '';
    if (typeof require === 'function') {
      try {
        const zlib = require('zlib');
        const out = zlib.inflateSync(Buffer.from(bytes), { finishFlush: zlib.constants.Z_SYNC_FLUSH });
        return out.toString('utf8');
      } catch (_) {}
    }
    if (typeof DecompressionStream === 'function') {
      try {
        const ds = new DecompressionStream('deflate');
        const writer = ds.writable.getWriter();
        writer.write(bytes).catch(() => {});
        writer.close().catch(() => {});
        const reader = ds.readable.getReader();
        const chunks = [];
        try {
          while (true) {
            const step = await reader.read();
            if (step.done) break;
            if (step.value && step.value.length) chunks.push(step.value);
          }
        } catch (_) {}
        const total = chunks.reduce((sum, c) => sum + c.length, 0);
        if (total > 0) {
          const merged = new Uint8Array(total);
          let off = 0;
          for (const c of chunks) { merged.set(c, off); off += c.length; }
          return new TextDecoder('utf-8').decode(merged);
        }
      } catch (_) {}
    }
    return '';
  }

  // QQ Music QRC 3DES-ECB decryption (non-standard S2[23]=15, S4[53]=10 and 32-bit half-word byte order,
  // matching upstream lyswhut/lx-music-desktop qrcDecode.js, Apache-2.0).
  const QRC_SBOX = [
    [14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7,0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0,15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13],
    [15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10,3,13,4,7,15,2,8,15,12,0,1,10,6,9,11,5,0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15,13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9],
    [10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8,13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7,1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12],
    [7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15,13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4,3,15,0,6,10,10,13,8,9,4,5,11,12,7,2,14],
    [2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9,14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14,11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3],
    [12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11,10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6,4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13],
    [4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1,13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2,6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12],
    [13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7,1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8,2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11]
  ];
  const QRC_KEY_SHIFT = [1,1,2,2,2,2,2,2,1,2,2,2,2,2,2,1];
  const QRC_PERM_C = [56,48,40,32,24,16,8,0,57,49,41,33,25,17,9,1,58,50,42,34,26,18,10,2,59,51,43,35];
  const QRC_PERM_D = [62,54,46,38,30,22,14,6,61,53,45,37,29,21,13,5,60,52,44,36,28,20,12,4,27,19,11,3];
  const QRC_KEY_COMP = [13,16,10,23,0,4,2,27,14,5,20,9,22,18,11,3,25,7,15,6,26,19,12,1,40,51,30,36,46,54,29,39,50,44,32,47,43,48,38,55,33,52,45,41,49,35,28,31];
  const QRC_KEY_BYTES = new Uint8Array([0x21,0x40,0x23,0x29,0x28,0x2a,0x24,0x25,0x31,0x32,0x33,0x5a,0x58,0x43,0x21,0x40,0x21,0x40,0x23,0x29,0x28,0x4e,0x48,0x4c]);
  const qBit = (a, b, c) => (((a[((b / 32) | 0) * 4 + 3 - (((b % 32) / 8) | 0)] >>> (7 - (b % 8))) & 1) << c) >>> 0;
  const qBitR = (a, b, c) => (((a >>> (31 - b)) & 1) << c) >>> 0;
  const qBitL = (a, b, c) => (((((a << b) >>> 0) & 0x80000000) >>> 0) >>> c) >>> 0;
  const qSboxBit = a => (a & 32) | ((a & 31) >>> 1) | ((a & 1) << 4);
  function qDesSchedule(key, decrypt) {
    const sched = Array.from({ length: 16 }, () => new Uint8Array(6));
    let c = 0, d = 0;
    for (let i = 0; i < 28; i++) {
      c = (c | qBit(key, QRC_PERM_C[i], 31 - i)) >>> 0;
      d = (d | qBit(key, QRC_PERM_D[i], 31 - i)) >>> 0;
    }
    for (let i = 0; i < 16; i++) {
      const sh = QRC_KEY_SHIFT[i];
      c = ((((c << sh) >>> 0) | (c >>> (28 - sh))) & 0xFFFFFFF0) >>> 0;
      d = ((((d << sh) >>> 0) | (d >>> (28 - sh))) & 0xFFFFFFF0) >>> 0;
      const idx = decrypt ? 15 - i : i;
      for (let j = 0; j < 24; j++) sched[idx][(j / 8) | 0] |= qBitR(c, QRC_KEY_COMP[j], 7 - (j % 8));
      for (let j = 24; j < 48; j++) sched[idx][(j / 8) | 0] |= qBitR(d, QRC_KEY_COMP[j] - 27, 7 - (j % 8));
    }
    return sched;
  }
  function qDesF(state, key) {
    const t1 = (
      qBitL(state, 31, 0) | (((state & 0xF0000000) >>> 0) >>> 1) | qBitL(state, 4, 5) |
      qBitL(state, 3, 6) | (((state & 0x0F000000) >>> 0) >>> 3) | qBitL(state, 8, 11) |
      qBitL(state, 7, 12) | (((state & 0x00F00000) >>> 0) >>> 5) | qBitL(state, 12, 17) |
      qBitL(state, 11, 18) | (((state & 0x000F0000) >>> 0) >>> 7) | qBitL(state, 16, 23)
    ) >>> 0;
    const t2 = (
      qBitL(state, 15, 0) | (((state & 0x0000F000) << 15) >>> 0) | qBitL(state, 20, 5) |
      qBitL(state, 19, 6) | (((state & 0x00000F00) << 13) >>> 0) | qBitL(state, 24, 11) |
      qBitL(state, 23, 12) | (((state & 0x000000F0) << 11) >>> 0) | qBitL(state, 28, 17) |
      qBitL(state, 27, 18) | (((state & 0x0000000F) << 9) >>> 0) | qBitL(state, 0, 23)
    ) >>> 0;
    const lrg = [
      ((t1 >>> 24) & 0xFF) ^ key[0], ((t1 >>> 16) & 0xFF) ^ key[1], ((t1 >>> 8) & 0xFF) ^ key[2],
      ((t2 >>> 24) & 0xFF) ^ key[3], ((t2 >>> 16) & 0xFF) ^ key[4], ((t2 >>> 8) & 0xFF) ^ key[5]
    ];
    const s = (
      (QRC_SBOX[0][qSboxBit(lrg[0] >>> 2)] << 28) |
      (QRC_SBOX[1][qSboxBit(((lrg[0] & 0x03) << 4) | (lrg[1] >>> 4))] << 24) |
      (QRC_SBOX[2][qSboxBit(((lrg[1] & 0x0F) << 2) | (lrg[2] >>> 6))] << 20) |
      (QRC_SBOX[3][qSboxBit(lrg[2] & 0x3F)] << 16) |
      (QRC_SBOX[4][qSboxBit(lrg[3] >>> 2)] << 12) |
      (QRC_SBOX[5][qSboxBit(((lrg[3] & 0x03) << 4) | (lrg[4] >>> 4))] << 8) |
      (QRC_SBOX[6][qSboxBit(((lrg[4] & 0x0F) << 2) | (lrg[5] >>> 6))] << 4) |
      QRC_SBOX[7][qSboxBit(lrg[5] & 0x3F)]
    ) >>> 0;
    return (
      qBitL(s, 15, 0) | qBitL(s, 6, 1) | qBitL(s, 19, 2) | qBitL(s, 20, 3) |
      qBitL(s, 28, 4) | qBitL(s, 11, 5) | qBitL(s, 27, 6) | qBitL(s, 16, 7) |
      qBitL(s, 0, 8) | qBitL(s, 14, 9) | qBitL(s, 22, 10) | qBitL(s, 25, 11) |
      qBitL(s, 4, 12) | qBitL(s, 17, 13) | qBitL(s, 30, 14) | qBitL(s, 9, 15) |
      qBitL(s, 1, 16) | qBitL(s, 7, 17) | qBitL(s, 23, 18) | qBitL(s, 13, 19) |
      qBitL(s, 31, 20) | qBitL(s, 26, 21) | qBitL(s, 2, 22) | qBitL(s, 8, 23) |
      qBitL(s, 18, 24) | qBitL(s, 12, 25) | qBitL(s, 29, 26) | qBitL(s, 5, 27) |
      qBitL(s, 21, 28) | qBitL(s, 10, 29) | qBitL(s, 3, 30) | qBitL(s, 24, 31)
    ) >>> 0;
  }
  function qDesCrypt(input, sched, out) {
    let s0 = (
      qBit(input, 57, 31) | qBit(input, 49, 30) | qBit(input, 41, 29) | qBit(input, 33, 28) |
      qBit(input, 25, 27) | qBit(input, 17, 26) | qBit(input, 9, 25) | qBit(input, 1, 24) |
      qBit(input, 59, 23) | qBit(input, 51, 22) | qBit(input, 43, 21) | qBit(input, 35, 20) |
      qBit(input, 27, 19) | qBit(input, 19, 18) | qBit(input, 11, 17) | qBit(input, 3, 16) |
      qBit(input, 61, 15) | qBit(input, 53, 14) | qBit(input, 45, 13) | qBit(input, 37, 12) |
      qBit(input, 29, 11) | qBit(input, 21, 10) | qBit(input, 13, 9) | qBit(input, 5, 8) |
      qBit(input, 63, 7) | qBit(input, 55, 6) | qBit(input, 47, 5) | qBit(input, 39, 4) |
      qBit(input, 31, 3) | qBit(input, 23, 2) | qBit(input, 15, 1) | qBit(input, 7, 0)
    ) >>> 0;
    let s1 = (
      qBit(input, 56, 31) | qBit(input, 48, 30) | qBit(input, 40, 29) | qBit(input, 32, 28) |
      qBit(input, 24, 27) | qBit(input, 16, 26) | qBit(input, 8, 25) | qBit(input, 0, 24) |
      qBit(input, 58, 23) | qBit(input, 50, 22) | qBit(input, 42, 21) | qBit(input, 34, 20) |
      qBit(input, 26, 19) | qBit(input, 18, 18) | qBit(input, 10, 17) | qBit(input, 2, 16) |
      qBit(input, 60, 15) | qBit(input, 52, 14) | qBit(input, 44, 13) | qBit(input, 36, 12) |
      qBit(input, 28, 11) | qBit(input, 20, 10) | qBit(input, 12, 9) | qBit(input, 4, 8) |
      qBit(input, 62, 7) | qBit(input, 54, 6) | qBit(input, 46, 5) | qBit(input, 38, 4) |
      qBit(input, 30, 3) | qBit(input, 22, 2) | qBit(input, 14, 1) | qBit(input, 6, 0)
    ) >>> 0;
    for (let i = 0; i < 15; i++) {
      const prev = s1;
      s1 = (qDesF(s1, sched[i]) ^ s0) >>> 0;
      s0 = prev;
    }
    s0 = (qDesF(s1, sched[15]) ^ s0) >>> 0;
    out[3] = (qBitR(s1,7,7)|qBitR(s0,7,6)|qBitR(s1,15,5)|qBitR(s0,15,4)|qBitR(s1,23,3)|qBitR(s0,23,2)|qBitR(s1,31,1)|qBitR(s0,31,0)) & 0xff;
    out[2] = (qBitR(s1,6,7)|qBitR(s0,6,6)|qBitR(s1,14,5)|qBitR(s0,14,4)|qBitR(s1,22,3)|qBitR(s0,22,2)|qBitR(s1,30,1)|qBitR(s0,30,0)) & 0xff;
    out[1] = (qBitR(s1,5,7)|qBitR(s0,5,6)|qBitR(s1,13,5)|qBitR(s0,13,4)|qBitR(s1,21,3)|qBitR(s0,21,2)|qBitR(s1,29,1)|qBitR(s0,29,0)) & 0xff;
    out[0] = (qBitR(s1,4,7)|qBitR(s0,4,6)|qBitR(s1,12,5)|qBitR(s0,12,4)|qBitR(s1,20,3)|qBitR(s0,20,2)|qBitR(s1,28,1)|qBitR(s0,28,0)) & 0xff;
    out[7] = (qBitR(s1,3,7)|qBitR(s0,3,6)|qBitR(s1,11,5)|qBitR(s0,11,4)|qBitR(s1,19,3)|qBitR(s0,19,2)|qBitR(s1,27,1)|qBitR(s0,27,0)) & 0xff;
    out[6] = (qBitR(s1,2,7)|qBitR(s0,2,6)|qBitR(s1,10,5)|qBitR(s0,10,4)|qBitR(s1,18,3)|qBitR(s0,18,2)|qBitR(s1,26,1)|qBitR(s0,26,0)) & 0xff;
    out[5] = (qBitR(s1,1,7)|qBitR(s0,1,6)|qBitR(s1,9,5)|qBitR(s0,9,4)|qBitR(s1,17,3)|qBitR(s0,17,2)|qBitR(s1,25,1)|qBitR(s0,25,0)) & 0xff;
    out[4] = (qBitR(s1,0,7)|qBitR(s0,0,6)|qBitR(s1,8,5)|qBitR(s0,8,4)|qBitR(s1,16,3)|qBitR(s0,16,2)|qBitR(s1,24,1)|qBitR(s0,24,0)) & 0xff;
  }
  let qrcDecryptSched = null;
  async function decodeQrcHex(hexData) {
    const encrypted = hexToBytes(hexData);
    if (!encrypted.length || encrypted.length < 8) return '';
    if (!qrcDecryptSched) {
      qrcDecryptSched = [
        qDesSchedule(QRC_KEY_BYTES.subarray(16, 24), true),
        qDesSchedule(QRC_KEY_BYTES.subarray(8, 16), false),
        qDesSchedule(QRC_KEY_BYTES.subarray(0, 8), true)
      ];
    }
    const tmp = new Uint8Array(8);
    const out = new Uint8Array(8);
    for (let i = 0; i + 8 <= encrypted.length; i += 8) {
      qDesCrypt(encrypted.subarray(i, i + 8), qrcDecryptSched[0], tmp);
      qDesCrypt(tmp, qrcDecryptSched[1], out);
      qDesCrypt(out, qrcDecryptSched[2], tmp);
      encrypted.set(tmp, i);
    }
    return await inflateUtf8(encrypted);
  }
  function extractQrcContent(raw) {
    const text = String(raw || '').trim();
    if (!text) return '';
    const match = text.match(/LyricContent="([\s\S]*?)"\s*\/>/);
    if (match) return decode(match[1]);
    return decode(text);
  }
  function parseQrcToLrc(raw, includeWords) {
    const content = extractQrcContent(raw).replace(/\r/g, '');
    if (!content) return '';
    const out = [];
    for (const rawLine of content.split('\n')) {
      const line = rawLine.trim();
      if (!line || /^\[kana:/i.test(line)) continue;
      const qm = line.match(/^\[(\d+),(\d+)\](.*)$/);
      if (qm) {
        const lineStart = parseInt(qm[1], 10);
        const tag = formatMsTag(lineStart);
        const body = qm[3];
        if (includeWords && /\(\d+,\d+\)/.test(body)) {
          let built = '';
          const wordRe = /([\s\S]*?)\((\d+),(\d+)\)/g;
          let wm;
          while ((wm = wordRe.exec(body)) !== null) {
            const wText = wm[1];
            const wStart = parseInt(wm[2], 10);
            const wDur = parseInt(wm[3], 10);
            if (!wText) continue;
            built += '<' + Math.max(0, wStart - lineStart) + ',' + Math.max(0, wDur) + '>' + wText;
          }
          if (built) {
            out.push(tag + built);
            continue;
          }
        }
        const plain = body.replace(/\(\d+,\d+\)/g, '').trim();
        if (plain) out.push(tag + plain);
        continue;
      }
      if (/^\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\]/.test(line)) {
        out.push(line);
      }
    }
    return out.join('\n');
  }

  // Kugou KRC decryptor (4-byte "krc1" header + 16-byte XOR key + zlib inflate + [language:...] JSON).
  const KRC_KEY = [64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105];
  async function decodeKrcBundle(base64Content) {
    const raw = base64ToBytes(base64Content);
    if (raw.length <= 4) return { lyric: '', tlyric: '', romalrc: '' };
    const xored = new Uint8Array(raw.length - 4);
    for (let i = 4; i < raw.length; i++) xored[i - 4] = raw[i] ^ KRC_KEY[(i - 4) % 16];
    const krcText = (await inflateUtf8(xored)).replace(/\r/g, '');
    if (!krcText) return { lyric: '', tlyric: '', romalrc: '' };
    let langTrans = null;
    let langRoma = null;
    const langMatch = krcText.match(/\[language:([^\]]+)\]/);
    if (langMatch) {
      try {
        const langJson = JSON.parse(decodeBase64Utf8(langMatch[1]));
        const items = Array.isArray(langJson && langJson.content) ? langJson.content : [];
        for (const item of items) {
          if (!item || !Array.isArray(item.lyricContent)) continue;
          if (item.type === 1 && !langTrans) langTrans = item.lyricContent;
          else if (item.type === 0 && !langRoma) langRoma = item.lyricContent;
        }
      } catch (_) {}
    }
    const lyricLines = [];
    const transLines = [];
    const romaLines = [];
    let rowIdx = 0;
    for (const rawLine of krcText.split('\n')) {
      const line = rawLine.trim();
      const km = line.match(/^\[(\d+),(\d+)\](.*)$/);
      if (!km) continue;
      const lineStart = parseInt(km[1], 10);
      const tag = formatMsTag(lineStart);
      const body = km[3];
      const normalizedWords = body.replace(/<(\d+),(\d+),\d+>/g, '<$1,$2>');
      const plain = normalizedWords.replace(/<\d+,\d+>/g, '').trim();
      if (plain) lyricLines.push(tag + normalizedWords);
      if (langTrans && rowIdx < langTrans.length) {
        const tRow = Array.isArray(langTrans[rowIdx]) ? langTrans[rowIdx].join('').trim() : String(langTrans[rowIdx] || '').trim();
        if (tRow) transLines.push(tag + tRow);
      }
      if (langRoma && rowIdx < langRoma.length) {
        const rRow = Array.isArray(langRoma[rowIdx]) ? langRoma[rowIdx].join(' ').replace(/\s{2,}/g, ' ').trim() : String(langRoma[rowIdx] || '').trim();
        if (rRow) romaLines.push(tag + rRow);
      }
      rowIdx++;
    }
    return {
      lyric: lyricLines.join('\n'),
      tlyric: transLines.join('\n'),
      romalrc: romaLines.join('\n')
    };
  }

  function decodeBase64Utf8(raw) {
    const cleaned = String(raw || '').replace(/\s+/g, '');
    if (!cleaned) return '';
    try {
      if (typeof Buffer !== 'undefined') return Buffer.from(cleaned, 'base64').toString('utf8');
    } catch (_) {}
    try {
      return new TextDecoder().decode(Uint8Array.from(atob(cleaned), ch => ch.charCodeAt(0)));
    } catch (_) {}
    return '';
  }

  function lyricText(value) {
    const text = decode(value);
    if (!text) return '';
    if (hasLyrics(text)) return text;
    if (isInstrumentalText(text)) return INSTRUMENTAL_LRC;
    const decoded = decode(decodeBase64Utf8(text));
    if (hasLyrics(decoded)) return decoded;
    if (isInstrumentalText(decoded)) return INSTRUMENTAL_LRC;
    return text;
  }

  function unwrapJsonp(payload) {
    if (typeof payload !== 'string') return payload || {};
    const trimmed = payload.trim().replace(/^[a-zA-Z0-9_$]+\(([\s\S]*)\)\s*;?$/, '$1');
    try { return JSON.parse(trimmed); } catch (_) { return {}; }
  }

  function withBudget(promise, ms, fallbackValue) {
    let timer = null;
    return Promise.race([
      Promise.resolve(promise).finally(() => { if (timer) { clearTimeout(timer); timer = null; } }),
      new Promise(resolve => { timer = setTimeout(() => { timer = null; resolve(fallbackValue); }, ms); })
    ]);
  }

  async function safeJson(io, url, options) {
    let lastErr = null;
    for (let attempt = 0; attempt < 2; attempt++) {
      let timer = null;
      try {
        const raw = await Promise.race([
          io.json(url, options).finally(() => { if (timer) { clearTimeout(timer); timer = null; } }),
          new Promise((_, reject) => { timer = setTimeout(() => { timer = null; reject(new Error('HTTP timeout')); }, 3600); })
        ]);
        return unwrapJsonp(raw);
      } catch (err) {
        if (timer) { clearTimeout(timer); timer = null; }
        lastErr = err;
        const msg = String((err && err.message) || err || '');
        const nonRetryable = /\b(?:HTTP\s*)?(?:400|401|403|404|405|410|422)\b/i.test(msg) || /Unexpected token|JSON|timeout/i.test(msg);
        if (attempt === 0 && !nonRetryable) await new Promise(r => setTimeout(r, 150));
        else break;
      }
    }
    throw lastErr;
  }

  function cleanAuxLrc(raw) {
    if (!hasLyrics(raw)) return '';
    const kept = [];
    for (const line of String(raw).split(/\r?\n/)) {
      if (/^\[kana:/i.test(line.trim())) continue;
      const cleaned = line
        .replace(/\((\d+),(\d+)(?:,\d+)?\)/g, '')
        .replace(/<-?\d+,-?\d+(?:,\d+)?>/g, '')
        .replace(/(\])\s+/, '$1')
        .replace(/\s{2,}/g, ' ')
        .trimEnd();
      const body = cleaned.replace(/\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\]/g, '').replace(/\[\d+,\d+\]/g, '').trim();
      if (!body || /^[\/\\\-—–_~·•\s]+$/.test(body)) continue;
      kept.push(cleaned);
    }
    return kept.join('\n');
  }

  function cleanKeyword(song) {
    const name = String(song.name || '').replace(/\((?:live|现场|伴奏|remix|dj[^)]*)\)/gi, '').trim();
    const singer = String(song.singer || '').replace(/未知歌手|本地文件/g, '').split(/[、,&/;，]/)[0].trim();
    return [name, singer].filter(Boolean).join(' ').trim();
  }

  async function platformCoverOnly(song, io, matching) {
    const existing = cover(song.coverUrl);
    if (existing) return existing;
    const id = encodeURIComponent(song.id);
    if (song.source === 'wy') {
      try {
        const data = await safeJson(io, 'https://music.163.com/api/song/detail?ids=' + encodeURIComponent(JSON.stringify([song.id])) + '&id=' + id, { headers: { Referer: 'https://music.163.com/' } });
        const found = cover(data.songs?.[0]?.al?.picUrl || data.songs?.[0]?.album?.picUrl);
        if (found) return found;
      } catch (_) {}
    } else if (song.source === 'kw') {
      try {
        const data = await safeJson(io, 'https://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=' + id, { headers: { Referer: 'https://m.kuwo.cn/' } });
        const found = cover(data.data?.songinfo?.pic || data.data?.songinfo?.albumpic);
        if (found) return found;
      } catch (_) {}
      if (matching?.findMatchingSong) {
        try {
          const cand = await matching.findMatchingSong(song, io, ['kw']);
          const found = cover(cand?.coverUrl);
          if (found) return found;
        } catch (_) {}
      }
    } else if (song.source === 'tx') {
      try {
        const detailId = /^\d+$/.test(song.id) ? { song_id: Number(song.id) } : { song_mid: song.id };
        const data = await safeJson(io, 'https://u.y.qq.com/cgi-bin/musicu.fcg?data=' + encodeURIComponent(JSON.stringify({ req_0: { module: 'music.pf_song_detail_svr', method: 'get_song_detail_yqq', param: { ...detailId, song_type: 0 } } })), { headers: { Referer: 'https://y.qq.com/' } });
        const album = data.req_0?.data?.track_info?.album?.mid || data.req_0?.data?.track_info?.album?.pmid;
        if (album) return 'https://y.gtimg.cn/music/photo_new/T002R500x500M000' + album + '.jpg';
      } catch (_) {}
    } else if (song.source === 'kg' && matching?.findMatchingSong) {
      try {
        const cand = await matching.findMatchingSong(song, io, ['kg']);
        const found = cover(cand?.coverUrl);
        if (found) return found;
      } catch (_) {}
    }
    return '';
  }

  const IGNORED_ARTISTS = new Set([
    '未知歌手', '未知艺人', '未知', '本地文件', '群星', '佚名', '华语群星', '欧美群星',
    'variousartists', 'various', 'unknown', 'unknownartist'
  ]);
  function normMatchText(value) {
    return decode(value).normalize('NFKC').toLowerCase().replace(/[\s·・]/g, '').replace(/[（]/g, '(').replace(/[）]/g, ')');
  }
  function normCoreTitle(value) {
    return normMatchText(value)
      .replace(/\((?:live|现场[^)]*|伴奏|inst\.?|instrumental|remix|dj[^)]*|国语[^)]*|粤语[^)]*|原版|正式版|电影[^)]*|电视剧[^)]*|动画[^)]*|游戏[^)]*|片头[^)]*|片尾[^)]*|插曲|主题曲|推广曲|宣传曲|ost|acoustic|version|ver\.?)\)/gi, '')
      .replace(/【(?:live|现场[^】]*|伴奏|电影[^】]*|电视剧[^】]*|ost|主题曲|插曲|片尾曲)】/gi, '')
      .replace(/-(?:live|现场版?|伴奏|remix|inst\.?)$/gi, '')
      .replace(/[^\p{L}\p{N}]/gu, '');
  }
  function normArtistTokens(value) {
    const preSplit = decode(value).replace(/(?:\s+|\()(?:featuring|feat|ft|with|vs)\.?(?:\s+|\))/gi, ',');
    return normMatchText(preSplit)
      .split(/[、,&/;，/|]+/)
      .map(part => part.replace(/\([^)]*\)/g, '').replace(/^[a-z.]+(?=[\u4e00-\u9fff])/i, '').replace(/[^\p{L}\p{N}]/gu, ''))
      .filter(part => part && !IGNORED_ARTISTS.has(part));
  }
  function hasArtistOverlapLocal(origArtists, candArtists) {
    if (!origArtists.length || !candArtists.length) return false;
    return origArtists.some(a => candArtists.some(b => {
      if (a === b) return true;
      const minLen = Math.min(a.length, b.length);
      const hasCjk = /[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]/.test(a) || /[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]/.test(b);
      if (hasCjk ? minLen >= 2 : minLen >= 4) {
        return a.includes(b) || b.includes(a);
      }
      return false;
    }));
  }
  function extractLrcTimestampsMs(raw) {
    const times = [];
    for (const line of String(raw || '').split(/\r?\n/)) {
      const lx = line.match(/^\[(\d+),(\d+)\](.*)$/);
      if (lx) {
        const body = lx[3].replace(/[<(]\d+,\d+(?:,\d+)?[>)]/g, '').trim();
        if (body && !/^(?:作词|作曲|编曲|制作人|混音|母带|出品)\s*[:：]/.test(body)) times.push(Number(lx[1]));
        continue;
      }
      const m = line.match(/^\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\](.*)$/);
      if (m) {
        const body = m[4].replace(/<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>/g, '').replace(/<-?\d+,-?\d+>/g, '').trim();
        if (!body || /^(?:作词|作曲|编曲|制作人|混音|母带|出品)\s*[:：]/.test(body)) continue;
        const min = Number(m[1]);
        const sec = Number(m[2]);
        const frac = m[3] ? Number(String(m[3]).padEnd(3, '0').slice(0, 3)) : 0;
        times.push(min * 60000 + sec * 1000 + frac);
      }
    }
    return times.sort((a, b) => a - b);
  }
  function isLyricConsistentWithSong(rawLrc, song) {
    if (!hasLyrics(rawLrc) || !song) return false;
    const text = String(rawLrc || '');
    const tiMatch = text.match(/\[ti\s*:\s*([^\]]+)\]/i);
    const arMatch = text.match(/\[ar\s*:\s*([^\]]+)\]/i);
    const origTitleCore = normCoreTitle(song.name || '');
    const origArtists = normArtistTokens(song.singer || song.artist || '');
    if (arMatch && origArtists.length) {
      const lrcArtists = normArtistTokens(arMatch[1]);
      if (lrcArtists.length && !hasArtistOverlapLocal(origArtists, lrcArtists)) {
        return false;
      }
    }
    if (tiMatch && origTitleCore) {
      const lrcTitleRaw = decode(tiMatch[1]).trim();
      // Some LRC files put "歌手 - 歌名" inside [ti:...]; check both whole and split parts.
      const parts = lrcTitleRaw.split(/\s*-\s*/).map(normCoreTitle).filter(Boolean);
      const fullCore = normCoreTitle(lrcTitleRaw);
      const candidates = [fullCore, ...parts].filter(Boolean);
      if (candidates.length) {
        const ok = candidates.some(c => c === origTitleCore || (Math.min(c.length, origTitleCore.length) >= 3 && (c.includes(origTitleCore) || origTitleCore.includes(c))));
        if (!ok) return false;
      }
    }
    const durMs = Number(song.durationMs || song.duration || 0) || 0;
    if (durMs >= 60000) {
      const times = extractLrcTimestampsMs(text);
      if (times.length >= 4) {
        const lastTime = times[times.length - 1];
        // Reject lyrics from a completely different-length recording (e.g. 5:30 song on a 2:50 track).
        if (lastTime > durMs + 24000) return false;
      }
    }
    return true;
  }
  function lyricsTimelineCompatible(primaryLrc, secondaryLrc) {
    const a = extractLrcTimestampsMs(primaryLrc);
    const b = extractLrcTimestampsMs(secondaryLrc);
    if (a.length < 3 || b.length < 3) return true;
    const firstDiff = Math.abs(a[0] - b[0]);
    const lastDiff = Math.abs(a[a.length - 1] - b[b.length - 1]);
    if (firstDiff > 8000 && lastDiff > 8000) return false;
    let matchedWithin3s = 0;
    const sampleCount = Math.min(a.length, 12);
    for (let i = 0; i < sampleCount; i++) {
      const t = a[Math.floor((i * a.length) / sampleCount)];
      let best = Infinity;
      for (let j = 0; j < b.length; j++) {
        const d = Math.abs(b[j] - t);
        if (d < best) best = d;
      }
      if (best <= 2800) matchedWithin3s += 1;
    }
    return matchedWithin3s >= Math.ceil(sampleCount * 0.5);
  }
  function extractNormalizedLyricBodies(raw) {
    const out = [];
    for (const row of String(raw || '').split(/\r?\n/)) {
      const body = row
        .replace(/\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\]/g, '')
        .replace(/^\[\d+,\d+\]/, '')
        .replace(/[<(]\d+,\d+(?:,\d+)?[>)]/g, '')
        .replace(/<\d{1,3}:\d{2}(?:[.:]\d{1,3})?>/g, '')
        .replace(/<-?\d+,-?\d+>/g, '')
        .replace(/[^\p{L}\p{N}]/gu, '')
        .toLowerCase()
        .trim();
      if (body.length >= 2 && !/^(?:ti|ar|al|by|offset)/.test(body)) out.push(body);
    }
    return out;
  }
  function lyricsContentMatches(officialLrc, candidateLrc) {
    const a = extractNormalizedLyricBodies(officialLrc);
    const b = extractNormalizedLyricBodies(candidateLrc);
    if (!a.length || !b.length) return false;
    const setA = new Set(a);
    let hits = 0;
    const checkCount = Math.min(b.length, 16);
    for (let i = 0; i < checkCount; i++) {
      const line = b[Math.floor((i * b.length) / checkCount)];
      if (setA.has(line) || a.some(ref => ref.includes(line) || line.includes(ref))) hits += 1;
    }
    const requiredHits = Math.min(checkCount, Math.max(2, Math.ceil(checkCount * 0.5)));
    return hits >= requiredHits;
  }

  async function fetchKugouLyricBySearch(song, io, includeHash) {
    const keyword = cleanKeyword(song) || [song.name, song.singer].filter(Boolean).join(' ').trim();
    if (!keyword && !includeHash) return '';
    const rawHash = String(song.hash || (song.source === 'kg' ? song.id : '') || '').trim();
    const validHash = /^[0-9a-f]{32}$/i.test(rawHash) ? rawHash : '';
    const hashParam = (includeHash && validHash) ? '&hash=' + encodeURIComponent(validHash) : '';
    const data = await safeJson(io, 'https://lyrics.kugou.com/search?ver=1&man=yes&client=pc&keyword=' + encodeURIComponent(includeHash ? ([song.name, song.singer].filter(Boolean).join(' ').trim() || keyword) : keyword) + '&duration=' + (song.durationMs || 0) + hashParam);
    const candidates = Array.isArray(data.candidates) ? data.candidates.filter(item => item && item.id && item.accesskey) : [];
    if (!candidates.length) return '';

    const origCore = normCoreTitle(song.name || '');
    const origArtists = normArtistTokens(song.singer || song.artist || '');
    const origDur = Number(song.durationMs || 0) || 0;
    const origHasInst = /伴奏|inst\.?\b|instrumental|karaoke|纯音乐/i.test(song.name || '');

    let bestCand = null;
    let bestScore = -1;
    for (const item of candidates) {
      const candSongRaw = decode(item.song || '');
      const candSingerRaw = decode(item.singer || '');
      const candCore = normCoreTitle(candSongRaw);
      const candArtists = normArtistTokens(candSingerRaw);
      const candDur = Number(item.duration || 0) || 0;

      if (!origHasInst && /伴奏|inst\.?\b|instrumental|karaoke|卡拉ok/i.test(candSongRaw)) continue;
      if (origCore && candCore) {
        const sameCore = candCore === origCore
          || (Math.min(origCore.length, candCore.length) >= 4 && (candCore.startsWith(origCore) || origCore.startsWith(candCore)));
        if (!sameCore) continue;
      } else if (origCore && !candCore && !(includeHash && validHash)) {
        continue;
      }

      if (origArtists.length) {
        if (!candArtists.length && !(includeHash && validHash)) continue;
        if (candArtists.length && !hasArtistOverlapLocal(origArtists, candArtists)) continue;
      }

      if (origDur > 0 && candDur > 0 && Math.abs(origDur - candDur) > 10000) {
        continue;
      }

      let s = 50;
      if (origCore && candCore === origCore) s += 30;
      if (origArtists.length && candArtists.length && hasArtistOverlapLocal(origArtists, candArtists)) s += 35;
      if (origDur > 0 && candDur > 0) {
        const diff = Math.abs(origDur - candDur);
        if (diff <= 2500) s += 20;
        else if (diff <= 6000) s += 10;
      }
      s += Math.min(12, (Number(item.score) || 0) / 10);
      if (s > bestScore) {
        bestScore = s;
        bestCand = item;
      }
    }

    if (!bestCand) return { lyric: '', tlyric: '', romalrc: '' };
    const preferKrc = Number(bestCand.krctype) >= 1 && Number(bestCand.contenttype) !== 1;
    if (preferKrc) {
      try {
        const krcRes = await safeJson(io, 'https://lyrics.kugou.com/download?ver=1&client=pc&id=' + encodeURIComponent(bestCand.id) + '&accesskey=' + encodeURIComponent(bestCand.accesskey) + '&fmt=krc&charset=utf8');
        if (krcRes && krcRes.content) {
          const decoded = await decodeKrcBundle(krcRes.content);
          if (hasLyrics(decoded.lyric) && (decoded.lyric === INSTRUMENTAL_LRC || isLyricConsistentWithSong(decoded.lyric, song))) {
            return decoded;
          }
        }
      } catch (_) {}
    }
    const lyric = await safeJson(io, 'https://lyrics.kugou.com/download?ver=1&client=pc&id=' + encodeURIComponent(bestCand.id) + '&accesskey=' + encodeURIComponent(bestCand.accesskey) + '&fmt=lrc&charset=utf8');
    const decoded = lyricText(lyric.content);
    if (decoded && decoded !== INSTRUMENTAL_LRC && !isLyricConsistentWithSong(decoded, song)) return { lyric: '', tlyric: '', romalrc: '' };
    return { lyric: decoded, tlyric: '', romalrc: '' };
  }

  async function platformAssets(song, io, matching, isPrimaryId = false) {
    const id = encodeURIComponent(song.id);
    const assets = { coverUrl: cover(song.coverUrl), lyric: '', tlyric: '', romalrc: '', instrumental: false, exactIdMatch: false };
    if (song.source === 'wy') {
      const applyWyLyricData = (data) => {
        if (!data || typeof data !== 'object') return false;
        const rawLyric = data.yrc?.lyric || data.lrc?.lyric || '';
        const hasNew = hasLyrics(rawLyric) || Boolean(data.nolyric || data.pureMusic || isInstrumentalText(rawLyric));
        if (data.nolyric || data.pureMusic || isInstrumentalText(rawLyric)) {
          assets.instrumental = true;
          assets.lyric = hasLyrics(rawLyric) ? rawLyric : INSTRUMENTAL_LRC;
          if (isPrimaryId) assets.exactIdMatch = true;
        } else if (hasLyrics(rawLyric) && (!hasLyrics(assets.lyric) || (hasWordTiming(rawLyric) && !hasWordTiming(assets.lyric)))) {
          assets.lyric = lyricText(rawLyric);
          if (isPrimaryId && hasLyrics(assets.lyric)) assets.exactIdMatch = true;
        }
        const candT = lyricText(data.ytlrc?.lyric || data.tlyric?.lyric || '');
        if (hasLyrics(candT) && !hasLyrics(assets.tlyric)) assets.tlyric = candT;
        const candR = lyricText(data.yromalrc?.lyric || data.romalrc?.lyric || '');
        if (hasLyrics(candR) && !hasLyrics(assets.romalrc)) assets.romalrc = candR;
        return hasNew;
      };
      await Promise.allSettled([
        !assets.coverUrl ? safeJson(io, 'https://music.163.com/api/song/detail?ids=' + encodeURIComponent(JSON.stringify([song.id])), { headers: { Referer: 'https://music.163.com/' } }).then(data => {
          assets.coverUrl = cover(data.songs?.[0]?.al?.picUrl || data.songs?.[0]?.album?.picUrl || assets.coverUrl);
        }) : Promise.resolve(),
        (async () => {
          try {
            const v1 = await safeJson(io, 'https://music.163.com/api/song/lyric/v1?id=' + id + '&lv=0&kv=0&tv=0&rv=0&yv=0&ytv=0&yrv=0', { headers: { Referer: 'https://music.163.com/' } });
            applyWyLyricData(v1);
          } catch (_) {}
          if ((!hasLyrics(assets.lyric) && !assets.instrumental) || (isForeignLyric(assets.lyric) && !hasLyrics(assets.tlyric)) || (needsRomajiScript(assets.lyric) && !hasLyrics(assets.romalrc))) {
            try {
              const legacy = await safeJson(io, 'https://music.163.com/api/song/lyric?id=' + id + '&lv=-1&kv=-1&tv=-1&rv=-1&yv=-1&ytv=-1&yrv=-1', { headers: { Referer: 'https://music.163.com/' } });
              applyWyLyricData(legacy);
            } catch (_) {}
          }
        })()
      ]);
    } else if (song.source === 'kw') {
      const data = await safeJson(io, 'https://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=' + id, { headers: { Referer: 'https://m.kuwo.cn/' } });
      assets.coverUrl = cover(data.data?.songinfo?.pic || data.data?.songinfo?.albumpic || assets.coverUrl);
      const lrclist = data.data?.lrclist || [];
      assets.lyric = lrclist.map(line => {
        const ms = Math.max(0, Math.round(Number(line.time) * 1000));
        return '[' + Math.floor(ms / 60000) + ':' + String(Math.floor(ms / 1000) % 60).padStart(2, '0') + '.' + String(ms % 1000).padStart(3, '0') + ']' + decode(line.lineLyric);
      }).join('\n');
      if (isInstrumentalText(assets.lyric)) {
        assets.instrumental = true;
        if (!hasLyrics(assets.lyric)) assets.lyric = INSTRUMENTAL_LRC;
      }
      if (isPrimaryId && (hasLyrics(assets.lyric) || assets.instrumental)) assets.exactIdMatch = true;
    } else if (song.source === 'tx') {
      const isNum = /^\d+$/.test(song.id);
      const detailId = isNum ? { song_id: Number(song.id) } : { song_mid: song.id };
      const qrcParam = isNum
        ? { songID: Number(song.id), crypt: 1, ct: 19, cv: 1873, interval: 0, lrc_t: 0, qrc: 1, qrc_t: 0, roma: 1, roma_t: 0, trans: 1, trans_t: 0, type: -1 }
        : { songMID: song.id, songID: 0, crypt: 1, ct: 19, cv: 1873, interval: 0, lrc_t: 0, qrc: 1, qrc_t: 0, roma: 1, roma_t: 0, trans: 1, trans_t: 0, type: -1 };
      await Promise.allSettled([
        !assets.coverUrl ? safeJson(io, 'https://u.y.qq.com/cgi-bin/musicu.fcg?data=' + encodeURIComponent(JSON.stringify({ req_0: { module: 'music.pf_song_detail_svr', method: 'get_song_detail_yqq', param: { ...detailId, song_type: 0 } } })), { headers: { Referer: 'https://y.qq.com/' } }).then(data => {
          const album = data.req_0?.data?.track_info?.album?.mid || data.req_0?.data?.track_info?.album?.pmid;
          if (album) assets.coverUrl = 'https://y.gtimg.cn/music/photo_new/T002R500x500M000' + album + '.jpg';
        }) : Promise.resolve(),
        safeJson(io, 'https://u.y.qq.com/cgi-bin/musicu.fcg?format=json&data=' + encodeURIComponent(JSON.stringify({
          comm: { ct: '19', cv: '1859', uin: '0' },
          req_1: { module: 'music.musichallSong.PlayLyricInfo', method: 'GetPlayLyricInfo', param: qrcParam }
        })), { headers: { Referer: 'https://y.qq.com/' } }).then(async (musicu) => {
          const info = musicu.req_1?.data;
          if (!info) return;
          if (info.lyric) {
            const rawL = /^[0-9a-fA-F]{16,}$/.test(String(info.lyric).trim()) ? await decodeQrcHex(info.lyric) : lyricText(info.lyric);
            const parsedL = parseQrcToLrc(rawL, true) || lyricText(rawL);
            if (hasLyrics(parsedL) || isInstrumentalText(parsedL)) {
              assets.lyric = parsedL;
              if (assets.lyric === INSTRUMENTAL_LRC || isInstrumentalText(assets.lyric)) assets.instrumental = true;
              if (isPrimaryId && (hasLyrics(assets.lyric) || assets.instrumental)) assets.exactIdMatch = true;
            }
          }
          if (info.trans) {
            const rawT = /^[0-9a-fA-F]{16,}$/.test(String(info.trans).trim()) ? await decodeQrcHex(info.trans) : lyricText(info.trans);
            const parsedT = parseQrcToLrc(rawT, false) || lyricText(rawT);
            if (hasLyrics(parsedT)) assets.tlyric = parsedT;
          }
          if (info.roma) {
            const rawR = /^[0-9a-fA-F]{16,}$/.test(String(info.roma).trim()) ? await decodeQrcHex(info.roma) : lyricText(info.roma);
            const parsedR = parseQrcToLrc(rawR, false) || lyricText(rawR);
            if (hasLyrics(parsedR)) assets.romalrc = parsedR;
          }
        })
      ]);
      if ((!hasLyrics(assets.lyric) && !assets.instrumental) || (isForeignLyric(assets.lyric) && !hasLyrics(assets.tlyric))) {
        try {
          const data = await safeJson(io, 'https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg?' + (isNum ? 'songid=' : 'songmid=') + id + '&format=json&inCharset=utf8&outCharset=utf-8&nobase64=1', { headers: { Referer: 'https://y.qq.com/' } });
          if (!hasLyrics(assets.lyric) && !assets.instrumental) {
            assets.lyric = lyricText(data.lyric);
            if (assets.lyric === INSTRUMENTAL_LRC || isInstrumentalText(assets.lyric)) assets.instrumental = true;
            if (isPrimaryId && (hasLyrics(assets.lyric) || assets.instrumental)) assets.exactIdMatch = true;
          }
          if (!hasLyrics(assets.tlyric)) assets.tlyric = lyricText(data.trans);
        } catch (_) {}
      }
    } else if (song.source === 'kg') {
      await Promise.allSettled([
        (async () => {
          let usedExactHash = true;
          let kgBundle = await fetchKugouLyricBySearch(song, io, true);
          if (!hasLyrics(kgBundle.lyric) && !isInstrumentalText(kgBundle.lyric) && song.name && /^[0-9a-f]{32}$/i.test(String(song.hash || song.id))) {
            usedExactHash = false;
            try { kgBundle = await fetchKugouLyricBySearch(song, io, false); } catch (_) {}
          }
          assets.lyric = kgBundle.lyric || '';
          if (hasLyrics(kgBundle.tlyric)) assets.tlyric = kgBundle.tlyric;
          if (hasLyrics(kgBundle.romalrc)) assets.romalrc = kgBundle.romalrc;
          if (assets.lyric === INSTRUMENTAL_LRC || isInstrumentalText(assets.lyric)) assets.instrumental = true;
          if (isPrimaryId && usedExactHash && (hasLyrics(assets.lyric) || assets.instrumental)) assets.exactIdMatch = true;
        })(),
        !assets.coverUrl && matching?.findMatchingSong ? matching.findMatchingSong(song, io, ['kg']).then(candidate => {
          assets.coverUrl = cover(candidate.coverUrl);
        }) : Promise.resolve()
      ]);
    }
    return assets;
  }

  function looksLikePureRomajiTrack(mainLrc, auxLrc) {
    const mainRows = extractNormalizedLyricBodies(mainLrc);
    const auxRows = extractNormalizedLyricBodies(auxLrc);
    if (mainRows.length < 3 || auxRows.length < 3) return false;
    const mainHasJpKr = mainRows.some(r => /[\u3040-\u30ff\uac00-\ud7af]/.test(r));
    if (!mainHasJpKr) return false;
    const auxHasCjk = auxRows.some(r => /[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]/.test(r));
    if (auxHasCjk) return false;
    const latinCount = auxRows.filter(r => /[a-z]{3,}/i.test(r)).length;
    return latinCount >= Math.ceil(auxRows.length * 0.7);
  }
  function normalizeAuxTracks(assets) {
    if (!assets || !hasLyrics(assets.lyric)) return;
    if (hasLyrics(assets.tlyric) && !hasLyrics(assets.romalrc) && looksLikePureRomajiTrack(assets.lyric, assets.tlyric)) {
      assets.romalrc = assets.tlyric;
      assets.tlyric = '';
    }
  }
  function applyFallback(assets, fallback, adoptPaired) {
    if (!assets.coverUrl && fallback.coverUrl) assets.coverUrl = cover(fallback.coverUrl);
    if (!hasLyrics(assets.lyric) && !assets.instrumental) {
      if (hasLyrics(fallback.lyric)) {
        assets.lyric = fallback.lyric;
        assets.tlyric = fallback.tlyric || assets.tlyric;
        assets.romalrc = fallback.romalrc || assets.romalrc;
        if (fallback.instrumental) assets.instrumental = true;
        normalizeAuxTracks(assets);
      } else if (fallback.instrumental) {
        assets.instrumental = true;
        assets.lyric = INSTRUMENTAL_LRC;
      }
      return;
    }
    const gainedTrans = !hasLyrics(assets.tlyric) && hasLyrics(fallback.tlyric);
    const gainedRoma = !hasLyrics(assets.romalrc) && hasLyrics(fallback.romalrc);
    const gainedWords = !hasWordTiming(assets.lyric) && hasWordTiming(fallback.lyric);
    if (gainedTrans || gainedRoma || gainedWords) {
      const hasFallbackMain = hasLyrics(fallback.lyric);
      const refLrc = hasFallbackMain ? fallback.lyric : (fallback.tlyric || fallback.romalrc);
      if (!lyricsTimelineCompatible(assets.lyric, refLrc)) return;
      if (hasFallbackMain && !lyricsContentMatches(assets.lyric, fallback.lyric)) return;
      if (gainedWords && hasFallbackMain) {
        assets.lyric = fallback.lyric;
      } else if (adoptPaired && !assets.exactIdMatch && hasFallbackMain && !hasLyrics(assets.tlyric) && !hasLyrics(assets.romalrc)) {
        assets.lyric = fallback.lyric;
      }
      if (gainedTrans) assets.tlyric = fallback.tlyric;
      if (gainedRoma) assets.romalrc = fallback.romalrc;
      normalizeAuxTracks(assets);
    }
  }

  function pickVerifiedNeteaseCover(song, wySongs) {
    if (!Array.isArray(wySongs) || !wySongs.length) return '';
    const origCore = normCoreTitle(song.name || '');
    const origArtists = normArtistTokens(song.singer || song.artist || '');
    for (const item of wySongs) {
      const pic = item?.al?.picUrl || item?.album?.picUrl;
      if (!pic) continue;
      const candCore = normCoreTitle(item?.name || '');
      if (origCore && candCore && candCore !== origCore) continue;
      const candSinger = (item?.ar || item?.artists || []).map(a => a?.name || '').join('、');
      const candArtists = normArtistTokens(candSinger);
      if (origArtists.length && candArtists.length && !hasArtistOverlapLocal(origArtists, candArtists)) continue;
      return cover(pic);
    }
    return '';
  }

  async function getCover(song, io, matching) {
    if (!song) return '';
    const existing = cover(song.coverUrl);
    if (existing) return existing;
    if (song.source === 'local') return '';
    const key = [song.source, song.id, song.name || '', song.singer || ''].join('|');
    const cached = coverCache.get(key);
    if (cached && cached.expires > Date.now()) return cached.promise;
    const pending = (async () => {
      let url = '';
      try { url = await platformCoverOnly(song, io, matching); } catch (_) {}
      if (!url && matching?.findMatchingSong) {
        const altSources = ['wy', 'tx', 'kg', 'kw'].filter(s => s !== song.source);
        try {
          url = await Promise.any(altSources.map(async (src) => {
            const cand = await matching.findMatchingSong(song, io, [src]);
            const found = cover(cand.coverUrl) || await platformCoverOnly(cand, io, matching);
            if (!found) throw new Error('no_cover');
            return found;
          }));
        } catch (_) {}
      }
      if (!url && matching?.searchPlatformCandidates) {
        try {
          const candidates = await matching.searchPlatformCandidates(song, io, ['wy', 'tx', 'kg', 'kw'], 3);
          for (const cand of candidates) {
            url = cover(cand.coverUrl) || await platformCoverOnly(cand, io, matching);
            if (url) break;
          }
        } catch (_) {}
      }
      if (!url && song.name) {
        try {
          const kw = cleanKeyword(song) || song.name;
          const res = await safeJson(io, 'https://music.163.com/api/cloudsearch/pc?' + new URLSearchParams({ s: kw, type: '1', limit: '5', offset: '0' }), { headers: { Referer: 'https://music.163.com/' } });
          url = pickVerifiedNeteaseCover(song, res.result?.songs);
        } catch (_) {}
      }
      coverCache.set(key, { promise: Promise.resolve(url), expires: Date.now() + (url ? 3600000 : 20000) });
      return url;
    })();
    coverCache.set(key, { promise: pending, expires: Date.now() + 30000 });
    if (coverCache.size > 256) coverCache.delete(coverCache.keys().next().value);
    return pending;
  }

  async function get(song, io, matching) {
    if (song.source === 'local') {
      if (!song.name || song.name === '未知歌曲') return { coverUrl: song.coverUrl || '', lyric: '', tlyric: '', romalrc: '', exactIdMatch: false };
    }
    const coverKey = [song.source, song.id, song.name || '', song.singer || ''].join('|');
    const key = [song.source, song.id, song.name || '', song.singer || '', song.durationMs || ''].join('|');
    const previous = cache.get(key);
    if (previous && previous.expires > Date.now()) {
      return previous.promise.then(res => (song.coverUrl && res && !res.coverUrl ? { ...res, coverUrl: cover(song.coverUrl) } : res));
    }
    const pending = (async () => {
      let assets;
      if (song.source === 'local') {
        assets = { coverUrl: song.coverUrl || '', lyric: '', tlyric: '', romalrc: '', instrumental: false, exactIdMatch: false };
      } else {
        try { assets = await platformAssets(song, io, matching, true); }
        catch (_) { assets = { coverUrl: cover(song.coverUrl), lyric: '', tlyric: '', romalrc: '', instrumental: false, exactIdMatch: false }; }
      }
      // Tier 1 + Tier 3 in parallel: resolve as soon as we have lyrics (and cover if missing), never waiting for dead platforms.
      if (!assets.coverUrl || (!hasLyrics(assets.lyric) && !assets.instrumental)) {
        const tasks = [];
        if (matching?.findMatchingSong) {
          const others = ['wy', 'tx', 'kg', 'kw'].filter(source => source !== song.source);
          for (const src of others) {
            tasks.push((async () => {
              const candidate = await matching.findMatchingSong(song, io, [src]);
              const fallback = await platformAssets(candidate, io, matching, false);
              if (fallback && (!hasLyrics(fallback.lyric) || fallback.instrumental || isLyricConsistentWithSong(fallback.lyric, song))) {
                applyFallback(assets, fallback, false);
              }
            })().catch(() => {}));
          }
        }
        if (!hasLyrics(assets.lyric) && !assets.instrumental && song.name) {
          tasks.push((async () => {
            const kwBundle = await fetchKugouLyricBySearch(song, io, false);
            if (!hasLyrics(assets.lyric) && !assets.instrumental) {
              if (hasLyrics(kwBundle.lyric)) {
                assets.lyric = kwBundle.lyric;
                if (hasLyrics(kwBundle.tlyric) && !hasLyrics(assets.tlyric)) assets.tlyric = kwBundle.tlyric;
                if (hasLyrics(kwBundle.romalrc) && !hasLyrics(assets.romalrc)) assets.romalrc = kwBundle.romalrc;
              } else if (kwBundle.lyric === INSTRUMENTAL_LRC) {
                assets.instrumental = true;
                assets.lyric = INSTRUMENTAL_LRC;
              }
            }
          })().catch(() => {}));
        }
        if (tasks.length) {
          await withBudget(new Promise(resolve => {
            let pendingCount = tasks.length;
            let done = false;
            const finish = () => { if (!done) { done = true; resolve(); } };
            for (const p of tasks) {
              p.finally(() => {
                pendingCount -= 1;
                if ((assets.coverUrl && (hasLyrics(assets.lyric) || assets.instrumental)) || pendingCount <= 0) {
                  finish();
                }
              });
            }
          }), 2600, null);
        }
      }
      // Tier 2: Verified same-artist cross-platform match in parallel (handles "G.E.M.邓紫棋" vs "邓紫棋").
      if ((!assets.coverUrl || (!hasLyrics(assets.lyric) && !assets.instrumental)) && matching?.searchPlatformCandidates) {
        try {
          const candidates = await withBudget(matching.searchPlatformCandidates(song, io, ['wy', 'tx', 'kg', 'kw'], 2), 1800, []);
          const topCands = Array.isArray(candidates) ? candidates.slice(0, 3) : [];
          if (topCands.length) {
            await withBudget(Promise.allSettled(topCands.map(async (candidate) => {
              const fallback = await platformAssets(candidate, io, matching, false);
              if (fallback && (!hasLyrics(fallback.lyric) || fallback.instrumental || isLyricConsistentWithSong(fallback.lyric, song))) {
                applyFallback(assets, fallback, false);
              }
            })), 2000, null);
          }
        } catch (_) {}
      }
      // Tier 3.5: Tightly budgeted cross-platform enrichment for foreign translation/romaji or word-level timing (never stalls lyrics).
      const wantTrans = !assets.instrumental && hasLyrics(assets.lyric) && isForeignLyric(assets.lyric) && !hasLyrics(assets.tlyric);
      const wantRoma = !assets.instrumental && hasLyrics(assets.lyric) && needsRomajiScript(assets.lyric) && !hasLyrics(assets.romalrc);
      const wantWords = !assets.instrumental && hasLyrics(assets.lyric) && !hasWordTiming(assets.lyric);
      if (wantTrans || wantRoma || wantWords) {
        const adoptPaired = !assets.exactIdMatch && (song.source === 'kw' || song.source === 'kg' || song.source === 'local');
        const auxPlatforms = ['wy', 'tx', 'kg'].filter(src => src !== song.source).slice(0, 2);
        const searchPlatforms = auxPlatforms.length ? auxPlatforms : ['wy', 'tx'];
        if (matching?.findMatchingSong) {
          await withBudget(Promise.allSettled(searchPlatforms.map(src =>
            matching.findMatchingSong(song, io, [src])
              .then(cand => platformAssets(cand, io, matching, false))
              .then(val => { if (val) applyFallback(assets, val, adoptPaired); })
              .catch(() => {})
          )), (wantTrans || wantRoma) ? 1600 : 900, null);
        }
        if (((wantTrans && !hasLyrics(assets.tlyric)) || (wantRoma && !hasLyrics(assets.romalrc))) && matching?.searchPlatformCandidates) {
          try {
            const cands = (await withBudget(matching.searchPlatformCandidates(song, io, ['wy', 'tx'].filter(s => s !== song.source).length ? ['wy', 'tx'].filter(s => s !== song.source) : ['wy', 'tx'], 2), 1100, []))
              .filter(cand => !song.durationMs || !cand.durationMs || Math.abs(song.durationMs - cand.durationMs) <= 5000);
            if (cands.length) {
              await withBudget(Promise.allSettled(cands.slice(0, 2).map(cand =>
                platformAssets(cand, io, matching, false)
                  .then(val => { if (val) applyFallback(assets, val, adoptPaired); })
                  .catch(() => {})
              )), 1200, null);
            }
          } catch (_) {}
        }
      }
      if (!assets.coverUrl && song.source !== 'local' && song.name) {
        try {
          const kw = cleanKeyword(song) || song.name;
          const res = await safeJson(io, 'https://music.163.com/api/cloudsearch/pc?' + new URLSearchParams({ s: kw, type: '1', limit: '5', offset: '0' }), { headers: { Referer: 'https://music.163.com/' } });
          const pic = pickVerifiedNeteaseCover(song, res.result?.songs);
          if (pic) assets.coverUrl = pic;
        } catch (_) {}
      }
      normalizeAuxTracks(assets);
      const out = {
        coverUrl: assets.coverUrl || '',
        lyric: assets.lyric || '',
        tlyric: cleanAuxLrc(assets.tlyric || ''),
        romalrc: cleanAuxLrc(assets.romalrc || ''),
        instrumental: Boolean(assets.instrumental),
        exactIdMatch: Boolean(assets.exactIdMatch)
      };
      if (out.coverUrl && !coverCache.has(coverKey)) {
        coverCache.set(coverKey, { promise: Promise.resolve(out.coverUrl), expires: Date.now() + 3600000 });
        if (coverCache.size > 256) coverCache.delete(coverCache.keys().next().value);
      }
      // Never cache missing lyrics: transient network errors or timeouts must recover immediately on retry without needing track-switch.
      if (hasLyrics(out.lyric) || assets.instrumental) {
        cache.set(key, { promise: Promise.resolve(out), expires: Date.now() + 3600000 });
      } else {
        cache.delete(key);
      }
      return out;
    })();
    pending.catch(() => {
      const cur = cache.get(key);
      if (cur && cur.promise === pending) cache.delete(key);
    });
    cache.set(key, { promise: pending, expires: Date.now() + 30000 });
    if (cache.size > 160) cache.delete(cache.keys().next().value);
    return pending;
  }

  const api = { get, getCover, hasLyrics, hasWordTiming, decodeQrcHex, parseQrcToLrc, decodeKrcBundle, isInstrumentalText, isLyricConsistentWithSong, lyricsContentMatches };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.LxSongAssets = api;
})(typeof window !== 'undefined' ? window : globalThis);
