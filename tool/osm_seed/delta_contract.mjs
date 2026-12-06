// Offline projection for the reviewed December OSM delta. Never initializes Firebase.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { gunzipSync } from 'node:zlib';

import { canonicalFullDocuments } from './full_contract.mjs';
import { COLLECTIONS, SNAPSHOT, sha256, stable } from './pilot_contract.mjs';

const base = fileURLToPath(new URL('../../outputs/osm_seed/2026-09-26/', import.meta.url));
const sourceSnapshotId = 'c6914d668970a9928a69332cac279087d1c2307bda08e8cdc655252e39547cdc';
const sourceTimestamp = '2026-12-01'; // Assembly date. Each observation keeps its own source date.
const attribution = '© OpenStreetMap contributors';
const observedFields = ['rawBrand', 'rawOperator', 'rawManufacturer', 'indoor', 'electronicMoney', 'surveyDate'];
const cellHashes = {
  2: '070c940ae3db49702d14677eb7345dc3a67b618c705c59817bee46a06a6c7ff8',
  4: '86855995d79f17d84dea1c0190e9d7aa03fefdb3eaebfe129e4b0c130fbf9343',
  6: '05382721c7354794816d266f23d5c38c244eb8f14ad56093daaf76c8d4a83c0d',
};

function requireValue(condition, message) {
  if (!condition) throw new Error(message);
}

function lockedFile(file, hash) {
  const bytes = readFileSync(file);
  requireValue(sha256(bytes) === hash, `OSM input SHA mismatch: ${file}`);
  return bytes;
}

function rows(bytes, compressed = false) {
  const text = (compressed ? gunzipSync(bytes) : bytes).toString('utf8');
  return text.trimEnd().split('\n').map(line => JSON.parse(line));
}

function entry(path, before, after) {
  const patch = before === null ? after : Object.fromEntries(
    Object.entries(after).filter(([key, value]) => stable(before[key]) !== stable(value)),
  );
  requireValue(Object.keys(patch).length > 0, `empty delta: ${path}`);
  return { path, before, after, patch };
}

function pointEntry(review, staged, before) {
  const id = review.sourceId;
  requireValue(staged && /^osm:node:[1-9][0-9]*$/.test(id) &&
    staged.status === 'private_review' && staged.source === 'OpenStreetMap' &&
    staged.license === 'ODbL-1.0' && staged.sourceTimestamp === sourceTimestamp &&
    staged.reviewedVersion === review.version && Number.isSafeInteger(review.version) && review.version > 0 &&
    review.source === staged.source && review.license === staged.license && review.attribution === attribution &&
    ['geohash', 'longitude', 'latitude'].every(k => review[k] === staged[k]) &&
    Number.isFinite(staged.latitude) && Math.abs(staged.latitude) <= 90 &&
    Number.isFinite(staged.longitude) && Math.abs(staged.longitude) <= 180,
  `invalid reviewed observation: ${id}`);

  const previous = before !== null;
  requireValue(review.existing === previous && review.reason === (previous ? 'supplement' : 'new'),
    `unapproved outcome or inconsistent previous ID: ${id}`);
  const editedField = previous ? 'supplementEditedAt' : 'osmEditedAt';
  requireValue(staged[editedField] === review.osmEditedAt && Number.isFinite(Date.parse(review.osmEditedAt)) &&
    staged.observationSourceTimestamp === (previous ? SNAPSHOT : review.osmEditedAt),
  `observation provenance mismatch: ${id}`);

  // The reviewed new-ID ledger admits only Tier A after the direct drinks-tag filter.
  // Previous public points keep every canonical field. Only reviewed additions are projected.
  const after = previous ? { ...before } : {
    sourceId: id, latitude: staged.latitude, longitude: staged.longitude, geohash: staged.geohash,
    source: staged.source, license: staged.license, attribution, confidence: 'tier_A_explicit_drinks',
    status: 'published',
  };
  Object.assign(after, {
    sourceSnapshotId, sourceTimestamp, observationSourceTimestamp: staged.observationSourceTimestamp,
    reviewedVersion: staged.reviewedVersion, [editedField]: staged[editedField],
  });
  const additions = previous ? review.addFields : Object.fromEntries(
    observedFields.filter(k => Object.hasOwn(review, k)).map(k => [k, review[k]]),
  );
  requireValue(additions && Object.keys(additions).every(k => observedFields.includes(k)),
    `unapproved point field: ${id}`);
  for (const [key, value] of Object.entries(additions)) {
    requireValue(staged[key] === value && value != null &&
      (['indoor', 'electronicMoney'].includes(key) ? typeof value === 'boolean' : typeof value === 'string') &&
      (!previous || !Object.hasOwn(before, key)), `invalid added field: ${id}/${key}`);
    after[key] = value;
  }
  return entry(`${COLLECTIONS.points}/${id}`, before, after);
}

