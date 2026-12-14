// Reports omp activity to the Paseo daemon when omp runs inside a Paseo terminal.
// Paseo injects PASEO_TERMINAL_ID / PASEO_ACTIVITY_TOKEN / PASEO_TERMINAL_ACTIVITY_URL
// into every terminal it spawns and accepts { terminalId, token, state } at that URL,
// where state is "running" | "idle" | "needs-input" (same contract as `paseo hooks`).
// Outside a Paseo terminal this extension is inert.
// @ts-nocheck

type ActivityState = "running" | "idle" | "needs-input";

const terminalId = process.env.PASEO_TERMINAL_ID;
const token = process.env.PASEO_ACTIVITY_TOKEN;
const url = process.env.PASEO_TERMINAL_ACTIVITY_URL;
// omp marks shells it spawns with OMPCODE=1; a nested omp must not report over the root session.
const nestedOmpSession = process.env.OMPCODE === "1";

let queue = Promise.resolve();

function post(state: ActivityState): void {
  queue = queue.then(async () => {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 500);
    try {
      await fetch(url, {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ terminalId, token, state }),
        signal: controller.signal,
      });
    } catch {
      // Fail open: activity reporting must never disturb the session.
    } finally {
      clearTimeout(timeout);
    }
  });
}

export default function (pi) {
  if (!terminalId || !token || !url || nestedOmpSession) {
    return;
  }

  let agentActive = false;
  let blockedCount = 0;
  let lastState: ActivityState | undefined;

  // Only the interactive root session reports; in-process subagents run without UI.
  const isRoot = (ctx) => ctx?.hasUI === true;

  function publish(): void {
    const next: ActivityState =
      blockedCount > 0 ? "needs-input" : agentActive ? "running" : "idle";
    if (next === lastState) {
      return;
    }
    lastState = next;
    post(next);
  }

  function block(): void {
    blockedCount += 1;
    publish();
  }

  function unblock(): void {
    blockedCount = Math.max(0, blockedCount - 1);
    publish();
  }

  pi.on("agent_start", (_event, ctx) => {
    if (!isRoot(ctx)) return;
    agentActive = true;
    publish();
  });

  pi.on("agent_end", (event, ctx) => {
    if (!isRoot(ctx) || event?.willContinue === true) return;
    agentActive = false;
    blockedCount = 0;
    publish();
  });

  pi.on("tool_approval_requested", (_event, ctx) => {
    if (isRoot(ctx)) block();
  });

  pi.on("tool_approval_resolved", (_event, ctx) => {
    if (isRoot(ctx)) unblock();
  });

  pi.on("tool_execution_start", (event, ctx) => {
    if (event?.toolName === "ask" && isRoot(ctx)) block();
  });

  pi.on("tool_execution_end", (event, ctx) => {
    if (event?.toolName === "ask" && isRoot(ctx)) unblock();
  });

  pi.on("session_switch", (_event, ctx) => {
    if (!isRoot(ctx)) return;
    agentActive = false;
    blockedCount = 0;
    publish();
  });
}
