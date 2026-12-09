import 'dart:async';

import 'package:ai_agent_quickstart_flutter/server/http_utils.dart';
import 'package:ai_agent_quickstart_flutter/video/video_call_agent.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

HttpResponse<Map<String, dynamic>> started({
  Object? streamId = 'agent-stream',
}) =>
    HttpResponse(
      code: 0,
      message: 'success',
      data: {'agent_instance_id': 'instance', 'agent_stream_id': streamId},
    );

void main() {
  test('推流成功和首帧已发送缺一不可，事件可以反序到达', () {
    final publishingFirst = VideoCallAgent((_) async {});
    expect(publishingFirst.markPublishing(), isFalse);
    expect(publishingFirst.markFirstVideoFrame(), isTrue);

    final frameFirst = VideoCallAgent((_) async {});
    expect(frameFirst.markFirstVideoFrame(), isFalse);
    expect(frameFirst.markPublishing(), isTrue);
  });

  test('HTTP 500 保留业务错误，业务码为零时仍然按 HTTP 失败处理', () async {
    final responses = [
      http.Response(
        '{"code":8123,"message":"创建实例失败"}',
        500,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
      http.Response('{"code":0,"message":"success"}', 500),
    ];
    await http.runWithClient(() async {
      final rejected = await HttpUtil.post<Map<String, dynamic>>(
        'https://example.test/api/start-video',
        fromJson: (json) => json,
      );
      expect(rejected.code, 8123);
      expect(rejected.message, '创建实例失败');
      final inconsistent = await HttpUtil.post<Map<String, dynamic>>(
        'https://example.test/api/start-video',
        fromJson: (json) => json,
      );
      expect(inconsistent.code, 500);
    }, () => MockClient((_) async => responses.removeAt(0)));
  });

  test('HTTP 成功但业务拒绝时保留原错误码和消息', () async {
    final stopped = <String>[];
    final call = VideoCallAgent((id) async => stopped.add(id));
    final response = HttpResponse<Map<String, dynamic>>(
      code: 410001025,
      message: 'Agent rejected',
    );

    await expectLater(
      call.receiveStart(Future.value(response)),
      throwsA(isA<VideoCallStartError>()
          .having((error) => error.code, 'code', 410001025)
          .having((error) => error.message, 'message', 'Agent rejected')),
    );
    expect(stopped, isEmpty);
  });

  test('取消后迟到的成功响应只停止原实例一次', () async {
    final stopped = <String>[];
    final call = VideoCallAgent((id) async => stopped.add(id));
    final pending = Completer<HttpResponse<Map<String, dynamic>>>();
    final result = call.receiveStart(pending.future);
    await call.cancel();
    pending.complete(started());

    expect(await result, isNull);
    await call.cancel();
    expect(stopped, ['instance']);
  });

  test('缺少有效拉流 ID 时报告错误并释放已创建实例', () async {
    final stopped = <String>[];
    final call = VideoCallAgent((id) async => stopped.add(id));

    await expectLater(
      call.receiveStart(Future.value(started(streamId: 123))),
      throwsA(isA<VideoCallStartError>()),
    );
    expect(stopped, ['instance']);
  });

  test('通话正常结束时停止当前实例一次', () async {
    final stopped = <String>[];
    final call = VideoCallAgent((id) async => stopped.add(id));

    expect((await call.receiveStart(Future.value(started())))?.streamId,
        'agent-stream');
    await call.cancel();
    await call.cancel();
    expect(stopped, ['instance']);
  });
}
