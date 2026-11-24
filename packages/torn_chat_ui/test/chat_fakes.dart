import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/testing/chat_fakes.dart';

export 'package:torn_chat_ui/testing/chat_fakes.dart';

void useTempPathProvider() {
  final temp = FakeTempPathDir();
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    temp.create();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      FakeTempPathDir.channel,
      temp.answer,
    );
  });
  tearDownAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      FakeTempPathDir.channel,
      null,
    );
    temp.delete();
  });
}
