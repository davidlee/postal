// Stub broker: one Unix socket per probe launch, driven by commands on stdin.
import { randomUUID } from "node:crypto";
import { appendFileSync, mkdirSync, rmSync } from "node:fs";
import { createServer, type Server, type Socket } from "node:net";
import { homedir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { encode, lines, type Hello, type Line, type Wake } from "./wire.ts";

type Connection = { id: number; socket: Socket; hello?: Hello };
type Launch = { server: Server; connections: Set<Connection>; closing: boolean };

const USAGE = "commands: open <launch> | wake <launch> <role> <text> | close <launch> | ls";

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
        if (line?.type !== "hello") return;
        connection.hello = line;
        record("hello", { harness: line.harness, role: line.role });
      },
      (text) => record("malformed", { text }),
    );
  }

  async function open(name: string) {
    if (!/^[a-z0-9-]+$/.test(name)) return print(`bad launch name: ${name}`);
    if (launches.has(name)) return print(`already open: ${name}`);
    const launch: Launch = { server: createServer(), connections: new Set(), closing: false };
    launches.set(name, launch);
    launch.server.on("connection", (socket) => accept(name, launch, socket));
    try {
      mkdirSync(join(root, name), { mode: 0o700 }); // fails on a leftover directory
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

  function wake(name: string, role: string, text: string) {
    const fail = (reason: string) => {
      log(name, "broker", { type: "dispatch_failed", role, reason });
      print(`dispatch_failed ${name} ${role}: ${reason}`);
    };
    const launch = launches.get(name);
    if (!launch || launch.closing) return fail("launch is not open");
    if (role === "hook") return fail("hook connections are event-only");
    const target = [...launch.connections].findLast((c) => c.hello?.role === role && c.socket.writable);
    if (!target) return fail("no live connection with that role");
    const wake_id = randomUUID().slice(0, 8);
    const line: Wake = { type: "wake", wake_id, body: `[postal:${wake_id}] ${text}` };
    log(name, "out", line, target.id);
    target.socket.write(encode(line));
    print(`woke ${name} ${role} conn=${target.id} pid=${target.hello!.pid} wake_id=${wake_id}`);
  }

  async function close(name: string) {
    const launch = launches.get(name);
    if (!launch || launch.closing) return print(`not open: ${name}`);
    launch.closing = true;
    const stopped = [new Promise((resolve) => launch.server.close(resolve))];
    for (const { socket } of launch.connections) {
      stopped.push(new Promise((resolve) => socket.on("close", resolve)));
      socket.destroy(); // server.close() alone leaves accepted connections alive
    }
    await Promise.all(stopped);
    rmSync(join(root, name), { recursive: true, force: true });
    launches.delete(name);
    log(name, "broker", { type: "closed" });
    print(`closed ${name}`);
  }

  function ls() {
    if (!launches.size) print("no open launches");
    for (const [name, launch] of launches) {
      const live = [...launch.connections].map((c) =>
        c.hello ? `${c.hello.role}(${c.hello.harness} pid=${c.hello.pid} conn=${c.id})` : `no-hello(conn=${c.id})`,
      );
      print(`${name}: ${live.join(" ") || "no connections"}`);
    }
  }

  const shutdown = () => Promise.all([...launches.keys()].map(close));

  return { open, wake, close, ls, shutdown };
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
    const [, verb, launch = "", role = "", text = ""] = command.match(/^\s*(\S*)\s*(\S*)\s*(\S*)\s*(.*)$/)!;
    if (verb === "open") await broker.open(launch);
    else if (verb === "wake" && text) broker.wake(launch, role, text);
    else if (verb === "close") await broker.close(launch);
    else if (verb === "ls") broker.ls();
    else if (verb) console.log(USAGE);
  }
  await broker.shutdown();
}
