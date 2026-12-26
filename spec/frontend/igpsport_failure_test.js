import assert from "node:assert/strict";
import test from "node:test";

import { MemberMessageError, failureStatus } from "../../app/frontend/lib/igpsport/failure.js";
import { NativeLink } from "../../app/frontend/lib/igpsport/native_link.js";

const notFound = (message) => Object.assign(new Error(message), { name: "NotFoundError" });

// The rejection of a companion request answered with `reply`.
async function rejection(operation, reply) {
  const link = new NativeLink({ bridge: { request: (_event, _data, onReply) => onReply(reply) } });
  try {
    await operation(link);
  } catch (error) {
    return error;
  }
  return assert.fail("the request was expected to reject");
}

const OPERATIONS = [
  ["connect_failed", (link) => link.connect()],
  ["list_failed", (link) => link.listActivities()],
  ["download_failed", (link) => link.downloadActivity({ timestamp: 1 })],
];

test("a closed Chromium chooser is a cancellation", () => {
  const error = notFound("User cancelled the requestDevice() chooser.");

  assert.deepEqual(failureStatus(error, { step: "connect_failed" }), { key: "connect_cancelled" });
});

test("a missing adapter is an ordinary failure", () => {
  const error = notFound("Bluetooth adapter not available.");

  assert.deepEqual(failureStatus(error, { step: "connect_failed" }), { key: "connect_failed" });
});

test("the companion's cancelled reply is a cancellation", async () => {
  const error = await rejection((link) => link.connect(), { status: "cancelled" });

  assert.deepEqual(failureStatus(error, { step: "connect_failed" }), { key: "connect_cancelled" });
});

test("the companion's error is shown alone while the link holds, not once it is dropped", async () => {
  for (const [step, operation] of OPERATIONS) {
    const error = await rejection(operation, { status: "failed", error: "Activez le Bluetooth." });

    assert.deepEqual(failureStatus(error, { step }), { text: "Activez le Bluetooth." }, step);
    assert.deepEqual(failureStatus(error, { step, dropped: true }), { key: "unexpected_disconnect" }, step);
  }
});

test("a failed reply without an error shows the step's text, not the English fallback", async () => {
  for (const [step, operation] of OPERATIONS) {
    const error = await rejection(operation, { status: "failed" });

    assert.deepEqual(failureStatus(error, { step }), { key: step }, step);
  }
});

test("a sentence written for the member is shown alone", () => {
  const error = new MemberMessageError("Ce navigateur ne permet pas de préparer l'import.");

  assert.deepEqual(failureStatus(error, { step: "download_failed" }), { text: error.message });
});

test("a dropped link keeps the interruption message", () => {
  for (const step of ["list_failed", "download_failed"]) {
    const status = failureStatus(new Error("Device disconnected"), { step, dropped: true });

    assert.deepEqual(status, { key: "unexpected_disconnect" }, step);
  }
});

test("any other error shows the step's text without technical detail", () => {
  for (const error of [new Error("No response from service 11 within 10s"), "boom", undefined]) {
    assert.deepEqual(failureStatus(error, { step: "list_failed" }), { key: "list_failed" });
  }
});
