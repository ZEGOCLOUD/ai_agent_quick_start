import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:zego_express_engine/zego_express_engine.dart';

import '../audio/subtitles/protocol/message_command.dart';
import '../audio/subtitles/protocol/message_dispatcher.dart';
import '../audio/subtitles/protocol/message_protocol.dart';
import '../audio/subtitles/view/model.dart';
import '../audio/subtitles/view/view.dart';
import '../server/ai_agent_service.dart';
import 'video_call_agent.dart';

class ZegoVideoPage extends StatefulWidget {
  const ZegoVideoPage({super.key});

  @override
  State<ZegoVideoPage> createState() => _ZegoVideoPageState();
}

class _ZegoVideoPageState extends State<ZegoVideoPage> {
  static const _cameraChannel = MethodChannel('quickstart/camera');
  final _service = ZegoAIAgentService();
  final _subtitles = ZegoSubtitlesViewModel();
  late final _call = _service.createVideoCall();
  StreamSubscription<ZegoSubtitlesMessageProtocol>? _subscription;
  Future<void>? _rtcSetup;
  Future<void>? _rtcClose;
  Widget? _preview;
  int? _previewId;
  String? _agentUserId;
  String _agentStatus = 'Idle';
  bool _initialized = false;
  bool _connecting = true;
  bool _closing = false;
  bool _changingDevice = false;
  bool _showInfo = false;
  bool _microphoneOn = true;
  bool _cameraOn = true;
  bool _frontCamera = true;
  bool _canSwitch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closing) unawaited(_connect());
    });
  }

  Future<void> _connect() async {
    try {
      final granted =
          await [Permission.microphone, Permission.camera].request();
      if (!mounted || _closing) return;
      if (granted.values.any((permission) => !permission.isGranted)) {
        await _finish('视频通话需要摄像头和麦克风权限。');
        return;
      }

      final cameras =
          await _cameraChannel.invokeMapMethod<String, bool>('positions');
      if (!mounted || _closing) return;
      final hasFront = cameras?['front'] == true;
      final hasBack = cameras?['back'] == true;
      if (!hasFront && !hasBack) {
        await _finish('没有可用的摄像头。');
        return;
      }

      _frontCamera = hasFront;
      _canSwitch = hasFront && hasBack;
      _subscription =
          ZegoSubtitlesMessageDispatcher().messageStream.listen(_onRoomMessage);
      _rtcSetup = _prepareRtc();
      await _rtcSetup;
      if (!mounted || _closing) return;

      final agentUserId = await _service.startVideoCall(_call);
      if (!mounted || _closing) return;
      setState(() {
        _agentUserId = agentUserId;
        _connecting = false;
      });
    } catch (error) {
      debugPrint('启动视频通话失败: $error');
      if (mounted && !_closing) await _finish(error.toString());
    }
  }

  Future<void> _prepareRtc() async {
    await Future.any<void>([_service.previousCallCleanup, _call.cancelled]);
    if (_closing) return;
    await _service.init(video: true);
    _initialized = true;
    if (_closing) return;

    final preview = await ZegoExpressEngine.instance.createCanvasView((viewId) {
      _previewId = viewId;
    });
    if (_closing) return;
    final viewId = _previewId;
    if (preview == null || viewId == null) {
      throw const VideoCallStartError(-1, '创建摄像头预览失败');
    }
    setState(() => _preview = preview);

    await _service.publishVideoCall(
      _call,
      viewId,
      _frontCamera,
      () => unawaited(_finish('Connection lost.')),
    );
  }

  Future<void> _finish([String? message]) async {
    if (_closing) return;
    _closing = true;
    await _releaseRtc();
    if (!mounted) return;
    if (message != null) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Video Call'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _releaseRtc() => _rtcClose ??= _closeRtc();

  Future<void> _closeRtc() async {
    // 关闭 RTC 不依赖业务 HTTP 请求完成，迟到的实例由当前通话对象补停。
    unawaited(_call.cancel());
    try {
      await _rtcSetup;
    } catch (error) {
      debugPrint('连接流程已结束: $error');
    }
    if (!_initialized) return;

    try {
      await _service.stopVideoTransport(_previewId);
    } catch (error) {
      debugPrint('释放视频通话资源失败: $error');
    }
  }

  void _onRoomMessage(ZegoSubtitlesMessageProtocol message) {
    if (!mounted || _closing) return;
    switch (message.cmdType) {
      case ZegoSubtitlesMessageCommand.asrText:
        _subtitles.handleRecvAsrMessage(message);
        break;
      case ZegoSubtitlesMessageCommand.llmText:
        _subtitles.handleRecvLLMMessage(message);
        break;
      case ZegoSubtitlesMessageCommand.agentStatus:
        const statuses = {
          0: 'Idle',
          1: 'Listening',
          2: 'Thinking',
          3: 'Speaking'
        };
        final status = statuses[message.data['Status']];
        if (status != null) setState(() => _agentStatus = status);
        break;
      default:
        break;
    }
  }

  Future<void> _changeDevice(
      Future<void> Function() apply, VoidCallback update) async {
    if (_closing || _changingDevice) return;
    setState(() => _changingDevice = true);
    try {
      await apply();
      if (mounted && !_closing) setState(update);
    } catch (error) {
      debugPrint('更新通话设备失败: $error');
      if (mounted && !_closing) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('更新通话设备失败')));
      }
    } finally {
      if (mounted && !_closing) setState(() => _changingDevice = false);
    }
  }

  @override
  void dispose() {
    _closing = true;
    unawaited(_subscription?.cancel());
    _subtitles.historyNotifier.dispose();
    unawaited(_releaseRtc());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_finish());
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Video Call',
                            style: TextStyle(
                                fontSize: 20, fontWeight: FontWeight.bold)),
                        TextButton.icon(
                          onPressed: () =>
                              setState(() => _showInfo = !_showInfo),
                          icon: const Icon(Icons.info_outline),
                          label: const Text('Info'),
                        ),
                      ],
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xfff2f7ff),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Agent • $_agentStatus',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xff2254b8))),
                            const Text('Show something and ask me.'),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(child: _buildPreview()),
                    const SizedBox(height: 8),
                    _buildControls(),
                    if (!_canSwitch)
                      const Text(
                        'Switch Camera is unavailable on this device.',
                        style: TextStyle(fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                    Align(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xffd93d4a),
                          minimumSize: const Size(220, 44),
                        ),
                        onPressed: _finish,
                        child: const Text('End Call'),
                      ),
                    ),
                  ],
                ),
              ),
              if (_connecting)
                ColoredBox(
                  color: Colors.white,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        const Text('Connecting...'),
                        TextButton(
                            onPressed: _finish, child: const Text('Cancel')),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreview() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: ColoredBox(
        color: const Color(0xffe9eef5),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(child: AspectRatio(aspectRatio: 9 / 16, child: _preview)),
            if (!_cameraOn)
              const ColoredBox(
                color: Color(0xffe9eef5),
                child: Center(child: Text('Your camera is off.')),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                widthFactor: 1,
                heightFactor: .5,
                child: ZegoSubtitlesView(
                    model: _subtitles, showsSpeakerNames: true),
              ),
            ),
            if (_showInfo)
              Align(
                alignment: Alignment.topCenter,
                child: FractionallySizedBox(
                  heightFactor: .5,
                  widthFactor: 1,
                  child: Card(
                    color: const Color(0xfff2f7ff),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(10),
                      child: SelectableText(
                        'room_id: ${_service.getRoomId()}\n'
                        'user_id: ${_service.getUserId()}\n'
                        'user_stream_id: ${_service.getUserStreamId()}\n'
                        'agent_user_id: ${_agentUserId ?? '—'}',
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls() {
    final engine = ZegoExpressEngine.instance;
    final nextMicrophoneOn = !_microphoneOn;
    final nextCameraOn = !_cameraOn;
    final nextFrontCamera = !_frontCamera;
    return Row(
      children: [
        Expanded(
          child: TextButton(
            onPressed: _changingDevice
                ? null
                : () => _changeDevice(
                      () => engine.muteMicrophone(!nextMicrophoneOn),
                      () => _microphoneOn = nextMicrophoneOn,
                    ),
            child: Text(_microphoneOn ? 'Mic On' : 'Mic Off'),
          ),
        ),
        Expanded(
          child: TextButton(
            onPressed: _changingDevice
                ? null
                : () => _changeDevice(
                      () => engine.enableCamera(nextCameraOn),
                      () => _cameraOn = nextCameraOn,
                    ),
            child: Text(_cameraOn ? 'Camera On' : 'Camera Off'),
          ),
        ),
        Expanded(
          flex: 2,
          child: TextButton(
            onPressed: !_canSwitch || !_cameraOn || _changingDevice
                ? null
                : () => _changeDevice(
                      () => engine.useFrontCamera(nextFrontCamera),
                      () => _frontCamera = nextFrontCamera,
                    ),
            child: const Text('Switch Camera'),
          ),
        ),
      ],
    );
  }
}
