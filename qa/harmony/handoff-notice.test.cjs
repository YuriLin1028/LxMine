const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('../../packages/folia-stage/node_modules/typescript');
const root = path.resolve(__dirname, '../../apps/harmony/entry/src/main/ets');
const noticeCode = fs.readFileSync(path.join(root, 'services/HandoffNotice.ets'), 'utf8');
const index = fs.readFileSync(path.join(root, 'pages/Index.ets'), 'utf8');
const peer = (id, track = '001') => ({
  id, name: '电脑' + id, playback: { id: track, name: '测试', singer: '歌手', songKey: 'wy:' + track,
    positionMs: 86000, durationMs: 200000, playing: false, source: 'wy' },
});
function setup() {
  const sent = [], events = [], removed = [], actions = [], errors = [], stale = [];
  let serial = 0, now = 200000;
  const notificationManager = {
    SlotType: { OTHER_TYPES: 1 }, ContentType: { NOTIFICATION_CONTENT_BASIC_TEXT: 0 },
    isNotificationEnabledSync: () => true, getSlots: async () => [],
    publish: async n => sent.push(n), cancel: async id => removed.push(id),
  };
  const mocks = {
    '@kit.NotificationKit': { notificationManager },
    '@kit.BasicServicesKit': { commonEventManager: {
      createSubscriber: async s => s, subscribe: (sub, fn) => events.push(() => fn(null, {event: sub.events[0]})),
      unsubscribe: () => {},
    } },
    '@kit.AbilityKit': { wantAgent: {
      OperationType: {}, WantAgentFlags: {}, getWantAgent: async obj => obj.wants[0],
    } },
    '@kit.ArkTS': { util: { generateRandomUUID: () => 'test-' + ++serial } },
  };
  const exports = {};
  vm.runInNewContext(ts.transpile(noticeCode, {target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS}), {
    require: key => mocks[key], exports, AppStorage: { setOrCreate: key => stale.push(key) }, Date: { now: () => now },
  });
  const notice = exports.handoffNotice;
  const show = peers => notice.show({ abilityInfo: { bundleName: 'com.lxmine.player', name: 'EntryAbility' } },
    peers, ignored => actions.push(ignored), () => errors.push(true));
  return {notice, sent, events, removed, actions, errors, stale, show, notificationManager, expire: () => { now += 120001; }};
}

test('one local notification per peer set, independent of order and progress', async () => {
  const {notice, sent, events, actions, show} = setup();
  const a = peer('a'), b = peer('b');
  show([a,b]); await notice.pending;
  a.playback.positionMs += 700;
  show([b,a]); await notice.pending;
  assert.equal(sent.length, 1);
  assert.equal(sent[0].actionButtons[0].title, '选择设备');
  assert.equal(sent[0].distributedOption.isDistributed, false);
  assert.match(sent[0].content.normal.text, /1:26/);
  assert.equal(sent[0].autoDeletedTime, 320000);
  events[0]();
  assert.deepEqual(actions, [true]);
});

test('new song invalidates old tap and ignore, timeout prevents playback', async () => {
  const {notice, sent, events, actions, stale, show, expire} = setup();
  show([peer('a')]); await notice.pending;
  show([peer('a','002')]); await notice.pending;
  assert.equal(sent[0].id, sent[1].id);
  assert.equal(sent[1].actionButtons[0].title, '接续播放');
  notice.capture(sent[0].wantAgent); events[0]();
  assert.deepEqual(actions, []);
  notice.capture(sent[1].wantAgent);
  expire(); notice.capture(sent[1].wantAgent);
  assert.deepEqual(actions, [false]);
  assert.equal(stale.length, 2);
});

test('disable cancels queued work and removes a live invitation', async () => {
  const {notice, sent, removed, show} = setup();
  show([peer('a')]); notice.clear(); await notice.pending;
  assert.equal(sent.length, 0);
  show([peer('b')]); await notice.pending;
  notice.clear(); await notice.pending;
  assert.equal(removed.at(-1), sent[0].id);
});

test('publication errors and blocked slots invoke in-app fallback', async () => {
  for (const denied of [true, false]) {
    const {notice, show, notificationManager: manager, errors} = setup();
    if (denied) manager.getSlots = async () => [{notificationType: 1, enabled: false}];
    else manager.publish = async () => {throw Error('denied');};
    show([peer('a')]); await notice.pending;
    assert.equal(errors.length, 1);
  }
});

test('notification claims use fresh queue and position, never play an unconfirmed snapshot', async () => {
  const start = index.indexOf('  private async acceptLanHandoff(');
  const end = index.indexOf('  private async shareCurrent(', start);
  assert.ok(start !== -1 && end > start);
  const code = ts.transpile('class Receiver {' + index.slice(start,end) + '} new Receiver()', {target: ts.ScriptTarget.ES2022});
  for (const state of ['ok', 'offline', 'no-source']) {
    let claimed = 0;
    const played = [];
    const reply = { accepted: true, positionMs: 92000, song: {id:'001'}, queue: [{id:'001'}, {id:'002'}] };
    const receiver = vm.runInNewContext(code, {
      platformAccounts: {hasAnyPlaybackAccount: () => false},
      claimLanHandoff: async () => { claimed++; return state === 'ok' ? reply : null; },
    });
    Object.assign(receiver, {
      sources: state === 'no-source' ? [] : ['test'], downloads: {offline: () => ''},
      handoffClaimedGuard: new Map(), handoffDismissed: new Map(),
      notify() {}, dismissLanHandoff() {}, refreshLanHandoffCandidate() {}, playSong: (...args) => played.push(args),
    });
    await receiver.acceptLanHandoff(peer('a'), true);
    assert.equal(claimed, state === 'no-source' ? 0 : 1);
    assert.deepEqual(played, state === 'ok' ? [[reply.song, reply.queue, 92000, true]] : []);
  }
});
