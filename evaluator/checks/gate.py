"""Additional signoff applied to an unchanged candidate after normal acceptance."""
from pathlib import Path
import sys,os,shutil,json,traceback
sys.path.insert(0,'/work/eval')
from common import execute,digest,write_json
def main():
    spec=Path('/conditions.json');cfg=json.loads(spec.read_text())
    f,t,d=cfg['stage'],cfg['task'],cfg['design']
    path=Path('/work/benchmark')/f/t
    assert digest(path/'timing.sdc')==cfg['original_sdc'] and digest(path/'testbench.v')==cfg['testbench']
    out,=Path('/work/data').glob(f+'/*/runs/*/summary.json')
    v=json.loads(out.read_text());assert v['status']=='pass'
    root=out.parent
    target=root/'conditions';target.mkdir()
    shutil.copy2(out,target/'base.json')
    info=dict(design=d,stage=f,period=cfg['period'],level=cfg['level'],conditions_sha=digest(spec),candidate_sha256=v['candidate_sha256'])
    ok=True
    if cfg['level'] and f in ('rtl-coding','synthesis'):
        from logic import run
        info['levels']=[cfg['level']]
        run(info,Path('/in/candidate.v'),path,info,target)
        z,=info['scenarios']
        assert z['sdc_sha']==cfg['additional_sdc']
        if f=='synthesis':assert abs(z['metrics']['area']-v['area'])<.002
        ok=z['pass']
        print('Selected setup WNS (ps):',z['metrics']['worst_slack'],flush=True)
    elif cfg['level']:
        from stress import analyze
        stage='route' if f in ('cts','placement') else 'analyze'
        info.update(db=stage,setup_ps=1000*v['metrics']['slack_ns']['setup'],hold_ps=1000*v['metrics']['slack_ns']['hold'])
        def invoke(script,part):
            execute(['innovus','-no_gui','-batch','-abort_on_error','-files',script,'-log',target/part],target/'console.log',7200,cwd=root,env={'PNR_CONFIG':root/'config.tcl','PNR_ROOT':'/work','ROUTE_PASS':part})
        analyze(root,root/stage,invoke,info,info,target)
        assert info['base_shift_ps']<=.5 and info['scenarios'][0]['pass'],info['base_shift_ps']
        z=info['scenarios'][cfg['level']]
        assert z['extra_setup_ps']==cfg['setup_extra_ps'] and z['extra_hold_ps']==cfg['hold_extra_ps']
        ok=z['pass']
        print('Selected STA setup/hold WNS (ps):',z['setup_ps'],z['hold_ps'],flush=True)
    info['pass']=bool(ok)
    write_json(target/'result.json',info)
    v['conditions']=info
    if not ok:v.update(status='failed',score=0,error='Additional signoff failed. See conditions reports.')
    write_json(out,v)
    return 0 if ok else 1
if __name__=='__main__':
    try:code=main()
    except Exception:
        traceback.print_exc();code=78
    raise SystemExit(code)
