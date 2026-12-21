from pathlib import Path
import uuid,hashlib,json,re,shutil,os,math
from common import digest,load_config,EvaluationError
from pdk_config import load_pdk
from genus.run import run_synthesis
from genus.analyze import run_analysis
from questasim.hdl import simulate_hdl

def run(meta,source,task,result,D):
    design=meta['design'];top=design.replace('-','_');rtl=meta['stage']=='rtl-coding'
    root=Path('/work/data')
    cand=root/'candidate.v';shutil.copy2(source,cand)
    cfg=Path('/work/env/asap7.json')
    pdk=load_pdk(cfg,hold_corner='SS')
    tb=root/'testbench.v';shutil.copyfile(task/'testbench.v',tb)
    result.update(testbench_sha=digest(tb))
    if (task/'assets').exists():shutil.copytree(task/'assets',root/'assets')
    def sim(v,name,cells):
        print('sim',name,flush=True)
        folder=root/name
        try:
            r=simulate_hdl([v,tb],folder,load_config(resolve_pdk=False),top='testbench',
                           libraries=pdk['verilog'] if cells else [],standard_cells=cells)
            return {'status':r['status'],'elapsed_sec':r['elapsed_sec']}
        except EvaluationError as exc:
            text=(folder/'sim.log').read_text(errors='ignore') if (folder/'sim.log').exists() else ''
            if not re.search(r'(\*\* Fatal|FAIL|Mismatch|mismatch|\$fatal|assertion failed)',text,re.I):raise
            return {'status':'failed_simulation','detail':str(exc)}
        finally:
            for f in ('simulation.json','result.txt','sim.log','compile.log'):
                if (folder/f).exists():shutil.copy2(folder/f,D/(name+'-'+f))
    result['scenarios']=[]
    for level in meta.get("levels",(1,2)):
        period=meta['period']*(1-.1*level) if design!='usb-cdc' else meta['period']
        text=(task/'timing.sdc').read_text()
        text,n=re.subn(r'(-period\s+)[0-9.]+',lambda m:m[1]+f'{period:.9f}',text);assert n==1
        # Keep the USB PHY sampling clock at 48 MHz.
        if design=='usb-cdc':
            text+=f'\nset_clock_uncertainty -setup {level*.05:.3f} [get_clocks core]\n'
        if level==2:
            text,n=re.subn(r'(set_(?:input|output)_delay -max )0\.0\s',r'\g<1>0.050 ',text);assert n==2,n
            text,n=re.subn(r'set_load 1\.0 ',r'set_load 2.0 ',text);assert n==1
            text,n=re.subn(r'set_input_transition 0\.01 ',r'set_input_transition 0.020 ',text);assert n==1
        sdc=D/f'level{level}.sdc';sdc.write_text(text)
        out=root/f'level{level}'
        print('genus',level,period,flush=True)
        if rtl:
            syn=run_synthesis(cand,cfg,sdc,out,top=top,retime=True,hold_corner='SS')
        else:
            syn=run_analysis(cand,cfg,sdc,out,top=top)
        for rpt in ('area','qor','timing','timing_intent'):
            p=out/'reports'/(rpt+'.rpt')
            if p.exists():shutil.copy2(p,D/(str(level)+'-'+p.name))
        m=syn['metrics']
        assert m['time_unit']=='ps' and m['worst_slack']!=None
        ver=re.search(r'Genus\(TM\) Synthesis Solution\s+(\S+)',(out/'reports/area.rpt').read_text())[1]
        assert ver=='23.14-s090_1',ver
        row=dict(level=level,period_ns=period,sdc_sha=digest(sdc),version=ver,metrics=m,setup_pass=m['worst_slack']>=0)
        if rtl:
            mapped=out/'outputs/mapped.v';row['mapped_sha']=digest(mapped)
            row['mapped_sim']=sim(mapped,f'mapped{level}',True)
        row['pass']=row['setup_pass'] and (not rtl or row['mapped_sim']['status']=='pass')
        result['scenarios'].append(row)
