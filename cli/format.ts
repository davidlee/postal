/** Pure formatting helpers for the postal CLI's line output. */

/** Code points that oneLine replaces with a space. */
const REPLACED = /[\p{Cc}\p{Zl}\p{Zp}\u202A-\u202E\u2066-\u2069]/gu;

/** The preview limit, in code points. */
export const PREVIEW = 200;

/** Flatten control, line-separator and bidi characters, optionally cutting first to a code-point limit. */
export function oneLine(text: string, limit?: number): string {
  const codePoints = Array.from(text);
  const cut = limit !== undefined && codePoints.length > limit;
  const kept = cut ? codePoints.slice(0, limit).join("") : text;
  const flat = kept.replaceAll(REPLACED, " ");
  return cut ? `${flat}…` : flat;
}

/** A preview of possibly absent free text, or `-` when it is null. */
export function preview(text: string | null, full: boolean): string {
  if (text === null) {
    return "-";
  }
  return oneLine(text, full ? undefined : PREVIEW);
}

/** Encode a value as one whitespace-free field; absent or empty values become `-`. */
export function field(value: string | null | undefined): string {
  if (value === null || value === undefined || value === "") {
    return "-";
  }
  const encoded = oneLine(value).replaceAll("\\", "\\\\").replaceAll(" ", "\\s");
  return encoded === "-" ? "\\-" : encoded;
}

/** Format an ISO timestamp in UTC to the second; unparsable input becomes `-`. */
export function time(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) {
    return "-";
  }
  return `${date.toISOString().slice(0, 19)}Z`;
}

