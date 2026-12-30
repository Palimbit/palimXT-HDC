# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (c) 2026 rtzor (Palimbit). See LICENSE.
"""Follow the reviewed-hash chain across the 2026-11-19 identifier rename
and the maintenance manifests recorded after it.

Earlier intake and maintenance records keep their original paths and hashes.
This module maps such an entry to the current file and proves that every
mechanically renamed file differs from its predecessor only by the recorded
identifier substitutions. No hardware access.
"""
import hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
RECORD=ROOT/'verification/rename-20261119.json'
# Additive maintenance manifests that apply after the rename, oldest first.
LATER=['verification/cleanup-20261217.json','verification/drop-legacy-hdc-20261219.json','verification/maintenance-20261224.json']
def later(path,expected):
    """Continue a current path/hash through the later maintenance manifests.

    Returns None when a later manifest records the file as removed; the removal
    must start from the hash reached so far."""
    for name in LATER:
        manifest=json.loads((ROOT/name).read_text(encoding='utf-8'))
        change=manifest['changes'].get(path)
        if change:
            if change['before_sha256']!=expected:raise ValueError('Maintenance does not continue reviewed hash: '+path)
            expected=change['after_sha256']
        gone=manifest.get('removed',{}).get(path)
        if gone:
            if gone['sha256']!=expected:raise ValueError('Removal does not continue reviewed hash: '+path)
            return None
    return expected
def removed():
    """Files a later manifest records as deliberately removed, with their last hash."""
    result={}
    for name in LATER:result.update(json.loads((ROOT/name).read_text(encoding='utf-8')).get('removed',{}))
    return result
def digest(data):return hashlib.sha256(data).hexdigest()
def load():return json.loads(RECORD.read_text(encoding='utf-8'))
def follow(path,expected,record=None):
    """Return the current (path, sha256) for an earlier reviewed path/hash."""
    record=record or load()
    for current,item in record['files'].items():
        if item['previous_path']!=path:continue
        if expected!=item['before_sha256']:raise ValueError('Rename record does not continue reviewed hash: '+path)
        return current,later(current,item['after_sha256'])
    return path,later(path,expected)
def restore(data,record):
    """Undo the recorded substitutions, yielding the pre-rename bytes."""
    for old,new in reversed(record['substitutions']):data=data.replace(new.encode(),old.encode())
    return data
def verify(record=None):
    record=record or load();mechanical=0
    for current,item in record['files'].items():
        p=Path(current)
        if p.is_absolute() or '..' in p.parts:raise ValueError('Non-relative rename path')
        final=later(current,item['after_sha256'])
        if final is None:
            if (ROOT/p).exists():raise ValueError('Removed file still present: '+current)
            continue
        data=(ROOT/p).read_bytes()
        if digest(data)!=final:raise ValueError('Renamed source changed: '+current)
        if item['previous_path']!=current and (ROOT/item['previous_path']).exists():
            raise ValueError('Superseded path still present: '+item['previous_path'])
        # A file edited again later can no longer be compared with the rename.
        if final!=item['after_sha256']:continue
        if item['kind']=='identifier-substitution':
            if digest(restore(data,record))!=item['before_sha256']:
                raise ValueError('Not a pure identifier substitution: '+current)
            mechanical+=1
    for name,item in record['removed'].items():
        if (ROOT/name).exists():raise ValueError('Removed file still present: '+name)
    gone=removed();edited=0
    gone_records=sum(name in gone for name in record['historical_records_sha256'])
    for name,expected in record['historical_records_sha256'].items():
        final=later(name,expected) if name not in gone else None
        if final is not None and final!=expected:edited+=1
        if name in gone:
            if gone[name]['sha256']!=expected or (ROOT/name).exists():raise ValueError('Removal not as recorded: '+name)
        elif digest((ROOT/name).read_bytes())!=final:raise ValueError('Historical record changed: '+name)
    return {'files':len(record['files']),'identifier_substitution_proven':mechanical,
            'historical_records_unchanged':len(record['historical_records_sha256'])-gone_records-edited,
            'historical_records_edited_by_later_manifest':edited,
            'historical_records_removed':gone_records}
if __name__=='__main__':print(json.dumps(dict(verify(),passed=True)))
