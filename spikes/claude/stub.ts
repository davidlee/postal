// Claude MCP stub. POSTAL_STUB_MODE picks the wake: "inbox" (own inbox socket) or "channel" (notification).
import { createConnection } from "node:net";
import { serveStub, writeRpc } from "../mcp.ts";
import { encode, type Wake } from "../wire.ts";

/** Post to Claude's inbox. `ok` means posted: only the transcript shows whether a turn started. */
async function postToInbox({ body }: Wake): Promise<string> {
  const { CLAUDE_CODE_MESSAGING_SOCKET: path, CLAUDE_CODE_MESSAGING_TOKEN: token } = process.env;
  if (!path) throw new Error("CLAUDE_CODE_MESSAGING_SOCKET is not set");
  const auth = token ? encode({ type: "auth", token }) : "";
  const message = encode({ type: "user", message: { role: "user", content: body } });
  return new Promise((resolve, reject) => {
    const socket = createConnection(path);
    let reply = "";
    let kept = "";
    socket.setEncoding("utf8");
    socket.on("data", (chunk) => (reply += chunk));
    socket.on("error", reject);
    socket.on("close", () => resolve(`posted, auth=${token ? "sent" : "none"}${kept}, reply=${JSON.stringify(reply)}`));
    socket.setTimeout(5000, () => {
      kept = ", peer kept the connection open";
      socket.destroy();
    });
    socket.end(auth + message);
  });
}

async function notifyChannel({ body, wake_id }: Wake): Promise<string> {
  writeRpc({ method: "notifications/claude/channel", params: { content: body, meta: { wake_id } } });
  return "channel notification written";
}

const mode = process.env.POSTAL_STUB_MODE;
if (mode === "inbox") serveStub("claude", postToInbox);
else if (mode === "channel") serveStub("claude", notifyChannel, { "claude/channel": {} });
else throw new Error(`POSTAL_STUB_MODE must be inbox or channel, not ${mode}`);
