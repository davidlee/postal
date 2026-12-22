/**
 * The cases of brief section 8 that concern launches and attachments (design.md, section 6): the real broker, the real
 * client, the shipped runner and launcher, and a fake `zmx`.
 */
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import {
  closeSync,
  existsSync,
  fstatSync,
  openSync,
  readFileSync,
  statSync,
  unlinkSync,
  writeFileSync,
} from "node:fs";
import { createConnection, type Socket } from "node:net";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { describe, test, type TestContext } from "node:test";
import { connectAdapter, type Adapter, type Waker } from "../client/connection.ts";
import {
  conversationReport,
  hookHello,
  isJsonObject,
  messageLine,
  readRallyShow,
  type RallyView,
  type WakeOutcome,
} from "../client/protocol.ts";
import { reportConversation } from "../client/report.ts";
import { Arrivals } from "../client/testing.ts";
import { Relay } from "./relay.ts";
import {
  line,
  placeOf,
  retires,
  startLaunch,
  TestHost,
  until,
  type Broker,
  type Launched,
  type Place,
  type Session,
} from "./testing.ts";

/**
 * The two launches of a rally, connected, and the hook children of a turn start and of a stop. Each hook child starts the
 * turn that it names, as a prompt does. A hook's report of a turn cannot fail the test's wake.
 */
async function startRallyPair(host: TestHost): Promise<{
  opener: Launched;
  other: Launched;
  hold: (launch: Launched, conversation: string, turn: string) => Promise<string>;
  stop: (launch: Launched, conversation: string) => Promise<string>;
}> {
  const opener = await startLaunch(host, { name: "opener", needs: "any" });
  const other = await startLaunch(host, { name: "other", needs: "any" });
  await opener.session.connected();
  await other.session.connected();
  return {
    opener,
    other,
    hold: (launch, conversation, turn) =>
      runHook(launch, hookEvent(conversation, "UserPromptSubmit", turn)),
    stop: (launch, conversation) => runHook(launch, hookEvent(conversation, "Stop")),
  };
}

/** The rally as `rally-show` tells of it. */
async function showRally(adapter: Adapter, rally: string): Promise<RallyView> {
  const [view] = readRallyShow(await adapter.request("rally-show", { rally })) ?? [];
  assert.ok(view !== undefined);
  return view;
}

/** Reports as a hook does, but with time enough for a busy machine. */
function hookReports(place: Place, conversation: string): Promise<boolean> {
  return reportConversation({ ...place, conversation }, 8000);
}

/** What a turn start's hook tells the agent whose mail waits. */
const WAITING = /"additionalContext":"postal: you have \d+ messages? waiting\./;

const HOOK = join(import.meta.dirname, "../hook/postal-hook.ts");

/** What a hook event of the main session says, as Claude and Codex give it: the session's own ID is in its transcript's path. */
function hookEvent(conversation: string, name: string, turn?: string): object {
  return {
    hook_event_name: name,
    session_id: conversation,
    transcript_path: `/transcripts/${conversation}.jsonl`,
    ...(turn === undefined ? {} : { prompt_id: turn }),
  };
}

/** Runs the real hook, `node hook/postal-hook.ts`, as a launch's harness does: its two variables, the event on stdin. Gives its stdout. */
function runHook(place: Place, event: object): Promise<string> {
  return new Promise((resolve, reject) => {
    const environment = {
      PATH: process.env["PATH"] ?? "",
      POSTAL_SOCKET: place.socketPath,
      POSTAL_RUN: place.run,
    };
    const child = spawn(process.execPath, [HOOK], {
      env: environment,
      stdio: ["pipe", "pipe", "inherit"],
    });
    let output = "";
    child.stdout.setEncoding("utf8").on("data", (chunk: string) => {
      output += chunk;
    });
    child.on("error", reject);
    child.on("close", (status) => {
      if (status === 0) {
        resolve(output);
      } else {
        reject(new Error(`the hook exited with ${String(status)}`));
      }
    });
    child.stdin.end(JSON.stringify(event));
  });
}

