// postal: the agent's shell inherits this process's environment, so the
// variable is blanked (DEC-003). Step 4's adapter reads the kept value.
declare global {
  var postalSocket: string | undefined;
}
globalThis.postalSocket ??= process.env["POSTAL_SOCKET"] ?? "";
process.env["POSTAL_SOCKET"] = "";

export default function postal(): void {
  // Loading the extension does the work; pi needs a default export.
}
