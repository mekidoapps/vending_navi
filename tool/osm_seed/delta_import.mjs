#!/usr/bin/env node
// One reviewed OSM delta. Offline planning is the default; every mutation is explicit.
import { writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { buildDeltaPlan } from './delta_contract.mjs';
import { check, RestStore } from './delta_firestore.mjs';
import { classify, DeltaJournal } from './delta_journal.mjs';
const mutations = new Set(['prepare', 'apply', 'rollback']);
function options(args) {
  const action = args[0] && !args[0].startsWith('--') ? args.shift() : 'plan';
  check(['plan', 'preflight', 'status', ...mutations].includes(action), 'unknown delta action');
  const opts = {};
  const flags = new Set(['--emulator', '--execute', '--interrupt-before-receipt']);
  const values = new Set(['--inputs', '--project', '--run-id', '--approved-plan-sha', '--confirm-project', '--limit', '--emit-plan']);
  for (let i = 0; i < args.length; i++) {
    const key = args[i];
    check(!Object.hasOwn(opts, key), 'duplicate option: ' + key);
    if (flags.has(key)) {
      opts[key] = true;
    } else {
      check(values.has(key) && args[i + 1] && !args[i + 1].startsWith('--'), 'unknown or incomplete option: ' + key);
      opts[key] = args[++i];
    }
  }
  check(opts['--inputs'], '--inputs required');
  check(!opts['--emit-plan'] || action === 'plan', '--emit-plan is offline only');
  check(!opts['--execute'] || mutations.has(action), '--execute is only for mutations');
  check(!opts['--interrupt-before-receipt'] || (opts['--emulator'] && action === 'apply'), 'interruption is only for emulator apply');
  const limit = opts['--limit'] === undefined ? Infinity : Number(opts['--limit']);
  if (opts['--limit'] !== undefined) {
    check(opts['--emulator'] && mutations.has(action) &&
      Number.isSafeInteger(limit) && limit > 0, '--limit is a positive emulator-only mutation bound');
  }
  return { action, opts, limit };
}

export async function main(args) {
  const { action, opts, limit } = options([...args]);
  const plan = buildDeltaPlan(opts['--inputs']);
  const summary = { action, planSha256: plan.planSha256, total: plan.entries.length };
  if (action === 'plan') {
    if (opts['--emit-plan']) {
      writeFileSync(opts['--emit-plan'], JSON.stringify(plan) + '\n', { flag: 'wx' });
    }
    return { ...summary, mode: 'offline', writes: 0 };
  }
  const project = opts['--project'];
  const emulator = !!opts['--emulator'];
  check(project, '--project required');
  if (mutations.has(action)) {
    check(opts['--execute'] && opts['--approved-plan-sha'] === plan.planSha256, 'mutation requires --execute and exact --approved-plan-sha');
    if (!emulator) {
      check(opts['--confirm-project'] === project && project === 'vendingnavi', 'explicit matching --confirm-project required');
    }
  }
  const db = new RestStore(project, emulator);
  if (action === 'preflight') {
    const counts = { created: 0, updated: 0, skipped: 0, conflict: 0 };
    const conflicts = [];
    // Read one target to pin the snapshot before paging through all 1,473.
    const readTime = await db.readTime(plan.entries[0].path);
    for (let start = 0; start < plan.entries.length; start += 80) {
      const rows = plan.entries.slice(start, start + 80);
      const docs = await db.get(rows.map(row => row.path), readTime);
      rows.forEach((row, j) => {
        try {
          counts[classify(row, docs[j]).disposition]++;
        } catch (error) {
          counts.conflict++;
          conflicts.push({ path: row.path, reason: error.message });
        }
      });
    }
    return { ...summary, project, emulator, readTime, counts, conflicts, writes: 0 };
  }
  const journal = new DeltaJournal(db, plan, opts['--run-id'] || '');
  return { ...summary, emulator, ...await journal.execute(action, { limit, interrupt: !!opts['--interrupt-before-receipt'] }) };
}
if (import.meta.url === pathToFileURL(process.argv[1] || '').href) {
  main(process.argv.slice(2)).then(result => {
    console.log(JSON.stringify(result));
    if (result.counts?.conflict) {
      process.exitCode = 2;
    }
  }).catch(error => { console.error(error.message); process.exitCode = 1; });
}
