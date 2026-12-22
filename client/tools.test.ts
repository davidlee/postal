import assert from "node:assert/strict";
import test from "node:test";
import { connectAdapter, DEFAULT_TIMES, PostalUnavailable, type Times } from "./connection.ts";
import { inboxText } from "./inbox-text.ts";
import { isJsonObject, type ClaimedConversation } from "./protocol.ts";
import { Arrivals, startBroker, type Message } from "./testing.ts";
import { TOOL_TIMES, TOOLS, type Tool, type ToolContext } from "./tools.ts";

type Fields = Record<string, unknown>;

interface Call {
  type: string;
  fields: Fields;
}

/** What a tool does to its fake adapter and its conversation. */
interface Fake {
  context: ToolContext;
  calls: Call[];
  conversations: { count: number };
}

/** An answer that every tool can show: the inbox, and the three rally tools too. */
const EMPTY_INBOX = {
  deliveries: [],
  more: false,
  rallies: [],
  rally: "r-1",
  state: "open",
  reason: "closed",
};

function fake(
  options: { value?: object; failure?: unknown; conversation?: () => ClaimedConversation } = {},
): Fake {
  const calls: Call[] = [];
  const conversations = { count: 0 };
  const context: ToolContext = {
    adapter: {
      request: (type: string, fields: object): Promise<object> => {
        calls.push({ type, fields: { ...fields } });
        return options.failure === undefined
          ? Promise.resolve(options.value ?? EMPTY_INBOX)
          : Promise.reject(options.failure instanceof Error ? options.failure : new Error("x"));
      },
    },
    conversation: () => {
      conversations.count += 1;
      return options.conversation?.() ?? { current: true };
    },
  };
  return { context, calls, conversations };
}

function toolNamed(name: string): Tool {
  const found = TOOLS.find((tool) => tool.name === name);
  assert.notEqual(found, undefined, `there is a tool ${name}`);
  if (found === undefined) {
    throw new Error(name);
  }
  return found;
}

function only(calls: Call[]): Call {
  assert.equal(calls.length, 1);
  const call = calls.at(0);
  if (call === undefined) {
    throw new Error("no call");
  }
  return call;
}

/** Drops fields that are undefined, as JSON does. */
function defined(fields: Fields): Fields {
  return Object.fromEntries(Object.entries(fields).filter(([, value]) => value !== undefined));
}

function parseInput(json: string): unknown {
  return JSON.parse(json);
}

/** `run` rejects and does not throw, whatever the input. */
function start(tool: Tool, context: ToolContext, input?: unknown): Promise<string> {
  let promise: Promise<string> | undefined;
  assert.doesNotThrow(() => {
    promise = tool.run(context, input);
  });
  assert.ok(promise instanceof Promise);
  return promise;
}

async function rejectsWith(promise: Promise<unknown>, message: string): Promise<void> {
  await assert.rejects(promise, (error: unknown) => {
    assert.ok(error instanceof Error);
    assert.equal(error.message, message);
    return true;
  });
}

interface Spec {
  name: string;
  request: string;
  properties: Record<string, { type: unknown; items?: unknown }>;
  required: string[];
}

const STRING = { type: "string" };
const STRING_OR_NULL = { type: ["string", "null"] };

const SPECS: Spec[] = [
  {
    name: "postal_list_agents",
    request: "list-agents",
    properties: { all: { type: "boolean" } },
    required: [],
  },
  {
    name: "postal_self_identify",
    request: "self-identify",
    properties: {
      role: STRING_OR_NULL,
      summary: STRING_OR_NULL,
      refs: { type: ["array", "null"], items: STRING },
    },
    required: [],
  },
  {
    name: "postal_send",
    request: "send",
    properties: { to: STRING, text: STRING, quiet: { type: "boolean" }, follows: STRING },
    required: ["to", "text"],
  },
  { name: "postal_inbox", request: "inbox", properties: {}, required: [] },
  {
    name: "postal_reply",
    request: "reply",
    properties: { delivery: STRING, text: STRING },
    required: ["delivery", "text"],
  },
  {
    name: "postal_ack",
    request: "ack",
    properties: { deliveries: { type: "array", items: STRING } },
    required: ["deliveries"],
  },
  {
    name: "postal_status",
    request: "status",
    properties: { message: STRING },
    required: ["message"],
  },
  {
    name: "postal_rally_open",
    request: "rally-open",
    properties: {
      with: STRING,
      limit: { type: "number" },
      referee: STRING,
      ref: STRING,
      mine: STRING,
      theirs: STRING,
    },
    required: ["with"],
  },
  {
    name: "postal_rally_close",
    request: "rally-close",
    properties: { rally: STRING, text: STRING },
    required: ["rally"],
  },
  { name: "postal_rally_show", request: "rally-show", properties: { rally: STRING }, required: [] },
];

