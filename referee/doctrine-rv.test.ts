/** The doctrine referee: `mapReview` over recorded `doctrine show --json` outputs. */
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import test from "node:test";
import { type Answer, mapReview } from "./doctrine-rv.ts";

const FIXTURES = new URL("fixtures/", import.meta.url);

function fixture(name: string): unknown {
  const parsed: unknown = JSON.parse(readFileSync(new URL(name, FIXTURES), "utf8"));
  return parsed;
}

/** The recorded ledgers (EX-3), each with the answer the referee must give. */
const RECORDED: readonly (readonly [string, Answer])[] = [
  // Not concluded, a finding open: the responder's turn.
  [
    "awaiting-responder-open.json",
    { turn: "responder", over: false, parties: ["raiser", "responder"] },
  ],
  // Not concluded, the raiser's turn.
  ["awaiting-raiser-open.json", { turn: "raiser", over: false, parties: ["raiser", "responder"] }],
  // Concluded with nothing outstanding: over.
  ["concluded-nothing-outstanding.json", { turn: null, over: true, parties: ["seams", "planner"] }],
  // Concluded, yet findings still wait on the responder: not over (DEC-056).
  [
    "concluded-open-findings.json",
    { turn: "author", over: false, parties: ["reviewer-A", "author"] },
  ],
];

const MALFORMED = [
  "malformed-not-an-object.json",
  "malformed-no-review.json",
  "malformed-empty-raiser.json",
  "malformed-missing-responder.json",
  "malformed-non-string-label.json",
  "malformed-unknown-awaiting.json",
  "malformed-no-awaiting.json",
];

for (const [name, answer] of RECORDED) {
  void test(`maps ${name}`, () => {
    assert.deepEqual(mapReview(fixture(name)), answer);
  });
}

for (const name of MALFORMED) {
  void test(`refuses ${name}`, () => {
    const answer = mapReview(fixture(name));
    assert.ok("error" in answer && answer.error !== "", name);
  });
}

void test("a concluded ledger with findings left is the responder's turn: awaiting alone decides (DEC-056)", () => {
  const show = fixture("concluded-open-findings.json");
  assert.ok(typeof show === "object" && show !== null && "review" in show);
  const { review } = show;
  assert.ok(typeof review === "object" && review !== null);
  assert.deepEqual(
    [Reflect.get(review, "concluded"), Reflect.get(review, "awaiting")],
    [true, "responder"],
  );
});

void test("every fixture is present, and every fixture is claimed", () => {
  const claimed = [...RECORDED.map(([name]) => name), ...MALFORMED];
  for (const name of claimed) {
    assert.ok(existsSync(new URL(name, FIXTURES)), name);
  }
  assert.deepEqual(
    readdirSync(FIXTURES)
      .filter((name) => !claimed.includes(name))
      .toSorted(),
    [],
  );
});

void test("the program refuses a reference outside the grammar, without running doctrine", () => {
  const run = spawnSync(
    process.execPath,
    [new URL("doctrine-rv.ts", import.meta.url).pathname, "RV-x"],
    { encoding: "utf8", env: { ...process.env, PATH: "" } },
  );
  assert.equal(run.status, 1);
  assert.match(run.stderr, /RV-/);
  assert.equal(run.stdout, "");
});
