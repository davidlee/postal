import assert from "node:assert/strict";
import test from "node:test";
import {
  age,
  field,
  launchName,
  oneLine,
  PREVIEW,
  party,
  recordInbox,
  recordStatusDelivery,
  shortId,
  time,
} from "./format.ts";

function unfield(encoded: string): string {
  if (encoded === "-") {
    return "";
  }
  let result = "";
  let index = 0;
  while (index < encoded.length) {
    const char = encoded.charAt(index);
    if (char !== "\\") {
      result += char;
      index += 1;
      continue;
    }
    const escape = encoded.charAt(index + 1);
    index += 2;
    if (escape === "\\") {
      result += "\\";
    } else if (escape === "s") {
      result += " ";
    } else if (escape === "-") {
      result += "-";
    } else {
      assert.fail(`unknown field escape \\${escape}`);
    }
  }
  return result;
}

void test("oneLine replaces control, line-separator and bidi characters with one space each", () => {
  const controls = [
    "\n",
    "\r",
    "\t",
    "\u0000",
    "\u007f",
    "\u0085",
    "\u2028",
    "\u2029",
    "\u202a",
    "\u202b",
    "\u202c",
    "\u202d",
    "\u202e",
    "\u2066",
    "\u2067",
    "\u2068",
    "\u2069",
  ];
  for (const control of controls) {
    assert.equal(oneLine(`a${control}b`), "a b");
  }
  assert.equal(oneLine(controls.join("")), " ".repeat(controls.length));

  const text = "Hello & <world> \u{1f600} café";
  assert.equal(oneLine(text), text);
});

void test("oneLine cuts at the limit in code points and appends an ellipsis", () => {
  assert.equal(oneLine("a".repeat(201), 200), `${"a".repeat(200)}…`);
  const exact = "b".repeat(200);
  assert.equal(oneLine(exact, 200), exact);
  assert.ok(!oneLine(exact, 200).includes("…"));

  const astral = `${"a".repeat(199)}😀b`;
  assert.equal(oneLine(astral, 200), `${"a".repeat(199)}😀…`);
  const split = oneLine(`a${"😀".repeat(200)}`, 200);
  assert.equal(split, `a${"😀".repeat(199)}…`);
  assert.equal(Array.from(split).length, 201);

  const full = `${"a".repeat(2500)}\n${"b".repeat(2499)}`;
  const result = oneLine(full);
  assert.equal(result, `${"a".repeat(2500)} ${"b".repeat(2499)}`);
  assert.equal(result.length, 5000);
});

void test("oneLine cuts before replacing, leaving no trailing space from a dropped newline", () => {
  const text = `${"a".repeat(200)}\n`;
  assert.equal(oneLine(text, 200), `${"a".repeat(200)}…`);
});

void test("field escapes a value into one whitespace-free field", () => {
  assert.equal(field("critical reviewer A"), "critical\\sreviewer\\sA");
  assert.equal(field("a\\b"), "a\\\\b");
  assert.equal(field("-"), "\\-");
  assert.equal(field("--"), "--");
  assert.equal(field(""), "-");
  assert.equal(field(null), "-");
  assert.equal(field(undefined), "-");
  assert.equal(field("first\nsecond"), "first\\ssecond");
  assert.equal(field("tab\there"), "tab\\shere");
  assert.equal(field("line\u2028sep"), "line\\ssep");
});

void test("field round-trips through an unfield decoder", () => {
  const values = [
    "critical reviewer A",
    "a\\b",
    "literal \\s text",
    "-",
    "\\-",
    "mix \\ and \\s and \\-",
  ];
  for (const value of values) {
    assert.equal(unfield(field(value)), value);
  }

  const first = "critical reviewer A";
  const second = "-";
  const third = "back\\slash";
  const freeText = "free text with spaces";
  const line = [field(first), field(second), field(third), freeText].join(" ");
  const parts = line.split(" ");
  assert.equal(parts.length, 3 + freeText.split(" ").length);
  const decoded = parts.slice(0, 3).map(unfield);
  assert.deepEqual(decoded, [first, second, third]);
  assert.equal(parts.slice(3).join(" "), freeText);
});