function schemaOf(tool: Tool): Record<string, unknown> {
  assert.ok(isJsonObject(tool.inputSchema));
  return tool.inputSchema;
}

function propertiesOf(tool: Tool): Record<string, unknown> {
  const { properties } = schemaOf(tool);
  assert.ok(isJsonObject(properties));
  return properties;
}

/** The description of the tool and those of its properties. */
function allWords(tool: Tool): string {
  const described = Object.values(propertiesOf(tool)).map((property) =>
    isJsonObject(property) ? String(property["description"]) : "",
  );
  return [tool.description, ...described].join("\n");
}

void test("the tools are these ten, in this order", () => {
  assert.deepEqual(
    TOOLS.map((tool) => tool.name),
    SPECS.map((spec) => spec.name),
  );
});

for (const spec of SPECS) {
  void test(`${spec.name} has a schema of plain JSON with the properties of its request`, () => {
    const tool = toolNamed(spec.name);
    assert.ok(tool.description.trim().length > 0);
    const schema = schemaOf(tool);
    assert.deepEqual(Object.keys(schema).sort(), [
      "additionalProperties",
      "properties",
      "required",
      "type",
    ]);
    assert.equal(schema["type"], "object");
    assert.equal(schema["additionalProperties"], false);
    const { required } = schema;
    assert.ok(Array.isArray(required));
    assert.deepEqual(
      required.map((name: unknown) => String(name)).sort(),
      [...spec.required].sort(),
    );
    const properties = propertiesOf(tool);
    assert.deepEqual(Object.keys(properties).sort(), Object.keys(spec.properties).sort());
    for (const [name, expected] of Object.entries(spec.properties)) {
      const property = properties[name];
      assert.ok(isJsonObject(property), name);
      const keys = ["description", "type", ...("items" in expected ? ["items"] : [])].sort();
      assert.deepEqual(Object.keys(property).sort(), keys, `${name} has no limit keywords`);
      assert.deepEqual(property["type"], expected.type, name);
      assert.equal(typeof property["description"], "string", name);
      assert.ok(String(property["description"]).trim().length > 0, `${name} is described`);
      if ("items" in expected) {
        assert.deepEqual(property["items"], expected.items, name);
      }
    }
  });

  void test(`the schema of ${spec.name} survives JSON unchanged`, () => {
    const schema = toolNamed(spec.name).inputSchema;
    assert.deepEqual(parseInput(JSON.stringify(schema)), schema);
  });
}

