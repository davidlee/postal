/** The wakers of Claude and Codex, with a fake inbox and a fake `codex`. Every environment here is made by the test: a post to the real inbox would wake the session that runs it. */
import assert from "node:assert/strict";
import {
  chmodSync,
  existsSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { createServer, type Socket } from "node:net";
import { join } from "node:path";
import test, { type TestContext } from "node:test";
import { HINT, hintWithId } from "../client/notice-text.ts";
import type { WakeOutcome } from "../client/protocol.ts";
import {
  Arrivals,
  freeSocketPath,
  runNode,
  sleep,
  startBroker,
  within,
} from "../client/testing.ts";
import { claudeWaker, codexWaker } from "./wakers.ts";

const TOKEN = "a-secret-token";
const THREAD = "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f";
/** In milliseconds. No test waits for it: one whose waker does so fails before it. */
const FAR = 30_000;
/** Long enough for a fake `codex` to start on a busy machine. */
const SOON = 400;
const WAKE_ID = "6b1f3a92-0c5d-4e7a-8b26-f4d1c9e07a53";

const REQUESTED: WakeOutcome = { outcome: "requested" };
const noEffect = (reason: string): WakeOutcome => ({ outcome: "no-effect", reason });
const uncertain = (reason: string): WakeOutcome => ({ outcome: "uncertain", reason });

interface Inbox {
  environment: { CLAUDE_CODE_MESSAGING_SOCKET: string; CLAUDE_CODE_MESSAGING_TOKEN: string };
  connections: Arrivals<Socket>;
}

/** An inbox that does what `take` says with a connection, and never ends one by itself. */
async function startInbox(t: TestContext, take: (socket: Socket) => void): Promise<Inbox> {
  const path = await freeSocketPath(t);
  const connections = new Arrivals<Socket>();
  const open = new Set<Socket>();
  const server = createServer({ allowHalfOpen: true }, (socket) => {
    open.add(socket);
    socket.on("error", () => undefined); // `close` follows.
    connections.put(socket);
    take(socket);
  });
  await new Promise<void>((resolve) => {
    server.listen(path, resolve);
  });
  t.after(() => {
    server.close();
    open.forEach((socket) => socket.destroy());
  });
  return {
    environment: { CLAUDE_CODE_MESSAGING_SOCKET: path, CLAUDE_CODE_MESSAGING_TOKEN: TOKEN },
    connections,
  };
}

/** Reads all and answers nothing. */
function silent(socket: Socket): void {
  socket.resume();
}

function sendsAlways(socket: Socket): void {
  socket.resume();
  const timer = setInterval(() => socket.write("more\n"), 5);
  socket.on("close", () => {
    clearInterval(timer);
  });
}

/** Waits until the waker's side of a connection has gone: until then, a write works. */
async function expectClosed({ connections }: Inbox): Promise<void> {
  const socket = await connections.next("the connection");
  const closed = new Promise((resolve) => socket.on("close", resolve));
  socket.write("late\n");
  await within(closed, "the end of the connection");
}

function wakeClaude(environment: NodeJS.ProcessEnv, limit = FAR): Promise<WakeOutcome> {
  return within(
    claudeWaker(environment, limit).wake(undefined, WAKE_ID),
    "the outcome of Claude's wake",
  );
}

interface FakeCodex {
  environment: { PATH: string; CODEX_HOME: string };
  /** What the script wrote to the file NAME, or "" when it has not. */
  read: (name: string) => string;
  /** Once the script runs, and has set its trap. */
  pid: () => Promise<number>;
}

/** A `codex` on a PATH of its own that ignores SIGTERM, notes its arguments and its home, and then runs BODY. */
function fakeCodex(t: TestContext, body: string): FakeCodex {
  const directory = mkdtempSync("/tmp/postal-codex-");
  const program = join(directory, "codex");
  const read = (name: string): string => {
    const path = join(directory, name);
    return existsSync(path) ? readFileSync(path, "utf8") : "";
  };
  const script = `#!/bin/sh
trap '' TERM HUP
cd '${directory}'
printf '%s\\n' "$@" > arguments
printf '%s' "$CODEX_HOME" > home
echo $$ > pid
${body}
`;
  writeFileSync(program, script);
  chmodSync(program, 0o755);
  t.after(() => {
    for (const pid of [read("pid"), read("helper-pid")].map(Number)) {
      if (pid > 0 && isAlive(pid)) {
        process.kill(pid, "SIGKILL");
      }
    }
    rmSync(directory, { recursive: true });
  });
  const pid = async (): Promise<number> => {
    while (!read("pid").endsWith("\n")) {
      await sleep(2);
    }
    return Number(read("pid"));
  };
  return {
    environment: { PATH: directory, CODEX_HOME: join(directory, "a-home") },
    read,
    pid: () => within(pid(), "the start of codex"),
  };
}

/** For a script: it runs until it is killed, without using the CPU. */
const HANG = "while :; do kill -STOP $$; done";

function isAlive(pid: number): boolean {
  try {
    return process.kill(pid, 0);
  } catch {
    return false;
  }
}

async function expectDead(pid: number): Promise<void> {
  const poll = async (): Promise<void> => {
    while (isAlive(pid)) {
      await sleep(5);
    }
  };
  await within(poll(), "the end of codex");
}

function wakeCodex(environment: NodeJS.ProcessEnv, limit = FAR): Promise<WakeOutcome> {
  return within(
    codexWaker(environment, limit).wake(THREAD, WAKE_ID),
    "the outcome of Codex's wake",
  );
}

void test("Claude can always be woken, and Codex only with a conversation", async (t) => {
  assert.equal(claudeWaker({}).needs, "any");
  assert.equal(codexWaker({}).needs, "conversation");
  const { environment, read } = fakeCodex(t, "");
  const outcome = await codexWaker(environment).wake(undefined, WAKE_ID);
  assert.deepEqual(outcome, noEffect("Codex has no conversation yet"));
  assert.equal(read("arguments"), "");
});

void test("the post is the token's line, if there is one, and the hint's, and nothing else", async (t) => {
  const posts = new Arrivals<string>();
  const { environment } = await startInbox(t, (socket) => {
    let post = "";
    socket.setEncoding("utf8").on("data", (part: string) => {
      post += part;
    });
    socket.on("end", () => {
      posts.put(post);
      socket.end();
    });
  });
  const auth = `{"type":"auth","token":"${TOKEN}"}\n`;
  const user = `{"type":"user","message":{"role":"user","content":${JSON.stringify(hintWithId(WAKE_ID))}}}\n`;
  for (const [token, post] of [
    [TOKEN, auth + user],
    ["", user],
    [undefined, user],
  ]) {
    const outcome = await wakeClaude({ ...environment, CLAUDE_CODE_MESSAGING_TOKEN: token });
    assert.deepEqual(outcome, REQUESTED);
    assert.equal(await posts.next("the post"), post);
  }
});

void test("what the inbox sends before it closes changes nothing", async (t) => {
  const { environment } = await startInbox(t, (socket) => {
    socket.resume();
    socket.end("x".repeat(500_000)); // More than fits into a buffer, so somebody has to read it.
  });
  assert.deepEqual(await wakeClaude(environment), REQUESTED);
});

void test("without the variable there is no effect, and the session's own inbox gets nothing", async (t) => {
  const { environment, connections } = await startInbox(t, silent);
  const name = "CLAUDE_CODE_MESSAGING_SOCKET";
  const own = process.env[name];
  t.after(() => {
    if (own === undefined) {
      Reflect.deleteProperty(process.env, name);
    } else {
      process.env[name] = own;
    }
  });
  process.env[name] = environment[name];
  for (const without of [{}, { [name]: "" }]) {
    assert.deepEqual(await wakeClaude(without), noEffect(`${name} is not set`));
  }
  // The next connection is the first, so there was none before it.
  assert.equal((await wakeClaude(environment, 50)).outcome, "uncertain");
  assert.equal(connections.count, 1);
});

void test("an inbox without a connection gives no effect, with the error's code and no path", async (t) => {
  const stale = await startBroker(t);
  await stale.stop({ leaveFile: true });
  for (const [path, code] of [
    [await freeSocketPath(t), "ENOENT"],
    [stale.socketPath, "ECONNREFUSED"],
    [`/tmp/${"x".repeat(200)}`, "EINVAL"],
  ]) {
    const outcome = await wakeClaude({
      CLAUDE_CODE_MESSAGING_SOCKET: path,
      CLAUDE_CODE_MESSAGING_TOKEN: TOKEN,
    });
    assert.deepEqual(outcome, noEffect(`no connection to Claude's inbox: ${String(code)}`));
  }
});

void test("an error once there is a connection is uncertain", async (t) => {
  // It ends the connection with a part of the post unread.
  const reader = await startInbox(t, (socket) => {
    socket.once("data", () => socket.destroy());
  });
  const long = { ...reader.environment, CLAUDE_CODE_MESSAGING_TOKEN: "x".repeat(5_000_000) };
  // It ends the connection before it has read anything.
  const refuser = await startInbox(t, (socket) => socket.destroy());
  for (const environment of [long, refuser.environment]) {
    const outcome = await wakeClaude(environment);
    assert.equal(outcome.outcome, "uncertain");
    assert.match(outcome.reason, /^Claude's inbox failed during the post: (EPIPE|ECONNRESET)$/);
  }
});

for (const [what, take] of [
  ["is silent", silent],
  ["goes on sending", sendsAlways],
] as const) {
  void test(`an inbox that ${what} is uncertain at the limit, and the connection ends`, async (t) => {
    const inbox = await startInbox(t, take);
    const outcome = await wakeClaude(inbox.environment, 60);
    assert.deepEqual(outcome, uncertain("Claude's inbox did not close within 60 ms"));
    await expectClosed(inbox);
  });
}

void test("codex gets exactly the thread and the hint, and its environment", async (t) => {
  const { environment, read } = fakeCodex(t, "echo 'a warning' >&2");
  assert.deepEqual(await wakeCodex(environment), REQUESTED);
  assert.equal(read("arguments"), `queue\n--thread\n${THREAD}\n--message\n${HINT}\n`);
  assert.equal(read("home"), environment.CODEX_HOME);
});

void test("a codex that cannot start has no effect", async (t) => {
  const { environment, read } = fakeCodex(t, "");
  const nowhere = { ...environment, PATH: join(environment.PATH, "none") };
  const tooBig = { ...environment, BIG: "x".repeat(200_000) }; // Node throws for this one.
  assert.deepEqual(await wakeCodex(nowhere), noEffect("codex queue could not start: ENOENT"));
  assert.deepEqual(await wakeCodex(tooBig), noEffect("codex queue could not start: E2BIG"));
  chmodSync(join(environment.PATH, "codex"), 0o644);
  assert.deepEqual(await wakeCodex(environment), noEffect("codex queue could not start: EACCES"));
  assert.equal(read("arguments"), "");
});

void test("only exit code 1 has no effect, and any other end but 0 is uncertain", async (t) => {
  for (const [end, outcome] of [
    ["exit 1", noEffect("codex queue exited with 1: no such thread\n")],
    ["exit 2", uncertain("codex queue exited with 2: no such thread\n")],
    ["exit 101", uncertain("codex queue exited with 101: no such thread\n")],
    ["exit 127", uncertain("codex queue exited with 127: no such thread\n")],
    ["trap - TERM; kill $$", uncertain("codex queue was ended by SIGTERM: no such thread\n")],
    ["kill -KILL $$", uncertain("codex queue was ended by SIGKILL: no such thread\n")],
  ] as const) {
    const { environment } = fakeCodex(t, `echo 'no such thread' >&2\n${end}`);
    assert.deepEqual(await wakeCodex(environment), outcome);
  }
});

void test("a long error output is read to its end, and the reason has its start", async (t) => {
  const loop = `i=0; while [ $i -lt 5000 ]; do echo "line $i of the error output" >&2; i=$((i+1)); done`;
  const { environment } = fakeCodex(t, `${loop}\nexit 1`); // 140 KB, and a pipe holds 64.
  const outcome = await wakeCodex(environment);
  assert.equal(outcome.outcome, "no-effect");
  const prefix = "codex queue exited with 1: ";
  assert.ok(outcome.reason.startsWith(`${prefix}line 0 of the error output\nline 1 `));
  assert.equal(outcome.reason.length, prefix.length + 200);
});

void test("a codex that still runs at the limit is uncertain, and is killed although it ignores SIGTERM", async (t) => {
  const { environment, pid } = fakeCodex(t, HANG);
  const waking = wakeCodex(environment, SOON);
  const child = await pid();
  assert.ok(isAlive(child), "it started too late for this test");
  assert.deepEqual(await waking, uncertain(`codex queue did not end within ${String(SOON)} ms`));
  await expectDead(child);
});

void test("a process that codex leaves behind does not hold up exit code 0, and makes 1 uncertain", async (t) => {
  const held = (): number[] => [readdirSync("/proc/self/fd").length, process.listenerCount("exit")];
  const before = held();
  // It holds the error output open, and what it still does is not known.
  const leaves = `/bin/sh -c 'echo $$ > helper-pid; ${HANG}' &`;
  const zero = fakeCodex(t, `${leaves}\nexit 0`);
  assert.deepEqual(await wakeCodex(zero.environment), REQUESTED);
  const one = fakeCodex(t, `${leaves}\nexit 1`);
  const late = uncertain(`codex queue did not end within ${String(SOON)} ms`);
  assert.deepEqual(await wakeCodex(one.environment, SOON), late);
  await sleep(0); // The error output's descriptor closes after the outcome.
  assert.deepEqual(held(), before);
});

void test("the limit runs from the start of the wake, also while the process is busy", async (t) => {
  const inbox = await startInbox(t, silent);
  const { environment } = fakeCodex(t, HANG);
  // Far less than FAR, and more than a test may wait after the pause.
  const wakes = [wakeClaude(inbox.environment, 200), wakeCodex(environment, 200)];
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 250); // No event is handled meanwhile.
  const late = sleep(150).then(() => "late");
  const outcomes = await Promise.race([Promise.all(wakes), late]);
  assert.ok(Array.isArray(outcomes), "the limit began after the pause");
  assert.deepEqual(new Set(outcomes.map(({ outcome }) => outcome)), new Set(["uncertain"]));
});

void test("two wakes at once end each in its own way", async (t) => {
  const waker = codexWaker(fakeCodex(t, `[ "$3" = good ] || exit 1`).environment, FAR);
  const [bad, good] = await Promise.all([waker.wake("bad", WAKE_ID), waker.wake("good", WAKE_ID)]);
  assert.deepEqual([bad.outcome, good.outcome], ["no-effect", "requested"]);
});

void test("a wake that has not ended keeps no process alive, and its child ends with the process", async (t) => {
  const inbox = await startInbox(t, silent);
  const codex = fakeCodex(t, HANG);
  const source = `
    import { claudeWaker, codexWaker } from "../mcp/wakers.ts";
    void claudeWaker(${JSON.stringify(inbox.environment)}).wake(undefined, ${JSON.stringify(WAKE_ID)});
    void codexWaker(${JSON.stringify(codex.environment)}).wake("t", ${JSON.stringify(WAKE_ID)});
    process.stdin.resume(); // Until the test has seen both of them.
  `;
  const input = codex.pid().then(() => "");
  const args = ["--input-type=module-typescript", "--eval", source];
  const started = performance.now();
  assert.deepEqual(await runNode(t, args, { input }), { code: 0, output: "" });
  assert.ok(performance.now() - started < 4000, "it waited for a limit"); // Claude's is 5 s.
  await expectClosed(inbox);
  await expectDead(await codex.pid());
});
