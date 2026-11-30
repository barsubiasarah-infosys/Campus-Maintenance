# CampusFix Mobile

Flutter Android client (`edu.usm.campusfix`, version `1.0.0+1`) for the Campus Facility Maintenance and Service Request Management System (`Requester` and `Technician` roles).

## Development Commands

Run from `mobile/`:

```powershell
flutter pub get
dart format lib test
flutter analyze
flutter test
```

## (a) Phone Testing over USB (`adb reverse`)

With the Django backend running on your PC (`python manage.py runserver` on port `8000`) and USB debugging enabled on your Android phone:

```powershell
adb devices
adb reverse tcp:8000 tcp:8000
cd D:\capstone-workspace\campus-maintenance\mobile
flutter run --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

`adb reverse` forwards `localhost:8000` on the phone to port `8000` on your PC over the USB cable. Re-run `adb reverse tcp:8000 tcp:8000` whenever you reconnect the USB cable.

## (b) Debug APK for Wi-Fi or Phone Hotspot Testing

Debug builds permit cleartext HTTP in the Android `debug` source set only (`android/app/src/debug/res/xml/network_security_config.xml`) and expose a debug-only **Server address** field under the sign-in form. Release builds block cleartext HTTP and ignore any saved override.

To build a standalone debug APK baked with your PC's LAN or hotspot IPv4 address:

```powershell
cd D:\capstone-workspace\campus-maintenance\mobile
flutter build apk --debug --dart-define=API_BASE_URL=http://<PC-IP>:8000/api/v1
```

- **Output APK path:** `mobile/build/app/outputs/flutter-apk/app-debug.apk`
- On your PC, add `<PC-IP>` to `ALLOWED_HOSTS` in `backend/.env`, allow incoming TCP port `8000` in Windows Firewall on the Private profile, and run `python manage.py runserver 0.0.0.0:8000`.
- When testing over your phone's hotspot, you can also update the backend URL at runtime from the debug **Server address** field on the sign-in screen (**Save** stores the URL; **Reset** restores the compile-time default).

## (c) Release Signing & Building the Release APK (HTTPS Only)

Release builds enforce **HTTPS only** (cleartext HTTP is absent from `src/main/AndroidManifest.xml` and `src/profile/AndroidManifest.xml`).

### 1. Create an upload keystore outside the repository

Never create or commit a keystore inside the Git repository. Run `keytool` once and store the `.jks` file in a secure folder outside the repo (for example `D:\keys\campusfix.jks`):

```powershell
New-Item -ItemType Directory -Force D:\keys | Out-Null
keytool -genkeypair -v -keystore D:\keys\campusfix.jks -keyalg RSA -keysize 2048 -validity 10000 -alias campusfix
```

### 2. Configure `mobile/android/key.properties` (gitignored)

Create `mobile/android/key.properties` (ignored by `.gitignore`; never commit this file):

```properties
storePassword=<your-keystore-password>
keyPassword=<your-key-password>
keyAlias=campusfix
storeFile=D:/keys/campusfix.jks
```

### 3. Build the signed release APK against your deployed HTTPS backend

```powershell
cd D:\capstone-workspace\campus-maintenance\mobile
flutter build apk --release --dart-define=API_BASE_URL=https://<host>/api/v1
```

- **Output APK path:** `mobile/build/app/outputs/flutter-apk/app-release.apk`

## (d) Installing an APK on an Android Phone

1. Copy `app-debug.apk` (for local Wi-Fi/hotspot testing) or `app-release.apk` (for HTTPS production testing) to your Android phone over USB (**File transfer** mode) or Drive.
2. Open the `.apk` file in your phone's **Files** app.
3. If prompted, tap **Settings** and enable **Allow from this source** (**Install unknown apps**) for your file manager.
4. Confirm **Install** and launch **CampusFix**.
