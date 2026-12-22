// Run with node --test qa/harmony/ipod-dial.test.cjs. The callbacks below exercise
// the production ArkTS handlers. Hardware vibration and hit testing require a device.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('../../packages/folia-stage/node_modules/typescript');
const source = fs.readFileSync(path.join(__dirname, '../../apps/harmony/entry/src/main/ets/pages/Index.ets'), 'utf8');
const begin = source.indexOf('  @State private ipodMode:');
const end = source.indexOf('  @LocalBuilder private roamIpodScreenCard', begin);
assert.ok(begin >= 0 && end > begin);
const methods = source.slice(begin, end).replaceAll('@State ', '');
const code = ts.transpile('class Dial {\n' + methods + '\n}\nnew Dial();', { target: ts.ScriptTarget.ES2022 });
function setup() {
  const events = [];
  let now = 1000;
  const dial = vm.runInNewContext(code, {
    isHarmonyPc: () => false, songKey: song => song.id,
    Date: { now: () => now },
    vibrator: { startVibration: async (effect, options) => events.push([effect.duration, options.usage]) }
  });
  Object.assign(dial, {
    roamIpodMode: true, roamIpodLocked: false, selected: { id: 'one' },
    playbackClock: { positionMs: 30000 }, duration: 60000, volume: .5,
    applyVolume(value) { this.volume = Math.max(0, Math.min(1, value)); },
    seekToPosition(value) { events.push(['seek', value]); },
    async startRoamMode(next) { events.push(['next', next]); },
    async advanceRoam(direction) { events.push(['previous', direction]); }
  });
  function point(angle, radius = 83) {
    const a = Math.PI * angle / 180;
    return { fingerList: [{ localX: 117 + radius * Math.cos(a), localY: 117 + radius * Math.sin(a) }],
      offsetX: 0, offsetY: 0 };
  }
  function start(a = 175, r = 83) { dial.beginIpodDrag(point(a, r), 234, 84); }
  function turn(a, r = 83) {
    now += 16;
    dial.turnIpod(point(a, r), 234, 84);
  }
  return { dial, events, start, turn };
}

test('volume crosses the angle seam in both directions and pulses are throttled', () => {
  const { dial, events, start, turn } = setup();
  start();
  turn(-171);
  assert.equal(dial.volume, .52);
  turn(-157);
  turn(-143);
  assert.equal(events.length, 1);
  turn(-129);
  assert.deepEqual(events, [[12, 'touch'], [12, 'touch']]);
  dial.commitIpodDrag();
  start(-175);
  turn(170);
  assert.ok(Math.abs(dial.volume - .56) < .001);
});

test('position preview uses the live clock, clamps to duration and commits once on release', () => {
  const { dial, events, start, turn } = setup();
  dial.cycleIpodMode();
  start(0);
  turn(37);
  assert.equal(dial.ipodPreview, 36000);
  assert.ok(!events.some(([event]) => event === 'seek'));
  turn(151);
  turn(-150);
  assert.equal(dial.ipodPreview, 60000);
  dial.commitIpodDrag();
  dial.commitIpodDrag();
  assert.deepEqual(events.filter(([event]) => event === 'seek'), [['seek', 60000]]);
});

test('a track gesture requires 36 degrees and a full revolution only skips once', () => {
  const { dial, events, start, turn } = setup();
  dial.cycleIpodMode();
  dial.cycleIpodMode();
  start(0); turn(35); dial.commitIpodDrag();
  assert.equal(events.filter(([e]) => e === 'next').length, 0);
  start(0);
  for (let a = 15; a <= 375; a += 15) turn(a);
  dial.commitIpodDrag();
  start(0); turn(-48); dial.commitIpodDrag();
  assert.deepEqual(events.filter(([e]) => typeof e === 'string'), [['next', true], ['previous', -1]]);
});

test('center, cancelled, locked and stale gestures cannot skip or seek', () => {
  const { dial, events, start, turn } = setup();
  dial.cycleIpodMode();
  start(0, 8); turn(80); dial.commitIpodDrag();
  start(); turn(100); dial.clearIpodDrag(); dial.commitIpodDrag();
  start(); turn(90); dial.selected = { id: 'other' }; dial.commitIpodDrag();
  start(); turn(100); turn(150, 10); dial.commitIpodDrag();
  dial.cycleIpodMode();
  start(0); turn(60); dial.roamIpodLocked = true; dial.commitIpodDrag();
  dial.cycleIpodMode();
  assert.equal(dial.ipodMode, 2);
  assert.ok(!events.some(([e]) => typeof e === 'string'));
});
