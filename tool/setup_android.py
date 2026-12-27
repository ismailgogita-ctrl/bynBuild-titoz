import pathlib
import re

app = pathlib.Path('android/app')

# ---------- AndroidManifest ----------
man = app / 'src/main/AndroidManifest.xml'
s = man.read_text(encoding='utf-8')

if 'xmlns:tools' not in s:
    s = s.replace(
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android"',
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    xmlns:tools="http://schemas.android.com/tools"',
        1,
    )

block = '''    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="android.permission.RECORD_AUDIO"/>
    <uses-permission android:name="android.permission.BLUETOOTH" tools:node="remove"/>
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" tools:node="remove"/>
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" tools:node="remove"/>
    <uses-feature android:name="android.hardware.camera" android:required="false"/>
    <queries>
        <intent>
            <action android:name="android.speech.RecognitionService"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.TTS_SERVICE"/>
        </intent>
    </queries>
'''
s = s.replace('<application', block + '    <application', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="المترجم"', s, count=1)
man.write_text(s, encoding='utf-8')

# ---------- app/build.gradle (Groovy) ----------
g = app / 'build.gradle'
if not g.exists():
    raise SystemExit('android/app/build.gradle not found')

t = g.read_text(encoding='utf-8')
t = re.sub(r'minSdk(Version)?\s*=?\s*flutter\.minSdkVersion', 'minSdkVersion 24', t)
t = t.replace('defaultConfig {', "defaultConfig {\n        ndk { abiFilters 'arm64-v8a' }", 1)
t += '''

dependencies {
    implementation 'com.google.mlkit:text-recognition-chinese:16.0.0'
    implementation 'com.google.mlkit:text-recognition-devanagari:16.0.0'
    implementation 'com.google.mlkit:text-recognition-japanese:16.0.0'
    implementation 'com.google.mlkit:text-recognition-korean:16.0.0'
}
'''
g.write_text(t, encoding='utf-8')
print('Android setup done')
