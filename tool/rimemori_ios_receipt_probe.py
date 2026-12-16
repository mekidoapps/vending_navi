"""One owner-reviewed, GET-only observation of the fixed TestFlight build's receipt history."""

import base64
import hashlib
from http.client import HTTPSConnection
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
from urllib.parse import parse_qsl, quote, urlencode, urlsplit


CORE_SHA = "34f55b5b2280cd2886ec73ab31c23ffe42b0a76d20f9bacb7116092ade59313b"
REPO = "mekidoapps/vending_navi"
BRANCH = "refs/heads/validation/rimemori-ios-signing-20261215"
HOST = "api.appstoreconnect.apple.com"
APP = "6844800304"
APP_PATH = "/v1/apps/" + APP
DIRECT = APP_PATH + "/buildUploads"
LINKS = APP_PATH + "/relationships/buildUploads"
BUILDS = "/v1/builds"
APP_QUERY = {"fields[apps]": "bundleId"}
DIRECT_QUERY = {"filter[cfBundleShortVersionString]": "0.15.4", "filter[cfBundleVersion]": "25",
                "filter[platform]": "IOS", "limit": "10"}
BUILD_QUERY = {"filter[app]": APP, "filter[version]": "25", "filter[preReleaseVersion.version]": "0.15.4",
               "filter[preReleaseVersion.platform]": "IOS", "fields[builds]": "version", "limit": "10"}
MAX_GETS = 27


if __name__ == "__main__":
    sys.excepthook = lambda kind, error, trace: print("ASC diagnostic final/undetermined/hold", flush=True)


class Stop(Exception):
    pass


def check(condition, category="incomplete"):
    if not condition:
        raise Stop(category)


def load_core():
    name = "rimemori_ios_receipt_core"
    path = Path(__file__).resolve().with_name(name + ".py")
    content = path.read_bytes()
    check(hashlib.sha256(content).hexdigest() == CORE_SHA)
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    exec(compile(content, str(path), "exec"), module.__dict__)
    return module


core = load_core()


def guard(env):
    expected = {"GITHUB_ACTIONS": "true", "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_REPOSITORY": REPO,
                "GITHUB_REPOSITORY_ID": "1192719072", "GITHUB_REPOSITORY_OWNER_ID": "266310197",
                "GITHUB_ACTOR_ID": "266310197", "GITHUB_REF": BRANCH, "GITHUB_RUN_NUMBER": "22",
                "GITHUB_RUN_ATTEMPT": "1", "GITHUB_JOB": "diagnose", "RUNNER_OS": "Linux", "RUNNER_ARCH": "X64",
                "REPOSITORY_VISIBILITY": "public", "GITHUB_WORKFLOW_REF": REPO + "/.github/workflows/ios-testflight.yml@" + BRANCH}
    check(all(env.get(k) == v for k, v in expected.items()))
    check(env.get("GITHUB_ACTOR") == env.get("GITHUB_TRIGGERING_ACTOR") == "mekidoapps")
    sha = env.get("EXPECTED_SHA", "")
    check(re.fullmatch("[0-9a-f]{40}", sha) and env.get("GITHUB_SHA") == sha == env.get("GITHUB_WORKFLOW_SHA"))
    check(not any(env.get(k, "").lower() in {"1", "true"} for k in
                  ("RUNNER_DEBUG", "ACTIONS_RUNNER_DEBUG", "ACTIONS_STEP_DEBUG")))


