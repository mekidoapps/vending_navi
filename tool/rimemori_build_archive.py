"""Build the reviewed ordinary app without signing credentials."""
from pathlib import Path
import hashlib,json,os,platform,subprocess,sys,zipfile,stat

SOURCE_SHA='257aeb3a8a50e09d5ae5e8dda28a3a41f7473051b4078711d454c3ede23a0858'
DART_SHA='8010cc0af92429288a37107a847cb338a5a3ca9a0c546d407470a992cbe151c8'
PODS_SHA='c3b9072d7e58e1aaec104447284b7d28b01447d6186590625e7580122721e932'
def require(condition):
    if not condition:raise RuntimeError('Reviewed build input or environment did not match')

def sha(file):return hashlib.sha256(file.read_bytes()).hexdigest()
def extract(source,dest):
    require(sha(source)==SOURCE_SHA)
    require(not dest.exists())
    with zipfile.ZipFile(source) as archive:
        entries=archive.infolist()
        require(len(entries)==256 and len({e.filename.casefold() for e in entries})==256)
        require(sum(e.file_size for e in entries)<64*1024*1024)
        for entry in entries:
            require('\\' not in entry.filename and not entry.filename.startswith('/'))
            require(not any(p in ('.','..') for p in entry.filename.split('/')))
            require(stat.S_IFMT(entry.external_attr>>16) in (0,stat.S_IFREG,stat.S_IFDIR))
            require(dest in (dest/entry.filename).resolve().parents)
        archive.extractall(dest)
    manifest=json.loads((dest/'source-sha256.json').read_bytes())
    require(len(manifest)==255)
    for name,digest in manifest.items():
        path=(dest/name).resolve()
        require(dest in path.parents and path.is_file() and sha(path)==digest)

if __name__=='__main__':
    require(platform.system()=='Darwin')
    source=Path(sys.argv[1]).resolve(strict=True)
    dest=Path(sys.argv[2]).resolve()
    extract(source,dest)
    app=dest/'apps/rimemori_app'
    (dest/'apps/maeitsu/lib').mkdir(exist_ok=True)
    env={**os.environ,'CI':'true','COCOAPODS_DISABLE_STATS':'true','FLUTTER_SUPPRESS_ANALYTICS':'true'}
    require(env.get('DEVELOPER_DIR')=='/Applications/Xcode_26.3.app/Contents/Developer')
    require('Xcode 26.3' in subprocess.check_output(['xcodebuild','-version'],text=True,env=env))
    version=json.loads(subprocess.check_output(['flutter','--version','--machine'],text=True,env=env))
    require(version['frameworkRevision']=='90673a4eef275d1a6692c26ac80d6d746d41a73a')
    require(sha(dest/'pubspec.lock')==DART_SHA)
    subprocess.run(['flutter','pub','get','--enforce-lockfile'],cwd=dest,env=env,check=True)
    subprocess.run(['flutter','build','ipa','--release','--no-codesign','--no-pub',
        '--build-name=0.15.4','--build-number=25','--dart-define-from-file='+str(dest/'ios-defines.json')],cwd=app,env=env,check=True)
    require(sha(dest/'pubspec.lock')==DART_SHA and sha(app/'ios/Podfile.lock')==PODS_SHA)
    archive=app/'build/ios/archive/Runner.xcarchive'
    require((archive/'Products/Applications/Runner.app/Info.plist').is_file())
    print('Reviewed unsigned archive and both dependency locks verified')
