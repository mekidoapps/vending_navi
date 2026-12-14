"""Prepare a reviewed unsigned archive or export it on a separate macOS runner."""

import base64
import datetime
import hashlib
import hmac
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import shlex
import shutil
import signal
import stat
import subprocess
import sys
import zipfile


REPOSITORY = 'mekidoapps/vending_navi'
REF = 'refs/heads/validation/rimemori-ios-signing-20261215'
WORKFLOW = REPOSITORY + '/.github/workflows/ios-testflight.yml@' + REF
XCODE = '/Applications/Xcode_26.3.app/Contents/Developer'
TEAM = 'HBD765T7G9'
BUNDLE = 'com.mekidoapps.rimemori'
APP_ID = TEAM + '.' + BUNDLE
VERSION = '0.15.4'
BUILD = '25'
SOURCE_SHA = '257aeb3a8a50e09d5ae5e8dda28a3a41f7473051b4078711d454c3ede23a0858'
DART_LOCK = '8010cc0af92429288a37107a847cb338a5a3ca9a0c546d407470a992cbe151c8'
POD_LOCK = 'c3b9072d7e58e1aaec104447284b7d28b01447d6186590625e7580122721e932'
PROFILE_NAME = 'Rimemori AppStore 20261215'
PROFILE_UUID = '2437bf35-9680-4deb-bce5-f1b9742e266c'
PROFILE_SHA = 'b98943c9d2b6de033709667abf44e18b729c59e5e85760437872b2e6bd18c1fb'
CERT_SHA = '6083928efbbab68453bc3082be6f7d3f2b71871401cc37c01ace63f6e8250618'
PROFILE_ENV = 'RIMEMORI_IOS_APPSTORE_PROFILE_BASE64'
CERT_ENV = 'IOS_DISTRIBUTION_P12_BASE64'
PASSWORD_ENV = 'IOS_DISTRIBUTION_P12_PASSWORD'
TRANSFER_ENV = 'RIMEMORI_CI_TRANSFER_KEY_BASE64'
GROUPS = 'keychain-access-groups'
ALLOWED_ENTITLEMENTS = {'application-identifier', 'com.apple.developer.team-identifier',
                        GROUPS, 'get-task-allow', 'beta-reports-active'}
APP_REL = Path('Products/Applications/Runner.app')


def require(condition):
    if not condition:
        raise ValueError('Signing prerequisite failed')


def sha256(path):
    digest = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def receipt_identity():
    env = os.environ
    sha = env['EXPECTED_SHA']
    require(re.fullmatch(r'[0-9a-f]{40}', sha))
    require(sha == env.get('GITHUB_SHA') == env.get('GITHUB_WORKFLOW_SHA'))
    require(env.get('GITHUB_REPOSITORY') == REPOSITORY and env.get('GITHUB_REF') == REF)
    require(env.get('GITHUB_WORKFLOW_REF') == WORKFLOW)
    require(env.get('GITHUB_EVENT_NAME') == 'workflow_dispatch')
    require(env.get('BUILD_NUMBER') == BUILD)
    require(env.get('GITHUB_RUN_ATTEMPT') == '1' and re.fullmatch(r'[1-9][0-9]*', env['GITHUB_RUN_ID']))
    return {'workflow': WORKFLOW, 'revision': sha, 'run': env['GITHUB_RUN_ID'], 'attempt': '1',
            'sourceZipSha256': SOURCE_SHA, 'dartLockSha256': DART_LOCK,
            'podfileLockSha256': POD_LOCK, 'bundle': BUNDLE, 'version': VERSION, 'build': BUILD}


def work():
    require(sys.platform == 'darwin' and os.environ.get('GITHUB_ACTIONS') == 'true')
    require(os.environ.get('RUNNER_ENVIRONMENT') == 'github-hosted')
    temp = Path(os.environ['RUNNER_TEMP'])
    require(temp.is_absolute() and temp.is_dir() and temp.resolve() != Path('/'))
    return temp.resolve() / 'rimemori-ios-signing'


