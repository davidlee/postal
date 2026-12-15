// The stubs' shared wire format: newline-delimited JSON over a per-launch Unix socket.
import { createConnection } from "node:net";

export type Role = "mcp" | "extension" | "hook-wake" | "hook";
export type Harness = "claude" | "codex" | "pi" | "host";
export type Hello = { type: "hello"; harness: Harness; role: Role; pid: number; session?: string };
export type Event = { type: "event"; name: string; session?: string; turn?: string; data: unknown };
export type Result = { type: "result"; wake_id: string; ok: boolean; detail: string };
export type Wake = { type: "wake"; wake_id: string; body: string };
export type Line = Hello | Event | Result | Wake;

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

/**
 * Connect to a probe socket. A failed connection never throws into the harness: it reaches
 * `onClose`, and later sends are dropped. `close` resolves once everything sent is flushed.
 */
export function connect(
  path: string,
  onLine: (line: Line) => void,
  onClose: (error?: NodeJS.ErrnoException) => void = reportError,
): { send(line: Line): void; close(): Promise<void> } {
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
