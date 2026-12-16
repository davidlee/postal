/** One short connection for a hook. */
import { randomUUID } from "node:crypto";
import { isSet, openConnection } from "./connection.ts";
import { conversationReport, hookHello, isConversation } from "./protocol.ts";

/** In milliseconds, for everything together: the harness waits for its hooks. */
export const DEFAULT_LIMIT = 1000;

/** For hooks: connect, report, disconnect. Resolves to false if postal was not reached or refused the report. */
export function reportConversation(
  options: {
    socketPath: string | undefined;
    run: string | undefined;
    conversation: string;
  },
  limit: number = DEFAULT_LIMIT,
): Promise<boolean> {
  const { socketPath, run, conversation } = options;
  if (!isSet(socketPath) || !isSet(run) || !isConversation(conversation)) {
    return Promise.resolve(false);
  }
  const report = conversationReport({ id: randomUUID(), conversation });
  return new Promise((resolve) => {
    const finish = (accepted: boolean): void => {
      clearTimeout(timer);
      connection.close();
      resolve(accepted);
    };
    const connection = openConnection(socketPath, hookHello({ id: randomUUID(), run }), {
      onAccepted: () => {
        connection.send(report);
      },
      onAnswer: (answer) => {
        // Nothing but the report can have caused an error, also one without an ID.
        if (answer.type === "error" || answer.id === report.id) {
          finish(answer.type === "result");
        }
      },
      onEnd: () => {
        finish(false);
      },
    });
    // Unlike an adapter's, this timer and this connection keep the process alive: a hook only waits for them.
    const timer = setTimeout(finish, limit, false);
  });
}
