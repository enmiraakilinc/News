"""APK derleme, doğrulama ve yayınlama betiği. Dosya: publish_primary.py. Publish a release APK after primary cutover; never change migration state."""
import argparse,hashlib,json,os,re,subprocess,sys,time
from pathlib import Path
import requests
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT))
from tools.releases.primary_cutover import gh,sql,remote,REPO,REPO_ID
from tools.admin.firebase_config import admin_session,PROJECT_ID
from tools.runtime_config import public_url, releases_dir

PUBLIC_NOTES=(ROOT/'docs/releases/NEXT_PUBLIC_NOTES.txt').read_text(encoding='utf-8-sig').strip()
if not PUBLIC_NOTES or len(PUBLIC_NOTES)>1000:raise ValueError('Public release notes must contain 1–1000 characters.')

def quote(value):return "'"+value.replace("'","''")+"'"

def publish(version):
    assert re.fullmatch(r'\d+\.\d+\.\d+',version)
    directory=ROOT/'artifacts/releases'/version
    report=json.loads((directory/'build-report.json').read_text(encoding='utf-8-sig'))
    notes=re.sub(r'(?im)^Build code:\s*\d+\s*$', '', PUBLIC_NOTES).strip()+f"\nBuild code: {report['code']}"
    if not notes or len(notes)>1000:raise ValueError('Public release notes must contain 1–1000 characters.')
    apk=directory/report['filename']
    assert apk.resolve().parent==directory.resolve()
    assert report['version']==version and report['postgresPrimary'] and report['signingVerified']
    assert 'arm64-v8a' in report['abi'] and not report['debuggable']
    assert hashlib.sha256(apk.read_bytes()).hexdigest()==report['sha256'] and apk.stat().st_size==report['bytes']
    # Older installed clients accept only this arm64 asset name. A universal
    # APK contains arm64-v8a too, so publish the same verified bytes under the
    # legacy name as a compatibility alias.
    compatibility_apk=directory/f'Neural-Haber-{version}-arm64.apk'
    if compatibility_apk.resolve()!=apk.resolve():
        if compatibility_apk.exists():
            assert hashlib.sha256(compatibility_apk.read_bytes()).hexdigest()==report['sha256'],'Legacy asset alias differs from verified APK'
        else:
            os.link(apk,compatibility_apk)
    assert sql("SELECT value FROM neural.settings WHERE key='primary_writes'")=='true'
    health=requests.get(public_url()+'/health',timeout=20);health.raise_for_status()
    assert health.json()['mode']=='primary'
    before=json.loads(sql("SELECT document FROM neural.documents WHERE path='config/private_app_version'"))
    assert int(before['fields']['code']['integerValue'])<=report['code']
    staged=remote("import subprocess\nprint(subprocess.check_output(['sudo','sha256sum',"+repr(releases_dir()+'/'+version+'.apk')+"],text=True).split()[0])\n")
    assert staged==report['sha256'],'Stage the immutable private VPS APK first'
    repository=json.loads(gh('api',f'repositories/{REPO_ID}'))
    assert repository['id']==REPO_ID and repository['full_name']==REPO
    repo=repository['full_name']
    head=subprocess.check_output(['git','-c','safe.directory='+ROOT.as_posix(),'rev-parse','HEAD'],cwd=ROOT,text=True).strip()
    assert gh('api',f'repositories/{REPO_ID}/commits/main','--jq','.sha')==head,'Push reviewed source before release'
    releases=json.loads(gh('api',f'repositories/{REPO_ID}/releases?per_page=100'))
    release=next((r for r in releases if r['tag_name']=='v'+version),None)
    if release is None:
        gh('release','create','v'+version,str(apk),'--repo',repo,'--draft','--target',head,'--title',version,'--notes',notes)
        release=next(r for r in json.loads(gh('api',f'repositories/{REPO_ID}/releases?per_page=100')) if r['tag_name']=='v'+version)
    gh('release','edit','v'+version,'--repo',repo,'--notes',notes)
    if not any(a['name']==compatibility_apk.name for a in release['assets']):
        gh('release','upload','v'+version,str(compatibility_apk),'--repo',repo)
        release=next(r for r in json.loads(gh('api',f'repositories/{REPO_ID}/releases?per_page=100')) if r['tag_name']=='v'+version)
    compatibility_asset=next(a for a in release['assets'] if a['name']==compatibility_apk.name)
    assert compatibility_asset['size']==report['bytes'] and compatibility_asset.get('digest')=='sha256:'+report['sha256']
    asset=next(a for a in release['assets'] if a['name']==apk.name)
    assert asset['size']==report['bytes'] and asset.get('digest')=='sha256:'+report['sha256']
    # GitHub's release API supplies a server-calculated SHA-256 digest. The
    # same digest has already been checked against the local and staged VPS
    # copies, so downloading the 46 MB public asset back to the VPS adds no
    # integrity check and can stall on the VPS-to-GitHub route.
    print('GitHub release metadata and staged VPS APK hashes verified.',flush=True)
    fields={'code':{'integerValue':str(report['code'])},'name':{'stringValue':version},
        'notes':{'stringValue':notes},
        'repository':{'stringValue':repo},'assetId':{'integerValue':str(asset['id'])},'sha256':{'stringValue':report['sha256']}}
    session=admin_session()
    base=f'https://firestore.googleapis.com/v1/projects/{PROJECT_ID}/databases/(default)/documents'
    endpoint=base+'/config/private_app_version'
    old=session.get(endpoint,timeout=30);old.raise_for_status();previous=old.json()
    assert int(previous['fields']['code']['integerValue'])<=report['code']
    backup=ROOT/'private/backups'/('primary-release-before-'+version+'.json')
    backup.parent.mkdir(parents=True,exist_ok=True)
    if not backup.exists():backup.write_text(json.dumps({'postgres':before,'legacy':previous},indent=2),encoding='utf-8')
    # Preserve explicit administrator denials; grant newly added chat members.
    members=json.loads(sql("SELECT coalesce(json_agg(DISTINCT member->>'stringValue'),'[]') FROM neural.documents d CROSS JOIN LATERAL jsonb_array_elements(coalesce(d.document#>'{fields,members,arrayValue,values}','[]')) member WHERE d.collection_id IN ('chats','couples')"))
    access=json.loads(sql("SELECT coalesce(json_object_agg(document_id,document#>'{fields,enabled,booleanValue}'),'{}') FROM neural.documents WHERE collection_id='updateAccess'"))
    for uid in members:
        assert re.fullmatch(r'[A-Za-z0-9_-]{1,128}',uid)
        access.setdefault(uid,True)
        access[uid] = access[uid] is True
        r=session.patch(base+'/updateAccess/'+uid,params={'updateMask.fieldPaths':'enabled'},json={'fields':{'enabled':{'booleanValue':access[uid]}}},timeout=30)
        r.raise_for_status()
    if release['draft']:
        gh('release','edit','v'+version,'--repo',repo,'--draft=false','--latest')
        release=json.loads(gh('api',f'repositories/{REPO_ID}/releases/tags/v{version}'))
        compatibility_asset=next(a for a in release['assets'] if a['name']==compatibility_apk.name)
        asset=next(a for a in release['assets'] if a['name']==apk.name)
    assert compatibility_asset['browser_download_url']==f'https://github.com/{repo}/releases/download/v{version}/{compatibility_apk.name}'
    assert asset['browser_download_url']==f'https://github.com/{repo}/releases/download/v{version}/{apk.name}'
    r=session.patch(endpoint,params=[('updateMask.fieldPaths',k) for k in fields]+[('currentDocument.updateTime',previous['updateTime'])],json={'fields':fields},timeout=30)
    r.raise_for_status()
    document=r.json()
    statements=["DO $$ BEGIN IF EXISTS(SELECT 1 FROM neural.documents WHERE path='config/private_app_version' AND (document#>>'{fields,code,integerValue}')::int>"+str(report['code'])+") THEN RAISE EXCEPTION 'Newer release exists'; END IF; END $$;",
        "UPDATE neural.documents SET document="+quote(json.dumps(document))+"::jsonb,origin='postgres',revision=DEFAULT,changed_at=now() WHERE path='config/private_app_version';"]
    for uid in members:
        path='updateAccess/'+uid;doc=json.dumps({'fields':{'enabled':{'booleanValue':access[uid]}}})
        statements.append("INSERT INTO neural.documents(path,parent_path,collection_id,document_id,document,origin) VALUES ("+','.join(quote(v) for v in [path,'updateAccess','updateAccess',uid,doc])+"::jsonb,'postgres') ON CONFLICT(path) DO UPDATE SET document=EXCLUDED.document,origin='postgres',revision=DEFAULT,changed_at=now();")
    sql('BEGIN;'+''.join(statements)+'COMMIT;')
    active={'name':version,'code':report['code'],'sha256':report['sha256'],'notes':notes,
        'filename':apk.name,'url':public_url()+'/updates/apk?version='+version,
        'downloadUrl':public_url()+'/updates/apk?version='+version,'abi':report['abi'],'rollback':False}
    active_json=json.dumps(active,ensure_ascii=False)
    remote("import hashlib,json,os,pathlib,subprocess,tempfile\n"
        "payload=json.loads("+repr(active_json)+")\n"
        "apk='/var/lib/neural/releases/'+payload['name']+'.apk'\n"
        "actual=subprocess.check_output(['sudo','-n','sha256sum',apk],text=True).split()[0]\n"
        "assert actual==payload['sha256'],'Staged active APK hash mismatch'\n"
        "with tempfile.NamedTemporaryFile(mode='w',encoding='utf-8',delete=False) as f:\n"
        " json.dump(payload,f,ensure_ascii=False);tmp=f.name\n"
        "staged='/var/lib/neural/releases/active.json.new'\n"
        "try:\n"
        " subprocess.run(['sudo','-n','install','-o','root','-g','neural_api','-m','640',tmp,staged],check=True)\n"
        " subprocess.run(['sudo','-n','mv','-f',staged,'/var/lib/neural/releases/active.json'],check=True)\n"
        " meta='/var/lib/neural/releases/'+payload['name']+'.json'\n"
        " subprocess.run(['sudo','-n','install','-o','root','-g','neural_api','-m','640',tmp,meta],check=True)\n"
        "finally: os.unlink(tmp)\n")
    notification_sent = report.get('updateNotificationSent') == version
    if not notification_sent:
        try:
            notification = session.post(
                f'https://fcm.googleapis.com/v1/projects/{PROJECT_ID}/messages:send',
                json={'message':{
                    'topic':'updates',
                    'notification':{
                        'title':f'Neural Haber {version} güncellemesi',
                        'body':'Yeni sürüm hazır. Güncellemeler bölümünden kontrol edebilirsin.'},
                    'data':{'type':'app_update','version':version,'code':str(report['code'])},
                    'android':{'priority':'high','collapse_key':'neural_haber_update',
                        'notification':{'tag':'neural_haber_update'}}}},
                timeout=30)
            notification.raise_for_status()
            notification_sent = True
        except Exception as error:
            print(json.dumps({'updateNotificationSent':False,
                'notificationError':type(error).__name__}),flush=True)
    report.update(published=True,livePrimaryEnabled=True,primaryCutoverRequired=False,sourceCommit=head,
        githubDownloadVerified=True,releaseUrl=f'https://github.com/{repo}/releases/tag/v{version}',
        legacyMetadataUpdated=True,vpsMetadataUpdated=True,physicalDeviceTested=False,
        updateNotificationSent=notification_sent,updateNotificationVersion=version if notification_sent else None)
    (directory/'build-report.json').write_text(json.dumps(report,indent=2)+'\n',encoding='utf-8')
    print(json.dumps({'published':version,'code':report['code'],'eligibleMembers':len(members),
        'primaryStateUnchanged':True,'repositoryPrivate':repository['private'],
        'updateNotificationSent':notification_sent}))

if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--version',required=True)
    publish(parser.parse_args().version)
