/**
 * The human's exchange end to end: the real broker, stub harnesses and `node cli/postal.ts`. The broker starts with
 * `POSTAL_NOTIFY` blank unless a test passes a recorder. SL-007 PHASE-13: the exchange and its notification, `queues` and
 * `tail` changing nothing, one safe line, `cap`, name reuse and `thread`, and a cap whose answer the `Relay` loses.
 */
import assert from "node:assert/strict";
import { existsSync } from "node:fs";
import { basename, join } from "node:path";
import { describe, test } from "node:test";
import { sleep } from "../client/testing.ts";
import { Relay } from "./relay.ts";
import { retires, startLaunch, TestHost, until } from "./testing.ts";

/** Asserts that STDOUT has no raw ESC, BEL or CR, and exactly one LF per expected line. */
function assertClean(stdout: string, lineCount: number): void {
  const bytes = Buffer.from(stdout, "utf8");
  assert.equal(bytes.indexOf(0x1b), -1, "a raw ESC byte in stdout");
  assert.equal(bytes.indexOf(0x07), -1, "a raw BEL byte in stdout");
  assert.equal(bytes.indexOf(0x0d), -1, "a raw CR byte in stdout");
  let newlines = 0;
  for (const byte of bytes) {
    if (byte === 0x0a) {
      newlines += 1;
    }
  }
  assert.equal(newlines, lineCount, "one LF per line and no other");
}

