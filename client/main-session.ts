/** The main-session rule (brief section 4). Pure. */

import { isJsonObject } from "./protocol.ts";

/** What a hook reads from its harness, as parsed JSON. Nothing about it is certain. */
export type HookEvent = unknown;

const PROMPT_EVENTS = new Set<unknown>(["SessionStart", "UserPromptSubmit"]);

/** An empty ID would be part of every path. */
function isPartOf(path: unknown, session: unknown): session is string {
  return (
    typeof path === "string" &&
    typeof session === "string" &&
    session !== "" &&
    path.includes(session)
  );
}

/** The conversation that a Claude or Codex hook event reports, or undefined if it is not the main session's. */
export function mainConversation(event: HookEvent): string | undefined {
  if (!isJsonObject(event)) {
    return undefined;
  }
  const { hook_event_name: name, agent_id: agent, session_id: session } = event;
  const ofMainAgent = agent === undefined || agent === null;
  if (!PROMPT_EVENTS.has(name) || !ofMainAgent || !isPartOf(event["transcript_path"], session)) {
    return undefined;
  }
  return session;
}
