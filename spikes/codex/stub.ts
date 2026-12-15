// Codex MCP stub: a wake runs `codex queue` against the conversation that the wake names.
import { execFile } from "node:child_process";
import { serveStub } from "../mcp.ts";

serveStub("codex", async ({ body, wake_id, session }, sendEvent) => {
  if (!session) throw new Error("the wake names no conversation");
  sendEvent({ type: "event", name: "queue_invoked", session, data: { wake_id, at: new Date().toISOString() } });
  return new Promise((resolve, reject) => {
    execFile("codex", ["queue", "--thread", session, "--message", body], (error, stdout, stderr) => {
      const detail = JSON.stringify({ exit: error ? error.code : 0, stdout, stderr, at: new Date().toISOString() });
      if (error) reject(new Error(detail));
      else resolve(detail);
    });
  });
});
