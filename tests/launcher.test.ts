/** `postal-launch`, mostly through `postal-run`, with the fake `zmx`, real processes, real repositories and, in one test, the real broker. */
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import {
  chmodSync,
  closeSync,
  copyFileSync,
  existsSync,
  fstatSync,
  mkdirSync,
  openSync,
  readFileSync,
  readlinkSync,
  rmSync,
  statSync,
  symlinkSync,
  unlinkSync,
  watch,
  writeFileSync,
} from "node:fs";
import { basename, join } from "node:path";
import { describe, test, type TestContext } from "node:test";
import { sleep } from "../client/testing.ts";
import {
  DEFAULTS,
  main,
  register,
  type Registered,
  type Settings,
} from "../launcher/postal-launch.ts";
import {
  git,
  jj,
  launchId,
  launchListed,
  line,
  TestHost,
  until,
  type Harness,
  type Session,
  type SessionOptions,
} from "./testing.ts";

/** Field 22 of /proc/PID/stat, counted from the end, where no process's name can disturb. */
function startTicks(pid: number): number {
  const fields = readFileSync(`/proc/${String(pid)}/stat`, "latin1")
    .trimEnd()
    .split(" ");
  return Number(fields.at(21 - 52));
}

/** Checks that the harness belongs to the launch ID, and gives its registration. */
function registered(host: TestHost, harness: Harness, id: string): Record<string, unknown> {
  assert.equal(harness.environment["POSTAL_SOCKET"], host.socketPath(id));
  assert.ok(statSync(host.launchDirectory(id)).isDirectory());
  assert.deepEqual(host.registrations(), [`${id}.json`]);
  const registration = host.registration(id);
  assert.equal(registration["run"], harness.environment["POSTAL_RUN"]);
  return registration;
}

/** Checks that the harness runs and has neither variable, and that nothing was registered. */
function notRegistered(host: TestHost, harness: Harness): void {
  const ours = ["POSTAL_SOCKET", "POSTAL_RUN"].filter((name) => name in harness.environment);
  assert.deepEqual(ours, []);
  assert.deepEqual(host.registrations(), []);
}

/** The three lines that a registered launch prints. */
function launchOutput(host: TestHost, id: string, run: string): string {
  return `${[
    `POSTAL_SOCKET=${host.socketPath(id)}`,
    `POSTAL_RUN=${run}`,
    `POSTAL_LAUNCH_DIR=${host.launchDirectory(id)}`,
  ].join("\n")}\n`;
}

