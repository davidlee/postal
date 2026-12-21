/** The messages of the broker's socket: building requests, checking answers. Pure. */

export type Wake = "any" | "conversation";

export type ClaimedConversation = { id: string } | { current: true };

export type Request =
  | { type: "hello"; id: string; version: 1; run: string; role: "hook" }
  | {
      type: "hello";
      id: string;
      version: 1;
      run: string;
      role: "adapter";
      instance: string;
      started: number;
      wake?: Wake | undefined;
    }
  | { type: "report-conversation"; id: string; conversation: string }
  | { type: "report-turn"; id: string; conversation: string; turn: string }
  | { type: "report-notice"; id: string; deliveries: string[] }
  | { type: "list-agents"; id: string; all?: boolean | undefined }
  | {
      type: "self-identify";
      id: string;
      conversation: ClaimedConversation;
      role?: string | null | undefined;
      summary?: string | null | undefined;
      refs?: string[] | null | undefined;
    }
  | {
      type: "send";
      id: string;
      to: string;
      text: string;
      quiet?: boolean | undefined;
      follows?: string | undefined;
    }
  | { type: "inbox"; id: string }
  | { type: "reply"; id: string; delivery: string; text: string }
  | { type: "ack"; id: string; deliveries: string[] }
  | { type: "status"; id: string; message: string };

export interface ErrorAnswer {
  type: "error";
  id: string | null;
  code: string;
  message: string;
}
export type Answer = { type: "result"; id: string; value: object } | ErrorAnswer;

/** What came of a wake. A reason says why a wake had no effect or an uncertain one. */
export type WakeOutcome =
  | { outcome: "requested" }
  | { outcome: "no-effect" | "uncertain"; reason: string };

/** A request from the broker to start a turn. It names no conversation when the broker knows none. */
export interface WakeRequest {
  type: "wake";
  id: string;
  conversation?: string;
}

/** A request from the broker of a type that this version of the client does not know. */
export interface UnknownRequest {
  type: "unknown";
  id: string | null;
  name: string;
}

/** What `{...}` in JSON becomes: no array and not null. */
export function isJsonObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/** `Array.isArray` alone would give `any[]`. */
export function isJsonArray(value: unknown): value is unknown[] {
  return Array.isArray(value);
}

export function hookHello(fields: { id: string; run: string }): Request {
  return { type: "hello", version: 1, role: "hook", ...fields };
}

export function adapterHello(fields: {
  id: string;
  run: string;
  instance: string;
  started: number;
  wake?: Wake | undefined;
}): Request {
  return { type: "hello", version: 1, role: "adapter", ...fields };
}

export function conversationReport(fields: { id: string; conversation: string }): Request {
  return { type: "report-conversation", ...fields };
}

export function turnReport(fields: { id: string; conversation: string; turn: string }): Request {
  return { type: "report-turn", ...fields };
}

export function noticeReport(fields: { id: string; deliveries: string[] }): Request {
  return { type: "report-notice", ...fields };
}

const REASON_LIMIT = 200;

/** No control characters and not too long. Characters are code points, as the broker counts them. */
function cleanReason(text: string): string {
  return Array.from(text.replace(/\p{Cc}/gu, " "))
    .slice(0, REASON_LIMIT)
    .join("");
}

/** The answer to a wake, with a reason that the broker accepts. */
export function wakeResult(id: string, result: WakeOutcome): Answer {
  const { outcome } = result;
  const value =
    outcome === "requested" ? { outcome } : { outcome, reason: cleanReason(result.reason) };
  return { type: "result", id, value };
}

export function listAgentsRequest(fields: { id: string; all?: boolean | undefined }): Request {
  return { type: "list-agents", ...fields };
}

export function selfIdentifyRequest(fields: {
  id: string;
  conversation: ClaimedConversation;
  role?: string | null | undefined;
  summary?: string | null | undefined;
  refs?: string[] | null | undefined;
}): Request {
  return { type: "self-identify", ...fields };
}

export function sendRequest(fields: {
  id: string;
  to: string;
  text: string;
  quiet?: boolean | undefined;
  follows?: string | undefined;
}): Request {
  return { type: "send", ...fields };
}

export function inboxRequest(fields: { id: string }): Request {
  return { type: "inbox", ...fields };
}

export function replyRequest(fields: { id: string; delivery: string; text: string }): Request {
  return { type: "reply", ...fields };
}

