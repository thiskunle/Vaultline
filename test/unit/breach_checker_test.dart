import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vaultline/security/breach_checker.dart';

void main() {
  test('SHA-1 of "password" (well-known value)', () {
    expect(BreachChecker.sha1Hex('password'), '5BAA61E4C9B93F3F0682250B6CF8331B7EE68FD8');
  });

  test('only the 5-character hash prefix is sent; padding is requested', () async {
    const secret = 'Zq7-unique-test-secret';
    final hash = BreachChecker.sha1Hex(secret);
    late http.Request seen;
    final checker = BreachChecker(
      client: MockClient((req) async {
        seen = req;
        return http.Response('${hash.substring(5)}:3\r\n0018A45C4D1DEF81644B54AB7F969B88D65:0\r\n', 200);
      }),
    );
    expect(await checker.timesSeen(secret), 3);
    expect(seen.url.toString(), 'https://api.pwnedpasswords.com/range/${hash.substring(0, 5)}');
    expect(seen.headers['Add-Padding'], 'true');
    final everythingSent = '${seen.url} ${seen.headers} ${seen.body}';
    expect(everythingSent, isNot(contains(secret)));
    expect(everythingSent, isNot(contains(hash.substring(5))), reason: 'the hash suffix stays on the device');
  });

  test('a known breached password ("password") is counted', () async {
    final checker = BreachChecker(
      client: MockClient((_) async => http.Response('1E4C9B93F3F0682250B6CF8331B7EE68FD8:9659365', 200)),
    );
    expect(await checker.timesSeen('password'), 9659365);
  });

  test('not found, padding entries and lowercase suffixes', () async {
    // The real suffix appears only as a padding line (count 0): not breached.
    final padded = BreachChecker(
      client: MockClient((_) async => http.Response('1E4C9B93F3F0682250B6CF8331B7EE68FD8:0\nAAAA:5\n', 200)),
    );
    expect(await padded.timesSeen('password'), 0);
    final lower = BreachChecker(
      client: MockClient((_) async => http.Response('1e4c9b93f3f0682250b6cf8331b7ee68fd8:42', 200)),
    );
    expect(await lower.timesSeen('password'), 42);
    final none = BreachChecker(client: MockClient((_) async => http.Response('', 200)));
    expect(await none.timesSeen('kq7mzt2w-unique'), 0);
  });

  test('network and server errors become a clear exception', () async {
    final offline = BreachChecker(client: MockClient((_) async => throw http.ClientException('no network')));
    expect(offline.timesSeen('x'), throwsA(isA<BreachCheckException>()));
    final server = BreachChecker(client: MockClient((_) async => http.Response('', 503)));
    expect(
      server.timesSeen('x'),
      throwsA(isA<BreachCheckException>().having((e) => e.message, 'message', contains('503'))),
    );
  });
}
