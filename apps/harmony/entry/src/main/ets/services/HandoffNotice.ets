import { common, wantAgent, Want } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { commonEventManager } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { LanDevice } from './LanDiscovery';

const NOTICE_ID = 47032;
const OPEN = 'lxmine.action.OPEN_HANDOFF';
const LIFETIME = 120000;

export function handoffNoticeKey(peers: LanDevice[]): string {
  const parts: string[] = [];
  for (const peer of peers) {
    const pb = peer.playback;
    if (pb) parts.push(`${peer.id.length}:${peer.id}${pb.songKey.length}:${pb.songKey}:${pb.playing}`);
  }
  return parts.sort().join('|');
}

export function handoffNotificationsAllowed(): boolean {
  try { return notificationManager.isNotificationEnabledSync(); } catch (_) { return false; }
}

export async function requestHandoffNotifications(context: common.UIAbilityContext): Promise<boolean> {
  try {
    if (!handoffNotificationsAllowed()) await notificationManager.requestEnableNotification(context);
  } catch (_) {}
  return handoffNotificationsAllowed();
}

// Only a currently published, local ticket can select a peer. Never take a song or address from an external Want.
class HandoffNotice {
  private key: string = '';
  private ticket: string = '';
  private expires: number = 0;
  private sequence: number = 47032;
  private subscriber: commonEventManager.CommonEventSubscriber | null = null;
  private action: ((ignored: boolean) => void) | null = null;
  private pending: Promise<void> = Promise.resolve();

  capture(want: Want): boolean {
    if (want.action !== OPEN) return false;
    if (this.ticket && want.parameters?.['handoffTicket'] === this.ticket && Date.now() < this.expires) {
      this.action?.(false);
    } else {
      AppStorage.setOrCreate('lxmine_handoff_expired', Date.now());
    }
    return true;
  }

  private detach(): void {
    if (this.subscriber) {
      try { commonEventManager.unsubscribe(this.subscriber); } catch (_) {}
      this.subscriber = null;
    }
  }

  clear(): void {
    if (!this.ticket) return;
    this.ticket = '';
    this.key = '';
    this.action = null;
    this.detach();
    this.pending = this.pending.then(async () => {
      try { await notificationManager.cancel(NOTICE_ID); } catch (_) {}
    });
  }

  show(context: common.UIAbilityContext, peers: LanDevice[], onAction: (ignored: boolean) => void,
    onFailure: () => void): void {
    const key = handoffNoticeKey(peers);
    if (!key || key === this.key) return;
    this.detach();
    const ticket = util.generateRandomUUID();
    this.ticket = ticket;
    this.key = key;
    this.action = onAction;
    this.expires = Date.now() + LIFETIME;
    // Serialize publication and cancellation so an older async call can't replace a newer song.
    this.pending = this.pending.then(async () => {
      if (ticket !== this.ticket) return;
      try {
        await this.publish(context, peers, ticket);
      } catch (_) {
        if (this.ticket === ticket) onFailure();
      }
    });
  }

  private async publish(context: common.UIAbilityContext, peers: LanDevice[], ticket: string): Promise<void> {
    const peer = peers[0];
    const pb = peer.playback;
    if (!pb) return;
    const slots = await notificationManager.getSlots();
    if (slots.some((slot: notificationManager.NotificationSlot) =>
      slot.notificationType === notificationManager.SlotType.OTHER_TYPES && slot.enabled === false)) {
      throw new Error('通知已关闭');
    }
    if (ticket !== this.ticket) return;
    const bundleName = context.abilityInfo.bundleName;
    const open = await wantAgent.getWantAgent({
      wants: [{ bundleName, abilityName: context.abilityInfo.name, action: OPEN, parameters: { handoffTicket: ticket } }],
      operationType: wantAgent.OperationType.START_ABILITY,
      requestCode: ++this.sequence,
      wantAgentFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG]
    });
    if (ticket !== this.ticket) return;
    const buttons: notificationManager.NotificationActionButton[] = [
      { title: peers.length > 1 ? '选择设备' : '接续播放', wantAgent: open }
    ];
    // Ignore is a local event. It must not bring the player to the foreground.
    try {
      const event = bundleName + '.IGNORE_HANDOFF.' + ticket;
      const ignore = await wantAgent.getWantAgent({
        wants: [{ action: event, bundleName }],
        operationType: wantAgent.OperationType.SEND_COMMON_EVENT,
        requestCode: ++this.sequence,
        wantAgentFlags: [wantAgent.WantAgentFlags.CONSTANT_FLAG]
      });
      if (ticket !== this.ticket) return;
      const subscriber = await commonEventManager.createSubscriber({ events: [event] });
      if (ticket !== this.ticket) return;
      this.subscriber = subscriber;
      commonEventManager.subscribe(subscriber, (err, data) => {
        if (!err && data.event === event && this.ticket === ticket) this.action?.(true);
      });
      buttons.push({ title: '忽略', wantAgent: ignore });
    } catch (_) { this.detach(); }
    if (ticket !== this.ticket) return;
    const elapsed = pb.playing ? (pb.peerClockAgeMs ?? 0) + Math.max(0, Date.now() - (pb.receivedAt ?? Date.now())) : 0;
    const pos = Math.max(0, pb.positionMs + elapsed);
    const seconds = Math.floor((pb.durationMs > 0 ? Math.min(pos, pb.durationMs) : pos) / 1000);
    const time = `${Math.floor(seconds / 60)}:${(seconds % 60).toString().padStart(2, '0')}`;
    const title = peers.length > 1 ? `${peers.length} 台设备可接续播放` : '来自 ' + peer.name.slice(0, 48);
    const text = [pb.name.slice(0, 80), pb.singer.slice(0, 48), time].filter((s: string) => s.length > 0).join(' · ');
    await notificationManager.publish({
      id: NOTICE_ID, notificationSlotType: notificationManager.SlotType.OTHER_TYPES,
      tapDismissed: true, isAlertOnce: true, distributedOption: { isDistributed: false }, showDeliveryTime: false,
      autoDeletedTime: this.expires, wantAgent: open, actionButtons: buttons,
      content: { notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title, text } }
    });
  }
}

export const handoffNotice = new HandoffNotice();
