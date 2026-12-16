#!/usr/bin/env node
/**
 * 轻量桌面悬浮 HUD 数据桥 (hud/hud-bridge.mjs)
 * 职责：无需 CDP (--remote-debugging-port) 也不改 app.asar，直接读取本地语言服务器与会话账本，
 * 每隔 2.5s 向 stdout 输出一行精简 JSON 供 macOS 原生悬浮窗实时渲染。
 */

import { createRequire } from 'node:module';
import { existsSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import readline from 'node:readline';
import { fileURLToPath } from 'node:url';

// 确保第三方或底层诊断 log 只写 stderr，保持 stdout 纯净为逐行 JSON
console.log = (...args) => console.error(...args);
console.info = (...args) => console.error(...args);

const require = createRequire(import.meta.url);
const __DIR = dirname(fileURLToPath(import.meta.url));

function resolveBridgeRoot() {
  const idx = process.argv.indexOf('--root');
  if (idx >= 0 && process.argv[idx + 1]) {
    const p = resolve(String(process.argv[idx + 1]));
    if (existsSync(join(p, 'live-host.js'))) return p;
  }
  const home = process.env.HOME || '';
  const candidates = [
    resolve(__DIR, '..'),
    join(home, '.gemini', 'config', 'plugins', 'context-viewer'),
    join(home, 'work', 'antigravity-context-viewer')
  ];
  for (const c of candidates) {
    if (c && existsSync(join(c, 'live-host.js'))) return c;
  }
  throw new Error('Cannot locate antigravity-context-viewer root containing live-host.js');
}

const ROOT = resolveBridgeRoot();
const { startEmbeddedLiveHost } = require(join(ROOT, 'live-host.js'));
const { connect } = require(join(ROOT, 'local-api.js'));

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function pickBucket(pool, winKey) {
  const buckets = Array.isArray(pool?.buckets) ? pool.buckets : [];
  return buckets.find((b) => String(b?.windowKey || '').toLowerCase() === winKey) || null;
}

function pctFromBucket(bucket) {
  if (!bucket) return null;
  if (bucket.remainingPercent != null && Number.isFinite(Number(bucket.remainingPercent))) {
    return Math.round(Number(bucket.remainingPercent) * 10) / 10;
  }
  if (bucket.remainingFraction != null && Number.isFinite(Number(bucket.remainingFraction))) {
    return Math.round(Number(bucket.remainingFraction) * 1000) / 10;
  }
  return null;
}

function formatResetShort(bucket) {
  const atMs = Number(bucket?.resetAtMs || 0);
  if (atMs > Date.now()) {
    const diffMin = Math.max(1, Math.round((atMs - Date.now()) / 60000));
    const d = Math.floor(diffMin / 1440);
    const h = Math.floor((diffMin % 1440) / 60);
    const m = diffMin % 60;
    if (d > 0) return `${d}d ${h}h`;
    if (h > 0) return `${h}h ${m}m`;
    return `${m}m`;
  }
  return String(bucket?.countdownText || bucket?.resetTimeText || '');
}

function choosePrimaryPool(pools, modelLabel) {
  if (!Array.isArray(pools) || pools.length === 0) return null;
  const ml = String(modelLabel || '').toLowerCase();
  if (ml.includes('claude') || ml.includes('gpt')) {
    const p3 = pools.find((p) => String(p?.poolKey || '').includes('3p') || String(p?.title || '').toLowerCase().includes('claude'));
    if (p3) return p3;
  }
  return pools.find((p) => String(p?.poolKey || '').includes('gemini')) || pools[0];
}

async function resolveActiveTrajectory() {
  try {
    const api = await connect();
    const res = await api.rpc('GetAllCascadeTrajectories', {});
    const map = res?.trajectorySummaries && typeof res.trajectorySummaries === 'object' ? res.trajectorySummaries : {};
    let bestId = '';
    let bestScore = -1;
    let anyRunning = false;
    for (const [id, entry] of Object.entries(map)) {
      if (!UUID_RE.test(String(id || ''))) continue;
      const status = String(entry?.status || '');
      const isRun = /RUNNING|STREAM|THINK/i.test(status);
      if (isRun) anyRunning = true;
      const ts = Date.parse(entry?.lastModifiedTime || entry?.updatedAt || '') || 0;
      const score = (isRun ? 1e15 : 0) + ts + (Number(entry?.stepCount || 0) * 10);
      if (score > bestScore) {
        bestScore = score;
        bestId = id;
      }
    }
    return { activeId: bestId, running: anyRunning, lsConnected: true };
  } catch {
    return { activeId: '', running: false, lsConnected: false };
  }
}

async function main() {
  const host = await startEmbeddedLiveHost({
    getNativeBridgeState: () => ({ mountMode: 'sidecar-only' })
  });

  let busy = false;
  let lastHistoryAt = 0;
  let cachedHistory = null;
  let lastQuotaAt = 0;
  let cachedQuota = null;

  async function collectAndEmit(force = false) {
    if (busy) return;
    busy = true;
    try {
      const now = Date.now();
      const traj = await resolveActiveTrajectory();

      // token-history 体积较大且内部有增量缓存，每 5s 或强刷时更新一次
      if (force || !cachedHistory || now - lastHistoryAt >= 5000) {
        cachedHistory = await host.invokeLocal('/token-history', { force }).catch(() => cachedHistory);
        lastHistoryAt = now;
      }
      const quotaIntervalMs = traj.running ? 8000 : 15000;
      if (force || !cachedQuota || now - lastQuotaAt >= quotaIntervalMs) {
        cachedQuota = await host.invokeLocal('/quota', { force: true, manual: true }).catch(() => cachedQuota);
        lastQuotaAt = now;
      }

      const histData = cachedHistory?.data || {};
      const recentLogs = Array.isArray(histData.recentRequestLogs) ? histData.recentRequestLogs : [];
      const archives = Array.isArray(histData.crossSessionInsights?.sessionArchives)
        ? histData.crossSessionInsights.sessionArchives
        : [];
      const topProjects = Array.isArray(histData.crossSessionInsights?.topProjects)
        ? histData.crossSessionInsights.topProjects
        : [];

      const fallbackId = recentLogs[0]?.cascadeId || archives[0]?.cascadeId || '';
      const convId = traj.activeId || fallbackId;

      const scanRes = convId
        ? await host.invokeLocal('/scan', { id: convId, force }).catch(() => null)
        : null;
      const latest = scanRes?.data?.latest || {};
      const dbContext = scanRes?.data?.dbContext || null;

      const sessArchive = archives.find((a) => a && a.cascadeId === convId) || archives[0] || null;
      const sessLog = recentLogs.find((r) => r && r.cascadeId === convId) || recentLogs[0] || null;

      const modelLabel = String(latest?.model || sessArchive?.modelLabel || sessLog?.modelLabel || '--');
      let contextUsed = Number(latest?.used ?? latest?.input ?? 0);
      let contextBudget = Number(latest?.budget ?? 0);
      let instructionsAndTools = 0;
      let conversationTokens = contextUsed;

      if (dbContext && Array.isArray(dbContext.groups) && dbContext.groups.length > 0 && Number(dbContext.usedTokens || 0) > 0) {
        let instrSum = 0;
        let chatSum = 0;
        for (const g of dbContext.groups) {
          const t = Math.max(0, Number(g?.tokens || 0));
          if (String(g?.label || '') === 'Chat Messages') chatSum += t;
          else instrSum += t;
        }
        instructionsAndTools = instrSum;
        conversationTokens = chatSum;
        if (Number(dbContext.usedTokens) >= contextUsed) {
          contextUsed = Number(dbContext.usedTokens);
        }
        if (Number(dbContext.maxTokens || 0) > 0 && contextBudget <= 0) {
          contextBudget = Number(dbContext.maxTokens);
        }
      }

      const contextFree = Math.max(0, contextBudget > 0 ? contextBudget - contextUsed : 0);
      const contextPct = contextBudget > 0
        ? Math.round((contextUsed / contextBudget) * 1000) / 10
        : (Number.isFinite(Number(latest?.percent)) ? Math.round(Number(latest.percent) * 10) / 10 : null);

      const speedObj = latest?.speed || {};
      const tpsRaw = speedObj.displayTps ?? speedObj.streamingTps ?? speedObj.tps ?? sessLog?.streamingTps ?? sessLog?.tps ?? null;
      const tps = tpsRaw != null && Number.isFinite(Number(tpsRaw)) ? Math.round(Number(tpsRaw) * 10) / 10 : null;
      const ttftSec = speedObj.ttft != null && Number.isFinite(Number(speedObj.ttft)) ? Math.round(Number(speedObj.ttft) * 100) / 100 : null;
      const speedPhase = String(speedObj.phase || (traj.running ? 'streaming' : 'idle'));

      const cacheHitPct = latest?.cacheHitRate != null && Number.isFinite(Number(latest.cacheHitRate))
        ? Math.round(Number(latest.cacheHitRate) * 10) / 10
        : (sessLog?.cacheReadPct != null ? Math.round(Number(sessLog.cacheReadPct) * 10) / 10 : null);

      const poolsRaw = cachedQuota?.data?.snapshot?.pools || cachedQuota?.snapshot?.pools || [];
      const primaryPool = choosePrimaryPool(poolsRaw, modelLabel);
      const b5h = pickBucket(primaryPool, '5h');
      const b7d = pickBucket(primaryPool, 'weekly');

      const pools = poolsRaw.map((p) => {
        const w5 = pickBucket(p, '5h');
        const w7 = pickBucket(p, 'weekly');
        return {
          title: String(p?.title || p?.poolKey || 'Quota'),
          w5hPct: pctFromBucket(w5),
          w5hReset: formatResetShort(w5),
          w7dPct: pctFromBucket(w7),
          w7dReset: formatResetShort(w7)
        };
      });

      const projName = String(sessArchive?.project || sessArchive?.workspaceTag || '').trim() || '未归类';
      const projItem = topProjects.find((p) => p && p.name === projName) || null;
      const sum = histData.summary || {};

      const payload = {
        ok: true,
        ts: now,
        running: traj.running,
        lsConnected: traj.lsConnected,
        conversationId: convId,
        title: String(sessArchive?.title || sessLog?.sessionTitle || '等待会话…'),
        project: projName,
        modelLabel,
        contextUsed,
        contextBudget,
        contextPct,
        contextBreakdown: {
          instructionsAndTools,
          conversation: conversationTokens,
          free: contextFree
        },
        cacheHitPct,
        tps,
        ttftSec,
        speedPhase,
        quotaPoolTitle: String(primaryPool?.title || 'Quota'),
        quota5hPct: pctFromBucket(b5h),
        quota5hReset: formatResetShort(b5h),
        quota7dPct: pctFromBucket(b7d),
        quota7dReset: formatResetShort(b7d),
        pools,
        session: {
          totalTokens: Number(sessArchive?.totalTokens || 0),
          inputTokens: Number(sessArchive?.inputTokens || 0),
          outputTokens: Number(sessArchive?.outputTokens || 0),
          cacheReadTokens: Number(sessArchive?.cacheReadTokens || 0),
          costUSD: Number(sessArchive?.costUSD || 0),
          turnCount: Number(sessArchive?.turnCount || 0),
          callCount: Number(sessArchive?.callCount || 0)
        },
        projectTotal: {
          name: projName,
          sessionCount: Number(projItem?.count || 0),
          totalTokens: Number(projItem?.tokens || 0),
          costUSD: Number(projItem?.costUSD || 0)
        },
        todayTokens: Number(sum.todayTokens || 0),
        grandTotalTokens: Number(sum.grandTotalTokens || 0),
        totalCostUSD: Number(histData.costEstimate?.pricedCostUSD || 0)
      };

      process.stdout.write(`${JSON.stringify(payload)}\n`);
    } catch (err) {
      process.stdout.write(`${JSON.stringify({ ok: false, error: err?.message || String(err), ts: Date.now() })}\n`);
    } finally {
      busy = false;
    }
  }

  await collectAndEmit(false);
  const timer = setInterval(() => { void collectAndEmit(false); }, 2500);

  const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
  rl.on('line', (line) => {
    const cmd = String(line || '').trim().toLowerCase();
    if (cmd === 'force') void collectAndEmit(true);
    else if (cmd === 'refresh') void collectAndEmit(false);
    else if (cmd === 'quit' || cmd === 'exit') shutdown();
  });

  let shuttingDown = false;
  async function shutdown() {
    if (shuttingDown) return;
    shuttingDown = true;
    clearInterval(timer);
    try { rl.close(); } catch { }
    try { await host.stop(); } catch { }
    process.exit(0);
  }

  rl.on('close', () => { void shutdown(); });
  process.on('SIGTERM', () => { void shutdown(); });
  process.on('SIGINT', () => { void shutdown(); });
}

main().catch((err) => {
  process.stdout.write(`${JSON.stringify({ ok: false, error: err?.message || String(err), ts: Date.now() })}\n`);
  process.exit(1);
});
