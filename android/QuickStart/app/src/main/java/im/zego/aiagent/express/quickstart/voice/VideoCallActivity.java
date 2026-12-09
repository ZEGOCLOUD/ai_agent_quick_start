package im.zego.aiagent.express.quickstart.voice;

import android.Manifest;
import android.content.pm.PackageManager;
import android.graphics.PorterDuff;
import android.graphics.drawable.Drawable;
import android.hardware.camera2.CameraAccessException;
import android.hardware.camera2.CameraManager;
import android.os.Bundle;
import android.text.TextUtils;
import android.util.Log;
import android.view.TextureView;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import androidx.activity.result.ActivityResultCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.annotation.Nullable;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.content.ContextCompat;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;
import im.zego.aiagent.express.quickstart.Constant;
import im.zego.aiagent.express.quickstart.R;
import im.zego.aiagent.express.quickstart.util.ExpressHelper;
import im.zego.aiagent.express.quickstart.util.HttpHelper;
import im.zego.aiagent.express.quickstart.util.QuickStartApi;
import im.zego.aiagent.express.quickstart.voice.AudioChatMessageParser.AudioChatAgentStatusMessage;
import im.zego.aiagent.express.quickstart.voice.AudioChatMessageParser.AudioChatMessage;
import im.zego.aiagent.express.quickstart.voice.AudioChatMessageParser.AudioChatMessageListListener;
import im.zego.zegoexpress.ZegoExpressEngine;
import im.zego.zegoexpress.callback.IZegoEventHandler;
import im.zego.zegoexpress.constants.ZegoRoomState;
import im.zego.zegoexpress.constants.ZegoViewMode;
import im.zego.zegoexpress.entity.ZegoCanvas;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * 视频通话：用户的摄像头画面作为 AI Agent 的视觉输入，Agent 以语音和字幕回复（无数字人画面）。
 * <p>
 * 与 {@link VoiceChatActivity} 的差异：进入页面即自动连接（麦克风和摄像头权限在进入时申请）；
 * 额外采集并推送摄像头画面；启动接口为 /api/start-video（业务后台会让 AI Agent 服务对用户视频流抽帧）。
 * <p>
 * 接口调用顺序：
 * <pre>
 * 1. initEngine()                    初始化 Express 引擎
 * 2. requestZegoToken()              GET  /api/zego-token      获取登录 token
 * 3. ExpressHelper.loginRoom()       登录 Express 房间（advancedConfig 与语音场景相同）
 * 4. 房间登录成功后，在 UI 线程依次：
 *    ├─ startCameraPreview()         开启本地预览和摄像头（必须在推流前）
 *    ├─ startPublishingStream()      推本地音视频流（含摄像头画面）
 *    └─ startVideoCall()             POST /api/start-video     启动支持图片输入的 Agent
 * 5. (拉 Agent 流，开始视频通话)
 *
 * 结束（End Call）：
 * 6. stop()                          POST /api/stop           停止 Agent + 销毁引擎
 * </pre>
 * 详见 README.md「核心流程」。
 */
public class VideoCallActivity extends AppCompatActivity {

    private static final String TAG = "VideoCallActivity";

    /** 视频通话需要的权限：麦克风 + 摄像头 */
    private static final String[] REQUIRED_PERMISSIONS = {
        Manifest.permission.RECORD_AUDIO, Manifest.permission.CAMERA
    };

    /** 尚未取得的会话字段在 Info 面板中的占位符 */
    private static final String VALUE_PLACEHOLDER = "—";

    private AudioChatMessageParser audioChatMessageParser = new AudioChatMessageParser();
    private TextView agentStatusView;
    private TextView agentUserIdValue;
    private TextView cameraOffTip;
    private String agent_instance_id; // 用于 stop
    private String agent_user_id; // Agent 在 RTC 房间内的用户 ID
    /** 是否已进入通话，引擎回调线程也会读取 */
    private volatile boolean inCall = false;
    private boolean micOn = true;
    private boolean cameraOn = true;
    private boolean usingFrontCamera = true;
    /** 登录成功后是否已开启过摄像头，切到后台 / 回到前台时据此判断是否需要处理摄像头；只在 UI 线程读写 */
    private boolean cameraStarted = false;

