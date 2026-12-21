"""Physical task identity follows the benchmark category and task name."""
from generators import TASKS
VARIANTS = ('natural',)
KINDS = ('placement', 'cts', 'routing', 'drv-fixing')


def tasks(kind):
    if kind not in KINDS:
        raise ValueError('Unknown physical task category')
    return sorted(f'{design}-{variant}' for design in TASKS for variant in VARIANTS) if kind == 'drv-fixing' else sorted(TASKS)


def metadata(task):
    kind = task.parent.name
    if task.name not in tasks(kind):
        raise ValueError('Unknown physical task')
    if kind == 'drv-fixing':
        design = next(d for d in TASKS if task.name.startswith(d+'-'))
        return dict(kind=kind, design=design, variant=task.name[len(design)+1:])
    return dict(kind=kind, design=task.name, variant=None)
