#!/usr/bin/env python3
"""Every text the code looks up (L["..."] / T("...") / fail("...")) has a translation in each locale file, and no
locale file carries a text the code no longer uses. Run from the addon folder: python3 tests/locale_check.py"""
import glob, re, sys
code = {}
for f in glob.glob('**/*.lua', recursive=True):
    if f.startswith(('locale/', 'tests/')): continue
    src = '\n'.join(l for l in open(f, encoding='utf-8').read().split('\n') if not l.lstrip().startswith('--'))
    for m in re.finditer(r'\b(?:L\[|T\(|fail\()"((?:[^"\\]|\\.)*)"', src):
        code.setdefault(m.group(1), f)
bad = 0
for f in sorted(glob.glob('locale/*.lua')):
    src = open(f, encoding='utf-8').read()
    keys = set(m.group(1) for m in re.finditer(r'\["((?:[^"\\]|\\.)*)"\]\s*=', src))
    for k in sorted(set(code) - keys):
        print(f'{f}: missing "{k}" ({code[k]})'); bad += 1
    for k in sorted(keys - set(code)):
        print(f'{f}: unused "{k}"'); bad += 1
print(f'locale check: {len(code)} texts, {bad} problems')
sys.exit(1 if bad else 0)
