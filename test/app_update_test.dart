import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/core/services/app_update_service.dart';

void main() {
  test('compareSemver and isNewerVersion handle standard and prefixed versions', () {
    expect(compareSemver('1.1.0', '1.1.0'), 0);
    expect(isNewerVersion('1.1.1', '1.1.0'), isTrue);
    expect(isNewerVersion('v1.2.0', '1.1.9'), isTrue);
    expect(isNewerVersion('2.0.0', '1.9.9'), isTrue);
    expect(isNewerVersion('1.0.9', '1.1.0'), isFalse);
    expect(isNewerVersion('1.1.0+5', '1.1.0'), isFalse);
  });
}
