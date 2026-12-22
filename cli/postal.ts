/** The `postal` command: refusal, runtime directory, exit code. */
import { DEFAULT_TIMES, type Times } from "../client/connection.ts";
import { runtimeDirectory } from "../client/runtime-directory.ts";
import { type Io, runCommand, type TailIo } from "./commands.ts";
import { oneLine } from "./format.ts";

export type { Io };

const REFUSAL = "postal: refusing to run inside an agent session (POSTAL_SOCKET is set)\n";
const NO_RUNTIME = "postal: no runtime directory: set XDG_RUNTIME_DIR or POSTAL_RUNTIME_DIR\n";

const processIo: Io = {
  stdout: (text): void => {
    process.stdout.write(text);
  },
  stderr: (text): void => {
    process.stderr.write(text);
  },
};

function processTailIo(): TailIo {
  return {
    write: (text): boolean => process.stdout.write(text),
    onDrain: (listener): void => {
      process.stdout.on("drain", listener);
    },
    onClose: (listener): void => {
      process.stdout.on("error", (error: Error): void => {
        if ("code" in error && error.code === "EPIPE") {
          listener();
        }
      });
    },
    onStop: (listener): void => {
      process.once("SIGINT", listener);
      process.once("SIGTERM", listener);
    },
  };
}

function describe(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

export async function main(
  argv: readonly string[],
  environment: NodeJS.ProcessEnv,
  io: Io = processIo,
  times: Times = DEFAULT_TIMES,
  now: () => Date = () => new Date(),
  tail?: TailIo,
): Promise<0 | 1 | 2> {
  if (environment["POSTAL_SOCKET"] !== undefined) {
    io.stderr(REFUSAL);
    return 2;
  }
  let runtime: string | undefined;
  try {
    runtime = runtimeDirectory(environment);
  } catch (error) {
    io.stderr(`postal: ${oneLine(describe(error))}\n`);
    return 1;
  }
  if (runtime === undefined) {
    io.stderr(NO_RUNTIME);
    return 1;
  }
  return runCommand(argv, { runtime, io, times, now, tail: tail ?? processTailIo() });
}

if (import.meta.main) {
  process.exitCode = await main(process.argv.slice(2), process.env);
}
