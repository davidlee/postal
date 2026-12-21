/**
 * The hook that Claude and Codex run on `SessionStart` and `UserPromptSubmit`: it reports the main session's conversation.
 * The harness waits for it, so it ends within the limit, whatever its input and the broker do. It always exits 0 and prints
 * nothing, because the harnesses give a hook's output to the agent.
 */
import { text } from "node:stream/consumers";
import { readMainEvent } from "../client/main-session.ts";
import { DEFAULT_LIMIT, reportConversation } from "../client/report.ts";

async function report(): Promise<void> {
  const event = readMainEvent(JSON.parse(await text(process.stdin)));
  if (event !== undefined) {
    await reportConversation({
      socketPath: process.env["POSTAL_SOCKET"],
      run: process.env["POSTAL_RUN"],
      conversation: event.conversation,
    });
  }
}

const exit = (): never => process.exit(0); // Also with an input that is still open.
setTimeout(exit, DEFAULT_LIMIT - performance.now()); // Since the start of the process.
report().then(exit, exit);
