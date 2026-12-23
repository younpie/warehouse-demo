"""Offline parametric Foley bank. Python 3 + numpy/scipy. Run from project root."""
import numpy as np, json, pathlib, wave
from scipy.signal import butter,sosfilt,resample_poly
from scipy.io.wavfile import write,read
A=pathlib.Path('audio')
C=json.loads((A/'tools/base.json').read_text())
C['schema_version']='1.1'
C['project']['name']='冷舱 / Hold 09'
C['project']['brief']='断电仓储区，飞船货舱质感。'
S=C['surface_families']; E=C['events']
C['defaults']=dict(rt60=0.8,early_ms=[14,27,49,75],mid_ms=[154,262],brightness=.5,lowpass_hz=6500,tail_scale=1,rt60_scale=1,occlusion=0,openness=0,wall_bias=0)
for r,(rt,t,m) in zip(C['room_acoustics'].values(),[(.76,[11,23,32,48],[137,186]),(.64,[16,41,76,116],[190,307]),(2.18,[39,91,136],[257,389]),(1.28,[19,36,59,91],[162,242]),(.9,[13,26,53],[129,219])]):
 r.update(rt60=rt,early_ms=t,mid_ms=m)
F=list(S)
for f in F:S[f].update(footstep_variants=8,fallback_sample=f'sfx_{f}_footstep_v01_walk.wav')
E['probe_ping']['detection_radius_by_tier']=dict(light=5,medium=12,strong=20)
C['contract']['event_fields']['detection_radius']=dict(type='float',unit='meter',required=False)
E['flashlight']=dict(category='interaction',tier='P1',intensity=.22,noise_level=.1,exposure_radius=1.7)
R=48000
modes=dict(concrete=[127,306,683],painted_metal=[245,572,980,2163],grate=[378,856,1670,3195],wet=[116,219],water=[98,175],wood=[163,342,467],rubber=[81,132],rust=[226,459,1137],paper=[301],generic_surface=[142,311,591])
def add(t,d,a,h,l=0,bend=0,attack=.001,sustain=False):
 i=int(t*R); n=min(len(x)-i,int(R*d))
 if n<2:return
 u=np.arange(n)/R
 env=(1-np.exp(-u/attack))*np.exp(-(1 if sustain else 6)*u/d)*np.minimum(1,(n-1-np.arange(n))/(R*.009))
 if l:
  y=sosfilt(butter(2,[l,h],fs=R,btype='bandpass',output='sos'),rng.normal(size=n))
  y/=np.std(y)+1e-6
 else:y=np.sin(2*np.pi*(h*u+bend*(1-np.exp(-u*44))/44))
 x[i:i+n]+=a*env*y
def hit(t,a,f,scale=1):
 add(t,.085,a*.47,1700 if f!='rubber' else 430,111)
 add(t,.16,a,82*scale,bend=97)
 for k,h in enumerate(modes[f]):add(t,.36 if f in ['grate','painted_metal','rust'] else .126,a*.8/(1+.42*k),h*scale*U(.98,1.02))
def droplets(t,n,a):
 for _ in range(n):
  s=t+U(0,.21); h=U(750,3800)
  add(s,U(.017,.07),a*U(.3,1),h,bend=-h*.48)
  add(s,.029,a*.4,7400,2010)
def seam(x,n):
 w=np.linspace(0,1,n)
 return np.r_[x[n:-n],x[-n:]*np.sqrt(1-w)+x[:n]*np.sqrt(w)]
def source(name):
 rate,y=read(A/'tools'/f'{name}.wav')
 assert rate==R
 return y.astype(float)/max(abs(y.astype(float)))
