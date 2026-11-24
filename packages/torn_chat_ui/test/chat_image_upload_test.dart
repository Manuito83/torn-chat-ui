import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:torn_chat_ui/providers/chat_backup.dart';
import 'package:torn_chat_ui/providers/chat_image_upload.dart';
import 'package:torn_chat_ui/providers/chat_prefs.dart';
import 'package:torn_chat_ui/providers/chat_prefs_store.dart';

import 'chat_fakes.dart';

class _Recorder implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    await requestStream?.drain<void>();
    final isCatbox = options.uri.host == 'catbox.moe';
    return ResponseBody.fromString(
      isCatbox
          ? 'https://files.catbox.moe/a.png'
          : jsonEncode({
              'data': {'url': 'https://i.ibb.co/a.png', 'link': 'https://i.imgur.com/a.png'},
            }),
      200,
      headers: {
        Headers.contentTypeHeader: [isCatbox ? Headers.textPlainContentType : Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  useTempPathProvider();
  late MemoryChatPrefsStore store;
  setUp(() => store = MemoryChatPrefsStore());

  group('expiration', () {
    Future<RequestOptions> sent(ChatImageHost host, int expiration) async {
      final recorder = _Recorder();
      final uploads = ChatImageUpload(dio: Dio()..httpClientAdapter = recorder);
      await uploads.upload(host, Uint8List(4), 'a.png', 'k', expiration: expiration);
      return recorder.requests.single;
    }

    test('sent to ImgBB in seconds', () async {
      for (final seconds in ChatPrefs.imgbbExpirationOptions.where((s) => s > 0)) {
        expect((await sent(ChatImageHost.imgbb, seconds)).uri.queryParameters['expiration'], '$seconds');
      }
    });

    test('not sent with never', () async {
      expect((await sent(ChatImageHost.imgbb, 0)).uri.queryParameters.keys, ['key']);
    });

    test('not sent to other services', () async {
      expect((await sent(ChatImageHost.catbox, 86400)).uri.queryParameters, isEmpty);
      expect((await sent(ChatImageHost.imgur, 86400)).uri.queryParameters, isEmpty);
    });
  });

  group('saved value', () {
    Future<ChatPrefs> loaded() async {
      final prefs = ChatPrefs(store);
      addTearDown(prefs.dispose);
      await prefs.load();
      return prefs;
    }

    test('defaults to never and survives a restart', () async {
      final prefs = await loaded();
      expect(prefs.imgbbExpiration, 0);
      prefs.setImgbbExpiration(604800);
      await Future<void>.delayed(Duration.zero);
      expect((await loaded()).imgbbExpiration, 604800);
    });

    test('service: imgbb when nothing is saved, imgur kept with a Client-ID', () async {
      expect((await loaded()).imageHost, ChatImageHost.imgbb);

      await store.setChatImgurClientId('fake-client-id');
      expect((await loaded()).imageHost, ChatImageHost.imgur);

      await store.setChatImageHost('catbox');
      expect((await loaded()).imageHost, ChatImageHost.catbox);

      store.values.clear();
      await store.setChatImageHost('imgur');
      expect((await loaded()).imageHost, ChatImageHost.imgur);

      await store.setChatImageHost('gone');
      expect((await loaded()).imageHost, ChatImageHost.imgbb);
    });

    test('a value outside the options is ignored', () async {
      final prefs = await loaded();
      prefs.setImgbbExpiration(30);
      expect(prefs.imgbbExpiration, 0);
    });

    test('an old backup without the new values changes nothing', () {
      final prefs = ChatPrefs(store)
        ..setImgbbExpiration(604800)
        ..setImageHost(ChatImageHost.catbox);
      addTearDown(prefs.dispose);
      prefs.applyBackup(ChatBackup.parse(jsonEncode({'version': 1, 'prefs': {}})), replace: true);
      expect(prefs.imgbbExpiration, 604800);
      expect(prefs.imageHost, ChatImageHost.catbox);
    });

    test('backup', () {
      String backup(Object? value) => jsonEncode({'version': 1, 'prefs': {'imgbbExpiration': value}});
      final source = ChatPrefs(store)..setImgbbExpiration(2592000);
      addTearDown(source.dispose);
      final saved = (jsonDecode(ChatBackup.export(source, DateTime.utc(2026))) as Map)['prefs'] as Map;
      expect(saved['imgbbExpiration'], 2592000);

      final target = ChatPrefs(store);
      addTearDown(target.dispose);
      target.applyBackup(ChatBackup.parse(backup(2592000)), replace: true);
      expect(target.imgbbExpiration, 2592000);
      target.applyBackup(ChatBackup.parse(backup(45)), replace: true);
      expect(target.imgbbExpiration, 2592000);
    });
  });
}
