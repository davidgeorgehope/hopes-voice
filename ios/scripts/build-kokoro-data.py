#!/usr/bin/env python3
"""Builds the Kokoro data files that ship in the app.

Usage: build-kokoro-data.py CMUDICT.dict VOICES.npz OUT_DIR
  CMUDICT.dict  cmudict.dict from https://github.com/cmusphinx/cmudict (BSD-style license)
  VOICES.npz    voices-v1.0.bin from the kokoro-onnx model-files release (Apache-2.0)
  OUT_DIR       ios/BestWishes/BestWishes/KokoroData
Writes cmu-lexicon.txt (word + Kokoro phonemes, ARPAbet converted, first pronunciation) and one
kokoro-voice-<name>.f32 per shipped voice. numpy is needed for the voices.
"""
import re, sys, numpy as np, os
ARPA={'AA':'ɑ','AE':'æ','AH':'ʌ','AO':'ɔ','AW':'W','AY':'I','EH':'ɛ','ER':'ɜɹ','EY':'A','IH':'ɪ','IY':'i','OW':'O','OY':'Y','UH':'ʊ','UW':'u',
'B':'b','CH':'ʧ','D':'d','DH':'ð','F':'f','G':'ɡ','HH':'h','JH':'ʤ','K':'k','L':'l','M':'m','N':'n','NG':'ŋ','P':'p','R':'ɹ','S':'s','SH':'ʃ','T':'t','TH':'θ','V':'v','W':'w','Y':'j','Z':'z','ZH':'ʒ'}
def conv(phones):
    out=[]
    for p in phones:
        m=re.match(r'([A-Z]+)([012])?$',p)
        b,s=m.group(1),m.group(2)
        if b in('AH','ER') and s=='0':
            out.append('ə' if b=='AH' else 'ɚ'); continue
        if s=='1' and b in ARPA and b[0] in 'AEIOU': out.append('ˈ')
        if s=='2' and b[0] in 'AEIOU': out.append('ˌ')
        out.append(ARPA[b])
    return ''.join(out)
d={}
for l in open(sys.argv[1],encoding='latin-1'):
    l=l.split('#')[0].split()
    if not l: continue
    w=re.sub(r'\(\d+\)$','',l[0])
    d.setdefault(w,[]).append(l[1:])
lines=[]
for w in sorted(d):
    if not re.fullmatch(r"[a-z']+",w) or w.startswith("'"): continue
    lines.append(f"{w} {conv(d[w][0])}")
open(os.path.join(sys.argv[3],'cmu-lexicon.txt'),'w').write('\n'.join(lines)+'\n')
print(len(lines),'words')
z=np.load(sys.argv[2],allow_pickle=True)
for v in ('af_heart','af_bella','am_michael'):
    a=z[v].astype('<f4'); print(v,a.shape); a.tofile(os.path.join(sys.argv[3],f'kokoro-voice-{v}.f32'))
