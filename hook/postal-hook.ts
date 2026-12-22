/**
 * The hook that Claude and Codex run on `SessionStart`, `UserPromptSubmit`, `Stop` and `Interrupt`: it reports the main
 * session's conversation, and at a prompt also the turn. If mail waits then, it tells the agent so. At a `Stop` it runs
 * the stop attempt, and blocks the stop with the broker's words if the agent holds the turn of a rally; at an `Interrupt`
 * it reports the interrupted turn. The harness waits for it, so it ends within the limit of its event, whatever its input
 * and the broker do. It always exits 0. The harnesses give a hook's output to the agent, so it prints the notice or the
 * block and nothing else.
 */
import { text } from "node:stream/consumers";
import type { SendRequest } from "../client/connection.ts";
import { readMainEvent } from "../client/main-session.ts";
import { notice } from "../client/notice-text.ts";
import { readPendingMail } from "../client/protocol.ts";
import {
  DEFAULT_LIMIT,
  onShortConnection,
  reportConversation,
  type Place,
} from "../client/report.ts";
import { stopAttempt } from "../client/stop-attempt.ts";

/**
 * In milliseconds, a `Stop` hook's own limit, inside the harness's 5 s; the attempt polls inside it, so that its last
 * answer can still be printed.
 */
const STOP_LIMIT = 4000;
const STOP_TIMING = { interval: 250, deadline: 3000 };

/** Resolves once the text is written, and fails if nobody reads it. */
function print(output: string): Promise<void> {
  return new Promise((resolve, reject) => {
    process.stdout.on("error", reject);
    process.stdout.write(output, (error) => {
      if (!(error instanceof Error)) {
        resolve();
      }
    });
  });
}

/** Tells the agent of the mail that waits. The broker counts that mail as seen, so it hears of it only after the agent. */
async function startTurn(request: SendRequest, conversation: string, turn: string): Promise<void> {
  const mail = readPendingMail(await request("report-turn", { conversation, turn }));
  // A busy process can get to the answer before the timer that ends it, but too late.
  if (mail === undefined || performance.now() >= DEFAULT_LIMIT) {
    return;
  }
  const hookSpecificOutput = {
    hookEventName: "UserPromptSubmit",
    additionalContext: notice(mail.count),
  };
  await print(JSON.stringify({ hookSpecificOutput }));
  await request("report-notice", { deliveries: mail.deliveries });
}

/** Blocks the harness's stop with the broker's words, if the agent holds the turn of a rally. */
async function guardStop(place: Place): Promise<void> {
  const reason = await onShortConnection(
    place,
    (request) => stopAttempt(request, STOP_TIMING),
    STOP_LIMIT,
  );
  if (reason !== undefined && performance.now() < STOP_LIMIT) {
    await print(JSON.stringify({ decision: "block", reason }));
  }
}

async function report(): Promise<void> {
  const event = readMainEvent(JSON.parse(await text(process.stdin)));
  if (event === undefined) {
    return;
  }
  const { conversation, turn, kind } = event;
  const place = { socketPath: process.env["POSTAL_SOCKET"], run: process.env["POSTAL_RUN"] };
  if (kind === "Stop") {
    clearTimeout(timer);
    timer = setTimeout(exit, STOP_LIMIT - performance.now());
    await guardStop(place);
  } else if (kind === "Interrupt") {
    if (turn !== undefined) {
      await onShortConnection(place, (request) => request("report-interrupt", { turn }));
    }
  } else if (turn === undefined) {
    await reportConversation({ ...place, conversation });
  } else {
    await onShortConnection(place, (request) => startTurn(request, conversation, turn));
  }
}

const exit = (): never => process.exit(0); // Also with an input that is still open.
let timer = setTimeout(exit, DEFAULT_LIMIT - performance.now()); // Since the start of the process; a `Stop` replaces it.
report().then(exit, exit);