/** Least and full input of each tool, and the request that each must make. */
const REQUESTS: { tool: string; input: Fields | undefined; type: string; fields: Fields }[] = [
  { tool: "postal_list_agents", input: undefined, type: "list-agents", fields: {} },
  { tool: "postal_list_agents", input: {}, type: "list-agents", fields: {} },
  { tool: "postal_list_agents", input: { all: true }, type: "list-agents", fields: { all: true } },
  {
    tool: "postal_list_agents",
    input: { all: false },
    type: "list-agents",
    fields: { all: false },
  },
  {
    tool: "postal_self_identify",
    input: {},
    type: "self-identify",
    fields: { conversation: { current: true } },
  },
  {
    tool: "postal_self_identify",
    input: { role: "reviewer", summary: "reads SL-005", refs: ["SL-005", "RV-031"] },
    type: "self-identify",
    fields: {
      conversation: { current: true },
      role: "reviewer",
      summary: "reads SL-005",
      refs: ["SL-005", "RV-031"],
    },
  },
  {
    tool: "postal_self_identify",
    input: { role: null, summary: null, refs: null },
    type: "self-identify",
    fields: { conversation: { current: true }, role: null, summary: null, refs: null },
  },
  {
    tool: "postal_self_identify",
    input: { refs: [] },
    type: "self-identify",
    fields: { conversation: { current: true }, refs: [] },
  },
  {
    tool: "postal_send",
    input: { to: "a@1-2", text: "hi" },
    type: "send",
    fields: { to: "a@1-2", text: "hi" },
  },
  {
    tool: "postal_send",
    input: { to: "a@1-2", text: "hi", quiet: true, follows: "m-1" },
    type: "send",
    fields: { to: "a@1-2", text: "hi", quiet: true, follows: "m-1" },
  },
  {
    tool: "postal_send",
    input: { to: "a@1-2", text: "hi", quiet: false },
    type: "send",
    fields: { to: "a@1-2", text: "hi", quiet: false },
  },
  { tool: "postal_inbox", input: undefined, type: "inbox", fields: {} },
  { tool: "postal_inbox", input: {}, type: "inbox", fields: {} },
  {
    tool: "postal_reply",
    input: { delivery: "d-1", text: "ok" },
    type: "reply",
    fields: { delivery: "d-1", text: "ok" },
  },
  {
    tool: "postal_ack",
    input: { deliveries: ["d-1", "d-2"] },
    type: "ack",
    fields: { deliveries: ["d-1", "d-2"] },
  },
  { tool: "postal_ack", input: { deliveries: [] }, type: "ack", fields: { deliveries: [] } },
  { tool: "postal_status", input: { message: "m-1" }, type: "status", fields: { message: "m-1" } },
  {
    tool: "postal_rally_open",
    input: { with: "a@1-2" },
    type: "rally-open",
    fields: { with: "a@1-2" },
  },
  {
    tool: "postal_rally_open",
    input: {
      with: "a@1-2",
      limit: 5,
      referee: "doctrine-rv",
      ref: "RV-042",
      mine: "raiser",
      theirs: "responder",
    },
    type: "rally-open",
    fields: {
      with: "a@1-2",
      limit: 5,
      referee: "doctrine-rv",
      ref: "RV-042",
      mine: "raiser",
      theirs: "responder",
    },
  },
  {
    tool: "postal_rally_close",
    input: { rally: "r-1" },
    type: "rally-close",
    fields: { rally: "r-1" },
  },
  {
    tool: "postal_rally_close",
    input: { rally: "r-1", text: "done" },
    type: "rally-close",
    fields: { rally: "r-1", text: "done" },
  },
  { tool: "postal_rally_show", input: undefined, type: "rally-show", fields: {} },
  {
    tool: "postal_rally_show",
    input: { rally: "r-1" },
    type: "rally-show",
    fields: { rally: "r-1" },
  },
];

for (const { tool, input, type, fields } of REQUESTS) {
  void test(`${tool} with ${JSON.stringify(input)} makes exactly one ${type} request`, async () => {
    const { context, calls } = fake();
    await start(toolNamed(tool), context, input);
    assert.equal(calls.length, 1);
    assert.equal(only(calls).type, type);
    assert.deepEqual(defined(only(calls).fields), fields);
  });
}

const AWKWARD = "  $& $1 \u0000\u001b[0m\r\n\t\"'\\ 👍 <b>\n\n  ";

