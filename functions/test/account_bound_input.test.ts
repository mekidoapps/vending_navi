import assert from "node:assert/strict";
import test from "node:test";

import {accountBoundInput} from "../src/account_bound_input";
import * as endpoints from "../src/index";

test("the account guard preserves legacy data and forwards only domain fields", () => {
  const legacy = {requestId: "123"};
  assert.equal(accountBoundInput(legacy, "userA"), legacy);
  assert.deepEqual(accountBoundInput({expectedUid: "userA", ...legacy}, "userA"), legacy);
  for (const expectedUid of [null, false, {}, "", "userB", " userA "]) {
    assert.throws(() => accountBoundInput({expectedUid}, "userA"), {
      code: "failed-precondition",
    });
  }
});

test("session change stops each account-scoped callable before it accesses services", async () => {
  const handlers = [
    endpoints.acceptUgcTerms, endpoints.getUgcTermsConsent,
    endpoints.createVendingMachine, endpoints.recognizeVendingMachinePhoto,
    endpoints.updateVendingMachineProducts, endpoints.addVendingMachinePhoto,
    endpoints.submitMachineCorrection, endpoints.submitMachineReport,
    endpoints.blockContentSource, endpoints.resolveContentBlockMode,
    endpoints.unblockContentSource, endpoints.getBlockedContentIds,
  ];
  for (const endpoint of handlers) {
    await assert.rejects(
      () => endpoint.run({auth: {uid: "userB"}, data: {expectedUid: "userA"}} as never),
      {code: "failed-precondition", details: {appCode: "account-session-changed"}},
    );
  }
});
