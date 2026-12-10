"""Developer check: local fixtures only. Not required to run the Windows app."""
import argparse, importlib.util, pathlib, shutil, subprocess, threading
from http.server import ThreadingHTTPServer
root=pathlib.Path(__file__).resolve().parent
parser=argparse.ArgumentParser();parser.add_argument('--powershell',default=shutil.which('pwsh') or shutil.which('powershell'));args=parser.parse_args()
if not args.powershell:parser.error('Pass --powershell with the PowerShell executable path')
spec=importlib.util.spec_from_file_location('fixture',root/'Serve-SpeedFixture.py');mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
server=ThreadingHTTPServer(('127.0.0.1',18762),mod.H);server.daemon_threads=True
threading.Thread(target=server.serve_forever,daemon=True).start();outputs=[]
try:
 for name in ['Test-SpeedEngine.ps1','Test-FritzReadOnly.ps1']:
  result=subprocess.run([args.powershell,'-NoLogo','-NoProfile','-File',str(root/name)],capture_output=True,text=True,timeout=40)
  outputs.append(result.stdout+result.stderr);print(outputs[-1])
  if result.returncode:raise SystemExit(result.returncode)
 (root/'HTTP_TEST_RESULT.txt').write_text('\n'.join(outputs),encoding='utf-8')
finally:server.shutdown();server.server_close()
