import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:typki/core/anki/ankiconnect.dart';
import 'package:typki/core/anki/fake_anki.dart';

void main() {
  late FakeAnkiConnect fake;

  setUp(() async => fake = await FakeAnkiConnect.start());
  tearDown(() => fake.close());

  test('requests say how long they are, which AnkiConnect needs to read them', () async {
    final gateway = AnkiConnectGateway(url: fake.url);
    expect(await gateway.version(), apiVersion);
  });

  test('the fake, like AnkiConnect, does not read a chunked request', () async {
    final client = HttpClient();
    addTearDown(client.close);
    final request = await client.postUrl(Uri.parse(fake.url));
    request.add(utf8.encode(jsonEncode({'action': 'version', 'version': apiVersion})));
    final reply = await (await request.close()).transform(utf8.decoder).join();
    expect(reply, ankiConnectGreeting);
  });
}
