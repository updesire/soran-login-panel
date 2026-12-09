import os,pathlib,tempfile,subprocess,tarfile,sys
script=pathlib.Path(__file__).resolve().parents[1]/'scripts/deploy-remote.sh'
with tempfile.TemporaryDirectory(prefix='tw-cicd-test-') as name:
 root=pathlib.Path(name);wp=root/'site';state=root/'private';target=wp/'wp-content/themes/tehranwallet-theme';target.mkdir(parents=True);(state/'incoming').mkdir(parents=True)
 (wp/'wp-config.php').write_text('<?php');(wp/'wp-load.php').write_text('<?php');(target/'functions.php').write_text('<?php // old');(target/'obsolete.css').write_text('old');(target/'.env').write_text('preserve-me')
 bindir=root/'bin';bindir.mkdir()
 (bindir/'flock').write_text('#!/bin/sh\nexit 0\n')
 (bindir/'realpath').write_text('#!'+sys.executable+'\nimport pathlib,sys\nprint(pathlib.Path(sys.argv[-1]).resolve(strict=True))\n')
 (bindir/'curl').write_text('#!/bin/sh\n[ "${TW_TEST_FAIL_HEALTH:-0}" != 1 ]\n')
 for f in bindir.iterdir():f.chmod(0o755)
 env=dict(os.environ,PATH=str(bindir)+':'+os.environ['PATH'])
 def deploy(label,fail=False):
  incoming=state/'incoming'/label;incoming.mkdir();source=root/(label+'.php');source.write_text('<?php // '+label)
  with tarfile.open(incoming/'package.tgz','w:gz') as archive:archive.add(source,arcname='functions.php')
  args=['bash',str(script),str(wp),str(state),'themes','tehranwallet-theme','functions.php','a'*40,str(incoming),'https://example.test/']
  result=subprocess.run(args,env=dict(env,TW_TEST_FAIL_HEALTH='1' if fail else '0'),text=True,capture_output=True)
  return result
 r=deploy('success');assert r.returncode==0,r.stderr
 assert (target/'functions.php').read_text()=='<?php // success'
 assert not (target/'obsolete.css').exists()
 assert (target/'.env').read_text()=='preserve-me'
 assert any((state/'backups/tehranwallet-theme').rglob('obsolete.css'))
 r=deploy('failure',True);assert r.returncode!=0,'Health failure should fail deployment'
 assert (target/'functions.php').read_text()=='<?php // success','Rollback must restore previous code'
 assert (target/'.env').read_text()=='preserve-me'
 r=subprocess.run(['bash',str(script),str(wp),str(state),'themes','wrong-slug','functions.php','a'*40,str(state/'incoming'),'https://example.test/'],env=env,capture_output=True)
 assert r.returncode!=0,'Unknown component must be rejected'
 print('PASS: deployment, stale-file cleanup, backup, .env preservation, health-failure rollback, invalid-target refusal.')
 print('Local simulation uses mocked HTTP, Linux realpath and flock; real SSH/server locking still require server setup.')
