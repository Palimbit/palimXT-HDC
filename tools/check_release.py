# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Check reviewed source integrity and source-package hygiene; no hardware access."""
from pathlib import Path
import hashlib,json,re
import rename_record
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 manifest=json.loads((ROOT/'verification/maintenance-20261112.json').read_text(encoding='utf-8'))
 renamed=rename_record.load();rename_record.verify(renamed)
 for name,item in manifest['changes'].items():
  p=Path(name)
  if p.is_absolute() or '..' in p.parts:raise ValueError('Non-relative maintenance path')
  current,expected=rename_record.follow(name,item['after_sha256'],renamed)
  if expected is None:
   if (ROOT/current).exists():raise ValueError('Removed source still present: '+current)
   continue
  if sha(ROOT/current)!=expected:raise ValueError('Reviewed source changed: '+current)
 config=json.loads((ROOT/'component.json').read_text(encoding='utf-8'))
 for group in ['native','all']:
  for name in config['rtl'][group]:
   if not (ROOT/name).is_file():raise ValueError('Missing RTL: '+name)
 for p in [ROOT/'README.md',*(ROOT/'docs').glob('*.md')]:
  s=p.read_text(encoding='utf-8')
  if '\ufffd' in s:raise ValueError('Replacement character in documentation: '+p.name)
  for link in re.findall(r'(?<!!)\[[^]]+\]\(([^)]+)\)',s):
   if '://' in link or link.startswith(('#','mailto:')):continue
   target=link.split('#',1)[0]
   if target and not (p.parent/target).exists():raise ValueError('Broken local link: '+str(p)+': '+link)
 blocked={'.rom','.img','.bin','.exe','.com','.sys','.rbf','.sof','.pof','.jic','.vhd','.zip','.pdf','.gz'}
 for p in ROOT.rglob('*'):
  relative=p.relative_to(ROOT)
  if relative.parts[0] in ('.git','.dide','build','private','__pycache__'):continue
  if p.is_file() and p.suffix.lower() in blocked:raise ValueError('Unexpected payload: '+relative.as_posix())
 print(json.dumps({'passed':True,'component':config['name'],'reviewed_files':len(manifest['changes']),'source_payload_check':True,'publication_authorized':False}))
if __name__=='__main__':main()
