// Exercise the delta CLI through its process boundary, using a fresh, loopback-only emulator.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const [scenario, inputArg, resultArg] = process.argv.slice(2);
assert(['full', 'pre-aba', 'post-aba-update', 'post-aba-create', 'interrupted', 'receipt-aba', 'backup-corrupt', 'backup-pre-apply'].includes(scenario));
assert(inputArg && resultArg, 'Usage: test_delta_journal_emulator.mjs <case> <plan inputs> <result.json>');
const project = process.env.GCLOUD_PROJECT;
const host = process.env.FIRESTORE_EMULATOR_HOST;
assert.equal(project, `demo-vn-journal-${scenario}`);
assert.match(host ?? '', /^127\.0\.0\.1:\d+$/);
const inputs = resolve(inputArg);
const script = join(dirname(fileURLToPath(import.meta.url)), 'delta_import.mjs');
const work = await mkdtemp(join(tmpdir(), 'vn-journal-qa-'));
const base = `projects/${project}/databases/(default)/documents`;
const endpoint = `http://${host}/v1/${base}`;
const runId = 'osm-delta-qa-20261206';
let activeRun = runId;
const runPath = `osm_import_runs/${runId}`;
const results = {scenario, project, host, status: 'FAIL', checks: {}, commands: []};
const pause = ms => new Promise(r => setTimeout(r, ms));
const caption = (stage, details) => { results.checks[stage] = details; };
const chunks = (list, size) => Array.from({length: Math.ceil(list.length / size)}, (_, i) => list.slice(i*size, (i+1)*size));
let planHash;

