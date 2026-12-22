/** The command table and shared connect/request/print path for the postal CLI. */
import { randomUUID } from "node:crypto";
import { type ParseArgsOptionsConfig, parseArgs } from "node:util";
import { type Client, connectClient, PostalUnavailable, type Times } from "../client/connection.ts";
import {
  adminHello,
  humanHello,
  isJsonArray,
  isJsonObject,
  readRallyShow,
  type Request,
  type RequestFields,
  type RequestType,
} from "../client/protocol.ts";
import { rallyBlock } from "../client/rally-text.ts";
import {
  field,
  MORE_TEXT,
  oneLine,
  recordAck,
  recordAgent,
  recordCap,
  recordInbox,
  recordQueue,
  recordQueueDelivery,
  recordReply,
  recordRallyStop,
  recordSend,
  recordStatusDelivery,
  recordStranded,
  recordStranding,
  recordThreadEntry,
  shortRally,
} from "./format.ts";
import { runTail, type TailOptions } from "./tail.ts";

export interface Io {
  stdout(text: string): void;
  stderr(text: string): void;
}

/** tail's stdout and its stops. */
export interface TailIo {
  /** Writes stdout text; false: the reader is behind, wait for a drain before reading more. */
  write(text: string): boolean;
  onDrain(listener: () => void): void;
  /** Stdout has closed (EPIPE). */
  onClose(listener: () => void): void;
  /** A signal (SIGINT, SIGTERM) asks tail to stop. */
  onStop(listener: () => void): void;
}

export interface Context {
  runtime: string;
  io: Io;
  times: Times;
  now: () => Date;
  tail: TailIo;
}

type OptionValue = string | boolean | undefined;

interface Parsed {
  values: Record<string, OptionValue>;
  positionals: string[];
}

interface RequestSpec {
  noAnswerText?: string;
  send(client: Client): Promise<object>;
}

type JsonKey = "agents" | "deliveries" | "entries";

interface Command {
  usage: string;
  options: ParseArgsOptionsConfig;
  socket: "human" | "admin";
  jsonKey?: JsonKey;
  request(parsed: Parsed): RequestSpec | undefined;
  print(value: BrokerObject, parsed: Parsed, now: Date): string[];
}

type BrokerObject = Record<string, unknown>;

const TOP_USAGE = "postal COMMAND [OPTIONS]";
const TAIL_USAGE =
  "postal tail [--to NAME] [--from NAME] [--project P] [--history N] [--full] [--json]";
const NOT_SENT_TEXT = "postal could not be reached, so nothing was done, and trying again is safe";
const NO_ANSWER_TEXT =
  "postal did not answer in time, and may have done it or not: check with postal status or postal inbox before sending again";

const JSON_OPTION = { type: "boolean" } as const;
const TAIL_OPTIONS: ParseArgsOptionsConfig = {
  to: { type: "string" },
  from: { type: "string" },
  project: { type: "string" },
  history: { type: "string" },
  full: { type: "boolean" },
  json: JSON_OPTION,
};

function parseCommand(
  argv: readonly string[],
  options: ParseArgsOptionsConfig,
): Parsed | undefined {
  try {
    const { values, positionals } = parseArgs({
      args: argv,
      options,
      strict: true,
      allowPositionals: true,
    });
    const normalized: Record<string, OptionValue> = {};
    for (const [key, value] of Object.entries(values)) {
      if (typeof value === "string" || typeof value === "boolean") {
        normalized[key] = value;
      }
    }
    return { values: normalized, positionals };
  } catch {
    return undefined;
  }
}

function flag(parsed: Parsed, name: string): boolean {
  return parsed.values[name] === true;
}

function option(parsed: Parsed, name: string): string | undefined {
  const value = parsed.values[name];
  return typeof value === "string" ? value : undefined;
}

/** Lower-case an ID, remove a matching tag and check its length; undefined is a usage error. A rally ID has no tag. */
export function typedId(text: string, kind: "d" | "m" | "r"): string | undefined {
  let rest = text.toLowerCase();
  let tagged: string | undefined;
  if (rest.startsWith("d:")) {
    tagged = "d";
  } else if (rest.startsWith("m:")) {
    tagged = "m";
  }
  if (tagged !== undefined) {
    if (tagged !== kind) {
      return undefined;
    }
    rest = rest.slice(2);
  }
  const length = Array.from(rest).length;
  return length < 6 || length > 36 ? undefined : rest;
}

