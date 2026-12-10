#!/usr/bin/env python3
# qpa_images.py file.qpa [out_dir] [case-substring]
#   Writes the images logged in a dEQP .qpa (Result / Reference / ErrorMask ...)
#   as PNG files: <out_dir>/<case>/<ImageSet>-<Image>.png. Open them in any
#   gallery app to see what the driver drew next to what was expected.
#   Only cases whose name contains case-substring, if given.
import base64, os, re, sys

if len(sys.argv) < 2:
    sys.exit(__doc__ or 'usage: qpa_images.py file.qpa [out_dir] [case-substring]')
path = sys.argv[1]
out = sys.argv[2] if len(sys.argv) > 2 else os.path.splitext(path)[0] + '_images'
sub = sys.argv[3] if len(sys.argv) > 3 else ''

text = open(path, errors='replace').read()
n = 0
for m in re.finditer(r'#beginTestCaseResult (\S+)(.*?)(?=#beginTestCaseResult|\Z)', text, re.S):
    case, body = m.group(1), m.group(2)
    if sub and sub not in case:
        continue
    short = case.replace('dEQP-VK.', '')
    for s in re.finditer(r'<ImageSet Name="([^"]*)"(.*?)</ImageSet>', body, re.S):
        for im in re.finditer(r'<Image Name="([^"]*)"[^>]*CompressionMode="PNG"[^>]*>(.*?)</Image>',
                              s.group(2), re.S):
            d = os.path.join(out, short)
            os.makedirs(d, exist_ok=True)
            f = os.path.join(d, '%s-%s.png' % (s.group(1), im.group(1)))
            with open(f, 'wb') as fp:
                fp.write(base64.b64decode(re.sub(r'\s+', '', im.group(2))))
            n += 1
print('%d images written to %s' % (n, out))
