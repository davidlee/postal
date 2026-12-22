import assert from "node:assert/strict";
import test from "node:test";
import {
  age,
  eventMatches,
  field,
  gapObject,
  gapRecord,
  launchName,
  oneLine,
  PREVIEW,
  party,
  recordEvent,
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

const AT = "2026-12-22T10:15:02.123Z";
const TIME = "2026-12-22T10:15:02Z";
const MESSAGE_ID = "7ef430f4-1111-2222-3333-444444444444";
const DELIVERY_ID = "0d708b54-aaaa-bbbb-cccc-dddddddddddd";
const NOTICE_DELIVERY_ID = "f6991549-1111-2222-3333-444444444444";
const ABOUT_ID = "e2d94c18-70ab-4f36-9b5e-1a8c6d3f7e02";
const LAUNCH = "postal.14@3095203-1797897172";
const SECOND_LAUNCH = "postal.14@7777777-6666666666";
const OTHER_LAUNCH = "postal.16@1707990-1797296500";
const RETIRED_LAUNCH = "postal.9@9999999-8888888888";
const LAUNCH_A = "postal.1@1111111-1111111111";
const LAUNCH_B = "postal.2@2222222-2222222222";

function messageEvent(options: {
  from: string;
  fromProject: string | null;
  to: string;
  toProject: string | null;
}): Record<string, unknown> {
  return {
    type: "event",
    event: "message",
    at: AT,
    message: MESSAGE_ID,
    delivery: DELIVERY_ID,
    from: options.from,
    from_project: options.fromProject,
    to: options.to,
    to_project: options.toProject,
    follows: null,
    reply_to: null,
    quiet: false,
    wake: "quiet",
    bytes: 2,
    text: "hi",
  };
}

function ackEvent(options: {
  from: string | null;
  fromProject: string | null;
  to: string;
  toProject: string | null;
  retired?: string | null;
  retiredProject?: string | null;
}): Record<string, unknown> {
  return {
    type: "event",
    event: "ack",
    at: AT,
    delivery: DELIVERY_ID,
    message: MESSAGE_ID,
    from: options.from,
    from_project: options.fromProject,
    to: options.to,
    to_project: options.toProject,
    retired: options.retired ?? null,
    retired_project: options.retiredProject ?? null,
  };
}

void test("recordEvent prints a message with preview and full text", () => {
  const body = `${"x".repeat(200)}end`;
  const event = {
    type: "event",
    event: "message",
    at: AT,
    message: MESSAGE_ID,
    delivery: DELIVERY_ID,
    from: LAUNCH,
    from_project: "postal",
    to: "human",
    to_project: null,
    follows: null,
    reply_to: null,
    quiet: true,
    wake: "quiet",
    bytes: 203,
    text: body,
  };
  const head = `${TIME} message m:7ef430f4 d:0d708b54 postal.14 postal -> human - wake=quiet`;
  assert.equal(recordEvent(event, { full: false }), `${head} ${"x".repeat(200)}…`);
  assert.equal(recordEvent(event, { full: true }), `${head} ${body}`);
});

void test("recordEvent escapes a party and project with spaces and prints human with a null project", () => {
  const event = {
    type: "event",
    event: "message",
    at: AT,
    message: MESSAGE_ID,
    delivery: DELIVERY_ID,
    from: "reviewer one@1111111-2222222222",
    from_project: "critical reviewer A",
    to: "human",
    to_project: null,
    follows: null,
    reply_to: null,
    quiet: false,
    wake: "quiet",
    bytes: 2,
    text: "hi",
  };
  assert.equal(
    recordEvent(event, { full: false }),
    `${TIME} message m:7ef430f4 d:0d708b54 reviewer\\sone critical\\sreviewer\\sA -> human - wake=quiet hi`,
  );
});

void test("recordEvent prints a stranded-notice", () => {
  const event = {
    type: "event",
    event: "stranded-notice",
    at: AT,
    message: MESSAGE_ID,
    delivery: NOTICE_DELIVERY_ID,
    about: ABOUT_ID,
    to: "human",
    to_project: null,
    retired: LAUNCH,
    retired_project: "postal",
  };
  assert.equal(
    recordEvent(event, { full: false }),
    `${TIME} stranded-notice m:7ef430f4 d:f6991549 postal.14 postal -> human - about m:e2d94c18`,
  );
});

void test("recordEvent prints an ack of a letter and an ack of a notice", () => {
  const letterAck = ackEvent({
    from: LAUNCH,
    fromProject: "postal",
    to: "human",
    toProject: null,
  });
  assert.equal(
    recordEvent(letterAck, { full: false }),
    `${TIME} ack m:7ef430f4 d:0d708b54 postal.14 postal -> human -`,
  );

  const noticeAck = ackEvent({
    from: null,
    fromProject: null,
    to: "human",
    toProject: null,
    retired: RETIRED_LAUNCH,
    retiredProject: "old",
  });
  assert.equal(
    recordEvent(noticeAck, { full: false }),
    `${TIME} ack m:7ef430f4 d:0d708b54 postal.9 old -> human -`,
  );
});

void test("recordEvent prints a stranded delivery", () => {
  const event = {
    type: "event",
    event: "stranded",
    at: AT,
    delivery: DELIVERY_ID,
    message: MESSAGE_ID,
    from: LAUNCH,
    from_project: "postal",
    to: RETIRED_LAUNCH,
    to_project: "old",
  };
  assert.equal(
    recordEvent(event, { full: false }),
    `${TIME} stranded m:7ef430f4 d:0d708b54 postal.14 postal -> postal.9 old`,
  );
});

void test("recordEvent prints a wake with deliveries, truncation and history placeholders", () => {
  const live = {
    type: "event",
    event: "wake",
    at: AT,
    launch: LAUNCH,
    project: "postal",
    status: "attempting",
    hint: "hint-1",
    count: 2,
    deliveries: [DELIVERY_ID, NOTICE_DELIVERY_ID],
    truncated: false,
  };
  assert.equal(
    recordEvent(live, { full: false }),
    `${TIME} wake postal.14 postal attempting count=2 d:0d708b54 d:f6991549`,
  );

  const truncated = { ...live, count: 250, truncated: true };
  assert.equal(
    recordEvent(truncated, { full: false }),
    `${TIME} wake postal.14 postal attempting count=250 d:0d708b54 d:f6991549 …`,
  );

  const history = { ...live, hint: null, count: null, deliveries: null, truncated: null };
  assert.equal(
    recordEvent(history, { full: false }),
    `${TIME} wake postal.14 postal attempting count=? deliveries=?`,
  );
});

void test("recordEvent prints a wake-result with a reason and with null", () => {
  const base = {
    type: "event",
    event: "wake-result",
    at: AT,
    launch: LAUNCH,
    project: "postal",
    hint: "hint-1",
    outcome: "requested",
    reason: null,
  };
  assert.equal(
    recordEvent(base, { full: false }),
    `${TIME} wake-result postal.14 postal requested -`,
  );

  const withReason = { ...base, outcome: "uncertain", reason: "timed\nout" };
  assert.equal(
    recordEvent(withReason, { full: false }),
    `${TIME} wake-result postal.14 postal uncertain timed out`,
  );
});

void test("recordEvent prints a launch registered by name and retired by full ID", () => {
  const registered = {
    type: "event",
    event: "launch",
    at: AT,
    launch: OTHER_LAUNCH,
    project: "postal",
    change: "registered",
    harness: "claude",
    confinement: "unjailed",
  };
  assert.equal(
    recordEvent(registered, { full: false }),
    `${TIME} launch postal.16 postal registered claude unjailed`,
  );

  const retired = { ...registered, launch: LAUNCH, change: "retired" };
  assert.equal(
    recordEvent(retired, { full: false }),
    `${TIME} launch postal.14@3095203-1797897172 postal retired claude unjailed`,
  );
});

void test("recordEvent prints a cap set and cleared", () => {
  const set = {
    type: "event",
    event: "cap",
    at: AT,
    launch: LAUNCH,
    project: "postal",
    cap: 10,
  };
  assert.equal(recordEvent(set, { full: false }), `${TIME} cap postal.14 postal 10`);

  const cleared = { ...set, cap: null };
  assert.equal(recordEvent(cleared, { full: false }), `${TIME} cap postal.14 postal -`);
});

void test("recordEvent prints only time and event name for an unknown event", () => {
  const event = {
    type: "event",
    event: "future-kind",
    at: AT,
    from: LAUNCH,
    to: "human",
    launch: LAUNCH,
    project: "postal",
    cap: 10,
  };
  assert.equal(recordEvent(event, { full: false }), `${TIME} future-kind`);
});

void test("gapRecord and gapObject format a lost connection", () => {
  const now = new Date("2026-12-22T10:22:31.987Z");
  assert.equal(gapRecord(now), "2026-12-22T10:22:31Z gap connection lost; events may be missing");
  assert.deepEqual(gapObject(now), {
    type: "gap",
    at: "2026-12-22T10:22:31.987Z",
    reason: "connection lost",
  });
  assert.equal(
    JSON.stringify(gapObject(now)),
    '{"type":"gap","at":"2026-12-22T10:22:31.987Z","reason":"connection lost"}',
  );
});

void test("eventMatches --from postal.1 does not match postal.14", () => {
  const event = messageEvent({
    from: LAUNCH,
    fromProject: "postal",
    to: "human",
    toProject: null,
  });
  assert.equal(eventMatches(event, { from: "postal.1" }), false);
  assert.equal(eventMatches(event, { from: "postal.14" }), true);
  assert.equal(eventMatches(event, { from: LAUNCH }), true);
  assert.equal(eventMatches(event, { from: "postal.14@0000000-0000000000" }), false);
});

void test("eventMatches a name matches every launch of that name and an ID matches one launch", () => {
  const first = messageEvent({
    from: LAUNCH,
    fromProject: "postal",
    to: "human",
    toProject: null,
  });
  const second = messageEvent({
    from: SECOND_LAUNCH,
    fromProject: "postal",
    to: "human",
    toProject: null,
  });
  assert.equal(eventMatches(first, { from: "postal.14" }), true);
  assert.equal(eventMatches(second, { from: "postal.14" }), true);
  assert.equal(eventMatches(first, { from: LAUNCH }), true);
  assert.equal(eventMatches(second, { from: LAUNCH }), false);
  assert.equal(eventMatches(first, { from: SECOND_LAUNCH }), false);
  assert.equal(eventMatches(second, { from: SECOND_LAUNCH }), true);
});

void test("eventMatches --to human matches messages and acks to the human", () => {
  const toHuman = messageEvent({
    from: LAUNCH,
    fromProject: "postal",
    to: "human",
    toProject: null,
  });
  const toLaunch = messageEvent({
    from: "human",
    fromProject: null,
    to: LAUNCH,
    toProject: "postal",
  });
  const ackHuman = ackEvent({
    from: LAUNCH,
    fromProject: "postal",
    to: "human",
    toProject: null,
  });
  assert.equal(eventMatches(toHuman, { to: "human" }), true);
  assert.equal(eventMatches(toLaunch, { to: "human" }), false);
  assert.equal(eventMatches(toLaunch, { to: "postal.14" }), true);
  assert.equal(eventMatches(toLaunch, { from: "human" }), true);
  assert.equal(eventMatches(ackHuman, { to: "human" }), true);
});

void test("eventMatches --project A matches only A's messages and acks to the human", () => {
  const messageA = messageEvent({
    from: LAUNCH_A,
    fromProject: "A",
    to: "human",
    toProject: null,
  });
  const messageB = messageEvent({
    from: LAUNCH_B,
    fromProject: "B",
    to: "human",
    toProject: null,
  });
  const ackA = ackEvent({
    from: LAUNCH_A,
    fromProject: "A",
    to: "human",
    toProject: null,
  });
  const ackB = ackEvent({
    from: LAUNCH_B,
    fromProject: "B",
    to: "human",
    toProject: null,
  });
  assert.equal(eventMatches(messageA, { project: "A" }), true);
  assert.equal(eventMatches(messageB, { project: "A" }), false);
  assert.equal(eventMatches(ackA, { project: "A" }), true);
  assert.equal(eventMatches(ackB, { project: "A" }), false);
  assert.equal(eventMatches(messageA, { project: "B" }), false);
  assert.equal(eventMatches(ackA, { project: "B" }), false);
});

void test("eventMatches matches a notice and its ack by retired_project and retired launch", () => {
  const notice = {
    type: "event",
    event: "stranded-notice",
    at: AT,
    message: MESSAGE_ID,
    delivery: NOTICE_DELIVERY_ID,
    about: ABOUT_ID,
    to: "human",
    to_project: null,
    retired: RETIRED_LAUNCH,
    retired_project: "old",
  };
  const ack = {
    type: "event",
    event: "ack",
    at: AT,
    delivery: NOTICE_DELIVERY_ID,
    message: MESSAGE_ID,
    from: null,
    from_project: null,
    to: "human",
    to_project: null,
    retired: RETIRED_LAUNCH,
    retired_project: "old",
  };
  for (const event of [notice, ack]) {
    assert.equal(eventMatches(event, { project: "old" }), true);
    assert.equal(eventMatches(event, { project: "postal" }), false);
    assert.equal(eventMatches(event, { from: "postal.9" }), true);
    assert.equal(eventMatches(event, { from: RETIRED_LAUNCH }), true);
    assert.equal(eventMatches(event, { from: "postal.14" }), false);
    assert.equal(eventMatches(event, { to: "human" }), true);
  }
});

void test("eventMatches matches wake, wake-result, launch and cap by launch for --to and --from", () => {
  const wake = {
    type: "event",
    event: "wake",
    at: AT,
    launch: LAUNCH,
    project: "postal",
    status: "attempting",
    hint: "hint-1",
    count: 1,
    deliveries: [DELIVERY_ID],
    truncated: false,
  };
  const wakeResult = {
    type: "event",
    event: "wake-result",
    at: AT,
    launch: LAUNCH,
    project: "postal",
    hint: "hint-1",
    outcome: "requested",
    reason: null,
  };
  const launch = {
    type: "event",
    event: "launch",
    at: AT,
    launch: LAUNCH,
    project: "postal",
    change: "retired",
    harness: "claude",
    confinement: "unjailed",
  };
  const cap = {
    type: "event",
    event: "cap",
    at: AT,
    launch: LAUNCH,
    project: "postal",
    cap: 10,
  };
  for (const event of [wake, wakeResult, launch, cap]) {
    assert.equal(eventMatches(event, { to: "postal.14" }), true);
    assert.equal(eventMatches(event, { from: "postal.14" }), true);
    assert.equal(eventMatches(event, { to: LAUNCH }), true);
    assert.equal(eventMatches(event, { from: LAUNCH }), true);
    assert.equal(eventMatches(event, { to: "postal.1" }), false);
    assert.equal(eventMatches(event, { from: "postal.1" }), false);
    assert.equal(eventMatches(event, { project: "postal" }), true);
  }
});

void test("eventMatches requires both --to and --from to match when both are given", () => {
  const event = messageEvent({
    from: LAUNCH_A,
    fromProject: "A",
    to: LAUNCH_B,
    toProject: "B",
  });
  assert.equal(eventMatches(event, { from: "postal.1", to: "postal.2" }), true);
  assert.equal(eventMatches(event, { from: "postal.1", to: "postal.1" }), false);
  assert.equal(eventMatches(event, { from: "postal.2", to: "postal.2" }), false);
  assert.equal(eventMatches(event, { from: "postal.1", to: "postal.2", project: "A" }), true);
  assert.equal(eventMatches(event, { from: "postal.1", to: "postal.2", project: "B" }), true);
  assert.equal(eventMatches(event, { from: "postal.1", to: "postal.2", project: "C" }), false);
});

void test("eventMatches ignores undefined filters and unknown kinds match no party filter", () => {
  const message = messageEvent({
    from: LAUNCH,
    fromProject: "postal",
    to: "human",
    toProject: null,
  });
  assert.equal(eventMatches(message, {}), true);
  assert.equal(eventMatches(message, { from: undefined, to: undefined, project: undefined }), true);

  const unknown = {
    type: "event",
    event: "mystery",
    at: AT,
    from: LAUNCH,
    from_project: "postal",
    to: "human",
    to_project: null,
    retired: LAUNCH,
    retired_project: "postal",
    launch: LAUNCH,
    project: "postal",
  };
  assert.equal(eventMatches(unknown, {}), true);
  assert.equal(eventMatches(unknown, { from: "postal.14" }), false);
  assert.equal(eventMatches(unknown, { from: LAUNCH }), false);
  assert.equal(eventMatches(unknown, { to: "human" }), false);
  assert.equal(eventMatches(unknown, { to: "postal.14" }), false);
});
