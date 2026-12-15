// One bounded connection attempt: reach.ts <socket> <harness>. Exit 0 reached, 10 error, 11 no answer in 5 s.
import { connect, type Harness } from "./wire.ts";

const [socket, harness] = process.argv.slice(2);
if (!socket || !harness) {
  console.error("usage: reach.ts <socket> <host|pi|codex>");
  process.exit(2);
}

function finish(code: number, text: string): never {
  console.log(text);
  process.exit(code);
}

console.log("started");
setTimeout(() => finish(11, "no answer within 5 s"), 5000);
// The kernel completes a connect() before the listener accepts it. Only the listener closing its
// end in reply to ours shows that it accepted.
const connection = connect(
  socket,
  () => {},
  (error) => (error ? finish(10, `error ${error.code}: ${error.message}`) : finish(0, "connected, hello sent")),
);
connection.send({ type: "hello", harness: harness as Harness, role: "hook", pid: process.pid });
connection.close();
