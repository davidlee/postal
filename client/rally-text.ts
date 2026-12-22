/** What the tools and the human's CLI say of a rally. Pure. */
import { isJsonObject, readRallyShow, type RallyParty, type RallyView } from "./protocol.ts";

/** Seconds as m:ss. */
function minutesSeconds(seconds: number): string {
  return `${String(Math.floor(seconds / 60))}:${String(seconds % 60).padStart(2, "0")}`;
}

function partyText(party: RallyParty, holder: string | null): string {
  const details = [
    ...(party.label === null ? [] : [party.label]),
    ...(party.launch === holder ? ["holds"] : []),
    ...(party.since_turn === null ? [] : [minutesSeconds(party.since_turn)]),
  ];
  return details.length === 0 ? party.name : `${party.name} (${details.join(", ")})`;
}

/** One line, as in design section 8. `id` is what to show as the rally's ID: the CLI shortens it. */
export function rallyBlock(rally: RallyView, id: string = rally.id): string {
  const referee =
    rally.referee === null ? "no referee" : [rally.referee, rally.reference].join(" ").trim();
  return [
    `rally ${id} ${rally.state}`,
    `round ${String(rally.round)}/${String(rally.limit)}`,
    ...rally.parties.map((party) => partyText(party, rally.holder)),
    referee,
    ...(rally.fault === null ? [] : [`fault ${rally.fault}`]),
  ].join("  ");
}

/** The answer to `rally-show`, for an agent. */
export function rallyShowText(value: object): string {
  const rallies = readRallyShow(value);
  if (rallies === undefined) {
    throw new Error("postal sent a rally list that this version cannot read");
  }
  return rallies.length === 0
    ? "No rallies."
    : rallies.map((rally) => rallyBlock(rally)).join("\n");
}

function field(value: object, name: string): string | undefined {
  const found = isJsonObject(value) ? value[name] : undefined;
  return typeof found === "string" ? found : undefined;
}

/** The named string fields of an answer about one rally; the answer is unreadable when one is missing. */
function requiredFields(value: object, names: [string, string]): [string, string] {
  const [first, second] = names.map((name) => field(value, name));
  if (first === undefined || second === undefined) {
    throw new Error("postal sent a rally answer that this version cannot read");
  }
  return [first, second];
}

/** The answer to `rally-open`: the rally's ID and state, and what comes next. */
export function rallyOpenText(value: object): string {
  const [rally, state] = requiredFields(value, ["rally", "state"]);
  return state === "binding"
    ? `Rally ${rally} is binding: the referee is asked first. The outcome comes as a notice.`
    : `Rally ${rally} is ${state}. You hold the turn.`;
}

/** The answer to `rally-close`: how it ended. */
export function rallyCloseText(value: object): string {
  const [rally, reason] = requiredFields(value, ["rally", "reason"]);
  const message = field(value, "message");
  const closing = message === undefined ? "" : ` Your closing text is message ${message}.`;
  return `Rally ${rally} ended: ${reason}.${closing}`;
}