void describe("the launcher", { concurrency: 8 }, () => {
  void test("registers as the session's own command", async (t) => {
    const host = new TestHost(t);
    const directory = host.makeRepository("postal");
    const { session, harness, id } = await launchListed(host, {
      directory,
      arguments: ["one", "two words"],
      environment: { OTHER: "kept" },
    });
    const registration = registered(host, harness, id);
    assert.match(String(registration["run"]), /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/);
    assert.deepEqual(registration, {
      version: 1,
      run: registration["run"],
      boot: readFileSync("/proc/sys/kernel/random/boot_id", "utf8").trimEnd(),
      pid_namespace: Number(/\d+/.exec(readlinkSync("/proc/self/ns/pid"))?.[0]),
      start_ticks: startTicks(session.pid),
      project: "postal",
      worktree: directory,
      harness: "claude",
      confinement: "unjailed",
    });
    assert.equal(harness.pid, session.pid, "the harness replaces the launcher");
    assert.deepEqual(harness.arguments, ["one", "two words"]);
    assert.deepEqual(harness.environment, {
      ...host.environment,
      OTHER: "kept",
      POSTAL_SOCKET: host.socketPath(id),
      POSTAL_RUN: registration.run,
    });
    assert.equal(await session.finish(), 0);
    assert.equal(session.errors, "");
  });

  void test("registers only its own ancestor", async (t) => {
    const host = new TestHost(t);
    const session = host.startSession({ shell: true });
    const another = host.startSession();
    const strangers =
      line({ pid: another.pid, created: "1797290001" }) + // The same name in another zmx directory
      line({ pid: session.pid, name: "postal.1", created: "1797290002" });
    await sleep(30); // So that the launcher starts some ticks later. The test fails if it does not.

    host.zmx(strangers);
    notRegistered(host, await session.launch());
    await session.endHarness();
    assert.match(session.errors, /no messaging: .*postal\.2/);

    host.zmx(strangers + line({ pid: session.pid }));
    const harness = await session.launch();
    const registration = registered(host, harness, launchId(session));
    assert.equal(registration["start_ticks"], startTicks(session.pid));
    assert.notEqual(registration["start_ticks"], startTicks(harness.pid));
  });

  void test("ignores lines it cannot read", async (t) => {
    const host = new TestHost(t);
    const session = host.startSession();
    const { pid } = session;
    host.zmx(
      [
        line({ pid: 1, name: "split.1", command: "sh -c 'echo\n\nname=postal.2\tpid=" }),
        "  name=postal.2\terr=Timeout\tstatus=unreachable\n",
        line({ pid, created: "1", lead: "" }),
        line({ pid, created: "2", lead: "x " }),
        line({ pid, created: "3x" }),
        `  name=postal.2\tpid=${String(pid)}\n`,
        line({ pid, lead: "→ ", command: "x\tname=other\tpid=1\tcreated=4" }),
      ].join(""),
    );
    registered(host, await session.launch(), launchId(session));
  });

  void test("does not read half a line", async (t) => {
    const host = new TestHost(t);
    const session = host.startSession();
    host.zmx(line({ pid: session.pid }).replace(/(created=\d{5}).*\n/, "$1"));
    notRegistered(host, await session.launch());
  });

  void test("takes the project from the main repository", async (t) => {
    const host = new TestHost(t);
    const main = host.makeRepository("postal");
    const linked = join(host.directory, "elsewhere");
    const outside = join(host.directory, "plain");
    const within = join(main, "some/where");
    git(main, "worktree", "add", "--quiet", linked);
    mkdirSync(within, { recursive: true });
    mkdirSync(outside);
    for (const [directory, project, worktree, environment = {}] of [
      [main, "postal", main],
      [within, "postal", main],
      [linked, "postal", linked],
      [outside, "plain", outside],
      [main, "postal", main, { GIT_WORK_TREE: outside }],
      [outside, "plain", outside, { GIT_DIR: join(main, ".git"), GIT_WORK_TREE: main }],
    ] as const) {
      const session = host.startSession({ directory, environment });
      host.zmx(line({ pid: session.pid }));
      await session.launch();
      const registration = host.registration(launchId(session));
      assert.deepEqual([registration["project"], registration["worktree"]], [project, worktree]);
    }
  });

  void test("takes the project's name from the shared registry where it declares one (IMP-012)", async (t) => {
    const host = new TestHost(t);
    const main = host.makeRepository("postal");
    const linked = join(host.directory, "elsewhere");
    const outside = join(host.directory, "plain");
    const asked = join(host.directory, "asked");
    git(main, "worktree", "add", "--quiet", linked);
    mkdirSync(outside);
    const project = async (directory: string): Promise<unknown[]> => {
      const session = host.startSession({ directory });
      host.zmx(line({ pid: session.pid }));
      await session.launch();
      const registration = host.registration(launchId(session));
      return [registration["project"], registration["worktree"]];
    };
    const registry = (answer: string, status = 0): void => {
      host.replaceProgram(
        "orrery-project-for",
        `#!/bin/sh\nprintf '%s\\n' "$@" > '${asked}'\nprintf '%s' '${answer}'\nexit ${String(status)}\n`,
      );
    };

    registry("declared\n");
    // The worktree is still git's to name, and a directory git knows nothing of has a project too.
    assert.deepEqual(await project(main), ["declared", main]);
    assert.deepEqual(await project(linked), ["declared", linked]);
    assert.deepEqual(await project(outside), ["declared", outside]);
    assert.equal(readFileSync(asked, "utf8"), `--field\nname\n${outside}\n`);

    // No project there, or no answer that is a name: the derivation as it was.
    registry("", 1);
    assert.deepEqual(await project(main), ["postal", main]);
    registry("declared\n", 1);
    assert.deepEqual(await project(main), ["postal", main]);
    for (const answer of ["", "\n", "Two Words\n", "one\ntwo\n", "dotted.name\n"]) {
      registry(answer);
      assert.deepEqual(await project(linked), ["postal", linked], JSON.stringify(answer));
    }
    host.replaceProgram("orrery-project-for", "#!/bin/sh\nkill -9 $$\n");
    assert.deepEqual(await project(main), ["postal", main]);
  });

  void test("understands git in any language", async (t) => {
    const host = new TestHost(t);
    host.replaceProgram(
      "git",
      `#!/bin/sh
case $LC_ALL in C) echo "fatal: not a git repository (or any of the parent directories): .git";; *) echo fatal: nein;; esac >&2
exit 128
`,
    );
    const { harness, id } = await launchListed(host, { environment: { LC_ALL: "de_DE.UTF-8" } });
    assert.equal(registered(host, harness, id)["worktree"], host.directory);
    assert.equal(harness.environment["LC_ALL"], "de_DE.UTF-8");
  });

  void test("finds the runtime directory as the broker does", async (t) => {
    for (const [environment, runtime] of [
      [{ POSTAL_RUNTIME_DIR: undefined, XDG_RUNTIME_DIR: "/xdg//" }, "/xdg/postal"],
      [{ POSTAL_RUNTIME_DIR: "", XDG_RUNTIME_DIR: "/xdg" }, "/xdg/postal"],
      [{ POSTAL_RUNTIME_DIR: "/own/", XDG_RUNTIME_DIR: "/xdg" }, "/own"],
      [{ POSTAL_RUNTIME_DIR: "/xdg/../own" }, "/xdg/../own"],
    ] as const) {
      const host = new TestHost(t);
      mkdirSync(join(host.directory, "xdg"));
      const here = Object.entries(environment).map(
        ([name, value]): [string, string | undefined] => [
          name,
          value === undefined || value === "" ? value : `${host.directory}${value}`,
        ],
      );
      const { harness, id } = await launchListed(host, { environment: Object.fromEntries(here) });
      const socket = `${host.directory}${runtime}/launches/${id}/postal.sock`;
      assert.equal(harness.environment["POSTAL_SOCKET"], socket);
      assert.ok(existsSync(`${host.directory}${runtime}/registrations/${id}.json`));
    }
  });

  void test("keeps an existing launch directory", async (t) => {
    const host = new TestHost(t);
    const session = host.startSession({ shell: true });
    const id = launchId(session);
    host.zmx(line({ pid: session.pid }));
    const first = registered(host, await session.launch(), id);
    // What a jail has mounted, and what a broker may be reading.
    const directory = openSync(host.launchDirectory(id), "r");
    const file = openSync(host.registrationPath(id), "r");
    t.after(() => {
      closeSync(directory);
      closeSync(file);
    });
    await session.endHarness();

    const second = registered(host, await session.launch(), id);
    assert.notEqual(second["run"], first["run"]);
    assert.equal(statSync(host.launchDirectory(id)).ino, fstatSync(directory).ino);
    assert.equal(fstatSync(directory).nlink, 2, "it was not deleted");
    assert.deepEqual(JSON.parse(readFileSync(file, "utf8")), first, "the old file is complete");
  });

  void test("creates the directory first, then a temporary file, then renames it", async (t) => {
    const host = new TestHost(t);
    const events: string[] = [];
    for (const name of ["launches", "registrations"]) {
      mkdirSync(join(host.runtime, name), { recursive: true });
      const watcher = watch(join(host.runtime, name), (kind, file) => {
        events.push(`${kind} ${String(file)}`);
      });
      t.after(() => {
        watcher.close();
      });
    }
    const { session, id } = await launchListed(host);
    await until(() => events.includes(`rename ${id}.json`), "the file appears");
    await session.finish();
    // Node calls it "rename" when a name comes or goes, and "change" when a file is written.
    assert.equal(events[0], `rename ${id}`);
    assert.match(events.find((event) => event !== events[0]) ?? "", /^rename \../);
    assert.equal(events.at(-1), `rename ${id}.json`);
    assert.equal(events.filter((event) => event.endsWith(` ${id}.json`)).length, 1);
  });

  void test("sets the modes whatever the umask", async (t) => {
    for (const umask of ["0777", "0"]) {
      const host = new TestHost(t);
      const { harness, id } = await launchListed(host, { before: `umask ${umask}` });
      registered(host, harness, id);
      const launches = join(host.runtime, "launches");
      const registrations = join(host.runtime, "registrations");
      const paths = [
        host.runtime,
        launches,
        registrations,
        host.launchDirectory(id),
        host.registrationPath(id),
      ];
      const modes = paths.map((path) => (statSync(path).mode & 0o777).toString(8));
      assert.deepEqual(modes, ["700", "700", "700", "700", "600"]);
    }
  });
});

