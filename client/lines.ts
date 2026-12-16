/** Splitting a stream into lines. */

/** A line may hold 1 MiB, like the broker's own limit, so that a broken broker cannot fill the memory. */
export const LINE_LIMIT = 2 ** 20;

const NEWLINE = 0x0a;

/**
 * Takes the octets of a stream in parts. Calls `onLine` with the text of each complete line, without its ending, and
 * `onTooLong` once when a line has more octets than `limit`; after that it ignores everything.
 * It keeps no reference to a part, because the caller reuses the buffer.
 */
export function lineSplitter(
  onLine: (line: string) => void,
  onTooLong: () => void,
  limit: number = LINE_LIMIT,
): (part: Uint8Array) => void {
  let kept: Buffer[] = [];
  let length = 0;

  const keep = (octets: Uint8Array): void => {
    length += octets.length;
    if (length <= limit) {
      kept.push(Buffer.from(octets));
    }
  };

  const takeLine = (): string => {
    const line = Buffer.concat(kept).toString("utf8");
    kept = [];
    length = 0;
    return line;
  };

  return (part) => {
    let rest = part;
    while (length <= limit && rest.length > 0) {
      const end = rest.indexOf(NEWLINE);
      keep(end === -1 ? rest : rest.subarray(0, end));
      if (length > limit) {
        kept = [];
        onTooLong();
      } else if (end !== -1) {
        onLine(takeLine());
      }
      rest = end === -1 ? rest.subarray(rest.length) : rest.subarray(end + 1);
    }
  };
}
