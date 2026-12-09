import 'dart:async';

import '../server/http_utils.dart';

class VideoCallStartError implements Exception {
  const VideoCallStartError(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => '$message ($code)';
}

class VideoCallAgent {
  VideoCallAgent(this._stop);

  final Future<void> Function(String instanceId) _stop;
  final _cancelled = Completer<void>();
  bool _publishing = false;
  bool _firstVideoFrameSent = false;
  String? _instanceId;

  bool get isCancelled => _cancelled.isCompleted;
  Future<void> get cancelled => _cancelled.future;

  bool markPublishing() {
    _publishing = true;
    return _firstVideoFrameSent;
  }

  bool markFirstVideoFrame() {
    _firstVideoFrameSent = true;
    return _publishing;
  }

  Future<({String streamId, String? userId})?> receiveStart(
    Future<HttpResponse<Map<String, dynamic>>> request,
  ) async {
    final response = await request;
    if (!response.isSuccess) {
      if (isCancelled) return null;
      throw VideoCallStartError(response.code, response.message);
    }

    final data = response.data;
    final instanceId = _readId(data?['agent_instance_id']);
    if (isCancelled) {
      // 关闭页面后，仍要释放请求刚创建的实例。
      if (instanceId != null) await _stop(instanceId);
      return null;
    }

    _instanceId = instanceId;
    final streamId = _readId(data?['agent_stream_id']);
    if (instanceId == null || streamId == null) {
      await cancel();
      throw const VideoCallStartError(-1, '视频通话响应缺少有效的实例或流 ID');
    }

    return (streamId: streamId, userId: _readId(data?['agent_user_id']));
  }

  Future<void> cancel() async {
    if (isCancelled) return;
    _cancelled.complete();
    final instanceId = _instanceId;
    _instanceId = null;
    if (instanceId != null) await _stop(instanceId);
  }

  String? _readId(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : null;
}