const AWKWARD_REQUESTS: { tool: string; input: Fields; fields: Fields }[] = [
  {
    tool: "postal_send",
    input: { to: AWKWARD, text: AWKWARD, follows: AWKWARD },
    fields: { to: AWKWARD, text: AWKWARD, follows: AWKWARD },
  },
  {
    tool: "postal_reply",
    input: { delivery: AWKWARD, text: AWKWARD },
    fields: { delivery: AWKWARD, text: AWKWARD },
  },
  {
    tool: "postal_ack",
    input: { deliveries: [AWKWARD, ""] },
    fields: { deliveries: [AWKWARD, ""] },
  },
  { tool: "postal_status", input: { message: AWKWARD }, fields: { message: AWKWARD } },
  {
    tool: "postal_self_identify",
    input: { role: AWKWARD, summary: AWKWARD, refs: [AWKWARD] },
    fields: { conversation: { current: true }, role: AWKWARD, summary: AWKWARD, refs: [AWKWARD] },
  },
];

for (const { tool, input, fields } of AWKWARD_REQUESTS) {
  void test(`${tool} passes awkward text on unchanged, and leaves the input as it was`, async () => {
    const { context, calls } = fake();
    const before = structuredClone(input);
    await start(toolNamed(tool), context, input);
    assert.deepEqual(defined(only(calls).fields), fields);
    assert.deepEqual(input, before);
  });
}

void test("the text of six tools is the JSON of the value, and that of postal_inbox is the inbox text", async () => {
  const value = { applied: false, list: [{ n: "é\n" }], more: true };
  const inbox = {
    deliveries: [
      {
        delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
        message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
        kind: "message",
        from: "worker@1-2",
        from_name: "worker",
        from_confinement: "jailed",
        sent_at: "2026-12-20T09:15:00.123Z",
        follows: null,
        text: "hello",
      },
    ],
    more: false,
  };
  const inputs: Record<string, Fields> = {
    postal_list_agents: {},
    postal_self_identify: {},
    postal_send: { to: "a", text: "b" },
    postal_reply: { delivery: "d", text: "t" },
    postal_ack: { deliveries: [] },
    postal_status: { message: "m" },
  };
  for (const [name, input] of Object.entries(inputs)) {
    const text = await toolNamed(name).run(fake({ value }).context, input);
    assert.equal(text, JSON.stringify(value), name);
  }
  const text = await toolNamed("postal_inbox").run(fake({ value: inbox }).context, {});
  assert.equal(text, inboxText(inbox));
  assert.notEqual(text, JSON.stringify(inbox));
});

