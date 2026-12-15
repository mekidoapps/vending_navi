"""Upload the single reviewed Rimemori IPA after a separate, approved manual dispatch."""

import hashlib
import hmac
from http.client import HTTPException
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError
from urllib.parse import parse_qsl, quote, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
import zipfile

import rimemori_ios_sign as native


REPO = 'mekidoapps/vending_navi'
BRANCH = 'validation/rimemori-ios-signing-20261215'
WF = '.github/workflows/ios-testflight.yml'
RUN = 49411716660
SIGN_SHA = 'ffb47f53b14de34ebfa84c2525bb85db2a54fe16'
PREFLIGHT_FAILURE_RUN = 49426014905
PREFLIGHT_FAILURE_JOB = 152138457231
PREFLIGHT_FAILURE_SHA = '6ea0047719ada02540b38cac8ccb2ac1be639bbb'
ARTIFACT = 16821103429
SIZE = 16866571
OUTER_SHA = '3412b8ceebae44bd209d6ad60eff8e35b3479e3903e2da3d627fc0a55310040b'
IPA_SHA = 'fde53e6e04babf85770f53a3d245c011710ad2c0700acc2b33b3ddd7a1f08314'
HELPER_SHA = 'ec5964ca243fd5c9f2b64a630e0c74da27310127bbd686b8a8533125049df75d'
CERT_KEYCHAIN_ID = '9BC53625672EDC7A31F9D9585F353CEC11B5FAC9'
STORE_APP = '6844800304'
RUN_NAME = 'Rimemori internal upload 0.15.4 (25) once'
GIT_API = 'https://api.github.com/repos/' + REPO
ASC_API = 'https://api.appstoreconnect.apple.com'
STAGE = 'entry'
APPLE_GET_STAGES = {'apple-app', 'apple-build-uploads', 'apple-builds', 'apple-beta-groups', 'apple-group-testers'}
STAGES = {'entry','guard','github-history','known-preflight-stop','source-run','artifact-metadata','artifact-download',
          'artifact-integrity','archive-hmac','decrypt','receipt','verify-ipa','credential',
          'send-once','cleanup'} | APPLE_GET_STAGES


class Stop(Exception):
    def __init__(self, category):
        super().__init__(category)
        self.category = category


def stage(name):
    global STAGE
    if name not in STAGES:
        raise Stop('validation')
    STAGE = name


def check(condition, category='validation'):
    if not condition:
        raise Stop(category)


def folder():
    return native.work().parent / 'rimemori-ios-upload'


def guard():
    stage('guard')
    native.guard()
    check(re.fullmatch('[a-f0-9]{64}', IPA_SHA), 'missing-pin')
    check(native.sha256(Path(native.__file__).resolve()) == HELPER_SHA)
    repo = Path(os.environ['GITHUB_WORKSPACE']).resolve()
    check(Path(__file__).resolve() == repo / 'tool/rimemori_ios_upload.py')
    head = os.environ['EXPECTED_SHA']
    check(head not in (SIGN_SHA,PREFLIGHT_FAILURE_SHA) and
          os.environ['GITHUB_RUN_ID'] not in (str(RUN),str(PREFLIGHT_FAILURE_RUN)))
    current = native.command(['git','-C',str(repo),'show',head+':tool/rimemori_ios_upload.py'],output=True)
    check(hashlib.sha256(current).hexdigest() == native.sha256(Path(__file__)))
    check(not any(os.environ.get(k) for k in (native.CERT_ENV,native.PASSWORD_ENV,native.PROFILE_ENV)))


def original_identity():
    return {'workflow': REPO+'/'+WF+'@refs/heads/'+BRANCH, 'revision': SIGN_SHA, 'run': str(RUN), 'attempt':'1',
            'sourceZipSha256':native.SOURCE_SHA,'dartLockSha256':native.DART_LOCK,'podfileLockSha256':native.POD_LOCK,
            'bundle':native.BUNDLE,'version':native.VERSION,'build':native.BUILD}


