/** The messages of the broker's socket: building requests, checking answers. Pure. */

export type Wake = "any" | "conversation";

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
  | { type: "report-conversation"; id: string; conversation: string };

export interface ErrorAnswer {
  type: "error";
  id: string | null;
  code: string;
  message: string;
}
export type Answer = { type: "result"; id: string; value: object } | ErrorAnswer;

/** A request from the broker. This version of the client knows none. */
export interface UnknownRequest {
  type: "unknown";
  id: string | null;
  name: string;
}

/** What `{...}` in JSON becomes: no array and not null. */
export function isJsonObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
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
export function messageLine(message: Request | ErrorAnswer): string {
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

/** What the broker sent, without the fields that this client does not know, or undefined if it breaks the protocol. */
export function readMessage(line: string): Answer | UnknownRequest | undefined {
  let parsed: unknown;
  try {
    parsed = JSON.parse(line);
  } catch {
    return undefined;
  }
  if (!isJsonObject(parsed)) {
    return undefined;
  }
  const { type } = parsed;
  if (typeof type !== "string") {
    return undefined;
  }
  if (type === "result") {
    return readResult(parsed);
  }
  if (type === "error") {
    return readError(parsed);
  }
  const { id } = parsed;
  return { type: "unknown", id: isUuid(id) ? id : null, name: type };
}
