(function () {
  'use strict';

  const els = {
    modePill: document.getElementById('ag-sc-mode-pill'),
    toggleDualBtn: document.getElementById('ag-sc-toggle-dual-btn'),
    cdpBanner: document.getElementById('ag-sc-cdp-banner'),
    relaunchBtn: document.getElementById('ag-sc-relaunch-btn'),
    versionTag: document.getElementById('ag-sc-version-tag'),
    refreshBtn: document.getElementById('ag-sc-refresh-btn'),
    toast: document.getElementById('ag-sc-toast'),
    kpiToday: document.getElementById('ag-sc-kpi-today'),
    kpiTotal: document.getElementById('ag-sc-kpi-total'),
    kpiCache: document.getElementById('ag-sc-kpi-cache'),
    kpiCost: document.getElementById('ag-sc-kpi-cost'),
    sessionProject: document.getElementById('ag-sc-session-project'),
    backActiveBtn: document.getElementById('ag-sc-back-active-btn'),
    sessionTitle: document.getElementById('ag-sc-session-title'),
    sessionSub: document.getElementById('ag-sc-session-sub'),
    ctxPct: document.getElementById('ag-sc-ctx-pct'),
    ctxRatio: document.getElementById('ag-sc-ctx-ratio'),
    ctxBar: document.getElementById('ag-sc-ctx-bar'),
    ctxLegend: document.getElementById('ag-sc-ctx-legend'),
    sessInput: document.getElementById('ag-sc-sess-input'),
    sessOutput: document.getElementById('ag-sc-sess-output'),
    sessThinking: document.getElementById('ag-sc-sess-thinking'),
    sessCache: document.getElementById('ag-sc-sess-cache'),
    sessCost: document.getElementById('ag-sc-sess-cost'),
    planTag: document.getElementById('ag-sc-plan-tag'),
    quotaRows: document.getElementById('ag-sc-quota-rows'),
    projCount: document.getElementById('ag-sc-proj-count'),
    clearProjBtn: document.getElementById('ag-sc-clear-proj-btn'),
    projTbody: document.getElementById('ag-sc-proj-tbody'),
    historyCount: document.getElementById('ag-sc-history-count'),
    activeFilterTag: document.getElementById('ag-sc-active-filter-tag'),
    searchInput: document.getElementById('ag-sc-search-input'),
    historyTbody: document.getElementById('ag-sc-history-tbody')
  };

  let latestSnapshot = null;
  let selectedSessionId = '';
  let selectedProject = '';
  let searchQuery = '';
  let toastTimer = null;

  function getSidecarToken() {
    try {
      const injected = window.__ANTIGRAVITY_SIDECAR_CONFIG__;
      if (injected && typeof injected.token === 'string' && injected.token) return injected.token;
      const params = new URLSearchParams(window.location.search || '');
      return params.get('token') || '';
    } catch {
      return '';
    }
  }

  function getConversationId() {
    try {
      if (window.sidecar && typeof window.sidecar.conversationId === 'string' && window.sidecar.conversationId) {
        return window.sidecar.conversationId;
      }
      const injected = window.__ANTIGRAVITY_SIDECAR_CONFIG__;
      if (injected && typeof injected.conversationId === 'string' && injected.conversationId) {
        return injected.conversationId;
      }
      const params = new URLSearchParams(window.location.search || '');
      return params.get('conversationId') || '';
    } catch {
      return '';
    }
  }

  async function apiPost(path, body) {
    const token = getSidecarToken();
    const headers = { 'Content-Type': 'application/json' };
    if (token) headers['x-sidecar-token'] = token;
    const res = await fetch(path, {
      method: 'POST',
      headers,
      body: JSON.stringify(body || {})
    });
    let data = null;
    try { data = await res.json(); } catch { }
    if (!res.ok) {
      return { ok: false, error: (data && data.error) || `HTTP ${res.status}` };
    }
    return data || { ok: false, error: 'Empty response' };
  }

  function showToast(msg) {
    if (!els.toast) return;
    els.toast.textContent = String(msg || '');
    els.toast.hidden = !msg;
    if (toastTimer) clearTimeout(toastTimer);
    if (msg) {
      toastTimer = setTimeout(() => { els.toast.hidden = true; }, 4000);
    }
  }

  function clearChildren(node) {
    if (!node) return;
    while (node.firstChild) node.removeChild(node.firstChild);
  }

  function fmtNum(n) {
    const num = Number(n || 0);
    if (!Number.isFinite(num)) return '--';
    if (num >= 1e9) return `${(num / 1e9).toFixed(2)}B`;
    if (num >= 1e6) return `${(num / 1e6).toFixed(2)}M`;
    if (num >= 1e3) return `${(num / 1e3).toFixed(1)}K`;
    return String(Math.round(num));
  }

  function fmtUsd(v) {
    const num = Number(v || 0);
    if (!Number.isFinite(num)) return '--';
    if (num === 0) return '$0.00';
    if (num < 0.01) return '<$0.01';
    return `$${num.toFixed(2)}`;
  }

  function fmtTimeShort(ts, fallbackDate) {
    const n = Number(ts || 0);
    if (n > 0) {
      const d = new Date(n);
      const mm = String(d.getMonth() + 1).padStart(2, '0');
      const dd = String(d.getDate()).padStart(2, '0');
      const hh = String(d.getHours()).padStart(2, '0');
      const mi = String(d.getMinutes()).padStart(2, '0');
      return `${mm}-${dd} ${hh}:${mi}`;
    }
    return fallbackDate || '--';
  }

  function renderKpis(summary) {
    if (!summary) return;
    els.kpiToday.textContent = fmtNum(summary.todayTokens);
    els.kpiTotal.textContent = fmtNum(summary.grandTotalTokens);
    els.kpiCache.textContent = `${Number(summary.cacheReadPct || 0).toFixed(1)}%`;
    els.kpiCost.textContent = fmtUsd(summary.totalCostUSD);
  }

  function renderSessionDetail(snap) {
    const analytics = snap?.usageAnalytics || {};
    const sessions = Array.isArray(analytics.sessions) ? analytics.sessions : [];
    const activeId = snap?.conversationId || '';
    const targetId = selectedSessionId || activeId || (sessions[0]?.id || '');
    const sessionRec = sessions.find((s) => s.id === targetId) || sessions[0] || null;

    els.backActiveBtn.hidden = !(selectedSessionId && activeId && selectedSessionId !== activeId);

    const scan = snap?.scan || {};
    const latest = scan?.latest || scan || {};

    if (sessionRec) {
      els.sessionTitle.textContent = sessionRec.title || sessionRec.id;
      els.sessionTitle.title = sessionRec.title || sessionRec.id;
      els.sessionProject.textContent = sessionRec.project || '未归类';
      els.sessionProject.hidden = false;
      const modelTxt = latest?.modelLabel || sessionRec.modelLabel || '--';
      els.sessionSub.textContent = `${modelTxt} · ${sessionRec.turnCount || 0} 轮 / ${sessionRec.callCount || 0} 次调用 · ${fmtTimeShort(sessionRec.updatedAt, sessionRec.date)}`;
      els.sessInput.textContent = fmtNum(sessionRec.inputTokens);
      els.sessOutput.textContent = fmtNum(sessionRec.outputTokens);
      els.sessThinking.textContent = sessionRec.thinkingTokens > 0 ? fmtNum(sessionRec.thinkingTokens) : '含于输出';
      els.sessCache.textContent = `${fmtNum(sessionRec.cacheReadTokens)} (${sessionRec.cacheHitPct.toFixed(1)}%)`;
      els.sessCost.textContent = fmtUsd(sessionRec.costUSD);
    } else {
      els.sessionTitle.textContent = latest?.modelLabel || '等待活跃会话…';
      els.sessionProject.hidden = true;
      els.sessionSub.textContent = '--';
      els.sessInput.textContent = '--';
      els.sessOutput.textContent = '--';
      els.sessThinking.textContent = '--';
      els.sessCache.textContent = '--';
      els.sessCost.textContent = '--';
    }

    const used = Number(latest?.inp ?? latest?.contextTokens ?? latest?.usedTokens ?? latest?.totalTokens ?? 0);
    const limit = Number(latest?.cap ?? latest?.contextLimit ?? latest?.maxTokens ?? latest?.windowLimit ?? 0);
    const pct = limit > 0 ? Math.min(100, Math.max(0, (used / limit) * 100)) : 0;
    els.ctxPct.textContent = limit > 0 ? `${pct.toFixed(1)}%` : '--%';
    els.ctxRatio.textContent = limit > 0 ? `${fmtNum(used)} / ${fmtNum(limit)}` : '-- / --';

    clearChildren(els.ctxBar);
    clearChildren(els.ctxLegend);

    const sessionTotal = scan?.session?.total || null;
    const rawSegs = [];
    if (sessionTotal && typeof sessionTotal === 'object') {
      const msgVal = Number(sessionTotal.user || 0) + Number(sessionTotal.assistant || 0);
      const toolVal = Number(sessionTotal.tools || sessionTotal.toolOutput || 0);
      const mcpVal = Number(sessionTotal.mcp || 0);
      const sysVal = Number(sessionTotal.system || sessionTotal.systemPrompt || 0);
      if (msgVal > 0) rawSegs.push({ label: '对话', val: msgVal, color: '#3b82f6' });
      if (toolVal > 0) rawSegs.push({ label: '工具', val: toolVal, color: '#f97316' });
      if (mcpVal > 0) rawSegs.push({ label: 'MCP', val: mcpVal, color: '#14b8a6' });
      if (sysVal > 0) rawSegs.push({ label: '系统', val: sysVal, color: '#eab308' });
    }
    const segments = rawSegs.length > 0
      ? rawSegs
      : (used > 0 ? [{ label: '已用', val: used, color: '#3b82f6' }] : []);
    const segSum = segments.reduce((acc, s) => acc + s.val, 0);
    const denom = limit > 0 ? Math.max(limit, segSum) : Math.max(1, segSum);
    for (const seg of segments) {
      const div = document.createElement('div');
      div.className = 'ag-sc-bar-seg';
      div.style.width = `${Math.min(100, (seg.val / denom) * 100)}%`;
      div.style.background = seg.color;
      els.ctxBar.appendChild(div);

      const item = document.createElement('span');
      item.className = 'ag-sc-legend-item';
      const dot = document.createElement('span');
      dot.className = 'ag-sc-dot';
      dot.style.background = seg.color;
      item.appendChild(dot);
      item.appendChild(document.createTextNode(`${seg.label} ${fmtNum(seg.val)}`));
      els.ctxLegend.appendChild(item);
    }
  }

  function renderQuota(quota) {
    clearChildren(els.quotaRows);
    const view = quota?.snapshot || quota || {};
    const planLabel = view?.planTierName || quota?.planTierSummary?.label || quota?.planName || quota?.planStatus?.tier || '--';
    els.planTag.textContent = String(planLabel);
    const pools = Array.isArray(view?.pools) && view.pools.length
      ? view.pools
      : (Array.isArray(quota?.pools) ? quota.pools : []);

    const flatRows = [];
    for (const pool of pools) {
      if (!pool) continue;
      const poolTitle = pool.title || pool.label || pool.key || '配额池';
      if (Array.isArray(pool.buckets) && pool.buckets.length > 0) {
        for (const b of pool.buckets) {
          if (!b) continue;
          const winTag = b.windowShort || (b.windowKey === '5h' ? '5H' : (b.windowKey === 'weekly' ? '7D' : (b.windowKey || '')));
          const pctRaw = b.remainingPercent ?? (Number.isFinite(Number(b.remainingFraction)) ? Number(b.remainingFraction) * 100 : null);
          flatRows.push({
            label: winTag ? `${poolTitle} · ${winTag}` : poolTitle,
            pct: pctRaw !== null && Number.isFinite(Number(pctRaw)) ? Math.max(0, Math.min(100, Number(pctRaw))) : null,
            resetText: b.resetText || ''
          });
        }
      } else {
        const pctRaw = pool.remainingPercent ?? pool.remainingPct ?? (Number.isFinite(Number(pool.remainingFraction)) ? Number(pool.remainingFraction) * 100 : null);
        flatRows.push({
          label: poolTitle,
          pct: pctRaw !== null && Number.isFinite(Number(pctRaw)) ? Math.max(0, Math.min(100, Number(pctRaw))) : null,
          resetText: pool.resetText || ''
        });
      }
    }

    if (flatRows.length === 0) {
      const empty = document.createElement('div');
      empty.className = 'ag-sc-muted';
      empty.textContent = quota?.error ? String(quota.error) : '等待配额快照…';
      els.quotaRows.appendChild(empty);
      return;
    }

    for (const item of flatRows.slice(0, 6)) {
      const row = document.createElement('div');
      row.className = 'ag-sc-quota-item';
      const head = document.createElement('div');
      head.className = 'ag-sc-quota-head';
      const left = document.createElement('span');
      left.textContent = item.label;
      const right = document.createElement('span');
      right.className = 'ag-sc-mono ag-sc-muted';
      right.textContent = `${item.pct !== null ? `${item.pct.toFixed(0)}%` : '--'}${item.resetText ? ` · ${item.resetText}` : ''}`;
      head.appendChild(left);
      head.appendChild(right);

      const bar = document.createElement('div');
      bar.className = 'ag-sc-bar';
      const seg = document.createElement('div');
      seg.className = 'ag-sc-bar-seg';
      const color = item.pct === null ? '#64748b' : (item.pct <= 10 ? '#ef4444' : (item.pct <= 30 ? '#f59e0b' : '#10b981'));
      seg.style.width = `${item.pct ?? 0}%`;
      seg.style.background = color;
      bar.appendChild(seg);

      row.appendChild(head);
      row.appendChild(bar);
      els.quotaRows.appendChild(row);
    }
  }

  function renderProjects(projects) {
    clearChildren(els.projTbody);
    const list = Array.isArray(projects) ? projects : [];
    els.projCount.textContent = `${list.length} 个项目`;
    els.clearProjBtn.hidden = !selectedProject;

    if (list.length === 0) {
      const tr = document.createElement('tr');
      const td = document.createElement('td');
      td.colSpan = 7;
      td.className = 'ag-sc-muted';
      td.textContent = '暂无项目统计数据';
      tr.appendChild(td);
      els.projTbody.appendChild(tr);
      return;
    }

    const maxTokens = Math.max(1, ...list.map((p) => Number(p.totalTokens || 0)));
    for (const p of list) {
      const tr = document.createElement('tr');
      if (selectedProject === p.name) tr.className = 'selected';
      tr.onclick = () => {
        selectedProject = selectedProject === p.name ? '' : p.name;
        renderProjects(list);
        renderHistory(latestSnapshot);
      };

      const tdName = document.createElement('td');
      const titleDiv = document.createElement('div');
      titleDiv.className = 'ag-sc-cell-title';
      titleDiv.textContent = p.name;
      const barWrap = document.createElement('div');
      barWrap.className = 'ag-sc-proj-bar';
      const barFill = document.createElement('span');
      barFill.style.width = `${Math.max(2, Math.round((Number(p.totalTokens || 0) / maxTokens) * 100))}%`;
      barWrap.appendChild(barFill);
      tdName.appendChild(titleDiv);
      tdName.appendChild(barWrap);

      const tdCount = document.createElement('td');
      tdCount.className = 'num';
      tdCount.textContent = String(p.sessionCount || 0);

      const tdTotal = document.createElement('td');
      tdTotal.className = 'num';
      tdTotal.textContent = fmtNum(p.totalTokens);

      const tdIn = document.createElement('td');
      tdIn.className = 'num';
      tdIn.textContent = fmtNum(p.inputTokens);

      const tdOut = document.createElement('td');
      tdOut.className = 'num';
      tdOut.textContent = fmtNum(p.outputTokens);

      const tdCache = document.createElement('td');
      tdCache.className = 'num';
      tdCache.textContent = `${fmtNum(p.cacheReadTokens)} (${Number(p.cacheHitPct || 0).toFixed(1)}%)`;

      const tdCost = document.createElement('td');
      tdCost.className = 'num';
      tdCost.textContent = fmtUsd(p.costUSD);

      tr.append(tdName, tdCount, tdTotal, tdIn, tdOut, tdCache, tdCost);
      els.projTbody.appendChild(tr);
    }
  }

  function renderHistory(snap) {
    clearChildren(els.historyTbody);
    const allSessions = Array.isArray(snap?.usageAnalytics?.sessions) ? snap.usageAnalytics.sessions : [];
    const q = searchQuery.trim().toLowerCase();
    const filtered = allSessions.filter((s) => {
      if (selectedProject && s.project !== selectedProject) return false;
      if (!q) return true;
      return (
        String(s.title || '').toLowerCase().includes(q) ||
        String(s.project || '').toLowerCase().includes(q) ||
        String(s.modelLabel || '').toLowerCase().includes(q)
      );
    });

    els.historyCount.textContent = `${filtered.length} / ${allSessions.length}`;
    if (selectedProject) {
      els.activeFilterTag.textContent = `项目: ${selectedProject}`;
      els.activeFilterTag.hidden = false;
    } else {
      els.activeFilterTag.hidden = true;
    }

    if (filtered.length === 0) {
      const tr = document.createElement('tr');
      const td = document.createElement('td');
      td.colSpan = 7;
      td.className = 'ag-sc-muted';
      td.textContent = '没有匹配的会话记录';
      tr.appendChild(td);
      els.historyTbody.appendChild(tr);
      return;
    }

    const activeId = selectedSessionId || snap?.conversationId || '';
    for (const s of filtered.slice(0, 120)) {
      const tr = document.createElement('tr');
      if (s.id === activeId) tr.className = 'selected';
      tr.onclick = () => {
        selectedSessionId = s.id;
        renderSessionDetail(latestSnapshot);
        renderHistory(latestSnapshot);
        void refreshSnapshot(false);
      };

      const tdTitle = document.createElement('td');
      const tDiv = document.createElement('div');
      tDiv.className = 'ag-sc-cell-title';
      tDiv.textContent = s.title || s.id;
      tDiv.title = s.title || s.id;
      const subDiv = document.createElement('div');
      subDiv.className = 'ag-sc-cell-sub';
      subDiv.textContent = `${fmtTimeShort(s.updatedAt, s.date)} · ${s.turnCount || 0} 轮 · ${s.source}`;
      tdTitle.append(tDiv, subDiv);

      const tdProj = document.createElement('td');
      const tag = document.createElement('span');
      tag.className = 'ag-sc-tag';
      tag.textContent = s.project || '未归类';
      tdProj.appendChild(tag);

      const tdModel = document.createElement('td');
      tdModel.className = 'ag-sc-muted';
      tdModel.textContent = s.modelLabel || '--';

      const tdTotal = document.createElement('td');
      tdTotal.className = 'num';
      tdTotal.textContent = fmtNum(s.totalTokens);

      const tdInOut = document.createElement('td');
      tdInOut.className = 'num';
      tdInOut.textContent = `${fmtNum(s.inputTokens)} / ${fmtNum(s.outputTokens)}`;

      const tdCache = document.createElement('td');
      tdCache.className = 'num';
      tdCache.textContent = `${Number(s.cacheHitPct || 0).toFixed(1)}%`;

      const tdCost = document.createElement('td');
      tdCost.className = 'num';
      tdCost.textContent = fmtUsd(s.costUSD);

      tr.append(tdTitle, tdProj, tdModel, tdTotal, tdInOut, tdCache, tdCost);
      els.historyTbody.appendChild(tr);
    }
  }

  function renderBridgeControls(snap) {
    const bridge = snap?.nativeBridgeState || {};
    const isDual = bridge.mountMode === 'dual';
    const cdpOk = Boolean(bridge.cdpConnected);
    const winCnt = Number(bridge.injectedWindowCount || 0);

    if (els.modePill) {
      els.modePill.className = `ag-sc-pill ${isDual ? (cdpOk ? 'ok' : 'warn') : ''}`;
      els.modePill.textContent = isDual
        ? (cdpOk ? `主窗口已挂载 · ${winCnt}` : '主窗口待重启')
        : '仅侧栏';
    }
    if (els.toggleDualBtn) {
      els.toggleDualBtn.textContent = isDual ? '切回仅侧栏' : '开启主窗口底栏';
    }
    if (els.cdpBanner) {
      els.cdpBanner.hidden = !(isDual && !cdpOk);
    }
  }

  async function refreshSnapshot(force = false) {
    try {
      const snap = await apiPost('/api/snapshot', {
        conversationId: getConversationId(),
        selectedSessionId,
        force
      });
      if (!snap || snap.ok === false) {
        if (force) showToast(`刷新失败: ${snap?.error || '未知错误'}`);
        return;
      }
      latestSnapshot = snap;
      els.versionTag.textContent = `v${snap.version || '--'}`;
      renderBridgeControls(snap);
      renderKpis(snap.usageAnalytics?.summary);
      renderSessionDetail(snap);
      renderQuota(snap.quota);
      renderProjects(snap.usageAnalytics?.projects);
      renderHistory(snap);
    } catch (err) {
      showToast(`请求失败: ${err?.message || err}`);
    }
  }

  els.toggleDualBtn.onclick = async () => {
    els.toggleDualBtn.disabled = true;
    try {
      const curDual = latestSnapshot?.nativeBridgeState?.mountMode === 'dual';
      const nextMode = curDual ? 'sidecar-only' : 'dual';
      const res = await apiPost('/api/mount-mode', { mode: nextMode });
      showToast(res?.ok ? (nextMode === 'dual' ? '已开启主窗口底栏挂载' : '已切回仅侧栏模式') : `切换失败: ${res?.error || '未知错误'}`);
      await refreshSnapshot(true);
    } finally {
      els.toggleDualBtn.disabled = false;
    }
  };

  els.relaunchBtn.onclick = async () => {
    els.relaunchBtn.disabled = true;
    try {
      const res = await apiPost('/api/relaunch', { cdpEnabled: true });
      showToast(res?.ok ? '正在通过调试启动器重启 Antigravity…' : `重启失败: ${res?.error || '未知错误'}`);
    } finally {
      els.relaunchBtn.disabled = false;
    }
  };

  els.refreshBtn.onclick = async () => {
    els.refreshBtn.disabled = true;
    try {
      await refreshSnapshot(true);
    } finally {
      els.refreshBtn.disabled = false;
    }
  };

  els.backActiveBtn.onclick = () => {
    selectedSessionId = '';
    void refreshSnapshot(false);
  };

  els.clearProjBtn.onclick = () => {
    selectedProject = '';
    renderProjects(latestSnapshot?.usageAnalytics?.projects);
    renderHistory(latestSnapshot);
  };

  els.searchInput.oninput = (e) => {
    searchQuery = String(e.target.value || '');
    renderHistory(latestSnapshot);
  };

  void refreshSnapshot(false);
  setInterval(() => {
    if (!document.hidden) void refreshSnapshot(false);
  }, 8000);
})();