/** Format a duration in milliseconds as leading-zero-dropped days, hours, minutes and seconds. */
export function age(milliseconds: number): string {
  const total = Math.max(0, Math.floor(milliseconds / 1000));
  const days = Math.floor(total / 86_400);
  const hours = Math.floor((total % 86_400) / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const seconds = total % 60;
  const units: [number, string][] = [
    [days, "d"],
    [hours, "h"],
    [minutes, "m"],
    [seconds, "s"],
  ];
  const first = units.findIndex(([value]) => value > 0);
  return units
    .slice(first === -1 ? units.length - 1 : first)
    .map(([value, unit]) => `${value.toString()}${unit}`)
    .join("");
}

/** Shorten an ID to its kind tag and first eight characters. */
export function shortId(kind: "d" | "m", id: string): string {
  return `${kind}:${id.slice(0, 8)}`;
}

/** The launch name: the text before the first `@`. */
export function launchName(id: string): string {
  const at = id.indexOf("@");
  return at === -1 ? id : id.slice(0, at);
}

/** Describe a human, a live launch by name, or an otherwise full launch ID, as one field. */
export function party(id: string, retired: boolean | null | undefined): string {
  if (id === "human") {
    return "human";
  }
  if (retired === false) {
    return field(launchName(id));
  }
  return field(id);
}

type BrokerObject = Record<string, unknown>;

function readString(object: BrokerObject, key: string): string | null {
  const value = object[key];
  return typeof value === "string" ? value : null;
}

function readBoolean(object: BrokerObject, key: string): boolean | undefined {
  const value = object[key];
  return typeof value === "boolean" ? value : undefined;
}

function readNumber(object: BrokerObject, key: string): number | null {
  const value = object[key];
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function timeField(iso: string | null): string {
  return iso === null ? "-" : time(iso);
}

function idField(kind: "d" | "m", id: string | null): string {
  return id === null ? "-" : field(shortId(kind, id));
}

function partyField(id: string | null, retired: boolean | null | undefined): string {
  return id === null ? "-" : party(id, retired);
}

function reField(follows: string | null): string {
  return follows === null ? "-" : `re ${idField("m", follows)}`;
}

function aboutField(about: string | null): string {
  return `about ${idField("m", about)}`;
}

function wakeField(object: BrokerObject): string {
  return `wake=${field(readString(object, "wake"))}`;
}

function nameField(id: string | null): string {
  return id === null ? "-" : field(launchName(id));
}

/** One agent line for `list`. */
export function recordAgent(agent: BrokerObject): string {
  const retired = readBoolean(agent, "retired");
  const connected = readBoolean(agent, "connected");
  let state = "-";
  if (retired === true) {
    state = "retired";
  } else if (connected === true) {
    state = "connected";
  } else if (connected === false) {
    state = "disconnected";
  }
  return [
    field(readString(agent, "name")),
    field(readString(agent, "project")),
    field(readString(agent, "harness")),
    field(readString(agent, "confinement")),
    state,
    field(readString(agent, "launch")),
    field(readString(agent, "role")),
    preview(readString(agent, "summary"), false),
  ].join(" ");
}

/** The line for a `send` result. */
export function recordSend(value: BrokerObject): string {
  const message = idField("m", readString(value, "message"));
  const delivery = idField("d", readString(value, "delivery"));
  return `${message} ${delivery} ${wakeField(value)}`;
}

/** One inbox line for a letter or a stranded notice. */
export function recordInbox(delivery: BrokerObject, options: { full: boolean }): string {
  if (readString(delivery, "kind") === "stranded-notice") {
    return recordInboxNotice(delivery);
  }
  const head = [
    timeField(readString(delivery, "sent_at")),
    idField("d", readString(delivery, "delivery")),
    idField("m", readString(delivery, "message")),
    "from",
    partyField(readString(delivery, "from"), readBoolean(delivery, "from_retired")),
    field(readString(delivery, "from_project")),
    reField(readString(delivery, "follows")),
  ];
  return [...head, preview(readString(delivery, "text"), options.full)].join(" ");
}

function recordInboxNotice(delivery: BrokerObject): string {
  return [
    timeField(readString(delivery, "sent_at")),
    idField("d", readString(delivery, "delivery")),
    idField("m", readString(delivery, "message")),
    "stranded",
    partyField(readString(delivery, "recipient"), true),
    field(readString(delivery, "recipient_project")),
    aboutField(readString(delivery, "about")),
  ].join(" ");
}

/** The line for a `reply` result. */
export function recordReply(value: BrokerObject): string {
  return `${idField("m", readString(value, "message"))} ${wakeField(value)}`;
}

/** One line for an acknowledged delivery ID. */
export function recordAck(id: string | null): string {
  return `acknowledged ${idField("d", id)}`;
}

/** One status line for a delivery of a message. */
export function recordStatusDelivery(
  delivery: BrokerObject,
  options: { message: string | null },
): string {
  return [
    idField("m", options.message),
    partyField(readString(delivery, "recipient"), readBoolean(delivery, "to_retired")),
    field(readString(delivery, "to_project")),
    field(readString(delivery, "state")),
    wakeField(delivery),
  ].join(" ");
}

function isOwnAddress(entry: BrokerObject, own: string): boolean {
  const to = readString(entry, "to");
  if (to === null) {
    return false;
  }
  if (own === "human") {
    return to === "human";
  }
  return to === own || (readBoolean(entry, "to_retired") === false && launchName(to) === own);
}

function threadLetterParts(entry: BrokerObject, own: string, full: boolean): string[] {
  const ownTo = isOwnAddress(entry, own);
  const project = readString(entry, ownTo ? "from_project" : "to_project");
  return [
    timeField(readString(entry, "sent_at")),
    idField("m", readString(entry, "message")),
    idField("d", readString(entry, "delivery")),
    partyField(readString(entry, "from"), readBoolean(entry, "from_retired")),
    "->",
    partyField(readString(entry, "to"), readBoolean(entry, "to_retired")),
    field(project),
    field(readString(entry, "state")),
    reField(readString(entry, "follows")),
    preview(readString(entry, "text"), full),
  ];
}

function threadNoticeParts(entry: BrokerObject): string[] {
  return [
    timeField(readString(entry, "sent_at")),
    idField("m", readString(entry, "message")),
    idField("d", readString(entry, "delivery")),
    "postal",
    "->",
    partyField(readString(entry, "to"), readBoolean(entry, "to_retired")),
    field(readString(entry, "retired")),
    field(readString(entry, "retired_project")),
    field(readString(entry, "state")),
    aboutField(readString(entry, "about")),
  ];
}

function threadParts(entry: BrokerObject, options: { own: string; full: boolean }): string[] {
  if (readString(entry, "kind") === "stranded-notice") {
    return threadNoticeParts(entry);
  }
  return threadLetterParts(entry, options.own, options.full);
}

/** One thread record for a message or notice. */
export function recordThreadEntry(
  entry: BrokerObject,
  options: { own: string; full: boolean },
): string {
  return threadParts(entry, options).join(" ");
}

function ageSince(oldest: string | null, now: Date): string {
  if (oldest === null) {
    return "-";
  }
  const started = Date.parse(oldest);
  return Number.isNaN(started) ? "-" : age(now.getTime() - started);
}

/** One queue summary line. */
export function recordQueue(queue: BrokerObject, options: { now: Date }): string {
  const count = readNumber(queue, "count");
  return [
    field(readString(queue, "project")),
    nameField(readString(queue, "address")),
    count === null ? "-" : String(count),
    ageSince(readString(queue, "oldest_at"), options.now),
    field(readString(queue, "wake")),
  ].join(" ");
}

/** One queued delivery for a named queue, with its wake inserted before the last field. */
export function recordQueueDelivery(
  delivery: BrokerObject,
  options: { own: string; full: boolean },
): string {
  const parts = threadParts(delivery, options);
  parts.splice(parts.length - 1, 0, wakeField(delivery));
  return parts.join(" ");
}

/** One stranded delivery line for `queues --stranded`. */
export function recordStranding(entry: BrokerObject, options: { full: boolean }): string {
  return [
    timeField(readString(entry, "sent_at")),
    idField("m", readString(entry, "message")),
    idField("d", readString(entry, "delivery")),
    partyField(readString(entry, "from"), readBoolean(entry, "from_retired")),
    "->",
    field(readString(entry, "to")),
    field(readString(entry, "to_project")),
    preview(readString(entry, "text"), options.full),
  ].join(" ");
}

/** The final stranded count line of `queues`. */
export function recordStranded(value: BrokerObject): string {
  const count = readNumber(value, "stranded");
  return `stranded ${count === null ? "-" : String(count)}`;
}

/** The line for a `cap` result. */
export function recordCap(value: BrokerObject): string {
  const cap = readNumber(value, "cap");
  const sends = readNumber(value, "sends");
  const turn = readBoolean(value, "turn");
  let turnText = "-";
  if (turn === true) {
    turnText = "known";
  } else if (turn === false) {
    turnText = "unknown";
  }
  return [
    nameField(readString(value, "launch")),
    `cap=${cap === null ? "-" : String(cap)}`,
    `source=${field(readString(value, "source"))}`,
    `sends=${sends === null ? "-" : String(sends)}`,
    `turn=${turnText}`,
  ].join(" ");
}