/** Waits until the wake that SENDER's message has caused is STATUS. */
function wakeBecomes(sender: Session, message: unknown, status: string): Promise<void> {
  return until(async () => (await sender.wakeStatus(message)) === status, `the wake is ${status}`);
}

/** A directory that the test holds open, as a jail has it mounted. */
class HeldDirectory {
  readonly #descriptor: number;

  constructor(t: TestContext, path: string) {
    this.#descriptor = openSync(path, "r");
    t.after(() => {
      closeSync(this.#descriptor);
    });
  }

  /** The socket in this very directory, whatever its path leads to now. */
  get socketPath(): string {
    return `/proc/self/fd/${String(this.#descriptor)}/postal.sock`;
  }

  /** A deleted directory has no links. */
  get deleted(): boolean {
    return fstatSync(this.#descriptor).nlink === 0;
  }

  /** Whether PATH still leads to this directory. A new one with the same path is another. */
  sameDirectory(path: string): boolean {
    const held = fstatSync(this.#descriptor);
    const found = statSync(path);
    return held.dev === found.dev && held.ino === found.ino;
  }
}

/** An adapter in the test's own process, all of its states, and the conversations of the wakes that it gets. */
function connectHere(
  t: TestContext,
  place: Place,
  waker?: { needs: Waker["needs"]; outcome: WakeOutcome },
): { adapter: Adapter; states: string[]; wakes: (string | undefined)[] } {
  const states: string[] = [];
  const wakes: (string | undefined)[] = [];
  const wake: Waker["wake"] = (conversation) => {
    wakes.push(conversation);
    return Promise.resolve(waker?.outcome ?? { outcome: "requested" });
  };
  const adapter = connectAdapter(
    {
      ...place,
      ...(waker === undefined ? {} : { waker: { needs: waker.needs, wake } }),
      onState: (state) => {
        states.push(state);
      },
    },
    { retry: 50, answer: 10_000 },
  );
  t.after(() => adapter.close());
  return { adapter, states, wakes };
}

/** Waits until the launch has COUNT attachments, and gives their instances, newest first. */
async function attached(broker: Broker, id: string, count: number): Promise<string[]> {
  let instances: string[] = [];
  await until(
    async () => {
      instances = await broker.attached(id);
      return instances.length === count;
    },
    `${String(count)} attachments`,
  );
  return instances;
}

void describe("end to end", { concurrency: 8 }, () => {
  void test("a broker restarts", async (t) => {
    const host = new TestHost(t);
    const a = await startLaunch(host, { name: "a" });
    const b = await startLaunch(host, { name: "b" });
    const retired = await startLaunch(host, { name: "c" });
    const endsDuringStop = await startLaunch(host, { name: "d" });
    const endsDuringCrash = await startLaunch(host, { name: "e" });
    const live = [a, b].map((launched) => ({
      ...launched,
      directory: new HeldDirectory(t, host.launchDirectory(launched.id)),
    }));
    let broker = await host.startBroker();
    for (const { session, id } of live) {
      await session.connected();
      assert.equal(await session.report(`first of ${id}`), null);
      assert.equal(host.row(id)["conversation"], `first of ${id}`);
    }
    const oldFile = readFileSync(host.registrationPath(retired.id));
    await retired.session.connected();
    await retired.session.finish();
    await retires(host, retired.id);
    const retiredRow = host.row(retired.id);

    const stop = async (): Promise<void> => {
      assert.equal(await broker.stop(), 0);
      unlinkSync(host.registrationPath(b.id)); // Nothing that the broker needs.
      writeFileSync(host.registrationPath(retired.id), oldFile); // As if it had stopped halfway.
    };
    const crash = (): Promise<void> => broker.kill();
    for (const [end, ended] of [
      [stop, endsDuringStop],
      [crash, endsDuringCrash],
    ] as const) {
      const rows = live.map(({ id }) => host.row(id));
      await end();
      await ended.session.finish();
      for (const { session, id, directory } of live) {
        assert.equal(await session.state(), "connecting");
        assert.ok(directory.sameDirectory(host.launchDirectory(id)));
        assert.ok(existsSync(host.socketPath(id)));
      }

      broker = await host.startBroker();
      await retires(host, ended.id);
      await retires(host, retired.id);
      assert.deepEqual(host.row(retired.id), retiredRow);
      for (const { session } of live) {
        assert.equal(await session.state(), "connected");
      }
      // Whole rows: the same run, conversation and times, and not retired.
      assert.deepEqual(
        live.map(({ id }) => host.row(id)),
        rows,
      );
      for (const { session, id, directory, run } of live) {
        assert.ok(directory.sameDirectory(host.launchDirectory(id)));
        assert.equal(await session.report(randomUUID()), null); // Refused by any other launch's socket.
        const conversation = randomUUID();
        assert.ok(await hookReports({ socketPath: directory.socketPath, run }, conversation));
        assert.equal(host.row(id)["conversation"], conversation);
      }
    }
    await a.session.finish();
    await retires(host, a.id); // So the checks went on.
    assert.equal(host.row(b.id)["retired_at"], null);
  });

  void test("a waiting wake is sent after a restart", async (t) => {
    const host = new TestHost(t);
    const asker = await startLaunch(host, { name: "asker" });
    const recipient = await startLaunch(host, { name: "recipient", needs: "any" });
    // Its first check registers both, and there is no other. So it stops before the attempt.
    const broker = await host.startBroker({ checkInterval: 3_600_000 });
    await asker.session.connected();
    await recipient.session.connected();
    assert.equal(await recipient.session.report("before-the-stop"), null);
    const { message, delivery, wake } = await asker.session.send(recipient.id, "a question");
    assert.equal(wake, "waiting");
    assert.equal(await asker.session.wakeStatus(message), "waiting");
    assert.equal(await broker.stop(), 0);

    await host.startBroker();
    assert.equal(await recipient.session.wake(), "before-the-stop");
    await wakeBecomes(asker.session, message, "requested");
    const turn = await recipient.session.turn("before-the-stop", "first");
    assert.deepEqual(turn, { pending: 1, deliveries: [delivery] });
  });

  void test("a question and its answer wake both sides", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const environment = { POSTAL_SEND_CAP: "1" };
    const a = await startLaunch(host, { name: "a", needs: "any", environment });
    const c = await startLaunch(host, { name: "c", needs: "any" });
    await a.session.connected();
    await c.session.connected();
    // Its harness cannot tell what came of a wake. The agent is woken all the same.
    await a.session.outcome("uncertain", "no result from the harness");

    assert.deepEqual(await a.session.turn("of-a", "1"), { pending: 0, deliveries: [] });
    const question = await a.session.send(c.id, "what is new?");
    assert.equal(question["wake"], "waiting");
    await assert.rejects(a.session.send(c.id, "one too many"), /cap-reached/);

    assert.equal(await c.session.wake(), null); // It has reported nothing yet.
    await wakeBecomes(a.session, question["message"], "requested");
    assert.deepEqual(await c.session.turn("of-c", "1"), {
      pending: 1,
      deliveries: [question["delivery"]],
    });
    const [asked] = await c.session.inbox();
    assert.deepEqual(
      [asked?.["delivery"], asked?.["from"], asked?.["text"]],
      [question["delivery"], a.id, "what is new?"],
    );
    const answer = await c.session.reply(String(question["delivery"]), "wakes are");
    assert.equal(answer["wake"], "waiting");

    assert.equal(await a.session.wake(), "of-a");
    await wakeBecomes(c.session, answer["message"], "uncertain");
    const { pending, deliveries } = await a.session.turn("of-a", "2");
    const [answered] = await a.session.inbox();
    assert.deepEqual([answered?.["from"], answered?.["text"]], [c.id, "wakes are"]);
    const delivery = String(answered?.["delivery"]);
    assert.deepEqual([pending, deliveries], [1, [delivery]]);
    assert.equal((await a.session.reply(delivery, "thanks"))["wake"], "quiet");
    await a.session.send(c.id, "and what else?"); // The new turn has its own count.
    assert.equal(await c.session.wake(), "of-c");
  });

  void test("a broker starts after the harness", async (t) => {
    const host = new TestHost(t);
    const launched = await startLaunch(host, { shell: true, needs: "conversation" });
    const { session, id, run: firstRun } = launched;
    const directory = new HeldDirectory(t, host.launchDirectory(id));
    await session.endHarness();
    const { run } = placeOf(await session.launch()); // Its jail would have the same directory.
    assert.notEqual(run, firstRun);
    assert.equal(await session.state(), "connecting");
    const report = session.report("early");

    await host.startBroker();
    assert.equal(await session.state(), "connected");
    assert.equal(await report, null);
    const row = host.row(id);
    assert.deepEqual([row["run"], row["conversation"]], [run, "early"]);
    assert.ok(directory.sameDirectory(host.launchDirectory(id)));
    assert.ok(await hookReports({ socketPath: directory.socketPath, run }, "in the jail"));
    assert.equal(host.row(id)["conversation"], "in the jail");

    const sender = await startLaunch(host, { name: "sender" });
    await sender.session.connected();
    await sender.session.send(id, "to the jail");
    assert.equal(await session.wake(), "in the jail");
  });

  void test("an adapter starts with the broker down, or with no socket", async (t) => {
    const host = new TestHost(t);
    /** What the harness has, also while its adapter has no connection: a state and a hook's end. */
    const answersAtOnce = async (session: Session, expected: string): Promise<number> => {
      const { state, milliseconds } = await session.message("state");
      assert.equal(state, expected);
      assert.ok(Number(milliseconds) < 1000, `its state took ${String(milliseconds)} ms`);
      const hook = await session.hook("x");
      assert.equal(hook["accepted"], false);
      assert.ok(Number(hook["milliseconds"]) < 2500, `${String(hook["milliseconds"])} ms`);
      return Number(hook["milliseconds"]);
    };

    const nested = host.startSession({ environment: { POSTAL_SOCKET: " " } });
    host.zmx(line({ pid: nested.pid })); // So only the variable keeps it from being registered.
    await nested.launch();
    await answersAtOnce(nested, "no-socket");
    assert.deepEqual(host.registrations(), []);

    const { session, id } = await startLaunch(host, { shell: true });
    assert.ok(!existsSync(host.socketPath(id)));
    await answersAtOnce(session, "connecting");
    await session.endHarness();

    const broker = await host.startBroker();
    await until(() => existsSync(host.socketPath(id)), "the socket opens");
    const goOn = await broker.hang();
    await session.launch();
    const milliseconds = await answersAtOnce(session, "connecting");
    assert.ok(milliseconds > 900, "the hook was not left without an answer");
    goOn();
    await session.connected();
    await session.endHarness();

    await broker.kill();
    assert.ok(existsSync(host.socketPath(id)));
    await session.launch();
    await answersAtOnce(session, "connecting");
  });

  void test("a new attachment connects, then the old one disconnects", async (t) => {
    const host = new TestHost(t);
    const broker = await host.startBroker();
    const { session, id, socketPath, run } = await startLaunch(host, { shell: true });
    await session.connected();
    const [old] = await attached(broker, id, 1);
    const relay = new Relay(t, host, socketPath);
    const { adapter, states } = connectHere(t, { socketPath: relay.socketPath, run });
    const [newer, older] = await attached(broker, id, 2);
    assert.equal(older, old);
    await session.endHarness();
    assert.deepEqual(await attached(broker, id, 1), [newer]);
    await adapter.reportConversation("from the new one");
    assert.deepEqual(states, ["connecting", "connected"]);

    // The same adapter again, whose old connection ends late.
    const endForBroker = relay.breakConnections();
    assert.deepEqual(await attached(broker, id, 2), [newer, newer]);
    endForBroker();
    assert.deepEqual(await attached(broker, id, 1), [newer]);
    await adapter.reportConversation("from the new connection");
    const row = host.row(id);
    assert.deepEqual([row["conversation"], row["retired_at"]], ["from the new connection", null]);
    await adapter.close();
    await attached(broker, id, 0);
  });

  void test("an old conversation's adapter reconnects", async (t) => {
    const host = new TestHost(t);
    let broker = await host.startBroker();
    const { session, id, socketPath, run } = await startLaunch(host, { needs: "any" });
    await session.connected();
    const [current] = await attached(broker, id, 1);
    const relay = new Relay(t, host, socketPath);
    const { adapter, states, wakes } = connectHere(
      t,
      { socketPath: relay.socketPath, run },
      { needs: "any", outcome: { outcome: "requested" } },
    );
    await adapter.reportConversation("old");
    assert.equal(await session.report("new"), null);
    const row = host.row(id);
    assert.equal(row["conversation"], "new");
    const [old] = await attached(broker, id, 2);

    relay.breakConnections()();
    await until(() => states.length === 4, "the old adapter reconnects");
    assert.deepEqual(await attached(broker, id, 2), [old, current]);
    assert.deepEqual(host.row(id), row);

    const sender = await startLaunch(host, { name: "sender" });
    await sender.session.connected();
    await broker.kill();
    broker = await host.startBroker();
    await until(() => states.length === 6, "the old adapter reconnects after the restart");
    await session.connected();
    await sender.session.connected();
    assert.deepEqual(new Set(await attached(broker, id, 2)), new Set([old, current]));
    assert.deepEqual(host.row(id), row);
    // Both can be woken now. The wake goes to the harness's, with the conversation from before the restart.
    const { message } = await sender.session.send(id, "after the restart");
    assert.equal(await session.wake(), "new");
    await wakeBecomes(sender.session, message, "requested");
    // On the same connection, so after anything that the adapter might have sent by itself, and after any wake that the broker
    // might have sent it. It changes nothing.
    await adapter.reportConversation("new");
    assert.deepEqual(host.row(id), row);
    assert.deepEqual(wakes, []);
  });

  void test("a new run starts without the old conversation", async (t) => {
    const host = new TestHost(t);
    const broker = await host.startBroker();
    const { session, id, ...old } = await startLaunch(host, { shell: true });
    const { adapter, states } = connectHere(t, old); // Suspended in the shell, or a late hook.
    await adapter.reportConversation("old");
    await session.endHarness();

    const { run } = placeOf(await session.launch());
    await session.connected();
    const row = host.row(id);
    assert.deepEqual([row["run"], row["conversation"], row["conversation_at"]], [run, null, null]);
    await assert.rejects(adapter.reportConversation("late"), /old-run/);
    assert.ok(!(await hookReports(old, "late")));
    assert.deepEqual(host.row(id), row);

    assert.equal(await session.report("new"), null);
    const newRow = host.row(id);
    assert.equal(newRow["conversation"], "new");
    assert.equal(await broker.stop(), 0);
    await host.startBroker();
    await until(() => states.length === 4, "the old run's adapter reconnects");
    await assert.rejects(adapter.reportConversation("late"), /old-run/);
    assert.deepEqual(host.row(id), newRow);
  });

  void test("a name is reused", async (t) => {
    const host = new TestHost(t);
    const broker = await host.startBroker();
    const first = await startLaunch(host);
    const { adapter, states } = connectHere(t, first);
    await adapter.reportConversation("first");
    const second = { created: "1797296381" };
    const third = { created: "1797296382" };

    /** The old launch has ended. Nothing of it reaches the one with its name, and nothing of that one reaches it. */
    const checkReuse = async (
      old: Launched,
      directory: HeldDirectory,
      reused: Launched,
    ): Promise<void> => {
      await retires(host, old.id);
      assert.ok(directory.deleted);
      for (const socketPath of [old.socketPath, directory.socketPath]) {
        assert.ok(!(await hookReports({ socketPath, run: old.run }, "late")));
      }
      await reused.session.connected();
      assert.equal(host.row(reused.id)["conversation"], null);
      const oldRow = host.row(old.id);
      assert.equal(await reused.session.report("of the new one"), null);
      assert.equal(host.row(reused.id)["conversation"], "of the new one");
      assert.deepEqual(host.row(old.id), oldRow);
    };

    const firstDirectory = new HeldDirectory(t, host.launchDirectory(first.id));
    await first.session.finish();
    const secondLaunch = await startLaunch(host, second);
    await checkReuse(first, firstDirectory, secondLaunch);

    await until(() => states.length === 3, "the old connection ends");
    const secondDirectory = new HeldDirectory(t, host.launchDirectory(secondLaunch.id));
    assert.equal(await broker.stop(), 0);
    await secondLaunch.session.finish();
    const thirdLaunch = await startLaunch(host, third);
    await host.startBroker();
    await checkReuse(secondLaunch, secondDirectory, thirdLaunch);
    assert.deepEqual(states, ["connecting", "connected", "connecting"], "never connected again");
  });

  void test("a client stalls halfway through a line", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const { session, id, socketPath, run } = await startLaunch(host);
    await session.connected();
    const connect = (): Socket => {
      const socket = createConnection(socketPath).on("error", () => undefined);
      t.after(() => socket.destroy());
      return socket;
    };
    connect(); // Says nothing at all.
    connect().write('{"type":"hello","id"');
    const stalled = connect();
    const answers = new Arrivals<string>();
    createInterface({ input: stalled }).on("line", (answer) => {
      answers.put(answer);
    });
    stalled.write(messageLine(hookHello({ id: randomUUID(), run })));
    assert.match(await answers.next("its hello is accepted"), /"result"/);
    const report = messageLine(conversationReport({ id: randomUUID(), conversation: "stalled" }));
    stalled.write(report.slice(0, 60));

    const { adapter } = connectHere(t, { socketPath, run });
    await adapter.reportConversation("of a new adapter");
    assert.equal(await session.report("of the harness"), null);
    assert.ok(await hookReports({ socketPath, run }, "of a hook"));
    const other = await startLaunch(host, { name: "other" });
    await other.session.connected();
    assert.equal(await other.session.report("of another launch"), null);
    await until(() => host.openTransactions() === 0, "no transaction is open");
    assert.equal(host.row(id)["conversation"], "of a hook");

    stalled.write(report.slice(60)); // It was really waiting.
    assert.match(await answers.next("its report is accepted"), /"result"/);
    assert.equal(host.row(id)["conversation"], "stalled");
  });

  void test("a rally without a referee passes the turn, guards the stop and ends at its limit", async (t) => {
    const host = new TestHost(t);
    await host.startBroker(); // No referee is registered: the opener holds the first turn, and a send passes it.
    const { opener, other, hold, stop } = await startRallyPair(host);
    assert.equal(await opener.session.report("of-opener"), null);
    assert.equal(await other.session.report("of-other"), null);
    assert.equal(await hold(opener, "of-opener", "opener-1"), "");

    const { adapter } = connectHere(t, opener);
    const limit = 2; // Two round trips: the fourth pass ends it.
    const opened = await adapter.request("rally-open", { with: other.id, limit });
    assert.ok(isJsonObject(opened) && typeof opened["rally"] === "string");
    assert.equal(opened["state"], "open");
    const rally = opened["rally"];
    const [rallyId = ""] = rally.split("-");
    const show = async (): Promise<{ state: string; holder: string | null }> => {
      const { state, holder } = await showRally(adapter, rally);
      return { state, holder };
    };
    assert.deepEqual(await show(), { state: "open", holder: opener.id }); // The first hold: no message yet.

    // The opener's stop is refused three times with the broker's words, and then allowed.
    const words = `postal: you hold the turn in rally ${rallyId} with other (round 1/${String(limit)}). `;
    for (let refusal = 1; refusal <= 3; refusal += 1) {
      const output = await stop(opener, "of-opener");
      const block: unknown = JSON.parse(output);
      assert.ok(isJsonObject(block) && String(block["reason"]).startsWith(words), output);
      assert.equal(output, JSON.stringify({ decision: "block", reason: block["reason"] }));
      assert.deepEqual(Object.keys(block), ["decision", "reason"]);
      assert.equal(block["decision"], "block");
    }
    assert.equal(await stop(opener, "of-opener"), "");

    // Each message passes the turn and wakes the new holder; the final send at the limit passes nothing.
    const passes = [
      { from: opener, to: other, conversation: "of-other", turn: "other-1" },
      { from: other, to: opener, conversation: "of-opener", turn: "opener-2" },
      { from: opener, to: other, conversation: "of-other", turn: "other-2" },
    ];
    for (const { from, to, conversation, turn } of passes) {
      const sent = await from.session.send(to.id, `your turn, ${turn}`);
      assert.deepEqual(sent["rally"], { id: rally, turn: "passed", woken: to.id.split("@")[0] });
      assert.equal(await to.session.wake(), conversation);
      assert.deepEqual((await show()).holder, to.id);
      // The new holder's turn start tells of the message and of the turn notice, and the broker counts them as seen.
      assert.match(await hold(to, conversation, turn), WAITING);
    }
    // An interrupt of the holder's current turn (the hook's report-interrupt, after its turn start was reported) pauses the rally, and its next turn start resumes it.
    const interrupted = await runHook(other, hookEvent("of-other", "Interrupt", "other-2"));
    assert.equal(interrupted, "");
    assert.equal((await show()).state, "paused");
    assert.equal(await stop(other, "of-other"), ""); // An interrupt means that the human took over.
    // The turn notice is still unacknowledged, so the turn start that resumes the rally tells of it again.
    assert.match(await hold(other, "of-other", "other-3"), WAITING);
    assert.deepEqual(await show(), { state: "open", holder: other.id });

    // RV-042 F-20: the send that completes the last round passes nothing and stores no wake.
    // A nudge is a turn notice too, and the opener's allowed stop makes one due at a tick (DEC-059 a), so what is fixed is
    // that the last send adds none.
    const noticesBefore = host.turnNoticeWakes(rally).length;
    const last = await other.session.send(opener.id, "the last message");
    assert.deepEqual(last["rally"], { id: rally, turn: "ended", reason: "limit" });
    assert.deepEqual((await show()).state, "ended");
    assert.equal(await stop(other, "of-other"), "");
    assert.equal(await stop(opener, "of-opener"), "");
    assert.equal(
      host.turnNoticeWakes(rally).length,
      noticesBefore,
      "no turn notice for the final send",
    );
    assert.ok(
      !host
        .turnNoticeWakes(rally)
        .some((status) => status === "waiting" || status === "attempting"),
    );
  });

  // RV-037 (ISS-005): two agents in a doctrine review stalled, because nothing woke the holder. RV-042 F-32: the sequence
  // is proved whole, from the broker to a real hook process, with a referee that is a program.
  void test("a rally with a stub referee replays RV-037: binds, passes on the referee's answers, guards the stop and ends over", async (t) => {
    const host = new TestHost(t);
    const referee = host.stubReferee();
    await host.startBroker({ referees: { stub: referee.path } });
    const { opener, other, hold, stop } = await startRallyPair(host);
    const parties = ["raiser", "responder"];
    // The test moves the referee only after it has seen a run answer, so that no earlier run reads the new answer (RV-045 F-18).
    const answers = (turn: string | null, over: boolean): void => {
      referee.answer({ turn, over, parties });
    };
    const answered = (runs: number): Promise<void> =>
      until(
        () => referee.calls().length === runs,
        `the referee has answered ${String(runs)} times`,
      );
    answers("raiser", false);
    assert.equal(await opener.session.report("of-opener"), null);
    assert.equal(await other.session.report("of-other"), null);
    assert.equal(await hold(opener, "of-opener", "opener-1"), "");

    const { adapter } = connectHere(t, opener);
    const opened = await adapter.request("rally-open", {
      with: other.id,
      referee: "stub",
      ref: "RV-037",
      mine: "raiser",
      theirs: "responder",
    });
    assert.ok(isJsonObject(opened) && typeof opened["rally"] === "string");
    assert.equal(opened["state"], "binding");
    const rally = opened["rally"];
    const [rallyId = ""] = rally.split("-");
    const states = new Set<string>();
    const holds = async (holder: string, round: number): Promise<RallyView> => {
      let view = await showRally(adapter, rally);
      await until(
        async () => {
          view = await showRally(adapter, rally);
          states.add(view.state);
          return view.holder === holder && view.round === round;
        },
        `${holder} holds the turn in round ${String(round)}`,
      );
      return view;
    };

    // It binds on the referee's first answer, and the holder it names is woken.
    await answered(1);
    assert.deepEqual(
      await holds(opener.id, 1).then(({ state, referee: name, reference }) => ({
        state,
        name,
        reference,
      })),
      {
        state: "open",
        name: "stub",
        reference: "RV-037",
      },
    );
    assert.equal(await opener.session.wake(), "of-opener");
    assert.equal(host.turnNoticeWakes(rally).length, 1);

    // Each pass follows the referee: the message is only rally activity that has it asked, and the new holder is woken.
    const passes = [
      { from: opener, to: other, turn: "responder", conversation: "of-other", round: 1, runs: 2 },
      { from: other, to: opener, turn: "raiser", conversation: "of-opener", round: 2, runs: 3 },
    ];
    for (const { from, to, turn, conversation, round, runs } of passes) {
      answers(turn, false);
      const sent = await from.session.send(to.id, `your turn, ${turn}`);
      assert.deepEqual(sent["rally"], { id: rally, turn: "referee" });
      await answered(runs);
      await holds(to.id, round);
      assert.equal(await to.session.wake(), conversation);
      assert.equal(host.turnNoticeWakes(rally).length, runs);
    }

    // The holder's stop is refused with the broker's words, and the stop attempt has the referee asked once more.
    const view = await showRally(adapter, rally);
    const words = `postal: you hold the turn in rally ${rallyId} with other (round 2/${String(view.limit)}). Referee stub RV-037: you are the raiser.`;
    const output = await stop(opener, "of-opener");
    const block: unknown = JSON.parse(output);
    assert.ok(isJsonObject(block) && String(block["reason"]).startsWith(words), output);
    assert.equal(output, JSON.stringify({ decision: "block", reason: block["reason"] }));
    assert.deepEqual(Object.keys(block), ["decision", "reason"]);
    assert.equal(block["decision"], "block");
    await answered(4);

    // The referee says that the review is over: the next rally activity ends the rally, with no stall and no human.
    answers(null, true);
    await opener.session.send(other.id, "the review is closed");
    await answered(5);
    await until(async () => {
      const { state } = await showRally(adapter, rally);
      states.add(state);
      return state === "ended";
    }, "the rally ends");
    const ended = await showRally(adapter, rally);
    assert.equal(ended.end_reason, "over");
    assert.equal(ended.holder, null);
    assert.equal(ended.fault, null);
    assert.ok(
      ![...states].some((state) => state === "stalled" || state === "paused"),
      [...states].join(),
    );
    assert.equal(await stop(opener, "of-opener"), "");
    assert.deepEqual(
      referee.calls().map(({ reference }) => reference),
      Array.from({ length: 5 }, () => "RV-037"),
    );
    assert.equal(new Set(referee.calls().map(({ directory }) => directory)).size, 1);
  });
});
