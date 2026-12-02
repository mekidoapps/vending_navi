import assert from "node:assert/strict";
import {Firestore, Timestamp} from "firebase-admin/firestore";
import {UGC_TERMS_VERSION} from "../src/ugc_terms";

export async function acceptEmulatorContributionTerms(
  functionsBase: string,
  idToken: string,
): Promise<void> {
  const url = new URL(`${functionsBase}/acceptUgcTerms`);
  assert(url.protocol === "http:" && ["127.0.0.1", "localhost"].includes(url.hostname));
  const response = await fetch(url, {
    method: "POST",
    headers: {"content-type": "application/json", authorization: `Bearer ${idToken}`},
    body: JSON.stringify({data: {version: UGC_TERMS_VERSION}}),
  });
  assert.equal(response.status, 200, "Test user must accept the current contribution terms");
  const body = await response.json() as {result?: {version?: string}};
  assert.equal(body.result?.version, UGC_TERMS_VERSION);
}

export async function readVerifiedPrivatePhoto(
  firestore: Firestore,
  machineId: string,
  photoId: string,
  publicData: Record<string, unknown>,
  projectId: string,
  firestoreHost: string,
  idToken: string,
): Promise<Record<string, unknown>> {
  assert.deepEqual(Object.keys(publicData).sort(), ["createdAt", "status"],
    "The public photo may expose only the creation timestamp and publication status");
  assert.equal(publicData.status, "active");
  assert(publicData.createdAt instanceof Timestamp);
  const privateRef = firestore.collection("vending_machine_private").doc(machineId)
    .collection("photos").doc(photoId);
  const privatePhoto = await privateRef.get();
  assert(privatePhoto.exists, "Private metadata must exist for this machine and photo");
  assert(/^(127\.0\.0\.1|localhost):\d+$/.test(firestoreHost));
  const clientRead = await fetch(
    `http://${firestoreHost}/v1/projects/${projectId}/databases/(default)/documents/${privateRef.path}`,
    {headers: {authorization: `Bearer ${idToken}`}},
  );
  assert.equal(clientRead.status, 403, "The signed-in contributor may not read server-only photo metadata");
  return privatePhoto.data()!;
}