function cli(command, args = []) {
  const options = [script, command, '--inputs', inputs, '--project', project, '--run-id', activeRun];
  if (command !== 'plan') options.push('--emulator');
  if (['prepare','apply','rollback'].includes(command)) options.push('--execute','--approved-plan-sha',planHash);
  const env = {...process.env};
  if (command==='preflight' && env.VN_QA_SOCKET_LOG) env.VN_PREFLIGHT_TRACE=join(dirname(env.VN_QA_SOCKET_LOG),'preflight-requests.ndjson');
  const child = spawn(process.execPath, [...options, ...args], {env,stdio:['ignore','pipe','pipe']});
  let out = '', err = '';
  child.stdout.on('data', s => { out += s; });
  child.stderr.on('data', s => { err += s; });
  const done = new Promise((ok, reject) => {
    child.once('error', reject);
    child.once('close', (code, signal) => {
      const log = {command, run:activeRun, args: args.map(a => a.startsWith(work) ? '<temporary plan>' : a), code, signal};
      if (code !== 0) log.message = (err || out).trim().slice(-700);
      results.commands.push(log);
      ok({code, signal, out, err});
    });
  });
  return {child, done};
}
async function succeed(command, args = []) {
  const r = await cli(command,args).done;
  assert.equal(r.code,0,`${command}: ${r.err} ${r.out}`);
  return r.out;
}
async function deny(command,args = []) {
  const r = await cli(command,args).done;
  assert.notEqual(r.code,0,`${command} should reject this input`);
  return r;
}
async function request(suffix, payload) {
  const response = await fetch(endpoint+suffix, {
    method: payload === undefined ? 'GET' : 'POST',
    headers: {authorization:'Bearer owner','content-type':'application/json'},
    body: payload === undefined ? undefined : JSON.stringify(payload),
  });
  if (response.status === 404 && payload === undefined) return null;
  const value = await response.json();
  assert(response.ok, `Firestore emulator ${response.status}: ${JSON.stringify(value).slice(0,350)}`);
  return value;
}
const get = path => request('/'+path);
const doc = (path, fields) => ({name:base+'/'+path,fields});
const set = (path, fields, guard) => ({update: doc(path,fields), ...(guard ? {currentDocument:guard} : {})});
const commit = writes => request(':commit',{writes});
async function getMany(paths) {
  const found = new Map();
  for (const batch of chunks(paths,240)) {
    const replies = await request(':batchGet',{documents:batch.map(p=>base+'/'+p)});
    for (const r of replies) {
      const path = (r.found?.name || r.missing).slice(base.length+1);
      found.set(path, r.found ?? null);
    }
  }
  assert.equal(found.size,paths.length);
  return paths.map(p=>found.get(p));
}
function value(v) {
  if (v === null) return {nullValue:null};
  if (typeof v === 'string') return {stringValue:v};
  if (typeof v === 'boolean') return {booleanValue:v};
  if (typeof v === 'number') return Number.isInteger(v) ? {integerValue:String(v)} : {doubleValue:v};
  if (Array.isArray(v)) return {arrayValue:{values:v.map(value)}};
  return {mapValue:{fields:fields(v)}};
}
function fields(obj) { return Object.fromEntries(Object.entries(obj).map(([k,v])=>[k,value(v)])); }
function asPlain(v) {
  if ('nullValue' in v) return null;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('arrayValue' in v) return (v.arrayValue.values ?? []).map(asPlain);
  if ('mapValue' in v) return Object.fromEntries(Object.entries(v.mapValue.fields ?? {}).map(([k,x])=>[k,asPlain(x)]));
  return Object.values(v)[0];
}
const entryPath = i => `${runPath}/entries/${String(i).padStart(6,'0')}`;
const backupPath = i => `${runPath}/backups/${String(i).padStart(6,'0')}`;
function assertPlannedLeaves(raw,wanted,path) {
  if (wanted && typeof wanted==='object' && !Array.isArray(wanted)) {
    for (const [k,v] of Object.entries(wanted)) assertPlannedLeaves(raw.mapValue?.fields?.[k],v,path+'.'+k);
  } else {
    assert(raw,'missing planned field: '+path);
    assert.deepEqual(asPlain(raw),wanted,path);
  }
}
const field = (d,k) => d?.fields?.[k] ? asPlain(d.fields[k]) : undefined;
const digest = obj => createHash('sha256').update(JSON.stringify(obj)).digest('hex');
const sentinels = [
  'vending_machines/native_qa','vending_machines/native_qa/products/qa_drink',
  'vending_machines/native_qa/photos/qa_photo','users/qa_user',
  'users/qa_user/favorite_products/qa_drink','users/qa_user/ugc_consent/current',
  'vending_machine_private/native_qa','machine_product_index/qa_index',
  'osm_import_runs/other_qa','osm_import_runs/other_qa/entries/000000',
  'osm_vending_seed/osm:node:987654321987654',
];
const rich = {
  qaNested: {mapValue:{fields:{
    empty:{mapValue:{}}, bytes:{bytesValue:'ACv/'}, big:{integerValue:'9223372036854775797'},
    date:{timestampValue:'2025-10-12T04:05:06.987654Z'}, coordinate:{geoPointValue:{latitude:35.2,longitude:139.3}},
    nullable:{nullValue:null}, ref:{referenceValue:base+'/users/qa_user'},
    array:{arrayValue:{values:[{integerValue:'7'},{doubleValue:7.25},{stringValue:'検証'}]}},
  }}},
};
async function verifySentinels(before) {
  const now = await getMany(sentinels);
  assert.deepEqual(now,before);
  caption('nativeGuard',{documents:sentinels.length, fieldsCreateTimeAndUpdateTime:'unchanged', paths:sentinels});
}

