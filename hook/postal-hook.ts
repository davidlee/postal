/**
 * The hook that Claude and Codex run on `SessionStart` and `UserPromptSubmit`: it reports the main session's conversation,
 * and at a prompt also the turn. If mail waits then, it tells the agent so. The harness waits for it, so it ends within the
 * limit, whatever its input and the broker do. It always exits 0. The harnesses give a hook's output to the agent, so it
 * prints that notice and nothing else.
 */
import { text } from "node:stream/consumers";
import type { SendRequest } from "../client/connection.ts";
import { readMainEvent } from "../client/main-session.ts";
import { notice } from "../client/notice-text.ts";
import { readPendingMail } from "../client/protocol.ts";
import { DEFAULT_LIMIT, onShortConnection, reportConversation } from "../client/report.ts";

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

async function report(): Promise<void> {
  const event = readMainEvent(JSON.parse(await text(process.stdin)));
  if (event === undefined) {
    return;
  }
  const { conversation, turn } = event;
  const place = { socketPath: process.env["POSTAL_SOCKET"], run: process.env["POSTAL_RUN"] };
  if (turn === undefined) {
    await reportConversation({ ...place, conversation });
  } else {
    await onShortConnection(place, (request) => startTurn(request, conversation, turn));
  }
}

const exit = (): never => process.exit(0); // Also with an input that is still open.
setTimeout(exit, DEFAULT_LIMIT - performance.now()); // Since the start of the process.
report().then(exit, exit);