boots=source('boots')
def render(e,f,k):
 global x
 bed=e.endswith('ambience')
 d={'door_slide':1.53,'push_object':3.4,'fall_down':1.24,'recover':1.05,'vent_hum':3.7,'metal_creak':1.9,'distant_thud':1.28,'electric_buzz':1.4,'footstep':.49,'water_drip':.45}.get(e,.86)
 x=np.zeros(int(d*R))
 b=U(.93,1.07)
 if e=='airflow_ambience':
  return seam(source('airflow'),int(2.37*R))
 if e in ['valve_release','hull_flex']:
  y=source('valve' if e=='valve_release' else 'hull')
  x=resample_poly(y,100,97 if seed%2 else 108)
  if e=='valve_release':
   x*=.52;add(.07,3.02,.094,5700,760,attack=.23);add(.025,2.8,.14,525,141,attack=.21)
   hit(.014,.19,'rust',1.16)
  else:
   for h in [83,149,293]:add(U(.6,1.3),3.2,.076,h*b,bend=13,attack=.42)
  return x
 if e in ['bolt_settle','ice_shed']:
  x=np.zeros(R*3)
  if e=='bolt_settle':
   for i,t in enumerate([.05,.52,.84,1.03,1.15,1.22]):
    hit(t,.67**i,'grate',1.82*b);add(t,.47,.22*.75**i,2731*b)
   add(1.26,1.1,.038,3311,820,attack=.09)
  else:
   for _ in range(68):
    t=U(.034,1.73);add(t,.11,U(.014,.067),U(1540,5600),bend=52);add(t,.04,.036,7120,1580)
   droplets(1.82,4,.14)
  return x
 if e=='suit_fold':
  for _ in range(17): add(U(.002,.16),U(.07,.33),.095,U(1650,6700),360,attack=.034)
  add(.014,.48,.24,480,70,attack=.045)
  return x
 if e=='clip_tick':
  for t in [.003,U(.042,.086)]:
   add(t,.025,.35,7900,1290);add(t,.077,.22,2225*b);add(t,.051,.29,512*b)
  return x
 if e=='seal_air':
  add(.007,.84,.092,4800,570,attack=.08);add(.02,.51,.14,425,93,attack=.037)
  return x
 if e=='plate_tail':
  for h in [112,282,551,1360]:
   add(U(.004,.046),.75,.23,h*b,bend=7,attack=.018)
  return x
 if bed:
  rate,y=read(A/'tools/air.wav'); assert rate==R
  x=y.astype(float); x/=np.std(x)
  if e.startswith('facility'):
   x=x[::-1].copy()*.55
   u=np.arange(len(x))/R
   x+=(.8+.13*np.sin(1.37*u))*np.sin(2*np.pi*72*u)+.25*np.sin(2*np.pi*144.12*u)+.11*np.sin(2*np.pi*431.8*u)
  return seam(x,3*R)
 if e in ['footstep','jump_land']:
  land=e=='jump_land'; p=U(.057,.111) if not land else .033
  hit(.006,1,f,b*(.76 if land else 1)); hit(p,.6,f,b*1.12)
  add(.022,.22,.19,800 if f=='rubber' else 3980,280,attack=.039)
  if land:hit(.14,.42,'rubber');add(.01,.37,1.2,55,bend=58)
  if f=='grate':
   for j in range(3):hit(p+j*.026,.34,f,1.36+j*.19)
  if f in ['wet','water']:
   add(.018,.3,.39 if f=='wet' else .8,4400,930,attack=.049)
   droplets(.06,17 if f=='wet' else 69,.27 if f=='wet' else .67)
  if f in ['paper','rust']:
   for j in range(21):add(U(.01,.18),.041,.27,8110,1200)
  take=[1.26,1.98,2.80,3.66,5.78,6.58,7.48,8.20][(seed+3)%8]
  start=int((take-.034)*R);shoe=boots[start:start+int(.41*R)].copy()
  shoe/=max(abs(shoe));shoe[-2400:]*=np.linspace(1,0,2400)
  if f=='rubber':shoe=sosfilt(butter(2,1080,fs=R,output='sos'),shoe)
  x=x/max(abs(x))*(.74 if land else dict(concrete=.26,rubber=.42,painted_metal=.43,grate=.61,water=.84,wet=.56,wood=.5).get(f,.48))
  x[:len(shoe)]+=shoe
 elif e=='probe_ping':
  q=['light','medium','strong'].index(k)
  hit(.003,.86,'painted_metal',1.36-.29*q)
  add(.004,.31+.19*q,1,1140*b/(1+.42*q),bend=92)
  add(.006,.22+.13*q,.32+q*.54,67,bend=141)
  add(.003,.042,.55,8400,1220)
  if q==2:hit(.037,.49,'grate',.74)
 elif e=='door_slide':
  close=k=='close'; hit(.005,.58,f);hit(.084,.39,'rust')
  add(.09,.89,.15,6310,1420,attack=.08)
  add(.16,1.01,.26,390,49,attack=.15,sustain=True)
  for h in [87,174,694]:add(.14,1.02,.17,h,bend=61 if close else -39,attack=.11,sustain=True)
  for j in range(19):hit(.22+j*.048,.064,'rust',b)
  hit(1.135,1 if close else .64,f,.71);hit(1.206,.41,'rust')
  if close:add(1.19,.31,.16,3500,560)
 elif e=='push_object':
  add(0,d,.24,1550 if k=='friction' else 380,52,sustain=True)
  for j in range(28):hit(U(.04,3.07),U(.04,.32),f,U(.54,1))
  if k=='roll':
   for j in range(10):hit(.12+j*.299,.37,f,.55)
  return seam(x,int(.39*R))
 elif e=='water_drip':
  add(.003,.19,1,1420*b,bend=-995); droplets(.003,4,.15)
 elif e=='distant_thud':
  hit(.011,1,'rubber',.52);add(.013,.97,.47,133,31,attack=.032);add(.019,1.1,.62,49*b,bend=24)
 elif e=='pipe_knock':
  hit(.003,1,f,.73);hit(U(.15,.36),.46,f,.82)
 elif e in ['vent_hum','metal_creak','electric_buzz']:
  for j in range(13):
   t=U(.01,d*.72)
   if e=='metal_creak':add(t,.45,.21,365*b+U(-27,27),bend=-75,attack=.048);add(t,.21,.11,1790,220)
   elif e=='vent_hum':add(t,1,.18,470,71,attack=.22);add(t,.99,.19,89*b,attack=.23)
   else:add(t,.29,.25,120*b,attack=.012);add(t,.16,.081,3820,1730)
 elif e in ['recover','fall_down','container_search']:
  for j in range(27):add(U(.01,.62),U(.05,.29),.12,5900,560,attack=.018)
  if e=='fall_down':hit(.04,.59,'painted_metal');hit(.28,1.61,f,.68);hit(.48,.44,'grate')
  elif e=='recover':hit(.022,.58,f);hit(.57,.32,'painted_metal',1.55)
  elif f!='paper':hit(.012,.69,f,1.6);hit(.39,.54,f,1.12)
 elif e.startswith('item'):
  drop=e=='item_drop'
  hit(.005,1,f,.64 if drop else 1.45);hit(.092,.46,f,1.61)
  if drop:hit(.19,.27,'rubber');add(.002,.27,1,71,bend=41)
  elif e=='item_deliver':hit(.204,.73,'rust');add(.27,.21,.5,882)
  else:add(.028,.39,.23,2350,310,attack=.032)
 else:
  hit(.002,.61,'painted_metal',1.84);hit(.051,.33,'rubber')
  if e=='light_switch':
   hit(.11,1,'rust',.7);add(.12,.61,.52,94,bend=-47 if k=='facility_on' else 109)
  elif e=='camera_switch':add(.029,.14,.28,8100,991)
  elif e!='flashlight':add(.062,.16,.6,1200 if e=='console_enter' else 695)
 return x
