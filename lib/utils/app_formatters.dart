import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';

class AppFormatters {
  static final _currency = NumberFormat.currency(
    locale: 'pt_BR',
    symbol: 'R\$',
  );
  static final _date = DateFormat('dd/MM/yyyy', 'pt_BR');
  static final _dateTime = DateFormat('dd/MM/yyyy HH:mm', 'pt_BR');
  static final _month = DateFormat('MMM', 'pt_BR');

  static String currency(num value) => _currency.format(value);
  static String date(DateTime value) => _date.format(value);
  static String dateTime(DateTime value) => _dateTime.format(value);
  static String monthName(int month) =>
      _month.format(DateTime(DateTime.now().year, month));

  static double parseCurrency(String value) {
    final normalized = value
        .replaceAll('R\$', '')
        .replaceAll('.', '')
        .replaceAll(',', '.')
        .trim();
    return double.tryParse(normalized) ?? 0;
  }

  static DateTime? parseDate(String value) {
    final text = value.trim();
    if (text.isEmpty) return null;
    try {
      return _date.parseStrict(text);
    } catch (_) {
      return null;
    }
  }

  static int parseInt(String value) => int.tryParse(value.trim()) ?? 0;

  static String digitsOnly(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  static List<TextInputFormatter> get decimalInput => [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]')),
  ];

  static List<TextInputFormatter> get currencyInput => [
    CurrencyTextInputFormatter(),
  ];

  static List<TextInputFormatter> get integerInput => [
    FilteringTextInputFormatter.digitsOnly,
  ];

  static TextInputFormatter phoneMask() => PhoneTextInputFormatter();

  static TextInputFormatter cpfCnpjMask() => CpfCnpjTextInputFormatter();

  static MaskTextInputFormatter cepMask() => MaskTextInputFormatter(
    mask: '#####-###',
    filter: {'#': RegExp(r'[0-9]')},
  );

  static MaskTextInputFormatter dateMask() => MaskTextInputFormatter(
    mask: '##/##/####',
    filter: {'#': RegExp(r'[0-9]')},
  );

  static bool isValidCpfCnpjSize(String value) {
    final digits = digitsOnly(value);
    return digits.isEmpty || digits.length == 11 || digits.length == 14;
  }

  static bool isValidPhoneSize(String value) {
    final digits = digitsOnly(value);
    return digits.isEmpty || digits.length == 10 || digits.length == 11;
  }

  static bool isValidCepSize(String value) {
    final digits = digitsOnly(value);
    return digits.isEmpty || digits.length == 8;
  }

  static bool isValidDate(String value, {bool required = false}) {
    if (value.trim().isEmpty) return !required;
    return parseDate(value) != null;
  }
}

class PhoneTextInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = AppFormatters.digitsOnly(newValue.text);
    final limited = digits.length > 11 ? digits.substring(0, 11) : digits;
    var text = limited;
    if (limited.length >= 2) {
      final ddd = limited.substring(0, 2);
      final rest = limited.substring(2);
      if (rest.length > 8) {
        final first = rest.substring(0, rest.length - 4);
        final last = rest.substring(rest.length - 4);
        text = '($ddd) $first-$last';
      } else if (rest.length > 4) {
        final first = rest.substring(0, rest.length - 4);
        final last = rest.substring(rest.length - 4);
        text = '($ddd) $first-$last';
      } else {
        text = '($ddd) $rest';
      }
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class CpfCnpjTextInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = AppFormatters.digitsOnly(newValue.text);
    final limited = digits.length > 14 ? digits.substring(0, 14) : digits;
    final text = limited.length <= 11 ? _cpf(limited) : _cnpj(limited);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  String _cpf(String value) {
    final buffer = StringBuffer();
    for (var i = 0; i < value.length; i++) {
      if (i == 3 || i == 6) buffer.write('.');
      if (i == 9) buffer.write('-');
      buffer.write(value[i]);
    }
    return buffer.toString();
  }

  String _cnpj(String value) {
    final buffer = StringBuffer();
    for (var i = 0; i < value.length; i++) {
      if (i == 2 || i == 5) buffer.write('.');
      if (i == 8) buffer.write('/');
      if (i == 12) buffer.write('-');
      buffer.write(value[i]);
    }
    return buffer.toString();
  }
}

class CurrencyTextInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = AppFormatters.digitsOnly(newValue.text);
    if (digits.isEmpty) {
      return const TextEditingValue(
        text: 'R\$ 0,00',
        selection: TextSelection.collapsed(offset: 7),
      );
    }
    final cents = int.parse(digits);
    final value = cents / 100;
    final text = AppFormatters.currency(value);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
