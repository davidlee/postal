import assert from "node:assert/strict";
import test from "node:test";

import { readMainEvent } from "./main-session.ts";

const session = "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5f";
const transcript = `/tmp/${session}.jsonl`;
const base = {
  hook_event_name: "SessionStart",
  session_id: session,
  transcript_path: transcript,
  cwd: "/home/user/project",
  source: "startup",
  model: "claude-sonnet",
};

void test("both hook event names give the session id", (): void => {
  assert.deepEqual(readMainEvent(base), { conversation: session, turn: undefined });
  assert.deepEqual(readMainEvent({ ...base, agent_id: null }), {
    conversation: session,
    turn: undefined,
  });
  assert.deepEqual(readMainEvent({ ...base, hook_event_name: "UserPromptSubmit" }), {
    conversation: session,
    turn: undefined,
  });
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
    assert.equal(readMainEvent(event), undefined, JSON.stringify(event));
  }
});

void test("accepts an object without a prototype", (): void => {
  const event = { ...base };
  Object.setPrototypeOf(event, null);
  assert.equal(Object.getPrototypeOf(event), null);
  assert.deepEqual(readMainEvent(event), { conversation: session, turn: undefined });
});

void test("a prompt event gives the prompt_id of Claude and the turn_id of Codex", (): void => {
  const promptId = "0199c201-8f0e-4b7e-9a55-0d5b7c1f2f5e";
  const turnId = "0199c202-8f0e-4b7e-9a55-0d5b7c1f2f5e";
  const common = {
    session_id: session,
    transcript_path: transcript,
    cwd: "/home/user/project",
    hook_event_name: "UserPromptSubmit",
    prompt: "read the mail",
    permission_mode: "default",
  };
  assert.deepEqual(readMainEvent({ ...common, prompt_id: promptId }), {
    conversation: session,
    turn: promptId,
  });
  assert.deepEqual(readMainEvent({ ...common, turn_id: turnId }), {
    conversation: session,
    turn: turnId,
  });
});

void test("a bad turn id gives no turn and keeps the conversation", (): void => {
  const common = {
    session_id: session,
    transcript_path: transcript,
    cwd: "/home/user/project",
    hook_event_name: "UserPromptSubmit",
    prompt: "read the mail",
    permission_mode: "default",
  };
  const badIds: unknown[] = [undefined, null, 42, "", "x".repeat(201), "a\nb"];
  assert.deepEqual(readMainEvent(common), { conversation: session, turn: undefined });
  for (const value of badIds) {
    for (const key of ["prompt_id", "turn_id"]) {
      const event = { ...common, [key]: value };
      assert.deepEqual(
        readMainEvent(event),
        { conversation: session, turn: undefined },
        JSON.stringify(event),
      );
    }
  }
});

void test("SessionStart has no turn, even with a prompt_id or a turn_id", (): void => {
  const start = {
    session_id: session,
    transcript_path: transcript,
    cwd: "/home/user/project",
    hook_event_name: "SessionStart",
    source: "startup",
    model: "claude-sonnet",
  };
  const extras: Record<string, unknown>[] = [
    {},
    { prompt_id: "prompt-1" },
    { turn_id: "turn-1" },
    { prompt_id: "prompt-1", turn_id: "turn-1" },
  ];
  for (const extra of extras) {
    assert.deepEqual(readMainEvent({ ...start, ...extra }), {
      conversation: session,
      turn: undefined,
    });
  }
});

void test("a sub-agent's, a review's and a background thread's prompt report nothing", (): void => {
  const otherSession = "0199c1f2-4a5b-7c6d-8e9f-0a1b2c3d4e5e";
  const common = {
    session_id: session,
    transcript_path: transcript,
    cwd: "/home/user/project",
    hook_event_name: "UserPromptSubmit",
    prompt: "read the mail",
    permission_mode: "default",
  };
  const events = [
    { ...common, agent_id: "codex-2", prompt_id: "prompt-1" },
    { ...common, transcript_path: `/tmp/${otherSession}.jsonl`, turn_id: "turn-1" },
    { ...common, transcript_path: null, turn_id: "turn-2" },
  ];
  for (const event of events) {
    assert.equal(readMainEvent(event), undefined, JSON.stringify(event));
  }
});
