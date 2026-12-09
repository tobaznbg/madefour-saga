#!/usr/bin/env python3
"""The addon list shows the version in the title (like Questie): ## Title ends with the version of ## Version.
Run from the addon folder: python3 tests/toc_check.py"""
import glob, re, sys
toc = glob.glob('*.toc')[0]
t = open(toc, encoding='utf-8').read()
ver = re.search(r'^## Version:\s*(\S+)', t, re.M).group(1)
title = re.search(r'^## Title:\s*(.+)$', t, re.M).group(1)
if ('v' + ver) not in title:
    print(f'{toc}: title "{title}" does not show v{ver}'); sys.exit(1)
print(f'toc check: {toc} v{ver}')