/** Each bad input of the contract: the tool, the input as JSON, and the error. */
const BAD_INPUTS: [string, string, string][] = [];
const NOT_AN_OBJECT = ["null", "[]", '["to"]', '"text"', "5", "true"];
const UNKNOWN_NAMES = [
  "extra",
  "type",
  "id",
  "conversation",
  "__proto__",
  "toString",
  "constructor",
  "hasOwnProperty",
];
const VALID: Record<string, Fields> = {
  postal_list_agents: {},
  postal_self_identify: {},
  postal_send: { to: "a", text: "b" },
  postal_inbox: {},
  postal_reply: { delivery: "d", text: "t" },
  postal_ack: { deliveries: ["d"] },
  postal_status: { message: "m" },
  postal_rally_open: { with: "a@1-2" },
  postal_rally_close: { rally: "r-1" },
  postal_rally_show: {},
};
for (const spec of SPECS) {
  for (const json of NOT_AN_OBJECT) {
    BAD_INPUTS.push([spec.name, json, "bad input: not an object"]);
  }
  for (const name of UNKNOWN_NAMES) {
    const own = JSON.stringify(VALID[spec.name]).slice(0, -1);
    const json = `${own}${own.length > 1 ? "," : ""}${JSON.stringify(name)}:1}`;
    BAD_INPUTS.push([spec.name, json, `bad input: unknown field: ${name}`]);
    // Unknown comes before missing.
    BAD_INPUTS.push([
      spec.name,
      `{${JSON.stringify(name)}:1}`,
      `bad input: unknown field: ${name}`,
    ]);
  }
}
const WRONG: [string, string, string][] = [
  ["postal_list_agents", '{"all":"yes"}', "all"],
  ["postal_list_agents", '{"all":1}', "all"],
  ["postal_list_agents", '{"all":null}', "all"],
  ["postal_self_identify", '{"role":1}', "role"],
  ["postal_self_identify", '{"role":[]}', "role"],
  ["postal_self_identify", '{"summary":{}}', "summary"],
  ["postal_self_identify", '{"summary":false}', "summary"],
  ["postal_self_identify", '{"refs":"a"}', "refs"],
  ["postal_self_identify", '{"refs":[1]}', "refs"],
  ["postal_self_identify", '{"refs":["a",null]}', "refs"],
  ["postal_self_identify", '{"refs":[["a"]]}', "refs"],
  ["postal_self_identify", '{"refs":{}}', "refs"],
  ["postal_send", '{"to":1,"text":"t"}', "to"],
  ["postal_send", '{"to":null,"text":"t"}', "to"],
  ["postal_send", '{"to":"a","text":{}}', "text"],
  ["postal_send", '{"to":"a","text":null}', "text"],
  ["postal_send", '{"to":"a","text":"t","quiet":"true"}', "quiet"],
  ["postal_send", '{"to":"a","text":"t","quiet":null}', "quiet"],
  ["postal_send", '{"to":"a","text":"t","follows":1}', "follows"],
  ["postal_send", '{"to":"a","text":"t","follows":null}', "follows"],
  ["postal_reply", '{"delivery":1,"text":"t"}', "delivery"],
  ["postal_reply", '{"delivery":"d","text":[]}', "text"],
  ["postal_ack", '{"deliveries":"d"}', "deliveries"],
  ["postal_ack", '{"deliveries":null}', "deliveries"],
  ["postal_ack", '{"deliveries":[1]}', "deliveries"],
  ["postal_ack", '{"deliveries":["d",["e"]]}', "deliveries"],
  ["postal_ack", '{"deliveries":["d",null]}', "deliveries"],
  ["postal_status", '{"message":5}', "message"],
  ["postal_status", '{"message":null}', "message"],
];
for (const [tool, json, field] of WRONG) {
  BAD_INPUTS.push([tool, json, `bad input: bad value in field: ${field}`]);
}
const MISSING: [string, string, string][] = [
  ["postal_send", "{}", "to"],
  ["postal_send", '{"text":"t"}', "to"],
  ["postal_send", '{"to":"a"}', "text"],
  ["postal_send", '{"to":"a","quiet":true}', "text"],
  ["postal_reply", '{"text":"t"}', "delivery"],
  ["postal_reply", '{"delivery":"d"}', "text"],
  ["postal_ack", "{}", "deliveries"],
  ["postal_status", "{}", "message"],
  // A missing field is reported before a bad value.
  ["postal_send", '{"to":1}', "text"],
  ["postal_send", '{"text":1,"quiet":"x"}', "to"],
];
for (const [tool, json, field] of MISSING) {
  BAD_INPUTS.push([tool, json, `bad input: missing field: ${field}`]);
}

for (const [tool, json, message] of BAD_INPUTS) {
  void test(`${tool} refuses ${json} with "${message}" and sends nothing`, async () => {
    const { context, calls } = fake();
    await rejectsWith(start(toolNamed(tool), context, parseInput(json)), message);
    assert.equal(calls.length, 0);
  });
}

void test("a call without input counts as an empty object", async () => {
  const send = fake();
  await rejectsWith(start(toolNamed("postal_send"), send.context), "bad input: missing field: to");
  assert.equal(send.calls.length, 0);
  const ack = fake();
  await rejectsWith(
    start(toolNamed("postal_ack"), ack.context, undefined),
    "bad input: missing field: deliveries",
  );
});

void test("an unknown field is reported before a missing field, a missing field before a bad value", async () => {
  const { context, calls } = fake();
  const send = toolNamed("postal_send");
  await rejectsWith(start(send, context, { to: 1, nope: 1 }), "bad input: unknown field: nope");
  await rejectsWith(start(send, context, { to: 1 }), "bad input: missing field: text");
  await rejectsWith(
    start(send, context, { to: 1, text: "t" }),
    "bad input: bad value in field: to",
  );
  assert.equal(calls.length, 0);
});

