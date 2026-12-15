// The stubs' shared wire format: newline-delimited JSON over a per-launch Unix socket.
import { randomUUID } from "node:crypto";
import { createConnection } from "node:net";

export type Role = "mcp" | "extension" | "hook";
export type Harness = "claude" | "codex" | "pi" | "host";
export type Hello = {
  type: "hello";
  harness: Harness;
  role: Role;
  pid: number;
  session?: string;
  instance: string; // random, one per adapter instance; unchanged by a reconnect
  started: string; // when the adapter's process started
};
export type Event = { type: "event"; name: string; session?: string; turn?: string; main?: boolean; data: unknown };
export type Result = { type: "result"; wake_id: string; ok: boolean; detail: string };
export type Wake = { type: "wake"; wake_id: string; body: string; session?: string };
export type Ask = { type: "ask" }; // a turn is starting: is there mail?
export type Notice = { type: "notice"; wake_id?: string; body?: string; stall?: "before" | "after" }; // no wake_id: no mail
export type Line = Hello | Event | Result | Wake | Ask | Notice;

export const hello = (harness: Harness, role: Role, session?: string): Hello => ({
  type: "hello",
  harness,
  role,
  pid: process.pid,
  session,
  instance: randomUUID().slice(0, 8),
  started: new Date(Date.now() - process.uptime() * 1000).toISOString(),
});

export const encode = (message: object) => JSON.stringify(message) + "\n";

/** Split a stream into JSON lines. An unterminated last line is malformed: its sender died mid-write. */
export function lines<T = Line>(
  stream: NodeJS.ReadableStream,
  onLine: (line: T) => void,
  onMalformed: (text: string) => void = () => {},
): void {
  let buffer = "";
  stream.setEncoding("utf8");
  stream.on("data", (chunk) => {
    const parts = (buffer + chunk).split("\n");
    buffer = parts.pop()!;
    for (const text of parts) {
      let line: T;
      try {
        line = JSON.parse(text);
      } catch {
        onMalformed(text);
        continue;
      }
      onLine(line);
    }
  });
  stream.on("end", () => {
    if (buffer) onMalformed(buffer);
  });
}

const reportError = (error?: NodeJS.ErrnoException) => {
  if (error) console.error(`postal probe: ${error.message}`);
};

export type Connection = { send(line: Line): void; close(): Promise<void> };

/**
 * Connect to a probe socket. A failed connection never throws into the harness: it reaches
 * `onClose`, and later sends are dropped. `close` resolves once everything sent is flushed.
 */
export function connect(
  path: string,
  onLine: (line: Line) => void,
  onClose: (error?: NodeJS.ErrnoException) => void = reportError,
): Connection {
  const socket = createConnection(path);
  let failure: NodeJS.ErrnoException | undefined;
  const closed = new Promise<void>((resolve) => {
    socket.on("error", (error) => (failure = error));
    socket.on("close", () => {
      onClose(failure);
      resolve();
    });
  });
  lines(socket, onLine);
  return {
    send: (line) => {
      if (socket.writable) socket.write(encode(line));
    },
    close: () => {
      socket.end();
      return closed;
    },
  };
}

/**
 * Keep a connection to the socket, sending `hello` first each time. Lines sent while it is down are dropped.
 * An empty path means that this launch has no socket, so nothing connects (DEC-003).
 */
export function stayConnected(path: string | undefined, hello: Hello, onLine: (line: Line) => void): Connection {
  let connection: Connection | undefined;
  let retry: NodeJS.Timeout | undefined;
  let stopped = !path;
  const attempt = () => {
    connection = connect(path!, onLine, () => {
      if (!stopped) retry = setTimeout(attempt, 500);
    });
    connection.send(hello);
  };
  if (!stopped) attempt();
  return {
    send: (line) => connection?.send(line),
    close: async () => {
      stopped = true;
      clearTimeout(retry);
      await connection?.close();
    },
  };
}

/** Asks the broker for pending mail. Feed `answer` every notice, or undefined when the connection goes. */
export function createAsker(send: (line: Line) => void) {
  let answer: (notice?: Notice) => void = () => {};
  const ask = () =>
    new Promise<Notice | undefined>((resolve) => {
      answer = resolve;
      setTimeout(resolve, 1000, undefined).unref();
      send({ type: "ask" });
    });
  return { ask, answer: (notice?: Notice) => answer(notice) };
}
