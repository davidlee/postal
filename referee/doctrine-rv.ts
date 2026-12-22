/**
 * The doctrine referee: `postal-referee-doctrine-rv RV-nnn` answers whose turn a review ledger is on.
 * It reads the ledger through `doctrine show --json` and writes one JSON line: `{turn, over, parties}`.
 * The turn comes from `awaiting` alone (DEC-056); a referee only reads (DEC-062).
 */
import { execFile } from "node:child_process";
import { promisify } from "node:util";

export interface Answer {
  turn: string | null;
  over: boolean;
  parties: [string, string];
}

const REFERENCE = /^RV-[0-9]+$/;

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function label(review: Record<string, unknown>, key: "raiser" | "responder"): string | undefined {
  const value = review[key];
  return typeof value === "string" && value !== "" ? value : undefined;
}

/** What `doctrine show --json` says of a review, as the referee's answer, or why it cannot be. */
export function mapReview(show: unknown): Answer | { error: string } {
  if (!isRecord(show) || !isRecord(show["review"])) {
    return { error: "doctrine show --json: no review" };
  }
  const review = show["review"];
  const raiser = label(review, "raiser");
  const responder = label(review, "responder");
  if (raiser === undefined || responder === undefined) {
    return { error: "doctrine show --json: the raiser and the responder must be non-empty labels" };
  }
  const parties: [string, string] = [raiser, responder];
  switch (review["awaiting"]) {
    case "responder": {
      return { turn: responder, over: false, parties };
    }
    case "raiser": {
      return { turn: raiser, over: false, parties };
    }
    case "none": {
      return { turn: null, over: true, parties };
    }
    default: {
      return { error: "doctrine show --json: awaiting is not responder, raiser or none" };
    }
  }
}

const execute = promisify(execFile);

/** Prints the answer and returns 0, or prints why not and returns 1. */
export async function main(argv: readonly string[]): Promise<0 | 1> {
  const reference = argv[0];
  if (reference === undefined || !REFERENCE.test(reference)) {
    process.stderr.write("postal-referee-doctrine-rv: the reference must be RV- and digits\n");
    return 1;
  }
  let show: unknown;
  try {
    const { stdout } = await execute("doctrine", ["show", "--json", "--", reference]);
    show = JSON.parse(stdout);
  } catch (error) {
    const why = error instanceof Error ? error.message : String(error);
    process.stderr.write(`postal-referee-doctrine-rv: doctrine show failed: ${why}\n`);
    return 1;
  }
  const answer = mapReview(show);
  if ("error" in answer) {
    process.stderr.write(`postal-referee-doctrine-rv: ${answer.error}\n`);
    return 1;
  }
  process.stdout.write(`${JSON.stringify(answer)}\n`);
  return 0;
}

if (import.meta.main) {
  process.exitCode = await main(process.argv.slice(2));
}
