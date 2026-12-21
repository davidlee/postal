/** The MCP server as a child process, `node mcp/postal-mcp.ts`, on the socket of a launch of the real broker. */
import assert from "node:assert/strict";
import { describe, test } from "node:test";
import { isJsonObject } from "../client/protocol.ts";
import type { Message } from "../client/testing.ts";
import { TOOLS } from "../client/tools.ts";
import { Relay } from "./relay.ts";
import { startLaunch, TestHost, type McpServer } from "./testing.ts";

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
      deliveries: [{ recipient: b.id, state: "acknowledged", wake: "unneeded" }],
    });
    const answers = await mailOf(claude);
    assert.deepEqual(
      answers.map((mail) => mail.text),
      ["Yes."],
    );
    const refused = await claude.call("postal_send", { to: "human", text });
    assert.match(refused, /^isError: human-unavailable: /);
    assert.deepEqual([await claude.finish(), await codex.finish()], [0, 0]);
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
