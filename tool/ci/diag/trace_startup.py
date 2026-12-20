# Nur fuer die Diagnose-CI: schreibt nach jedem Startschritt eine Zeile ins
# logcat (debugPrint geht auch im Release-Build dorthin). Wird nie committet
# angewendet, nur im Arbeitsverzeichnis der CI.
import re

path = "lib/main.dart"
src = open(path, encoding="utf-8").read()
steps = [
    ("  WidgetsFlutterBinding.ensureInitialized();", "main"),
    ("  AppConfig.initFromEnvironment();", "config"),
    ("  final database = await AppDatabase.open();", "database"),
    ("  final client = await _connectBackend();", "backend"),
    ("  await openRouter.load();", "openrouter"),
    ("  await customAi.load();", "customAi"),
    ("  await services.settings.load();", "settings"),
]
for line, label in steps:
    assert src.count(line) == 1, line
    before = f"  debugPrint('NH-TRACE ${{DateTime.now().toIso8601String()}} vor {label}');\n"
    after = f"\n  debugPrint('NH-TRACE ${{DateTime.now().toIso8601String()}} nach {label}');"
    src = src.replace(line, before + line + after)
open(path, "w", encoding="utf-8").write(src)
print(src[src.index("Future<void> main"):src.index("/// Plant die Update")])
