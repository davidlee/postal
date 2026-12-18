/**
 * The cases of brief section 8 that concern launches and attachments (design.md, section 6): the real broker, the real
 * client, the shipped runner and launcher, and a fake `zmx`.
 */
import assert from "node:assert/strict";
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
import { createConnection, createServer, type Socket } from "node:net";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { describe, test, type TestContext } from "node:test";
import { connectAdapter, type Adapter } from "../client/connection.ts";
import { conversationReport, hookHello, messageLine } from "../client/protocol.ts";
import { reportConversation } from "../client/report.ts";
import { Arrivals } from "../client/testing.ts";
import {
  launchListed,
  line,
  TestHost,
  until,
  type Broker,
  type Harness,
  type ListedOptions,
  type Session,
} from "./testing.ts";

/** What a client needs: the two variables of its harness. */
interface Place {
  socketPath: string;
  run: string;
}

/** A session whose launcher has registered it. */
interface Launched extends Place {
  session: Session;
  id: string;
}

function placeOf({ environment }: Harness): Place {
  const { POSTAL_SOCKET: socketPath, POSTAL_RUN: run } = environment;
  assert.ok(typeof socketPath === "string" && typeof run === "string", "no messaging");
  return { socketPath, run };
}

async function startLaunch(host: TestHost, options?: ListedOptions): Promise<Launched> {
  const { session, harness, id } = await launchListed(host, options);
  return { session, id, ...placeOf(harness) };
}

/** Reports as a hook does, but with time enough for a busy machine. */
function hookReports(place: Place, conversation: string): Promise<boolean> {
  return reportConversation({ ...place, conversation }, 8000);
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

/** An adapter in the test's own process, and all of its states. */
function connectHere(t: TestContext, place: Place): { adapter: Adapter; states: string[] } {
  const states: string[] = [];
  const adapter = connectAdapter(
    {
      ...place,
      onState: (state) => {
        states.push(state);
      },
    },
    { retry: 50, answer: 10_000 },
  );
  t.after(() => adapter.close());
  return { adapter, states };
}

/** Passes connections on to a launch's socket, so that a test can break them. */
class Relay {
  readonly socketPath: string;
  #pairs: { client: Socket; broker: Socket }[] = [];

  constructor(t: TestContext, host: TestHost, target: string) {
    this.socketPath = join(host.directory, "relay");
    const server = createServer((client) => {
      const pair = { client, broker: createConnection(target) };
      this.#pairs.push(pair);
      this.#join(pair);
    }).listen(this.socketPath);
    t.after(() => {
      server.close();
      this.breakConnections()();
    });
  }

  #join(pair: { client: Socket; broker: Socket }): void {
    const { client, broker } = pair;
    client.on("error", () => undefined); // `close` follows.
    broker.on("error", () => undefined);
    client.on("data", (part) => broker.write(part));
    broker.on("data", (part) => client.write(part));
    broker.on("close", () => client.destroy());
    client.on("close", () => {
      if (this.#pairs.includes(pair)) {
        broker.destroy();
      }
    });
  }

  /** Ends the connections for the clients alone. Gives a function that ends them for the broker. */
  breakConnections(): () => void {
    const broken = this.#pairs;
    this.#pairs = [];
    for (const { client } of broken) {
      client.destroy();
    }
    return () => {
      for (const { broker } of broken) {
        broker.destroy();
      }
    };
  }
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

/** Waits until the launch has retired, with all of its files. The registration is the last to go. */
async function retires(host: TestHost, id: string): Promise<void> {
  await until(() => !existsSync(host.registrationPath(id)), `${id} retires`);
  assert.notEqual(host.row(id)["retired_at"], null);
  assert.ok(!existsSync(host.launchDirectory(id)));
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

  void test("a broker starts after the harness", async (t) => {
    const host = new TestHost(t);
    const { session, id, run: firstRun } = await startLaunch(host, { shell: true });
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
    const { session, id, socketPath, run } = await startLaunch(host);
    await session.connected();
    const [current] = await attached(broker, id, 1);
    const relay = new Relay(t, host, socketPath);
    const { adapter, states } = connectHere(t, { socketPath: relay.socketPath, run });
    await adapter.reportConversation("old");
    assert.equal(await session.report("new"), null);
    const row = host.row(id);
    assert.equal(row["conversation"], "new");
    const [old] = await attached(broker, id, 2);

    relay.breakConnections()();
    await until(() => states.length === 4, "the old adapter reconnects");
    assert.deepEqual(await attached(broker, id, 2), [old, current]);
    assert.deepEqual(host.row(id), row);

    await broker.kill();
    broker = await host.startBroker();
    await until(() => states.length === 6, "the old adapter reconnects after the restart");
    await session.connected();
    assert.deepEqual(new Set(await attached(broker, id, 2)), new Set([old, current]));
    assert.deepEqual(host.row(id), row);
    // On the same connection, so after anything that the adapter might have sent by itself. It changes nothing.
    await adapter.reportConversation("new");
    assert.deepEqual(host.row(id), row);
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
});