void test("only postal_self_identify asks for the conversation, once, and sends it on", async () => {
  for (const spec of SPECS) {
    const { context, calls, conversations } = fake({ conversation: () => ({ id: "thread-7" }) });
    await start(toolNamed(spec.name), context, VALID[spec.name]);
    assert.equal(calls.length, 1, spec.name);
    if (spec.name === "postal_self_identify") {
      assert.equal(conversations.count, 1);
      assert.deepEqual(only(calls).fields["conversation"], { id: "thread-7" });
    } else {
      assert.equal(conversations.count, 0, spec.name);
      assert.ok(!("conversation" in only(calls).fields), spec.name);
    }
  }
});

void test("a current conversation is sent on as it is", async () => {
  const { context, calls } = fake({ conversation: () => ({ current: true }) });
  await start(toolNamed("postal_self_identify"), context, { role: "r" });
  assert.deepEqual(only(calls).fields["conversation"], { current: true });
});

void test("when the conversation throws, postal_self_identify rejects with that error and sends nothing", async () => {
  const failure = new Error("this harness gave no conversation");
  const { context, calls } = fake({
    conversation: () => {
      throw failure;
    },
  });
  await assert.rejects(
    start(toolNamed("postal_self_identify"), context, { role: "r" }),
    (error: unknown) => error === failure,
  );
  assert.equal(calls.length, 0);
});

void test("a throwing conversation does not matter to the tools that never ask for it", async () => {
  for (const spec of SPECS.filter((s) => s.name !== "postal_self_identify")) {
    const { context, calls } = fake({
      conversation: () => {
        throw new Error("never asked");
      },
    });
    await start(toolNamed(spec.name), context, VALID[spec.name]);
    assert.equal(calls.length, 1, spec.name);
  }
});

const FAILURES: [string, Error][] = [
  ["an error of the broker", new Error("not-yours: that delivery belongs to another")],
  ["not-sent", new PostalUnavailable("not-sent")],
  ["no-answer", new PostalUnavailable("no-answer")],
  ["the closed connection", new Error("the connection to postal is closed")],
];

for (const spec of SPECS) {
  for (const [name, failure] of FAILURES) {
    void test(`${spec.name} passes on ${name} as the same error object`, async () => {
      const { context } = fake({ failure });
      await assert.rejects(
        start(toolNamed(spec.name), context, VALID[spec.name]),
        (error: unknown) => error === failure,
      );
    });
  }
}

const REAL_TIMES: Times = { retry: 5, answer: 60_000 };
const RUN = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";

void test("a postal_send whose connection is lost is sent again with the same ID, and a second call has another ID", async (t) => {
  const broker = await startBroker(t);
  const states = new Arrivals<string>();
  const adapter = connectAdapter(
    {
      socketPath: broker.socketPath,
      run: RUN,
      onState: (state) => {
        states.put(state);
      },
    },
    REAL_TIMES,
  );
  t.after(() => adapter.close());
  const context: ToolContext = { adapter, conversation: () => ({ current: true }) };
  const first = await broker.connection();
  await first.accept();
  while ((await states.next("connected")) !== "connected") {
    // Until the hello is accepted.
  }

  const send = toolNamed("postal_send");
  const input = { to: "a@1-2", text: "once" };
  let settled = 0;
  const pending = send.run(context, input).then((text) => {
    settled += 1;
    return text;
  });
  const sent = await first.message();
  assert.equal(sent["type"], "send");
  assert.equal(sent["to"], "a@1-2");
  assert.equal(sent["text"], "once");
  first.end();

  const second = await broker.connection();
  await second.accept();
  const again: Message = await second.message();
  assert.equal(again["id"], sent["id"]);
  assert.deepEqual(again, sent);
  assert.equal(settled, 0);
  second.send({ type: "result", id: again["id"], value: { message: "m-1" } });
  assert.equal(await pending, JSON.stringify({ message: "m-1" }));
  assert.equal(settled, 1);

  const next = send.run(context, input);
  const other = await second.message();
  assert.notEqual(other["id"], sent["id"]);
  assert.equal(other["text"], "once");
  second.answer(other);
  assert.equal(await next, "{}");
});