def expected_receipt():
    return {**original_identity(),'ipaSha256':IPA_SHA,'profileSha256':native.PROFILE_SHA,
            'certificateSha256':native.CERT_SHA,'profileUUID':native.PROFILE_UUID,'signed':True}


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def apple_error_class(error):
    """Return a fixed classification. Never copy a server string to logs or to an exception."""
    classes={
        'NOT_AUTHORIZED':'not-authorized', 'FORBIDDEN_ERROR':'forbidden',
        'PARAMETER_ERROR.ILLEGAL':'parameter-illegal', 'PARAMETER_ERROR.INVALID':'parameter-invalid',
        'PARAMETER_ERROR.REQUIRED':'parameter-required', 'PARAMETER_ERROR':'parameter',
        'NOT_FOUND':'not-found', 'PATH_ERROR':'path', 'RATE_LIMIT_EXCEEDED':'rate-limit',
        'METHOD_NOT_ALLOWED':'method-not-allowed',
    }
    try:
        if 'json' not in error.headers.get('Content-Type','').lower():
            return 'unclassified'
        body=error.read(32769)
        if len(body)>32768:
            return 'unclassified'
        errors=json.loads(body).get('errors')
        if not isinstance(errors,list) or not 1<=len(errors)<=32:
            return 'unclassified'
        matched=set()
        for item in errors:
            code=item.get('code') if isinstance(item,dict) else None
            label='unclassified'
            if isinstance(code,str):
                label=next((name for prefix,name in classes.items() if code==prefix or code.startswith(prefix+'.')),label)
            matched.add(label)
        return next(iter(matched)) if len(matched)==1 else 'multiple'
    except (AttributeError,ValueError,OSError,RecursionError,HTTPException):
        return 'unclassified'


def fetch_json(url, headers):
    req = Request(url, headers=headers, method='GET')
    apple = urlsplit(url).netloc == 'api.appstoreconnect.apple.com'
    if apple:
        check(STAGE in APPLE_GET_STAGES and url.startswith(ASC_API+'/v1/'),'unexpected-response')
    try:
        with build_opener(NoRedirect()).open(req,timeout=30) as response:
            if apple:
                check(type(response.status) is int and 100<=response.status<=599,'unexpected-response')
                print(f'ASC GET [{STAGE}/http-{response.status}]', flush=True)
            check(response.status==200 and 'json' in response.headers.get('Content-Type','').lower(),'unexpected-response')
            data=response.read(4*1024*1024+1)
            check(len(data)<=4*1024*1024,'unexpected-response')
    except HTTPError as error:
        status=error.code
        try:
            if apple:
                check(type(status) is int and 100 <= status <= 599,'unexpected-response')
                raise Stop(f'http-{status}/{apple_error_class(error)}') from None
        finally:
            error.close()
        raise Stop({401:'api-permission',403:'api-permission',429:'api-throttled'}.get(status,'api-read')) from None
    doc=json.loads(data)
    check(isinstance(doc,dict) and 'errors' not in doc,'unexpected-response')
    return doc


def confirm_history(items, this_run):
    matching = [r for r in items if r['display_title']==RUN_NAME]
    by_id = {r['id']: r for r in matching}
    check(this_run != PREFLIGHT_FAILURE_RUN and len(matching)==2 and
          set(by_id)=={this_run,PREFLIGHT_FAILURE_RUN},'duplicate-or-history')
    current=by_id[this_run]
    previous=by_id[PREFLIGHT_FAILURE_RUN]
    check(current['run_attempt']==1 and current['head_sha']==os.environ['EXPECTED_SHA'] and
          previous['head_sha']==PREFLIGHT_FAILURE_SHA and previous['run_attempt']==1 and
          previous['status']=='completed' and previous['conclusion']=='failure','duplicate-or-history')


