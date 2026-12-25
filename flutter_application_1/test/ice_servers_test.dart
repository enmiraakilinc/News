import 'package:flutter_application_1/features/calls/ice_servers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test('TURN entries are added after STUN; failures keep STUN only', () async {
    final servers = await callIceServers(
      request: () async => http.Response(
        '{"iceServers":[{"urls":["turn:x"],"username":"u","credential":"c"}]}',
        200,
      ),
    );
    expect(servers, hasLength(2));
    expect(servers.last['credential'], 'c');
    for (final response in [
      http.Response('', 404),
      http.Response('bozuk', 200),
    ]) {
      expect(await callIceServers(request: () async => response), hasLength(1));
    }
  });
}
