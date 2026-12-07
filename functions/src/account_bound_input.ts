import {HttpsError} from "firebase-functions/v2/https";

/** New clients pin the account at confirmation. Older clients omit the field. */
export function accountBoundInput(raw: unknown, uid: string): unknown {
  if (typeof raw !== "object" || raw === null ||
      !Object.prototype.hasOwnProperty.call(raw, "expectedUid")) {
    return raw;
  }
  const {expectedUid, ...payload} = raw as Record<string, unknown>;
  if (typeof expectedUid !== "string" || expectedUid.trim().length === 0 ||
      expectedUid.length > 128 || expectedUid !== uid) {
    throw new HttpsError(
      "failed-precondition", "The signed-in account has changed.",
      {appCode: "account-session-changed"},
    );
  }
  return payload;
}
