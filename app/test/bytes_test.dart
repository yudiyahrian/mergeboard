import 'package:flutter_test/flutter_test.dart';
import 'package:mergeboard/core/bytes.dart';

void main() {
  test('everything that is written can be read again', () {
    const numbers = [0, 1, 127, 128, 300, 0xffffffff, 0x100000000, 0xfffffffffffff];
    final to = ByteWriter()..flag(true);
    for (final number in numbers) {
      to
        ..number(number)
        ..integer(number)
        ..integer(-number);
    }
    to
      ..point(const Offset(-12.5, 0.125))
      ..text('Sup panas 🍜')
      ..byte(7);
    final from = ByteReader(to.take());
    expect(from.flag(), isTrue);
    for (final number in numbers) {
      expect([from.number(), from.integer(), from.integer()], [number, number, -number]);
    }
    expect(from.point(), const Offset(-12.5, 0.125));
    expect(from.text(), 'Sup panas 🍜');
    expect(from.rest(), [7]);
  });

  test('a message that ends too early is an error', () {
    final cut = ByteWriter()
      ..number(9)
      ..byte(65);
    expect(() => ByteReader(cut.take()).text(), throwsRangeError);
    expect(() => ByteReader((ByteWriter()..byte(200)).take()).number(), throwsRangeError);
  });
}
