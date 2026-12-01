import 'package:flutter_test/flutter_test.dart';
import 'package:protonify/update_service.dart';

void main() {
  test('isNewer compares dotted versions numerically', () {
    expect(UpdateService.isNewer('1.2.1', '1.2.0'), isTrue);
    expect(UpdateService.isNewer('1.10.0', '1.9.2'), isTrue);
    expect(UpdateService.isNewer('2.0', '1.9.9'), isTrue);
    expect(UpdateService.isNewer('1.2.0', '1.2.0'), isFalse);
    expect(UpdateService.isNewer('1.2', '1.2.0'), isFalse);
    expect(UpdateService.isNewer('1.1.9', '1.2.0'), isFalse);
    expect(UpdateService.isNewer('1.2.0+4', '1.2.0+3'), isFalse);
    expect(UpdateService.isNewer('garbage', '1.2.0'), isFalse);
    expect(UpdateService.isNewer('', '1.2.0'), isFalse);
  });
}