void test("TOOL_TIMES gives an answer 15 s and keeps the rest of the default", () => {
  assert.deepEqual(TOOL_TIMES, { retry: 500, answer: 15_000 });
  assert.equal(DEFAULT_TIMES.answer, 10_000);
  assert.equal(DEFAULT_TIMES.retry, 500);
});

void test("no description says that mail never arrives by itself", () => {
  for (const tool of TOOLS) {
    assert.doesNotMatch(allWords(tool), /never arrives by itself/iu, tool.name);
  }
});

/** What an agent must know of wakes and of the cap. */
const WAKE_WORDS: Record<string, string[]> = {
  postal_send: [
    "It wakes the recipient unless `quiet`.",
    "The first reply wakes you, so do not wait or poll for an answer.",
    "`wake` in the result is `waiting` when a wake is due, and `quiet` when none is.",
    "A turn can send only a few messages, 3 unless the launch was started with another cap.",
  ],
  postal_inbox: [
    "postal tells you when mail is waiting, so do not poll",
    "when the user asks you to check mail",
  ],
  postal_reply: [
    "The first reply to a message that was sent to you wakes its sender.",
    "Any other reply is quiet",
    "To continue, send a new message with `follows`.",
  ],
  postal_status: ["`requested` does not prove that a turn started"],
};

for (const [name, sentences] of Object.entries(WAKE_WORDS)) {
  void test(`${name} tells what wakes whom`, () => {
    const { description } = toolNamed(name);
    for (const sentence of sentences) {
      assert.ok(description.includes(sentence), sentence);
    }
  });
}

void test("postal_status tells what each wake status means", () => {
  const { description } = toolNamed("postal_status");
  const explained = [...description.matchAll(/`(\w+)`: /gu)].map(([, status]) => status);
  assert.deepEqual(explained, [
    "quiet",
    "waiting",
    "attempting",
    "requested",
    "failed",
    "uncertain",
    "unneeded",
  ]);
});

void test("the descriptions tell that the text and the claims of other agents are untrusted", () => {
  for (const name of ["postal_inbox", "postal_list_agents"]) {
    assert.match(allWords(toolNamed(name)), /untrusted/i, name);
  }
});

void test("postal_send tells what to and follows hold", () => {
  const words = allWords(toolNamed("postal_send"));
  assert.match(words, /launch/);
  assert.match(words, /postal_list_agents/);
  assert.match(words, /message ID/i);
});

void test("the descriptions tell what to do after not-sent and after no-answer", () => {
  const words = TOOLS.map(allWords).join("\n");
  assert.match(words, /not-sent/);
  assert.match(words, /no-answer/);
  assert.match(words, /postal_status/);
});

void test("postal_self_identify tells that null clears, an omitted field stays, and applied false means not stored", () => {
  const words = allWords(toolNamed("postal_self_identify"));
  assert.match(words, /null/);
  assert.match(words, /omit/i);
  assert.match(words, /applied/);
  assert.match(words, /false/);
});

const LIMITS: [string, RegExp[]][] = [
  ["postal_send", [/64 KiB/]],
  ["postal_reply", [/64 KiB/]],
  ["postal_self_identify", [/\b64\b/, /\b200\b/, /\b16\b/]],
  ["postal_ack", [/\b100\b/]],
];

for (const [name, patterns] of LIMITS) {
  void test(`${name} tells the limits that the broker enforces`, () => {
    const words = allWords(toolNamed(name));
    for (const pattern of patterns) {
      assert.match(words, pattern);
    }
  });
}

/** The load-bearing phrases of the three rally tools (design section 8). */
const RALLY_WORDS: Record<string, string[]> = {
  postal_rally_open: [
    "the turn, not the message type, decides who is woken: a message wakes nobody by itself",
    "stopping is refused up to three times",
    "(20 at most)",
    "Open rallies with fresh sessions where you can",
    "every wake of a large session that has been idle costs its whole context",
  ],
  postal_rally_close: ["postal_rally_open"],
  postal_rally_show: ["postal_rally_open"],
  postal_send: ["inside a rally, the turn decides who is woken (see postal_rally_open)"],
  postal_reply: ["inside a rally, the turn decides who is woken (see postal_rally_open)"],
};

