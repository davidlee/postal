/** The stop attempt of a harness's end-of-turn hook (design §7), the one that Claude's and Codex's hook and pi's extension run. */
import { randomUUID } from "node:crypto";
import { setTimeout as sleep } from "node:timers/promises";
import type { SendRequest } from "./connection.ts";
import { readStopCheck } from "./protocol.ts";

/** In milliseconds: how often a pending attempt is asked again, and when the attempt gives up and lets the harness stop. */
export interface StopTiming {
  interval: number;
  deadline: number;
}

/**
 * Asks `stop-check` under one attempt ID, every `interval` while the answer is pending, until `deadline` has passed
 * since the call; each request is limited by what remains of it. An expired attempt goes on under a new ID. Gives the
 * broker's words if the agent holds the turn and must not stop, and undefined, to let it stop, for anything else: a
 * request that fails, an answer that breaks the protocol, an answer for one that does not hold, the deadline.
 */
export async function stopAttempt(
  request: SendRequest,
  { interval, deadline }: StopTiming,
): Promise<string | undefined> {
  const end = performance.now() + deadline;
  let attempt = randomUUID();
  try {
    for (let left = deadline; left > 0; left = end - performance.now()) {
      const answer = readStopCheck(await request("stop-check", { attempt }, left));
      if (answer === undefined) {
        return undefined;
      }
      if (answer.expired) {
        attempt = randomUUID();
      } else if (answer.pending) {
        await sleep(Math.min(interval, Math.max(end - performance.now(), 0)));
      } else {
        return answer.hold ? answer.words : undefined;
      }
    }
  } catch {
    // A broker that does not answer lets the agent stop.
  }
  return undefined;
}
