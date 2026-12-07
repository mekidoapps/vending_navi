// A cursor is advanced only by a commit conditioned on the current run version.
// Public writes, their ownership markers and the pending receipt range share one commit.
import { check, digest, fields, leafPaths, maskedFields, metadata, originalMask, pick, wireJSON } from './delta_firestore.mjs';
const schema = 'osm-delta-v1';
const batchSize = 40;
const absent = { exists: false };
const version = doc => ({ updateTime: doc.updateTime });
const equal = (a, b) => wireJSON(a) === wireJSON(b);
const id = index => String(index).padStart(6, '0');
function contains(raw, data) {
  const expected = fields(data);
  return leafPaths(data).every(path => equal(pick(raw, path), pick(expected, path)));
}

export function classify(row, doc) {
  const raw = doc?.fields || {};
  if (!doc) {
    check(!row.before, 'expected existing document missing: ' + row.path);
    return { disposition: 'created', fieldMask: leafPaths(row.after) };
  }
  if (contains(raw, row.after)) {
    return { disposition: 'skipped', fieldMask: [] };
  }
  check(row.before && contains(raw, row.before), 'baseline or occupied-ID conflict: ' + row.path);
  const desired = fields(row.patch);
  const before = fields(row.before);
  const mask = leafPaths(row.patch).filter(path => {
    const actual = pick(raw, path);
    if (equal(actual, pick(desired, path))) {
      return false;
    }
    check(equal(actual, pick(before, path)), 'independent field value: ' + row.path + ' ' + path);
    const keys = path.split('.');
    for (let n = 1; n < keys.length; n++) {
      const parent = pick(raw, keys.slice(0, n).join('.'));
      check(parent === undefined || parent.mapValue, 'independent parent field: ' + row.path + ' ' + path);
    }
    return true;
  });
  check(mask.length > 0, 'canonical non-patch field differs: ' + row.path);
  return { disposition: 'updated', fieldMask: mask };
}

export class DeltaJournal {
  constructor(db, plan, runId) {
    check(/^osm-delta-[a-z0-9][a-z0-9-]{0,100}$/.test(runId), 'invalid delta run ID');
    check(plan.entries.length === 1473 && new Set(plan.entries.map(row => row.path)).size === 1473, 'invalid scope');
    for (const row of plan.entries) {
      check(/^osm_vending_seed\/osm:(node|way|relation):[1-9][0-9]*$/.test(row.path) ||
        /^osm_vending_aggregate\/p(?:2|4|6)_[0-9bcdefghjkmnpqrstuvwxyz]+$/.test(row.path), 'path outside OSM delta collections');
    }
    this.db = db;
    this.plan = plan;
    this.runId = runId;
    this.root = 'osm_import_runs/' + runId;
  }
  entryPath(index) { return this.root + '/entries/' + id(index); }
  backupPath(index) { return this.root + '/backups/' + id(index); }
  async readRoot() {
    const [doc] = await this.db.get([this.root]);
    if (!doc) {
      return null;
    }
    const run = metadata(doc);
    check(run.schema === schema && run.runId === this.runId && run.project === this.db.project &&
      run.planSha256 === this.plan.planSha256 && run.total === this.plan.entries.length, 'run identity does not match');
    check(['preparing', 'prepared', 'applying', 'applied', 'rolling_back', 'rolled_back'].includes(run.phase) &&
      [run.prepared, run.applied, run.pendingEnd, run.rolledBack].every(n => Number.isSafeInteger(n) && n >= 0 && n <= run.total) &&
      run.rolledBack <= run.applied && run.applied <= run.prepared && (!run.pendingEnd || run.applied < run.pendingEnd && run.pendingEnd <= run.prepared), 'invalid run cursor');
    return { doc, run };
  }

  async createRoot() {
    const meta = {
      schema,
      project: this.db.project,
      runId: this.runId,
      planSha256: this.plan.planSha256,
      total: this.plan.entries.length,
      phase: 'preparing',
      prepared: 0,
      applied: 0,
      rolledBack: 0,
      pendingEnd: 0,
    };
    await this.db.commit([this.db.put(this.root, fields(meta), absent)]);
  }

  advance(state, change) {
    return this.db.put(this.root, fields(change), version(state.doc), Object.keys(change));
  }

  rows(start, end) {
    return this.plan.entries.slice(start, end).map((row, offset) => ({ row, index: start + offset }));
  }

  metaEntry(doc, item, expected) {
    check(doc, 'journal entry missing: ' + item.row.path);
    const entry = metadata(doc);
    check(entry.path === item.row.path && entry.planSha256 === this.plan.planSha256 && entry.index === item.index &&
      entry.state === expected && ['created', 'updated', 'skipped'].includes(entry.disposition), 'journal entry mismatch: ' + item.row.path);
    return entry;
  }

