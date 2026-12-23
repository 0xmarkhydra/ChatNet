import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_density.dart';

void main() {
  test('IA-003 density levels match the design spec', () {
    expect(SocoDensity.compact.rowHeight, 56);
    expect(SocoDensity.balanced.rowHeight, 68);
    expect(SocoDensity.comfortable.rowHeight, 80);
  });

  test('IA-003 stored value falls back to balanced', () {
    expect(densityFromStorage('compact'), SocoDensity.compact);
    expect(densityFromStorage('comfortable'), SocoDensity.comfortable);
    expect(densityFromStorage(null), SocoDensity.balanced);
    expect(densityFromStorage('unknown'), SocoDensity.balanced);
  });
}
