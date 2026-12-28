# -*- coding: utf-8 -*-
"""أداة المُصدِر: تولّد مفتاح ترخيص لجهاز عميل.
الاستعمال:  python keygen.py private_key.pem XXXX-XXXX-XXXX-XXXX "اسم العميل" [YYYY-MM-DD]
لا تشارك private_key.pem مع أحد ولا ترفعه مع البرنامج."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from licensing.license_manager import make_key  # noqa: E402

if len(sys.argv) < 4:
    print(__doc__)
    sys.exit(1)
pem = Path(sys.argv[1]).read_bytes()
print(make_key(pem, sys.argv[2].strip().upper(), sys.argv[3],
               sys.argv[4] if len(sys.argv) > 4 else None))
