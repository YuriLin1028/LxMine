(function () {
  'use strict';

  const PRESETS = [
    ['auto', '自动空间'],
    ['stereo20', '立体声 2.0'],
    ['desktop21', '桌面 2.1'],
    ['surround', '影院环绕'],
    ['party', '派对全向'],
  ];

  const ROLES = [
    ['auto', '自动'],
    ['full', '全频'],
    ['left', '左 L'],
    ['right', '右 R'],
    ['center', '中置'],
    ['sub', '低音'],
    ['surround', '环绕'],
  ];

  let latestState = null;
  let hostApi = null;
  let openStudioCtx = null;
  let inviteBackdrop = null;
  let lastInviteSid = '';

  function h(tag, cls, text) {
    const el = document.createElement(tag);
    if (cls) el.className = cls;
    if (text !== undefined && text !== null) el.textContent = String(text);
    return el;
  }

  function platformLabel(p) {
    if (p === 'win32' || p === 'windows') return 'Windows';
    if (p === 'android') return 'Android';
    if (p === 'harmony' || p === 'harmonyos') return 'HarmonyOS';
    if (p === 'darwin' || p === 'macos') return 'macOS';
    return p || '设备';
  }

  function isActive(snap) {
    const s = snap || latestState;
    if (!s) return false;
    return Boolean(s.active || (Array.isArray(s.nodes) && s.nodes.length > 1) || s.mode === 'slave');
  }

  function isSlaveMode(snap) {
    const s = snap || latestState;
    return Boolean(s && s.mode === 'slave' && s.slave);
  }

  function summaryText(snap) {
    const s = snap || latestState;
    if (!s) return '多设备协同 · 拖拽摆位与智能自检';
    if (s.syncState === 'checking' && s.syncText) return s.syncText;
    if (isActive(s)) {
      const count = Array.isArray(s.nodes) ? s.nodes.length : 2;
      const rtt = Number(s.avgRttMs) > 0 ? ` · 同步 ${Number(s.avgRttMs).toFixed(1)}ms` : '';
      return `声场已同步 · ${count} 台设备${rtt}`;
    }
    return '多设备协同 · 拖拽摆位与智能自检';
  }

  function updateInviteDialog(snap) {
    const inv = snap && snap.pendingInvite;
    if (!inv) {
      lastInviteSid = '';
      if (inviteBackdrop) {
        if (hostApi && hostApi.closeModal) hostApi.closeModal(inviteBackdrop);
        else inviteBackdrop.remove();
        inviteBackdrop = null;
      }
      return;
    }
    if (inv.sid === lastInviteSid && inviteBackdrop && inviteBackdrop.isConnected) return;
    lastInviteSid = inv.sid;
    if (inviteBackdrop && hostApi && hostApi.closeModal) hostApi.closeModal(inviteBackdrop);

    const backdrop = hostApi && hostApi.modal ? hostApi.modal(null) : h('div', 'modal-backdrop');
    if (!backdrop.isConnected) document.body.appendChild(backdrop);
    inviteBackdrop = backdrop;

    const box = h('div', 'modal glass sf-invite-modal');
    box.appendChild(h('h2', '', '收到自组声场 Beta 邀请'));
    box.appendChild(h('p', 'muted', `「${inv.masterName || '局域网设备'}」邀请本机加入空间声场，加入后可从播放页右上角随时同步调节。`));
    if (inv.song && inv.song.name) {
      box.appendChild(h('p', 'sf-invite-song', `正在播放：${inv.song.name}${inv.song.artist || inv.song.singer ? ' - ' + (inv.song.artist || inv.song.singer) : ''}`));
    }
    const actions = h('div', 'modal-actions');
    const rejBtn = h('button', 'pill-btn', '拒绝');
    const accBtn = h('button', 'pill-btn accent', '加入声场');
    rejBtn.onclick = async () => {
      rejBtn.disabled = accBtn.disabled = true;
      await window.soundfield?.respondInvite?.(false);
    };
    accBtn.onclick = async () => {
      rejBtn.disabled = accBtn.disabled = true;
      await window.soundfield?.respondInvite?.(true);
    };
    actions.append(rejBtn, accBtn);
    box.appendChild(actions);
    backdrop.appendChild(box);
  }

  function openStudioModal(onClosed) {
    if (!window.soundfield) {
      hostApi?.notify?.('当前环境暂不支持自组声场');
      return;
    }
    if (openStudioCtx && openStudioCtx.backdrop && openStudioCtx.backdrop.isConnected) return;

    const backdrop = hostApi.modal(null);
    const box = h('div', 'modal glass sf-studio-modal');
    backdrop.appendChild(box);

    // Header
    const head = h('div', 'sf-head');
    const headCopy = h('div', 'sf-head-copy');
    const titleEl = h('h2', 'sf-title-row', '');
    titleEl.append(document.createTextNode('自组声场'), h('span', 'sf-beta-badge', 'Beta'));
    const subEl = h('p', 'muted sf-sub', summaryText(latestState));
    headCopy.append(titleEl, subEl);
    const headActions = h('div', 'sf-head-actions');
    const recheckBtn = h('button', 'pill-btn hidden', '自检对齐');
    const calBtn = h('button', 'pill-btn', '一键校准');
    const closeBtn = h('button', 'icon-btn glass light sf-close-btn', '×');
    closeBtn.setAttribute('aria-label', '关闭');
    headActions.append(recheckBtn, calBtn, closeBtn);
    head.append(headCopy, headActions);

    const calBanner = h('div', 'sf-cal-banner hidden');

    // Preset bar
    const presetBar = h('div', 'sf-preset-bar');

    // Stage canvas wrap (non-shrinking full circle)
    const stageWrap = h('div', 'sf-stage-wrap');
    const canvas = document.createElement('canvas');
    canvas.className = 'sf-stage-canvas';
    const stageHint = h('div', 'sf-stage-hint', '蓝色圆球为本机 · 左键拖动摆位，右键设备可刷新同步或退出');
    stageWrap.append(canvas, stageHint);

    // Nearby LAN devices tray
    const trayWrap = h('div', 'sf-section');
    const trayHead = h('div', 'sf-section-head');
    const trayTitle = h('span', '', '附近可用设备');
    const refreshBtn = h('button', 'sf-link-btn', '刷新');
    trayHead.append(trayTitle, refreshBtn);
    const trayList = h('div', 'sf-tray-list');
    trayWrap.append(trayHead, trayList);

    // Selected node controls card
    const tuningWrap = h('div', 'sf-tuning-card');

    // Room presets section
    const roomWrap = h('div', 'sf-section');
    const roomHead = h('div', 'sf-section-head');
    roomHead.appendChild(h('span', '', '房间方案预设'));
    const saveRow = h('div', 'sf-save-row');
    const presetInput = h('input', 'sf-text-input');
    presetInput.type = 'text';
    presetInput.placeholder = '命名当前摆位（如：书房 2.0、客厅影院）';
    const savePresetBtn = h('button', 'pill-btn', '保存方案');
    saveRow.append(presetInput, savePresetBtn);
    const roomList = h('div', 'sf-room-list');
    roomWrap.append(roomHead, saveRow, roomList);

    // Footer (equal peer actions: Leave vs Dissolve)
    const foot = h('div', 'sf-foot');
    const leaveBtn = h('button', 'pill-btn hidden', '退出声场');
    const dissolveBtn = h('button', 'pill-btn sf-danger-btn hidden', '解散声场');
    foot.append(leaveBtn, dissolveBtn);

    const scrollArea = h('div', 'sf-scroll');
    scrollArea.append(calBanner, presetBar, stageWrap, trayWrap, tuningWrap, roomWrap, foot);
    box.append(head, scrollArea);

    const ctx = {
      backdrop,
      selectedId: latestState?.selfId || '',
      devices: [],
      draggingId: '',
      lastDragSendAt: 0,
      calibrating: false,
      calText: '',
      rafId: 0,
      canvas,
      tuningStructureKey: '',
      tuningDom: null,
      sliderDragging: false,
      lastGainSendAt: 0,
      lastDelaySendAt: 0,
      traySignature: '',
      roomSignature: '',
      presetSignature: '',
    };
    openStudioCtx = ctx;

    let nodeCtxEl = null;
    let nodeCtxCleanup = null;
    const closeNodeCtxMenu = () => {
      if (nodeCtxCleanup) {
        try { nodeCtxCleanup(); } catch (_) {}
        nodeCtxCleanup = null;
      }
      if (nodeCtxEl && nodeCtxEl.parentNode) {
        nodeCtxEl.remove();
      }
      nodeCtxEl = null;
    };

    const cleanup = () => {
      closeNodeCtxMenu();
      if (ctx.rafId) cancelAnimationFrame(ctx.rafId);
      if (openStudioCtx === ctx) openStudioCtx = null;
      if (typeof onClosed === 'function') onClosed();
    };
    const closeSelf = () => {
      cleanup();
      hostApi.closeModal(backdrop);
    };
    closeBtn.onclick = closeSelf;
    backdrop.addEventListener('click', (e) => { if (e.target === backdrop) closeSelf(); });

    async function refreshDevices() {
      try {
        const list = await window.lxMusic?.syncDevices?.();
        ctx.devices = Array.isArray(list) ? list : [];
      } catch (_) {
        ctx.devices = [];
      }
      renderTray();
    }
    refreshBtn.onclick = refreshDevices;

    recheckBtn.onclick = async () => {
      if (latestState && latestState.syncState === 'checking') return;
      recheckBtn.disabled = true;
      await window.soundfield.recheckSync('manual').catch(() => {});
      hostApi.notify('已发起无感时钟校准（不会中断播放）');
    };

    calBtn.onclick = async () => {
      if (ctx.calibrating) return;
      ctx.calibrating = true;
      ctx.calText = '准备启动麦克风声学校准…';
      updateBanner();
      calBtn.disabled = true;
      calBtn.textContent = '校准中…';
      try {
        const res = await window.LxMineSoundfieldAudio.runCalibration(latestState, (msg) => {
          ctx.calText = msg;
          updateBanner();
        });
        const okCount = res.filter(r => r.ok).length;
        ctx.calText = okCount > 0
          ? `校准完成：已自动对齐 ${okCount}/${res.length} 台设备延时与响度`
          : '未能检测到清晰校准声，请靠近音箱并调高音量后重试';
        updateBanner();
        hostApi.notify(ctx.calText);
      } catch (err) {
        ctx.calText = '校准失败：' + (err && err.message || err);
        updateBanner();
        hostApi.notify(ctx.calText);
      } finally {
        ctx.calibrating = false;
        calBtn.disabled = false;
        calBtn.textContent = '一键校准';
      }
    };

    savePresetBtn.onclick = async () => {
      const name = presetInput.value.trim() || `声场方案 ${((latestState?.presets || []).length + 1)}`;
      try {
        await window.soundfield.saveRoomPreset(name);
        presetInput.value = '';
        hostApi.notify(`已保存房间方案「${name}」`);
      } catch (err) {
        hostApi.notify('保存失败：' + (err && err.message || err));
      }
    };

    leaveBtn.onclick = async () => {
      await window.soundfield.leaveSlave();
      hostApi.notify('已退出多设备声场');
    };

    dissolveBtn.onclick = async () => {
      await window.soundfield.dissolve();
      hostApi.notify('已解散多设备声场');
    };

    function updateBanner() {
      const syncBannerTxt = (latestState && latestState.syncState === 'checking' && latestState.syncText)
        ? latestState.syncText
        : '';
      const txt = ctx.calibrating ? ctx.calText : (syncBannerTxt || ctx.calText);
      calBanner.classList.toggle('hidden', !txt);
      calBanner.textContent = txt;
    }

    // Canvas geometry: keep generous margins so all 3 rings, cardinal text & bottom device labels are 100% visible!
    function stageGeometry() {
      const rect = canvas.getBoundingClientRect();
      const w = Math.max(260, rect.width || 560);
      const hPx = Math.max(276, rect.height || 286);
      const cx = w * 0.5;
      const cy = hPx * 0.49;
      const radius = Math.min(w * 0.34, hPx * 0.345);
      return { w, hPx, cx, cy, radius };
    }

    function nodeToCanvas(nx, ny, g) {
      return { x: g.cx + nx * g.radius, y: g.cy + ny * g.radius };
    }

    function canvasToNode(px, py, g) {
      let nx = (px - g.cx) / g.radius;
      let ny = (py - g.cy) / g.radius;
      const dist = Math.hypot(nx, ny);
      if (dist > 1) { nx /= dist; ny /= dist; }
      return { x: Math.round(nx * 100) / 100, y: Math.round(ny * 100) / 100 };
    }

    function drawStage() {
      if (!ctx.backdrop.isConnected) return;
      const g = stageGeometry();
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      if (canvas.width !== Math.round(g.w * dpr) || canvas.height !== Math.round(g.hPx * dpr)) {
        canvas.width = Math.round(g.w * dpr);
        canvas.height = Math.round(g.hPx * dpr);
      }
      const c = canvas.getContext('2d');
      c.save();
      c.scale(dpr, dpr);
      c.clearRect(0, 0, g.w, g.hPx);

      const isLight = document.body.classList.contains('light-theme');
      const selfBlue = isLight ? '#0284c7' : '#38bdf8';
      const selfBlueFill = isLight ? 'rgba(2, 132, 199, 0.94)' : 'rgba(56, 189, 248, 0.92)';
      const ringStroke = isLight ? 'rgba(15, 23, 42, 0.11)' : 'rgba(255, 255, 255, 0.12)';
      const labelMuted = isLight ? 'rgba(15, 23, 42, 0.50)' : 'rgba(255, 255, 255, 0.48)';
      const textMain = isLight ? '#0f172a' : '#f4f7fb';

      // Ambient radial glow at listener center
      const radGrad = c.createRadialGradient(g.cx, g.cy, 4, g.cx, g.cy, g.radius * 1.15);
      radGrad.addColorStop(0, isLight ? 'rgba(56, 189, 248, 0.18)' : 'rgba(56, 189, 248, 0.18)');
      radGrad.addColorStop(1, 'rgba(56, 189, 248, 0)');
      c.fillStyle = radGrad;
      c.beginPath();
      c.arc(g.cx, g.cy, g.radius * 1.15, 0, Math.PI * 2);
      c.fill();

      // 3 concentric acoustic rings
      [0.36, 0.68, 1.0].forEach(frac => {
        c.beginPath();
        c.arc(g.cx, g.cy, g.radius * frac, 0, Math.PI * 2);
        c.strokeStyle = ringStroke;
        c.lineWidth = frac === 1 ? 1.25 : 1;
        c.stroke();
      });

      // Crosshair axes
      c.strokeStyle = isLight ? 'rgba(15, 23, 42, 0.06)' : 'rgba(255, 255, 255, 0.06)';
      c.setLineDash([4, 4]);
      c.beginPath();
      c.moveTo(g.cx - g.radius, g.cy); c.lineTo(g.cx + g.radius, g.cy);
      c.moveTo(g.cx, g.cy - g.radius); c.lineTo(g.cx, g.cy + g.radius);
      c.stroke();
      c.setLineDash([]);

      // Cardinal labels (guaranteed inside canvas!)
      c.font = '500 11px "HarmonyOS Sans SC","Microsoft YaHei UI",sans-serif';
      c.fillStyle = labelMuted;
      c.textAlign = 'center';
      c.fillText('前方声场', g.cx, Math.max(14, g.cy - g.radius - 10));
      c.fillText('后置环绕', g.cx, Math.min(g.hPx - 8, g.cy + g.radius + 18));
      c.textAlign = 'right';
      c.fillText('左', g.cx - g.radius - 10, g.cy + 4);
      c.textAlign = 'left';
      c.fillText('右', g.cx + g.radius + 10, g.cy + 4);

      const nodes = (latestState && Array.isArray(latestState.nodes)) ? latestState.nodes : [];

      // Connection rays from listener center
      for (const n of nodes) {
        const pt = nodeToCanvas(n.x || 0, n.y || 0, g);
        const sel = n.id === ctx.selectedId;
        c.beginPath();
        c.moveTo(g.cx, g.cy);
        c.lineTo(pt.x, pt.y);
        c.strokeStyle = n.isSelf
          ? selfBlue
          : (sel ? (isLight ? 'rgba(15, 23, 42, 0.55)' : 'rgba(255, 255, 255, 0.65)') : (isLight ? 'rgba(15, 23, 42, 0.18)' : 'rgba(255, 255, 255, 0.22)'));
        c.lineWidth = (n.isSelf || sel) ? 2 : 1.2;
        c.stroke();
      }

      // Listener center badge
      c.beginPath();
      c.arc(g.cx, g.cy, 15, 0, Math.PI * 2);
      c.fillStyle = isLight ? 'rgba(255,255,255,0.92)' : 'rgba(24,28,36,0.92)';
      c.fill();
      c.strokeStyle = isLight ? 'rgba(15,23,42,0.22)' : 'rgba(255,255,255,0.26)';
      c.lineWidth = 1.4;
      c.stroke();
      c.fillStyle = textMain;
      c.font = '600 10.5px "HarmonyOS Sans SC","Microsoft YaHei UI",sans-serif';
      c.textAlign = 'center';
      c.fillText('听众', g.cx, g.cy + 3.8);

      // Device orbs: Blue = THIS device (isSelf); Selected = outer highlight ring
      for (const n of nodes) {
        const pt = nodeToCanvas(n.x || 0, n.y || 0, g);
        const sel = n.id === ctx.selectedId;
        const isMe = Boolean(n.isSelf);
        const lvl = Math.min(1, Math.max(0, Number(n.level) || 0));

        // Live audio pulse halo
        if (lvl > 0.02) {
          c.beginPath();
          c.arc(pt.x, pt.y, 23 + lvl * 16, 0, Math.PI * 2);
          c.strokeStyle = isMe
            ? `rgba(56, 189, 248, ${0.22 + lvl * 0.48})`
            : (isLight ? `rgba(15, 23, 42, ${0.14 + lvl * 0.35})` : `rgba(255, 255, 255, ${0.16 + lvl * 0.4})`);
          c.lineWidth = 2;
          c.stroke();
        }

        // Selection ring around currently edited node
        if (sel) {
          c.beginPath();
          c.arc(pt.x, pt.y, 25.5, 0, Math.PI * 2);
          c.strokeStyle = isMe ? selfBlue : (isLight ? '#0f172a' : '#ffffff');
          c.lineWidth = 1.8;
          c.setLineDash([4, 3]);
          c.stroke();
          c.setLineDash([]);
        }

        // Orb body: BLUE exclusively for THIS device!
        c.beginPath();
        c.arc(pt.x, pt.y, sel ? 21 : 19, 0, Math.PI * 2);
        c.fillStyle = isMe
          ? selfBlueFill
          : (isLight ? 'rgba(255, 255, 255, 0.92)' : 'rgba(42, 49, 64, 0.94)');
        c.fill();
        c.lineWidth = isMe ? 2.2 : 1.5;
        c.strokeStyle = isMe
          ? (isLight ? '#0369a1' : '#e0f2fe')
          : (n.status === 'connected'
            ? (isLight ? 'rgba(15, 23, 42, 0.28)' : 'rgba(255, 255, 255, 0.38)')
            : 'rgba(251, 191, 36, 0.85)');
        c.stroke();

        // Role badge text inside orb
        c.fillStyle = isMe ? (isLight ? '#ffffff' : '#06131f') : textMain;
        c.font = '700 11.5px "HarmonyOS Sans SC","Microsoft YaHei UI",sans-serif';
        c.textAlign = 'center';
        c.fillText(n.badge || '全频', pt.x, pt.y + 4);

        // Device name underneath
        const shortName = String(n.name || '设备').slice(0, 10) + (isMe ? ' (本机)' : '');
        c.font = isMe ? '600 11px "HarmonyOS Sans SC","Microsoft YaHei UI",sans-serif' : '500 11px "HarmonyOS Sans SC","Microsoft YaHei UI",sans-serif';
        c.fillStyle = isMe ? selfBlue : textMain;
        const nameY = Math.min(g.hPx - 6, pt.y + 34);
        c.fillText(shortName, pt.x, nameY);
      }

      c.restore();
      ctx.rafId = requestAnimationFrame(drawStage);
    }

    function hitTestNode(clientX, clientY) {
      const rect = canvas.getBoundingClientRect();
      const px = clientX - rect.left;
      const py = clientY - rect.top;
      const g = stageGeometry();
      const nodes = (latestState && latestState.nodes) || [];
      let hit = null;
      let minDist = 30;
      for (const n of nodes) {
        const pt = nodeToCanvas(n.x || 0, n.y || 0, g);
        const d = Math.hypot(px - pt.x, py - pt.y);
        if (d < minDist) { minDist = d; hit = n; }
      }
      return hit;
    }

    function openNodeCtxMenu(node, clientX, clientY) {
      closeNodeCtxMenu();
      if (!node) return;
      const pop = h('div', 'sf-node-ctx');
      const headEl = h('div', 'sf-node-ctx-head', `${node.name || '设备'}${node.isSelf ? '（本机）' : ''}`);
      pop.appendChild(headEl);

      const addItem = (label, danger, onClick) => {
        const btn = h('button', 'sf-node-ctx-item' + (danger ? ' danger' : ''), label);
        btn.type = 'button';
        btn.onclick = (e) => {
          e.stopPropagation();
          closeNodeCtxMenu();
          onClick();
        };
        pop.appendChild(btn);
      };

      const active = isActive(latestState);
      addItem('刷新同步', false, async () => {
        await refreshDevices();
        if (active) {
          await window.soundfield.recheckSync('node-refresh').catch(() => {});
          hostApi.notify(`已刷新「${node.name || '设备'}」并重新自检对齐`);
        } else {
          hostApi.notify('已刷新附近可用设备');
        }
      });

      addItem('试音定位', false, () => {
        window.soundfield.chime(node.id, 'locate', 160).catch(() => {});
      });

      if (!node.isSelf) {
        addItem('移出声场', true, async () => {
          await window.soundfield.remove(node.id).catch(() => {});
          hostApi.notify(`已将「${node.name || '设备'}」移出声场`);
        });
      }

      addItem(active ? '退出声场' : '关闭面板', true, async () => {
        if (active) {
          await window.soundfield.leaveSlave().catch(() => {});
          hostApi.notify('已退出多设备声场');
        } else {
          closeSelf();
        }
      });

      document.body.appendChild(pop);
      nodeCtxEl = pop;

      const bw = pop.offsetWidth || 168;
      const bh = pop.offsetHeight || 150;
      const left = Math.max(12, Math.min(window.innerWidth - bw - 12, clientX + 4));
      const top = Math.max(42, Math.min(window.innerHeight - bh - 12, clientY + 4));
      pop.style.left = left + 'px';
      pop.style.top = top + 'px';

      const onOutsideDown = (ev) => {
        if (!pop.contains(ev.target)) closeNodeCtxMenu();
      };
      const onKey = (ev) => {
        if (ev.key === 'Escape') {
          ev.stopPropagation();
          closeNodeCtxMenu();
        }
      };
      const onScroll = () => closeNodeCtxMenu();
      setTimeout(() => {
        window.addEventListener('pointerdown', onOutsideDown, true);
        window.addEventListener('keydown', onKey, true);
        scrollArea.addEventListener('scroll', onScroll, { passive: true });
      }, 0);
      nodeCtxCleanup = () => {
        window.removeEventListener('pointerdown', onOutsideDown, true);
        window.removeEventListener('keydown', onKey, true);
        scrollArea.removeEventListener('scroll', onScroll);
      };
    }

    // Pointer interaction on canvas (left-click drags, right-click opens node Refresh / Exit context menu)
    canvas.addEventListener('pointerdown', (ev) => {
      closeNodeCtxMenu();
      if (ev.pointerType === 'mouse' && ev.button !== 0) return;
      const hit = hitTestNode(ev.clientX, ev.clientY);
      if (hit) {
        ctx.selectedId = hit.id;
        ctx.draggingId = hit.id;
        canvas.setPointerCapture(ev.pointerId);
        renderTuning();
      }
    });

    canvas.addEventListener('contextmenu', (ev) => {
      ev.preventDefault();
      ev.stopPropagation();
      const hit = hitTestNode(ev.clientX, ev.clientY);
      if (hit) {
        ctx.selectedId = hit.id;
        renderTuning();
        openNodeCtxMenu(hit, ev.clientX, ev.clientY);
      } else {
        closeNodeCtxMenu();
      }
    });

    canvas.addEventListener('pointermove', (ev) => {
      if (!ctx.draggingId) return;
      const rect = canvas.getBoundingClientRect();
      const g = stageGeometry();
      const pos = canvasToNode(ev.clientX - rect.left, ev.clientY - rect.top, g);
      const node = (latestState && latestState.nodes || []).find(n => n.id === ctx.draggingId);
      if (node) { node.x = pos.x; node.y = pos.y; }
      const now = Date.now();
      if (now - ctx.lastDragSendAt >= 55) {
        ctx.lastDragSendAt = now;
        window.soundfield.updateNode(ctx.draggingId, { x: pos.x, y: pos.y, dragging: true }).catch(() => {});
      }
    });

    const endDrag = (ev) => {
      if (!ctx.draggingId) return;
      const id = ctx.draggingId;
      ctx.draggingId = '';
      try { canvas.releasePointerCapture(ev.pointerId); } catch (_) {}
      const node = (latestState && latestState.nodes || []).find(n => n.id === id);
      if (node) {
        window.soundfield.updateNode(id, { x: node.x, y: node.y, dragging: false }).catch(() => {});
      }
    };
    canvas.addEventListener('pointerup', endDrag);
    canvas.addEventListener('pointercancel', endDrag);

    function renderPresets() {
      const cur = (latestState && latestState.preset) || 'auto';
      if (ctx.presetSignature === cur) return;
      ctx.presetSignature = cur;
      presetBar.replaceChildren();
      PRESETS.forEach(([id, label]) => {
        const btn = h('button', 'sf-chip' + (cur === id ? ' active' : ''), label);
        btn.onclick = () => { window.soundfield.setPreset(id).catch(() => {}); };
        presetBar.appendChild(btn);
      });
    }

    function renderTray() {
      const joinedIds = new Set(((latestState && latestState.nodes) || []).map(n => n.id));
      const avail = (ctx.devices || []).filter(d => d && d.id && !joinedIds.has(d.id));
      const sig = avail.map(d => `${d.id}|${d.name || ''}|${d.address || ''}`).join(';');
      if (ctx.traySignature === sig && trayList.childElementCount > 0) return;
      ctx.traySignature = sig;
      trayList.replaceChildren();
      if (!avail.length) {
        trayList.appendChild(h('div', 'sf-empty', '未发现更多同局域网在线设备，请确认手机/平板/电脑处于同一 Wi-Fi 且已打开 LxMine。'));
        return;
      }
      avail.forEach(dev => {
        const chip = h('div', 'sf-dev-chip');
        const info = h('div', 'sf-dev-chip-info');
        info.append(h('strong', '', dev.name || 'LxMine 设备'), h('small', '', `${platformLabel(dev.platform)} · ${dev.address || ''}`));
        const addBtn = h('button', 'pill-btn accent', '+ 加入声场');
        addBtn.onclick = async () => {
          addBtn.disabled = true;
          try {
            hostApi.ensureAudioFxGraph?.();
            await window.soundfield.invite(dev.id, {});
            ctx.selectedId = dev.id;
            hostApi.notify(`已邀请「${dev.name}」加入声场`);
          } catch (err) {
            hostApi.notify('邀请失败：' + (err && err.message || err));
          } finally {
            addBtn.disabled = false;
          }
        };
        chip.append(info, addBtn);
        trayList.appendChild(chip);
      });
    }

    function renderTuning() {
      const nodes = (latestState && latestState.nodes) || [];
      let sel = nodes.find(n => n.id === ctx.selectedId) || nodes.find(n => n.isSelf) || nodes[0];
      if (!sel) return;
      ctx.selectedId = sel.id;

      const statusTxt = sel.isSelf
        ? '本机'
        : (sel.status === 'connected' ? `已同步${Number(sel.rttMs) > 0 ? ` · RTT ${Number(sel.rttMs).toFixed(1)}ms` : ''}` : (sel.status === 'inviting' ? '连接加入中…' : '自动重连中…'));
      const gainPct = Math.round(Math.max(0, Math.min(150, (Number(sel.gain) || 1) * 100)));
      const delayInt = Math.round(Math.max(-180, Math.min(180, Number(sel.delayMs) || 0)));
      const haasVal = Number(sel.autoHaasDelayMs) || 0;
      const structKey = `${sel.id}|${sel.role}|${nodes.length > 1 ? 1 : 0}|${sel.isSelf ? 1 : 0}`;

      // In-place update when structure hasn't changed — NEVER tear down sliders during playback RMS ticks or dragging!
      if (ctx.tuningDom && ctx.tuningStructureKey === structKey) {
        const d = ctx.tuningDom;
        d.titleEl.textContent = `${sel.name} (${sel.badge || '全频'})`;
        d.subEl.textContent = `${platformLabel(sel.platform)} · ${statusTxt}`;
        if (!ctx.sliderDragging && document.activeElement !== d.gSlider) {
          d.gSlider.value = String(gainPct);
          d.gVal.textContent = `${gainPct}%`;
        }
        if (!ctx.sliderDragging && document.activeElement !== d.dSlider) {
          d.dSlider.value = String(delayInt);
          d.dVal.textContent = `${delayInt >= 0 ? '+' : ''}${delayInt}ms`;
        }
        if (d.haasEl) {
          d.haasEl.textContent = haasVal > 0.1 ? `距离自动补偿 +${haasVal.toFixed(1)}ms` : '';
          d.haasEl.classList.toggle('hidden', haasVal <= 0.1);
        }
        return;
      }

      ctx.tuningStructureKey = structKey;
      tuningWrap.replaceChildren();

      const top = h('div', 'sf-tuning-top');
      const copy = h('div', 'sf-tuning-title');
      const titleEl = h('strong', '', `${sel.name} (${sel.badge || '全频'})`);
      const subEl = h('small', '', `${platformLabel(sel.platform)} · ${statusTxt}`);
      copy.append(titleEl, subEl);
      const topBtns = h('div', 'sf-tuning-actions');
      const chimeBtn = h('button', 'pill-btn', '试音');
      chimeBtn.onclick = () => {
        window.soundfield.chime(sel.id, 'locate', 80).catch(() => {});
        hostApi.notify(`已向「${sel.name}」发送定位试音`);
      };
      topBtns.appendChild(chimeBtn);
      if (nodes.length > 1) {
        const rmBtn = h('button', 'pill-btn sf-danger-btn', sel.isSelf ? '退出' : '移出');
        rmBtn.onclick = () => {
          if (sel.isSelf) {
            window.soundfield.leaveSlave().catch(() => {});
          } else {
            window.soundfield.remove(sel.id).catch(() => {});
            ctx.selectedId = latestState?.selfId || '';
          }
        };
        topBtns.appendChild(rmBtn);
      }
      top.append(copy, topBtns);

      // Role chips
      const roleRow = h('div', 'sf-role-row');
      ROLES.forEach(([rid, rlabel]) => {
        const b = h('button', 'sf-chip sf-chip-sm' + (sel.role === rid ? ' active' : ''), rlabel);
        b.onclick = () => window.soundfield.updateNode(sel.id, { role: rid }).catch(() => {});
        roleRow.appendChild(b);
      });

      const endSliderDrag = () => { ctx.sliderDragging = false; };

      // Gain slider (always integer %, live-throttled while sliding, never destroyed mid-drag!)
      const gainRow = h('div', 'sf-slider-row');
      gainRow.appendChild(h('span', 'sf-slider-label', '独立音量'));
      const gSlider = h('input', 'bg-opacity-slider');
      gSlider.type = 'range'; gSlider.min = '0'; gSlider.max = '150'; gSlider.step = '1';
      gSlider.value = String(gainPct);
      const gVal = h('span', 'sf-slider-val', `${gainPct}%`);
      gSlider.addEventListener('pointerdown', () => { ctx.sliderDragging = true; });
      gSlider.addEventListener('pointerup', endSliderDrag);
      gSlider.addEventListener('pointercancel', endSliderDrag);
      gSlider.oninput = () => {
        const pct = Math.max(0, Math.min(150, Math.round(Number(gSlider.value) || 0)));
        const g = Math.round(pct) / 100;
        gVal.textContent = `${pct}%`;
        if (sel.isSelf && isSlaveMode()) window.LxMineSoundfieldAudio?.setSlaveGain?.(g);
        const now = Date.now();
        if (now - ctx.lastGainSendAt >= 50) {
          ctx.lastGainSendAt = now;
          window.soundfield.updateNode(sel.id, { gain: g, dragging: true }).catch(() => {});
        }
      };
      gSlider.onchange = () => {
        ctx.sliderDragging = false;
        const pct = Math.max(0, Math.min(150, Math.round(Number(gSlider.value) || 0)));
        const g = Math.round(pct) / 100;
        gSlider.value = String(pct);
        gVal.textContent = `${pct}%`;
        window.soundfield.updateNode(sel.id, { gain: g, dragging: false }).catch(() => {});
      };
      gainRow.append(gSlider, gVal);

      // Delay slider + precision nudge (always integer ms!)
      const delayRow = h('div', 'sf-slider-row');
      delayRow.appendChild(h('span', 'sf-slider-label', '延时微调'));
      const dSlider = h('input', 'bg-opacity-slider');
      dSlider.type = 'range'; dSlider.min = '-180'; dSlider.max = '180'; dSlider.step = '1';
      dSlider.value = String(delayInt);
      const dVal = h('span', 'sf-slider-val', `${delayInt >= 0 ? '+' : ''}${delayInt}ms`);
      dSlider.addEventListener('pointerdown', () => { ctx.sliderDragging = true; });
      dSlider.addEventListener('pointerup', endSliderDrag);
      dSlider.addEventListener('pointercancel', endSliderDrag);
      dSlider.oninput = () => {
        const ms = Math.max(-180, Math.min(180, Math.round(Number(dSlider.value) || 0)));
        dVal.textContent = `${ms >= 0 ? '+' : ''}${ms}ms`;
        const now = Date.now();
        if (now - ctx.lastDelaySendAt >= 60) {
          ctx.lastDelaySendAt = now;
          window.soundfield.updateNode(sel.id, { delayMs: ms, dragging: true }).catch(() => {});
        }
      };
      dSlider.onchange = () => {
        ctx.sliderDragging = false;
        const ms = Math.max(-180, Math.min(180, Math.round(Number(dSlider.value) || 0)));
        dSlider.value = String(ms);
        dVal.textContent = `${ms >= 0 ? '+' : ''}${ms}ms`;
        window.soundfield.updateNode(sel.id, { delayMs: ms, dragging: false }).catch(() => {});
      };
      delayRow.append(dSlider, dVal);

      const nudgeRow = h('div', 'sf-nudge-row');
      [[-5, '-5ms'], [-1, '-1ms'], [0, '归零'], [1, '+1ms'], [5, '+5ms']].forEach(([delta, txt]) => {
        const nb = h('button', 'sf-nudge-btn', txt);
        nb.onclick = () => {
          const curNode = ((latestState && latestState.nodes) || []).find(n => n.id === sel.id) || sel;
          const next = delta === 0 ? 0 : Math.max(-180, Math.min(180, Math.round((Number(curNode.delayMs) || 0) + delta)));
          window.soundfield.updateNode(sel.id, { delayMs: next, dragging: false }).catch(() => {});
        };
        nudgeRow.appendChild(nb);
      });
      const haasEl = h('span', 'sf-haas-tag' + (haasVal > 0.1 ? '' : ' hidden'), haasVal > 0.1 ? `距离自动补偿 +${haasVal.toFixed(1)}ms` : '');
      nudgeRow.appendChild(haasEl);

      tuningWrap.append(top, roleRow, gainRow, delayRow, nudgeRow);
      ctx.tuningDom = { titleEl, subEl, gSlider, gVal, dSlider, dVal, haasEl };
    }

    function renderRoomPresets() {
      const list = (latestState && latestState.presets) || [];
      const sig = list.map(p => `${p.id}|${p.name}|${(p.nodes || []).length}`).join(';');
      if (ctx.roomSignature === sig && roomList.childElementCount > 0) return;
      ctx.roomSignature = sig;
      roomList.replaceChildren();
      if (!list.length) {
        roomList.appendChild(h('div', 'sf-empty', '调整好设备摆位与延时后，可保存为房间方案，下次一键恢复。'));
        return;
      }
      list.forEach(p => {
        const row = h('div', 'sf-room-row');
        const info = h('div', 'sf-room-info');
        info.append(h('strong', '', p.name), h('small', '', `${(p.nodes || []).length} 台设备`));
        const acts = h('div', 'sf-room-acts');
        const applyBtn = h('button', 'pill-btn accent', '一键恢复');
        applyBtn.onclick = async () => {
          try {
            hostApi.ensureAudioFxGraph?.();
            const r = await window.soundfield.applyRoomPreset(p.id);
            hostApi.notify(`已恢复「${p.name}」（邀请 ${r && r.invited || 0} 台在线设备）`);
          } catch (err) {
            hostApi.notify('恢复失败：' + (err && err.message || err));
          }
        };
        const delBtn = h('button', 'pill-btn', '删除');
        delBtn.onclick = () => window.soundfield.deleteRoomPreset(p.id).catch(() => {});
        acts.append(applyBtn, delBtn);
        row.append(info, acts);
        roomList.appendChild(row);
      });
    }

    ctx.refreshBody = () => {
      subEl.textContent = summaryText(latestState);
      const active = isActive(latestState);
      const checking = Boolean(latestState && latestState.syncState === 'checking');
      recheckBtn.classList.toggle('hidden', !active);
      recheckBtn.disabled = checking;
      leaveBtn.classList.toggle('hidden', !active);
      dissolveBtn.classList.toggle('hidden', !active);
      calBtn.disabled = ctx.calibrating || !active;
      updateBanner();
      renderPresets();
      renderTray();
      renderTuning();
      renderRoomPresets();
    };

    ctx.refreshBody();
    refreshDevices();
    ctx.rafId = requestAnimationFrame(drawStage);
  }

  function handleStateUpdate(snap) {
    const prevMode = latestState && latestState.mode;
    latestState = snap;
    window.LxMineSoundfieldAudio?.applyMasterSnapshot?.(snap);
    if (snap && snap.mode === 'master' && prevMode !== 'master') {
      hostApi?.ensureAudioFxGraph?.();
      hostApi?.pushPlaybackMeta?.(true);
    }
    if (snap && snap.mode === 'slave' && prevMode !== 'slave') {
      hostApi?.pauseLocalForSlave?.();
      hostApi?.notify?.('已加入多设备声场 · 可点击播放页右上角声场按钮随时调节');
    }
    if (snap && snap.mode === 'slave' && snap.slave) {
      const myNode = Array.isArray(snap.nodes) ? snap.nodes.find(n => n.isSelf) : null;
      if (myNode && typeof myNode.gain === 'number') {
        window.LxMineSoundfieldAudio?.setSlaveGain?.(myNode.gain);
      }
      hostApi?.syncPeerPlayer?.(snap);
    } else if (prevMode === 'slave' && (!snap || snap.mode !== 'slave')) {
      hostApi?.exitPeerPlayer?.();
    }
    updateInviteDialog(snap);
    if (openStudioCtx && openStudioCtx.backdrop && openStudioCtx.backdrop.isConnected) {
      openStudioCtx.refreshBody();
    }
    hostApi?.onSummaryChanged?.(snap);
  }

  function init(api) {
    hostApi = api;
    if (!window.soundfield) return;
    window.soundfield.onStateChange(handleStateUpdate);
    if (window.soundfield.onBarrierHold) {
      window.soundfield.onBarrierHold((payload) => hostApi?.onLeaderBarrierHold?.(payload));
    }
    if (window.soundfield.onBarrierCommit) {
      window.soundfield.onBarrierCommit((payload) => hostApi?.onLeaderBarrierCommit?.(payload));
    }
    if (window.soundfield.onRemotePlaybackCmd) {
      window.soundfield.onRemotePlaybackCmd((payload) => hostApi?.onRemotePlaybackCmd?.(payload));
    }
    window.soundfield.getState().then(handleStateUpdate).catch(() => {});
  }

  window.LxMineSoundfieldUI = {
    init,
    openStudioModal,
    summaryText,
    isActive,
    isSlaveMode,
    getState: () => latestState,
  };
})();