    /**
     * 引擎事件：房间消息（字幕 / Agent 状态）、房间状态
     */
    private final IZegoEventHandler engineEventHandler = new IZegoEventHandler() {

        @Override
        public void onRecvExperimentalAPI(String content) {
            super.onRecvExperimentalAPI(content);
            Log.d(TAG, "onRecvExperimentalAPI() called with: content = [" + content + "]");
            try {
                // 与语音通话相同：房间频道消息里携带字幕（cmd==3/4）和 Agent 状态（cmd==6）
                JSONObject json = new JSONObject(content);
                if (json.has("method") && json.getString("method")
                    .equals("liveroom.room.on_recive_room_channel_message")) {
                    JSONObject paramsObject = json.getJSONObject("params");
                    String msgContent = paramsObject.getString("msg_content");
                    audioChatMessageParser.parseAudioChatMessage(msgContent);
                }
            } catch (JSONException e) {
                e.printStackTrace();
            }
        }

        @Override
        public void onRoomStateUpdate(String roomID, ZegoRoomState state, int errorCode,
            JSONObject extendedData) {
            super.onRoomStateUpdate(roomID, state, errorCode, extendedData);
            // 通话中房间断开：提示后返回首页（本端主动结束时页面已在关闭，不会重复提示）
            if (state == ZegoRoomState.DISCONNECTED && inCall) {
                runOnUiThread(() -> {
                    if (!isPageGone()) {
                        Toast.makeText(VideoCallActivity.this, "Connection lost.", Toast.LENGTH_SHORT).show();
                        finish();
                    }
                });
            }
        }
    };

