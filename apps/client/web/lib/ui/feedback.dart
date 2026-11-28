import 'package:flutter/material.dart';

/// App-wide toasts that can be shown from anywhere (providers, the API client)
/// without a BuildContext. Wired into MaterialApp.scaffoldMessengerKey in main.dart.
final GlobalKey<ScaffoldMessengerState> appMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Navigator for the root app, used to return to the login screen when the session expires.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

void _show(String message, {required IconData icon, required Color iconColor}) {
  final messenger = appMessengerKey.currentState;
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF1E1E1E),
      duration: const Duration(seconds: 3),
      width: 420,
      content: Row(
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: const TextStyle(color: Colors.white))),
        ],
      ),
    ));
}

void showErrorToast(String message) =>
    _show(message, icon: Icons.error_outline, iconColor: Colors.redAccent);

void showSuccessToast(String message) =>
    _show(message, icon: Icons.check_circle_outline, iconColor: Colors.greenAccent);

void showInfoToast(String message) =>
    _show(message, icon: Icons.info_outline, iconColor: Colors.white70);

DateTime? _lastConnectionToast;

/// Shown when the backend is unreachable. Throttled so a dead server doesn't spam toasts.
void showConnectionErrorOnce() {
  final now = DateTime.now();
  if (_lastConnectionToast != null && now.difference(_lastConnectionToast!) < const Duration(seconds: 10)) {
    return;
  }
  _lastConnectionToast = now;
  showErrorToast("Can't reach the server. Is the backend running?");
}

/// Turns an exception into a short, human-readable reason.
String friendlyError(Object e) {
  var msg = e.toString().replaceFirst('Exception: ', '').trim();
  if (msg.contains('XMLHttpRequest') || msg.contains('ClientException') || msg.contains('connection error')) {
    return "can't reach the server";
  }
  if (msg.length > 140) msg = '${msg.substring(0, 140)}…';
  return msg.isEmpty ? 'unknown error' : msg;
}
