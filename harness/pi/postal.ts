/** pi's extension: the tools, the conversation reports, and a blank POSTAL_SOCKET for the agent's shell (DEC-003). */
import {
  connectAdapter,
  PostalUnavailable,
  type Adapter,
  type Times,
} from "../../client/connection.ts";
import type { ClaimedConversation } from "../../client/protocol.ts";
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

export interface PiApi {
  registerTool(tool: PiTool): void;
  on(
    event: "session_start" | "session_shutdown",
    handler: (event: unknown, ctx: PiContext) => void,
  ): void;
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

/**
 * Registers the tools. Connects when a session starts and not before, because pi may load an extension without one, and
 * closes the connection when the session shuts down: pi then loads the extension again in the same process.
 */
export default function postal(pi: PiApi, times: Times = TOOL_TIMES): void {
  let adapter: Adapter | undefined;

  pi.on("session_start", (_event, ctx) => {
    void adapter?.close();
    adapter = connectAdapter(
      { socketPath: globalThis.postalSocket, run: process.env["POSTAL_RUN"] },
      times,
    );
    void report(adapter, ctx.sessionManager.getSessionId());
  });
  pi.on("session_shutdown", () => {
    void adapter?.close();
    adapter = undefined;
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
