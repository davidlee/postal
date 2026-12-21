// Claude MCP stub: a wake is posted to the session's own inbox socket.
import { createConnection } from "node:net";
import { serveStub } from "../mcp.ts";
import { encode, type Wake } from "../wire.ts";

/** Post to Claude's inbox. `ok` means posted: only the transcript shows whether a turn started. */
async function postToInbox({ body }: Wake): Promise<string> {
  const { CLAUDE_CODE_MESSAGING_SOCKET: path, CLAUDE_CODE_MESSAGING_TOKEN: token } = process.env;
  if (!path) throw new Error("CLAUDE_CODE_MESSAGING_SOCKET is not set");
  const auth = token ? encode({ type: "auth", token }) : "";
  const message = encode({ type: "user", message: { role: "user", content: body } });
  const started = performance.now();
  return new Promise((resolve, reject) => {
    const socket = createConnection(path);
    let reply = "";
    let kept = "";
    socket.setEncoding("utf8");
    socket.on("data", (chunk) => (reply += chunk));
    socket.on("error", reject);
    socket.on("close", () => {
      const ms = Math.round(performance.now() - started);
      resolve(`posted, auth=${token ? "sent" : "none"}${kept}, closed after ${ms} ms, reply=${JSON.stringify(reply)}`);
    });
    socket.setTimeout(5000, () => {
      kept = ", peer kept the connection open";
      socket.destroy();
    });
    socket.end(auth + message);
  });
}

serveStub("claude", postToInbox);
