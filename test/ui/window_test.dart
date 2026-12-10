import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:typki/platform/window.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('typki/window');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'state' => {'maximized': false, 'cornerRadius': 10, 'frostAvailable': true},
        'setFrost' => call.arguments,
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// Sends [method] from the runner to the app, as the window would.
  Future<void> fromRunner(String method, [Object? arguments]) => messenger.handlePlatformMessage(
    channel.name,
    const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)),
    (_) {},
  );

  test('learns whether the desktop can blur, and frosts on request', () async {
    final window = AppWindow();
    addTearDown(window.dispose);
    await window.connect();
    expect(window.state.frostAvailable, isTrue);
    expect(window.state.cornerRadius, 10);
    await window.setFrost(true);
    expect(window.frosted, isTrue);
    await window.setFrost(false);
    expect(window.frosted, isFalse);
  });

  test('closing from the desktop asks the app to save first', () async {
    var saved = false;
    final window = AppWindow(onCloseRequested: () async => saved = true);
    addTearDown(window.dispose);
    await fromRunner('closeRequested');
    expect(saved, isTrue);
    expect(calls.map((call) => call.method), isNot(contains('close')));
  });

  test('without a save hook, closing from the desktop just closes', () async {
    final window = AppWindow();
    addTearDown(window.dispose);
    await fromRunner('closeRequested');
    expect(calls.map((call) => call.method), contains('close'));
  });

  test('with no runner, as in tests, requests do nothing', () async {
    messenger.setMockMethodCallHandler(channel, null);
    final window = AppWindow();
    addTearDown(window.dispose);
    await window.setFrost(true);
    expect(window.frosted, isFalse);
  });
}