def command(args, *, output=False, extra_env=None, timeout=600):
    # Invoke host tools by fixed path, with no inherited GitHub or signing credentials.
    name = args[0]
    require(name in ('security', 'codesign', 'xcodebuild', 'xcrun', 'ditto', 'openssl', 'git'))
    tool = Path('/usr/bin') / name
    if name == 'openssl':
        for prefix in ('/opt/homebrew/opt/openssl@3', '/usr/local/opt/openssl@3'):
            candidate = Path(prefix) / 'bin/openssl'
            if candidate.is_file():
                tool = candidate
                break
    env = {k: os.environ[k] for k in ('HOME', 'TMPDIR', 'LANG', 'LC_ALL', 'DEVELOPER_DIR') if k in os.environ}
    env['PATH'] = '/usr/bin:/bin:/usr/sbin:/sbin'
    env.update(extra_env or {})
    proc = subprocess.run([str(tool), *args[1:]], cwd=work().parent, env=env, timeout=timeout,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    require(proc.returncode == 0)
    return proc.stdout if output else None


def guard():
    receipt_identity()
    work()
    repo = Path(os.environ['GITHUB_WORKSPACE']).resolve()
    helper = Path(__file__).resolve()
    require(helper == repo / 'tool/rimemori_ios_sign.py')
    head = os.environ['EXPECTED_SHA']
    require(command(['git', '-C', str(repo), 'rev-parse', 'HEAD'], output=True).decode().strip() == head)
    reviewed = command(['git', '-C', str(repo), 'show', head + ':tool/rimemori_ios_sign.py'], output=True)
    require(hashlib.sha256(reviewed).hexdigest() == sha256(helper))
    require(os.environ.get('DEVELOPER_DIR') == XCODE and Path(XCODE).is_dir())
    require(command(['xcodebuild', '-version'], output=True).splitlines()[0] == b'Xcode 26.3')
    require(int(command(['xcrun', '--sdk', 'iphoneos', '--show-sdk-version'], output=True).split(b'.')[0]) >= 26)


def read_plist(path):
    with Path(path).open('rb') as stream:
        return plistlib.load(stream)


def check_app(app):
    info = read_plist(app / 'Info.plist')
    expected = {'CFBundleIdentifier': BUNDLE, 'CFBundleDisplayName': 'りめもり',
                'CFBundleName': 'rimemori_app', 'CFBundleExecutable': 'Runner', 'CFBundlePackageType': 'APPL',
                'CFBundleShortVersionString': VERSION, 'CFBundleVersion': BUILD, 'DTPlatformName': 'iphoneos'}
    require(all(info.get(key) == value for key, value in expected.items()))
    family = info.get('UIDeviceFamily')
    require(isinstance(family, list) and all(type(i) is int for i in family) and sorted(family) == [1, 2])
    require((app / 'Runner').is_file() and (app / 'Frameworks/App.framework/App').is_file())
    require(not any(entry.is_dir() and entry.suffix.lower() in ('.app', '.appex', '.xpc')
                    for entry in app.rglob('*')))


def check_archive(archive):
    metadata = read_plist(archive / 'Info.plist')
    props = metadata['ApplicationProperties']
    require(props.get('ApplicationPath') == 'Applications/Runner.app')
    require(props.get('CFBundleIdentifier') == BUNDLE)
    require(props.get('CFBundleShortVersionString') == VERSION and props.get('CFBundleVersion') == BUILD)
    require(list((archive / 'Products/Applications').iterdir()) == [archive / APP_REL])
    require(not (archive / APP_REL / 'embedded.mobileprovision').exists())
    check_app(archive / APP_REL)


def prepare_archive(source, source_zip):
    guard()
    # Called after compilation, on the build runner. This step needs no secrets.
    require(not any(os.environ.get(k) for k in (CERT_ENV, PASSWORD_ENV, PROFILE_ENV, TRANSFER_ENV)))
    source = Path(source)
    source_zip = Path(source_zip)
    require(source.is_absolute() and source_zip.is_absolute() and sha256(source_zip) == SOURCE_SHA)
    app = source / 'apps/rimemori_app'
    require(sha256(source / 'pubspec.lock') == DART_LOCK and sha256(app / 'ios/Podfile.lock') == POD_LOCK)
    archive = app / 'build/ios/archive/Runner.xcarchive'
    require(archive.is_dir() and not archive.is_symlink())
    require(not any(entry.is_symlink() for entry in archive.rglob('*')))
    check_archive(archive)
    target = work()
    require(not target.exists())
    payload = target / 'payload'
    payload.mkdir(mode=0o700, parents=True)
    shutil.move(str(archive), str(payload / 'Runner.xcarchive'))
    (payload / 'receipt.json').write_text(json.dumps(receipt_identity()), encoding='utf-8')


def transfer_keys():
    raw = base64.b64decode(os.environ[TRANSFER_ENV], validate=True)
    require(len(raw) == 32)
    return (hmac.digest(raw, b'rimemori-native-encryption-v1', 'sha256').hex(),
            hmac.digest(raw, b'rimemori-native-authentication-v1', 'sha256'))


def mac_file(path, mac_key, kind):
    require(kind in ('archive', 'ipa'))
    context = json.dumps([kind, receipt_identity()], sort_keys=True).encode()
    digest = hmac.new(mac_key, context, hashlib.sha256)
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def crypt(direction, src, dest, password):
    command(['openssl', 'enc', direction, '-aes-256-cbc', '-pbkdf2', '-iter', '200000', '-salt',
             '-in', str(src), '-out', str(dest), '-pass', 'env:RIMEMORI_NATIVE_PASSWORD'],
            extra_env={'RIMEMORI_NATIVE_PASSWORD': password})


def seal(kind):
    target = work()
    payload = target / 'payload'
    require(payload.is_dir())
    if kind == 'ipa':
        require(not any((target / name).exists() for name in
                        ('keychains.json', 'signing.keychain-db', 'certificate.p12', 'installed-profile.txt')))
        require(sha256(payload / 'Runner.ipa') == json.loads((payload / 'receipt.json').read_text())['ipaSha256'])
    plain = target / 'transfer.zip'
    directory = target / 'transfer'
    directory.mkdir(mode=0o700, exist_ok=True)
    encrypted = directory / (kind + '.enc')
    tag = directory / (kind + '.mac')
    require(not any(x.exists() for x in (plain, encrypted, tag)))
    try:
        command(['ditto', '-c', '-k', '--norsrc', '--keepParent', str(payload), str(plain)])
        password, mac_key = transfer_keys()
        crypt('-e', plain, encrypted, password)
        tag.write_text(mac_file(encrypted, mac_key, kind), encoding='ascii')
    finally:
        plain.unlink(missing_ok=True)
    shutil.rmtree(payload)


def extract_zip(archive, destination, roots):
    # Validate the whole directory before writing any files on the sign runner.
    total = 0
    seen = set()
    members = archive.infolist()
    require(0 < len(members) <= 100000)
    for member in members:
        name = member.filename
        parts = name.rstrip('/').split('/')
        require(parts[0] in roots and not any(p in ('', '.', '..') for p in parts))
        require('\\' not in name and ':' not in name and all(ord(c) >= 32 for c in name))
        key = '/'.join(parts).casefold()
        require(key not in seen)
        seen.add(key)
        total += member.file_size
        require(total < 4 * 1024 ** 3)
        mode = member.external_attr >> 16
        require(stat.S_IFMT(mode) in (0, stat.S_IFDIR if member.is_dir() else stat.S_IFREG))
    destination = Path(destination).resolve()
    for member in members:
        path = destination / member.filename
        require(path.resolve().is_relative_to(destination))
        if member.is_dir():
            path.mkdir(mode=0o700, parents=True, exist_ok=True)
        else:
            path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            with archive.open(member) as src, path.open('xb') as out:
                shutil.copyfileobj(src, out)
            # Keep the bundle's data/executable modes. The enclosing workspace is private.
            path.chmod((member.external_attr >> 16) & 0o777 or 0o600)


def open_archive():
    target = work()
    directory = target / 'transfer'
    encrypted = directory / 'archive.enc'
    password, mac_key = transfer_keys()
    require(hmac.compare_digest((directory / 'archive.mac').read_text(encoding='ascii'),
                                mac_file(encrypted, mac_key, 'archive')))
    plain = target / 'transfer.zip'
    payload = target / 'payload'
    require(not payload.exists() and not plain.exists())
    try:
        crypt('-d', encrypted, plain, password)
        with zipfile.ZipFile(plain) as archive:
            extract_zip(archive, target, ('payload',))
        require({p.name for p in payload.iterdir()} == {'receipt.json', 'Runner.xcarchive'})
        require(json.loads((payload / 'receipt.json').read_text()) == receipt_identity())
        check_archive(payload / 'Runner.xcarchive')
    finally:
        plain.unlink(missing_ok=True)


def validate_profile(profile, now):
    require(profile.get('Name') == PROFILE_NAME and profile.get('UUID', '').lower() == PROFILE_UUID)
    require(profile.get('TeamIdentifier') == [TEAM] and profile.get('ApplicationIdentifierPrefix') == [TEAM])
    require(profile['CreationDate'] <= now and profile['ExpirationDate'] > now + datetime.timedelta(hours=2))
    require('ProvisionedDevices' not in profile and not profile.get('ProvisionsAllDevices'))
    ent = profile['Entitlements']
    require(set(ent) == ALLOWED_ENTITLEMENTS)
    require(ent['application-identifier'] == APP_ID and ent['com.apple.developer.team-identifier'] == TEAM)
    require(ent['get-task-allow'] is False and ent['beta-reports-active'] is True)
    require(ent[GROUPS] == [TEAM + '.*', 'com.apple.token'])
    require([hashlib.sha256(c).hexdigest() for c in profile['DeveloperCertificates']] == [CERT_SHA])


def validate_entitlements(ent):
    require(isinstance(ent, dict) and set(ent) <= ALLOWED_ENTITLEMENTS)
    require(ent.get('application-identifier') == APP_ID and ent.get('com.apple.developer.team-identifier') == TEAM)
    require(ent.get('get-task-allow', False) is False and ent.get('beta-reports-active', True) is True)
    groups = ent.get(GROUPS, [])
    require(isinstance(groups, list) and len(groups) == len(set(groups)))
    require(set(groups) <= {APP_ID, 'com.apple.token'})


def checked_profile(path):
    require(sha256(path) == PROFILE_SHA)
    profile = plistlib.loads(command(['security', 'cms', '-D', '-i', str(path)], output=True))
    validate_profile(profile, datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None))
    return profile


