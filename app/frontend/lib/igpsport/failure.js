// What the panel's status line says when a step fails (docs/dev/IMPORT-SOURCES.md
// §5.3). Raw errors belong to the connection log, never to the status line.

// The member closed the chooser: not a failure.
export class ChooserCancelledError extends Error {
  constructor(message) {
    super(message);
    this.name = "ChooserCancelledError";
  }
}

// An error whose message is already a translated sentence for the member.
export class MemberMessageError extends Error {
  constructor(message) {
    super(message);
    this.name = "MemberMessageError";
  }
}

// `step` is the failing step's own message key, `dropped` whether the computer
// lost the link while listing or downloading, which wins over the error: the
// companion reports the drop and fails the request in no fixed order. Returns
// `{ text }` to show as it is, or the `{ key }` of a panel message.
export function failureStatus(error, { step, dropped = false }) {
  if (chooserClosed(error)) return { key: "connect_cancelled" };
  if (dropped) return { key: "unexpected_disconnect" };
  if (error?.name === "MemberMessageError") return { text: error.message };

  return { key: step };
}

// Chromium's `requestDevice()` also rejects with a NotFoundError when there is
// no Bluetooth adapter: only the message tells the two apart.
export function chooserClosed(error) {
  if (error?.name === "ChooserCancelledError") return true;

  return error?.name === "NotFoundError" && /user cancelled the requestDevice\(\) chooser/i.test(error.message);
}
