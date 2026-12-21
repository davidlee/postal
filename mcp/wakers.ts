/**
 * How Claude and Codex are woken. An outcome is a promise to the broker: after `no-effect` it tries again, so that is only
 * for a wake of which nothing can have reached the harness. Whatever is in doubt is `uncertain`.
 *
 * A reason is stored and logged, so it holds an error's code and never its message, which can name a value of the environment.
 */
import { spawn, type ChildProcessByStdio } from "node:child_process";
import { Socket } from "node:net";
import type { Readable } from "node:stream";
import { isSet, type Waker } from "../client/connection.ts";
import { HINT, hintWithId } from "../client/notice-text.ts";
import type { WakeOutcome } from "../client/protocol.ts";
import type { McpHarness } from "./server.ts";

/** How much of a program's error output goes into a reason. */
const ERROR_START = 200;

const NOTHING = (): void => undefined;

function codeOf(error: unknown): string {
  return error instanceof Error && "code" in error ? String(error.code) : "unknown error";
}

/**
 * Gives the first outcome that `start` settles, or `uncertain` with the reason LATE once LIMIT ms have passed. Then runs
 * what `start` gave, which has to leave nothing behind. A `start` that settles before it returns has nothing to stop.
 */
function firstOutcome(
  limit: number,
  late: string,
  start: (settle: (outcome: WakeOutcome) => void) => () => void,
): Promise<WakeOutcome> {
  return new Promise((resolve) => {
    let stop = NOTHING;
    const settle = (outcome: WakeOutcome): void => {
      clearTimeout(timer);
      resolve(outcome);
      stop();
    };
    const timer = setTimeout(() => {
      settle({ outcome: "uncertain", reason: `${late} within ${String(limit)} ms` });
    }, limit).unref();
    stop = start(settle);
  });
}

function noEffect(reason: string): WakeOutcome {
  return { outcome: "no-effect", reason };
}

/** Posts the hint to the session's own inbox. The inbox closes the connection and answers nothing, whatever it made of it. */
export function claudeWaker(environment: NodeJS.ProcessEnv, limit = 5_000): Waker {
  const { CLAUDE_CODE_MESSAGING_SOCKET: path, CLAUDE_CODE_MESSAGING_TOKEN: token } = environment;
  const postOf = (id: string): string => {
    const lines = [
      ...(isSet(token) ? [{ type: "auth", token }] : []),
      { type: "user", message: { role: "user", content: hintWithId(id) } },
    ];
    return lines.map((line) => `${JSON.stringify(line)}\n`).join("");
  };

  const wake = (_conversation: string | undefined, id: string): Promise<WakeOutcome> => {
    if (!isSet(path)) {
      return Promise.resolve(noEffect("CLAUDE_CODE_MESSAGING_SOCKET is not set"));
    }
    return firstOutcome(limit, "Claude's inbox did not close", (settle) => {
      const socket = new Socket();
      let begun = false;
      socket.on("connect", () => {
        begun = true;
        socket.end(postOf(id));
      });
      socket.on("error", (error) => {
        settle(
          begun
            ? {
                outcome: "uncertain",
                reason: `Claude's inbox failed during the post: ${codeOf(error)}`,
              }
            : noEffect(`no connection to Claude's inbox: ${codeOf(error)}`),
        );
      });
      // After an error it changes nothing: the error came first.
      socket.on("close", () => {
        settle({ outcome: "requested" });
      });
      socket.resume(); // A socket whose data nobody reads does not close.
      socket.connect({ path }).unref();
      return () => socket.destroy();
    });
  };
  return { needs: "any", wake };
}

function outcomeOfExit(code: number | null, signal: string | null, errors: string): WakeOutcome {
  if (code === 0) {
    return { outcome: "requested" };
  }
  const how = code === null ? `was ended by ${String(signal)}` : `exited with ${String(code)}`;
  // Exit code 1 has queued nothing (DEC-033).
  return {
    outcome: code === 1 ? "no-effect" : "uncertain",
    reason: `codex queue ${how}: ${errors}`,
  };
}

/** Runs `codex queue`, which starts a turn in the session that has the conversation. */
export function codexWaker(environment: NodeJS.ProcessEnv, limit = 25_000): Waker {
  const wake = (conversation: string | undefined): Promise<WakeOutcome> => {
    if (conversation === undefined) {
      return Promise.resolve(noEffect("Codex has no conversation yet"));
    }
    return firstOutcome(limit, "codex queue did not end", (settle) => {
      const cannotStart = (error: unknown): void => {
        settle(noEffect(`codex queue could not start: ${codeOf(error)}`));
      };
      let child: ChildProcessByStdio<null, null, Readable>;
      try {
        // Our standard output is the harness's protocol, so the child gets none of it.
        child = spawn("codex", ["queue", "--thread", conversation, "--message", HINT], {
          env: environment,
          stdio: ["ignore", "ignore", "pipe"],
        });
      } catch (error) {
        cannotStart(error); // Node throws for some reasons and gives an event for others.
        return NOTHING;
      }
      child.on("error", cannotStart);
      if (child.pid === undefined) {
        return NOTHING; // The event follows. There may be no `stderr`.
      }
      let errors = "";
      child.stderr.setEncoding("utf8").on("data", (part: string) => {
        errors = (errors + part).slice(0, ERROR_START);
      });
      child.on("exit", (code) => {
        if (code === 0) {
          settle({ outcome: "requested" });
        }
      });
      // Later than `exit`: now all of its error output is here.
      child.on("close", (code, signal) => {
        settle(outcomeOfExit(code, signal, errors));
      });

      const kill = (): void => {
        child.kill("SIGKILL");
      };
      process.once("exit", kill);
      child.unref();
      if (child.stderr instanceof Socket) {
        child.stderr.unref();
      }
      return () => {
        process.off("exit", kill);
        kill();
        child.stderr.destroy();
      };
    });
  };
  return { needs: "conversation", wake };
}

export const WAKERS: Record<McpHarness, (environment: NodeJS.ProcessEnv) => Waker> = {
  claude: claudeWaker,
  codex: codexWaker,
};
