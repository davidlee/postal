// pi extension: forwards lifecycle events to the probe socket and turns a wake into a pi turn.
import { connect, type Wake } from "../wire.ts";

const SOCKET = process.env.POSTAL_PROBE_SOCKET ?? "/run/postal/probe.sock";
const deliverAs = process.env.POSTAL_PI_DELIVER === "steer" ? "steer" : "followUp";

// `pi` and the event payloads are untyped: pi's types are not installed here.
export default function (pi: any) {
  let connection: ReturnType<typeof connect> | undefined;
  let session: string;
  let requests = 0; // model calls since pi was last settled
  const undelivered = new Set<string>(); // wake ids not yet seen in a model request

  const send = (name: string, data: unknown) => connection?.send({ type: "event", name, session, data });

  function wake({ wake_id, body }: Wake, ctx: any) {
    const result = (ok: boolean, detail: string) => connection?.send({ type: "result", wake_id, ok, detail });
    const idle = ctx.isIdle();
    undelivered.add(wake_id);
    try {
      pi.sendMessage({ customType: "postal", content: body, display: true }, { triggerTurn: true, deliverAs });
      result(true, `sendMessage called, idle=${idle}, deliverAs=${deliverAs}`);
    } catch (error) {
      result(false, (error as Error).message);
    }
  }

  pi.on("session_start", (event: any, ctx: any) => {
    session = ctx.sessionManager.getSessionId();
    connection = connect(SOCKET, (line) => {
      if (line.type === "wake") wake(line, ctx);
    });
    connection.send({ type: "hello", harness: "pi", role: "extension", pid: process.pid, session });
    send("config", { deliverAs });
    send("session_start", { reason: event.reason, previousSessionFile: event.previousSessionFile });
  });

  pi.on("before_agent_start", (event: any) => {
    const message = event.messageType === "custom" ? event.message : undefined;
    send("before_agent_start", { messageType: event.messageType, message });
  });

  pi.on("context", (event: any) => {
    const messages = JSON.stringify(event.messages);
    const firstSeen = [...undelivered].filter((id) => messages.includes(`[postal:${id}]`));
    for (const id of firstSeen) undelivered.delete(id);
    send("context", { request: ++requests, firstSeen });
  });

  pi.on("agent_start", () => send("agent_start", {}));
  pi.on("turn_end", (event: any) => send("turn_end", { turnIndex: event.turnIndex, outcome: event.outcome }));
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
