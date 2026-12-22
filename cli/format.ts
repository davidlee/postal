/** Pure formatting helpers for the postal CLI's line output. */
import { isJsonArray, isJsonObject } from "../client/protocol.ts";

/** Code points that oneLine replaces with a space. */
const REPLACED = /[\p{Cc}\p{Zl}\p{Zp}\u202A-\u202E\u2066-\u2069]/gu;

/** The preview limit, in code points. */
export const PREVIEW = 200;

/** Written to stderr when an answer says `more`. */
export const MORE_TEXT = "postal: more entries than shown\n";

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

/** A rally's ID as the human sees and types it: its first eight characters. */
export function shortRally(id: string): string {
  return id.slice(0, 8);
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

/** The line for a `rally-stop` result. */
export function recordRallyStop(value: BrokerObject): string {
  const rally = readString(value, "rally");
  const reason = readString(value, "reason");
  return `rally ${rally === null ? "-" : shortRally(rally)} ended ${field(reason)}`;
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

/** The kind of a notice from a rally: it has no sender and is not a reply. */
function rallyNoticeKind(entry: BrokerObject): string | null {
  const kind = readString(entry, "kind");
  return kind === "turn-notice" || kind === "rally-notice" ? kind : null;
}

function rallyNoticeField(entry: BrokerObject, kind: string): string {
  const rally = readString(entry, "rally");
  return `${kind} rally ${rally === null ? "-" : shortRally(rally)}`;
}

function threadLetterParts(entry: BrokerObject, own: string, full: boolean): string[] {
  const notice = rallyNoticeKind(entry);
  const ownTo = notice === null && isOwnAddress(entry, own);
  const project = readString(entry, ownTo ? "from_project" : "to_project");
  return [
    timeField(readString(entry, "sent_at")),
    idField("m", readString(entry, "message")),
    idField("d", readString(entry, "delivery")),
    notice === null
      ? partyField(readString(entry, "from"), readBoolean(entry, "from_retired"))
      : "postal",
    "->",
    partyField(readString(entry, "to"), readBoolean(entry, "to_retired")),
    field(project),
    field(readString(entry, "state")),
    notice === null ? reField(readString(entry, "follows")) : rallyNoticeField(entry, notice),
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

/** The filters of `tail`, as passed to `eventMatches`. */
export interface EventFilters {
  from?: string | undefined;
  to?: string | undefined;
  project?: string | undefined;
}

/** The object `tail --json` writes for a lost connection. */
export interface GapObject {
  type: "gap";
  at: string;
  reason: "connection lost";
}

function eventPartyField(id: string | null): string {
  return id === null ? "-" : party(id, false);
}

function fullIdField(id: string | null): string {
  return id === null ? "-" : field(id);
}

function eventHead(event: BrokerObject): string[] {
  return [timeField(readString(event, "at")), field(readString(event, "event"))];
}

interface EventParty {
  id: string | null;
  project: string | null;
}

interface EventParties {
  from: EventParty | null;
  to: EventParty | null;
  /** The parties of a symmetric event: `--from` and `--to` each match it when any of them matches. */
  either?: EventParty[];
}

function fieldParty(event: BrokerObject, idKey: string, projectKey: string): EventParty {
  return { id: readString(event, idKey), project: readString(event, projectKey) };
}

function fromToParties(event: BrokerObject): EventParties {
  return {
    from: fieldParty(event, "from", "from_project"),
    to: fieldParty(event, "to", "to_project"),
  };
}

function ackParties(event: BrokerObject): EventParties {
  const from =
    readString(event, "from") === null
      ? fieldParty(event, "retired", "retired_project")
      : fieldParty(event, "from", "from_project");
  return { from, to: fieldParty(event, "to", "to_project") };
}

function retiredNoticeParties(event: BrokerObject): EventParties {
  return {
    from: fieldParty(event, "retired", "retired_project"),
    to: fieldParty(event, "to", "to_project"),
  };
}

function launchEventParties(event: BrokerObject): EventParties {
  const launch = fieldParty(event, "launch", "project");
  return { from: launch, to: launch };
}

/** A rally notice has no sender: only its recipient. */
function noticeParties(event: BrokerObject): EventParties {
  return { from: null, to: fieldParty(event, "to", "to_project") };
}

/** A pass goes from the old holder to the new one. */
function turnPassedParties(event: BrokerObject): EventParties {
  return fromToParties({ ...event, from_project: event["project"], to_project: event["project"] });
}

function rallyPartyIds(event: BrokerObject): string[] {
  const parties = event["parties"];
  const ids = isJsonArray(parties)
    ? parties.map((entry) => (isJsonObject(entry) ? readString(entry, "launch") : null))
    : [];
  return ids.filter((id) => id !== null);
}

/** Every other rally event belongs to both its parties alike. */
function symmetricRallyParties(event: BrokerObject): EventParties {
  const project = readString(event, "project");
  return { from: null, to: null, either: rallyPartyIds(event).map((id) => ({ id, project })) };
}

const SYMMETRIC_RALLY_EVENTS = [
  "rally-opened",
  "rally-refused",
  "rally-nudged",
  "rally-paused",
  "rally-stalled",
  "rally-resumed",
  "referee-faulted",
  "rally-ended",
];

const EVENT_PARTIES = new Map<string, (event: BrokerObject) => EventParties>([
  ["turn-notice", noticeParties],
  ["rally-notice", noticeParties],
  ["turn-passed", turnPassedParties],
  ...SYMMETRIC_RALLY_EVENTS.map((name): [string, (event: BrokerObject) => EventParties] => [
    name,
    symmetricRallyParties,
  ]),
  ["message", fromToParties],
  ["stranded", fromToParties],
  ["ack", ackParties],
  ["stranded-notice", retiredNoticeParties],
  ["wake", launchEventParties],
  ["wake-result", launchEventParties],
  ["launch", launchEventParties],
  ["cap", launchEventParties],
]);

function eventParties(event: BrokerObject): EventParties {
  const kind = readString(event, "event");
  const extract = kind === null ? undefined : EVENT_PARTIES.get(kind);
  return extract === undefined ? { from: null, to: null } : extract(event);
}

function partyFields(partyValue: EventParty | null): string[] {
  const id = partyValue === null ? null : partyValue.id;
  const project = partyValue === null ? null : partyValue.project;
  return [eventPartyField(id), field(project)];
}

function mailPrefix(event: BrokerObject): string[] {
  const parties = eventParties(event);
  return [
    ...eventHead(event),
    idField("m", readString(event, "message")),
    idField("d", readString(event, "delivery")),
    ...partyFields(parties.from),
    "->",
    ...partyFields(parties.to),
  ];
}

function messageEventParts(event: BrokerObject, full: boolean): string[] {
  return [...mailPrefix(event), wakeField(event), preview(readString(event, "text"), full)];
}

function noticeEventParts(event: BrokerObject): string[] {
  return [...mailPrefix(event), aboutField(readString(event, "about"))];
}

/** A turn notice or a rally notice: a message event with no sender, and the rally it belongs to. */
function rallyNoticeEventParts(event: BrokerObject, full: boolean): string[] {
  const rally = readString(event, "rally");
  return [
    ...eventHead(event),
    idField("m", readString(event, "message")),
    idField("d", readString(event, "delivery")),
    "postal",
    "->",
    ...partyFields(eventParties(event).to),
    `rally ${rally === null ? "-" : shortRally(rally)}`,
    wakeField(event),
    preview(readString(event, "text"), full),
  ];
}

function rallyEventHead(event: BrokerObject): string[] {
  const rally = readString(event, "rally");
  return [
    ...eventHead(event),
    rally === null ? "-" : shortRally(rally),
    field(readString(event, "project")),
    field(readString(event, "referee")),
    field(readString(event, "reference")),
  ];
}

/** A rally event: the rally, its project, referee and reference, its parties, and the one extra field it may carry. */
function rallyEventParts(extra?: string): EventParts {
  return (event) => [
    ...rallyEventHead(event),
    ...rallyPartyIds(event).map((id) => eventPartyField(id)),
    ...(extra === undefined ? [] : [field(readString(event, extra))]),
  ];
}

function turnPassedEventParts(event: BrokerObject): string[] {
  const round = readNumber(event, "round");
  const limit = readNumber(event, "limit");
  return [
    ...rallyEventHead(event),
    eventPartyField(readString(event, "from")),
    "->",
    eventPartyField(readString(event, "to")),
    `round ${round === null ? "-" : String(round)}/${limit === null ? "-" : String(limit)}`,
  ];
}

function ackEventParts(event: BrokerObject): string[] {
  return mailPrefix(event);
}

function strandedEventParts(event: BrokerObject): string[] {
  return mailPrefix(event);
}

function wakeDeliveryFields(event: BrokerObject): string[] {
  const raw = event["deliveries"];
  const fields: string[] = [];
  if (isJsonArray(raw)) {
    for (const id of raw) {
      if (typeof id === "string") {
        fields.push(idField("d", id));
      }
    }
  }
  if (readBoolean(event, "truncated") === true) {
    fields.push("…");
  }
  return fields;
}

function wakeEventParts(event: BrokerObject): string[] {
  const head = [
    ...eventHead(event),
    eventPartyField(readString(event, "launch")),
    field(readString(event, "project")),
    field(readString(event, "status")),
  ];
  const count = readNumber(event, "count");
  if (count === null) {
    return [...head, "count=?", "deliveries=?"];
  }
  return [...head, `count=${String(count)}`, ...wakeDeliveryFields(event)];
}

function reasonField(reason: string | null): string {
  return reason === null ? "-" : oneLine(reason);
}

function wakeResultEventParts(event: BrokerObject): string[] {
  return [
    ...eventHead(event),
    eventPartyField(readString(event, "launch")),
    field(readString(event, "project")),
    field(readString(event, "outcome")),
    reasonField(readString(event, "reason")),
  ];
}

function launchEventParts(event: BrokerObject): string[] {
  const launch = readString(event, "launch");
  const change = readString(event, "change");
  const launchField = change === "retired" ? fullIdField(launch) : eventPartyField(launch);
  return [
    ...eventHead(event),
    launchField,
    field(readString(event, "project")),
    field(change),
    field(readString(event, "harness")),
    field(readString(event, "confinement")),
  ];
}

function capEventParts(event: BrokerObject): string[] {
  const cap = readNumber(event, "cap");
  return [
    ...eventHead(event),
    eventPartyField(readString(event, "launch")),
    field(readString(event, "project")),
    cap === null ? "-" : String(cap),
  ];
}

type EventParts = (event: BrokerObject, full: boolean) => string[];

/** The field that a rally event carries beyond the common ones. */
const EXTRA_FIELD = new Map([
  ["referee-faulted", "code"],
  ["rally-ended", "reason"],
]);

const EVENT_PARTS = new Map<string, EventParts>([
  ["message", messageEventParts],
  ["turn-notice", rallyNoticeEventParts],
  ["rally-notice", rallyNoticeEventParts],
  ["turn-passed", turnPassedEventParts],
  ...SYMMETRIC_RALLY_EVENTS.map((name): [string, EventParts] => [
    name,
    rallyEventParts(EXTRA_FIELD.get(name)),
  ]),
  ["stranded-notice", noticeEventParts],
  ["ack", ackEventParts],
  ["stranded", strandedEventParts],
  ["wake", wakeEventParts],
  ["wake-result", wakeResultEventParts],
  ["launch", launchEventParts],
  ["cap", capEventParts],
]);

/** One `tail` event line, with the event's fields in the fixed table order. */
export function recordEvent(event: BrokerObject, options: { full: boolean }): string {
  const kind = readString(event, "event");
  const parts = kind === null ? undefined : EVENT_PARTS.get(kind);
  const fields = parts === undefined ? eventHead(event) : parts(event, options.full);
  return fields.join(" ");
}

function partyMatches(id: string | null, filter: string): boolean {
  if (id === null) {
    return false;
  }
  if (filter.includes("@")) {
    return id === filter;
  }
  if (filter === "human") {
    return id === "human";
  }
  return launchName(id) === filter;
}

const PROJECT_FIELDS = ["from_project", "to_project", "retired_project", "project"] as const;

function hasProject(event: BrokerObject, project: string): boolean {
  return PROJECT_FIELDS.some((key) => readString(event, key) === project);
}

function matchesParty(id: string | null, filter: string | undefined): boolean {
  return filter === undefined || partyMatches(id, filter);
}

function partyId(partyValue: EventParty | null): string | null {
  return partyValue === null ? null : partyValue.id;
}

function matchesParties(
  event: BrokerObject,
  from: string | undefined,
  to: string | undefined,
): boolean {
  const { from: sender, to: recipient, either } = eventParties(event);
  const matches = (side: EventParty | null, filter: string | undefined): boolean =>
    either === undefined
      ? matchesParty(partyId(side), filter)
      : filter === undefined || either.some((one) => matchesParty(one.id, filter));
  return matches(sender, from) && matches(recipient, to);
}

/** Whether an event passes `tail`'s `--from`, `--to` and `--project` filters. */
export function eventMatches(event: BrokerObject, filters: EventFilters): boolean {
  const { from, to, project } = filters;
  const projectOk = project === undefined || hasProject(event, project);
  return projectOk && matchesParties(event, from, to);
}

/** The `tail` line for a lost connection. */
export function gapRecord(now: Date): string {
  return `${time(now.toISOString())} gap connection lost; events may be missing`;
}

/** The `tail --json` object for a lost connection. */
export function gapObject(now: Date): GapObject {
  return { type: "gap", at: now.toISOString(), reason: "connection lost" };
}
