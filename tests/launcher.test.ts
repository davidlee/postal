/** The stub launcher, with the fake `zmx`, real processes, real repositories and, in one test, the real broker. */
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
import { join } from "node:path";
import { describe, test, type TestContext } from "node:test";
import { sleep } from "../client/testing.ts";
import { DEFAULTS } from "./launcher.ts";
import {
  git,
  TestHost,
  until,
  type Harness,
  type Session,
  type SessionOptions,
} from "./testing.ts";

const CREATED = "1797296380";

interface Entry {
  name?: string;
  pid: number;
  created?: string;
  lead?: string;
  command?: string;
}

/** A session's line, as zmx 1.0.2 prints it. Its `project` label is always wrong: it keeps its first value. */
function line({
  name = "postal.2",
  pid,
  created = CREATED,
  lead = "  ",
  command = "zsh",
}: Entry): string {
  return `${lead}name=${name}\tpid=${String(pid)}\tclients=1\tcreated=${created}\tcwd=file://host/home/\tcmd=${command}\tproject=label\tid=2\n`;
}

/** Field 22 of /proc/PID/stat, counted from the end, where no process's name can disturb. */
function startTicks(pid: number): number {
  const fields = readFileSync(`/proc/${String(pid)}/stat`, "latin1")
    .trimEnd()
    .split(" ");
  return Number(fields.at(21 - 52));
}

function launchId(session: Session, created = CREATED): string {
  return `postal.2@${String(session.pid)}-${created}`;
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

/** Runs a launcher as the command of a session that the list shows. */
async function launchListed(
  host: TestHost,
  options: SessionOptions = {},
): Promise<{ session: Session; harness: Harness; id: string }> {
  const session = host.startSession(options);
  host.zmx(line({ pid: session.pid }));
  return { session, harness: await session.launch(), id: launchId(session) };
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
      host.zmx(line({ pid: session.pid }), 'exec 3<> "$here/hold"; read -r line <&3 &');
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
  "a harness name with a capital": { reason: /harness/, options: { harness: "cLaude" } },
  "a harness name of 33 characters": { reason: /harness/, options: { harness: "x".repeat(33) } },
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
    assert.match(session.errors, /^postal: no messaging: .*\n$/);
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

void test("a harness that does not exist ends the launcher with 127", async (t) => {
  const session = new TestHost(t).startSession({ command: ["/no/such/harness"] });
  session.write("go");
  assert.equal(await session.finish(), 127);
  assert.match(session.errors, /^postal: cannot start \/no\/such\/harness: .*\n$/m);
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
    const { harness, session, id } = await launchWithProc(host, proc, status);
    if (registers) {
      assert.equal(registered(host, harness, id)["start_ticks"], startTicks(session.pid));
    } else {
      notRegistered(host, harness);
      await session.finish();
      assert.match(session.errors, /no messaging: .*(NSpid|status)/);
    }
  }
});

/** A launcher for which all of /proc is real, but for its own status. */
async function launchWithProc(
  host: TestHost,
  proc: string,
  status: ((pid: string) => string) | undefined,
): Promise<{ session: Session; harness: Harness; id: string }> {
  const session = host.startSession({ settings: { proc } });
  const pid = String(session.pid);
  mkdirSync(join(proc, "self"), { recursive: true });
  for (const name of ["self/ns", "self/stat", "sys", pid]) {
    symlinkSync(join("/proc", name), join(proc, name));
  }
  if (status !== undefined) {
    writeFileSync(join(proc, "self/status"), status(pid));
  }
  host.zmx(line({ pid: session.pid }));
  return { session, harness: await session.launch(), id: launchId(session) };
}

void test("the broker accepts its registration", async (t) => {
  const host = new TestHost(t);
  await host.startBroker();
  const own = host.startSession({ harness: "pi" });
  const shell = host.startSession({ shell: true });
  host.zmx(line({ pid: own.pid }) + line({ pid: shell.pid }));
  await own.launch();
  await shell.launch();
  await own.connected();
  await shell.connected();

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
