"""فحص استيراد واجهات الكمبيوتر بدون شاشة (شغّله بـ python tools/ui_import_check.py).

يستبدل customtkinter وtkinter ببدائل وهمية ويستورد كل ملفات المشروع، فيكشف أي خطأ
في كود الواجهة بدون ما نحتاج ويندوز أو شاشة. مفيد على لينكس/سيرفر البناء."""
import sys, types, importlib, pathlib

class _Dummy:
    def __init__(self, *a, **k): pass
    def __getattr__(self, name): return _Dummy()
    def __call__(self, *a, **k): return _Dummy()
    def __mro_entries__(self, bases): return (object,)

class _Meta(type):
    def __getattr__(cls, name):
        if name.startswith('__'): raise AttributeError(name)
        return _Dummy()

def make_module(name, extra=None):
    mod = types.ModuleType(name)
    mod.__getattr__ = lambda attr: _Dummy() if not attr.startswith('__') else (_ for _ in ()).throw(AttributeError(attr))
    mod.__path__ = []
    if extra: mod.__dict__.update(extra)
    sys.modules[name] = mod
    return mod

class _Stub:
    def __init__(self, *a, **k): pass
    def __getattr__(self, name):
        if name == '__mro_entries__':
            return lambda bases: (object,)
        return _Stub()
    def __call__(self, *a, **k): return _Stub()

class StubModule(types.ModuleType):
    def __getattr__(self, name):
        if name.startswith('__'):
            raise AttributeError(name)
        return _Stub()

for modname in ('customtkinter', 'tkinter', 'tkinter.filedialog', 'tkinter.messagebox',
                'tkinter.ttk', 'tkinter.font', 'PIL', 'PIL.Image', 'reportlab',
                'reportlab.pdfgen', 'reportlab.pdfgen.canvas', 'reportlab.lib',
                'reportlab.lib.pagesizes', 'reportlab.lib.utils', 'reportlab.pdfbase',
                'reportlab.pdfbase.pdfmetrics', 'openpyxl', 'arabic_reshaper',
                'bidi', 'bidi.algorithm', 'cryptography', 'cryptography.fernet',
                'python_barcode', 'barcode', 'cv2', 'pygame'):
    sys.modules[modname] = StubModule(modname)

sys.modules['tkinter'].filedialog = sys.modules['tkinter.filedialog']
sys.modules['tkinter'].messagebox = sys.modules['tkinter.messagebox']

root = pathlib.Path('.').resolve()
sys.path.insert(0, str(root))
failed = []
count = 0
for path in sorted(root.rglob('*.py')):
    rel = path.relative_to(root)
    if any(part in ('__pycache__', 'tests', 'installer', 'tools', 'build', 'dist') for part in rel.parts):
        continue
    name = '.'.join(rel.with_suffix('').parts)
    if name.endswith('.__init__'):
        name = name[:-9]
    count += 1
    try:
        importlib.import_module(name)
    except Exception as exc:
        failed.append((name, type(exc).__name__, str(exc)[:160]))

print(f'imported {count - len(failed)}/{count} modules')
for f in failed:
    print('FAIL', *f)