def route(path, discovered):
    check(isinstance(path, str) and len(path) <= 4096 and path.isascii() and not any(ord(c) < 33 for c in path))
    p = urlsplit(path)
    check(not p.scheme and not p.netloc and not p.fragment and not p.path.endswith("/"))
    pairs = parse_qsl(p.query, keep_blank_values=True, strict_parsing=True)
    params = dict(pairs)
    check(len(params) == len(pairs))
    if p.path == APP_PATH:
        check(params == APP_QUERY)
        return "app"
    if p.path == DIRECT:
        check(params == DIRECT_QUERY)
        return "direct"
    if p.path == BUILDS:
        check(params == BUILD_QUERY)
        return "processed"
    if p.path == LINKS:
        check(params and set(params) <= {"limit", "cursor"})
        check("limit" not in params or params["limit"] == "10")
        check("cursor" not in params or 0 < len(params["cursor"]) <= 2048 and params["cursor"].isprintable())
        return "linkage"
    match = re.fullmatch(r"/v1/buildUploads/([A-Za-z0-9-]{1,80})", p.path)
    check(match and match[1] in discovered and params == {"fields[buildUploads]": core.FIELDS})
    return "detail"


SIGN = """
const fs = require('node:fs'), crypto = require('node:crypto');
const p = JSON.parse(fs.readFileSync(0, 'utf8'));
const key = crypto.createPrivateKey(Buffer.from(p.p8, 'base64'));
if (key.asymmetricKeyType !== 'ec' || key.asymmetricKeyDetails.namedCurve !== 'prime256v1') process.exit(2);
const enc = o => Buffer.from(JSON.stringify(o)).toString('base64url');
const msg = enc({alg:'ES256',kid:p.kid,typ:'JWT'}) + '.' + enc({iss:p.issuer,iat:p.iat,
  exp:p.iat+120,aud:'appstoreconnect-v1',scope:[p.scope]});
const signature = crypto.sign('sha256',Buffer.from(msg),{key,dsaEncoding:'ieee-p1363'});
if (signature.length !== 64) process.exit(2);
process.stdout.write(msg+'.'+signature.toString('base64url'));
"""


