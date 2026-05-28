import 'package:flutter_test/flutter_test.dart';
import 'package:servicopro_os/utils/app_formatters.dart';

void main() {
  test('formata moeda brasileira', () {
    expect(AppFormatters.currency(123.45), contains('123,45'));
  });
}