    private final ActivityResultLauncher<String[]> requestPermissionLauncher = registerForActivityResult(
        new ActivityResultContracts.RequestMultiplePermissions(), new ActivityResultCallback<Map<String, Boolean>>() {
            @Override
            public void onActivityResult(Map<String, Boolean> result) {
                if (hasCallPermissions()) {
                    startCall();
                } else {
                    // 与语音通话一致：权限被拒绝时提示并返回首页
                    Toast.makeText(VideoCallActivity.this, "please enable microphone and camera permission",
                        Toast.LENGTH_SHORT).show();
                    finish();
                }
            }
        });

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_video_call);
        initViews();
        if (hasCallPermissions()) {
            // 已授权时直接进入连接流程
            startCall();
        } else {
            requestPermissionLauncher.launch(REQUIRED_PERMISSIONS);
        }
    }

    /**
     * 初始化控件：浮层的系统栏内边距、Info 面板、通话控制、字幕
     */
    private void initViews() {
        // 系统栏内边距只加在浮层上：按钮和字幕避开系统栏，摄像头画面铺到屏幕边缘
        ViewCompat.setOnApplyWindowInsetsListener(findViewById(R.id.overlay), (v, insets) -> {
            Insets systemBars = insets.getInsets(WindowInsetsCompat.Type.systemBars());
            v.setPadding(systemBars.left, systemBars.top, systemBars.right, systemBars.bottom);
            return insets;
        });

        // Info 面板：只读的会话字段，使用代码中的原始名称 + 短英文说明；尚未取得的值显示 —
        LinearLayout infoPanel = findViewById(R.id.info_panel);
        addInfoRow(infoPanel, "room_id", "The room for this call.", Constant.room_id);
        addInfoRow(infoPanel, "user_id", "Your ID in the room.", Constant.user_id);
        addInfoRow(infoPanel, "user_stream_id", "Your audio and video stream.", Constant.user_stream_id);
        agentUserIdValue = addInfoRow(infoPanel, "agent_user_id", "The agent's ID in the room.",
            VALUE_PLACEHOLDER);
        findViewById(R.id.info_button).setOnClickListener(v -> {
            infoPanel.setVisibility(infoPanel.getVisibility() == View.VISIBLE ? View.GONE : View.VISIBLE);
        });

        agentStatusView = findViewById(R.id.agent_status);
        cameraOffTip = findViewById(R.id.camera_off_tip);
        Button micButton = findViewById(R.id.mic_button);
        Button cameraButton = findViewById(R.id.camera_button);
        Button switchCameraButton = findViewById(R.id.switch_camera_button);
        micButton.setOnClickListener(v -> {
            micOn = !micOn;
            ZegoExpressEngine.getEngine().muteMicrophone(!micOn);
            micButton.setText(micOn ? "Mic On" : "Mic Off");
        });
        cameraButton.setOnClickListener(v -> {
            cameraOn = !cameraOn;
            // 关闭摄像头后 Agent 不再收到新的画面，语音通话继续
            ZegoExpressEngine.getEngine().enableCamera(cameraOn);
            cameraButton.setText(cameraOn ? "Camera On" : "Camera Off");
            cameraOffTip.setVisibility(cameraOn ? View.GONE : View.VISIBLE);
        });
        switchCameraButton.setOnClickListener(v -> {
            usingFrontCamera = !usingFrontCamera;
            ZegoExpressEngine.getEngine().useFrontCamera(usingFrontCamera);
        });
        // 只有一个可用摄像头时禁用切换，并在按钮下方说明原因
        if (getCameraCount() < 2) {
            switchCameraButton.setEnabled(false);
            findViewById(R.id.switch_camera_reason).setVisibility(View.VISIBLE);
        }

        findViewById(R.id.end_call).setOnClickListener(v -> finish());
        // 连接期间允许取消，不用等到连接结束才能退出
        findViewById(R.id.cancel_button).setOnClickListener(v -> finish());

        // 字幕沿用语音通话的解析和列表控件，加上 You / Agent 前缀区分说话人
        AIChatListView messageList = findViewById(R.id.ai_chat_list);
        messageList.setSpeakerPrefixEnabled(true);
        // 字幕叠在摄像头画面上，Agent 默认的半透明气泡配黑字看不清，换成不透明背景
        messageList.setAgentBubbleBackground(R.drawable.rounded_im_other_overlay);
        audioChatMessageParser.setAudioChatMessageListListener(new AudioChatMessageListListener() {
            @Override
            public void onMessageListUpdated(List<AudioChatMessage> messagesList) {
                runOnUiThread(() -> {
                    if (!isPageGone()) {
                        messageList.onMessageListUpdated(messagesList);
                    }
                });
            }

            @Override
            public void onAudioChatStateUpdate(AudioChatAgentStatusMessage statusMessage) {
                if (statusMessage != null && statusMessage.data != null) {
                    updateAgentStatus(statusMessage.data.status);
                }
            }
        });
    }

    /**
     * 向 Info 面板添加一行字段
     *
     * @return 该行的值控件，便于后续更新
     */
    private TextView addInfoRow(LinearLayout infoPanel, String name, String description, String value) {
        View row = getLayoutInflater().inflate(R.layout.widget_video_call_info_item, infoPanel, false);
        ((TextView) row.findViewById(R.id.info_name)).setText(name);
        ((TextView) row.findViewById(R.id.info_desc)).setText(description);
        TextView valueView = row.findViewById(R.id.info_value);
        valueView.setText(value);
        infoPanel.addView(row);
        return valueView;
    }

    private boolean hasCallPermissions() {
        for (String permission : REQUIRED_PERMISSIONS) {
            if (ContextCompat.checkSelfPermission(this, permission) != PackageManager.PERMISSION_GRANTED) {
                return false;
            }
        }
        return true;
    }

    /**
     * @return 设备上的摄像头数量，获取失败时返回 0
     */
    private int getCameraCount() {
        CameraManager cameraManager = (CameraManager) getSystemService(CAMERA_SERVICE);
        try {
            return cameraManager.getCameraIdList().length;
        } catch (CameraAccessException e) {
            return 0;
        }
    }

    /**
     * 进入连接流程：初始化引擎 → 取 token → 登录房间 → 开启摄像头 → 推流 → 启动 Agent
     */
    private void startCall() {
        showLoading(true);
        ExpressHelper.initEngine(getApplication());
        ZegoExpressEngine.getEngine().setEventHandler(engineEventHandler);
        requestZegoToken();
    }

    /**
     * 开启本地摄像头预览和采集（默认使用前置摄像头），在 UI 线程调用。
     * HIGH_QUALITY_CHATROOM 场景下摄像头默认关闭，预览和推流都不会自动启动摄像头采集，需要显式开启；
     * 文档要求在推流前调用，否则推送的流只包含音频。
     * 预览区铺满整个页面，和默认采集画面（360×640）的比例通常不一致；用 ASPECT_FILL 等比裁剪填满，不留边。
     * 裁剪只影响本地预览，推给 Agent 的仍是完整画面。
     */
    private void startCameraPreview() {
        TextureView previewView = findViewById(R.id.preview);
        ZegoCanvas canvas = new ZegoCanvas(previewView);
        canvas.viewMode = ZegoViewMode.ASPECT_FILL;
        ZegoExpressEngine.getEngine().startPreview(canvas);
        ZegoExpressEngine.getEngine().enableCamera(true);
        cameraStarted = true;
    }

    /**
     * 向业务后台请求 token，用于 express 登录
     */
    private void requestZegoToken() {
        QuickStartApi.getZegoToken(Constant.user_id, new HttpHelper.HttpCallback() {
            @Override
            public void onResponse(String responseBody) {
                if (isPageGone()) {
                    return;
                }
                try {
                    JSONObject json = new JSONObject(responseBody);
                    String token = (String) json.get("token");

                    if (!TextUtils.isEmpty(token)) {
                        // 与语音场景相同的引擎高级配置
                        HashMap<String, String> advancedConfig = new HashMap<>();
                        advancedConfig.put("set_audio_volume_ducking_mode", "1");
                        advancedConfig.put("enable_rnd_volume_adaptive", "true");
                        ExpressHelper.loginRoom(Constant.user_id, Constant.user_id, token, advancedConfig,
                            (errorCode, extendedData) -> {
                                if (isPageGone()) {
                                    return;
                                }
                                if (errorCode == 0) {
                                    // 登录回调不在 UI 线程：切到 UI 线程后依次开启摄像头、推流、启动 Agent，
                                    // 保证摄像头先于推流开启
                                    runOnUiThread(() -> {
                                        if (isPageGone()) {
                                            return;
                                        }
                                        startCameraPreview();
                                        // 开启摄像头以后推送包含视频的流
                                        ZegoExpressEngine.getEngine()
                                            .startPublishingStream(Constant.user_stream_id);
                                        // 设置麦克风静音状态，false 表示不静音，true 表示静音
                                        ZegoExpressEngine.getEngine().muteMicrophone(false);
                                        startVideoCall();
                                    });
                                } else {
                                    showError("loginRoom", "join room failed: " + errorCode);
                                }
                            });
                    } else {
                        showError("requestZegoToken", "get token failed");
                    }
                } catch (JSONException e) {
                    showError("requestZegoToken", "parse json failed: " + e.getMessage());
                }
            }

            @Override
            public void onFailure(String errorMsg) {
                showError("requestZegoToken", errorMsg);
            }

            @Override
            public void onErrorResponse(int httpCode, String responseBody) {
                showError("requestZegoToken", describeHttpError(httpCode, responseBody));
            }
        });
    }

    /**
     * 通知业务后台启动视频通话 Agent（/api/start-video）
     */
    private void startVideoCall() {
        QuickStartApi.startVideo(Constant.room_id, Constant.user_id, Constant.user_stream_id,
            new HttpHelper.HttpCallback() {
            @Override
            public void onResponse(String responseBody) {
                try {
                    JSONObject json = new JSONObject(responseBody);
                    int errorCode = json.optInt("code", -1);
                    String message = json.optString("message");
                    // 以下字段为业务元数据，后台可能不下发，缺失不应阻断主流程
                    String instanceId = json.optString("agent_instance_id");
                    String agentStreamId = json.optString("agent_stream_id");
                    String agentUserId = json.optString("agent_user_id");

                    if (isPageGone()) {
                        // 页面已退出才返回成功：补发停止请求，避免遗留实例
                        if (errorCode == 0 && !TextUtils.isEmpty(instanceId)) {
                            QuickStartApi.stop(instanceId, null);
                        }
                        return;
                    }

                    if (errorCode == 0) {
                        agent_instance_id = instanceId;
                        agent_user_id = agentUserId;
                        ZegoExpressEngine.getEngine().startPlayingStream(agentStreamId);
                        updateUI();
                    } else {
                        showError("startVideoCall", "start failed: " + errorCode + " " + message);
                    }
                } catch (JSONException e) {
                    showError("startVideoCall", "parse json failed: " + e.getMessage());
                }
            }

            @Override
            public void onFailure(String errorMsg) {
                showError("startVideoCall", errorMsg);
            }

            @Override
            public void onErrorResponse(int httpCode, String responseBody) {
                showError("startVideoCall", describeHttpError(httpCode, responseBody));
            }
        });
    }

    /**
     * 把非 2xx 响应整理成一行错误信息，优先取业务后台返回的 code / message
     */
    private String describeHttpError(int httpCode, String responseBody) {
        String detail = "http failed: " + httpCode;
        try {
            JSONObject json = new JSONObject(responseBody);
            return detail + ", code " + json.optInt("code", httpCode) + ", " + json.optString("message");
        } catch (JSONException e) {
            return detail;
        }
    }

    /**
     * Agent 启动成功，进入通话
     */
    private void updateUI() {
        runOnUiThread(() -> {
            if (isPageGone()) {
                return;
            }
            inCall = true;
            showLoading(false);
            agentUserIdValue.setText(TextUtils.isEmpty(agent_user_id) ? VALUE_PLACEHOLDER : agent_user_id);
            // agent 已启动成功，此时它处于 IDLE 静止状态。
            // 后台仅在「状态发生变化」时才下发 cmd==6，刚进入通话时收不到回调，
            // 因此这里主动显示初始 Idle 状态，待真正收到状态回调后再更新。
            updateAgentStatus(AudioChatAgentStatusMessage.Data.IDLE);
        });
    }

    private void showLoading(boolean show) {
        findViewById(R.id.loading_layout).setVisibility(show ? View.VISIBLE : View.GONE);
    }

    /**
     * 与其他页面一致：提示错误后返回首页
     */
    private void showError(String infoTag, String msg) {
        runOnUiThread(() -> {
            if (isPageGone()) {
                return;
            }
            String errorMsg = infoTag + ": " + msg;
            Log.e(TAG, errorMsg);
            Toast.makeText(VideoCallActivity.this, errorMsg, Toast.LENGTH_LONG).show();
            finish();
        });
    }

    private boolean isPageGone() {
        return isFinishing() || isDestroyed();
    }

    /**
     * 根据 onAudioChatStateUpdate 回调的 status 刷新顶部状态条。
     * 状态值见 {@link AudioChatAgentStatusMessage.Data}：
     * IDLE=0 / LISTENING=1 / THINKING=2 / SPEAKING=3
     */
    private void updateAgentStatus(int status) {
        String text;
        int dotColor;
        switch (status) {
            case AudioChatAgentStatusMessage.Data.LISTENING:
                text = "Listening";
                dotColor = 0xFFFFC107; // 黄
                break;
            case AudioChatAgentStatusMessage.Data.THINKING:
                text = "Thinking";
                dotColor = 0xFF2196F3; // 蓝
                break;
            case AudioChatAgentStatusMessage.Data.SPEAKING:
                text = "Speaking";
                dotColor = 0xFF4CAF50; // 绿
                break;
            case AudioChatAgentStatusMessage.Data.IDLE:
            default:
                text = "Idle";
                dotColor = 0xFFFFFFFF; // 白
                break;
        }
        runOnUiThread(() -> {
            if (isPageGone()) {
                return;
            }
            agentStatusView.setText("Agent • " + text);
            // 状态圆点（shape_status_dot）按状态着色
            Drawable dot = ContextCompat.getDrawable(this, R.drawable.shape_status_dot).mutate();
            dot.setColorFilter(dotColor, PorterDuff.Mode.SRC_IN);
            agentStatusView.setCompoundDrawablesRelativeWithIntrinsicBounds(dot, null, null, null);
            agentStatusView.setVisibility(View.VISIBLE);
        });
    }

    private boolean finishedInOnPauseLifeCycle = false;

    @Override
    protected void onStart() {
        super.onStart();
        // 回到前台：按摄像头开关的状态恢复采集（切到后台时在 onStop 关闭）
        if (cameraStarted) {
            ZegoExpressEngine.getEngine().enableCamera(cameraOn);
        }
    }

    @Override
    protected void onPause() {
        super.onPause();
        if (isFinishing()) {
            // 与 VoiceChatActivity 相同：正常 finish 时在 onPause 里先清理，
            // 避免反复进出本页面时上一个页面的 onDestroy 晚于下一个页面的 onCreate 而误销毁新引擎
            finishedInOnPauseLifeCycle = true;
            onActivityStartDestroy();
        }
    }

    @Override
    protected void onStop() {
        super.onStop();
        // 切到后台：关闭摄像头，避免持续占用摄像头并产生额外流量，回到前台再恢复。
        // 本页正在销毁时引擎已在 onPause 中释放，不处理
        if (cameraStarted && !isFinishing()) {
            ZegoExpressEngine.getEngine().enableCamera(false);
        }
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        if (!finishedInOnPauseLifeCycle) {
            onActivityStartDestroy();
        }
    }

    /**
     * 页面退出时的统一清理：停止 Agent 实例、销毁 Express 引擎
     */
    protected void onActivityStartDestroy() {
        inCall = false;
        // 停止请求的结果不关心，回调传 null
        if (!TextUtils.isEmpty(agent_instance_id) && HttpHelper.isBaseUrlValid()) {
            QuickStartApi.stop(agent_instance_id, null);
        }
        ExpressHelper.destroyEngine();
    }
}
