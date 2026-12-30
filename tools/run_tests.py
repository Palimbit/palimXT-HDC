# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Run this component's standalone, ROM-free Icarus Verilog bench.

Each suite in component.json runs sim/fixed_disk_tb.sv against the RTL with
its own defines: instant timing, period timing, inverted C/D polarity and
period timing with the fast input held at 1. A negative control edits one
line of a copy of the RTL and must make its suite fail.
"""
import argparse,datetime,hashlib,json,os,shutil,subprocess,time
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def bench(iverilog,vvp,sources,defines,work,env):
 """Compile and run the bench; return 'pass', 'fail' (the bench reported a
 failure) or 'error' (no verdict: compile error, crash or missing tool)."""
 out=work/'bench.vvp'
 c=subprocess.run([iverilog,'-g2012',*['-D'+d for d in defines],'-o',str(out),*map(str,sources)],capture_output=True,text=True,env=env)
 if c.returncode:return 'error',c.stdout+c.stderr
 r=subprocess.run([vvp,'-n',str(out)],capture_output=True,text=True,timeout=1800,env=env)
 text=r.stdout+r.stderr+('\nexit status %d\n'%r.returncode if r.returncode else '')
 last=[l for l in text.splitlines() if l.startswith(('PASS','FAIL'))]
 if not last:return 'error',text
 return ('pass' if last[-1].startswith('PASS checks=') and r.returncode==0 else 'fail'),text
def main():
 cfg=json.loads((ROOT/'component.json').read_text(encoding='utf-8'));p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--suite',action='append',choices=list(cfg['tests']));p.add_argument('--all',action='store_true')
 p.add_argument('--negative',action='append',choices=list(cfg['negative_controls']))
 p.add_argument('--negatives',action='store_true',help='run every negative control')
 p.add_argument('--output',type=Path);p.add_argument('--iverilog-bin',type=Path,help='directory with iverilog and vvp')
 a=p.parse_args();env=dict(os.environ)
 if os.name=='nt':
  # Icarus Verilog from MSYS2 needs the UCRT64 runtime libraries.
  bins=[str(q) for q in [Path('C:/msys64/ucrt64/bin'),Path('C:/msys64/usr/bin')] if q.is_dir()]
  env['PATH']=os.pathsep.join(([str(a.iverilog_bin)] if a.iverilog_bin else [])+bins+[env['PATH']])
 tool=lambda n:str(a.iverilog_bin/n) if a.iverilog_bin else shutil.which(n,path=env['PATH'])
 iverilog,vvp=tool('iverilog'),tool('vvp')
 if not iverilog or not vvp:p.error('iverilog and vvp are required (--iverilog-bin)')
 if a.all and a.suite:p.error('choose --all or --suite')
 negatives=list(cfg['negative_controls']) if a.negatives else a.negative or []
 suites=list(cfg['tests']) if a.all or not (a.suite or negatives) else a.suite or []
 out=(a.output or ROOT/'build'/datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%d-%H%M%S')).resolve()
 if out.exists() or not out.is_relative_to((ROOT/'build').resolve()):p.error('new output inside component build/ required')
 out.mkdir(parents=True)
 version=subprocess.run([iverilog,'-V'],capture_output=True,text=True).stdout.splitlines()[:1]
 summary={'schema':'palimbit-component-tests-v1','component':cfg['name'],'simulator':version,'passed':True,
  'physical_hardware_validated':False,'firmware_used':False,'tests':[],'negatives':[]}
 rtl=[ROOT/n for n in cfg['rtl']['all']]
 for suite in suites:
  t=cfg['tests'][suite];d=out/suite;d.mkdir();start=time.monotonic()
  verdict,text=bench(iverilog,vvp,rtl+[ROOT/t['bench']],t['defines'],d,env);ok=verdict=='pass';(d/'test.log').write_text(text,encoding='utf-8',newline='\n')
  lines=[l for l in text.splitlines() if l.startswith('clocks')]+[l for l in text.splitlines() if l.startswith(('PASS','FAIL'))][-1:]
  summary['tests'].append({'suite':suite,'defines':t['defines'],'passed':ok,'summary':lines,'seconds':round(time.monotonic()-start,1),
   'source_sha256':{n.relative_to(ROOT).as_posix():sha(n) for n in rtl+[ROOT/t['bench']]}})
  summary['passed']&=ok;print(json.dumps({'suite':suite,'passed':ok,'summary':lines}),flush=True)
 for name in negatives:
  m=cfg['negative_controls'][name];t=cfg['tests'][m['suite']];d=out/('negative-'+name);d.mkdir()
  source=(ROOT/m['path']).read_text(encoding='utf-8')
  if source.count(m['old'])!=1:caught,fails=False,['pattern not unique']
  else:
   mutated=d/Path(m['path']).name;mutated.write_text(source.replace(m['old'],m['new']),encoding='utf-8',newline='\n')
   sources=[mutated if q==ROOT/m['path'] else q for q in rtl]+[ROOT/t['bench']]
   verdict,text=bench(iverilog,vvp,sources,t['defines'],d,env);(d/'test.log').write_text(text,encoding='utf-8',newline='\n')
   # Only a failure reported by the bench counts; a crash or compile error does not.
   caught,fails=verdict=='fail',[l for l in text.splitlines() if l.startswith('FAIL')][:3] or [verdict]
  summary['negatives'].append({'negative':name,'suite':m['suite'],'caught':caught,'first_failures':fails})
  summary['passed']&=caught;print(json.dumps({'negative':name,'caught':caught}),flush=True)
 (out/'summary.json').write_text(json.dumps(summary,indent=2)+'\n',encoding='utf-8',newline='\n')
 print(json.dumps({'passed':summary['passed'],'output':out.relative_to(ROOT).as_posix()}))
 return int(not summary['passed'])
if __name__=='__main__':raise SystemExit(main())