export function ackRequest(fields: { id: string; deliveries: string[] }): Request {
  return { type: "ack", ...fields };
}

export function statusRequest(fields: { id: string; message: string }): Request {
  return { type: "status", ...fields };
}

/** The requests that follow a `hello`. */
export type RequestType = Exclude<Request["type"], "hello">;

/** The fields of a request of type `T`, without its type and ID. */
export type RequestFields<T extends RequestType> = Omit<
  Extract<Request, { type: T }>,
  "type" | "id"
>;

const BUILDERS: { [T in RequestType]: (fields: { id: string } & RequestFields<T>) => Request } = {
  "report-conversation": conversationReport,
  "report-turn": turnReport,
  "report-notice": noticeReport,
  "list-agents": listAgentsRequest,
  "self-identify": selfIdentifyRequest,
  send: sendRequest,
  inbox: inboxRequest,
  reply: replyRequest,
  ack: ackRequest,
  status: statusRequest,
};

export function buildRequest<T extends RequestType>(
  type: T,
  id: string,
  fields: RequestFields<T>,
): Request {
  return BUILDERS[type]({ id, ...fields });
}

/** True for 1 to 200 characters, none of them control characters. Characters are code points. */
export function isConversation(text: string): boolean {
  return /^\P{Cc}{1,200}$/u.test(text);
}

export function unknownTypeAnswer(request: UnknownRequest): ErrorAnswer {
  return {
    type: "error",
    id: request.id,
    code: "unknown-type",
    message: `unknown type: ${request.name}`,
  };
}

/** The message as one line, its ending included. Half surrogate pairs are replaced. */
export function messageLine(message: Request | Answer): string {
  const replacer = (_key: string, value: unknown): unknown =>
    typeof value === "string" ? value.toWellFormed() : value;
  return `${JSON.stringify(message, replacer)}\n`;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID.test(value);
}

function readResult(message: Record<string, unknown>): Answer | undefined {
  const { id, value } = message;
  if (!isUuid(id) || !isJsonObject(value)) {
    return undefined;
  }
  return { type: "result", id, value };
}

function readError(message: Record<string, unknown>): ErrorAnswer | undefined {
  const { id, code, message: text } = message;
  if (typeof code !== "string" || typeof text !== "string") {
    return undefined;
  }
  return id === null || isUuid(id) ? { type: "error", id, code, message: text } : undefined;
}

/** Undefined for a wake that breaks the protocol. */
function readWake(message: Record<string, unknown>): WakeRequest | undefined {
  const { id, conversation } = message;
  if (!isUuid(id)) {
    return undefined;
  }
  if (conversation === undefined) {
    return { type: "wake", id };
  }
  return typeof conversation === "string" && isConversation(conversation)
    ? { type: "wake", id, conversation }
    : undefined;
}

function unknownRequest(id: unknown, name: string): UnknownRequest {
  return { type: "unknown", id: isUuid(id) ? id : null, name };
}

/** The mail that waits when a turn starts. */
export interface PendingMail {
  /** Of all of it. */
  count: number;
  /** The oldest ones, at most 100. */
  deliveries: string[];
}

/** The mail that the answer to `report-turn` tells of, or undefined for none and for an answer that breaks the protocol. */
export function readPendingMail(value: unknown): PendingMail | undefined {
  if (!isJsonObject(value)) {
    return undefined;
  }
  const { pending: count, deliveries } = value;
  const isCount = typeof count === "number" && Number.isSafeInteger(count) && count > 0;
  return isCount && isJsonArray(deliveries) && deliveries.every((id) => typeof id === "string")
    ? { count, deliveries }
    : undefined;
}

/** What the broker sent, without the fields that this client does not know, or undefined if it breaks the protocol. */
export function readMessage(line: string): Answer | WakeRequest | UnknownRequest | undefined {
  let parsed: unknown;
  try {
    parsed = JSON.parse(line);
  } catch {
    return undefined;
  }
  if (!isJsonObject(parsed) || typeof parsed["type"] !== "string") {
    return undefined;
  }
  const { type, id } = parsed;
  switch (type) {
    case "result":
      return readResult(parsed);
    case "error":
      return readError(parsed);
    case "wake":
      // One that breaks its rules is answered like a type that is not known.
      return readWake(parsed) ?? unknownRequest(id, "wake");
    default:
      return unknownRequest(id, type);
  }
}
