import { mkdirSync } from "node:fs";
import { createConnection, createServer, type Socket } from "node:net";
import { dirname, join } from "node:path";
import type { TestContext } from "node:test";
import { isJsonObject } from "../client/protocol.ts";
import { Arrivals } from "../client/testing.ts";
import type { TestHost } from "./testing.ts";

/** The JSON `type` of a complete client line, or undefined when it is not such a message. */
function lineType(line: string): string | undefined {
  let value: unknown;
  try {
    value = JSON.parse(line);
  } catch {
    return undefined;
  }
  if (!isJsonObject(value)) {
    return undefined;
  }
  const type = value["type"];
  return typeof type === "string" ? type : undefined;
}

interface Pair {
  client: Socket;
  broker: Socket;
  /** Called with each answer that the client does not get. Undefined while it gets them. */
  lost?: () => void;
  /** The broker's next answer follows a watched request and is dropped with the client's connection. */
  dropAnswer: boolean;
  /** Complete lines read from the client so far are split with this. */
  rest: string;
}

/** Passes connections on to a launch's socket, so that a test can break them, or lose the answers. */
export class Relay {
  readonly socketPath: string;
  #pairs: Pair[] = [];
  readonly #requestLines = new Map<string, string[]>();
  #dropAfter: string | undefined;

  constructor(
    t: TestContext,
    host: TestHost,
    target: string,
    socketPath = join(host.directory, "relay"),
  ) {
    this.socketPath = socketPath;
    mkdirSync(dirname(this.socketPath), { recursive: true });
    const server = createServer((client) => {
      const pair: Pair = {
        client,
        broker: createConnection(target),
        dropAnswer: false,
        rest: "",
      };
      this.#pairs.push(pair);
      this.#join(pair);
    }).listen(this.socketPath);
    t.after(() => {
      server.close();
      this.breakConnections()();
    });
  }

  #join(pair: Pair): void {
    const { client, broker } = pair;
    client.on("error", () => undefined); // `close` follows.
    broker.on("error", () => undefined);
    client.on("data", (part) => {
      this.#recordRequestLines(pair, part);
      broker.write(part);
    });
    broker.on("data", (part) => {
      if (pair.dropAnswer) {
        pair.dropAnswer = false;
        pair.lost?.();
        client.destroy();
        broker.destroy();
      } else if (pair.lost === undefined) {
        client.write(part);
      } else {
        pair.lost();
      }
    });
    broker.on("close", () => client.destroy());
    client.on("close", () => {
      if (this.#pairs.includes(pair)) {
        broker.destroy();
      }
    });
  }

  #recordRequestLines(pair: Pair, part: Buffer | string): void {
    const text = typeof part === "string" ? part : part.toString("utf8");
    const lines = (pair.rest + text).split("\n");
    pair.rest = lines.pop() ?? "";
    for (const line of lines) {
      const type = line === "" ? undefined : lineType(line);
      if (type === undefined) {
        continue;
      }
      const recorded = this.#requestLines.get(type) ?? [];
      recorded.push(line);
      this.#requestLines.set(type, recorded);
      if (this.#dropAfter === type) {
        this.#dropAfter = undefined;
        pair.dropAnswer = true;
      }
    }
  }

  /** Every complete client line whose JSON `type` is TYPE, across all connections, old and new. */
  requestLines(type: string): string[] {
    return [...(this.#requestLines.get(type) ?? [])];
  }

  /** Drops the first broker answer following a client request line of TYPE, and breaks that connection. */
  dropAfter(type: string): void {
    this.#dropAfter = type;
  }

  /** Ends the connections for the clients alone. Gives a function that ends them for the broker. */
  breakConnections(): () => void {
    const broken = this.#pairs;
    this.#pairs = [];
    for (const { client } of broken) {
      client.destroy();
    }
    return () => {
      for (const { broker } of broken) {
        broker.destroy();
      }
    };
  }

  /** The connections of now bring the client no more answers. Gives what waits for the first one that is lost. */
  loseAnswers(): () => Promise<void> {
    const losses = new Arrivals<undefined>();
    for (const pair of this.#pairs) {
      pair.lost = (): void => {
        losses.put(undefined);
      };
    }
    return () => losses.next("an answer is lost");
  }

  /** Gives what waits for the client's next words on the connections of now, which then have gone to the broker. */
  watchRequests(): () => Promise<void> {
    const requests = new Arrivals<undefined>();
    for (const { client } of this.#pairs) {
      client.on("data", () => {
        requests.put(undefined);
      });
    }
    return () => requests.next("a request passes");
  }
}
