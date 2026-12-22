import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

import {
  ackRequest,
  adapterHello,
  adminHello,
  capRequest,
  conversationReport,
  hookHello,
  humanHello,
  inboxRequest,
  isConversation,
  isJsonObject,
  listAgentsRequest,
  messageLine,
  noticeReport,
  queuesRequest,
  readMessage,
  readPendingMail,
  replyRequest,
  selfIdentifyRequest,
  sendRequest,
  statusRequest,
  tailRequest,
  threadRequest,
  turnReport,
  unknownTypeAnswer,
  wakeResult,
  type EventMessage,
  type Answer,
  type ClaimedConversation,
  type PendingMail,
  type Request,
  type UnknownRequest,
} from "./protocol.ts";

const helloId = "0d5c2f1a-6b3e-4d7c-9e8f-1a2b3c4d5e6f";
const run = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";
const reportId = "91be4d2c-7a8f-4e5b-b1c0-d9e8f7a6b5c4";
const wakeId = "6b1f3a92-0c5d-4e7a-8b26-f4d1c9e07a53";
const turn = "0199c201-3d4e-7f50-9a6b-1c2d3e4f5a6b";
const adapter = {
  id: helloId,
  run,
  instance: "77aa1c3e-5d0b-4c1f-8a2e-3b9d6f7e8c90",
  started: 1797296391250,
};

interface Example {
  name: string;
  text: string;
}

function readExamples(directory: string, label: string): Example[] {
  const examples: Example[] = [];
  for (const entry of readdirSync(directory, { withFileTypes: true })) {
    const path = join(directory, entry.name);
    const shown = `${label}/${entry.name}`;
    if (entry.isDirectory()) {
      examples.push(...readExamples(path, shown));
    } else {
      assert.ok(entry.name.endsWith(".json"), `${shown} is not a .json file`);
      const text = readFileSync(path, "utf8");
      examples.push({ name: entry.name.slice(0, -".json".length), text });
    }
  }
  return examples;
}

function kind(name: string): Example[] {
  const directory = join(import.meta.dirname, "../protocol/examples", name);
  const files = readExamples(directory, name);
  assert.ok(files.length > 0, `${name} is empty`);
  return files;
}

const mailId = "3c9e7a10-52d4-4b8f-a1e6-7d2f0c4b8a95";
const delivery = "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47";
const otherDelivery = "0e5f3a9c-41d2-4c7b-b8a6-92d1e4f70c35";
const message = "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02";
const peer = "worker@1707900-1797296400";
const claimed: ClaimedConversation = { id: "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f" };
const current: ClaimedConversation = { current: true };
const emoji = "\u{1F600}";
const awkwardText =
  'Hello,\nthe build is "green":\ttake a look\u001b[0m. Caf\u00e9 \u20ac \u{1F600}';

/** The count UUIDs that the examples of long lists use. */
function uuids(count: number): string[] {
  return Array.from({ length: count }, (_, index): string => {
    const hex = (index + 1).toString(16);
    return `${hex.padStart(8, "0")}-0000-4000-8000-${hex.padStart(12, "0")}`;
  });
}

function parse(text: string): unknown {
  const value: unknown = JSON.parse(text);
  return value;
}

function report(conversation: string): object {
  return { type: "report-conversation", id: reportId, conversation };
}

