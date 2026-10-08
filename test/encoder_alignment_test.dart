import 'package:flutter_test/flutter_test.dart';
import 'package:videobooth/services/media_engine.dart';

void main() {
  test('accepts exact output and declared encoder alignment only', () {
    expect(matchesEncoderDimension(1080, 1080, 1), isTrue);
    expect(matchesEncoderDimension(1088, 1080, 16), isTrue);
    expect(matchesEncoderDimension(1920, 1920, 16), isTrue);
    expect(matchesEncoderDimension(1088, 1080, 1), isFalse);
    expect(matchesEncoderDimension(1088, 1080, 2), isFalse);
    expect(matchesEncoderDimension(1088, 1080, 0), isFalse);
    expect(matchesEncoderDimension(1088, 1080, 9), isFalse);
    expect(matchesEncoderDimension(1088, 1080, 128), isFalse);
    expect(matchesEncoderDimension(1072, 1080, 16), isFalse);
    expect(matchesEncoderDimension(1104, 1080, 16), isFalse);
    expect(matchesEncoderDimension(720, 1080, 16), isFalse);
  });
}