def confirm_previous_preflight_job(job):
    # The immutable run and its local fixed diagnostic identify a failure before altool.
    # No other prior failure (including an uncertain upload) is accepted for this dispatch.
    check(job.get('id')==PREFLIGHT_FAILURE_JOB and job.get('run_id')==PREFLIGHT_FAILURE_RUN and
          job.get('head_sha')==PREFLIGHT_FAILURE_SHA and job.get('head_branch') in (None,BRANCH) and
          job.get('name')=='upload' and job.get('status')=='completed' and job.get('conclusion')=='failure',
          'previous-result-unconfirmed')
    expected={'Fetch the single approved signed artifact':'success',
              'Verify the original signed payload and signature':'success',
              'Check the destination and upload once':'failure',
              'Remove transient material':'success'}
    steps=job.get('steps')
    check(isinstance(steps,list),'previous-result-unconfirmed')
    reviewed=[(s.get('name'),s.get('conclusion')) for s in steps if s.get('name') in expected and s.get('status')=='completed']
    check(len(reviewed)==len(expected) and dict(reviewed)==expected,'previous-result-unconfirmed')


def source_jobs(document):
    jobs=document.get('jobs')
    check(document.get('total_count')==2 and isinstance(jobs,list) and len(jobs)==2 and
          {job['name'] for job in jobs}=={'build','sign'} and all(
              job['run_id']==RUN and job['head_sha']==SIGN_SHA and job['status']=='completed' and
              job['conclusion']=='success' for job in jobs),'source-jobs')


def confirm_source(run, artifact):
    check(run['id']==RUN and run['head_sha']==SIGN_SHA and run['run_attempt']==1 and
          run['head_branch']==BRANCH and run['path']==WF and run['event']=='workflow_dispatch' and
          run['repository']['full_name']==REPO and run['status']=='completed' and run['conclusion']=='success')
    stage('artifact-metadata')
    r=artifact['workflow_run']
    check(artifact['id']==ARTIFACT and artifact['name']=='rimemori-signed-'+str(RUN) and
          artifact['size_in_bytes']==SIZE and artifact['expired'] is False and artifact['digest']=='sha256:'+OUTER_SHA)
    check(r['id']==RUN and r['head_sha']==SIGN_SHA and r['head_branch']==BRANCH)


def get_artifact(headers, dest):
    # GitHub returns a short-lived storage URL. Never forward the GitHub bearer header to storage.
    url=GIT_API+'/actions/artifacts/'+str(ARTIFACT)+'/zip'
    op=build_opener(NoRedirect())
    try:
        response=op.open(Request(url,headers=headers),timeout=30)
    except HTTPError as e:
        if e.code!=302:
            raise Stop('github-read') from None
        location=e.headers.get('Location','')
        e.close()
        parts=urlsplit(location)
        host=parts.hostname or ''
        check(parts.scheme=='https' and not parts.username and not parts.password and
              (host.endswith('.blob.core.windows.net') or host.endswith('.githubusercontent.com') or
               host.endswith('.actions.githubusercontent.com')),'artifact-origin')
        response=op.open(Request(location,method='GET'),timeout=60)
    with response, dest.open('xb') as stream:
        check(response.status==200,'artifact-read')
        received=0
        for chunk in iter(lambda:response.read(1024*1024),b''):
            received+=len(chunk)
            check(received<=SIZE,'artifact-size')
            stream.write(chunk)
    check(received==SIZE and native.sha256(dest)==OUTER_SHA,'artifact-digest')