  // end is an exclusive manifest offset. All before-images are durable before
  // the first content mutation; original Firestore fields are copied verbatim.
  async prepareBatch(state, end) {
    const start = state.run.prepared;
    const items = this.rows(start, end);
    const docs = await this.db.get(items.map(x => x.row.path));
    const writes = [];
    let count = 0;
    let bytes = 0;
    for (const [offset, item] of items.entries()) {
      const doc = docs[offset];
      const { row, index } = item;
      const { disposition, fieldMask } = classify(row, doc);
      const raw = doc?.fields || {};
      // Back up to a separate document to avoid doubling the public document's size.
      const entry = {
        index: index,
        path: row.path,
        planSha256: this.plan.planSha256,
        state: 'prepared',
        disposition,
        fieldMask,
        beforeExists: !!doc,
        preCreateTime: doc?.createTime || null,
        preUpdateTime: doc?.updateTime || null,
        postUpdateTime: null,
        beforeSha256: doc ? digest(raw) : null,
      };
      const group = [this.db.put(this.entryPath(index), fields(entry), absent)];
      if (doc) {
        group.push(this.db.put(this.backupPath(index), raw, absent));
      }
      const size = Buffer.byteLength(wireJSON(group));
      if (count && bytes + size > 6 * 1024 * 1024) {
        break;
      }
      bytes += size;
      count++;
      writes.push(...group);
    }
    const prepared = start + count;
    writes.push(this.advance(state, { prepared, phase: prepared === state.run.total ? 'prepared' : 'preparing' }));
    await this.db.commit(writes);
    return count;
  }

  // Keep target and journal write positions together so both server versions
  // can be verified from the same commit response.
  async applyBatch(state, end, interrupt) {
    const start = state.run.applied;
    const items = this.rows(start, end);
    const docs = await this.db.get(items.flatMap(({ row, index }) => [row.path, this.entryPath(index), this.backupPath(index)]));
    const writes = [];
    const positions = [];
    for (const [offset, item] of items.entries()) {
      const { row, index } = item;
      const current = docs[3 * offset];
      const entryDoc = docs[3 * offset + 1];
      const backup = docs[3 * offset + 2];
      const entry = this.metaEntry(entryDoc, item, 'prepared');
      check((current?.createTime || null) === entry.preCreateTime &&
        (current?.updateTime || null) === entry.preUpdateTime &&
        (current ? digest(current.fields || {}) : null) === entry.beforeSha256, 'pre-apply version conflict: ' + row.path);
      check((backup ? digest(backup.fields || {}) : null) === entry.beforeSha256, 'backup missing or changed: ' + row.path);
      const expected = classify(row, current);
      check(expected.disposition === entry.disposition && equal(expected.fieldMask, entry.fieldMask), 'journal classification mismatch: ' + row.path);
      const targetIndex = writes.length;
      if (entry.disposition === 'created') {
        writes.push(this.db.put(row.path, fields(row.after), absent));
      }
      if (entry.disposition === 'updated') {
        writes.push(this.db.put(row.path, maskedFields(fields(row.patch), entry.fieldMask), version(current), entry.fieldMask));
      }
      const journalIndex = writes.length;
      writes.push(this.db.put(this.entryPath(index), fields({ state: 'receipt_pending' }), version(entryDoc), ['state']));
      if (entry.disposition !== 'skipped') {
        positions.push({ targetIndex, journalIndex, path: row.path });
      }
    }
    writes.push(this.advance(state, { phase: 'applying', pendingEnd: end }));
    const receipts = await this.db.commit(writes);
    for (const p of positions)
      check(receipts[p.targetIndex].updateTime &&
        receipts[p.targetIndex].updateTime === receipts[p.journalIndex].updateTime, 'target/ownership write timestamps differ; refuse to seal ' + p.path);
    if (interrupt) {
      throw new Error('emulator interruption after target and ownership commit; receipt pending');
    }
  }

  async seal(state) {
    const start = state.run.applied;
    const end = state.run.pendingEnd;
    const items = this.rows(start, end);
    const docs = await this.db.get(items.flatMap(({ row, index }) => [row.path, this.entryPath(index)]));
    const writes = [];
    for (const [offset, item] of items.entries()) {
      const { row, index } = item;
      const target = docs[2 * offset];
      const entryDoc = docs[2 * offset + 1];
      const entry = this.metaEntry(entryDoc, item, 'receipt_pending');
      // On a lost commit response an immutable co-committed marker proves the
      // version. A newer target, even one with identical contents, cannot be sealed.
      const stamp = entry.disposition === 'skipped' ? null : entryDoc.updateTime;
      if (stamp) {
        check(target?.updateTime === stamp && contains(target.fields || {}, row.after), 'unproven post-apply version: ' + row.path);
      }
      writes.push(this.db.put(this.entryPath(index), fields({ state: 'applied', postUpdateTime: stamp }), version(entryDoc), ['state', 'postUpdateTime']));
    }
    const phase = state.run.phase === 'rolling_back'
      ? 'rolling_back'
      : (end === state.run.total ? 'applied' : 'applying');
    writes.push(this.advance(state, { pendingEnd: 0, applied: end, phase }));
    await this.db.commit(writes);
  }

