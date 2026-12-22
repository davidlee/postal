/**
 * pi's extension: the tools, the waker, the reports of conversations and turns, the notice of waiting mail, and a blank
 * POSTAL_SOCKET for the agent's shell (DEC-003).
 */
import { randomUUID } from "node:crypto";
import {
  connectAdapter,
  PostalUnavailable,
  type Adapter,
  type Times,
  type Waker,
} from "../../client/connection.ts";
import { HINT, notice } from "../../client/notice-text.ts";
import { stopAttempt, type StopTiming } from "../../client/stop-attempt.ts";
import {
  isConversation,
  isJsonObject,
  readPendingMail,
  type ClaimedConversation,
  type PendingMail,
  type WakeOutcome,
} from "../../client/protocol.ts";
import { TOOL_TIMES, TOOLS } from "../../client/tools.ts";

declare global {
  var postalSocket: string | undefined;
}
// The agent's shell inherits this process's environment. pi loads the extension again for each session, so the value is kept.
globalThis.postalSocket ??= process.env["POSTAL_SOCKET"] ?? "";
process.env["POSTAL_SOCKET"] = "";

/** What we use of pi (EVD-034). Its own types are not installed here. Everything throws in a `ctx` of an earlier session. */
export interface PiContext {
  readonly sessionManager: { getSessionId(): string };
  /** Aborted by Esc; defined during an active run. */
  readonly signal?: { readonly aborted: boolean };
}

export interface PiTool {
  name: string;
  label: string;
  description: string;
  parameters: object;
  /** A failure gives the agent its message. */
  execute(
    toolCallId: string,
    params: unknown,
    signal: unknown,
    onUpdate: unknown,
    ctx: PiContext,
  ): Promise<{ content: { type: "text"; text: string }[]; details: object }>;
}

/** A message that an extension puts into the session. The model gets no `details`, but `context` shows them (EVD-042). */
export interface PiMessage {
  customType: string;
  content: string;
  display: boolean;
  details?: object;
}

export interface PiHandlers {
  session_start: (event: unknown, ctx: PiContext) => void;
  session_shutdown: (event: unknown, ctx: PiContext) => void;
  /** pi waits for it before the turn begins, and adds the message to the turn. */
  before_agent_start: (
    event: unknown,
    ctx: PiContext,
  ) => Promise<{ message: PiMessage } | undefined>;
  /** Before each request to the model, with what it will get. pi waits for a promise. */
  context: (event: { messages: readonly unknown[] }, ctx: PiContext) => void;
  /** The last boundary before pi settles. To block, it returns all the entries it proposes and `continue`. pi skips it for an aborted run. */
  agent_before_settle: (
    event: { entries: readonly object[] },
    ctx: PiContext,
  ) => Promise<{ entries: object[]; continue: true } | undefined>;
  /** Final, and for notification only. `aborted` is true when the run ended by Esc. */
  agent_settled: (event: { aborted: boolean }, ctx: PiContext) => Promise<void>;
}

export interface PiApi {
  registerTool(tool: PiTool): void;
  on<E extends keyof PiHandlers>(event: E, handler: PiHandlers[E]): void;
  /** Returns before the turn that it starts. */
  sendMessage(message: PiMessage, options: { triggerTurn: true; deliverAs: "followUp" }): void;
}

/**
 * Reports until the broker has it: pi starts a session only once, also when the broker is down. A refusal ends it, and so
 * does `close`.
 */
async function report(adapter: Adapter, conversation: string): Promise<void> {
  try {
    await adapter.reportConversation(conversation);
  } catch (error) {
    if (error instanceof PostalUnavailable) {
      await report(adapter, conversation);
    }
  }
}

/** The `customType` of what postal puts into a session. */
const POSTAL = "postal";

/** In milliseconds, for each of a turn's two reports. pi has no limit of its own, and waits for the first. */
const TURN_LIMIT = 1000;

function piWaker(pi: PiApi): Waker {
  const sendHint = (): WakeOutcome => {
    try {
      pi.sendMessage(
        { customType: POSTAL, content: HINT, display: true },
        { triggerTurn: true, deliverAs: "followUp" },
      );
      return { outcome: "requested" };
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      return { outcome: "no-effect", reason: `sendMessage failed: ${message}` };
    }
  };
  return { needs: "any", wake: () => Promise.resolve(sendHint()) };
}