const builders: Record<string, () => Request | Answer> = {
  "hello-adapter-never-woken": () => adapterHello(adapter),
  "hello-adapter-woken-any-time": () => adapterHello({ ...adapter, wake: "any" }),
  "hello-adapter-woken-in-a-conversation": () => adapterHello({ ...adapter, wake: "conversation" }),
  "hello-hook": () => hookHello({ id: helloId, run }),
  "hello-human": () => humanHello({ id: helloId }),
  "hello-admin": () => adminHello({ id: helloId }),
  "report-conversation-of-200-astral-characters": () =>
    conversationReport({ id: reportId, conversation: "😀".repeat(200) }),
  "report-conversation-of-one-character": () =>
    conversationReport({ id: reportId, conversation: "x" }),
  "report-conversation-with-quotes-and-accents": () =>
    conversationReport({ id: reportId, conversation: 'say "é\\€"' }),
  "report-conversation": () =>
    conversationReport({
      id: reportId,
      conversation: "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f",
    }),
  "list-agents": () => listAgentsRequest({ id: mailId }),
  "list-agents-all": () => listAgentsRequest({ id: mailId, all: true }),
  "list-agents-not-all": () => listAgentsRequest({ id: mailId, all: false }),
  "list-agents-retired": () => listAgentsRequest({ id: mailId, retired: true }),
  "queues-empty": () => queuesRequest({ id: mailId }),
  queues: () =>
    queuesRequest({ id: mailId, name: "postal.14", project: "postal", stranded: false }),
  thread: () => threadRequest({ id: mailId, address: "postal.14", limit: 50 }),
  "thread-of-human-full-limit-500": () =>
    threadRequest({ id: mailId, address: "human", limit: 500, full: true }),
  tail: () => tailRequest({ id: mailId, history: 20, full: false }),
  "tail-history-500": () => tailRequest({ id: mailId, history: 500 }),
  "cap-show": () => capRequest({ id: mailId, launch: "postal.14" }),
  "cap-set-10": () => capRequest({ id: mailId, launch: "postal.14", set: 10 }),
  "cap-set-1000": () => capRequest({ id: mailId, launch: "postal.14", set: 1000 }),
  "cap-clear": () => capRequest({ id: mailId, launch: "postal.14", set: null }),
  "self-identify-current-conversation": () =>
    selfIdentifyRequest({ id: mailId, conversation: current }),
  "self-identify-conversation-id": () => selfIdentifyRequest({ id: mailId, conversation: claimed }),
  "self-identify-conversation-id-of-200-characters": () =>
    selfIdentifyRequest({ id: mailId, conversation: { id: "x".repeat(200) } }),
  "self-identify-with-all-fields": () =>
    selfIdentifyRequest({
      id: mailId,
      conversation: claimed,
      role: "reviewer",
      summary: "Reviewing the mailbox slice",
      refs: ["SL-005", "PHASE-03"],
    }),
  "self-identify-with-role-only": () =>
    selfIdentifyRequest({ id: mailId, conversation: claimed, role: "reviewer" }),
  "self-identify-with-summary-only": () =>
    selfIdentifyRequest({
      id: mailId,
      conversation: claimed,
      summary: "Reviewing the mailbox slice",
    }),
  "self-identify-with-refs-only": () =>
    selfIdentifyRequest({ id: mailId, conversation: claimed, refs: ["SL-005"] }),
  "self-identify-with-null-role": () =>
    selfIdentifyRequest({ id: mailId, conversation: claimed, role: null }),
  "self-identify-with-null-summary": () =>
    selfIdentifyRequest({ id: mailId, conversation: claimed, summary: null }),
  "self-identify-with-null-refs": () =>
    selfIdentifyRequest({ id: mailId, conversation: claimed, refs: null }),
  "self-identify-with-all-null": () =>
    selfIdentifyRequest({
      id: mailId,
      conversation: current,
      role: null,
      summary: null,
      refs: null,
    }),
  "self-identify-with-empty-refs": () =>
    selfIdentifyRequest({ id: mailId, conversation: claimed, refs: [] }),
  "self-identify-with-empty-strings": () =>
    selfIdentifyRequest({
      id: mailId,
      conversation: claimed,
      role: "",
      summary: "",
      refs: [""],
    }),
  "self-identify-role-of-64-astral-characters": () =>
    selfIdentifyRequest({ id: mailId, conversation: claimed, role: emoji.repeat(64) }),
  "self-identify-summary-of-200-astral-characters": () =>
    selfIdentifyRequest({ id: mailId, conversation: claimed, summary: emoji.repeat(200) }),
  "self-identify-16-refs-of-200-astral-characters": () =>
    selfIdentifyRequest({
      id: mailId,
      conversation: claimed,
      refs: Array.from({ length: 16 }, (): string => emoji.repeat(200)),
    }),
  "self-identify-with-quotes-and-accents": () =>
    selfIdentifyRequest({
      id: mailId,
      conversation: claimed,
      role: 'say "é\\€"',
      summary: "café üñî",
      refs: ['a "b"', emoji],
    }),
  "send-to-launch": () => sendRequest({ id: mailId, to: peer, text: "Please review SL-005." }),
  "send-to-human": () => sendRequest({ id: mailId, to: "human", text: "Done." }),
  "send-to-a-name": () => sendRequest({ id: mailId, to: "worker", text: "Please review SL-005." }),
  "send-quiet": () => sendRequest({ id: mailId, to: peer, text: "No reply needed.", quiet: true }),
  "send-not-quiet": () =>
    sendRequest({ id: mailId, to: peer, text: "Please answer.", quiet: false }),
  "send-following-a-message": () =>
    sendRequest({ id: mailId, to: peer, text: "Following up.", follows: message }),
  "send-with-all-fields": () =>
    sendRequest({
      id: mailId,
      to: peer,
      text: "Following up quietly.",
      quiet: true,
      follows: message,
    }),
  "send-text-of-one-character": () => sendRequest({ id: mailId, to: peer, text: "x" }),
  "send-text-of-65536-bytes": () => sendRequest({ id: mailId, to: peer, text: "a".repeat(65536) }),
  "send-text-of-65536-bytes-in-two-byte-characters": () =>
    sendRequest({ id: mailId, to: peer, text: "é".repeat(32768) }),
  "send-text-with-newline-tab-escape-quotes-accents-and-emoji": () =>
    sendRequest({ id: mailId, to: peer, text: awkwardText }),
  reply: () => replyRequest({ id: mailId, delivery, text: "Thanks, merged." }),
  "reply-to-a-prefix": () =>
    replyRequest({ id: mailId, delivery: "b7a1f0e2", text: "Thanks, merged." }),
  "reply-text-of-65536-bytes": () =>
    replyRequest({ id: mailId, delivery, text: "a".repeat(65536) }),
  "reply-text-with-newline-tab-escape-quotes-accents-and-emoji": () =>
    replyRequest({ id: mailId, delivery, text: awkwardText }),
  inbox: () => inboxRequest({ id: mailId }),
  "ack-one-delivery": () => ackRequest({ id: mailId, deliveries: [delivery] }),
  "ack-two-deliveries": () => ackRequest({ id: mailId, deliveries: [delivery, otherDelivery] }),
  "ack-no-deliveries": () => ackRequest({ id: mailId, deliveries: [] }),
  "ack-a-delivery-twice": () => ackRequest({ id: mailId, deliveries: [delivery, delivery] }),
  "ack-prefixes": () => ackRequest({ id: mailId, deliveries: ["b7a1f0e2", "0e5f3a9c-41d2"] }),
  "ack-100-deliveries": () => ackRequest({ id: mailId, deliveries: uuids(100) }),
  status: () => statusRequest({ id: mailId, message }),
  "status-of-a-prefix": () => statusRequest({ id: mailId, message: "e2d94c18" }),
  "report-turn": () => turnReport({ id: reportId, conversation: claimed.id, turn }),
  "report-turn-of-one-character": () =>
    turnReport({ id: reportId, conversation: claimed.id, turn: "x" }),
  "report-turn-of-200-astral-characters": () =>
    turnReport({ id: reportId, conversation: claimed.id, turn: emoji.repeat(200) }),
  "report-turn-with-quotes-and-accents": () =>
    turnReport({ id: reportId, conversation: claimed.id, turn: 'say "é\\€"' }),
  "report-notice": () => noticeReport({ id: reportId, deliveries: [delivery, otherDelivery] }),
  "report-notice-of-none": () => noticeReport({ id: reportId, deliveries: [] }),
  "report-notice-of-100-deliveries": () => noticeReport({ id: reportId, deliveries: uuids(100) }),
  "wake-result-requested": () => wakeResult(wakeId, { outcome: "requested" }),
  "wake-result-no-effect": () =>
    wakeResult(wakeId, {
      outcome: "no-effect",
      reason: "codex queue exited with 1: no such thread",
    }),
  "wake-result-uncertain": () =>
    wakeResult(wakeId, { outcome: "uncertain", reason: "no result from codex queue in 25 s" }),
  "wake-result-with-reason-of-200-astral-characters": () =>
    wakeResult(wakeId, { outcome: "no-effect", reason: emoji.repeat(200) }),
  "wake-result-with-reason-with-quotes-and-accents": () =>
    wakeResult(wakeId, { outcome: "no-effect", reason: 'say "é\\€"' }),
  "error-in-answer-to-a-wake": () =>
    unknownTypeAnswer({ type: "unknown", id: wakeId, name: "wake" }),
};

