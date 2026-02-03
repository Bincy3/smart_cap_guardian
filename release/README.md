Front-end package and APK for Smart Cap Guardian

Contents:
- app-release.apk — Android release APK (built from this workspace)
- front-end-source.zip — Front-end source (lib, assets, pubspec.yaml, firebase_options.dart)

Quick run (development):
1. Install Flutter and Android SDK. Ensure `flutter` is on your PATH.
2. From the project root:

```bash
flutter pub get
flutter run
```

Build APK (release):

```bash
flutter clean
flutter pub get
flutter build apk --release
# result: build/app/outputs/flutter-apk/app-release.apk
```

Notes:
- I enabled core library desugaring in `android/app/build.gradle.kts` and added `desugar_jdk_libs` to satisfy plugin requirements (e.g. `flutter_local_notifications`).
- If you plan CI builds, ensure the build environment has the Android SDK (platforms matching `compileSdk`) and JDK 17.
- To install the APK on a connected device:

```bash
adb install -r release/app-release.apk
```

If you want, I can:
- Upload the APK and ZIP to a remote location (specify destination).
- Create a Git commit with the Gradle changes.
- Produce an iOS build or an Android App Bundle.
