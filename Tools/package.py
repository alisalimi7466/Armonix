#!/usr/bin/env python3
"""Package a built macOS app with an ad-hoc integrity signature; not notarization."""
import argparse, hashlib, pathlib, shutil, subprocess
parser=argparse.ArgumentParser()
parser.add_argument('built_app',type=pathlib.Path)
parser.add_argument('destination',type=pathlib.Path)
args=parser.parse_args()
args.destination.mkdir(parents=True,exist_ok=True)
app=args.destination/'Armonix.app'
if app.exists():
    raise SystemExit('Destination already exists. Choose an empty output folder.')
shutil.copytree(args.built_app,app,copy_function=shutil.copyfile)
core=app/'Contents/MacOS/Core/xray';core.chmod(0o755)
(app/'Contents/MacOS/Armonix').chmod(0o755)
helper=app/'Contents/MacOS/Core/armonix-tun-helper'
if helper.exists(): helper.chmod(0o755)
targets=[(core,'local.personal.V2RayPersonal.xray')]
if helper.exists(): targets.append((helper,'local.personal.V2RayPersonal.tun-helper'))
targets.append((app,'local.personal.V2RayPersonal'))
for target,identifier in targets:
    subprocess.run(['codesign','--force','--sign','-','--options','runtime','--identifier',identifier,str(target)],check=True)
subprocess.run(['codesign','--verify','--deep','--strict','--verbose=2',str(app)],check=True)
archive=args.destination/'Armonix-macOS-AppleSilicon.zip'
subprocess.run(['ditto','-c','-k','--sequesterRsrc','--keepParent',str(app),str(archive)],check=True)
(args.destination/'SHA256SUMS.txt').write_text(hashlib.sha256(archive.read_bytes()).hexdigest()+'  '+archive.name+'\n')
print('Packaged',archive)
