// Hook script shared by Claude and Codex: hook.ts <claude|codex>
// It logs the event. When a main-session turn starts, it also prints pending mail as context. It always exits 0.
// With POSTAL_PROBE_LOG set, it also appends the event and its two postal variables to that file.
import { appendFileSync } from "node:fs";
import { text } from "node:stream/consumers";
import { setTimeout as delay } from "node:timers/promises";
import { connect, createAsker, hello, type Harness } from "./wire.ts";

type Input = {
  hook_event_name: string;
  session_id?: string;
  transcript_path?: string | null;
  agent_id?: string;
  prompt_id?: string; // Claude's turn ID
  turn_id?: string; // Codex's turn ID
};

const STALL_MS = 5000; // longer than the 3 s timeout in both hook configurations

/** The rule under test: does this event belong to the conversation that the user sees? */
export const isMain = ({ hook_event_name: name, agent_id, transcript_path, session_id }: Partial<Input>) =>
  (name === "SessionStart" || name === "UserPromptSubmit") &&
  !agent_id &&
  !!session_id &&
  !!transcript_path?.includes(session_id); // a Codex reviewer has the session's ID, but its own transcript

const print = (message: object) =>
  new Promise<void>((resolve) => process.stdout.write(JSON.stringify(message), () => resolve()));

async function report(harness: Harness, socket: string, input: Input) {
  const { hook_event_name: name, session_id: session } = input;
  const main = isMain(input);
  const connection = connect(
    socket,
    (line) => line.type === "notice" && asker.answer(line),
    (error) => {
      if (error) console.error(`postal probe: ${error.message}`);
      asker.answer();
    },
  );
  const asker = createAsker(connection.send);
  connection.send(hello(harness, "hook", session));
  connection.send({ type: "event", name, session, turn: input.prompt_id ?? input.turn_id, main, data: input });

  const notice = main && name === "UserPromptSubmit" ? await asker.ask() : undefined;
  if (notice?.wake_id) {
    if (notice.stall === "before") await delay(STALL_MS);
    await print({ hookSpecificOutput: { hookEventName: name, additionalContext: notice.body } });
    connection.send({ type: "result", wake_id: notice.wake_id, ok: true, detail: "written" });
    if (notice.stall === "after") await delay(STALL_MS);
  }
  await connection.close();
}

if (import.meta.main) {
  const input: Input = JSON.parse(await text(process.stdin));
  const { CLAUDE_ENV_FILE: envFile, POSTAL_SOCKET: socket, POSTAL_RUN: run, POSTAL_PROBE_LOG: probeLog } = process.env;
  if (probeLog) appendFileSync(probeLog, `${JSON.stringify({ harness: process.argv[2], event: input, socket, run })}\n`);
  // Claude runs this file before each shell command, so a nested harness finds no socket (DEC-003).
  if (envFile && input.hook_event_name === "SessionStart") appendFileSync(envFile, "export POSTAL_SOCKET=\n");
  if (socket) await report(process.argv[2] as Harness, socket, input);
  process.exit(0);
}
