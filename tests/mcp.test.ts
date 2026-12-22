/** The MCP server as a child process, `node mcp/postal-mcp.ts`, on the socket of a launch of the real broker. */
import assert from "node:assert/strict";
import { chmodSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { describe, test } from "node:test";
import { HINT } from "../client/notice-text.ts";
import { isJsonObject } from "../client/protocol.ts";
import { startBroker as startFakeInbox, type Message } from "../client/testing.ts";
import { TOOLS } from "../client/tools.ts";
import { Relay } from "./relay.ts";
import { startLaunch, TestHost, until, type McpServer } from "./testing.ts";

function parsed(text: string): Message {
  const value: unknown = text.startsWith("isError") ? undefined : JSON.parse(text);
  assert.ok(isJsonObject(value), text);
  return value;
}

/** Reads the inbox: each delivery's ID, and the text between its begin and end lines. */
async function mailOf(server: McpServer): Promise<{ delivery: string; text: string }[]> {
  const inbox = await server.call("postal_inbox");
  const blocks = inbox.matchAll(/^--- begin message (\S+) ---\n(.*?)\n--- end message \1 ---$/gms);
  return Array.from(blocks, ([, delivery = "", text = ""]) => ({ delivery, text }));
}

/** Puts a `codex` that notes its arguments, one on each line, into a directory of its own. */
function fakeCodex(host: TestHost): { PATH: string; argumentsRead: () => string } {
  const PATH = join(host.directory, "codex-bin");
  const program = join(PATH, "codex");
  const noted = join(host.directory, "codex-arguments");
  mkdirSync(PATH);
  writeFileSync(program, `#!/bin/sh\nprintf '%s\\n' "$@" > '${noted}'\n`);
  chmodSync(program, 0o755);
  return { PATH, argumentsRead: () => (existsSync(noted) ? readFileSync(noted, "utf8") : "") };
}

/** Waits until the broker knows that the only delivery of MESSAGE has woken its recipient. */
function wakeRequested(sender: McpServer, message: unknown): Promise<void> {
  return until(async () => {
    const status = await sender.call("postal_status", { message });
    return status.includes('"wake":"requested"');
  }, "the wake is requested");
}

void describe("mcp/postal-mcp.ts", { concurrency: 4 }, () => {
  void test("two launches exchange a message and a reply", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const a = await startLaunch(host, { name: "a" });
    const b = await startLaunch(host, { name: "b" });
    const claude = host.startMcpServer("claude", a);
    const codex = host.startMcpServer("codex", b);

    const text = 'Is "x" free?\nGrüße ☃';
    const { message } = parsed(await claude.call("postal_send", { to: b.id, text }));
    const [question, ...others] = await mailOf(codex);
    assert.deepEqual([question?.text, others], [text, []]);
    parsed(await codex.call("postal_reply", { delivery: question?.delivery, text: "Yes." }));
    assert.equal(await codex.call("postal_inbox"), "No mail is waiting.");
    assert.deepEqual(parsed(await claude.call("postal_status", { message })), {
      message,
      deliveries: [
        {
          recipient: b.id,
          to_project: basename(host.directory),
          to_retired: false,
          state: "acknowledged",
          wake: "unneeded",
        },
      ],
    });
    const answers = await mailOf(claude);
    assert.deepEqual(
      answers.map((mail) => mail.text),
      ["Yes."],
    );
    const toHuman = parsed(await claude.call("postal_send", { to: "human", text }));
    assert.equal(toHuman["wake"], "quiet");
    assert.equal(typeof toHuman["message"], "string");
    assert.deepEqual(parsed(await claude.call("postal_status", { message: toHuman["message"] })), {
      message: toHuman["message"],
      deliveries: [
        {
          recipient: "human",
          to_project: null,
          to_retired: false,
          state: "pending",
          wake: "quiet",
        },
      ],
    });
    assert.deepEqual([await claude.finish(), await codex.finish()], [0, 0]);
  });

  void test("a question wakes Codex by `codex queue`, and its answer wakes Claude by its inbox", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const a = await startLaunch(host, { name: "a" });
    const b = await startLaunch(host, { name: "b" });
    await b.session.connected();
    assert.equal(await b.session.report("thread 1"), null);
    const inbox = await startFakeInbox(t);
    const claude = host.startMcpServer("claude", a, {
      CLAUDE_CODE_MESSAGING_SOCKET: inbox.socketPath,
      CLAUDE_CODE_MESSAGING_TOKEN: "the token",
    });
    const { PATH, argumentsRead } = fakeCodex(host);
    const codex = host.startMcpServer("codex", b, { PATH });

    const question = parsed(await claude.call("postal_send", { to: b.id, text: "a question" }));
    await wakeRequested(claude, question["message"]);
    assert.equal(argumentsRead(), `queue\n--thread\nthread 1\n--message\n${HINT}\n`);

    const [mail] = await mailOf(codex);
    const input = { delivery: mail?.delivery, text: "an answer" };
    const answer = parsed(await codex.call("postal_reply", input));
    await wakeRequested(codex, answer["message"]);
    const post = await inbox.connection();
    assert.deepEqual(await post.message(), { type: "auth", token: "the token" });
    const { type, message } = await post.message();
    assert.equal(type, "user");
    assert.ok(isJsonObject(message));
    const content = String(message["content"]);
    assert.match(content, / \(Wake [0-9a-f]{8}\.\)$/);
    assert.ok(content.startsWith(HINT));
    assert.deepEqual([await claude.finish(), await codex.finish()], [0, 0]);
    assert.deepEqual([claude.errors, codex.errors, inbox.accepted], ["", "", 1]);
  });

  void test("a claim holds for the conversation of its harness, and for no other", async (t) => {
    const host = new TestHost(t);
    await host.startBroker();
    const launch = await startLaunch(host);
    await launch.session.connected();
    assert.equal(await launch.session.report("thread 1"), null);
    const claude = host.startMcpServer("claude", launch);
    const codex = host.startMcpServer("codex", launch);
    const claim = (server: McpServer, role: string, meta?: object): Promise<string> =>
      server.call("postal_self_identify", { role }, meta);

    assert.equal(parsed(await claim(claude, "by Claude"))["applied"], true);
    assert.equal(parsed(await claim(codex, "by Codex", { threadId: "thread 1" }))["applied"], true);
    assert.equal(parsed(await claim(codex, "other", { threadId: "thread 2" }))["applied"], false);
    assert.match(await claim(codex, "none"), /^isError: .*thread ID/);
    assert.ok((await claude.call("postal_list_agents")).includes('"by Codex"'));
  });

  void test("a call in flight across a restart of the broker completes once", async (t) => {
    const host = new TestHost(t);
    let broker = await host.startBroker();
    const a = await startLaunch(host, { name: "a" });
    const b = await startLaunch(host, { name: "b" });
    const relay = new Relay(t, host, a.socketPath);
    const sender = host.startMcpServer("claude", { ...a, socketPath: relay.socketPath });
    await sender.call("postal_inbox"); // So it is connected, and its next words are the call.

    // The broker stores the first message, and its answer is lost.
    const lost = relay.loseAnswers();
    const stored = sender.call("postal_send", { to: b.id, text: "stored before the restart" });
    await lost();
    await broker.kill();
    broker = await host.startBroker();
    assert.equal(typeof parsed(await stored)["message"], "string");

    // It ends before it stores the second one.
    const passes = relay.watchRequests();
    await broker.hang();
    const waiting = sender.call("postal_send", { to: b.id, text: "stored after the restart" });
    await passes();
    await broker.kill();
    await host.startBroker();
    assert.equal(typeof parsed(await waiting)["message"], "string");

    await sender.request("ping"); // Its answer is the next line, so neither call had two.
    const mail = await mailOf(host.startMcpServer("claude", b));
    assert.deepEqual(
      mail.map(({ text }) => text),
      ["stored before the restart", "stored after the restart"],
    );
  });

  void test("without a broker it answers initialize and tools/list, and ends with its input", async (t) => {
    const host = new TestHost(t);
    const server = host.startMcpServer("codex", await startLaunch(host));
    const { protocolVersion } = await server.request("initialize", { protocolVersion: "x" });
    assert.equal(protocolVersion, "x");
    const { tools } = await server.request("tools/list");
    assert.ok(Array.isArray(tools) && tools.length === TOOLS.length);
    const call = server.call("postal_inbox"); // It would wait for 15 s.
    assert.deepEqual(await Promise.all([call, server.finish()]), [
      "isError: the connection to postal is closed",
      0,
    ]);
  });

  void test("with a blank socket each call fails at once", async (t) => {
    const server = new TestHost(t).startMcpServer("claude", { socketPath: " ", run: "" });
    await server.request("initialize");
    assert.equal(await server.call("postal_inbox"), "isError: no socket for postal");
    assert.deepEqual([await server.finish(), server.errors], [0, ""]);
  });

  for (const harness of ["pi", ""]) {
    void test(`it refuses the harness "${harness}", with no word on standard output`, async (t) => {
      const server = new TestHost(t).startMcpServer(harness, { socketPath: "", run: "" });
      assert.equal(await server.ended, 2);
      assert.match(server.errors, /^postal-mcp: usage: .*\n$/);
    });
  }
});