void test("produces every valid request", (): void => {
  const files = kind("valid-requests");
  const names = files.map((file): string => file.name).sort();
  assert.deepEqual(Object.keys(builders).sort(), names);
  for (const file of files) {
    const build = builders[file.name];
    assert.ok(build !== undefined, `missing builder for ${file.name}`);
    assert.deepEqual(parse(messageLine(build())), parse(file.text));
  }
});

void test("accepts every valid answer", (): void => {
  for (const file of kind("valid-answers")) {
    assert.deepEqual(readMessage(file.text), parse(file.text), file.name);
  }
});

void test("rejects every invalid answer", (): void => {
  for (const file of kind("invalid-answers")) {
    assert.equal(readMessage(file.text), undefined, file.name);
  }
});

void test("rejects an id in upper case, and a value that is no object", (): void => {
  for (const message of [
    { type: "result", id: helloId.toUpperCase(), value: {} },
    { type: "error", id: helloId.toUpperCase(), code: "x", message: "m" },
    { type: "result", id: helloId, value: [] },
    { type: "result", id: helloId, value: null },
  ]) {
    const text = JSON.stringify(message);
    assert.equal(readMessage(text), undefined, text);
  }
});

void test("reads an event with its name and time and all its fields", (): void => {
  const event = parse(
    kind("valid-answers").find((file) => file.name === "event-message")?.text ?? "{}",
  );
  const read = readMessage(JSON.stringify(event));
  assert.equal(read?.type, "event");
  const message: EventMessage = read;
  assert.deepEqual(message, event);
  assert.equal(message.event, "message");
  assert.equal(message.at, "2026-12-22T10:15:02.123Z");
  assert.equal(message["text"], "Sections 1-3 reviewed at rev 28.");
  for (const bad of [
    { type: "event", at: message.at },
    { type: "event", event: "message" },
    { type: "event", event: 1, at: message.at },
    { type: "event", event: "message", at: null },
  ]) {
    assert.equal(readMessage(JSON.stringify(bad)), undefined, JSON.stringify(bad));
  }
});

