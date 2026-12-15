// Stub broker: one Unix socket per probe launch, driven by commands on stdin.
import { randomUUID } from "node:crypto";
import { appendFileSync, mkdirSync, rmSync } from "node:fs";
import { createServer, type Server, type Socket } from "node:net";
import { homedir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { encode, lines, type Hello, type Line, type Notice, type Wake } from "./wire.ts";

type Connection = { id: number; socket: Socket; hello?: Hello };
type Launch = {
  server: Server;
  connections: Set<Connection>;
  closing: boolean;
  session?: string; // of the latest event marked `main`
  notice?: Notice; // queued until a result reports it written
};

const USAGE =
  "commands: open <launch> | wake <launch> <role|#conn> <text> | notice <launch> <none|before|after> <text> | close <launch> | ls";

export function createBroker(root: string, print: (text: string) => void) {
  const launches = new Map<string, Launch>();
  let lastConnection = 0;
  mkdirSync(root, { recursive: true, mode: 0o700 });

  function log(launch: string, dir: "in" | "out" | "broker", line: object, conn?: number) {
    const record = { ts: new Date().toISOString(), launch, conn, dir, line };
    appendFileSync(join(root, "broker.log.jsonl"), encode(record), { mode: 0o600 });
  }

  function accept(name: string, launch: Launch, socket: Socket) {
    if (launch.closing) return socket.destroy();
    const connection: Connection = { id: ++lastConnection, socket };
    launch.connections.add(connection);
    const record = (type: string, detail = {}) => log(name, "broker", { type, ...detail }, connection.id);
    record("connected");
    socket.on("error", (error) => record("error", { message: error.message }));
    socket.on("close", () => {
      launch.connections.delete(connection);
      record("disconnected");
    });
    lines<Line>(
      socket,
      (line) => {
        log(name, "in", line, connection.id);
        if (line?.type === "hello") {
          connection.hello = line;
          record("hello", { harness: line.harness, role: line.role });
        } else if (line?.type === "event" && line.main) {
          launch.session = line.session;
        } else if (line?.type === "ask") {
          answer(name, launch, connection);
        } else if (line?.type === "result" && line.ok && line.wake_id === launch.notice?.wake_id) {
          delete launch.notice;
        }
      },
      (text) => record("malformed", { text }),
    );
  }

  /** Only the first delivery stalls. */
  function answer(name: string, launch: Launch, { id, socket }: Connection) {
    const line: Notice = launch.notice ?? { type: "notice" };
    if (launch.notice) delete (launch.notice = { ...launch.notice }).stall;
    log(name, "out", line, id);
    socket.write(encode(line));
  }

  async function open(name: string) {
    if (!/^[a-z0-9-]+$/.test(name)) return print(`bad launch name: ${name}`);
    if (launches.has(name)) return print(`already open: ${name}`);
    const launch: Launch = { server: createServer(), connections: new Set(), closing: false };
    launches.set(name, launch);
    launch.server.on("connection", (socket) => accept(name, launch, socket));
    try {
      mkdirSync(join(root, name), { recursive: true, mode: 0o700 });
      rmSync(join(root, name, "probe.sock"), { force: true }); // left by a killed broker
      await new Promise<void>((resolve, reject) => {
        launch.server.once("error", reject);
        launch.server.listen(join(root, name, "probe.sock"), resolve);
      });
    } catch (error) {
      launches.delete(name);
      return print(`open failed: ${(error as Error).message}`);
    }
    log(name, "broker", { type: "opened" });
    print(`opened ${name}`);
  }

  const mark = (text: string) => {
    const wake_id = randomUUID().slice(0, 8);
    return { wake_id, body: `[postal:${wake_id}] ${text}` };
  };

  /** `to` is a role, meaning its newest connection, or `#` and a connection number from `ls`. */
  function wake(name: string, to: string, text: string) {
    const fail = (reason: string) => {
      log(name, "broker", { type: "dispatch_failed", to, reason });
      print(`dispatch_failed ${name} ${to}: ${reason}`);
    };
    const launch = launches.get(name);
    if (!launch || launch.closing) return fail("launch is not open");
    const target = [...launch.connections].findLast(
      (c) => c.socket.writable && c.hello && (`#${c.id}` === to || c.hello.role === to),
    );
    if (!target) return fail("no such live connection");
    if (target.hello!.role === "hook") return fail("hook connections are event-only");
    const line: Wake = { type: "wake", ...mark(text), session: launch.session };
    log(name, "out", line, target.id);
    target.socket.write(encode(line));
    print(`woke ${name} ${to} conn=${target.id} session=${line.session} wake_id=${line.wake_id}`);
  }

  function notice(name: string, stall: string, text: string) {
    const launch = launches.get(name);
    if (!launch) return print(`not open: ${name}`);
    if (!["none", "before", "after"].includes(stall)) return print(`bad stall: ${stall}`);
    launch.notice = { type: "notice", ...mark(text), ...(stall !== "none" && { stall: stall as Notice["stall"] }) };
    log(name, "broker", { ...launch.notice, type: "queued" });
    print(`queued ${name} wake_id=${launch.notice.wake_id}`);
  }

  /** Close a launch's socket and connections. Its directory stays, because a jail may have it mounted. */
  async function stop(name: string, launch: Launch) {
    launch.closing = true;
    const stopped = [new Promise((resolve) => launch.server.close(resolve))];
    for (const { socket } of launch.connections) {
      stopped.push(new Promise((resolve) => socket.on("close", resolve)));
      socket.destroy(); // server.close() alone leaves accepted connections alive
    }
    await Promise.all(stopped);
    launches.delete(name);
    log(name, "broker", { type: "closed" });
  }

  async function close(name: string) {
    const launch = launches.get(name);
    if (!launch || launch.closing) return print(`not open: ${name}`);
    await stop(name, launch);
    rmSync(join(root, name), { recursive: true, force: true });
    print(`closed ${name}`);
  }

  function ls() {
    if (!launches.size) print("no open launches");
    for (const [name, launch] of launches) {
      const live = [...launch.connections].map((c) =>
        c.hello ? `${c.hello.role}(${c.hello.harness} pid=${c.hello.pid} instance=${c.hello.instance} #${c.id})` : `no-hello(#${c.id})`,
      );
      print(`${name}: ${live.join(" ") || "no connections"}`);
    }
  }

  const shutdown = () => Promise.all([...launches].filter(([, l]) => !l.closing).map(([name, l]) => stop(name, l)));

  return { open, wake, notice, close, ls, shutdown };
}

if (import.meta.main) {
  const scratch = process.env.SCRATCH ?? join(homedir(), ".local/state/postal-spikes");
  const root = process.env.POSTAL_PROBE_ROOT ?? join(scratch, "run");
  const broker = createBroker(root, (text) => console.log(text));
  console.log(`root ${root}\n${USAGE}`);
  const input = createInterface({ input: process.stdin });
  process.on("SIGINT", () => input.close());
  process.on("SIGTERM", () => input.close());
  for await (const command of input) {
    const [, verb, launch = "", option = "", text = ""] = command.match(/^\s*(\S*)\s*(\S*)\s*(\S*)\s*(.*)$/)!;
    if (verb === "open") await broker.open(launch);
    else if (verb === "wake" && text) broker.wake(launch, option, text);
    else if (verb === "notice" && text) broker.notice(launch, option, text);
    else if (verb === "close") await broker.close(launch);
    else if (verb === "ls") broker.ls();
    else if (verb) console.log(USAGE);
  }
  await broker.shutdown();
  process.exit(0); // an open FIFO on stdin would keep the process alive
}
