"""Test separation of the full-size shell and visor from all car parts with
transforms emitted by the same Swift functions that drive the app each frame.
The hull preserves exact interval extrema. Axis-aligned box gaps below are
conservative lower bounds, so no near-surface contacts can be hidden by them.
"""
from pathlib import Path
import json, sys, numpy as np
from scipy.spatial import ConvexHull
def verify(path):
    root=Path(__file__).resolve().parents[1]/'app/Art/Pit'
    spec=json.loads((root/'Pit.json').read_bytes())
    buf=np.memmap(root/'Pit.bin',dtype='u1',mode='r')
    case={}
    body={}
    families={s['source'] for s in json.loads((root.parents[2]/'verify/RaceKit.json').read_bytes())[:11]}
    for g,b in zip(spec['groups'],spec['surfaces']):
        name=g['name']
        if g['family'] not in families and name not in ('Helm1','Shield1'):continue
        p=np.frombuffer(buf,'<f4',b['vertices']*8,b['at']).reshape(-1,8)[:,:3]
        if name in ('Helm1','Shield1'):
            case[int(name.startswith('Shield'))]=p[ConvexHull(p).vertices]
        else:
            q=p+g['pivot']
            body[name]=[q.min(0),q.max(0)]
    lower,upper=np.array(list(body.values())).transpose(1,0,2)
    assert len(body)==254 and len(case)==2
    transforms=np.fromfile(path,'<f4').reshape(-1,16)
    for j,hull in sorted(case.items()):
        picks=transforms[transforms[:,0]==j]
        assert len(picks)>=3000 and len(np.unique(picks[:,2:4],axis=0))==25
        closest=np.inf
        for batch in np.array_split(picks,60):
            r=batch[:,4:13].reshape(-1,3,3)
            cloud=hull@r+batch[:,None,13:16]
            lo=cloud.min(1)[:,None,:]
            hi=cloud.max(1)[:,None,:]
            gap=np.maximum(0,np.maximum(lower-hi,lo-upper))
            sep=np.linalg.norm(gap,axis=2)
            assert np.isfinite(sep).all()
            if sep.min()<closest:
                closest=sep.min()
                index=np.unravel_index(np.argmin(sep),sep.shape)
                part=list(body)[index[1]]
        print(('Shell','Visor')[j],len(picks)*len(body),'separations, minimum',round(float(closest),4),'m or greater near',part)
        assert closest>.41
    print('PASS. Full-size donning poses are disjoint from all 254 assemblies.')
if __name__=='__main__':verify(sys.argv[1])
