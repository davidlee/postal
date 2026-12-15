// The least stdio MCP server that a harness accepts, joined to the probe socket. Shared by both MCP stubs.
import { encode, hello, lines, stayConnected, type Event, type Harness, type Wake } from "./wire.ts";

type Request = { id?: string | number; method?: string; params?: { protocolVersion?: string; _meta?: unknown } };
/** Performs the wake under test and returns the result detail. Throws if the wake failed. */
type Deliver = (wake: Wake, sendEvent: (event: Event) => void) => Promise<string>;

const PROBE_TOOL = {
  name: "postal_probe",
  description: "Diagnostic probe. Takes no arguments and returns the request's metadata.",
  inputSchema: { type: "object", properties: {} },
  annotations: { readOnlyHint: true },
};

const writeRpc = (message: object) => process.stdout.write(encode({ jsonrpc: "2.0", ...message }));

export function serveStub(harness: Harness, deliver: Deliver) {
  const connection = stayConnected(process.env.POSTAL_SOCKET, hello(harness, "mcp"), async (line) => {
    if (line.type !== "wake") return;
    const result = (ok: boolean, detail: string) =>
      connection.send({ type: "result", wake_id: line.wake_id, ok, detail });
    try {
      result(true, await deliver(line, connection.send));
    } catch (error) {
      result(false, (error as Error).message);
    }
  });

  const replies: Record<string, (request: Request) => object> = {
    initialize: ({ params }) => ({
      protocolVersion: params?.protocolVersion,
      serverInfo: { name: "postal", version: "0.0.0" },
      capabilities: { tools: {} },
    }),
    "tools/list": () => ({ tools: [PROBE_TOOL] }),
    // Codex puts the thread ID in `_meta`.
    "tools/call": ({ params }) => {
      connection.send({ type: "event", name: "postal_probe", data: params?._meta });
      return { content: [{ type: "text", text: JSON.stringify(params?._meta ?? null) }] };
    },
    ping: () => ({}),
  };
  lines<Request>(process.stdin, (request) => {
    if (request.id === undefined || !request.method) return; // a notification, or a reply to us
    const reply = replies[request.method];
    writeRpc(
      reply
        ? { id: request.id, result: reply(request) }
        : { id: request.id, error: { code: -32601, message: `no method ${request.method}` } },
    );
  });
  process.stdin.on("end", () => connection.close().then(() => process.exit(0)));
}