/** The two values that the launcher registers for a directory, once its session has launched. */
async function registeredPlace(
  host: TestHost,
  directory: string,
): Promise<{ project: unknown; worktree: unknown }> {
  const session = host.startSession({ directory });
  host.zmx(line({ pid: session.pid }));
  await session.launch();
  const { project, worktree } = host.registration(launchId(session));
  return { project, worktree };
}

void describe("jj workspace root, for a directory that git knows nothing of", () => {
  void test("a non-colocated repository and its secondary workspace register one project (RV-042 F-30)", async (t) => {
    const host = new TestHost(t);
    host.linkJj();
    const main = join(host.directory, "orrery");
    const secondary = join(host.directory, "elsewhere");
    mkdirSync(main);
    jj(main, "git", "init", "--no-colocate");
    jj(main, "workspace", "add", secondary);
    // The pointer jj itself wrote, which is relative: `../../orrery/.jj/repo`.
    assert.match(readFileSync(join(secondary, ".jj/repo"), "utf8"), /^\.\.\/.*orrery\/\.jj\/repo$/);
    assert.ok(
      statSync(join(main, ".jj/repo")).isDirectory(),
      ".jj/repo is a directory in the main workspace",
    );
    assert.ok(!existsSync(join(main, ".git")), "non-colocated");
    for (const directory of [main, secondary]) {
      mkdirSync(join(directory, "some/where"), { recursive: true });
    }
    for (const [directory, worktree] of [
      [main, main],
      [join(main, "some/where"), main],
      [secondary, secondary],
      [join(secondary, "some/where"), secondary],
    ] as const) {
      assert.deepEqual(await registeredPlace(host, directory), { project: "orrery", worktree });
    }
  });

  void test("a colocated repository is git's, and jj is not asked", async (t) => {
    const host = new TestHost(t);
    host.linkJj();
    const main = join(host.directory, "colocated");
    mkdirSync(join(main, "some/where"), { recursive: true });
    jj(main, "git", "init", "--colocate");
    assert.ok(existsSync(join(main, ".git")));
    host.replaceProgram("jj", "#!/bin/sh\necho jj was asked >&2; exit 9\n");
    for (const directory of [main, join(main, "some/where")]) {
      assert.deepEqual(await registeredPlace(host, directory), {
        project: "colocated",
        worktree: main,
      });
    }
  });

  void test("no jj, or a directory in no workspace, falls back to the current directory", async (t) => {
    const host = new TestHost(t);
    const fallback = { project: basename(host.directory), worktree: host.directory };
    assert.deepEqual(await registeredPlace(host, host.directory), fallback); // jj absent: ENOENT
    host.replaceProgram(
      "jj",
      `#!/bin/sh\necho 'Error: There is no jj repo in "."' >&2; echo 'Hint: a git repo' >&2; exit 1\n`,
    );
    assert.deepEqual(await registeredPlace(host, host.directory), fallback);
  });
});

/** A stub jj that names DIRECTORY as the workspace root, whose `.jj/repo` is POINTER (RV-042 F-29). */
function jjWithPointer(
  host: TestHost,
  pointer: "file-to-nothing" | "file-to-file" | "missing",
): void {
  mkdirSync(join(host.directory, ".jj"));
  if (pointer === "file-to-nothing") {
    writeFileSync(join(host.directory, ".jj/repo"), "../../gone/.jj/repo");
  } else if (pointer === "file-to-file") {
    writeFileSync(join(host.directory, "plain"), "");
    writeFileSync(join(host.directory, ".jj/repo"), "../plain");
  }
  host.replaceProgram("jj", `#!/bin/sh\necho ${host.directory}\n`);
}

interface Failure {
  /** What the launcher says about it. Without it, the launcher says nothing and does not ask zmx. */
  reason?: RegExp;
  options?: SessionOptions;
  prepare?: (host: TestHost, session: Session) => void;
  check?: (host: TestHost, session: Session) => void;
}

/** Hangs, and does not end at SIGTERM. */
const HANG = "kill -STOP $$";
const SHORT = { settings: { limit: 300 } };

