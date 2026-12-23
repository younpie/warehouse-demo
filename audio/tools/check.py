import numpy as np,json,pathlib,hashlib
from scipy.io.wavfile import read
from scipy.signal import resample_poly
A=pathlib.Path('audio')
info=json.loads((A/'manifest.json').read_text())
peaks=[];joins=[];hashes=set()
for entry in info['samples']:
 rate,x=read(A/entry['file'])
 assert rate==48000 and x.ndim==1 and x.dtype==np.int16 and len(x)==entry['frames']
 hashes.add(hashlib.sha256(x.tobytes()).hexdigest())
 x=x/32768
 assert .01<np.max(abs(x))<.5
 peaks.append(np.max(abs(resample_poly(x,4,1))))
 if entry['loop']:
  joins.append(abs(x[0]-x[-1])/np.max(abs(np.diff(x))))
assert max(peaks)<10**(-1/20) and max(joins)<1 and len(hashes)==len(peaks)
print(len(hashes),'unique; max 4x peak dB',20*np.log10(max(peaks)),'loops',len(joins),'max seam/max step',max(joins))
