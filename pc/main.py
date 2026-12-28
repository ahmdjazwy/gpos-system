# -*- coding: utf-8 -*-
"""نقطة تشغيل G-POS Pro."""
import sys
from pathlib import Path

# يضمن أن الاستيرادات تعمل من أي مجلد تشغيل
sys.path.insert(0, str(Path(__file__).resolve().parent))

import config


def main() -> None:
    config.ensure_dirs()

    if "--selftest" in sys.argv:
        # اختبار سريع بدون واجهة: قاعدة البيانات + الوحدات
        from database.db_initializer import initialize_database

        initialize_database()
        print("G-POS Pro selftest: database OK at", config.DB_PATH)
        return

    from core.application import GPOSApp

    app = GPOSApp()
    app.run()


if __name__ == "__main__":
    main()
