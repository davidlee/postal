import assert from "node:assert/strict";
import test from "node:test";

import { LINE_LIMIT, lineSplitter } from "./lines.ts";

interface Split {
  lines: string[];
  tooLong: () => number;
  push: (part: Uint8Array) => void;
}

function split(limit: number = LINE_LIMIT): Split {
  const lines: string[] = [];
  let tooLong = 0;
  const push = lineSplitter(
    (line: string): void => {
      lines.push(line);
    },
    (): void => {
      tooLong += 1;
    },
    limit,
  );
  return { lines, tooLong: () => tooLong, push };
}

/** A Buffer, as a socket gives: its `slice` shares memory, unlike that of other arrays. */
function bytes(text: string): Buffer {
  return Buffer.from(text);
}

void test("delivers several lines from one part", (): void => {
  const s = split();
  s.push(bytes("a\nb\nc\n"));
  assert.deepEqual(s.lines, ["a", "b", "c"]);
});

void test("joins a line from several parts", (): void => {
  const s = split();
  s.push(bytes("hel"));
  s.push(bytes("lo\n"));
  assert.deepEqual(s.lines, ["hello"]);
});

void test("decodes a character split between parts", (): void => {
  const s = split();
  const encoded = bytes("😀\n");
  s.push(encoded.subarray(0, 2));
  s.push(encoded.subarray(2));
  assert.deepEqual(s.lines, ["😀"]);
});

void test("delivers an empty line", (): void => {
  const s = split();
  s.push(bytes("\n"));
  assert.deepEqual(s.lines, [""]);
});

void test("waits for the end of an unfinished line", (): void => {
  const s = split();
  s.push(bytes("abc"));
  assert.deepEqual(s.lines, []);
});

void test("copies octets before the caller overwrites its buffer", (): void => {
  const s = split();
  const first = bytes("abc");
  s.push(first);
  first.fill(0);
  const second = bytes("def\n");
  s.push(second);
  second.fill(0);
  assert.deepEqual(s.lines, ["abcdef"]);
});

void test("accepts a line of exactly the limit and rejects one more", (): void => {
  assert.equal(LINE_LIMIT, 1048576);
  const exact = split();
  exact.push(bytes(`${"x".repeat(LINE_LIMIT)}\n`));
  assert.equal(exact.lines.length, 1);
  assert.equal(exact.lines[0]?.length, LINE_LIMIT);
  assert.equal(exact.tooLong(), 0);
  const over = split();
  over.push(bytes(`${"x".repeat(LINE_LIMIT + 1)}\n`));
  assert.deepEqual(over.lines, []);
  assert.equal(over.tooLong(), 1);
});

void test("checks the limit octet by octet", (): void => {
  const limit = 4;
  const exact = split(limit);
  for (const octet of bytes("abcd\n")) {
    exact.push(Uint8Array.of(octet));
  }
  assert.deepEqual(exact.lines, ["abcd"]);
  assert.equal(exact.tooLong(), 0);
  const over = split(limit);
  for (const octet of bytes("abcde\n")) {
    over.push(Uint8Array.of(octet));
  }
  assert.deepEqual(over.lines, []);
  assert.equal(over.tooLong(), 1);
});

void test("keeps complete lines before a too long one and nothing after it", (): void => {
  const s = split(4);
  s.push(bytes("ok\n12345\nnext\n"));
  assert.deepEqual(s.lines, ["ok"]);
  assert.equal(s.tooLong(), 1);
  s.push(bytes("more\n"));
  assert.deepEqual(s.lines, ["ok"]);
  assert.equal(s.tooLong(), 1);
});