/** Each one differs in one thing from a launcher that registers. */
const FAILURES: Record<string, Failure> = {
  "no zmx session": { options: { environment: { ZMX_SESSION: undefined } } },
  "an empty ZMX_SESSION": { options: { environment: { ZMX_SESSION: "" } } },
  "a POSTAL_SOCKET": {
    options: { environment: { POSTAL_SOCKET: "/some/socket", POSTAL_RUN: "x" } },
  },
  "an empty POSTAL_SOCKET": { options: { environment: { POSTAL_SOCKET: "" } } },
  "a blank POSTAL_SOCKET": { options: { environment: { POSTAL_SOCKET: " " } } },
  "no runtime directory": { options: { environment: { POSTAL_RUNTIME_DIR: undefined } } },
  "an old POSTAL_RUN, and then a failure": {
    reason: /postal\.2/,
    options: { environment: { POSTAL_RUN: "old" } },
    prepare: (host) => {
      host.zmx("");
    },
  },
  "a relative runtime directory": {
    reason: /absolute/,
    options: { environment: { POSTAL_RUNTIME_DIR: "run" } },
  },
  "a relative XDG_RUNTIME_DIR": {
    reason: /absolute/,
    options: { environment: { POSTAL_RUNTIME_DIR: undefined, XDG_RUNTIME_DIR: "xdg" } },
  },
  "no line for the session": {
    reason: /postal\.2/,
    prepare: (host) => {
      host.zmx("no sessions found\n");
    },
  },
  "no zmx": {
    reason: /zmx.*ENOENT/,
    prepare: (host) => {
      host.replaceProgram("zmx", "#!/no/such/shell\n"); // The kernel says so about the interpreter.
    },
  },
  "a zmx list that fails": {
    reason: /zmx/,
    prepare: (host, session) => {
      host.zmx(line({ pid: session.pid }), "exit 3");
    },
  },
  "a zmx list that a signal ends": {
    reason: /zmx/,
    prepare: (host, session) => {
      host.zmx(line({ pid: session.pid }), "kill -KILL $$");
    },
  },
  "half a line, and then zmx list hangs": {
    reason: /zmx.*ETIMEDOUT/,
    options: SHORT,
    prepare: (host) => {
      host.zmx("  name=postal.2\tpid=", HANG);
    },
  },
  "a whole list, and then zmx list hangs": {
    reason: /zmx.*ETIMEDOUT/,
    options: SHORT,
    prepare: (host, session) => {
      host.zmx(line({ pid: session.pid }), HANG);
    },
  },
  "a child of zmx list that keeps its output open": {
    reason: /zmx.*ETIMEDOUT/,
    options: SHORT,
    prepare: (host, session) => {
      execFileSync("mkfifo", [join(host.bin, "hold")]);
      host.zmx(line({ pid: session.pid }), 'exec 3<> "$here/hold"; read -r -t 20 line <&3 &');
    },
    check: (host) => {
      writeFileSync(join(host.bin, "hold"), "\n", { flag: "r+" }); // The child reads a line, and ends.
    },
  },
  "a session name that is not safe": {
    reason: /launch ID/,
    options: { environment: { ZMX_SESSION: "a b" } },
    prepare: (host, session) => {
      host.zmx(line({ name: "a b", pid: session.pid }));
    },
  },
  "a session name with a leading dot": {
    reason: /launch ID/,
    options: { environment: { ZMX_SESSION: ".a" } },
    prepare: (host, session) => {
      host.zmx(line({ name: ".a", pid: session.pid }));
    },
  },
  "a socket path of 108 bytes": {
    reason: /108 bytes/,
    prepare: (host, session) => {
      host.zmx(line({ pid: session.pid, created: createdForPathOf(108, host, session) }));
    },
  },
  "a runtime directory that cannot be written": {
    reason: /EACCES/,
    prepare: (host) => {
      mkdirSync(host.runtime, { mode: 0o500 });
    },
  },
  "a launch directory that is a file": {
    reason: /not a directory/,
    prepare: (host, session) => {
      mkdirSync(join(host.runtime, "launches"), { recursive: true });
      writeFileSync(host.launchDirectory(launchId(session)), "");
    },
  },
  "a registration that cannot be written": {
    reason: /EACCES/,
    prepare: (host) => {
      mkdirSync(join(host.runtime, "registrations"), { recursive: true });
      chmodSync(join(host.runtime, "registrations"), 0o500);
    },
    check: (host, session) => {
      assert.ok(existsSync(host.launchDirectory(launchId(session))), "the directory came first");
    },
  },
  "no git": {
    reason: /git.*ENOENT/,
    prepare: (host) => {
      unlinkSync(join(host.bin, "git"));
    },
  },
  "a git that fails": {
    reason: /git/,
    prepare: (host) => {
      host.replaceProgram(
        "git",
        "#!/bin/sh\necho 'fatal: detected dubious ownership' >&2; echo 'fatal: not a git repository (or any' >&2\nexit 128\n",
      );
    },
  },
  "a git that fails after its answer": {
    reason: /git/,
    prepare: (host) => {
      host.replaceProgram("git", "#!/bin/sh\necho /a; echo /a/.git; exit 1\n");
    },
  },
  "a git that gives no worktree": {
    reason: /worktree/,
    prepare: (host) => {
      host.replaceProgram("git", "#!/bin/sh\necho; echo /a/.git\n");
    },
  },
  "a git that hangs": {
    reason: /git.*ETIMEDOUT/,
    options: SHORT,
    prepare: (host) => {
      host.replaceProgram("git", `#!/bin/sh\n${HANG}\n`);
    },
  },
  "a jj that fails": {
    reason: /jj/,
    prepare: (host) => {
      host.replaceProgram("jj", "#!/bin/sh\necho 'Error: boom' >&2; exit 1\n");
    },
  },
  "a jj that a signal ends": {
    reason: /jj ended with SIGKILL/,
    prepare: (host) => {
      host.replaceProgram("jj", "#!/bin/sh\nkill -KILL $$\n");
    },
  },
  "a jj that hangs": {
    reason: /jj.*ETIMEDOUT/,
    options: SHORT,
    prepare: (host) => {
      host.replaceProgram("jj", `#!/bin/sh\n${HANG}\n`);
    },
  },
  "a jj that gives no path": {
    reason: /jj workspace root/,
    prepare: (host) => {
      host.replaceProgram("jj", "#!/bin/sh\n");
    },
  },
  "a jj that gives a relative path": {
    reason: /jj workspace root/,
    prepare: (host) => {
      host.replaceProgram("jj", "#!/bin/sh\necho some/where\n");
    },
  },
  "a jj that gives two paths": {
    reason: /jj workspace root/,
    prepare: (host) => {
      host.replaceProgram("jj", "#!/bin/sh\necho /a; echo /b\n");
    },
  },
  "a workspace whose .jj/repo points to nothing": {
    reason: /\.jj\/repo/,
    prepare: (host) => {
      jjWithPointer(host, "file-to-nothing");
    },
  },
  "a workspace whose .jj/repo points to a file": {
    reason: /\.jj\/repo/,
    prepare: (host) => {
      jjWithPointer(host, "file-to-file");
    },
  },
  "a workspace without .jj/repo": {
    reason: /\.jj\/repo/,
    prepare: (host) => {
      jjWithPointer(host, "missing");
    },
  },
};

