import assert from "node:assert/strict";
import test from "node:test";

import type { SendRequest } from "./connection.ts";
import { stopAttempt } from "./stop-attempt.ts";

const WORDS = "postal: you hold the turn";
const TIMING = { interval: 5, deadline: 400 };

/** A request function that gives the answers in turn (the last one again and again) and keeps what it was asked. */
function answering(...answers: (object | Error)[]): {
  request: SendRequest;
  asked: { attempt: string; limit?: number }[];
} {
  const asked: { attempt: string; limit?: number }[] = [];
  const request: SendRequest = (_type, fields, limit) => {
    assert.ok("attempt" in fields);
    asked.push({ attempt: fields.attempt, ...(limit === undefined ? {} : { limit }) });
    const answer = answers[Math.min(asked.length, answers.length) - 1] ?? {};
    return answer instanceof Error ? Promise.reject(answer) : Promise.resolve(answer);
  };
  return { request, asked };
}

const PENDING = { hold: false, pending: true };
const HOLD = { hold: true, pending: false, words: WORDS };

void test("stop attempt: words on a hold, after pending answers, under one attempt ID", async () => {
  const { request, asked } = answering(PENDING, PENDING, HOLD);
  assert.equal(await stopAttempt(request, TIMING), WORDS);
  assert.equal(asked.length, 3);
  assert.equal(new Set(asked.map(({ attempt }) => attempt)).size, 1);
});

void test("stop attempt: expired gives a new attempt ID within the same deadline", async () => {
  const { request, asked } = answering({ expired: true }, HOLD);
  assert.equal(await stopAttempt(request, TIMING), WORDS);
  assert.equal(new Set(asked.map(({ attempt }) => attempt)).size, 2);
});

void test("stop attempt: words ride an answer to a non-holder, and are not used (hold false)", async () => {
  const { request } = answering({ hold: false, pending: false, words: WORDS });
  assert.equal(await stopAttempt(request, TIMING), undefined);
});

void test("stop attempt: allows on a broken answer, a failed request and the deadline", async () => {
  for (const answer of [
    {},
    { code: "old-run" },
    { hold: true, pending: false },
    new Error("down"),
  ]) {
    assert.equal(
      await stopAttempt(answering(answer).request, TIMING),
      undefined,
      JSON.stringify(answer),
    );
  }
  const { request, asked } = answering(PENDING);
  assert.equal(await stopAttempt(request, { interval: 5, deadline: 60 }), undefined);
  assert.ok(asked.length > 2, String(asked.length));
});

void test("stop attempt: each request is limited by what remains of the deadline", async () => {
  const { request, asked } = answering(PENDING, PENDING, HOLD);
  await stopAttempt(request, TIMING);
  const limits = asked.map(({ limit }) => limit ?? Infinity);
  assert.ok(limits.every((limit) => limit <= TIMING.deadline));
  assert.ok(limits[2] !== undefined && limits[0] !== undefined && limits[2] < limits[0]);
});
