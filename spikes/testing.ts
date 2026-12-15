// Helpers shared by the probe tests.
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { TestContext } from "node:test";
import { setTimeout as delay } from "node:timers/promises";
import { createBroker } from "./broker.ts";
import { connect, hello, type Line, type Role } from "./wire.ts";

export async function until(condition: () => boolean, what: string) {
  for (let i = 0; i < 200; i++) {
    if (condition()) return;
    await delay(10);
  }
  assert.fail(`timed out waiting for ${what}`);
}

export function setup(t: TestContext) {
  const root = mkdtempSync(join(tmpdir(), "postal-"));
  const printed: string[] = [];
  const brokers: ReturnType<typeof createBroker>[] = [];
  /** A new broker on the same root. Shut the old one down first. */
  const restart = () => {
    const broker = createBroker(root, (text) => printed.push(text));
    brokers.push(broker);
    return broker;
  };
  const broker = restart();
  t.after(async () => {
    for (const each of brokers) await each.shutdown();
    rmSync(root, { recursive: true });
  });
  const log = () =>
    readFileSync(join(root, "broker.log.jsonl"), "utf8").trim().split("\n").map((l) => JSON.parse(l));
  const logged = (type: string) => log().filter((r) => r.line.type === type);
  const socket = (launch: string) => join(root, launch, "probe.sock");
  const adapter = async (launch: string, role: Role) => {
    const received: Line[] = [];
    const before = logged("hello").length;
    const connection = connect(socket(launch), (l) => received.push(l));
    connection.send(hello("host", role));
    await until(() => logged("hello").length > before, `${role} hello`);
    return { ...connection, received };
  };
  return { broker, restart, printed, log, logged, socket, adapter };
}
