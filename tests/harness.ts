/**
 * The stub harness. It prints JSON lines: first what it was started with, then each state of its connection. It reads
 * commands, one for each line, and answers each when it is done: `report CONVERSATION` by its adapter, `hook CONVERSATION`
 * as a hook would. It ends with the line "end", or when its input closes.
 */
import { createInterface } from "node:readline";
import { connectAdapter } from "../client/connection.ts";
import { reportConversation } from "../client/report.ts";

function print(message: object): void {
  process.stdout.write(`${JSON.stringify(message)}\n`);
}

print({ pid: process.pid, arguments: process.argv.slice(2), environment: process.env });

const place = { socketPath: process.env["POSTAL_SOCKET"], run: process.env["POSTAL_RUN"] };
const start = performance.now();
const adapter = connectAdapter(
  {
    ...place,
    onState: (state) => {
      print({ state, milliseconds: performance.now() - start });
    },
  },
  { retry: 50, answer: 10_000 },
);

async function report(conversation: string): Promise<void> {
  const failure = await adapter.reportConversation(conversation).then(
    () => null,
    (error: unknown) => String(error),
  );
  print({ report: conversation, failure });
}

/** With the default limit, as for a real harness. */
async function hook(conversation: string): Promise<void> {
  const before = performance.now();
  const accepted = await reportConversation({ ...place, conversation });
  print({ hook: conversation, accepted, milliseconds: performance.now() - before });
}

for await (const line of createInterface({ input: process.stdin })) {
  const [command, conversation] = [line.split(" ", 1)[0], line.slice(line.indexOf(" ") + 1)];
  if (command === "end") {
    break;
  }
  // Nobody waits here, so that a command can be given while another one hangs.
  void (command === "report" ? report(conversation) : hook(conversation));
}
process.exit(0);
