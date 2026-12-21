/**
 * The stub harness. It prints JSON lines: first what it was started with, then each state of its connection, and each wake
 * with its conversation. It reads commands, one for each line, and answers each when it is done:
 *
 *   report CONVERSATION       by its adapter
 *   hook CONVERSATION         as a hook reports one
 *   turn CONVERSATION TURN    as a hook does when a turn starts: `report-turn`, then `report-notice` for the mail it names
 *   send TO TEXT, inbox, reply DELIVERY TEXT, status MESSAGE      by its adapter, as an agent's tools do
 *   outcome NAME [REASON]     what its waker answers from now on; `requested` until then
 *
 * With `--needs any|conversation` its adapter has a waker, and without it none, as the shipped adapters. It ends with the line
 * "end", or when its input closes.
 */
import assert from "node:assert/strict";
import { createInterface } from "node:readline";
import { parseArgs } from "node:util";
import { connectAdapter, type Waker } from "../client/connection.ts";
import { isJsonArray, isJsonObject, type Wake, type WakeOutcome } from "../client/protocol.ts";
import { onShortConnection, reportConversation } from "../client/report.ts";

function print(message: object): void {
  process.stdout.write(`${JSON.stringify(message)}\n`);
}

/** The first word of TEXT, and the rest of the line after it. */
function splitFirst(text: string): [string, string] {
  const at = text.indexOf(" ");
  return at === -1 ? [text, ""] : [text.slice(0, at), text.slice(at + 1)];
}

print({ pid: process.pid, arguments: process.argv.slice(2), environment: process.env });

const place = { socketPath: process.env["POSTAL_SOCKET"], run: process.env["POSTAL_RUN"] };
const start = performance.now();
let outcome: WakeOutcome = { outcome: "requested" };

function wakerFor(needs: Wake): Waker {
  return {
    needs,
    wake: (conversation): Promise<WakeOutcome> => {
      print({ wake: conversation ?? null });
      return Promise.resolve(outcome);
    },
  };
}

/** The harness's other arguments are the test's own. */
const { needs } = parseArgs({
  options: { needs: { type: "string" } },
  strict: false,
}).values;
assert.ok(needs === undefined || needs === "any" || needs === "conversation");

const adapter = connectAdapter(
  {
    ...place,
    ...(needs === undefined ? {} : { waker: wakerFor(needs) }),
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

function chooseOutcome(name: string, reason: string): void {
  assert.ok(name === "requested" || name === "no-effect" || name === "uncertain", name);
  outcome = name === "requested" ? { outcome: name } : { outcome: name, reason };
  print({ outcome: name });
}

/** With more time than a hook has, for a busy machine. Gives the answer to the turn's report. */
async function startTurn(conversation: string, turn: string): Promise<object> {
  const answer = await onShortConnection(
    place,
    async (request) => {
      const value = await request("report-turn", { conversation, turn });
      assert.ok(isJsonObject(value) && isJsonArray(value["deliveries"]));
      if (value["pending"] !== 0) {
        await request("report-notice", { deliveries: value["deliveries"].map(String) });
      }
      return value;
    },
    8000,
  );
  assert.ok(answer !== undefined, "the turn or its notice was not reported");
  return answer;
}

/** Prints what became of the command NAME: its value, or its failure. */
async function answer(name: string, work: Promise<object>): Promise<void> {
  try {
    print({ [name]: await work, failure: null });
  } catch (error) {
    print({ [name]: null, failure: String(error) });
  }
}

/** Each request takes the line's first word and all that follows it. */
const requests: Record<string, (first: string, others: string) => Promise<object>> = {
  turn: startTurn,
  send: (to, text) => adapter.request("send", { to, text }),
  inbox: () => adapter.request("inbox", {}),
  reply: (delivery, text) => adapter.request("reply", { delivery, text }),
  status: (message) => adapter.request("status", { message }),
};

async function obey(command: string, rest: string): Promise<void> {
  const [first, others] = splitFirst(rest);
  if (command === "report") {
    await report(rest);
  } else if (command === "hook") {
    await hook(rest);
  } else if (command === "outcome") {
    chooseOutcome(first, others);
  } else {
    const request = requests[command];
    assert.ok(request !== undefined, `no command ${command}`);
    await answer(command, request(first, others));
  }
}

for await (const line of createInterface({ input: process.stdin })) {
  if (line === "end") {
    break;
  }
  // Nobody waits here, so that a command can be given while another one hangs.
  void obey(...splitFirst(line));
}
process.exit(0);
