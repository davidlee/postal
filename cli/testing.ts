/** Helpers for the CLI's tests: runtime sockets around the fake broker, and an in-process `postal`. */
import { mkdtemp, rm } from "node:fs/promises";
import { join } from "node:path";
import type { TestContext } from "node:test";
import type { Times } from "../client/connection.ts";
import { FakeBroker, type FakeConnection, type Message } from "../client/testing.ts";
import { main } from "./postal.ts";

export interface Runtime {
  runtime: string;
  human: FakeBroker;
  admin: FakeBroker;
}

export interface PostalResult {
  code: 0 | 1 | 2;
  stdout: string;
  stderr: string;
}

/** A fresh runtime directory with its human and admin brokers, both listening. */
export async function startRuntime(t: TestContext): Promise<Runtime> {
  const runtime = await mkdtemp("/tmp/postal-cli-");
  const human = new FakeBroker(join(runtime, "human.sock"));
  const admin = new FakeBroker(join(runtime, "admin.sock"));
  t.after(async () => {
    await human.stop();
    await admin.stop();
    await rm(runtime, { recursive: true, force: true });
  });
  await human.start();
  await admin.start();
  return { runtime, human, admin };
}

/** Runs `main` in this process, with captured output. */
export async function runPostal(
  argv: readonly string[],
  runtime: string,
  times?: Times,
  now?: () => Date,
): Promise<PostalResult> {
  let stdout = "";
  let stderr = "";
  const code = await main(
    argv,
    { POSTAL_RUNTIME_DIR: runtime },
    {
      stdout: (text) => {
        stdout += text;
      },
      stderr: (text) => {
        stderr += text;
      },
    },
    times,
    now,
  );
  return { code, stdout, stderr };
}

/** Reads the hello, checks it, accepts it, and gives back the connection and hello. */
export async function acceptHello(
  broker: FakeBroker,
  check: (hello: Message) => void,
): Promise<{ connection: FakeConnection; hello: Message }> {
  const connection = await broker.connection();
  const hello = await connection.message();
  check(hello);
  connection.answer(hello);
  return { connection, hello };
}

/** Accepts the hello, takes the request, checks it, and answers `value`. Gives back the request. */
export async function serveOne(
  broker: FakeBroker,
  check: (request: Message) => void,
  value: object = {},
): Promise<Message> {
  const connection = await broker.connection();
  await connection.accept();
  const request = await connection.message();
  check(request);
  connection.answer(request, value);
  return request;
}
