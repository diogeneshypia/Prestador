import 'package:url_launcher/url_launcher.dart';

import 'app_formatters.dart';

class AppLaunchers {
  static Future<void> phone(String? value) async {
    if (value == null || value.trim().isEmpty) return;
    final uri = Uri(scheme: 'tel', path: AppFormatters.digitsOnly(value));
    await _launch(uri);
  }

  static Future<void> whatsapp(String? value, {String? message}) async {
    if (value == null || value.trim().isEmpty) return;
    final phone = AppFormatters.digitsOnly(value);
    final uri = Uri.parse(
      'https://wa.me/55$phone${message == null ? '' : '?text=${Uri.encodeComponent(message)}'}',
    );
    await _launch(uri);
  }

  static Future<void> maps(String? value) async {
    if (value == null || value.trim().isEmpty) return;
    final parsed = Uri.tryParse(value.trim());
    final uri = parsed != null && parsed.hasScheme
        ? parsed
        : Uri.parse(
            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(value)}',
          );
    await _launch(uri);
  }

  static Future<void> web(String? value) async {
    if (value == null || value.trim().isEmpty) return;
    final uri = Uri.parse(value.startsWith('http') ? value : 'https://$value');
    await _launch(uri);
  }

  static Future<void> email(
    String? value, {
    String? subject,
    String? body,
  }) async {
    if (value == null || value.trim().isEmpty) return;
    final uri = Uri(
      scheme: 'mailto',
      path: value.trim(),
      queryParameters: {
        if (subject != null && subject.isNotEmpty) 'subject': subject,
        if (body != null && body.isNotEmpty) 'body': body,
      },
    );
    await _launch(uri);
  }

  static Future<void> _launch(Uri uri) async {
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