def fetch():
    guard()
    target=folder()
    target.mkdir(mode=0o700)
    headers={'Authorization':'Bearer '+os.environ['GH_TOKEN'],'Accept':'application/vnd.github+json',
             'User-Agent':'Rimemori-Reviewed-Upload','X-GitHub-Api-Version':'2022-11-28'}
    stage('github-history')
    history=[]
    seen_ids=set()
    total=None
    for page in range(1,11):
        query=urlencode({'branch':BRANCH,'event':'workflow_dispatch','per_page':100,'page':page})
        d=fetch_json(GIT_API+'/actions/workflows/ios-testflight.yml/runs?'+query,headers)
        check(type(d.get('total_count')) is int and d['total_count']>=1 and
              isinstance(d.get('workflow_runs'),list) and d['workflow_runs'],'incomplete-history')
        if total is None:
            total=d['total_count']
        check(total==d['total_count'],'incomplete-history')
        for entry in d['workflow_runs']:
            check(isinstance(entry,dict) and type(entry.get('id')) is int and entry['id'] not in seen_ids and
                  entry.get('head_branch')==BRANCH and entry.get('event')=='workflow_dispatch','incomplete-history')
            seen_ids.add(entry['id'])
            history.append(entry)
        check(len(history)<=total,'incomplete-history')
        if len(history)==total:
            break
    else:
        raise Stop('incomplete-history')
    confirm_history(history,int(os.environ['GITHUB_RUN_ID']))
    stage('known-preflight-stop')
    confirm_previous_preflight_job(fetch_json(GIT_API+'/actions/jobs/'+str(PREFLIGHT_FAILURE_JOB),headers))
    stage('source-run')
    run=fetch_json(GIT_API+'/actions/runs/'+str(RUN),headers)
    source_jobs(fetch_json(GIT_API+'/actions/runs/'+str(RUN)+'/attempts/1/jobs?per_page=100',headers))
    artifact=fetch_json(GIT_API+'/actions/artifacts/'+str(ARTIFACT),headers)
    confirm_source(run,artifact)
    stage('artifact-download')
    get_artifact(headers,target/'signed-artifact.zip')


def verify_and_open():
    guard()
    target=folder()
    outer=target/'signed-artifact.zip'
    stage('artifact-integrity')
    check(outer.stat().st_size==SIZE and native.sha256(outer)==OUTER_SHA,'artifact-digest')
    private=target/'transfer'
    private.mkdir(mode=0o700)
    with zipfile.ZipFile(outer) as z:
        check(sorted(z.namelist())==['ipa.enc','ipa.mac'])
        check(z.getinfo('ipa.enc').file_size<=SIZE and z.getinfo('ipa.mac').file_size==64)
        native.extract_zip(z,private,('ipa.enc','ipa.mac'))
    stage('archive-hmac')
    password,key=native.transfer_keys()
    h=hmac.new(key,json.dumps(['ipa',original_identity()],sort_keys=True).encode(),hashlib.sha256)
    with (private/'ipa.enc').open('rb') as stream:
        for chunk in iter(lambda:stream.read(1024*1024),b''):
            h.update(chunk)
    check(hmac.compare_digest(h.hexdigest(),(private/'ipa.mac').read_text(encoding='ascii')),'hmac')
    stage('decrypt')
    plain=target/'payload.zip'
    try:
        native.crypt('-d',private/'ipa.enc',plain,password)
        with zipfile.ZipFile(plain) as z:
            members={n for n in z.namelist() if not n.endswith('/')}
            check(members=={'payload/Runner.ipa','payload/receipt.json'} and
                  set(z.namelist())<=members|{'payload/'} and
                  z.getinfo('payload/receipt.json').file_size<8192 and z.getinfo('payload/Runner.ipa').file_size<100*1024**2)
            native.extract_zip(z,target,('payload',))
    finally:
        plain.unlink(missing_ok=True)
    stage('receipt')
    receipt=json.loads((target/'payload/receipt.json').read_bytes())
    check(receipt==expected_receipt() and receipt['signed'] is True,'receipt')
    ipa=target/'payload/Runner.ipa'
    check(native.sha256(ipa)==IPA_SHA,'ipa-digest')
    stage('verify-ipa')
    native.work().mkdir(mode=0o700)
    (target/'owns-verifier-directory').touch(exist_ok=False)
    try:
        native.verify_ipa(ipa,CERT_KEYCHAIN_ID)
    finally:
        shutil.rmtree(native.work())
        (target/'owns-verifier-directory').unlink()
    (target/'verified').write_text(IPA_SHA,encoding='ascii')