def signer(node, p8, kid, issuer):
    check(isinstance(p8, str) and 0 < len(p8) <= 8192 and
          base64.b64decode(p8, validate=True).startswith(b"-----BEGIN PRIVATE KEY-----"))
    check(re.fullmatch(r"[A-Z0-9]{10}", kid) and
          re.fullmatch(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", issuer))

    def sign(scope):
        data = {"p8": p8, "kid": kid, "issuer": issuer, "iat": int(time.time()), "scope": scope}
        # No credential in the child environment, command line, filesystem or stderr.
        child_env = {k: os.environ[k] for k in ("SYSTEMROOT", "WINDIR") if k in os.environ}
        result = subprocess.run([str(node), "-e", SIGN], input=json.dumps(data).encode(),
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=child_env, timeout=4)
        check(result.returncode == 0 and re.fullmatch(rb"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{86}", result.stdout))
        return result.stdout.decode("ascii")
    return sign


def exchange(path, token):
    conn = HTTPSConnection(HOST, timeout=5)
    try:
        conn.request("GET", path, headers={"Authorization": "Bearer " + token, "Accept": "application/json"})
        response = conn.getresponse()
        limit = 1024 * 1024 if response.status == 200 else 32768
        return response.status, response.getheader("Content-Type", ""), response.read(limit + 1)
    finally:
        conn.close()


def error_shape(mime, body):
    shape = core.unknown_error_shape(mime, body)
    if shape != "code-present-unmapped":
        return shape
    known = {"FORBIDDEN_ERROR": "forbidden", "NOT_AUTHORIZED": "not-authorized",
             "PARAMETER_ERROR": "parameter", "NOT_FOUND": "not-found", "RATE_LIMIT_EXCEEDED": "rate-limit"}
    def fixed_label(code):
        return next((label for prefix, label in known.items() if code == prefix or code.startswith(prefix + ".")), shape)
    labels = {fixed_label(item["code"]) for item in json.loads(body)["errors"]}
    return labels.pop() if len(labels) == 1 else "multiple"


class Reader:
    def __init__(self, sign, transport, emit):
        self.sign = sign
        self.transport = transport
        self.emit = emit
        self.calls = 0
        self.discovered = set()
        self.deadline = time.monotonic() + 200

    def get(self, path):
        stage = route(path, self.discovered)
        check(self.calls < MAX_GETS and time.monotonic() < self.deadline)
        self.calls += 1
        token = self.sign(apple_get_scope(path))
        status, mime, body = self.transport(path, token)
        check(type(status) is int and 100 <= status <= 599 and isinstance(body, bytes))
        if status != 200:
            shape = error_shape(mime, body) if status == 403 else "held"
            self.emit(f"{stage}/http-{status}/{shape}")
            raise core.GetFailure(status)
        check(len(body) <= 1024 * 1024 and "json" in mime.lower())
        doc = json.loads(body)
        check(isinstance(doc, dict) and "errors" not in doc)
        if stage == "linkage":
            rows = doc["data"]
            check(isinstance(rows, list) and len(rows) <= core.PAGE_SIZE)
            for row in rows:
                check(row["type"] == "buildUploads" and isinstance(row["id"], str)
                      and re.fullmatch(r"[A-Za-z0-9-]{1,80}", row["id"]))
                self.discovered.add(row["id"])
        return doc


def filtered(doc, path, kind):
    data = doc["data"]
    check(isinstance(data, list) and len(data) <= 10)
    expected = urlsplit(path)
    self_url = urlsplit(doc["links"]["self"])
    check(self_url.scheme == "https" and self_url.netloc == HOST and self_url.path == expected.path and not self_url.fragment)
    def selectors(query):
        return sorted((k, v) for k, v in parse_qsl(query, strict_parsing=True) if k != "limit")
    check(selectors(self_url.query) == selectors(expected.query))
    paging = doc["meta"]["paging"]
    total, limit = paging["total"], paging["limit"]
    check(type(total) is int and type(limit) is int and 0 <= len(data) <= total and 0 < limit and len(data) <= limit)
    if not data:
        check(total == 0 and doc["links"].get("next") is None and paging.get("nextCursor") is None)
        return "no-match-observed"
    for row in data:
        check(row["type"] == kind and isinstance(row["id"], str) and row["id"])
        a = row["attributes"]
        if kind == "builds" and a["version"] == "25":
            return "match-observed"
        if kind == "buildUploads" and (a["cfBundleShortVersionString"], a["cfBundleVersion"], a["platform"]) == core.LOOKUP:
            return "match-observed"
    return "unresolved-nonempty"


def diagnose(reader, emit):
    app = reader.get(APP_PATH + "?" + urlencode(APP_QUERY))["data"]
    check(app["type"] == "apps" and app["id"] == APP and app["attributes"]["bundleId"] == "com.mekidoapps.rimemori")
    emit("app/http-200/identity-confirmed")
    direct = DIRECT + "?" + urlencode(DIRECT_QUERY)
    try:
        result = filtered(reader.get(direct), direct, "buildUploads")
        source = "direct"
        emit("direct/http-200/" + result)
    except core.GetFailure as failure:
        if failure.status != 403:
            raise
        # The direct rejection already has its own fixed observation. It remains a rejection.
        obs = core.inspect_upload_history(reader.get, safe_asc_pages)
        source = "linkage"
        emit("linkage/" + obs.stage + "/" + obs.outcome)
        result = obs.outcome
    if result != "no-match-observed":
        emit("final/" + source + "/" + result + "/hold")
        return 2
    builds = BUILDS + "?" + urlencode(BUILD_QUERY)
    processed = filtered(reader.get(builds), builds, "builds")
    emit("processed/http-200/" + processed)
    if processed != "no-match-observed":
        emit("final/processed/" + processed + "/hold")
        return 2
    emit("final/" + source + "/both-no-match-observed/diagnostic-only")
    return 0


def trusted_linux_node(resolved_path, tool_cache):
    if tool_cache != "/opt/hostedtoolcache":
        return False
    if resolved_path in {"/usr/bin/node", "/usr/local/bin/node"}:
        return True
    return re.fullmatch(r"/opt/hostedtoolcache/node/[0-9]+\.[0-9]+\.[0-9]+/x64/bin/node", resolved_path) is not None


def main():
    try:
        check(len(sys.argv) == 1)
        guard(os.environ)
        import resource
        resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
        node = Path(shutil.which("node") or "").resolve()
        check(node.is_file() and os.access(node, os.X_OK) and
              trusted_linux_node(node.as_posix(), os.environ.get("RUNNER_TOOL_CACHE")))
        signing = signer(node, os.environ.pop("ASC_API_KEY_P8_BASE64"),
                         os.environ.pop("ASC_API_KEY_ID"), os.environ.pop("ASC_API_ISSUER_ID"))
        emit = lambda line: print("ASC diagnostic " + line, flush=True)
        return diagnose(Reader(signing, exchange, emit), emit)
    except Exception:
        print("ASC diagnostic final/undetermined/hold", flush=True)
        return 1


# Reviewed original scope builder and paged-response verifier are included below.
def apple_get_scope(request_path):
    """Express the same GET selectors in Apple's documented JWT form, apart from paging controls."""
    parts=urlsplit(request_path)
    check(not parts.scheme and not parts.netloc and not parts.fragment and parts.path.startswith('/v1/'), 'scope')
    query=[]
    keys=set()
    for name,value in parse_qsl(parts.query,keep_blank_values=True,strict_parsing=True):
        check(name not in keys,'scope')
        keys.add(name)
        if name in ('limit','cursor','sort'):
            continue
        check(re.fullmatch(r'(?:filter|fields)\[[A-Za-z0-9.]+\]',name) and value,'scope')
        query.append((name,value))
    # Brackets and comma spelling follows Apple's scope examples. The HTTP URI stays percent-encoded.
    selectors=urlencode(query,safe='[],',quote_via=quote)
    return 'GET '+parts.path+('?' + selectors if selectors else '')


def safe_asc_pages(get, path):
    rows=[]
    visited=set()
    ids=set()
    total=None
    fixed=urlsplit(path)
    def filters(query):
        return sorted((k,v) for k,v in parse_qsl(query,keep_blank_values=True) if k not in ('cursor','limit','sort'))
    def validate_link(link):
        check(isinstance(link,str),'incomplete-read')
        p=urlsplit(link)
        check(p.scheme=='https' and p.netloc=='api.appstoreconnect.apple.com' and p.path==fixed.path and
              not p.fragment and filters(p.query)==filters(fixed.query),'unexpected-response')
        return p
    for _ in range(10):
        check(path not in visited,'unexpected-response')
        visited.add(path)
        page=get(path)
        check(isinstance(page,dict) and 'errors' not in page and isinstance(page.get('data'),list) and
              isinstance(page.get('links'),dict) and isinstance(page.get('meta'),dict),'incomplete-read')
        validate_link(page['links'].get('self'))
        meta=page['meta'].get('paging')
        check(isinstance(meta,dict) and type(meta.get('total')) is int and meta['total']>=0 and
              type(meta.get('limit')) is int and meta['limit']>0 and len(page['data'])<=meta['limit'],'incomplete-read')
        if total is None:
            total=meta['total']
        check(total==meta['total'],'incomplete-read')
        for row in page['data']:
            check(isinstance(row,dict) and isinstance(row.get('type'),str) and isinstance(row.get('id'),str) and
                  row['id'] and (row['type'],row['id']) not in ids,'incomplete-read')
            ids.add((row['type'],row['id']))
            rows.append(row)
        check(len(rows)<=total,'incomplete-read')
        next_page=page['links'].get('next')
        next_cursor=meta.get('nextCursor')
        if next_page is None:
            check(next_cursor is None and len(rows)==total,'incomplete-read')
            return rows
        check(page['data'] and len(rows)<total,'incomplete-read')
        parts=validate_link(next_page)
        if next_cursor is not None:
            check(isinstance(next_cursor,str) and next_cursor and
                  [v for k,v in parse_qsl(parts.query) if k=='cursor']==[next_cursor],'incomplete-read')
        path=parts.path+'?'+parts.query
    raise Stop('incomplete-read')


if __name__ == "__main__":
    raise SystemExit(main())