/** A creation time that gives the socket's path this length. */
function createdForPathOf(bytes: number, host: TestHost, session: Session): string {
  return "1".repeat(bytes - Buffer.byteLength(host.socketPath(launchId(session, ""))));
}

async function failToRegister(t: TestContext, failure: Failure): Promise<void> {
  const { reason, options = {}, prepare, check } = failure;
  const host = new TestHost(t);
  const session = host.startSession(options);
  host.zmx(line({ pid: session.pid }));
  prepare?.(host, session);
  const harness = await session.launch();
  notRegistered(host, harness);
  check?.(host, session);
  assert.equal(harness.pid, session.pid);
  assert.deepEqual(harness.environment, expectedEnvironment(host, options));
  assert.equal(await session.finish(), 0);
  if (reason === undefined) {
    assert.equal(session.errors, "");
    assert.ok(!existsSync(join(host.bin, "calls")), "zmx was not asked");
  } else {
    assert.match(
      session.errors,
      /^postal: no messaging: .*\npostal: continuing without messaging in 3 seconds.*\n$/,
    );
    assert.equal(readFileSync(join(host.bin, "sleep.log"), "utf8"), "sleep 3\n");
    assert.match(session.errors, reason);
  }
}

/** All that the launcher got, without the two variables. */
function expectedEnvironment(host: TestHost, { environment = {} }: SessionOptions): object {
  const given = Object.entries({ ...host.environment, ...environment });
  return Object.fromEntries(
    given.filter(([name, value]) => value !== undefined && !/^POSTAL_(SOCKET|RUN)$/.test(name)),
  );
}

void describe("starts the harness with neither variable after", { concurrency: 8 }, () => {
  for (const [what, failure] of Object.entries(FAILURES)) {
    void test(what, (t) => failToRegister(t, failure));
  }

  void test("a directory whose name the broker refuses", async (t) => {
    for (const name of ["a\tb", "a\u0085b", "a\nb", "a\tb/clean", "x".repeat(201)]) {
      const host = new TestHost(t);
      const directory = join(host.directory, name);
      mkdirSync(directory, { recursive: true });
      const { harness } = await launchListed(host, { directory });
      notRegistered(host, harness);
    }
  });

  void test("a worktree whose repository has gone", async (t) => {
    const host = new TestHost(t);
    const main = host.makeRepository("postal");
    const directory = join(host.directory, "linked");
    git(main, "worktree", "add", "--quiet", directory);
    rmSync(join(main, ".git/worktrees/linked"), { recursive: true });
    const { harness, session } = await launchListed(host, { directory });
    notRegistered(host, harness);
    await session.finish();
    assert.match(session.errors, /git rev-parse/);
  });

  void test("a repository without a worktree", async (t) => {
    const host = new TestHost(t);
    git(host.directory, "init", "--quiet", "--bare", "postal.git");
    const { harness } = await launchListed(host, { directory: join(host.directory, "postal.git") });
    notRegistered(host, harness);
  });
});

void test("the harness starts though the reason cannot be written", async (t) => {
  const host = new TestHost(t);
  notRegistered(host, await host.startSession({ before: "exec 2> /dev/full" }).launch());
});

void test("a harness that does not exist ends the runner with 127", async (t) => {
  const session = new TestHost(t).startSession({ command: ["/no/such/harness"] });
  session.write("go");
  assert.equal(await session.finish(), 127);
  // sh says so, as it does for any command that it cannot run.
  assert.match(session.errors, /postal-run: .*\/no\/such\/harness: No such file or directory\n$/);
});

void describe("a harness name that the broker refuses", { concurrency: 8 }, () => {
  for (const harness of ["cLaude", "x".repeat(33)]) {
    void test(`${harness}: a usage error, exit 2, and the harness starts with neither variable`, async (t) => {
      const host = new TestHost(t);
      const session = host.startSession({ harness });
      host.zmx(line({ pid: session.pid }));
      notRegistered(host, await session.launch());
      assert.equal(await session.finish(), 0);
      assert.match(
        session.errors,
        /^postal-launch: usage: .*harness name.*\npostal: continuing without messaging.*\n$/,
      );
      const alone = await new TestHost(t).runLauncher([harness]);
      assert.deepEqual([alone.status, alone.stdout], [2, ""]);
    });
  }
});

