// Firestore REST Values stay in their original wire types throughout backup and restore.
import { createHash } from 'node:crypto';
import { createRequire } from 'node:module';
export function check(condition, message) {
  if (!condition) {
    throw new Error(message);
  }
}
// In particular, preserve signed zero in doubleValue. int64, timestamps, references
// and bytes come from Firestore as strings and never pass through JS numeric conversion.
export function wireJSON(value) {
  if (Array.isArray(value)) {
    return '[' + value.map(wireJSON).join(',') + ']';
  }
  if (value !== null && typeof value === 'object') {
    return '{' + Object.keys(value).sort().map(k => JSON.stringify(k) + ':' + wireJSON(value[k])).join(',') + '}';
  }
  if (Object.is(value, -0)) {
    return '-0';
  }
  return JSON.stringify(value);
}

export const digest = value => createHash('sha256').update(wireJSON(value)).digest('hex');
export function fields(data) {
  return Object.fromEntries(Object.entries(data).map(([k, v]) => [k, encode(v)]));
}

function encode(v) {
  if (v === null) {
    return { nullValue: null };
  }
  if (typeof v === 'string') {
    return { stringValue: v };
  }
  if (typeof v === 'boolean') {
    return { booleanValue: v };
  }
  if (typeof v === 'number' && Number.isFinite(v)) {
    return Number.isSafeInteger(v) && !Object.is(v, -0) ? { integerValue: String(v) } : { doubleValue: v };
  }
  if (Array.isArray(v)) {
    return { arrayValue: { values: v.map(encode) } };
  }
  if (v && typeof v === 'object') {
    return { mapValue: { fields: fields(v) } };
  }
  throw new Error('invalid canonical plan or journal value');
}
// Only decode our own bounded metadata. Never call this on source/backup data.
export function metadata(doc) {
  function decode(v) {
    if ('stringValue' in v) {
      return v.stringValue;
    }
    if ('integerValue' in v) {
      return Number(v.integerValue);
    }
    if ('nullValue' in v) {
      return null;
    }
    if ('booleanValue' in v) {
      return v.booleanValue;
    }
    if ('arrayValue' in v) {
      return (v.arrayValue.values || []).map(decode);
    }
    throw new Error('unexpected journal value type');
  }
  return Object.fromEntries(Object.entries(doc.fields || {}).map(([key, v]) => [key, decode(v)]));
}

export function leafPaths(data, prefix = '') {
  return Object.entries(data).flatMap(([key, v]) => {
    check(/^[A-Za-z_][A-Za-z_0-9]*$/.test(key), 'unsupported canonical field name');
    const path = prefix ? prefix + '.' + key : key;
    return v && typeof v === 'object' && !Array.isArray(v) && Object.keys(v).length
      ? leafPaths(v, path) : [path];
  });
}

export function pick(raw, path) {
  let value = { mapValue: { fields: raw } };
  for (const key of path.split('.')) {
    const members = value?.mapValue?.fields;
    if (!members || !Object.hasOwn(members, key)) {
      return undefined;
    }
    value = members[key];
  }
  return value;
}

export function maskedFields(raw, mask) {
  const result = Object.create(null);
  for (const path of mask) {
    const value = pick(raw, path);
    if (value === undefined) {
      continue;
    } // A masked but absent field is removed.
    const keys = path.split('.');
    let level = result;
    for (const key of keys.slice(0, -1)) {
      level[key] ??= { mapValue: { fields: Object.create(null) } };
      level = level[key].mapValue.fields;
    }
    level[keys.at(-1)] = value;
  }
  return result;
}

export function originalMask(raw, mask) {
  // Removing the last newly added leaf must not leave an empty map that was absent before.
  return [...new Set(mask.map(path => {
      const keys = path.split('.');
      for (let n = 1; n < keys.length; n++) {
        const ancestor = keys.slice(0, n).join('.');
        if (pick(raw, ancestor) === undefined) {
          return ancestor;
        }
      }
      return path;
    }))];
}

export class RestStore {
  constructor(project, emulator) {
    const host = process.env.FIRESTORE_EMULATOR_HOST;
    if (emulator) {
      check(/^demo-[a-z0-9-]+$/.test(project) && /^127\.0\.0\.1:[1-9][0-9]{0,4}$/.test(host || ''), 'demo project and loopback Firestore emulator required');
      this.origin = 'http://' + host;
    } else {
      check(project === 'vendingnavi' && !host && !process.env.FIREBASE_EMULATOR_HUB &&
        [process.env.GCLOUD_PROJECT, process.env.GOOGLE_CLOUD_PROJECT].every(p => !p || p === project), 'production project or environment mismatch');
      this.origin = 'https://firestore.googleapis.com';
    }
    this.project = project;
    this.emulator = emulator;
    this.prefix = 'projects/' + project + '/databases/(default)/documents/';
  }
  name(path) { return this.prefix + path; }
  async rpc(method, payload) {
    const headers = new Headers({ 'Content-Type': 'application/json', Authorization: 'Bearer owner' });
    if (!this.emulator) {
      if (!this.auth) {
        const require = createRequire(new URL('../../functions/package.json', import.meta.url));
        const { GoogleAuth } = require('google-auth-library');
        this.auth = new GoogleAuth({ scopes: ['https://www.googleapis.com/auth/datastore'] });
      }
      const authHeaders = new Headers(await this.auth.getRequestHeaders(this.origin));
      const authorization = authHeaders.get('authorization');
      check(authorization, 'authorized Google application credentials required');
      headers.set('Authorization', authorization);
      if (authHeaders.has('x-goog-user-project')) {
        headers.set('x-goog-user-project', authHeaders.get('x-goog-user-project'));
      }
    }
    const response = await fetch(this.origin + '/v1/' + this.prefix.slice(0, -1) + ':' + method, {
      method: 'POST', redirect: 'error', signal: AbortSignal.timeout(90000),
      headers, body: wireJSON(payload),
    });
    const text = await response.text();
    if (!response.ok) {
      let status = String(response.status);
      try {
        const error = JSON.parse(text).error;
        status += ' ' + error.status + ' ' + error.message;
      } catch { }
      throw new Error(method + ' rejected: ' + status);
    }
    return JSON.parse(text);
  }
  async readTime(path) {
    const [row] = await this.rpc('batchGet', { documents: [this.name(path)] });
    check(typeof row?.readTime === 'string', 'Firestore did not return a consistent read timestamp');
    return row.readTime;
  }
  async get(paths, readTime) {
    const names = paths.map(p => this.name(p));
    const rows = await this.rpc('batchGet', readTime ? { documents: names, readTime } : { documents: names });
    const result = new Map(rows.map(row => [row.found?.name || row.missing, row.found || null]));
    return names.map(name => { check(result.has(name), 'incomplete Firestore read'); return result.get(name); });
  }
  put(path, raw, condition, mask) {
    const write = { update: { name: this.name(path), fields: raw }, currentDocument: condition };
    if (mask) {
      write.updateMask = { fieldPaths: mask };
    }
    return write;
  }
  remove(path, stamp) { return { delete: this.name(path), currentDocument: { updateTime: stamp } }; }
  async commit(writes) {
    const result = await this.rpc('commit', { writes });
    check(result.writeResults?.length === writes.length, 'incomplete commit receipt; resume using the journal');
    return result.writeResults;
  }
}