def distribution_identity(profile, identities):
    # Keychain and ExportOptions use SHA-1 identity names. Authorization pins DER SHA-256.
    cert, = profile['DeveloperCertificates']
    require(hashlib.sha256(cert).hexdigest() == CERT_SHA)
    fingerprints = re.findall(r'\b([0-9A-F]{40}) "Apple Distribution:[^"\n]+\(' + TEAM + r'\)"', identities)
    require(fingerprints == [hashlib.sha1(cert).hexdigest().upper()])
    return fingerprints[0]


def profile_directories():
    return (Path.home() / 'Library/MobileDevice/Provisioning Profiles',
            Path.home() / 'Library/Developer/Xcode/UserData/Provisioning Profiles')


def install_profile(profile_path, marker):
    owned = []
    for index, directory in enumerate(profile_directories()):
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / (PROFILE_UUID + '.mobileprovision')
        with path.open('xb') as out:
            identity = os.fstat(out.fileno())
            owned.append([index, identity.st_dev, identity.st_ino])
            pending = marker.with_suffix('.pending')
            try:
                pending.write_text(json.dumps(owned))
                pending.replace(marker)
            except BaseException:
                path.unlink(missing_ok=True)
                raise
            out.write(profile_path.read_bytes())


def decode(name, path):
    with path.open('xb') as stream:
        stream.write(base64.b64decode(''.join(os.environ[name].split()), validate=True))
    path.chmod(0o600)
    require(path.stat().st_size > 0)


