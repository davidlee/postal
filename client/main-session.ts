/** The main-session rule (brief section 4). Pure. */

import { isConversation, isJsonObject } from "./protocol.ts";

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

/** What a hook event of the main session tells. */
export interface MainEvent {
  conversation: string;
  /** The turn that a prompt has started or joined. Undefined at a session's start, whose `prompt_id` belongs to no turn. */
  turn: string | undefined;
}

/** Claude's or Codex's ID of the turn. The broker takes it under the same rule as a conversation. */
function turnOf(event: Record<string, unknown>): string | undefined {
  const turn = event["prompt_id"] ?? event["turn_id"];
  return typeof turn === "string" && isConversation(turn) ? turn : undefined;
}

/** What a Claude or Codex hook event tells, or undefined if it is not the main session's. */
export function readMainEvent(event: HookEvent): MainEvent | undefined {
  if (!isJsonObject(event)) {
    return undefined;
  }
  const { hook_event_name: name, agent_id: agent, session_id: session } = event;
  const ofMainAgent = agent === undefined || agent === null;
  if (!PROMPT_EVENTS.has(name) || !ofMainAgent || !isPartOf(event["transcript_path"], session)) {
    return undefined;
  }
  return { conversation: session, turn: name === "UserPromptSubmit" ? turnOf(event) : undefined };
}
