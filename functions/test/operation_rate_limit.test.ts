import assert from "node:assert/strict";
import test from "node:test";
import {Firestore} from "firebase-admin/firestore";
import {
  buildOperationRateLimitDocumentId,
  buildRateLimitWindow,
  enforceOperationRateLimit,
  OPERATION_RATE_LIMIT_POLICIES,
} from "../src/operation_rate_limit";

test("photo-update windows use UTC hour boundaries", () => {
  const {windowMs} = OPERATION_RATE_LIMIT_POLICIES.addVendingMachinePhoto;
  const hour = Date.UTC(2026, 0, 1, 12);
  assert.deepEqual(buildRateLimitWindow(hour + windowMs - 1, windowMs), {
    startedAtMs: hour, endsAtMs: hour + windowMs,
  });
  assert.equal(buildRateLimitWindow(hour + windowMs, windowMs).startedAtMs, hour + windowMs);
});

test("rate-limit document IDs separate contributors and operations", () => {
  const photo = buildOperationRateLimitDocumentId("reviewer", "addVendingMachinePhoto");
  assert.equal(buildOperationRateLimitDocumentId(" reviewer ", "addVendingMachinePhoto"), photo);
  assert.notEqual(buildOperationRateLimitDocumentId("other-reviewer", "addVendingMachinePhoto"), photo);
  assert.notEqual(buildOperationRateLimitDocumentId("reviewer", "updateVendingMachineProducts"), photo);
});

test("adding a photo stops at the quota and starts a new count next hour", async () => {
  let stored: Record<string, unknown> | undefined;
  const transaction = {
    get: async () => ({exists: stored !== undefined, data: () => stored}),
    set: (_ref: unknown, value: Record<string, unknown>) => { stored = value; },
  };
  const firestore = {
    collection: () => ({doc: (id: string) => id}),
    runTransaction: (run: (tx: typeof transaction) => Promise<void>) => run(transaction),
  } as unknown as Firestore;
  const {maxRequests, windowMs} = OPERATION_RATE_LIMIT_POLICIES.addVendingMachinePhoto;
  const call = (now: number) => enforceOperationRateLimit(firestore, "reviewer", "addVendingMachinePhoto", now);
  for (let i = 0; i < maxRequests; i++) await call(windowMs - 1);
  assert.equal(stored?.count, maxRequests);
  await assert.rejects(call(windowMs - 1), {code: "resource-exhausted"});
  assert.equal(stored?.count, maxRequests);
  await call(windowMs);
  assert.equal(stored?.count, 1);
});