def cleanup_signing():
    target = work()
    old = target / 'keychains.json'
    keychain = target / 'signing.keychain-db'
    marker = target / 'installed-profile.txt'
    failures = []
    def attempt(action):
        try:
            action()
        except Exception:
            failures.append(True)
    if old.exists():
        attempt(lambda: command(['security', 'list-keychains', '-d', 'user', '-s', *json.loads(old.read_text())]))
    if keychain.exists():
        attempt(lambda: command(['security', 'delete-keychain', str(keychain)]))
    def remove_owned_profile(index, device, inode):
        require(index in (0, 1))
        path = profile_directories()[index] / (PROFILE_UUID + '.mobileprovision')
        if path.exists():
            current = path.lstat()
            require((current.st_dev, current.st_ino) == (device, inode))
            path.unlink()
    def remove_owned_profiles():
        for identity in json.loads(marker.read_text()):
            attempt(lambda: remove_owned_profile(*identity))
    if marker.exists():
        attempt(remove_owned_profiles)
    for name in ('certificate.p12', 'profile.mobileprovision', 'ExportOptions.plist', 'installed-profile.pending'):
        attempt(lambda: (target / name).unlink(missing_ok=True))
    require(not failures)
    old.unlink(missing_ok=True)
    marker.unlink(missing_ok=True)