def asc_command(args, *, cwd, extra_env=None, input_value=None, timeout=500):
    env={k:os.environ[k] for k in ('HOME','TMPDIR','LANG','LC_ALL','DEVELOPER_DIR') if k in os.environ}
    env.update(extra_env or {})
    env['PATH']='/usr/bin:/bin:/usr/sbin:/sbin'
    try:
        result=subprocess.run(args,cwd=cwd,env=env,input=input_value,stdout=subprocess.PIPE,stderr=subprocess.PIPE,
                              timeout=timeout,check=False)
    except subprocess.TimeoutExpired:
        raise Stop('result-unknown' if STAGE=='send-once' else 'timeout') from None
    if result.returncode:
        raise Stop('result-unknown' if STAGE=='send-once' else 'tool-error')
    return result.stdout


def read_only_jwt(key, key_id, issuer, path):
    # Native Node crypto encodes ES256 using fixed-width r/s. No npm packages.
    script="""const fs=require('node:fs'), c=require('node:crypto');
const d=JSON.parse(fs.readFileSync(0,'utf8')), k=c.createPrivateKey(fs.readFileSync(process.argv[1]));
if(k.asymmetricKeyType!=='ec'||k.asymmetricKeyDetails.namedCurve!=='prime256v1')process.exit(1);
const enc=x=>Buffer.from(JSON.stringify(x)).toString('base64url');
const input=enc({alg:'ES256',kid:d.kid,typ:'JWT'})+'.'+enc({iss:d.iss,iat:d.now,exp:d.now+120,
  aud:'appstoreconnect-v1',scope:d.scope});
const sig=c.sign('sha256',Buffer.from(input),{key:k,dsaEncoding:'ieee-p1363'});
if(sig.length!==64)process.exit(1);process.stdout.write(input+'.'+sig.toString('base64url'));"""
    node=Path(shutil.which('node') or '').resolve()
    trusted=(Path('/opt/homebrew'),Path('/usr/local'),Path(os.environ['RUNNER_TOOL_CACHE']).resolve())
    check(node.is_file() and any(node.is_relative_to(base) for base in trusted),'tool-error')
    data={'kid':key_id,'iss':issuer,'now':int(time.time()),'scope':[apple_get_scope(path)]}
    return asc_command([str(node),'-e',script,str(key)],cwd=key.parent,
                       input_value=json.dumps(data).encode(),timeout=15).decode('ascii')


def asc_path(path, params=None):
    return path+('?' + urlencode(params) if params else '')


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


def apple_checks(get, owner_hash):
    stage('apple-app')
    app=get(asc_path('/v1/apps/'+STORE_APP,{'fields[apps]':'bundleId'}))['data']
    check(app['type']=='apps' and app['id']==STORE_APP and app['attributes']['bundleId']==native.BUNDLE,'wrong-app')
    stage('apple-build-uploads')
    uploads=safe_asc_pages(get,asc_path('/v1/apps/'+STORE_APP+'/buildUploads',{
        'filter[cfBundleShortVersionString]':native.VERSION,'filter[cfBundleVersion]':native.BUILD,
        'filter[platform]':'IOS','fields[buildUploads]':'cfBundleVersion','limit':10}))
    check(not uploads,'already-received')
    stage('apple-builds')
    builds=safe_asc_pages(get,asc_path('/v1/builds',{'filter[app]':STORE_APP,'filter[version]':native.BUILD,
        'filter[preReleaseVersion.version]':native.VERSION,'filter[preReleaseVersion.platform]':'IOS',
        'fields[builds]':'version','limit':10}))
    check(not builds,'already-received')
    stage('apple-beta-groups')
    check(not owner_hash or re.fullmatch(r'[a-f0-9]{64}',owner_hash),'owner-identity')
    groups=safe_asc_pages(get,asc_path('/v1/apps/'+STORE_APP+'/betaGroups',{
        'fields[betaGroups]':'isInternalGroup,hasAccessToAllBuilds','limit':200}))
    for group in groups:
        stage('apple-beta-groups')
        check(group['type']=='betaGroups','unexpected-response')
        attrs=group['attributes']
        check(isinstance(attrs.get('isInternalGroup'),bool) and isinstance(attrs.get('hasAccessToAllBuilds'),bool),
              'uncertain-audience')
        if not attrs['hasAccessToAllBuilds']:
            continue
        check(attrs['isInternalGroup'],'external-audience')
        gid=group['id']
        check(re.fullmatch(r'[A-Za-z0-9-]{1,80}',gid),'unexpected-response')
        stage('apple-group-testers')
        testers=safe_asc_pages(get,asc_path('/v1/betaGroups/'+gid+'/relationships/betaTesters',{'limit':200}))
        for t in testers:
            check(t['type']=='betaTesters' and isinstance(t['id'],str) and owner_hash and
                  hmac.compare_digest(hashlib.sha256(t['id'].encode()).hexdigest(),owner_hash),'unapproved-audience')


