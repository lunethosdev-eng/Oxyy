from pathlib import Path
import re

kts = Path("android/app/build.gradle.kts")
groovy = Path("android/app/build.gradle")
path = kts if kts.exists() else groovy
if not path.exists():
    raise SystemExit("No se encontró android/app/build.gradle(.kts)")

text = path.read_text()
if path == kts:
    if 'create("oxyyRelease")' not in text:
        block = '''
    signingConfigs {
        create("oxyyRelease") {
            storeFile = file("oxyy-release.jks")
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS")
            keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
        }
    }
'''
        pos = text.find("    buildTypes {")
        if pos < 0:
            raise SystemExit("No se encontró buildTypes en build.gradle.kts")
        text = text[:pos] + block + text[pos:]
    text, count = re.subn(
        r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
        'signingConfig = signingConfigs.getByName("oxyyRelease")',
        text, count=1
    )
    if count == 0 and 'signingConfig = signingConfigs.getByName("oxyyRelease")' not in text:
        text, count = re.subn(
            r'(buildTypes\s*\{\s*getByName\("release"\)\s*\{)',
            r'\1\n            signingConfig = signingConfigs.getByName("oxyyRelease")',
            text, count=1
        )
        if count == 0:
            raise SystemExit("No se pudo asignar la firma release en build.gradle.kts")
else:
    if "oxyyRelease" not in text:
        block = '''
    signingConfigs {
        oxyyRelease {
            storeFile file("oxyy-release.jks")
            storePassword System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias System.getenv("ANDROID_KEY_ALIAS")
            keyPassword System.getenv("ANDROID_KEY_PASSWORD")
        }
    }
'''
        pos = text.find("    buildTypes {")
        if pos < 0:
            raise SystemExit("No se encontró buildTypes en build.gradle")
        text = text[:pos] + block + text[pos:]
    text, count = re.subn(
        r'signingConfig\s+signingConfigs\.debug',
        'signingConfig signingConfigs.oxyyRelease',
        text, count=1
    )
    if count == 0 and "signingConfig signingConfigs.oxyyRelease" not in text:
        text, count = re.subn(
            r'(release\s*\{)',
            r'\1\n            signingConfig signingConfigs.oxyyRelease',
            text, count=1
        )
        if count == 0:
            raise SystemExit("No se pudo asignar la firma release en build.gradle")

path.write_text(text)
print(f"Firma release configurada en {path}")
