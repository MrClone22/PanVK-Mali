#!/usr/bin/env python3
# qpa_fails.py file.qpa [...]: one line per non-passing case:
#   status | case | result message | first error text | previous case
import re, sys
for path in sys.argv[1:]:
    t = open(path, errors='replace').read()
    prev, n = '', 0
    for m in re.finditer(r'#beginTestCaseResult (\S+)(.*?)(?=#beginTestCaseResult|\Z)', t, re.S):
        name, body = m.group(1), m.group(2)
        st = re.search(r'<Result StatusCode="(\w+)">(.*?)</Result>', body, re.S)
        status = st.group(1) if st else 'NoResult(crash/timeout?)'
        if status not in ('Pass', 'NotSupported', 'Warning'):
            n += 1
            msg = re.sub(r'\s+', ' ', st.group(2))[:160] if st else ''
            txt = [re.sub(r'\s+', ' ', x)[:200] for x in re.findall(r'<Text>(.*?)</Text>', body, re.S)
                   if re.search(r'exception|fail|mismatch|error|expected|got', x, re.I)][:1]
            print('%s | %s | %s | %s | prev=%s' % (status, name.replace('dEQP-VK.', ''), msg,
                  txt[0] if txt else '', prev.replace('dEQP-VK.', '')))
        prev = name
    print('# %s: %d non-passing' % (path, n))
