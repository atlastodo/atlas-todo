import 'package:material_ui/material_ui.dart';

/// Elsewhere Flutter's own fields serve; see web_login_web.dart.
const bool webLoginForm = false;

Widget webLoginFields({
  required TextEditingController email,
  required TextEditingController password,
  required bool newPassword,
  required bool busy,
  required VoidCallback onSubmit,
  required String emailLabel,
  required String passwordLabel,
}) => throw UnsupportedError('web only');
