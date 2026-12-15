// Codex MCP stub: a wake runs `codex queue` against the thread id that hook.ts saved at SessionStart.
import { execFile } from "node:child_process";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { serveStub } from "../mcp.ts";

serveStub("codex", async ({ body, wake_id }, sendEvent) => {
  const thread = readFileSync(join(process.env.POSTAL_PROBE_STATE!, "session"), "utf8");
  sendEvent({ type: "event", name: "queue_invoked", session: thread, data: { wake_id, at: new Date().toISOString() } });
  return new Promise((resolve, reject) => {
    execFile("codex", ["queue", "--thread", thread, "--message", body], (error, stdout, stderr) => {
      const detail = JSON.stringify({ exit: error ? error.code : 0, stdout, stderr, at: new Date().toISOString() });
      if (error) reject(new Error(detail));
      else resolve(detail);
    });
  });
});