E['footstep']['variants_per_family']=8
C['soundscape']=dict(interval=[8,21],rare_chance=.115,rare_cooldown=68,rare=['hull_flex','valve_release','bolt_settle','ice_shed'],common=['vent_hum','metal_creak','pipe_knock','distant_thud'],powered=['electric_buzz'],by_room=dict(damp_chamber=['water_drip']*4,depot=['vent_hum'],cargo_bay=['pipe_knock'],airlock=['vent_hum']))
C['details']={
 'footstep':[['suit_fold',.35,-11,.026],['clip_tick',.095,-16,.135]],
 'jump_land':[['suit_fold',1,-8,.029],['clip_tick',.53,-13,.164]],
 'door_slide':[['seal_air',.93,-10,.089],['clip_tick',.38,-10,1.27]],
 'probe_ping':[['plate_tail',.62,-14,.095]],
 'item_pickup':[['suit_fold',.84,-9,.01]],
 'item_drop':[['plate_tail',.49,-13,.065]],
 'recover':[['clip_tick',.65,-13,.46]],
 'container_search':[['suit_fold',.73,-14,.05]]}
C['room_acoustics'].update(airlock=dict(hint='窄气闸',rt60=.44,early_ms=[8,18,31,44],mid_ms=[126],tail_scale=.56,lowpass_hz=5300,beacon_density=.27),cargo_bay=dict(hint='高顶货舱',rt60=1.72,early_ms=[24,63,98],mid_ms=[180,336],tail_scale=1.24,lowpass_hz=6900,beacon_density=.58))
for name in C['soundscape']['rare']+['suit_fold','clip_tick','seal_air','plate_tail','airflow_ambience']:
 E[name]=dict(category='ambience' if name in C['soundscape']['rare'] or name.endswith('ambience') else 'interaction',tier='P1',intensity=.35,noise_level=.0,exposure_radius=.0,loop=name.endswith('ambience'))