void test("reads pending mail from a turn report, and nothing else", (): void => {
  const cases: [unknown, PendingMail | undefined][] = [
    [
      { pending: 3, deliveries: ["a", "b"] },
      { count: 3, deliveries: ["a", "b"] },
    ],
    [
      { pending: 250, deliveries: ["a", "b"] },
      { count: 250, deliveries: ["a", "b"] },
    ],
    [{ pending: 0, deliveries: [] }, undefined],
    [{ deliveries: [] }, undefined],
    [{ pending: "3", deliveries: [] }, undefined],
    [{ pending: -1, deliveries: [] }, undefined],
    [{ pending: 1.5, deliveries: [] }, undefined],
    [{ pending: 3 }, undefined],
    [{ pending: 3, deliveries: null }, undefined],
    [{ pending: 3, deliveries: "a" }, undefined],
    [{ pending: 3, deliveries: {} }, undefined],
    [{ pending: 3, deliveries: [1] }, undefined],
    [{ pending: 3, deliveries: ["a", null] }, undefined],
    [null, undefined],
    [[], undefined],
    [undefined, undefined],
  ];
  for (const [value, expected] of cases) {
    assert.deepEqual(readPendingMail(value), expected, JSON.stringify(value));
  }
});

void test("ignores unknown fields and codes in answers", (): void => {
  const result = { type: "result", id: helloId, value: { a: 1 }, extra: true };
  const knownResult = { type: "result", id: helloId, value: { a: 1 } };
  assert.deepEqual(readMessage(JSON.stringify(result)), knownResult);
  const error = { type: "error", id: null, code: "x", message: "m" };
  const extra = { ...error, extra: true };
  assert.deepEqual(readMessage(JSON.stringify(extra)), error);
});

void test("answers an unknown broker request by its type", (): void => {
  const unknown = { type: "unknown", id: helloId, name: "no-such-type" };
  const valid = { type: "no-such-type", id: helloId };
  assert.deepEqual(readMessage(JSON.stringify(valid)), unknown);
  const bad = { type: "no-such-type", id: "1" };
  assert.deepEqual(readMessage(JSON.stringify(bad)), { ...unknown, id: null });
  const none = { type: "no-such-type" };
  assert.deepEqual(readMessage(JSON.stringify(none)), { ...unknown, id: null });
  const request: UnknownRequest = { type: "unknown", id: helloId, name: "no-such-type" };
  const answer = {
    type: "error",
    id: helloId,
    code: "unknown-type",
    message: "unknown type: no-such-type",
  };
  assert.deepEqual(unknownTypeAnswer(request), answer);
  assert.deepEqual(unknownTypeAnswer({ ...request, id: null }), {
    ...answer,
    id: null,
  });
});