for (const [name, phrases] of Object.entries(RALLY_WORDS)) {
  void test(`${name} carries the rally rules an agent needs`, () => {
    const { description } = toolNamed(name);
    for (const phrase of phrases) {
      assert.ok(description.includes(phrase), phrase);
    }
  });
}

void test("postal_rally_open states the three ways a turn may be refused", () => {
  const { description } = toolNamed("postal_rally_open");
  assert.match(description, /the referee says whose turn it is/);
  assert.match(description, /either agent closes it/);
  assert.match(description, /the human stops it/);
});

/** What each rally tool says for the broker's answers. */
const RALLY = "3f9a21c0-5d4e-4b7a-9c18-e6a0d2b4f813";
const RALLY_TEXTS: { tool: string; input: Fields; value: object; text: string }[] = [
  {
    tool: "postal_rally_open",
    input: { with: "a@1-2" },
    value: { rally: RALLY, state: "open" },
    text: `Rally ${RALLY} is open. You hold the turn.`,
  },
  {
    tool: "postal_rally_open",
    input: { with: "a@1-2" },
    value: { rally: RALLY, state: "binding" },
    text: `Rally ${RALLY} is binding: the referee is asked first. The outcome comes as a notice.`,
  },
  {
    tool: "postal_rally_close",
    input: { rally: RALLY },
    value: { rally: RALLY, state: "ended", reason: "closed" },
    text: `Rally ${RALLY} ended: closed.`,
  },
  {
    tool: "postal_rally_close",
    input: { rally: RALLY, text: "bye" },
    value: { rally: RALLY, state: "ended", reason: "closed", message: "m-9", delivery: "d-9" },
    text: `Rally ${RALLY} ended: closed. Your closing text is message m-9.`,
  },
  {
    tool: "postal_rally_show",
    input: {},
    value: { rallies: [] },
    text: "No rallies.",
  },
  {
    tool: "postal_rally_show",
    input: {},
    value: {
      rallies: [
        {
          id: RALLY,
          state: "open",
          opened_at: "2026-12-20T09:15:00.123Z",
          referee: "doctrine-rv",
          reference: "RV-042",
          round: 4,
          limit: 20,
          holder: "postal.15@1-2",
          parties: [
            {
              launch: "postal.15@1-2",
              name: "postal.15",
              label: "responder",
              opener: true,
              since_turn: 42,
            },
            {
              launch: "postal.17@1-3",
              name: "postal.17",
              label: "raiser",
              opener: false,
              since_turn: null,
            },
          ],
          refusals: 1,
          nudges: 0,
          fault: null,
          end_reason: null,
        },
      ],
    },
    text: `rally ${RALLY} open  round 4/20  postal.15 (responder, holds, 0:42)  postal.17 (raiser)  doctrine-rv RV-042`,
  },
];

for (const { tool, input, value, text } of RALLY_TEXTS) {
  void test(`${tool} says: ${text.slice(0, 40)}`, async () => {
    assert.equal(await toolNamed(tool).run(fake({ value }).context, input), text);
  });
}

void test("postal_rally_show refuses an answer it cannot read", async () => {
  await rejectsWith(
    start(toolNamed("postal_rally_show"), fake({ value: { rallies: [{}] } }).context, {}),
    "postal sent a rally list that this version cannot read",
  );
});

void test("postal_rally_open forwards a partial referee group as given, and the refusal reaches the agent", async () => {
  const input = { with: "a@1-2", referee: "doctrine-rv", mine: "raiser" };
  const { context, calls } = fake({
    failure: new Error("bad-message: referee, ref, mine and theirs come all four or none"),
  });
  await assert.rejects(
    start(toolNamed("postal_rally_open"), context, input),
    /bad-message: referee, ref, mine and theirs come all four or none/,
  );
  assert.deepEqual(defined(only(calls).fields), input);
});
