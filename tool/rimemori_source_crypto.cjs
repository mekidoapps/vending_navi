'use strict';
const fs = require('node:fs');
const crypto = require('node:crypto');
const MAGIC = Buffer.from('MEKIDO-RIMEMORI-SOURCE-1\n');
const EXPECTED = '257aeb3a8a50e09d5ae5e8dda28a3a41f7473051b4078711d454c3ede23a0858';
const AAD = Buffer.from(JSON.stringify(['rimemori-source', 1, 'com.mekidoapps.rimemori', EXPECTED]));
const MAX_BYTES = 32 * 1024 * 1024;

function main() {
  const [mode, input, output] = process.argv.slice(2);
  if (!['seal', 'open'].includes(mode) || !input || !output || process.argv.length !== 5) throw Error();
  const encoded = process.env.RIMEMORI_CI_TRANSFER_KEY_BASE64 || '';
  const key = Buffer.from(encoded, 'base64');
  if (key.length !== 32 || key.toString('base64') !== encoded) throw Error();
  const size = fs.statSync(input).size;
  if (size <= 0 || size > MAX_BYTES) throw Error();
  const data = fs.readFileSync(input);
  let result;
  if (mode === 'seal') {
    if (crypto.createHash('sha256').update(data).digest('hex') !== EXPECTED) throw Error();
    const nonce = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv('aes-256-gcm', key, nonce);
    cipher.setAAD(AAD);
    const ciphertext = Buffer.concat([cipher.update(data), cipher.final()]);
    result = Buffer.concat([MAGIC, nonce, cipher.getAuthTag(), ciphertext]);
  } else {
    if (data.length <= MAGIC.length + 28 || !data.subarray(0, MAGIC.length).equals(MAGIC)) throw Error();
    const offset = MAGIC.length;
    const decipher = crypto.createDecipheriv('aes-256-gcm', key, data.subarray(offset, offset + 12));
    decipher.setAAD(AAD);
    decipher.setAuthTag(data.subarray(offset + 12, offset + 28));
    result = Buffer.concat([decipher.update(data.subarray(offset + 28)), decipher.final()]);
    if (crypto.createHash('sha256').update(result).digest('hex') !== EXPECTED) throw Error();
  }
  fs.writeFileSync(output, result, {flag: 'wx', mode: 0o600});
  console.log('Reviewed source ' + (mode === 'seal' ? 'sealed' : 'verified and opened'));
}

try { main(); } catch {
  console.error('Source encryption or verification failed');
  process.exitCode = 1;
}