void describe("the human end to end", { concurrency: 4 }, () => {
  void test("an exchange, the notification, and queues and tail change nothing", async (t) => {
    const host = new TestHost(t);
    const recorder = host.recorder();
    await host.startBroker({ notify: recorder.path });
    const idle = await startLaunch(host, { name: "idle", needs: "any" });
    await idle.session.connected();
    assert.equal(await idle.session.report("idle thread"), null);

    const humanText = "What is the state of the slice?";
    const sent = await host.postal(["send", "idle", humanText]);
    assert.equal(sent.status, 0, sent.stderr);
    assert.equal(sent.stderr, "");
    const sendLine = sent.stdout.trimEnd();
    const sentMatch = /^m:([0-9a-f]{8}) d:([0-9a-f]{8}) wake=waiting$/.exec(sendLine);
    assert.ok(sentMatch !== null, sendLine);
    const humanMessageShort = sentMatch[1];
    const humanDeliveryShort = sentMatch[2];
    assert.ok(humanMessageShort !== undefined && humanDeliveryShort !== undefined);

    const pending = await host.postal(["queues"]);
    assert.equal(pending.status, 0, pending.stderr);
    assert.equal(pending.stderr, "");
    const pendingLines = pending.stdout.trimEnd().split("\n");
    assert.equal(pendingLines.length, 2, pending.stdout);
    const idleQueue = pendingLines.find((line) => line.includes(" idle "));
    assert.ok(idleQueue !== undefined, pending.stdout);
    const queueFields = idleQueue.split(" ");
    assert.equal(queueFields[1], "idle", idleQueue);
    assert.equal(queueFields[2], "1", idleQueue);
    assert.notEqual(queueFields[4], "quiet", idleQueue);
    assert.equal(pendingLines[pendingLines.length - 1], "stranded 0");

    assert.equal(await idle.session.wake(), "idle thread");
    const turn = await idle.session.turn("idle thread", "1");
    assert.equal(turn["pending"], 1);
    const deliveries = turn["deliveries"];
    assert.ok(Array.isArray(deliveries) && deliveries.length === 1);
    const humanDelivery = String(deliveries[0]);
    const [letter] = await idle.session.inbox();
    assert.ok(letter !== undefined);
    assert.deepEqual(
      [letter["delivery"], letter["from"], letter["text"]],
      [humanDelivery, "human", humanText],
    );

    const replyText = "All tests are green.";
    const reply = await idle.session.reply(humanDelivery, replyText);
    assert.equal(typeof reply["message"], "string");
    assert.equal(reply["wake"], "quiet");

    const inbox = await host.postal(["inbox"]);
    assert.equal(inbox.status, 0, inbox.stderr);
    assert.equal(inbox.stderr, "");
    const inboxLines = inbox.stdout.trimEnd().split("\n");
    assert.equal(inboxLines.length, 1, inbox.stdout);
    const inboxLine = inboxLines[0] ?? "";
    const inboxMatch = /\bd:([0-9a-f]{8})\b/.exec(inboxLine);
    assert.ok(inboxMatch !== null, inboxLine);
    const replyDeliveryShort = inboxMatch[1];
    assert.ok(replyDeliveryShort !== undefined);
    assert.match(inboxLine, / from idle /);
    assert.ok(inboxLine.endsWith(` ${replyText}`), inboxLine);

    const ack = await host.postal(["ack", `d:${replyDeliveryShort}`]);
    assert.equal(ack.status, 0, ack.stderr);
    assert.equal(ack.stderr, "");
    assert.equal(ack.stdout, `acknowledged d:${replyDeliveryShort}\n`);

    // Design §6: title is `postal: <name> (<project>)`, body is `d:<8> <preview>`.
    const project = basename(host.directory);
    const title = `postal: idle (${project})`;
    const body = `d:${replyDeliveryShort} ${replyText}`;
    await until(() => recorder.calls().length >= 1, "the notification is recorded");
    assert.deepEqual(recorder.calls(), [["-u", "critical", "-a", "postal", "--", title, body]]);
    assert.equal(host.row(idle.id)["project"], project);

    await until(() => host.openTransactions() === 0, "the database is quiet");
    const controlBefore = host.snapshot();
    const controlAfter = host.snapshot();
    assert.equal(controlAfter, controlBefore, "the control snapshots are equal");

    const before = host.snapshot();
    const queues = await host.postal(["queues"]);
    assert.equal(queues.status, 0, queues.stderr);
    assert.equal(queues.stderr, "");
    assert.equal(queues.stdout, "stranded 0\n");

    const tail = host.postalChild(t, ["tail", "--history", "100"]);
    const lines: string[] = [];
    let acked = false;
    for (let count = 0; count < 50 && !acked; count += 1) {
      const line = await tail.line();
      lines.push(line);
      acked = line.includes(" ack ") && line.includes(` d:${replyDeliveryShort} `);
    }
    assert.ok(acked, `the ack is in the history:\n${lines.join("\n")}`);
    tail.signal("SIGINT");
    const ended = await tail.ended;
    assert.equal(ended.code, 0, ended.output);
    assert.equal(ended.output, "");
    assert.equal(tail.lines.count, lines.length, "no line was left out");

    assert.ok(
      lines.some(
        (line) =>
          line.includes(` message m:${humanMessageShort} d:${humanDeliveryShort}`) &&
          line.endsWith(` ${humanText}`),
      ),
      "the human's message is in the history",
    );
    assert.ok(
      lines.some((line) => / wake(-result)? idle /.test(line)),
      "the wake is in the history",
    );
    assert.ok(
      lines.some(
        (line) =>
          line.includes(" message ") &&
          line.includes(" idle ") &&
          line.includes(" -> human ") &&
          line.endsWith(` ${replyText}`),
      ),
      "the reply is in the history",
    );
    assert.ok(
      lines.some((line) => line.includes(" ack ") && line.includes(` d:${replyDeliveryShort} `)),
      "the ack is in the history",
    );

    await until(() => host.openTransactions() === 0, "the database is quiet again");
    const after = host.snapshot();
    assert.equal(after, before, "queues and tail changed nothing");
    assert.equal(recorder.calls().length, 1, "exactly one notification");
  });

  void test("a body with controls prints on one line in queues and tail", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const idle = await startLaunch(host, { name: "idle", needs: "any" });
    await idle.session.connected();
    assert.equal(await idle.session.report("idle thread"), null);

    const body = "one\ntwo\rthree\tfour\u001b[31mred\u001b]0;title\u0007bidi\u202Eend";
    const shown = "one two three four [31mred ]0;title bidi end";
    const sent = await host.postal(["send", "idle", body]);
    assert.equal(sent.status, 0, sent.stderr);
    assert.equal(sent.stderr, "");
    assert.match(sent.stdout, /^m:[0-9a-f]{8} d:[0-9a-f]{8} wake=waiting\n$/);

    const queues = await host.postal(["queues", "idle"]);
    assert.equal(queues.status, 0, queues.stderr);
    assert.equal(queues.stderr, "");
    const queueLines = queues.stdout.trimEnd().split("\n");
    assert.equal(queueLines.length, 2, queues.stdout);
    const queueLine = queueLines[0] ?? "";
    assert.match(queueLine, / pending /);
    assert.ok(queueLine.endsWith(` ${shown}`), queueLine);
    assert.equal(queueLines[1], "stranded 0");
    assertClean(queues.stdout, 2);

    const tail = host.postalChild(t, ["tail", "--history", "100", "--from", "human"]);
    const line = await tail.line();
    tail.signal("SIGINT");
    const ended = await tail.ended;
    assert.equal(ended.code, 0, ended.output);
    assert.equal(ended.output, "");
    assert.equal(tail.lines.count, 1, "one line from tail");
    assert.match(line, / message /);
    assert.ok(line.endsWith(` ${shown}`), line);
    assertClean(`${line}\n`, 1);
  });

  void test("cap raises a running launch's cap and its next send passes", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const capped = await startLaunch(host, {
      name: "capped",
      needs: "any",
      environment: { POSTAL_SEND_CAP: "1" },
    });
    await capped.session.connected();
    assert.equal(await capped.session.report("capped thread"), null);
    await capped.session.turn("capped thread", "1");

    const first = await capped.session.send("human", "one");
    assert.equal(first["wake"], "quiet");
    assert.equal(typeof first["message"], "string");
    await assert.rejects(capped.session.send("human", "two"), /cap-reached/);

    const raised = await host.postal(["cap", "capped", "3"]);
    assert.equal(raised.status, 0, raised.stderr);
    assert.equal(raised.stderr, "");
    assert.match(raised.stdout, /\bcap=3\b/);

    const next = await capped.session.send("human", "three");
    assert.equal(next["wake"], "quiet");
    assert.equal(typeof next["message"], "string");
  });

  void test("a retired launch's letter is stranded and stays with its full ID", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const reused = await startLaunch(host, { name: "reused" });
    await reused.session.connected();
    assert.equal(await reused.session.report("reused thread"), null);

    const humanText = "Please read this before you go.";
    const sent = await host.postal(["send", "reused", humanText]);
    assert.equal(sent.status, 0, sent.stderr);
    assert.equal(sent.stderr, "");

    await reused.session.finish();
    await retires(host, reused.id);

    const replacement = await startLaunch(host, { name: "reused", created: "1797296381" });
    await replacement.session.connected();
    assert.notEqual(replacement.id, reused.id);

    let strandedLine: string | undefined;
    await until(async () => {
      const inbox = await host.postal(["inbox"]);
      if (inbox.status !== 0) {
        return false;
      }
      strandedLine = inbox.stdout.split("\n").find((line) => line.includes(" stranded "));
      return strandedLine !== undefined;
    }, "the stranded notice is in the inbox");
    assert.ok(strandedLine !== undefined);
    assert.ok(strandedLine.includes(` stranded ${reused.id} `), strandedLine);

    const oldThread = await host.postal(["thread", reused.id]);
    assert.equal(oldThread.status, 0, oldThread.stderr);
    assert.equal(oldThread.stderr, "");
    assert.ok(oldThread.stdout.includes(humanText), oldThread.stdout);
    assert.ok(oldThread.stdout.includes(reused.id), oldThread.stdout);

    const newThread = await host.postal(["thread", "reused"]);
    assert.equal(newThread.status, 0, newThread.stderr);
    assert.equal(newThread.stderr, "");
    assert.ok(!newThread.stdout.includes(humanText), newThread.stdout);
    assert.ok(!newThread.stdout.includes(reused.id), newThread.stdout);
  });

  void test("a lost cap answer is not resent and the broker keeps the first set", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const target = await startLaunch(host, { name: "target", needs: "any" });
    await target.session.connected();
    assert.equal(await target.session.report("target thread"), null);

    const secondRuntime = join(host.directory, "admin-runtime");
    const relay = new Relay(
      t,
      host,
      join(host.runtime, "admin.sock"),
      join(secondRuntime, "admin.sock"),
    );
    await until(() => existsSync(join(secondRuntime, "admin.sock")), "the relay listens");
    relay.dropAfter("cap");

    const lost = await host.postal(["cap", "target", "5"], { runtime: secondRuntime });
    assert.equal(lost.status, 1, lost.stdout);
    assert.equal(lost.stdout, "");
    assert.match(lost.stderr, /no-answer/);
    assert.match(lost.stderr, /postal cap target/);

    const committed = await host.postal(["cap", "target"]);
    assert.equal(committed.status, 0, committed.stderr);
    assert.equal(committed.stderr, "");
    assert.match(committed.stdout, /\bcap=5\b/);

    const second = await host.postal(["cap", "target", "7"]);
    assert.equal(second.status, 0, second.stderr);
    assert.equal(second.stderr, "");
    assert.match(second.stdout, /\bcap=7\b/);

    const shown = await host.postal(["cap", "target"]);
    assert.equal(shown.status, 0, shown.stderr);
    assert.equal(shown.stderr, "");
    assert.match(shown.stdout, /\bcap=7\b/);

    await sleep(500);
    assert.equal(relay.requestLines("cap").length, 1);
  });
});
