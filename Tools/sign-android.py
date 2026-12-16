#!/usr/bin/env python3
"""Sign an already aligned Android APK locally; never upload the owner keystore."""
import argparse,hashlib,pathlib,subprocess,os
p=argparse.ArgumentParser()
p.add_argument('--java',required=True)
p.add_argument('--signer',required=True)
p.add_argument('--keystore',required=True)
p.add_argument('--password-file',required=True)
p.add_argument('--input',required=True)
p.add_argument('--output',required=True)
a=p.parse_args()
out=pathlib.Path(a.output);out.parent.mkdir(parents=True,exist_ok=True)
environment=os.environ.copy()
environment['ARMONIX_APK_KEY_PASSWORD']=pathlib.Path(a.password_file).read_text().strip()
subprocess.run([a.java,'-jar',a.signer,'sign','--ks',a.keystore,'--ks-type','PKCS12','--ks-key-alias','armonix','--ks-pass','file:'+str(pathlib.Path(a.password_file).resolve()),'--key-pass','env:ARMONIX_APK_KEY_PASSWORD','--out',str(out),a.input],check=True,env=environment)
subprocess.run([a.java,'-jar',a.signer,'verify','--verbose','--print-certs',str(out)],check=True)
(out.parent/'SHA256SUMS.txt').write_text(hashlib.sha256(out.read_bytes()).hexdigest()+'  '+out.name+'\n')
print('Signed and verified:',out)
