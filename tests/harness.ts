/**
 * The stub harness. It prints JSON lines: first what it was started with, then each state of its connection. It ends with
 * the line "end", or when its input closes.
 */
import { createInterface } from "node:readline";
import { connectAdapter } from "../client/connection.ts";

function print(message: object): void {
  process.stdout.write(`${JSON.stringify(message)}\n`);
}

print({ pid: process.pid, arguments: process.argv.slice(2), environment: process.env });

connectAdapter(
  {
    socketPath: process.env["POSTAL_SOCKET"],
    run: process.env["POSTAL_RUN"],
    onState: (state) => {
      print({ state });
    },
  },
  { retry: 50, answer: 10_000 },
);

for await (const line of createInterface({ input: process.stdin })) {
  if (line === "end") {
    break;
  }
}
process.exit(0);