function specFor<T extends RequestType>(
  type: T,
  fields: RequestFields<T>,
  noAnswerText?: string,
): RequestSpec {
  const requestOptions = noAnswerText === undefined ? undefined : { retransmit: false };
  return {
    ...(noAnswerText === undefined ? {} : { noAnswerText }),
    send: (client): Promise<object> => client.request(type, fields, undefined, requestOptions),
  };
}

// Parsing each command's arguments into a request.

function listRequest(parsed: Parsed): RequestSpec | undefined {
  if (parsed.positionals.length !== 0) {
    return undefined;
  }
  const fields: RequestFields<"list-agents"> = {};
  if (flag(parsed, "all") || flag(parsed, "names")) {
    fields.all = true;
  }
  if (flag(parsed, "retired")) {
    fields.retired = true;
  }
  return specFor("list-agents", fields);
}

function sendFollows(parsed: Parsed): string | undefined | false {
  const raw = option(parsed, "follows");
  if (raw === undefined) {
    return undefined;
  }
  const follows = typedId(raw, "m");
  return follows ?? false;
}

function sendRequest(parsed: Parsed): RequestSpec | undefined {
  if (parsed.positionals.length !== 2) {
    return undefined;
  }
  const to = parsed.positionals[0];
  const text = parsed.positionals[1];
  if (to === undefined || text === undefined) {
    return undefined;
  }
  const follows = sendFollows(parsed);
  if (follows === false) {
    return undefined;
  }
  const fields: RequestFields<"send"> = { to, text };
  if (flag(parsed, "quiet")) {
    fields.quiet = true;
  }
  if (follows !== undefined) {
    fields.follows = follows;
  }
  return specFor("send", fields);
}

function inboxRequest(parsed: Parsed): RequestSpec | undefined {
  return parsed.positionals.length === 0 ? specFor("inbox", {}) : undefined;
}

function replyRequest(parsed: Parsed): RequestSpec | undefined {
  const rawId = parsed.positionals[0];
  const text = parsed.positionals[1];
  if (parsed.positionals.length !== 2 || rawId === undefined || text === undefined) {
    return undefined;
  }
  const delivery = typedId(rawId, "d");
  if (delivery === undefined) {
    return undefined;
  }
  return specFor("reply", { delivery, text });
}

function ackRequest(parsed: Parsed): RequestSpec | undefined {
  if (parsed.positionals.length === 0) {
    return undefined;
  }
  const deliveries: string[] = [];
  for (const raw of parsed.positionals) {
    const id = typedId(raw, "d");
    if (id === undefined) {
      return undefined;
    }
    deliveries.push(id);
  }
  return specFor("ack", { deliveries });
}

function statusRequest(parsed: Parsed): RequestSpec | undefined {
  const rawId = parsed.positionals[0];
  if (parsed.positionals.length !== 1 || rawId === undefined) {
    return undefined;
  }
  const message = typedId(rawId, "m");
  return message === undefined ? undefined : specFor("status", { message });
}

function rallyShowRequest(parsed: Parsed): RequestSpec | undefined {
  const raw = parsed.positionals[0];
  if (parsed.positionals.length > 1) {
    return undefined;
  }
  const rally = raw === undefined ? undefined : typedId(raw, "r");
  if (raw !== undefined && rally === undefined) {
    return undefined;
  }
  return specFor("rally-show", rally === undefined ? {} : { rally });
}

function rallyStopRequest(parsed: Parsed): RequestSpec | undefined {
  const raw = parsed.positionals[0];
  const rally = raw === undefined ? undefined : typedId(raw, "r");
  if (parsed.positionals.length !== 1 || rally === undefined) {
    return undefined;
  }
  return specFor("rally-stop", { rally });
}

function parseLimit(parsed: Parsed): number | undefined | false {
  const raw = option(parsed, "limit");
  if (raw === undefined) {
    return undefined;
  }
  return /^\d+$/.test(raw) ? Number(raw) : false;
}

function tailHistory(parsed: Parsed): number | undefined | false {
  const raw = option(parsed, "history");
  if (raw === undefined) {
    return undefined;
  }
  if (!/^\d+$/.test(raw)) {
    return false;
  }
  const count = Number(raw);
  return Number.isSafeInteger(count) && count <= 500 ? count : false;
}

