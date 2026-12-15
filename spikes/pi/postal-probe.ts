// pi extension: forwards lifecycle events to the probe socket, turns a wake into a pi turn, and adds pending mail to a
// turn that is starting.
import { setTimeout as delay } from "node:timers/promises";
import { createAsker, hello, stayConnected, type Connection, type Wake } from "../wire.ts";

// The agent's shell inherits this process's environment, so the variable is blanked (DEC-003). `/new`, `/resume` and
// `/fork` load the extension again in the same process, so the value is kept on `globalThis`.
const kept = globalThis as { postalSocket?: string };
kept.postalSocket ??= process.env.POSTAL_SOCKET ?? "";
process.env.POSTAL_SOCKET = "";

const STALL_MS = 5000;

// `pi` and the event payloads are untyped: pi's types are not installed here.
export default function (pi: any) {
  let connection: Connection | undefined;
  let session: string;
  let requests = 0; // model calls since pi was last settled
  const undelivered = new Set<string>(); // wake and notice ids not yet seen in a model request
  const notices = new Map<string, "before" | "after" | undefined>(); // unreported notices, with their stall

  const send = (name: string, data: unknown, main?: boolean) =>
    connection?.send({ type: "event", name, session, main, data });
  const result = (wake_id: string, ok: boolean, detail: string) =>
    connection?.send({ type: "result", wake_id, ok, detail });
  const asker = createAsker((line) => connection?.send(line));

  function wake({ wake_id, body }: Wake, ctx: any) {
    const idle = ctx.isIdle();
    undelivered.add(wake_id);
    try {
      pi.sendMessage(
        { customType: "postal", content: body, display: true },
        { triggerTurn: true, deliverAs: "followUp" },
      );
      result(wake_id, true, `sendMessage called, idle=${idle}`);
    } catch (error) {
      result(wake_id, false, (error as Error).message);
    }
  }

  pi.on("session_start", (event: any, ctx: any) => {
    session = ctx.sessionManager.getSessionId();
    connection = stayConnected(kept.postalSocket, hello("pi", "extension", session), (line) => {
      if (line.type === "wake") wake(line, ctx);
      else if (line.type === "notice") asker.answer(line);
    });
    const { reason, previousSessionFile } = event;
    send("session_start", { reason, previousSessionFile, mode: ctx.mode }, true);
  });

  pi.on("before_agent_start", async (event: any) => {
    const message = event.messageType === "custom" ? event.message : undefined;
    send("before_agent_start", { messageType: event.messageType, message, keys: Object.keys(event) }, true);
    if (!kept.postalSocket) return;
    const notice = await asker.ask();
    if (!notice?.wake_id) return;
    if (notice.stall === "before") await delay(STALL_MS);
    undelivered.add(notice.wake_id);
    notices.set(notice.wake_id, notice.stall);
    return { message: { customType: "postal", content: notice.body, display: true } };
  });

  pi.on("context", async (event: any) => {
    const messages = JSON.stringify(event.messages);
    const firstSeen = [...undelivered].filter((id) => messages.includes(`[postal:${id}]`));
    send("context", { request: ++requests, firstSeen });
    for (const id of firstSeen) {
      undelivered.delete(id);
      if (!notices.has(id)) continue;
      result(id, true, `in model request ${requests}`);
      if (notices.get(id) === "after") await delay(STALL_MS);
      notices.delete(id);
    }
  });

  pi.on("agent_start", () => send("agent_start", {}));
  pi.on("turn_end", (event: any) => send("turn_end", { turnIndex: event.turnIndex, outcome: event.outcome }));
  pi.on("session_tree", (event: any) => send("session_tree", { newLeafId: event.newLeafId, oldLeafId: event.oldLeafId }));
  pi.on("agent_settled", (event: any) => {
    send("agent_settled", { aborted: event.aborted, requests });
    requests = 0;
  });

  pi.on("session_shutdown", async (event: any) => {
    send("session_shutdown", { reason: event.reason });
    const closing = connection;
    connection = undefined;
    await closing?.close();
  });
}
