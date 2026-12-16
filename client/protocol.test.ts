import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

import {
  adapterHello,
  conversationReport,
  hookHello,
  isConversation,
  messageLine,
  readMessage,
  unknownTypeAnswer,
  type Request,
  type UnknownRequest,
} from "./protocol.ts";

const helloId = "0d5c2f1a-6b3e-4d7c-9e8f-1a2b3c4d5e6f";
const run = "5f0c6a52-8f0e-4b7e-9a55-0d5b7c1f2f5e";
const reportId = "91be4d2c-7a8f-4e5b-b1c0-d9e8f7a6b5c4";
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

function kind(name: string): Example[] {
  const directory = join(import.meta.dirname, "../protocol/examples", name);
  const files = readdirSync(directory);
  assert.ok(files.length > 0, `${name} is empty`);
  return files.map((file): Example => {
    assert.ok(file.endsWith(".json"), `${name}/${file} is not a .json file`);
    const text = readFileSync(join(directory, file), "utf8");
    return { name: file.slice(0, -".json".length), text };
  });
}

function parse(text: string): unknown {
  const value: unknown = JSON.parse(text);
  return value;
}

function report(conversation: string): object {
  return { type: "report-conversation", id: reportId, conversation };
}

const builders: Record<string, () => Request> = {
  "hello-adapter-never-woken": () => adapterHello(adapter),
  "hello-adapter-woken-any-time": () => adapterHello({ ...adapter, wake: "any" }),
  "hello-adapter-woken-in-a-conversation": () => adapterHello({ ...adapter, wake: "conversation" }),
  "hello-hook": () => hookHello({ id: helloId, run }),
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

void test("ignores unknown fields and codes in answers", (): void => {
  const result = { type: "result", id: helloId, value: { a: 1 }, extra: true };
  const knownResult = { type: "result", id: helloId, value: { a: 1 } };
  assert.deepEqual(readMessage(JSON.stringify(result)), knownResult);
  const error = { type: "error", id: null, code: "x", message: "m" };
  const extra = { ...error, extra: true };
  assert.deepEqual(readMessage(JSON.stringify(extra)), error);
});

void test("answers an unknown broker request by its type", (): void => {
  const unknown = { type: "unknown", id: helloId, name: "send" };
  const valid = { type: "send", id: helloId };
  assert.deepEqual(readMessage(JSON.stringify(valid)), unknown);
  const bad = { type: "send", id: "1" };
  assert.deepEqual(readMessage(JSON.stringify(bad)), { ...unknown, id: null });
  const none = { type: "send" };
  assert.deepEqual(readMessage(JSON.stringify(none)), { ...unknown, id: null });
  const request: UnknownRequest = { type: "unknown", id: helloId, name: "send" };
  const answer = {
    type: "error",
    id: helloId,
    code: "unknown-type",
    message: "unknown type: send",
  };
  assert.deepEqual(unknownTypeAnswer(request), answer);
  assert.deepEqual(unknownTypeAnswer({ ...request, id: null }), {
    ...answer,
    id: null,
  });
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