function parseTail(parsed: Parsed): TailOptions | undefined {
  if (parsed.positionals.length !== 0) {
    return undefined;
  }
  const history = tailHistory(parsed);
  if (history === false) {
    return undefined;
  }
  return {
    from: option(parsed, "from"),
    to: option(parsed, "to"),
    project: option(parsed, "project"),
    history: history ?? 0,
    full: flag(parsed, "full"),
    json: flag(parsed, "json"),
  };
}

function threadRequest(parsed: Parsed): RequestSpec | undefined {
  const address = parsed.positionals[0];
  if (parsed.positionals.length > 1) {
    return undefined;
  }
  const limit = parseLimit(parsed);
  if (limit === false) {
    return undefined;
  }
  const fields: RequestFields<"thread"> = {};
  if (address !== undefined) {
    fields.address = address;
  }
  if (limit !== undefined) {
    fields.limit = limit;
  }
  if (flag(parsed, "full")) {
    fields.full = true;
  }
  return specFor("thread", fields);
}

function queuesRequest(parsed: Parsed): RequestSpec | undefined {
  const name = parsed.positionals[0];
  if (parsed.positionals.length > 1) {
    return undefined;
  }
  const project = option(parsed, "project");
  const fields: RequestFields<"queues"> = {};
  if (name !== undefined) {
    fields.name = name;
  }
  if (project !== undefined) {
    fields.project = project;
  }
  if (flag(parsed, "stranded")) {
    fields.stranded = true;
  }
  return specFor("queues", fields);
}

function capSet(parsed: Parsed): number | null | undefined | false {
  const rawN = parsed.positionals[1];
  if (flag(parsed, "clear")) {
    if (rawN === undefined) {
      return null;
    }
    return false;
  }
  if (rawN === undefined) {
    return undefined;
  }
  return /^\d+$/.test(rawN) ? Number(rawN) : false;
}

function capRequest(parsed: Parsed): RequestSpec | undefined {
  const launch = parsed.positionals[0];
  if (launch === undefined || parsed.positionals.length > 2) {
    return undefined;
  }
  const set = capSet(parsed);
  if (set === false) {
    return undefined;
  }
  const fields: RequestFields<"cap"> = { launch };
  if (set !== undefined) {
    fields.set = set;
    const noAnswerText = `postal did not answer, and the cap may have changed or not: look with postal cap ${oneLine(launch)}`;
    return specFor("cap", fields, noAnswerText);
  }
  return specFor("cap", fields);
}

// Turning answer values into lines.

function arrayFrom(value: BrokerObject, key: string): unknown[] {
  const array = value[key];
  return isJsonArray(array) ? array : [];
}

function objectsFrom(value: BrokerObject, key: string): BrokerObject[] {
  return arrayFrom(value, key).map((item) => (isJsonObject(item) ? item : {}));
}

function readMore(value: BrokerObject): boolean {
  return value["more"] === true;
}

function stringOrNull(value: BrokerObject, key: string): string | null {
  const found = value[key];
  return typeof found === "string" ? found : null;
}

function jsonLines(value: BrokerObject, key: JsonKey | undefined): string[] {
  if (key === undefined) {
    return [JSON.stringify(value)];
  }
  return arrayFrom(value, key).map((item) => JSON.stringify(item));
}

function listNames(value: BrokerObject): string[] {
  const seen = new Set<string>();
  const lines: string[] = [];
  for (const item of arrayFrom(value, "agents")) {
    if (!isJsonObject(item) || item["retired"] === true) {
      continue;
    }
    const name = stringOrNull(item, "name");
    const key = name ?? "";
    if (seen.has(key)) {
      continue;
    }
    seen.add(key);
    lines.push(field(name));
  }
  return lines;
}

function printList(value: BrokerObject, parsed: Parsed): string[] {
  if (flag(parsed, "names")) {
    return listNames(value);
  }
  return objectsFrom(value, "agents").map((agent) => recordAgent(agent));
}

function printInbox(value: BrokerObject, parsed: Parsed): string[] {
  const full = flag(parsed, "full");
  return objectsFrom(value, "deliveries").map((delivery) => recordInbox(delivery, { full }));
}

