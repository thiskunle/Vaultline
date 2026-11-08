import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Thrown when the breach service can't be reached or answers badly.
class BreachCheckException implements Exception {
  const BreachCheckException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Checks a password against Have I Been Pwned's Pwned Passwords using the
/// k-anonymity range API: only the first 5 hex characters of the password's
/// SHA-1 hash leave the device. The service returns every leaked hash suffix
/// with that prefix, and the match happens here. "Add-Padding" asks for
/// decoy entries so even the size of the response reveals nothing.
class BreachChecker {
  BreachChecker({http.Client? client, Uri? endpoint})
    : _client = client ?? http.Client(),
      _endpoint = endpoint ?? Uri.parse('https://api.pwnedpasswords.com/range/');

  final http.Client _client;
  final Uri _endpoint;

  static String sha1Hex(String password) => sha1.convert(utf8.encode(password)).toString().toUpperCase();

  /// How many times the password appears in known breaches (0 = not found).
  Future<int> timesSeen(String password) async {
    final hash = sha1Hex(password);
    final prefix = hash.substring(0, 5);
    final suffix = hash.substring(5);
    final http.Response response;
    try {
      response = await _client
          .get(
            _endpoint.resolve(prefix),
            headers: const {'Add-Padding': 'true', 'User-Agent': 'Vaultline (github.com/thiskunle/Vaultline)'},
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {
      throw const BreachCheckException('Couldn’t reach the breach service. Check your connection and try again.');
    }
    if (response.statusCode != 200) {
      throw BreachCheckException('The breach service answered with an error (${response.statusCode}).');
    }
    for (final line in const LineSplitter().convert(response.body)) {
      final parts = line.trim().split(':');
      if (parts.length == 2 && parts[0].toUpperCase() == suffix) {
        // Padding entries have a count of 0, so they never count as a match.
        return int.tryParse(parts[1].trim()) ?? 0;
      }
    }
    return 0;
  }
}
