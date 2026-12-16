import assert from "node:assert/strict";
import test from "node:test";

import { mainConversation } from "./main-session.ts";

const session = "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f";
const transcript = `/tmp/${session}.jsonl`;
const base = {
  hook_event_name: "SessionStart",
  session_id: session,
  transcript_path: transcript,
};

void test("both hook event names give the session id", (): void => {
  assert.equal(mainConversation(base), session);
  assert.equal(mainConversation({ ...base, agent_id: null }), session);
  assert.equal(mainConversation({ ...base, hook_event_name: "UserPromptSubmit" }), session);
});

void test("rejects every event that is not the main session's", (): void => {
  const cases: unknown[] = [
    { ...base, hook_event_name: "Stop" },
    { ...base, hook_event_name: "sessionstart" },
    { ...base, hook_event_name: 1 },
    { ...base, agent_id: "a1" },
    { ...base, agent_id: "" },
    { ...base, agent_id: 0 },
    { ...base, session_id: "" },
    { ...base, session_id: 42 },
    { ...base, transcript_path: "/tmp/other.jsonl" },
    { ...base, transcript_path: 42 },
    { ...base, transcript_path: null },
    { session_id: session, transcript_path: transcript },
    { hook_event_name: "SessionStart", transcript_path: transcript },
    { hook_event_name: "SessionStart", session_id: session },
    null,
    undefined,
    "text",
    7,
    [],
    {},
  ];
  for (const event of cases) {
    assert.equal(mainConversation(event), undefined, JSON.stringify(event));
  }
});

void test("accepts an object without a prototype", (): void => {
  const event = { ...base };
  Object.setPrototypeOf(event, null);
  assert.equal(Object.getPrototypeOf(event), null);
  assert.equal(mainConversation(event), session);
});