void describe("the launcher's limits", { concurrency: 8 }, () => {
  void test("a socket path of 107 bytes and a project of 200 characters are fine", async (t) => {
    const host = new TestHost(t);
    const directory = join(host.directory, "😀".repeat(10) + "x".repeat(190));
    mkdirSync(directory);
    const session = host.startSession({ directory });
    const created = createdForPathOf(107, host, session);
    host.zmx(line({ pid: session.pid, created }));
    const id = launchId(session, created);
    assert.equal(registered(host, await session.launch(), id)["worktree"], directory);
  });

  void test("the program waits 5 s for zmx list and reads the real /proc", () => {
    assert.deepEqual(DEFAULTS, { limit: 5000, proc: "/proc" });
  });

  void test("a registration that cannot be put in place leaves no temporary file", async (t) => {
    const host = new TestHost(t);
    const session = host.startSession();
    const id = launchId(session);
    host.zmx(line({ pid: session.pid }));
    mkdirSync(host.registrationPath(id), { recursive: true });
    const harness = await session.launch();
    assert.ok(!("POSTAL_RUN" in harness.environment || "POSTAL_SOCKET" in harness.environment));
    assert.deepEqual(host.registrations(), [`${id}.json`]);
  });
});

void test("registers nothing from a foreign /proc", async (t) => {
  for (const [status, registers] of [
    [(pid: string): string => `Name:\tnode\nNSpid:\t${pid}\nNSpgid:\t${pid}\n`, true],
    [(pid: string): string => `Name:\tnode\nNSpid:\t${pid}\t2\nNSpgid:\t${pid}\n`, false],
    [(): string => "Name:\tnode\nNSpid:\t\nNSpgid:\t1\n", false],
    [(pid: string): string => `Name:\tnode\nPid:\t${pid}\nNSpgid:\t1\n`, false],
    [undefined, false],
  ] as const) {
    const host = new TestHost(t);
    const proc = join(host.directory, "proc");
    let ticks = 0;
    // The program is the session's own command, so that this /proc, made before it starts, can hold its pid.
    const outcome = await host.runLauncher(["claude"], {
      settings: { proc },
      prepare: (session) => {
        ticks = startTicks(session.pid);
        makeProc(proc, String(session.pid), status);
      },
    });
    if (registers) {
      assert.equal(outcome.status, 0, outcome.stderr);
      assert.equal(host.registration(launchId(outcome.session))["start_ticks"], ticks);
    } else {
      assert.equal(outcome.status, 1);
      assert.deepEqual(host.registrations(), []);
      assert.match(outcome.stderr, /^postal: no messaging: .*(NSpid|status).*\n$/);
    }
  }
});

/** A /proc that is the real one for PID and itself, but with STATUS for `self/status`. */
function makeProc(proc: string, pid: string, status: ((pid: string) => string) | undefined): void {
  mkdirSync(join(proc, "self"), { recursive: true });
  for (const name of ["self/ns", "self/stat", "sys", pid]) {
    symlinkSync(join("/proc", name), join(proc, name));
  }
  if (status !== undefined) {
    writeFileSync(join(proc, "self/status"), status(pid));
  }
}

void test("the broker accepts its registration", async (t) => {
  const host = new TestHost(t);
  await host.startBroker();
  const own = host.startSession({ harness: "pi", environment: { POSTAL_SEND_CAP: "3" } });
  const shell = host.startSession({ shell: true });
  host.zmx(line({ pid: own.pid }) + line({ pid: shell.pid }));
  await own.launch();
  await shell.launch();
  await own.connected();
  await shell.connected();
  assert.equal(host.row(launchId(own))["send_cap"], 3);

  await own.finish();
  const left = `${launchId(shell)}.json`; // The file goes last, after the directory.
  await until(() => host.registrations().join() === left, "the launch retires");
  assert.ok(!existsSync(host.launchDirectory(launchId(own))));
  // The same checks found the other process present.
  assert.ok(existsSync(host.socketPath(launchId(shell))));
  await shell.endHarness();
  await shell.launch();
  await shell.connected();
});

void test("starts the broker with a blank notifier unless one is given", async (t) => {
  const host = new TestHost(t);
  const broker = await host.startBroker();
  assert.equal(broker.environment["POSTAL_NOTIFY"], "");
});

void test("gives the broker the notifier it is given", async (t) => {
  const host = new TestHost(t);
  const broker = await host.startBroker({ notify: "/x/rec" });
  assert.equal(broker.environment["POSTAL_NOTIFY"], "/x/rec");
});

void test("refuses any zmx but the fake, and any runtime directory but its own", (t) => {
  const host = new TestHost(t);
  const { bin, directory } = host;
  host.startSession();
  const other = join(directory, "other");
  mkdirSync(other);
  writeFileSync(join(other, "zmx"), "#!/bin/sh\n", { mode: 0o755 });
  for (const [changed, why] of [
    [{ PATH: `${other}:${bin}` }, /PATH/],
    [{ PATH: `${bin}:${other}` }, /PATH/],
    [{ PATH: undefined }, /PATH/],
    [{ XDG_RUNTIME_DIR: "/run/user/1000" }, /XDG_RUNTIME_DIR/],
    [{ POSTAL_RUNTIME_DIR: `${directory}/../x` }, /POSTAL_RUNTIME_DIR/],
  ] as const) {
    assert.throws(() => host.startSession({ environment: changed }), why);
  }
  unlinkSync(join(bin, "zmx"));
  assert.throws(() => host.startSession(), /ENOENT.*zmx/);
  symlinkSync(join(other, "zmx"), join(bin, "zmx"));
  assert.throws(() => host.startSession(), /zmx is a link/);
  unlinkSync(join(bin, "zmx"));
  copyFileSync(join(other, "zmx"), join(bin, "zmx"));
  assert.throws(() => host.startSession(), /not the fake/);
});

