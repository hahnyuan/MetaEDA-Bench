"""IP benchmark. Functional checking lives in the public testbench."""
from pathlib import Path
import shutil
from common import digest, write_json
TASK_NAMES = ('rv32i-core','axis-switch','usb-cdc','cache-controller','conv3x3',
              'axi-dma','sha256','udp-ip-rx','i2c-master','rvx-uart','aes128-block','rv32im-core','packet-switch','rs-codec','tensor-mac')
TASKS = TASK_NAMES

def libraries(task_name):
    if task_name not in TASK_NAMES:
        raise ValueError('Unknown task')
    return []

def generate(task_name, out, **verification):
    if any(x is not None for x in verification.values()):
        raise ValueError('IP checks are fixed by the task and evaluator')
    libraries(task_name)
    target = Path(out)/'generator_source'
    target.mkdir(parents=True)
    shutil.copyfile(__file__, target/'generators.py')
    write_json(target/'manifest.json', {'task':task_name,
                                        'sha256':digest(target/'generators.py')})
    return dict(sources=[], plusargs=[])
