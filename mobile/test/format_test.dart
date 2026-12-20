import 'package:dpb_field/core/utils/format.dart';
import 'package:dpb_field/core/widgets/form_fields.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fmtNumber keeps integer zeros and trims fractional zeros', () {
    expect(fmtNumber(2400), '2,400');
    expect(fmtNumber('2400.000'), '2,400');
    expect(fmtNumber(215.278), '215.278');
    expect(fmtNumber('12.500'), '12.5');
    expect(fmtNumber(100000), '1,00,000');
    expect(fmtNumber(null), '—');
  });

  test('textFrom renders server decimals for editing', () {
    expect(textFrom('40.000'), '40');
    expect(textFrom('12.500'), '12.5');
    expect(textFrom(100), '100');
    expect(textFrom(null), '');
  });
}