void test("an ordinary session through postal-run reaches the real shim on the test PATH, and a spaced argument survives", async (t) => {
  const host = new TestHost(t);
  const given = ["a spaced argument", "", "*"];
  const { harness, id } = await launchListed(host, { arguments: given });
  registered(host, harness, id);
  assert.deepEqual(harness.arguments, given);
});

/** The usage line's start. */
const USAGE = /^postal-launch: usage: postal-launch HARNESS \[--jail-path DIR\]: .*\n$/;

void describe("postal-launch alone", { concurrency: 8 }, () => {
  void test("prints exactly POSTAL_SOCKET, POSTAL_RUN and POSTAL_LAUNCH_DIR, unjailed", async (t) => {
    const host = new TestHost(t);
    const { status, stdout, stderr, session } = await host.runLauncher(["claude"]);
    const id = launchId(session);
    const registration = host.registration(id);
    assert.deepEqual([status, stderr], [0, ""]);
    assert.equal(stdout, launchOutput(host, id, String(registration["run"])));
    assert.equal(registration["confinement"], "unjailed");
  });

  void test("prints only after the registration file is in place: a print that fails finds it there", async (t) => {
    const host = new TestHost(t);
    const { status, stderr, session } = await host.runLauncher(["claude"], { stdout: "/dev/full" });
    assert.equal(status, 1);
    assert.match(stderr, /^postal: no messaging: .*ENOSPC.*\n$/);
    assert.deepEqual(host.registrations(), [`${launchId(session)}.json`]);
  });

  void test('with --jail-path, reports the socket inside the jail and records "jailed"', async (t) => {
    const host = new TestHost(t);
    const jail = "/run/postal jail"; // A space, which the shim must pass on.
    const { status, stdout, session } = await host.runLauncher([
      "claude",
      "--jail-path",
      `${jail}/`,
    ]);
    const id = launchId(session);
    assert.equal(status, 0);
    assert.match(stdout, new RegExp(`^POSTAL_SOCKET=${jail}/postal\\.sock\n`));
    assert.match(stdout, new RegExp(`\nPOSTAL_LAUNCH_DIR=${host.launchDirectory(id)}\n$`));
    assert.equal(host.registration(id)["confinement"], "jailed");
  });

  void test("with --jail-path, checks the jail's socket path too: 107 bytes are fine, 108 are not", async (t) => {
    for (const [bytes, status] of [
      [107, 0],
      [108, 1],
    ] as const) {
      const host = new TestHost(t);
      const jail = `/${"j".repeat(bytes - "/postal.sock".length - 1)}`;
      const outcome = await host.runLauncher(["claude", "--jail-path", jail]);
      assert.equal(outcome.status, status, outcome.stderr);
      if (status === 1) {
        assert.match(outcome.stderr, /^postal: no messaging: .*108 bytes\n$/);
        assert.deepEqual(host.registrations(), []);
      }
    }
  });

  const declines: Record<string, Record<string, string | undefined>> = {
    "outside zmx": { ZMX_SESSION: undefined },
    "without a runtime directory": { POSTAL_RUNTIME_DIR: undefined, XDG_RUNTIME_DIR: undefined },
    "with POSTAL_SOCKET set but blank": { POSTAL_SOCKET: "" },
  };
  for (const [what, environment] of Object.entries(declines)) {
    void test(`declines silently, with exit 1, ${what}`, async (t) => {
      const host = new TestHost(t);
      const outcome = await host.runLauncher(["claude"], { environment });
      assert.deepEqual([outcome.status, outcome.stdout, outcome.stderr], [1, "", ""]);
      assert.deepEqual(host.registrations(), []);
      assert.ok(!existsSync(join(host.bin, "calls")), "zmx was not asked");
    });
  }

  void test("fails with exit 1 and one stderr line, making nothing, when the runtime directory holds a newline", async (t) => {
    const host = new TestHost(t);
    const runtime = join(host.directory, "run\ntime");
    const outcome = await host.runLauncher(["claude"], {
      environment: { POSTAL_RUNTIME_DIR: runtime },
    });
    assert.deepEqual([outcome.status, outcome.stdout], [1, ""]);
    assert.match(outcome.stderr, /^postal: no messaging: [^\n]*control character[^\n]*\n$/);
    assert.ok(!existsSync(runtime), "the runtime directory was made");
  });

  const usage: Record<string, string[]> = {
    "no harness": [],
    "a harness name the broker refuses": ["Claude"],
    "an unknown option": ["claude", "--jail"],
    "a relative jail path": ["claude", "--jail-path", "run/postal"],
    "a jail path that is missing": ["claude", "--jail-path"],
    "a second harness": ["claude", "codex"],
  };
  for (const [what, launcherArguments] of Object.entries(usage)) {
    void test(`exits 2 with a usage line for ${what}`, async (t) => {
      const host = new TestHost(t);
      const outcome = await host.runLauncher(launcherArguments);
      assert.deepEqual([outcome.status, outcome.stdout], [2, ""]);
      assert.match(outcome.stderr, USAGE);
      assert.ok(!existsSync(join(host.bin, "calls")), "zmx was not asked");
    });
  }

  void test("accepts POSTAL_RUNTIME_DIR without XDG_RUNTIME_DIR", async (t) => {
    const host = new TestHost(t);
    const environment = { POSTAL_RUNTIME_DIR: host.runtime, XDG_RUNTIME_DIR: undefined };
    const { status, session } = await host.runLauncher(["claude"], { environment });
    assert.equal(status, 0);
    assert.deepEqual(host.registrations(), [`${launchId(session)}.json`]);
  });

  void test("has the API of design section 2 (compile-only: tsc checks it, nothing calls it)", () => {
    // Never run: register and main read the real environment, and the tests run inside zmx.
    const consumer = (): void => {
      const registerAsDesigned: (
        harness: string,
        jailPath: string | undefined,
        settings?: Partial<Settings>,
      ) => Registered | undefined = register;
      const mainAsDesigned: (argv: readonly string[], settings?: Partial<Settings>) => 0 | 1 | 2 =
        main;
      const result: Registered | undefined = registerAsDesigned("claude", undefined, { limit: 1 });
      if (result !== undefined) {
        const socket: string = result.socket;
        const run: string = result.run;
        const launchDirectory: string = result.launchDirectory;
        assert.ok([socket, run, launchDirectory].every((value) => value !== ""));
      }
      assert.equal(mainAsDesigned(["claude"], { proc: "/proc" }), 0);
    };
    assert.equal(typeof consumer, "function");
  });
});