bank=[]
for e,v in E.items():
 if v['tier']=='P2': continue
 f0=v.setdefault('default_surface','generic_surface')
 fs={'footstep':F,'jump_land':F,'push_object':['rust','wood','painted_metal'],'container_search':['painted_metal','wood','rust','paper'],'door_slide':['painted_metal','rust']}.get(e,[f0])
 keys={'probe_ping':['medium','light','strong'],'footstep':['walk','crouch','sprint','carry'],'push_object':['friction','roll'],'door_slide':['open','close'],'light_switch':['facility_on','facility_off']}.get(e,['default'])
 total=8 if e=="footstep" else 4 if e in ['footstep','probe_ping','water_drip'] else 1 if v.get('loop') else 2
 v.update(variants=total,samples={},modes=keys,priority=9 if v['category']=='probe' else 2 if v['category']=='ambience' else 5)
 v.pop('sample_pattern',None)
 for f in fs:
  z=v['samples'][f]={}
  for k in (['walk'] if e=='footstep' else keys):
   z[k]=[]
   for j in range(total):
    seed=3451+len(bank);rng=np.random.default_rng(seed);U=rng.uniform
    y=render(e,f,k);y-=y.mean()
    if not v.get('loop'):
     y[:64]*=np.linspace(0,1,64);y[-512:]*=np.linspace(1,0,512)
    y*=.44/max(abs(y.min()),y.max())
    name=f'sfx_{f}_{e}_v{j+1:02}_{k}.wav'
    write(A/'sfx'/name,R,np.round(y*32767).astype(np.int16))
    z[k].append(name)
    bank.append(dict(file='sfx/'+name,seed=seed,frames=len(y),loop=v.get('loop',False),source=({'footstep':'boots+dsp','jump_land':'boots+dsp','hull_flex':'hull+dsp','valve_release':'valve+dsp','airflow_ambience':'airflow'}.get(e,'air' if e.endswith('ambience') else 'dsp'))))
for path,data in [('acoustics/audio_contract.json',C),('manifest.json',dict(version='1.1',contract='acoustics/audio_contract.json',format='mono PCM16 48000 Hz; peak -7.13 dBFS',sources=dict(dsp='Original parametric Foley / tools/build.py. Supplied for project use, adaptation and redistribution within the game.',air='OpenAI Sound original generated sources in tools/ (air, boots, hull, valve, airflow), mono edits. Use subject to applicable OpenAI terms. No third party sample library.'),samples=bank))]:
 (A/path).write_text(json.dumps(data,indent=2,ensure_ascii=False))
print(len(bank))