export function buildDeltaPlan(inputsDir) {
  lockedFile(join(base, 'osm_full_20260928_01.manifest.json'),
    '538365bb60bce679147da956c2388d0785c5388e2cdacd3cedb24e0bd3d7b2c0');
  lockedFile(join(base, 'aggregate_summary.json'),
    '301e66fdc31a2efb5239adfef74b1978f183d17561ef6eaf6055c32fae171601');
  const canonical = canonicalFullDocuments(join(base, 'osm_vending_seed_jp.ndjson.gz'));
  const oldPoints = new Map(canonical.points.map(doc => [doc.id, doc.data]));
  const oldCells = new Map(canonical.aggregates.map(doc => [doc.id, doc.data]));
  const staged = rows(lockedFile(join(inputsDir, 'stage-points.ndjson.gz'), sourceSnapshotId), true);
  const pointById = new Map(staged.map(row => [row.sourceId, row]));
  requireValue(staged.length === 41475 && pointById.size === staged.length, 'missing or duplicate stage point');
  for (const [id, old] of oldPoints) {
    const point = pointById.get(id);
    requireValue(point && ['longitude','latitude','geohash'].every(k => old[k] === point[k]),
      `previous point removed or moved: ${id}`);
  }

  const approved = rows(lockedFile(join(inputsDir, 'osm-candidates.ndjson'),
    '8bb71a3090d5eba40b3d764a28e78c686c27959d6af432a140b143141f75f2ca'));
  const entries = approved.map(r => pointEntry(r, pointById.get(r.sourceId), oldPoints.get(r.sourceId) ?? null));
  requireValue(entries.length === 957 && entries.filter(e => e.before === null).length === 687,
    'unexpected point delta membership');

  const aggregateDir = join(inputsDir, 'stage-aggregates');
  const summary = JSON.parse(lockedFile(join(aggregateDir, 'aggregate_summary.json'),
    '0ab31e4f1dc182b8e27348974654400c07b43d0f35fa489d6236eb235dedc66d'));
  requireValue(summary.sourceSnapshotId === sourceSnapshotId && summary.sourceTimestamp === sourceTimestamp &&
    summary.seedRecords === staged.length, 'stage aggregate provenance mismatch');

  for (const precision of [2, 4, 6]) {
    const manifest = summary.precisions[precision];
    requireValue(manifest.sha256 === cellHashes[precision], 'unexpected cell artifact');
    const cells = rows(lockedFile(join(aggregateDir, `osm_aggregate_p${precision}.ndjson.gz`), manifest.sha256), true);
    const counts = new Map();
    for (const point of staged) {
      const prefix = point.geohash.slice(0, precision);
      counts.set(prefix, (counts.get(prefix) ?? 0) + 1);
    }
    requireValue(cells.length === manifest.cells && cells.length === counts.size, 'stage cell count mismatch');
    for (const row of cells) {
      requireValue(row.precision === precision && row.cellId === `p${precision}_${row.geohash}` &&
        counts.get(row.geohash) === row.count && row.sourceSnapshotId === sourceSnapshotId &&
        row.sourceTimestamp === sourceTimestamp && row.source === 'OpenStreetMap' && row.license === 'ODbL-1.0',
      `stage cell differs from point membership: ${row.cellId}`);
      counts.delete(row.geohash);
      const before = oldCells.get(row.cellId) ?? null;
      if (before?.count === row.count) continue; // Membership unchanged; retain that document's earlier provenance.
      const after = {
        cellId: row.cellId, precision, geohash: row.geohash, count: row.count, center: row.center, bounds: row.bounds,
        sourceSnapshotId, sourceTimestamp, source: row.source, license: row.license, attribution, status: 'published',
      };
      entries.push(entry(`${COLLECTIONS.aggregates}/${row.cellId}`, before, after));
    }
    requireValue(counts.size === 0, 'omitted geo cell');
  }

  requireValue(entries.length === 1473 && new Set(entries.map(e => e.path)).size === entries.length &&
    entries.filter(e => e.before === null).length === 894, 'duplicate or unexpected delta targets');
  return { planSha256: sha256(Buffer.from(stable(entries))), entries };
}