function printAck(value: BrokerObject): string[] {
  return arrayFrom(value, "acknowledged").map((id) =>
    recordAck(typeof id === "string" ? id : null),
  );
}

function printStatus(value: BrokerObject): string[] {
  const message = stringOrNull(value, "message");
  return objectsFrom(value, "deliveries").map((delivery) =>
    recordStatusDelivery(delivery, { message }),
  );
}

function printThread(value: BrokerObject, parsed: Parsed): string[] {
  const own = parsed.positionals[0] ?? "human";
  const full = flag(parsed, "full");
  return objectsFrom(value, "entries").map((entry) => recordThreadEntry(entry, { own, full }));
}

function printRallyShow(value: BrokerObject): string[] {
  const rallies = readRallyShow(value);
  if (rallies === undefined) {
    throw new Error("postal sent a rally list that this version cannot read");
  }
  return rallies.map((rally) => rallyBlock(rally, shortRally(rally.id)));
}

function collectQueues(lines: string[], value: BrokerObject, now: Date): void {
  for (const queue of objectsFrom(value, "queues")) {
    lines.push(recordQueue(queue, { now }));
  }
}

function collectQueueDeliveries(lines: string[], value: BrokerObject, own: string): void {
  for (const delivery of objectsFrom(value, "deliveries")) {
    lines.push(recordQueueDelivery(delivery, { own, full: false }));
  }
}

function collectStrandings(lines: string[], value: BrokerObject): void {
  for (const entry of objectsFrom(value, "strandings")) {
    lines.push(recordStranding(entry, { full: false }));
  }
}

function printQueues(value: BrokerObject, parsed: Parsed, now: Date): string[] {
  const lines: string[] = [];
  const name = parsed.positionals[0];
  if (name === undefined) {
    collectQueues(lines, value, now);
  } else {
    collectQueueDeliveries(lines, value, name);
  }
  if (flag(parsed, "stranded")) {
    collectStrandings(lines, value);
  }
  lines.push(recordStranded(value));
  return lines;
}

const COMMANDS = new Map<string, Command>([
  [
    "list",
    {
      usage: "postal list [--all] [--retired] [--json]",
      options: {
        all: { type: "boolean" },
        retired: { type: "boolean" },
        names: { type: "boolean" },
        json: JSON_OPTION,
      },
      socket: "human",
      jsonKey: "agents",
      request: listRequest,
      print: printList,
    },
  ],
  [
    "send",
    {
      usage: "postal send NAME TEXT [--quiet] [--follows ID] [--json]",
      options: {
        quiet: { type: "boolean" },
        follows: { type: "string" },
        json: JSON_OPTION,
      },
      socket: "human",
      request: sendRequest,
      print: (value): string[] => [recordSend(value)],
    },
  ],
  [
    "inbox",
    {
      usage: "postal inbox [--full] [--json]",
      options: { full: { type: "boolean" }, json: JSON_OPTION },
      socket: "human",
      jsonKey: "deliveries",
      request: inboxRequest,
      print: printInbox,
    },
  ],
  [
    "reply",
    {
      usage: "postal reply ID TEXT [--json]",
      options: { json: JSON_OPTION },
      socket: "human",
      request: replyRequest,
      print: (value): string[] => [recordReply(value)],
    },
  ],
  [
    "ack",
    {
      usage: "postal ack ID... [--json]",
      options: { json: JSON_OPTION },
      socket: "human",
      request: ackRequest,
      print: printAck,
    },
  ],
  [
    "status",
    {
      usage: "postal status ID [--json]",
      options: { json: JSON_OPTION },
      socket: "human",
      request: statusRequest,
      print: printStatus,
    },
  ],
  [
    "thread",
    {
      usage: "postal thread [NAME] [--limit N] [--full] [--json]",
      options: {
        limit: { type: "string" },
        full: { type: "boolean" },
        json: JSON_OPTION,
      },
      socket: "human",
      jsonKey: "entries",
      request: threadRequest,
      print: printThread,
    },
  ],
  [
    "queues",
    {
      usage: "postal queues [NAME] [--project P] [--stranded] [--json]",
      options: {
        project: { type: "string" },
        stranded: { type: "boolean" },
        json: JSON_OPTION,
      },
      socket: "human",
      request: queuesRequest,
      print: printQueues,
    },
  ],
  [
    "cap",
    {
      usage: "postal cap NAME [N] [--clear] [--json]",
      options: { clear: { type: "boolean" }, json: JSON_OPTION },
      socket: "admin",
      request: capRequest,
      print: (value): string[] => [recordCap(value)],
    },
  ],
  [
    "rally show",
    {
      usage: "postal rally show [R] [--json]",
      options: { json: JSON_OPTION },
      socket: "human",
      request: rallyShowRequest,
      print: printRallyShow,
    },
  ],
  [
    "rally stop",
    {
      usage: "postal rally stop R [--json]",
      options: { json: JSON_OPTION },
      socket: "human",
      request: rallyStopRequest,
      print: (value): string[] => [recordRallyStop(value)],
    },
  ],
]);

