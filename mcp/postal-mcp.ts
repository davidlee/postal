/** `postal-mcp.ts --harness claude|codex`: the MCP server that Claude and Codex start. It writes only protocol to stdout. */
import { HARNESSES, serve } from "./server.ts";
import { WAKERS } from "./wakers.ts";

const USAGE = `postal-mcp.ts --harness ${HARNESSES.join("|")}`;

/** Serves until the harness closes our input, and gives the exit code: 0, or 2 for wrong arguments. */
export async function main(argv: readonly string[]): Promise<0 | 2> {
  const [option, name, ...rest] = argv;
  const harness = HARNESSES.find((known) => known === name);
  if (option !== "--harness" || harness === undefined || rest.length > 0) {
    process.stderr.write(`postal-mcp: usage: ${USAGE}\n`);
    return 2;
  }
  await serve({
    harness,
    waker: WAKERS[harness](process.env),
    socketPath: process.env["POSTAL_SOCKET"],
    run: process.env["POSTAL_RUN"],
    input: process.stdin,
    output: process.stdout,
  });
  return 0;
}

if (import.meta.main) {
  process.exitCode = await main(process.argv.slice(2));
}
