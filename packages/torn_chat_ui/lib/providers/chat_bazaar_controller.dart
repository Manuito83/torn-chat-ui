import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';

import '../models/chat_bazaar_sources.dart';
import '../models/chat_source_brake.dart';
import 'chat_stats_host.dart';

const _source = 'torn_v1';

bool _never() => false;

void _reportBrake(ChatStatsHost stats, String source, String reason) {
  if (Platform.isWindows) return;
  stats.reportNonFatal(
    'Chat bazaar source $source braked: $reason (https://api.torn.com/user/<id>?selections=bazaar)',
    '',
  );
}

/// Bazaar state per seller, null if unknown
class ChatBazaarController extends GetxController {
  ChatBazaarController({
    required this.fetch,
    ChatStatsHost stats = const NoopChatStatsHost(),
    void Function(String source, String reason)? report,
    this.now = DateTime.now,
    this.busy = _never,
    this.timeout = const Duration(seconds: 8),
  }) : report = report ?? ((source, reason) => _reportBrake(stats, source, reason));

  static const Duration _life = Duration(minutes: 5);
  static const Duration _failLife = Duration(minutes: 2);
  static const int _maxEntries = 400;

  final Future<({Map<String, dynamic>? data, int? errorId})> Function(int sellerId) fetch;
  final void Function(String source, String reason) report;
  final DateTime Function() now;
  final bool Function() busy;
  final Duration timeout;

  final Map<int, (DateTime, ChatBazaarState?)> _known = {};
  final Map<int, Future<ChatBazaarState?>> _loading = {};
  ChatBrake _brake = const ChatBrake();
  int _generation = 0;

  Future<ChatBazaarState?> state(int sellerId) {
    final hit = _known[sellerId];
    if (hit != null && now().isBefore(hit.$1)) return Future.value(hit.$2);
    final generation = _generation;
    return _loading[sellerId] ??= _ask(sellerId, generation).whenComplete(() {
      if (generation == _generation) _loading.remove(sellerId);
    });
  }

  Future<ChatBazaarState?> _ask(int sellerId, int generation) async {
    if (_brake.blocks(now()) || busy()) return null;
    final failuresBefore = _brake.failures;
    ChatBazaarState? result;
    String? fault;
    try {
      final response = await fetch(sellerId).timeout(timeout);
      if (response.errorId case final errorId?) {
        if (chatBazaarSourceFault(errorId)) {
          fault = switch (errorId) {
            100 => 'timeout',
            0 => 'no connection',
            _ => 'torn error $errorId',
          };
        }
      } else {
        final read = chatBazaarState(response.data);
        if (read == ChatBazaarState.unknown) {
          fault = 'unexpected reply';
        } else {
          result = read;
        }
      }
    } on TimeoutException {
      fault = 'timeout';
    } catch (e) {
      fault = 'exception ${e.runtimeType}';
    }
    if (generation != _generation) return result;

    if (result != null) {
      _brake = const ChatBrake();
    } else if (fault != null && _brake.failures == failuresBefore) {
      // Parallel failures count once
      _brake = _brake.failed(now());
      if (_brake.persistent) {
        try {
          report(_source, fault);
        } catch (_) {}
      }
    }
    _known[sellerId] = (now().add(result == null ? _failLife : _life), result);
    while (_known.length > _maxEntries) {
      _known.remove(_known.keys.first);
    }
    return result;
  }

  /// Drops the old account's data
  void forget() {
    _generation++;
    _known.clear();
    _loading.clear();
  }
}
