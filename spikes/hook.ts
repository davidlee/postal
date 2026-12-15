// Hook script shared by Claude and Codex: hook.ts <log|rewake|stop-block> [--harness codex] [--wait <seconds>]
// Every failure path exits 0 or 1. Exit 2 means "woken" to Claude, so only a wake may produce it.
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { text } from "node:stream/consumers";
import { parseArgs } from "node:util";
import { connect, type Harness, type Role, type Wake } from "./wire.ts";

const { positionals, values } = parseArgs({
  allowPositionals: true,
  options: { harness: { type: "string", default: "claude" }, wait: { type: "string", default: "110" } },
});
const mode = positionals[0];
const input = JSON.parse(await text(process.stdin));
const session: string = input.session_id;
const by: string = input.hook_event_name;
const socket = process.env.POSTAL_PROBE_SOCKET!;

const hello = (role: Role) =>
  ({ type: "hello", harness: values.harness as Harness, role, pid: process.pid, session }) as const;

function logEvent() {
  if (by === "SessionStart") writeFileSync(join(process.env.POSTAL_PROBE_STATE!, "session"), session);
  const connection = connect(socket, () => {});
  connection.send(hello("hook"));
  connection.send({ type: "event", name: by, session, turn: input.turn_id, data: input });
  return connection.close();
}

/** Wait for one wake, hand it to the harness, and exit. At the deadline, or if the broker goes away, exit 0. */
async function awaitWake(deliver: (wake: Wake) => number) {
  const finish = async (code: number) => {
    await connection.close();
    process.exit(code);
  };
  let woken = false;
  const connection = connect(
    socket,
    (line) => {
      if (line.type !== "wake" || woken) return;
      woken = true;
      const code = deliver(line);
      connection.send({ type: "result", wake_id: line.wake_id, ok: true, detail: `${mode} by ${by}, exit ${code}` });
      void finish(code);
    },
    (error) => {
      if (error) console.error(`postal probe: ${error.message}`);
      if (!woken) process.exit(0);
    },
  );
  connection.send(hello("hook-wake"));
  connection.send({ type: "event", name: "armed", session, turn: input.turn_id, data: { by, pid: process.pid } });
  setTimeout(() => void finish(0), Number(values.wait) * 1000);
}

if (mode === "log") {
  await logEvent();
} else if (mode === "rewake") {
  await awaitWake((wake) => {
    console.error(wake.body);
    return 2;
  });
} else if (mode === "stop-block") {
  // A turn this hook already continued ends normally, so the hook never loops.
  if (!input.stop_hook_active) {
    await awaitWake((wake) => {
      console.log(JSON.stringify({ decision: "block", reason: wake.body }));
      return 0;
    });
  }
} else {
  console.error(`unknown mode: ${mode}`);
  process.exit(1);
}