  // Roll back only the applied prefix. The stored postUpdateTime is immutable,
  // including after rollback, so recovery never adopts a later writer's data.
  async rollbackBatch(state, end) {
    const items = this.rows(state.run.rolledBack, end);
    const entries = await this.db.get(items.map(({ index }) => this.entryPath(index)));
    const records = items.map((item, offset) => this.metaEntry(entries[offset], item, 'applied'));
    const owned = items.filter((_, offset) => records[offset].disposition !== 'skipped');
    const snapshots = owned.length ? await this.db.get(owned.flatMap(({ row, index }) => [row.path, this.backupPath(index)])) : [];
    const docs = new Map(snapshots.filter(Boolean).map(doc => [doc.name, doc]));
    const writes = [];
    for (const [offset, { row, index }] of items.entries()) {
      const entry = records[offset];
      if (entry.disposition !== 'skipped') {
        const target = docs.get(this.db.name(row.path));
        check(typeof entry.postUpdateTime === 'string' && target?.updateTime === entry.postUpdateTime, 'post-apply version conflict: ' + row.path);
        check(contains(target.fields || {}, row.after), 'owned document does not match applied plan: ' + row.path);
        if (entry.disposition === 'created') {
          check(!row.before && !entry.beforeExists && entry.beforeSha256 === null && entry.preUpdateTime === null &&
            !docs.has(this.db.name(this.backupPath(index))), 'created ownership mismatch: ' + row.path);
          writes.push(this.db.remove(row.path, entry.postUpdateTime));
        } else {
          const backup = docs.get(this.db.name(this.backupPath(index)));
          check(entry.beforeExists && backup && digest(backup.fields || {}) === entry.beforeSha256, 'backup missing or changed: ' + row.path);
          const original = classify(row, backup);
          check(original.disposition === 'updated' && equal(original.fieldMask, entry.fieldMask) &&
            typeof entry.preUpdateTime === 'string', 'updated ownership mismatch: ' + row.path);
          const mask = originalMask(backup.fields || {}, entry.fieldMask);
          writes.push(this.db.put(row.path, maskedFields(backup.fields || {}, mask), { updateTime: entry.postUpdateTime }, mask));
        }
      }
      if (entry.disposition === 'skipped') {
        check(entry.beforeExists && entry.postUpdateTime === null && entry.fieldMask.length === 0, 'skipped ownership mismatch: ' + row.path);
      }
      // Skipped documents are never reversed, even if another writer has since changed them.
      writes.push(this.db.put(this.entryPath(index), fields({ state: 'rolled_back' }), version(entries[offset]), ['state']));
    }
    writes.push(this.advance(state, { rolledBack: end, phase: end === state.run.applied ? 'rolled_back' : 'rolling_back' }));
    await this.db.commit(writes);
  }

  // A fresh root snapshot is required after every committed batch. Parallel
  // invocations may stop on a version conflict and safely resume from status.
  async execute(action, { limit = Infinity, interrupt = false } = {}) {
    let state = await this.readRoot();
    if (!state && action === 'prepare') {
      await this.createRoot();
      state = await this.readRoot();
    }
    check(state, 'run does not exist');
    let processed = 0;
    while (true) {
      const run = state.run;
      if (action === 'status') {
        return run;
      }
      if (action === 'prepare') {
        if (run.phase === 'prepared') {
          return run;
        }
        check(run.phase === 'preparing', 'prepare refused in phase ' + run.phase);
        if (processed >= limit) {
          return run;
        }
        processed += await this.prepareBatch(state, Math.min(run.total, run.prepared + batchSize, run.prepared + limit - processed));
      } else if (action === 'apply') {
        if (run.phase === 'applied') {
          return run;
        }
        check(['prepared', 'applying'].includes(run.phase), 'apply refused in phase ' + run.phase);
        if (run.pendingEnd) {
          await this.seal(state);
        } else {
          if (processed >= limit) {
            return run;
          }
          const end = Math.min(run.total, run.applied + batchSize, run.applied + limit - processed);
          await this.applyBatch(state, end, interrupt);
          processed += end - run.applied;
        }
      } else {
        check(action === 'rollback', 'unsupported action');
        if (run.phase === 'rolled_back') {
          return run;
        }
        check(['prepared', 'applying', 'applied', 'rolling_back'].includes(run.phase), 'rollback refused in phase ' + run.phase);
        if (run.phase !== 'rolling_back') {
          // Claim this run before any pending receipt is recovered. A competing
          // forward batch cannot commit against the new root version.
          const phase = run.applied === 0 && !run.pendingEnd ? 'rolled_back' : 'rolling_back';
          await this.db.commit([this.advance(state, { phase })]);
        } else if (run.pendingEnd) {
          await this.seal(state);
        } else {
          if (processed >= limit) {
            return run;
          }
          const end = Math.min(run.applied, run.rolledBack + batchSize, run.rolledBack + limit - processed);
          await this.rollbackBatch(state, end);
          processed += end - run.rolledBack;
        }
      }
      state = await this.readRoot();
    }
  }
}