def send_once():
    guard()
    target=folder()
    ipa=target/'payload/Runner.ipa'
    stage('receipt')
    check((target/'verified').read_text()==IPA_SHA and native.sha256(ipa)==IPA_SHA and
          json.loads((target/'payload/receipt.json').read_bytes())==expected_receipt(),'ipa-digest')
    stage('credential')
    key_id=os.environ['ASC_API_KEY_ID']
    issuer=os.environ['ASC_API_ISSUER_ID']
    check(re.fullmatch('[A-Z0-9]{10}',key_id) and
          re.fullmatch('[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}',issuer),'credential')
    with tempfile.TemporaryDirectory(dir=target) as tmp:
        keydir=Path(tmp)/'private_keys'
        keydir.mkdir(mode=0o700)
        key=keydir/('AuthKey_'+key_id+'.p8')
        native.decode('ASC_API_KEY_P8_BASE64',key)
        def get(path):
            token=read_only_jwt(key,key_id,issuer,path)
            return fetch_json(ASC_API+path,{'Authorization':'Bearer '+token,'Accept':'application/json'})
        apple_checks(get,os.environ.get('APPROVED_OWNER_TESTER_SHA256',''))
        stage('send-once')
        # The external call starts only after this exclusive marker. Never retry a timeout/uncertain response.
        with (target/'upload-attempt').open('x') as attempt:
            attempt.write('started')
        asc_command(['/usr/bin/xcrun','altool','--upload-app','--type','ios','--file',str(ipa),
                     '--apiKey',key_id,'--apiIssuer',issuer],cwd=Path(tmp),
                    extra_env={'API_PRIVATE_KEYS_DIR':str(keydir)},timeout=480)
    with open(os.environ['GITHUB_STEP_SUMMARY'],'a',encoding='utf-8') as summary:
        summary.write('Rimemori 0.15.4 (25) upload command accepted. Processing and internal assignment pending.\n')


def cleanup():
    stage('cleanup')
    target=folder()
    if target.exists():
        if (target/'owns-verifier-directory').is_file() and native.work().exists():
            shutil.rmtree(native.work())
        shutil.rmtree(target)


if __name__=='__main__':
    os.umask(0o077)
    try:
        modes={'fetch':fetch,'verify':verify_and_open,'send-once':send_once,'cleanup':cleanup}
        check(len(sys.argv)==2 and sys.argv[1] in modes)
        modes[sys.argv[1]]()
    except BaseException as exc:
        category=exc.category if isinstance(exc,Stop) else ('result-unknown' if STAGE=='send-once' else 'prerequisite')
        print('Rimemori upload stopped ['+STAGE+'/'+category+']',file=sys.stderr)
        sys.exit(1)
