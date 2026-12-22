/** The broker's runtime directory rule, shared by the launcher and the CLI. */

/** The broker's rule, `runtime-directory` in broker/runtime-files.lisp. */
export function runtimeDirectory(environment: NodeJS.ProcessEnv): string | undefined {
  const own = nonEmpty(environment["POSTAL_RUNTIME_DIR"]);
  const xdg = nonEmpty(environment["XDG_RUNTIME_DIR"]);
  const directory = own ?? (xdg === undefined ? undefined : `${withoutLastSlash(xdg)}/postal`);
  if (directory?.startsWith("/") === false) {
    throw new Error(`the runtime directory ${directory} is not an absolute path`);
  }
  return directory === undefined ? undefined : withoutLastSlash(directory);
}

export function withoutLastSlash(path: string): string {
  return path.replace(/\/+$/, "");
}

export function nonEmpty(value: string | undefined): string | undefined {
  return value === undefined || value === "" ? undefined : value;
}