def verify_ipa(ipa, fingerprint):
    target = work()
    extracted = target / 'verified-ipa'
    require(not extracted.exists())
    extracted.mkdir(mode=0o700)
    prefix = target / 'signer-cert'
    try:
        with zipfile.ZipFile(ipa) as archive:
            extract_zip(archive, extracted, ('Payload', 'SwiftSupport', 'Symbols', 'BCSymbolMaps'))
        app = extracted / 'Payload/Runner.app'
        require(list((extracted / 'Payload').iterdir()) == [app])
        check_app(app)
        command(['codesign', '--verify', '--deep', '--strict', str(app)])
        profile = checked_profile(app / 'embedded.mobileprovision')
        ent = plistlib.loads(command(['codesign', '-d', '--entitlements', '-', '--xml', str(app)], output=True))
        validate_entitlements(ent)
        command(['codesign', '-d', '--extract-certificates=' + str(prefix), str(app)])
        der = Path(str(prefix) + '0').read_bytes()
        require(hashlib.sha256(der).hexdigest() == CERT_SHA)
        require(hashlib.sha1(der).hexdigest().upper() == fingerprint and der in profile['DeveloperCertificates'])
    finally:
        for cert in target.glob('signer-cert*'):
            cert.unlink()
        shutil.rmtree(extracted)


