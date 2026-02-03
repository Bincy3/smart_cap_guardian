Firebase setup and local run instructions
======================================

Why this matters
-----------------
The app uses Firebase Auth, Firestore, Messaging and Installations. To make everything fully working on Android you must add the Android configuration file (`google-services.json`) and register your app's SHA-1/256 keys in the Firebase console. Without those the app will build but Firebase features (FCM tokens, recaptcha, phone auth) will fail at runtime.

Steps to make the app fully functional (Android)
----------------------------------------------
1. Open the Firebase Console and select your project (e.g. `smart-cap-guardian`).
2. Go to Project settings -> Your apps -> Add app -> Android.
   - Package name must match `android/app/src/main/AndroidManifest.xml` (e.g. `com.example.smart_cap_guardian`).
   - Register your app.
3. Download `google-services.json` and place it under `android/app/google-services.json` in this repo.
4. Add your app signing keys (SHA-1 and SHA-256) in the Firebase Console:
   - For debug builds: run `keytool -list -v -keystore "%USERPROFILE%\\.android\\debug.keystore" -alias androiddebugkey -storepass android -keypass android` on Windows to get SHA fingerprints.
   - For release builds: use your release keystore and its alias/password to get the SHA values.
5. If you use phone auth / reCAPTCHA or SafetyNet, enable the necessary APIs in Google Cloud Console linked to the Firebase project.

Quick local run commands (Windows)
---------------------------------
1) Install packages:

```powershell
cd E:\Cap\smart_cap_guardian
flutter pub get
```

2) Run on an Android emulator (with Google Play services):

```powershell
flutter devices
flutter run -d <emulator id>
```

3) Build release APK / AAB:

```powershell
flutter build apk --release
flutter build appbundle --release
```

What I changed so far
---------------------
- Added providers and services for location, alerts, device status, messaging and TTS.
- Wired a basic Guardian Dashboard and Device Status screens that read/write Firestore collections:
  - `devices/{deviceId}` — status and lastLocation
  - `devices/{deviceId}/locations` — location history
  - `alerts/` — SOS and alert events
  - `messages/` — guardian → device messages

Why the app may still show runtime Firebase errors
-------------------------------------------------
- If `google-services.json` is missing or SHA fingerprints are not registered, Firebase Installations and FCM token retrieval will fail (these produce the runtime errors you saw). Adding the file and registering keys fixes these.

Next steps I can do for you
--------------------------
- Add geofencing logic and auto-SOS on leaving safety radius (requires device location stream).
- Implement accelerometer fall-detection flow (requires device sensor support or IoT cap to send events).
- Implement two-way voice chat (requires audio upload and a signaling server or WebRTC integration).
- Help you register the Android app in Firebase and create `google-services.json` (I can guide you step-by-step).

If you want, upload your `google-services.json` here (or paste it securely) and I'll add it to the project and run a local build to confirm everything is working.