void describe("POSTAL_SEND_CAP", { concurrency: 8 }, () => {
  for (const value of ["1", "3", "1000"] as const) {
    void test(`POSTAL_SEND_CAP=${JSON.stringify(value)} registers send_cap ${value}`, async (t) => {
      const host = new TestHost(t);
      const outcome = await host.runLauncher(["claude"], {
        environment: { POSTAL_SEND_CAP: value },
      });
      assert.deepEqual([outcome.status, outcome.stderr], [0, ""]);
      const registration = host.registration(launchId(outcome.session));
      assert.equal(registration["send_cap"], Number(value));
      assert.equal(registration["version"], 1);
    });
  }

  for (const value of [undefined, ""] as const) {
    const what = value === undefined ? "unset" : JSON.stringify(value);
    void test(`POSTAL_SEND_CAP ${what} leaves send_cap out`, async (t) => {
      const host = new TestHost(t);
      const outcome = await host.runLauncher(["claude"], {
        environment: { POSTAL_SEND_CAP: value },
      });
      assert.deepEqual([outcome.status, outcome.stderr], [0, ""]);
      const registration = host.registration(launchId(outcome.session));
      assert.ok(!("send_cap" in registration));
    });
  }

  /** Each bad value, and how the warning quotes it. */
  const badValues = {
    "0": '"0"',
    "-1": '"-1"',
    "+3": '"+3"',
    "1001": '"1001"',
    "10000000000000000000000": '"10000000000000000000000"',
    "1.5": '"1.5"',
    "3.0": '"3.0"',
    "1e2": '"1e2"',
    "0x10": '"0x10"',
    "010": '"010"',
    " 3": '" 3"',
    "3 ": '"3 "',
    "3\n": '"3\\n"',
    three: '"three"',
    NaN: '"NaN"',
    "٣": '"٣"',
    "3\n4": '"3\\n4"',
    '3"': '"3\\""',
  };
  for (const [value, quoted] of Object.entries(badValues)) {
    void test(`POSTAL_SEND_CAP=${JSON.stringify(value)} uses the default cap and warns once`, async (t) => {
      const host = new TestHost(t);
      const outcome = await host.runLauncher(["claude"], {
        environment: { POSTAL_SEND_CAP: value },
      });
      const id = launchId(outcome.session);
      const registration = host.registration(id);
      assert.equal(outcome.status, 0);
      assert.equal(
        outcome.stderr,
        `postal: POSTAL_SEND_CAP is ${quoted}, not a whole number from 1 to 1000, so the default cap applies\n`,
      );
      assert.equal(outcome.stdout, launchOutput(host, id, String(registration["run"])));
      assert.ok(!("send_cap" in registration));
    });
  }

  void test("POSTAL_SEND_CAP adds only send_cap to the whole registration", async (t) => {
    const host = new TestHost(t);
    let ticks = 0;
    const { status, stdout, stderr, session } = await host.runLauncher(["claude"], {
      environment: { POSTAL_SEND_CAP: "3" },
      prepare: (started) => {
        ticks = startTicks(started.pid);
      },
    });
    const id = launchId(session);
    const registration = host.registration(id);
    assert.deepEqual([status, stderr], [0, ""]);
    assert.equal(stdout, launchOutput(host, id, String(registration["run"])));
    assert.deepEqual(registration, {
      version: 1,
      run: registration["run"],
      boot: readFileSync("/proc/sys/kernel/random/boot_id", "utf8").trimEnd(),
      pid_namespace: Number(/\d+/.exec(readlinkSync("/proc/self/ns/pid"))?.[0]),
      start_ticks: ticks,
      project: basename(host.directory),
      worktree: host.directory,
      harness: "claude",
      confinement: "unjailed",
      send_cap: 3,
    });
  });

  void test("POSTAL_SEND_CAP bad value through postal-run keeps the harness and warns once", async (t) => {
    const host = new TestHost(t);
    const { session, harness, id } = await launchListed(host, {
      environment: { POSTAL_SEND_CAP: "1001" },
    });
    assert.equal(await session.finish(), 0);
    const registration = registered(host, harness, id);
    assert.ok(!("send_cap" in registration));
    assert.equal(
      session.errors,
      'postal: POSTAL_SEND_CAP is "1001", not a whole number from 1 to 1000, so the default cap applies\n',
    );
  });

  const declinedStarts: Record<string, Record<string, string | undefined>> = {
    "outside zmx": { ZMX_SESSION: undefined },
    "with POSTAL_SOCKET blank": { POSTAL_SOCKET: "" },
  };
  for (const [what, environment] of Object.entries(declinedStarts)) {
    void test(`POSTAL_SEND_CAP bad value is silent when the start is declined ${what}`, async (t) => {
      const host = new TestHost(t);
      const outcome = await host.runLauncher(["claude"], {
        environment: { ...environment, POSTAL_SEND_CAP: "1001" },
      });
      assert.deepEqual([outcome.status, outcome.stdout, outcome.stderr], [1, "", ""]);
      assert.deepEqual(host.registrations(), []);
      assert.ok(!existsSync(join(host.bin, "calls")), "zmx was not asked");
    });
  }
});
