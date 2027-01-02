/** The MCP server: JSON-RPC 2.0 over two streams, one message on each line (DEC-024). */
import type { Readable, Writable } from "node:stream";
import { connectAdapter, type Times, type Waker } from "../client/connection.ts";
import { lineSplitter } from "../client/lines.ts";
import { isConversation, isJsonObject, type ClaimedConversation } from "../client/protocol.ts";
import { TOOL_TIMES, TOOLS, type ToolContext } from "../client/tools.ts";

export const HARNESSES = ["claude", "codex"] as const;
export type McpHarness = (typeof HARNESSES)[number];

export interface ServerOptions {
  /** Says where a claim's conversation comes from (DEC-008). */
  harness: McpHarness;
  waker: Waker;
  socketPath: string | undefined; // POSTAL_SOCKET
  run: string | undefined; // POSTAL_RUN
  input: Readable;
  output: Writable;
}

type Fields = Record<string, unknown>;

type Id = string | number;

interface Failure {
  error: { code: number; message: string };
}

/** What an answer has beside the request's ID. */
type Outcome = { result: object } | Failure;

/** The answer to a message that is no request. Its ID, if it has one, cannot be trusted. */
type Faulty = { id: null } & Failure;

/** A request to answer, a message that is none, or undefined for one that wants no answer. */
type Incoming = { id: Id; method: string; params: Fields } | Faulty | undefined;

/** For a client that names no version. We use only what every version has, so any other name is fine. */
const PROTOCOL_VERSION = "2025-06-18";

const NOT_JSON: Faulty = { id: null, error: { code: -32700, message: "not JSON" } };
const NOT_A_REQUEST: Faulty = { id: null, error: { code: -32600, message: "not a request" } };

function isId(value: unknown): value is Id {
  return typeof value === "string" || typeof value === "number";
}

function read(message: unknown): Incoming {
  if (!isJsonObject(message)) {
    return NOT_A_REQUEST;
  }
  const { id, method, params } = message;
  if (method === undefined) {
    return undefined; // An answer, although we ask nothing.
  }
  if (typeof method !== "string" || !(id === undefined || isId(id))) {
    return NOT_A_REQUEST;
  }
  if (id === undefined) {
    return undefined; // A notification.
  }
  return { id, method, params: isJsonObject(params) ? params : {} };
}

function readLine(line: string): Incoming {
  let message: unknown;
  try {
    message = JSON.parse(line);
  } catch {
    return NOT_JSON;
  }
  return read(message);
}

/** Claude's calls carry no conversation. Codex's carry it, and one without it must not pass for the current one. */
function conversationOf(harness: McpHarness, params: Fields): ClaimedConversation {
  if (harness === "claude") {
    return { current: true };
  }
  const meta = params["_meta"];
  const thread = isJsonObject(meta) ? meta["threadId"] : undefined;
  if (typeof thread !== "string" || !isConversation(thread)) {
    throw new Error("Codex gave no valid thread ID with this call, so nothing was sent");
  }
  return { id: thread };
}

/** A failure is a result too, so that the agent reads it. */
async function callTool(
  params: Fields,
  context: ToolContext,
  harness: McpHarness,
): Promise<object> {
  const result = (text: string): object => ({ content: [{ type: "text", text }] });
  try {
    const tool = TOOLS.find(({ name }) => name === params["name"]);
    if (tool === undefined) {
      throw new Error(`postal has no tool ${String(params["name"])}`);
    }
    return result(await tool.run(context, params["arguments"]));
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (harness === "codex" && message === "no socket for postal") {
      return {
        ...result(
          "No Postal socket. Exit Codex and run codex resume <thread-id> from a fresh terminal in this project.",
        ),
        isError: true,
      };
    }
    return { ...result(message), isError: true };
  }
}

async function outcomeOf(
  method: string,
  params: Fields,
  context: ToolContext,
  harness: McpHarness,
): Promise<Outcome> {
  switch (method) {
    case "initialize": {
      const version = params["protocolVersion"];
      const result = {
        protocolVersion: typeof version === "string" ? version : PROTOCOL_VERSION,
        capabilities: { tools: {} },
        serverInfo: { name: "postal", version: "0.0.0" },
      };
      return { result };
    }
    case "tools/list": {
      const tools = TOOLS.map(({ name, description, inputSchema }) => ({
        name,
        description,
        inputSchema,
      }));
      return { result: { tools } };
    }
    case "tools/call":
      return { result: await callTool(params, context, harness) };
    case "ping":
      return { result: {} };
    default:
      return { error: { code: -32601, message: `no method ${method}` } };
  }
}

/** Serves one harness until its input closes or its output fails. Calls without an answer then fail, and nothing stays open. */
export async function serve(options: ServerOptions, times: Times = TOOL_TIMES): Promise<void> {
  const { harness, waker, socketPath, run, input, output } = options;
  const adapter = connectAdapter({ socketPath, run, waker }, times);

  const write = (answer: Faulty | ({ id: Id } & Outcome)): void => {
    output.write(`${JSON.stringify({ jsonrpc: "2.0", ...answer })}\n`);
  };
  const take = async (line: string): Promise<void> => {
    const message = readLine(line);
    if (message === undefined) {
      return;
    }
    if ("error" in message) {
      write(message);
      return;
    }
    const { id, method, params } = message;
    const conversation = (): ClaimedConversation => conversationOf(harness, params);
    write({ id, ...(await outcomeOf(method, params, { adapter, conversation }, harness)) });
  };

  // No limit on a line: the harness is our parent, and the client refuses a request that is too long for the broker.
  // Not `readline`, which also splits at U+2028, and JSON may have one in a text.
  const takePart = lineSplitter(
    (line) => void take(line),
    () => undefined,
    Infinity,
  );
  const parts: AsyncIterable<Uint8Array> = input;
  output.on("error", () => input.destroy());
  try {
    for await (const part of parts) {
      takePart(part);
    }
  } catch {
    // The harness has gone.
  } finally {
    await adapter.close();
  }
}