function usageError(io: Io, usage: string): 2 {
  io.stderr(`postal: usage: ${usage}\n`);
  return 2;
}

function helloFor(socket: "human" | "admin"): () => Request {
  if (socket === "admin") {
    return (): Request => adminHello({ id: randomUUID() });
  }
  return (): Request => humanHello({ id: randomUUID() });
}

function connectFor(socket: "human" | "admin", context: Context): Client {
  const name = socket === "admin" ? "admin.sock" : "human.sock";
  return connectClient(
    {
      socketPath: `${context.runtime}/${name}`,
      hello: helloFor(socket),
      foreground: true,
    },
    context.times,
  );
}

function failureMessage(error: unknown, spec: RequestSpec): string {
  if (error instanceof PostalUnavailable) {
    if (error.reason === "not-sent") {
      return `postal: ${error.reason}: ${NOT_SENT_TEXT}`;
    }
    const text = spec.noAnswerText ?? NO_ANSWER_TEXT;
    return `postal: ${error.reason}: ${oneLine(text)}`;
  }
  const message = error instanceof Error ? error.message : String(error);
  return `postal: ${oneLine(message)}`;
}

async function perform(
  client: Client,
  spec: RequestSpec,
  command: Command,
  parsed: Parsed,
  context: Context,
): Promise<0 | 1 | 2> {
  try {
    const value = await spec.send(client);
    const record = isJsonObject(value) ? value : {};
    const lines = flag(parsed, "json")
      ? jsonLines(record, command.jsonKey)
      : command.print(record, parsed, context.now());
    for (const line of lines) {
      context.io.stdout(`${line}\n`);
    }
    if (readMore(record)) {
      context.io.stderr(MORE_TEXT);
    }
    return 0;
  } catch (error) {
    context.io.stderr(`${failureMessage(error, spec)}\n`);
    return 1;
  }
}

async function runTailCommand(argv: readonly string[], context: Context): Promise<0 | 1 | 2> {
  const parsed = parseCommand(argv, TAIL_OPTIONS);
  if (parsed === undefined) {
    return usageError(context.io, TAIL_USAGE);
  }
  const options = parseTail(parsed);
  if (options === undefined) {
    return usageError(context.io, TAIL_USAGE);
  }
  return await runTail(options, context, helloFor("human"));
}

/** The command's table key and its arguments: `rally` takes a subcommand, so its key has two words. */
function splitCommand(argv: readonly string[]): [string | undefined, readonly string[]] {
  if (argv[0] === "rally") {
    return [`rally ${argv[1] ?? ""}`, argv.slice(2)];
  }
  return [argv[0], argv.slice(1)];
}

export async function runCommand(argv: readonly string[], context: Context): Promise<0 | 1 | 2> {
  const [commandName, args] = splitCommand(argv);
  if (commandName === undefined) {
    return usageError(context.io, TOP_USAGE);
  }
  if (commandName === "tail") {
    return await runTailCommand(args, context);
  }
  const command = COMMANDS.get(commandName);
  if (command === undefined) {
    return usageError(context.io, TOP_USAGE);
  }
  const parsed = parseCommand(args, command.options);
  if (parsed === undefined) {
    return usageError(context.io, command.usage);
  }
  const spec = command.request(parsed);
  if (spec === undefined) {
    return usageError(context.io, command.usage);
  }
  const client = connectFor(command.socket, context);
  try {
    return await perform(client, spec, command, parsed, context);
  } finally {
    await client.close();
  }
}