def sign():
    guard()
    target = work()
    payload = target / 'payload'
    archive = payload / 'Runner.xcarchive'
    require(json.loads((payload / 'receipt.json').read_text()) == receipt_identity())
    check_archive(archive)
    profile_path = target / 'profile.mobileprovision'
    cert_path = target / 'certificate.p12'
    keychain = target / 'signing.keychain-db'
    old_file = target / 'keychains.json'
    marker = target / 'installed-profile.txt'
    export_options = target / 'ExportOptions.plist'
    require(not any(p.exists() for p in (profile_path, cert_path, keychain, old_file, marker, export_options,
                                        target / 'export', payload / 'Runner.ipa', target / 'sign-receipt.json')))
    verified = False
    try:
        decode(PROFILE_ENV, profile_path)
        profile = checked_profile(profile_path)
        require(all(not (directory / (PROFILE_UUID + '.mobileprovision')).exists() for directory in profile_directories()))
        decode(CERT_ENV, cert_path)
        old = shlex.split(command(['security', 'list-keychains', '-d', 'user'], output=True).decode())
        old_file.write_text(json.dumps(old))
        password = secrets.token_urlsafe(32)
        command(['security', 'create-keychain', '-p', password, str(keychain)])
        command(['security', 'set-keychain-settings', '-lut', '900', str(keychain)])
        command(['security', 'unlock-keychain', '-p', password, str(keychain)])
        command(['security', 'import', str(cert_path), '-P', os.environ[PASSWORD_ENV],
                 '-k', str(keychain), '-T', '/usr/bin/codesign'])
        cert_path.unlink()
        command(['security', 'set-key-partition-list', '-S', 'apple-tool:,apple:', '-s', '-k', password, str(keychain)])
        command(['security', 'list-keychains', '-d', 'user', '-s', str(keychain), *old])
        identities = command(['security', 'find-identity', '-v', '-p', 'codesigning', str(keychain)], output=True).decode()
        fingerprint = distribution_identity(profile, identities)
        install_profile(profile_path, marker)
        options = {'method': 'app-store-connect', 'destination': 'export', 'teamID': TEAM,
                   'signingStyle': 'manual', 'signingCertificate': fingerprint,
                   'provisioningProfiles': {BUNDLE: PROFILE_NAME},
                   'manageAppVersionAndBuildNumber': False, 'uploadSymbols': False}
        with export_options.open('xb') as stream:
            plistlib.dump(options, stream)
        command(['xcodebuild', '-exportArchive', '-archivePath', str(archive),
                 '-exportPath', str(target / 'export'), '-exportOptionsPlist', str(export_options)])
        ipas = list((target / 'export').glob('*.ipa'))
        require(len(ipas) == 1)
        verify_ipa(ipas[0], fingerprint)
        receipt = {**receipt_identity(), 'ipaSha256': sha256(ipas[0]), 'profileSha256': PROFILE_SHA,
                   'certificateSha256': CERT_SHA, 'profileUUID': PROFILE_UUID, 'signed': True}
        verified = True
    finally:
        try:
            cleanup_signing()
        except BaseException:
            verified = False
            raise
        finally:
            if not verified and (target / 'export').exists():
                shutil.rmtree(target / 'export')
    shutil.rmtree(archive)
    shutil.move(str(ipas[0]), str(payload / 'Runner.ipa'))
    (payload / 'receipt.json').write_text(json.dumps(receipt), encoding='utf-8')
    (target / 'sign-receipt.json').write_text(json.dumps(receipt), encoding='utf-8')


def cleanup():
    target = work()
    if target.exists():
        cleanup_signing()
        shutil.rmtree(target)


def main(argv):
    os.umask(0o077)
    for number in (signal.SIGINT, signal.SIGTERM):
        signal.signal(number, lambda *_: sys.exit(1))
    if len(argv) == 3 and argv[0] == 'prepare-archive':
        prepare_archive(*argv[1:])
        return
    require(len(argv) == 1)
    commands = {'guard-sign': guard, 'seal-archive': lambda: seal('archive'), 'open-archive': open_archive,
                'sign': sign, 'seal-ipa': lambda: seal('ipa'), 'cleanup': cleanup}
    require(argv[0] in commands)
    if argv[0] not in ('cleanup', 'guard-sign', 'sign'):
        guard()
    commands[argv[0]]()


if __name__ == '__main__':
    try:
        main(sys.argv[1:])
    except BaseException:
        # Dumps of raw platform-tool output or command lines can expose credentials.
        print('Rimemori signing step failed or was interrupted. Raw output withheld.', file=sys.stderr)
        sys.exit(1)
