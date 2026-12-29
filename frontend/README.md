# expense_manager ![Travis Ci](https://github.com/SouravDas25/Tracko/workflows/Build%20and%20Release%20apk/badge.svg)

A new Flutter project.


## Getting Started

#### Generate ORM Bean Command
del lib\models\*.jorm.dart

flutter packages pub run build_runner build



keytool -genkey -v -keystore ./android-key.jks -keyalg RSA -keysize 2048 -validity 10000 -alias android-key

## Login through an external auth server

The app offers this when the backend has an external auth server configured. The
auth server compares redirect URIs exactly, so register each one that is used:

| Platform | Redirect URI |
|---|---|
| Android, iOS, macOS | `com.diwas.expensemanager:/oauth2redirect` |
| Windows, Linux, and the CLI | `http://127.0.0.1:43823/oauth2redirect` |
| Web | `https://<host of the app>/auth.html` |
| Web, development | `http://localhost:5005/auth.html` |

For web development start the app on a fixed port, because Flutter otherwise picks
a new one each time: `flutter run -d chrome --web-port=5005`.

They are defined in `lib/config/external_auth_redirect.dart`.