void test("reads a wake with a conversation, or without one, and leaves out what it does not know", (): void => {
  const conversation = claimed.id;
  const wake = { type: "wake", id: wakeId, conversation };
  assert.deepEqual(readMessage(JSON.stringify(wake)), wake);
  assert.deepEqual(readMessage(JSON.stringify({ ...wake, extra: true })), wake);
  const bare = { type: "wake", id: wakeId };
  assert.deepEqual(readMessage(JSON.stringify(bare)), bare);
  assert.deepEqual(readMessage(JSON.stringify({ ...bare, extra: true })), bare);
  const read = readMessage(JSON.stringify(bare));
  assert.ok(read !== undefined && !("conversation" in read), "no key conversation");
  const long = { ...wake, conversation: emoji.repeat(200) };
  assert.deepEqual(readMessage(JSON.stringify(long)), long);
});

void test("leaves a malformed wake unknown, so that it is answered unknown-type", (): void => {
  const unknown = { type: "unknown", id: wakeId, name: "wake" };
  const conversations = [
    "",
    "x".repeat(201),
    emoji.repeat(201),
    "a\nb",
    "a\u0085b",
    "a\u0000b",
    1,
    true,
    null,
    [],
    {},
  ];
  for (const conversation of conversations) {
    const text = JSON.stringify({ type: "wake", id: wakeId, conversation });
    assert.deepEqual(readMessage(text), unknown, text);
  }
  const nobody = { ...unknown, id: null };
  for (const id of [undefined, null, 1, "1", wakeId.toUpperCase()]) {
    const text: string = JSON.stringify({ type: "wake", id, conversation: claimed.id });
    assert.deepEqual(readMessage(text), nobody, text);
  }
});

function conversationLine(text: string): string {
  return messageLine(conversationReport({ id: reportId, conversation: text }));
}

void test("replaces half surrogates and ends with exactly one newline", (): void => {
  for (const half of ["\uD83D", "\uDE00", "\uDE00\uD83D"]) {
    const line = conversationLine(half);
    assert.deepEqual(parse(line), report("\uFFFD".repeat(half.length)));
    assert.equal(line.split("\n").length, 2);
    assert.ok(line.endsWith("\n"));
  }
  const whole = conversationLine("\uD83D\uDE00");
  assert.deepEqual(parse(whole), report("\uD83D\uDE00"));
  const newline = conversationLine("a\nb");
  assert.deepEqual(parse(newline), report("a\nb"));
  assert.equal(newline.split("\n").length, 2);
});

void test("allows 1 to 200 code points that are not control characters", (): void => {
  const cases: [string, boolean][] = [
    ["x".repeat(200), true],
    ["😀".repeat(200), true],
    ["x".repeat(201), false],
    ["😀".repeat(201), false],
    ["", false],
    ["\n", false],
    ["\u0000", false],
    ["\u007F", false],
    ["\u0085", false],
  ];
  for (const [text, expected] of cases) {
    assert.equal(isConversation(text), expected, JSON.stringify(text));
  }
});

void test("sends a null and leaves out an undefined optional field", (): void => {
  const sent = (request: Request): Record<string, unknown> => {
    const fields = parse(messageLine(request));
    assert.ok(isJsonObject(fields));
    return fields;
  };
  const identify = { id: mailId, conversation: claimed };
  const left = sent(
    selfIdentifyRequest({ ...identify, role: undefined, summary: undefined, refs: undefined }),
  );
  assert.deepEqual(Object.keys(left), ["type", "id", "conversation"]);
  const cleared = sent(selfIdentifyRequest({ ...identify, role: null, summary: null, refs: null }));
  assert.deepEqual(cleared, { ...left, role: null, summary: null, refs: null });
  const bare = sent(sendRequest({ id: mailId, to: peer, text: "x" }));
  const undef = sent(
    sendRequest({ id: mailId, to: peer, text: "x", quiet: undefined, follows: undefined }),
  );
  assert.deepEqual(undef, bare);
  assert.deepEqual(Object.keys(bare), ["type", "id", "to", "text"]);
  assert.deepEqual(Object.keys(sent(listAgentsRequest({ id: mailId, all: undefined }))), [
    "type",
    "id",
  ]);
});

void test("builds no valid request that an example of invalid-requests holds", (): void => {
  const valid = Object.values(builders).map((build): unknown => parse(messageLine(build())));
  for (const code of ["bad-message", "field-too-long"]) {
    const files = kind(`invalid-requests/${code}`);
    for (const file of files) {
      const refused = parse(file.text);
      assert.ok(
        !valid.some((request): boolean => JSON.stringify(request) === JSON.stringify(refused)),
        `${code}/${file.name} is a valid request`,
      );
    }
  }
});
