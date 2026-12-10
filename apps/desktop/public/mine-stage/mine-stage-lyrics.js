(function (root) {
  'use strict';
  const lyrics = {
    indexAt(lines, timeMs, property = 'timeMs', unit = 1) {
      const target = (Number(timeMs) || 0) + 50;
      let low = 0, high = lines.length - 1, answer = -1;
      while (low <= high) {
        const middle = (low + high) >> 1;
        const time = (Number(lines[middle]?.[property]) || 0) * unit;
        if (time <= target) { answer = middle; low = middle + 1; } else high = middle - 1;
      }
      return answer;
    },
    adjustedTime(positionMs, offsetMs) { return Math.max(0, (Number(positionMs) || 0) + (Number(offsetMs) || 0)); },
    seekTime(timeMs) { return Math.max(0, Number(timeMs) || 0); },
    anchorY(height, normalized = .5) { return height * (Number.isFinite(normalized) ? normalized : .5); },
    stageLines(lines, durationMs) {
      return lines.map((line, index) => {
        const lineTimeMs = Number(line.timeMs ?? line.time ?? 0) || 0;
        const lineText = String(line.text || '');
        let offset = 0;
        const rawWords = Array.isArray(line.words) ? line.words : [];
        const words = rawWords.map((word, wi) => {
          const wText = String(word.text || '');
          const c0 = offset;
          offset += wText.length;
          const rawStart = Number(word.timeMs ?? word.startTimeMs ?? word.startMs);
          const wStartMs = Number.isFinite(rawStart) ? rawStart : lineTimeMs;
          let rawDur = Number(word.durationMs);
          if (!Number.isFinite(rawDur) || rawDur <= 0) {
            const rawEnd = Number(word.endTimeMs ?? word.endMs);
            if (Number.isFinite(rawEnd) && rawEnd > wStartMs) {
              rawDur = rawEnd - wStartMs;
            } else if (wi + 1 < rawWords.length) {
              const nextStart = Number(rawWords[wi + 1].timeMs ?? rawWords[wi + 1].startTimeMs ?? rawWords[wi + 1].startMs);
              rawDur = Number.isFinite(nextStart) && nextStart > wStartMs ? nextStart - wStartMs : 120;
            } else {
              rawDur = 120;
            }
          }
          return { text: wText, t: wStartMs / 1000, d: Math.max(.02, rawDur / 1000), c0, c1: offset };
        });
        const nextLineTimeMs = lines[index + 1] ? (Number(lines[index + 1].timeMs ?? lines[index + 1].time ?? 0) || 0) : 0;
        return {
          t: lineTimeMs / 1000,
          text: lineText,
          translation: String(line.translation || '').trim(),
          words,
          charCount: Array.from(lineText).length,
          duration: Math.max(.1, ((lines[index + 1] ? nextLineTimeMs : durationMs || lineTimeMs + 4800) - lineTimeMs) / 1000)
        };
      });
    },
    wordRanges(line, measure) {
      const text = String(line.text || ''), width = Math.max(1, measure(text));
      const words = Array.isArray(line.words) ? line.words : [];
      if (!words.length) return [];
      const joined = words.map(w => String(w.text || '')).join('');
      if (joined === text) {
        return words.map(word => {
          const c0 = Math.max(0, Math.min(text.length, Math.floor(Number(word.c0) || 0)));
          const c1 = Math.max(c0, Math.min(text.length, Math.ceil(Number(word.c1) || c0)));
          const p0 = Math.max(0, Math.min(1, measure(text.slice(0, c0)) / width));
          return { p0, p1: Math.max(p0, Math.min(1, measure(text.slice(0, c1)) / width)) };
        });
      }
      // Fallback alignment when words include/omit trimmed whitespace relative to line.text
      const totalJoinW = Math.max(1, measure(joined));
      let cursor = 0;
      return words.map(word => {
        const wt = String(word.text || '');
        const p0 = Math.max(0, Math.min(1, measure(joined.slice(0, cursor)) / totalJoinW));
        cursor += wt.length;
        const p1 = Math.max(p0, Math.min(1, measure(joined.slice(0, cursor)) / totalJoinW));
        return { p0, p1 };
      });
    },
    lineProgress(line, next, now, duration, ranges) {
      if (!line) return 0;
      if (line.words?.length && line.charCount > 0) {
        let previous = 0;
        const totalChars = Math.max(1, line.words[line.words.length - 1]?.c1 || line.charCount);
        for (let i = 0; i < line.words.length; i++) {
          const word = line.words[i];
          const dur = Math.max(.02, word.d || .12);
          const end = word.t + dur;
          if (now < word.t) return previous;
          const local = Math.max(0, Math.min(1, (now - word.t) / dur));
          const range = ranges?.[i] || { p0: (word.c0 || 0) / totalChars, p1: (word.c1 || 0) / totalChars };
          previous = Math.max(previous, range.p0 + (range.p1 - range.p0) * local);
          if (now < end) return previous;
        }
        return 1;
      }
      now += .02;
      const end = next && next.t > line.t ? next.t : Math.min(duration || now + 4, line.t + (line.duration || 4.8));
      const progress = Math.max(0, Math.min(1, (now - line.t) / Math.max(.75, end - line.t)));
      return progress * progress * (3 - 2 * progress);
    },
    progressStep(current, target, native, ease = .165, age = 1) {
      if (native) return target;
      const delta = target - current;
      if (Math.abs(delta) > .42) ease = Math.max(.52, ease * 1.55);
      if (age < .16) ease = Math.max(ease, .28);
      return Math.max(0, Math.min(1, current + delta * ease));
    },
    frameEase(base, dt) { return 1 - Math.pow(1 - base, Math.max(.25, Math.min(3, dt * 60))); },
    scrollEase(age) {
      const intro = Math.max(0, Math.min(1, (age - .04) / .48));
      return intro * intro * (3 - 2 * intro) < .98 ? .19 : .135;
    },
    followStep(current, target, ease, limit = Infinity) {
      return current + Math.max(-limit, Math.min(limit, (target - current) * ease));
    },
    feather(native) { return native ? .030 : .055; },
    karaokeCoverage(progress, point, feather) {
      const x = Math.max(0, Math.min(1, (point - progress) / feather));
      return 1 - x * x * (3 - 2 * x);
    },
    karaokeMask(progress, start, end, feather) {
      const width = Math.max(.00001, end - start);
      if (progress >= end) return '';
      if (progress + feather <= start) return 'linear-gradient(transparent,transparent)';
      const stops = [0, .25, .5, .75, 1].map(x => {
        const alpha = lyrics.karaokeCoverage(progress, progress + feather * x, feather);
        return 'rgba(0,0,0,' + alpha.toFixed(5) + ') ' + ((progress + feather * x - start) / width * 100).toFixed(4) + '%';
      });
      return 'linear-gradient(to right,' + stops.join(',') + ')';
    },
    karaokeSegments(line, next, duration) {
      const chars = text => typeof Intl !== 'undefined' && Intl.Segmenter
        ? Array.from(new Intl.Segmenter(undefined, { granularity: 'grapheme' }).segment(text), item => item.segment)
        : Array.from(text);
      const start = Number(line.timeMs ?? line.time) || 0;
      const end = Math.max(start + 1, Number(next?.timeMs ?? next?.time) || Number(duration) || start + 4800);
      const rawWords = Array.isArray(line.words) ? line.words : [];
      const joinedNoSpace = rawWords.map(word => String(word.text || '')).join('').replace(/\s+/g, '');
      const lineNoSpace = String(line.text || '').replace(/\s+/g, '');
      const words = rawWords.length && joinedNoSpace && joinedNoSpace === lineNoSpace ? rawWords : [];
      const parts = words.length ? words : [{ text: line.text, timeMs: start, durationMs: end - start }];
      return parts.flatMap((word, index) => {
        const units = chars(String(word.text || ''));
        if (!units.length) return [];
        const rawBegin = Number(word.timeMs ?? word.startTimeMs ?? word.startMs);
        const begin = Number.isFinite(rawBegin) ? rawBegin : start;
        const rawDur = Number(word.durationMs);
        const rawEnd = Number(word.endTimeMs ?? word.endMs);
        const nextBegin = Number(parts[index + 1]?.timeMs ?? parts[index + 1]?.startTimeMs ?? parts[index + 1]?.startMs);
        const finish = Math.max(
          begin + 1,
          Number.isFinite(rawDur) && rawDur > 0
            ? begin + rawDur
            : Number.isFinite(rawEnd) && rawEnd > begin
              ? rawEnd
              : (Number.isFinite(nextBegin) && nextBegin > begin ? nextBegin : end)
        );
        return units.map((text, position) => ({ text, start: begin + (finish - begin) * position / units.length, end: begin + (finish - begin) * (position + 1) / units.length }));
      });
    }
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = lyrics;
  else root.LxMineLyrics = lyrics;
})(typeof window !== 'undefined' ? window : globalThis);