void test("time formats UTC to the second and rejects garbage", () => {
  assert.equal(time("2026-12-22T10:15:02.123Z"), "2026-12-22T10:15:02Z");
  assert.equal(time("2026-12-22T10:15:02Z"), "2026-12-22T10:15:02Z");
  assert.equal(time("2026-12-22T11:15:02+01:00"), "2026-12-22T10:15:02Z");
  assert.equal(time("2026-12-22T10:15:02.123+01:00"), "2026-12-22T09:15:02Z");
  assert.equal(time("garbage"), "-");
  assert.equal(time(""), "-");
});

void test("age formats milliseconds as days, hours, minutes and seconds", () => {
  assert.equal(age(0), "0s");
  assert.equal(age(999), "0s");
  assert.equal(age(41_000), "41s");
  assert.equal(age(192_000), "3m12s");
  assert.equal(age(3_605_000), "1h0m5s");
  assert.equal(age(172_800_000), "2d0h0m0s");
  assert.equal(age(-1), "0s");
  assert.equal(age(-41_000), "0s");
});

void test("shortId and launchName shorten identifiers", () => {
  assert.equal(shortId("d", "0d708b54-aaaa-bbbb-cccc-dddddddddddd"), "d:0d708b54");
  assert.equal(shortId("m", "7ef430f4-1111-2222-3333-444444444444"), "m:7ef430f4");
  assert.equal(launchName("postal.14@3095203-1797897172"), "postal.14");
  assert.equal(launchName("human"), "human");
});

void test("party describes a human, a live launch name or a full launch ID", () => {
  const id = "postal.14@3095203-1797897172";
  assert.equal(party("human", false), "human");
  assert.equal(party("human", true), "human");
  assert.equal(party("human", undefined), "human");
  assert.equal(party("human", null), "human");
  assert.equal(party(id, false), "postal.14");
  assert.equal(party(id, true), id);
  assert.equal(party(id, undefined), id);
  assert.equal(party(id, null), id);
});

void test("recordStatusDelivery prints a live recipient by name and a retired or unknown one by full ID", () => {
  const message = "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02";
  const recipient = "postal.14@3095203-1797897172";
  const delivery = {
    recipient,
    to_project: "postal",
    state: "pending",
    wake: "waiting",
  };
  assert.equal(
    recordStatusDelivery({ ...delivery, to_retired: false }, { message }),
    "m:e2d94c18 postal.14 postal pending wake=waiting",
  );
  assert.equal(
    recordStatusDelivery({ ...delivery, to_retired: true }, { message }),
    `m:e2d94c18 ${recipient} postal pending wake=waiting`,
  );
  assert.equal(
    recordStatusDelivery(delivery, { message }),
    `m:e2d94c18 ${recipient} postal pending wake=waiting`,
  );
});

void test("recordInbox prints a live sender by name and a retired or unknown one by full ID", () => {
  const sender = "worker@1707900-1797296400";
  const delivery = {
    delivery: "b7a1f0e2-9c34-4d58-8e21-6f5a3c9d0b47",
    message: "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02",
    kind: "message",
    from: sender,
    from_project: "postal",
    sent_at: "2026-12-20T09:15:00.123Z",
    follows: null,
    text: "hi",
  };
  const line = (from: string): string =>
    `2026-12-20T09:15:00Z d:b7a1f0e2 m:e2d94c18 from ${from} postal - hi`;
  assert.equal(recordInbox({ ...delivery, from_retired: false }, { full: false }), line("worker"));
  assert.equal(recordInbox({ ...delivery, from_retired: true }, { full: false }), line(sender));
  assert.equal(recordInbox(delivery, { full: false }), line(sender));
});

void test("PREVIEW is the 200-code-point preview limit", () => {
  assert.equal(PREVIEW, 200);
});