/** Reports the turn, once, and gives the mail that waits. Whatever fails, the turn starts, and without a notice. */
async function reportTurn(
  adapter: Adapter | undefined,
  ctx: PiContext,
  turn: string,
): Promise<PendingMail | undefined> {
  try {
    const conversation = ctx.sessionManager.getSessionId();
    return isConversation(conversation)
      ? readPendingMail(await adapter?.request("report-turn", { conversation, turn }, TURN_LIMIT))
      : undefined;
  } catch {
    return undefined;
  }
}

/** In milliseconds: how often a stop attempt asks again, and when it lets pi settle. */
const STOP_TIMING: StopTiming = { interval: 250, deadline: 3000 };

/** The words are no sign of a turn: an earlier notice can have the same. */
function isNoticeOf(turn: string, message: unknown): boolean {
  if (!isJsonObject(message) || message["customType"] !== POSTAL) {
    return false;
  }
  const { details } = message;
  return isJsonObject(details) && details["turn"] === turn;
}

/**
 * Registers the tools. Connects when a session starts and not before, because pi may load an extension without one, and
 * closes the connection when the session shuts down: pi then loads the extension again in the same process.
 */
export default function postal(
  pi: PiApi,
  times: Times = TOOL_TIMES,
  stopTiming: StopTiming = STOP_TIMING,
): void {
  let adapter: Adapter | undefined;
  /** The ID that `before_agent_start` minted for the turn, kept for all of it: `report-interrupt` names it (RV-042 F-18). */
  let turnId: string | undefined;
  /** The current turn's notice, until it is in a request to the model. */
  let unseen: { turn: string; deliveries: string[] } | undefined;

  pi.on("session_start", (_event, ctx) => {
    void adapter?.close();
    adapter = connectAdapter(
      { socketPath: globalThis.postalSocket, run: process.env["POSTAL_RUN"], waker: piWaker(pi) },
      times,
    );
    void report(adapter, ctx.sessionManager.getSessionId());
  });
  pi.on("session_shutdown", () => {
    void adapter?.close();
    adapter = undefined;
  });
  pi.on("before_agent_start", async (_event, ctx) => {
    unseen = undefined;
    const turn = randomUUID();
    turnId = turn;
    const mail = await reportTurn(adapter, ctx, turn);
    if (mail === undefined) {
      return undefined;
    }
    unseen = { turn, deliveries: mail.deliveries };
    const content = notice(mail.count);
    return { message: { customType: POSTAL, content, display: true, details: { turn } } };
  });
  pi.on("context", ({ messages }) => {
    const current = unseen;
    if (current === undefined || !messages.some((message) => isNoticeOf(current.turn, message))) {
      return;
    }
    unseen = undefined;
    void adapter?.request("report-notice", { deliveries: current.deliveries }, TURN_LIMIT);
  });
  pi.on("agent_before_settle", async (event, ctx) => {
    if (adapter === undefined || ctx.signal?.aborted === true) {
      return undefined;
    }
    const words = await stopAttempt(adapter.request, stopTiming);
    if (words === undefined) {
      return undefined;
    }
    const entry = { type: "custom_message", customType: POSTAL, content: words, display: true };
    return { entries: [...event.entries, entry], continue: true };
  });
  pi.on("agent_settled", async ({ aborted }) => {
    if (!aborted || adapter === undefined || turnId === undefined) {
      return;
    }
    try {
      await adapter.request("report-interrupt", { turn: turnId }, TURN_LIMIT);
    } catch {
      // The interrupt stands without the report.
    }
  });

  for (const tool of TOOLS) {
    const { name, description, inputSchema } = tool;
    pi.registerTool({
      name,
      label: name,
      description,
      parameters: inputSchema,
      execute: async (_toolCallId, params, _signal, _onUpdate, ctx) => {
        if (adapter === undefined) {
          throw new Error("postal is not connected, because no pi session is open");
        }
        const conversation = (): ClaimedConversation => ({ id: ctx.sessionManager.getSessionId() });
        const text = await tool.run({ adapter, conversation }, params);
        return { content: [{ type: "text", text }], details: {} };
      },
    });
  }
}
