/** The `postal tail` connection loop: one subscription per connection, gaps and backpressure. */
import { randomUUID } from "node:crypto";
import { type Connection, openConnection } from "../client/connection.ts";
import {
  type Answer,
  buildRequest,
  type EventMessage,
  isJsonArray,
  isJsonObject,
  type Request,
  type RequestFields,
} from "../client/protocol.ts";
import type { Context } from "./commands.ts";
import {
  type EventFilters,
  eventMatches,
  gapObject,
  gapRecord,
  MORE_TEXT,
  oneLine,
  recordEvent,
} from "./format.ts";

/** The parsed options of `postal tail`. */
export interface TailOptions {
  from: string | undefined;
  to: string | undefined;
  project: string | undefined;
  history: number;
  full: boolean;
  json: boolean;
}

type BrokerObject = Record<string, unknown>;
type Code = 0 | 1;

class TailSession {
  readonly #options: TailOptions;
  readonly #context: Context;
  readonly #hello: () => Request;
  readonly #filters: EventFilters;
  readonly #done: Promise<Code>;
  #resolveDone: ((code: Code) => void) | undefined = undefined;
  #first = true;
  #stopped = false;
  #blocked = false;
  #pendingConnect = false;
  #accepted = false;
  #connection: Connection | undefined = undefined;
  #answerTimer: NodeJS.Timeout | undefined = undefined;
  #retryTimer: NodeJS.Timeout | undefined = undefined;

  constructor(options: TailOptions, context: Context, hello: () => Request) {
    this.#options = options;
    this.#context = context;
    this.#hello = hello;
    this.#filters = { from: options.from, to: options.to, project: options.project };
    this.#done = new Promise<Code>((resolve) => {
      this.#resolveDone = resolve;
    });
    context.tail.onDrain(() => {
      this.#onDrain();
    });
    context.tail.onClose(() => {
      this.#finish(0);
    });
    context.tail.onStop(() => {
      this.#finish(0);
    });
  }

  start(): Promise<Code> {
    this.#open();
    return this.#done;
  }

  #open(): void {
    if (this.#stopped || this.#blocked || this.#connection !== undefined) {
      return;
    }
    const isFirst = this.#first;
    this.#first = false;
    this.#accepted = false;
    const socketPath = `${this.#context.runtime}/human.sock`;
    this.#connection = openConnection(socketPath, this.#hello(), {
      onAccepted: () => {
        this.#onAccepted(isFirst);
      },
      onAnswer: (answer) => {
        this.#onAnswer(answer);
      },
      onEvent: (event) => {
        this.#onEvent(event);
      },
      onEnd: () => {
        this.#onEnd();
      },
    });
    this.#armAnswerTimer();
  }

  #onAccepted(isFirst: boolean): void {
    if (this.#stopped || this.#connection === undefined) {
      return;
    }
    this.#accepted = true;
    const fields: RequestFields<"tail"> = { full: this.#options.full };
    if (isFirst && this.#options.history > 0) {
      fields.history = this.#options.history;
    }
    this.#connection.send(buildRequest("tail", randomUUID(), fields));
    this.#armAnswerTimer();
  }

  #onAnswer(answer: Answer): void {
    if (this.#stopped) {
      return;
    }
    this.#clearAnswerTimer();
    if (answer.type === "error") {
      this.#context.io.stderr(`postal: ${answer.code}: ${oneLine(answer.message)}\n`);
      this.#finish(1);
      return;
    }
    const value: BrokerObject = isJsonObject(answer.value) ? answer.value : {};
    const events = isJsonArray(value["events"]) ? value["events"] : [];
    for (const event of events) {
      if (isJsonObject(event)) {
        this.#emitEvent(event);
      }
    }
    if (value["more"] === true) {
      this.#context.io.stderr(MORE_TEXT);
    }
  }

  #onEvent(event: EventMessage): void {
    if (!this.#stopped) {
      this.#emitEvent(event);
    }
  }

  #emitEvent(event: BrokerObject): void {
    if (!eventMatches(event, this.#filters)) {
      return;
    }
    const line = this.#options.json
      ? JSON.stringify(event)
      : recordEvent(event, { full: this.#options.full });
    this.#writeLine(line);
  }

  #emitGap(): void {
    const now = this.#context.now();
    const line = this.#options.json ? JSON.stringify(gapObject(now)) : gapRecord(now);
    this.#writeLine(line);
  }

  #writeLine(line: string): void {
    const ok = this.#context.tail.write(`${line}\n`);
    if (!ok) {
      this.#blocked = true;
      this.#connection?.pause();
    }
  }

  #onEnd(): void {
    if (this.#stopped) {
      return;
    }
    this.#clearAnswerTimer();
    this.#connection = undefined;
    if (this.#accepted) {
      this.#emitGap();
    }
    this.#accepted = false;
    this.#scheduleRetry();
  }

  #scheduleRetry(): void {
    this.#retryTimer = setTimeout(() => {
      this.#retryTimer = undefined;
      if (this.#stopped) {
        return;
      }
      if (this.#blocked) {
        this.#pendingConnect = true;
        return;
      }
      this.#open();
    }, this.#context.times.retry);
  }

  #onDrain(): void {
    if (this.#stopped) {
      return;
    }
    this.#blocked = false;
    if (this.#connection !== undefined) {
      this.#connection.resume();
      return;
    }
    if (this.#pendingConnect) {
      this.#pendingConnect = false;
      this.#open();
    }
  }

  #armAnswerTimer(): void {
    this.#clearAnswerTimer();
    const connection = this.#connection;
    if (connection === undefined) {
      return;
    }
    this.#answerTimer = setTimeout(() => {
      this.#answerTimer = undefined;
      if (!this.#stopped && this.#connection === connection) {
        connection.close();
      }
    }, this.#context.times.answer);
  }

  #clearAnswerTimer(): void {
    if (this.#answerTimer !== undefined) {
      clearTimeout(this.#answerTimer);
      this.#answerTimer = undefined;
    }
  }

  #clearRetryTimer(): void {
    if (this.#retryTimer !== undefined) {
      clearTimeout(this.#retryTimer);
      this.#retryTimer = undefined;
    }
  }

  #finish(code: Code): void {
    if (this.#stopped) {
      return;
    }
    this.#stopped = true;
    this.#clearAnswerTimer();
    this.#clearRetryTimer();
    const connection = this.#connection;
    this.#connection = undefined;
    connection?.close();
    this.#resolveDone?.(code);
  }
}

/** Runs `tail` until a signal, a closed stdout, or an error answer. HELLO builds each connection's hello. */
export function runTail(
  options: TailOptions,
  context: Context,
  hello: () => Request,
): Promise<0 | 1> {
  return new TailSession(options, context, hello).start();
}
