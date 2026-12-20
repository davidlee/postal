import { createConnection, createServer, type Socket } from "node:net";
import { join } from "node:path";
import type { TestContext } from "node:test";
import { Arrivals } from "../client/testing.ts";
import type { TestHost } from "./testing.ts";

interface Pair {
  client: Socket;
  broker: Socket;
  /** Called with each answer that the client does not get. Undefined while it gets them. */
  lost?: () => void;
}

/** Passes connections on to a launch's socket, so that a test can break them, or lose the answers. */
export class Relay {
  readonly socketPath: string;
  #pairs: Pair[] = [];

  constructor(t: TestContext, host: TestHost, target: string) {
    this.socketPath = join(host.directory, "relay");
    const server = createServer((client) => {
      const pair: Pair = { client, broker: createConnection(target) };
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
    client.on("data", (part) => broker.write(part));
    broker.on("data", (part) => {
      if (pair.lost === undefined) {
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