async function run() {
  const planFile = join(work,'plan.json');
  await succeed('plan',['--emit-plan',planFile]);
  const plan = JSON.parse(await readFile(planFile,'utf8'));
  planHash = plan.planSha256;
  assert.match(planHash,/^[0-9a-f]{64}$/);
  const rows = plan.entries;
  assert.equal(rows.length,1473);
  const paths = rows.map(r=>r.path);
  assert.equal(new Set(paths).size,rows.length);
  assert(sentinels.every(p=>!paths.includes(p)),'sentinel path collides with an input target');
  assert(paths.every(p=>/^osm_vending_(seed|aggregate)\/[^/]+$/.test(p)));
  assert.equal(await get(runPath),null,'requires fresh emulator');
  const richIndex = rows.findIndex(r=>r.before !== null && r.path.startsWith('osm_vending_seed/'));
  const skipCreate = rows.findIndex(r=>r.before === null);
  const skipUpdate = rows.findIndex((r,i)=>r.before !== null && i!==richIndex);
  assert([richIndex,skipCreate,skipUpdate].every(i=>i>=0));
  const skipped = new Set([skipCreate,skipUpdate]);
  const nestedIndex = rows.findIndex((r,i)=>!skipped.has(i) && r.before?.center && r.patch?.center);
  assert(nestedIndex>=0,'requires an updated aggregate with a patched center');

  const writes = [];
  for (const [i,r] of rows.entries()) {
    const initial = skipped.has(i) ? r.after : r.before;
    if (initial !== null) {
      const f = fields(initial);
      if (i===richIndex) Object.assign(f,rich);
      if (i===nestedIndex) f.center.mapValue.fields.qaUnmanaged = rich.qaNested;
      writes.push(set(r.path,f,{exists:false}));
    }
  }
  for (const p of sentinels) writes.push(set(p,{guard:value(p),...rich},{exists:false}));
  for (const batch of chunks(writes,200)) await commit(batch);
  const original = await getMany(paths);
  const nativeBefore = await getMany(sentinels);
  const originalPath = paths[richIndex];
  const richBefore = original[richIndex];
  caption('input',{planSha256:planHash,total:rows.length,skippedSamples:[paths[skipCreate],paths[skipUpdate]],typedBackupPath:originalPath});
  if (scenario==='full') {
    const preflight = JSON.parse((await succeed('preflight')).trim());
    assert.deepEqual(preflight.counts,{created:893,updated:578,skipped:2,conflict:0});
    assert.equal(preflight.writes,0);
    assert.equal(preflight.conflicts.length,0);
    assert.match(preflight.readTime,/^\d{4}-.*Z$/);
    assert.equal(await get(runPath),null,'preflight created a run record');
    assert.deepEqual(await getMany(paths),original,'preflight must preserve every target version');
    caption('readOnlyPreflight',{readTime:preflight.readTime,counts:preflight.counts,writes:preflight.writes});
  }
  await succeed('prepare',['--limit','23']);
  await succeed('prepare');
  const entries = await getMany(rows.map((_,i)=>entryPath(i)));
  const backups = await getMany(rows.map((_,i)=>backupPath(i)));
  let existing = 0;
  for (const [i,e] of entries.entries()) {
    assert.equal(field(e,'disposition'),skipped.has(i)?'skipped':(original[i]?'updated':'created'),paths[i]);
    assert.equal(field(e,'preCreateTime'),original[i]?.createTime ?? null,paths[i]);
    assert.equal(field(e,'preUpdateTime'),original[i]?.updateTime ?? null,paths[i]);
    assert.equal(field(e,'beforeExists'),Boolean(original[i]),paths[i]);
    if (original[i]) {
      existing++;
      assert.deepEqual(backups[i]?.fields,original[i].fields,`backup ${paths[i]}`);
    } else {
      assert.equal(backups[i],null,`no fabricated backup: ${paths[i]}`);
    }
  }
  assert.deepEqual(await getMany(paths),original,'prepare may write only to the journal');
  caption('prepared',{entries:entries.length,exactTypedBackups:existing,unknownNestedFieldVerified:true});
  if (scenario==='backup-pre-apply') {
    const path=backupPath(richIndex);
    const saved=await get(path);
    await commit([set(path,{...saved.fields,qaUntrusted:value('backup edited before apply')})]);
    await deny('apply');
    assert.deepEqual(await getMany(paths),original,'invalid prepared backup should block the first write batch');
    caption('badPreparedBackup',{applyRefused:true,targetWrites:0,path:originalPath});
    await verifySentinels(nativeBefore);
    return;
  }
  if (scenario==='pre-aba') {
    await commit([set(originalPath,{...richBefore.fields,qaConflict:value('another edit')})]);
    await commit([set(originalPath,richBefore.fields)]);
    const later = await get(originalPath);
    assert.notEqual(later.updateTime,richBefore.updateTime);
    assert.deepEqual(later.fields,richBefore.fields);
    await deny('apply');
    assert.deepEqual(await get(originalPath),later);
    assert.notEqual(field(await get(entryPath(richIndex)),'state'),'applied');
    caption('preApplyABA',{blocked:true,path:originalPath,preparedTime:richBefore.updateTime,externallyRestoredTime:later.updateTime});
    await verifySentinels(nativeBefore);
    return;
  }
  if (scenario==='full') {
    activeRun = 'osm-delta-qa-overlap-20261206';
    await succeed('prepare');
    activeRun = runId;
  }
  if (scenario==='receipt-aba') {
    await deny('apply',['--interrupt-before-receipt','--limit','31']);
    const partial = await getMany(paths);
    const i = partial.findIndex((d,i)=>d && d.updateTime!==original[i]?.updateTime);
    assert(i>=0,'injected interruption must follow a target write');
    const affected = paths[i];
    await commit([set(affected,{...partial[i].fields,qaExternal:value('independent')})]);
    await commit([set(affected,partial[i].fields)]);
    const later = await get(affected);
    assert.notEqual(later.updateTime,partial[i].updateTime);
    await deny('apply');
    await deny('rollback');
    assert.deepEqual(await get(affected),later);
    caption('receiptABA',{blockedApplyAndRollback:true,fieldsIdentical:true,path:affected,
      journalCommitTime:partial[i].updateTime,otherWriterTime:later.updateTime});
    await verifySentinels(nativeBefore);
    return;
  }
  if (scenario==='interrupted') {
    const launched = cli('apply');
    const sample = rows.findIndex((_,i)=>!skipped.has(i));
    const before = original[sample];
    let hardStop = false;
    for (let i=0;i<5000;i++) {
      const d = await get(paths[sample]);
      if (d && d.updateTime !== before?.updateTime) { hardStop=launched.child.kill('SIGKILL'); break; }
      if (launched.child.exitCode!==null) break;
      await pause(4);
    }
    const status = await launched.done;
    assert(hardStop && status.signal==='SIGKILL','expected to interrupt an actual active apply');
    const partial = await getMany(paths);
    const touched = partial.filter((d,i)=>d?.updateTime!==original[i]?.updateTime).length;
    assert(touched>=1 && touched<rows.length-2,`partial apply touched ${touched}`);
    caption('interruption',{signal:'SIGKILL',visibleTargetWrites:touched});
  } else {
    await succeed('apply',['--limit','31']);
  }
  if (scenario==='full') {
    const partial = await getMany(paths);
    activeRun = 'osm-delta-qa-overlap-20261206';
    await deny('apply');
    await succeed('rollback');
    assert.deepEqual(await getMany(paths),partial,'a competing run cannot take over or undo the first run');
    activeRun = runId;
    caption('concurrentRuns',{secondApplyRejected:true,targetsUnchangedOnSecondRollback:true});
    const concurrent = await Promise.all([cli('apply',['--limit','67']).done,cli('apply',['--limit','61']).done]);
    assert(concurrent.some(r=>r.code===0),'both concurrent workers failed');
    caption('concurrentApply',{exitCodes:concurrent.map(r=>r.code)});
  }
  await succeed('apply');
  const applied = await getMany(paths);
  const journals = await getMany(rows.map((_,i)=>entryPath(i)));
  for (const [i,r] of rows.entries()) {
    assert(applied[i],r.path);
    const raw = applied[i].fields;
    for (const [k,v] of Object.entries(r.after)) assertPlannedLeaves(raw[k],v,r.path+' '+k);
    if (skipped.has(i)) {
      assert.deepEqual(applied[i],original[i],`unchanged skipped: ${r.path}`);
      assert.equal(field(journals[i],'disposition'),'skipped');
    } else {
      assert.equal(field(journals[i],'state'),'applied',r.path);
      assert.equal(field(journals[i],'postUpdateTime'),applied[i].updateTime,r.path);
    }
  }
  assert.deepEqual(applied[richIndex].fields.qaNested,richBefore.fields.qaNested);
  assert.deepEqual(applied[nestedIndex].fields.center.mapValue.fields.qaUnmanaged,
    original[nestedIndex].fields.center.mapValue.fields.qaUnmanaged);
  await succeed('apply');
  assert.deepEqual(await getMany(paths),applied,'repeated apply changed fields or versions');
  caption('applied',{owned:rows.length-skipped.size,preexistingSkipped:skipped.size,sameRunReplayWrites:0,postVersionsChecked:rows.length-skipped.size});
  if (scenario==='backup-corrupt') {
    const bPath=backupPath(richIndex);
    const originalBackup=await get(bPath);
    await commit([set(bPath,{...originalBackup.fields,qaCorruptBackup:value('modified backup')})]);
    await deny('rollback');
    assert.deepEqual(await get(originalPath),applied[richIndex]);
    assert.equal(field(await get(entryPath(richIndex)),'state'),'applied');
    caption('corruptBackup',{blocked:true,liveTargetUntouched:true,path:originalPath});
    await verifySentinels(nativeBefore);
    return;
  }
  if (scenario.startsWith('post-aba-')) {
    const existingUpdate = scenario === 'post-aba-update';
    const i = existingUpdate ? richIndex : rows.findIndex((_,i)=>!original[i] && !skipped.has(i));
    const victim = paths[i];
    if (existingUpdate) {
      await commit([set(victim,{...applied[i].fields,qaConflict:value('external')})]);
    } else {
      await commit([{delete:base+'/'+victim,currentDocument:{updateTime:applied[i].updateTime}}]);
    }
    await commit([set(victim,applied[i].fields,existingUpdate?undefined:{exists:false})]);
    const replacement = await get(victim);
    assert.notEqual(replacement.updateTime,applied[i].updateTime);
    assert.deepEqual(replacement.fields,applied[i].fields);
    await deny('rollback');
    await deny('rollback');
    assert.deepEqual(await get(victim),replacement);
    for (const index of skipped) assert.deepEqual(await get(paths[index]),original[index]);
    caption('postApplyABA',{rollbackBlocked:true,replayBlocked:true,kind:existingUpdate?'updatedThenReverted':'recreated',victim,skipsPreserved:skipped.size});
    await verifySentinels(nativeBefore);
    return;
  }
  let independentSkip;
  if (scenario==='full') {
    const path=paths[skipCreate];
    await commit([set(path,{...applied[skipCreate].fields,qaSkippedEdit:value('external edit after apply')})]);
    independentSkip=await get(path);
  }
  await succeed('rollback',['--limit','29']);
  await deny('apply');
  await succeed('rollback');
  const restored = await getMany(paths);
  for (const [i,d] of restored.entries()) {
    if (independentSkip && i===skipCreate) { assert.deepEqual(d,independentSkip,paths[i]); continue; }
    assert.deepEqual(d?.fields ?? null,original[i]?.fields ?? null,paths[i]);
    if (skipped.has(i)) assert.deepEqual(d,original[i],`preexisting skipped modified: ${paths[i]}`);
  }
  await succeed('rollback');
  await deny('apply');
  assert.deepEqual(await getMany(paths),restored,'repeated rollback changed versions');
  caption('restored',{fullFieldSets:restored.length,skippedVersionsPreserved:2,externalEditOnSkipPreserved:Boolean(independentSkip),repeatRollbackWrites:0,rolledBackRunApplyRejected:true,richBackupChecksum:digest(richBefore.fields.qaNested)});
  await verifySentinels(nativeBefore);
}
try {
  await run(); results.status='PASS';
} catch (error) {
  results.error=error.stack;
  process.exitCode=1;
} finally {
  await writeFile(resolve(resultArg),JSON.stringify(results,null,2)+'\n');
  await rm(work,{recursive:true,force:true});
  console.log(JSON.stringify({scenario,status:results.status,lastStep:Object.keys(results.checks).at(-1),error:results.error?.slice(0,300)}));
}
