/** One short connection for a hook. */
import { randomUUID } from "node:crypto";
import { isSet, openConnection, WaitingRequests, type SendRequest } from "./connection.ts";
import { buildRequest, hookHello, isConversation } from "./protocol.ts";

/** In milliseconds, for everything together: the harness waits for its hooks. */
export const DEFAULT_LIMIT = 1000;

const ENDED = "the connection to postal has ended";

/** Where a launch reaches the broker, from its environment. */
export interface Place {
  socketPath: string | undefined;
  run: string | undefined;
}

/**
 * For hooks: connects, does `work` with the requests that it makes, disconnects, and gives what `work` gave. Resolves to
 * undefined if postal was not reached, the connection was lost, `work` failed, or all of it took longer than `limit`.
 * After that, each request of `work` fails and is not sent.
 */
export function onShortConnection<T>(
  { socketPath, run }: Place,
  work: (request: SendRequest) => Promise<T>,
  limit: number = DEFAULT_LIMIT,
): Promise<T | undefined> {
  if (!isSet(socketPath) || !isSet(run)) {
    return Promise.resolve(undefined);
  }
  const waiting = new WaitingRequests();
  let ended = false;
  return new Promise((resolve) => {
    const finish = (result?: T): void => {
      ended = true;
      clearTimeout(timer);
      connection.close();
      waiting.failAll(new Error(ENDED));
      resolve(result);
    };
    const request: SendRequest = (type, fields, ownLimit = limit) =>
      ended
        ? Promise.reject(new Error(ENDED))
        : waiting.add(buildRequest(type, randomUUID(), fields), connection, ownLimit);
    const connection = openConnection(socketPath, hookHello({ id: randomUUID(), run }), {
      onAccepted: () => {
        const done = new Promise<T>((settle) => {
          settle(work(request)); // Here, so that work which throws at once has failed like any other.
        });
        done.then(finish, () => {
          finish();
        });
      },
      onAnswer: (answer) => {
        if (answer.id === null) {
          finish(); // An error, and it does not say to which request.
        } else {
          waiting.take(answer);
        }
      },
      onEnd: finish,
    });
    // Unlike an adapter's, this timer and this connection keep the process alive: a hook only waits for them.
    const timer = setTimeout(finish, limit);
  });
}

/** For hooks: connect, report, disconnect. Resolves to false if postal was not reached or refused the report. */
export async function reportConversation(
  options: Place & { conversation: string },
  limit: number = DEFAULT_LIMIT,
): Promise<boolean> {
  const { conversation, ...place } = options;
  if (!isConversation(conversation)) {
    return false;
  }
  const report = async (request: SendRequest): Promise<boolean> => {
    await request("report-conversation", { conversation });
    return true;
  };
  return (await onShortConnection(place, report, limit)) ?? false;
}
