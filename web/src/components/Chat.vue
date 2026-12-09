<template>
  <div class="container">
    <!-- 语音聊天区域 -->
    <div class="voice-chat-section" :class="{ 'video-chat-active': videoActive }">
      <div class="header">Chat</div>

      <!-- 房间信息区域 -->
      <div class="room-info">
        <div class="room-name">RoomId：{{ callIds.roomId }}</div>

        <!-- 用户信息展示区 -->
        <div class="user-info-container">
          <div class="user-info">
            <div class="info-card">
              <div class="info-title">用户信息</div>
              <div class="info-content">
                <div class="info-item">
                  <span class="value">UserId: {{ callIds.userId }}</span>
                </div>
              </div>
            </div>
          </div>

          <!-- 登录/退出按钮 -->
          <div class="controls-container">
            <el-button
              v-if="!isLogin"
              :loading="entryLoading && currentCallType === 'normal'"
              :disabled="entryLoading"
              type="primary"
              class="login-btn"
              @click="handleLogin('normal')"
            >
            Start AI Audio Call
            </el-button>
            <el-button
              v-if="!isLogin"
              :loading="entryLoading && currentCallType === 'digitalHuman'"
              :disabled="entryLoading"
              type="primary"
              class="login-btn"
              @click="handleLogin('digitalHuman')">
              Start Digital Human Call
            </el-button>
            <el-button
              v-if="!isLogin"
              :loading="entryLoading && currentCallType === 'liveDigitalHuman'"
              :disabled="entryLoading"
              type="primary"
              class="login-btn"
              @click="handleLogin('liveDigitalHuman')">
              Start Live Digital Human
            </el-button>
            <el-button
              v-if="!isLogin"
              :loading="videoConnecting"
              :disabled="entryLoading"
              type="primary"
              class="login-btn"
              @click="handleLogin('video')"
            >
              Start Video Call
            </el-button>
            <el-button
              v-else
              type="danger"
              class="logout-btn"
              :loading="closing"
              @click="handleLogout"
            >
              {{ videoActive ? 'End Call' : 'LogoutRoom' }}
            </el-button>
          </div>
        </div>

        <div v-if="!videoActive" class="note">
          注意: <br />
          1.同一个 AppID 内，需保证“userlD”全局唯一，否则会互踢。<br />
          2.请先在服务端创建对应的智能体，并在Call时同步创建智能体实例
        </div>

        <div v-if="isLogin && currentCallType === 'liveDigitalHuman'" class="tts-panel">
          <el-input
            v-model="ttsText"
            class="tts-input"
            type="textarea"
            :rows="3"
            maxlength="300"
            show-word-limit
            placeholder="输入需要播报的文本"
            @keyup.enter.ctrl="handleSendTTS"
          />
          <el-button
            type="primary"
            class="tts-send-btn"
            :loading="ttsSending"
            :disabled="!ttsText.trim() || !agentInstanceId"
            @click="handleSendTTS"
          >
            Send TTS
          </el-button>
        </div>
      </div>
      <div class="room-container" :class="{ 'video-room': videoActive }">
        <div class="stream-container">
          <!-- Agent 状态展示 -->
          <div v-if="isLogin && !videoActive" class="agent-status">
            <p v-show="status === AgentStatus.IDLE">空闲中...</p>
            <p v-show="status === AgentStatus.Listening">正在听...</p>
            <p v-show="status === AgentStatus.Thinking">正在想...</p>
            <p v-show="status === AgentStatus.Speaking">正在说...</p>
          </div>
          <VideoCall v-if="videoActive" :ids="callIds" :room="room" @close="handleLogout" />
          <RemoteSteamView v-else />
        </div>
        <!-- 聊天组件区域 -->
        <div class="chat-container">
          <el-collapse v-model="activeCollapse">
            <el-collapse-item title="聊天区域" name="chat">
              <div class="chat-section">
                <ChatMessage :messages="messages" :video-mode="videoActive" />
              </div>
            </el-collapse-item>
          </el-collapse>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from "vue";
import { ElMessage } from "element-plus";
import ChatMessage from "./ChatMessage.vue";
import RemoteSteamView from "./RemoteSteamView.vue";
import VideoCall from "./VideoCall.vue";
import { useRoom, type AgentCallType, type RoomIds } from "../hooks/useRoom";
import { SendAgentInstanceTTS } from "../api/agent";
import { AppError, ErrorHandler } from "../utils/error-handler";
import { logger } from "../utils/logger";
import { AgentStatus } from "../types/enum";

function createRoomIds(): RoomIds {
  const randomId = (prefix: string) => prefix + Math.random().toString(36).substring(2, 10);
  return {
    roomId: randomId("room_"),
    userId: randomId("user_"),
    userName: randomId("user_name_"),
    userStreamId: randomId("stream_user_"),
  };
}

const legacyIds = createRoomIds();
const callIds = ref(legacyIds);
const ttsSending = ref(false);
const ttsText = ref("");
const activeCollapse = ref(["chat"]);
const room = useRoom((message) => {
  resetCallView();
  ElMessage.error({ message, showClose: true });
});
const {
  agentInstanceId, agentStatus: status, closing, connecting: entryLoading,
  currentCallType, isLogin, messages, start, close,
} = room;
const videoConnecting = computed(() => entryLoading.value && currentCallType.value === "video");
const videoActive = computed(() => isLogin.value && currentCallType.value === "video");

async function handleLogin(type: AgentCallType) {
  if (currentCallType.value) return;
  const ids = type === "video" ? createRoomIds() : legacyIds;
  callIds.value = ids;
  try {
    await start(type, ids);
  } catch (error) {
    logger.userAction('用户登录失败', { type, roomId: ids.roomId, error });
    resetCallView();
    if (type === "video") {
      const detail = error instanceof Error ? error.message : "Could not start the video call.";
      const message = error instanceof AppError && error.code !== undefined ? `${detail} (${error.code})` : detail;
      ElMessage.error({ message, showClose: true });
    } else {
      ErrorHandler.handle(error, 'Chat.handleLogin');
    }
  }
}

function resetCallView() {
  callIds.value = legacyIds;
  ttsText.value = "";
  ttsSending.value = false;
}

async function handleLogout() {
  if (closing.value) return;
  await close();
  resetCallView();
}

async function handleSendTTS() {
  const text = ttsText.value.trim();
  const instanceId = agentInstanceId.value;
  if (!text || !instanceId || ttsSending.value) return;

  try {
    ttsSending.value = true;
    const result = await SendAgentInstanceTTS({ agentInstanceId: instanceId, text });
    if (agentInstanceId.value !== instanceId) return;
    ttsText.value = "";
    logger.userAction('播报数字人 TTS 发送成功', { agentInstanceId: instanceId, requestId: result.request_id, round: result.round });
  } catch (error) {
    if (agentInstanceId.value === instanceId) ErrorHandler.handle(error, 'Chat.handleSendTTS');
  } finally {
    if (agentInstanceId.value === instanceId) ttsSending.value = false;
  }
}
</script>

<style scoped>
.container {
  width: 100%;
  height: 100vh;
  padding: 20px;
  box-sizing: border-box;
  background-color: #f5f7fa;
}

.voice-chat-section {
  max-width: 800px;
  margin: 0 auto;
  display: flex;
  flex-direction: column;
  height: 100%;
  background: white;
  border-radius: 16px;
  box-shadow: 0 2px 12px rgba(0, 0, 0, 0.1);
  overflow: hidden;
}

.video-chat-active {
  overflow-y: auto;
  background: #f6f8fc;
  font-family: system-ui, sans-serif;
}

.video-chat-active > .header {
  color: #18243a;
  background: white;
  border-bottom: 1px solid #e4eaf3;
}

.video-chat-active .room-info {
  display: flex;
  align-items: center;
  justify-content: space-between;
  flex-wrap: wrap;
  gap: 12px;
  padding: 16px 20px;
}

.video-chat-active .room-name {
  margin: 0;
  color: #52647c;
  font: 12px/1.4 ui-monospace, monospace;
}

.video-chat-active .user-info-container { margin: 0; }
.video-chat-active .user-info { display: none; }

.video-chat-active .logout-btn {
  width: auto;
  height: 38px;
  padding: 0 17px;
  border-radius: 10px;
  --el-button-bg-color: #c53049;
  --el-button-border-color: #c53049;
  --el-button-hover-bg-color: #a8233b;
  --el-button-hover-border-color: #a8233b;
}

.header {
  background-color: #e4e7ed;
  padding: 12px 20px;
  font-size: 18px;
  font-weight: 600;
}

.room-info {
  padding: 20px;
}

.room-name {
  font-size: 16px;
  font-weight: 500;
  margin-bottom: 20px;
  color: #303133;
}

.agent-status {
  margin-bottom: 16px;
  padding: 10px 14px;
  background: #ecf5ff;
  border-left: 3px solid #409eff;
  border-radius: 4px;
  font-size: 14px;
  color: #303133;
}

.agent-status p {
  margin: 0;
}

.user-info-container {
  display: flex;
  flex-direction: column;
  gap: 20px;
  margin-bottom: 20px;
}

.user-info {
  display: flex;
  gap: 20px;
  width: 100%;
}

.info-card {
  background: #f8f9fa;
  border-radius: 8px;
  padding: 16px;
  flex: 1;
}

.info-title {
  font-size: 14px;
  color: #909399;
  margin-bottom: 12px;
}

.info-content {
  background: white;
  border-radius: 6px;
  padding: 12px;
}

.info-item {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.label {
  color: #909399;
  font-size: 12px;
}

.value {
  color: #303133;
  font-size: 14px;
  font-weight: 500;
}

.controls-container {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
}

.controls-container .login-btn,
.logout-btn {
  height: 36px;
  width: min(240px, 100%);
  margin: 0;
  padding-inline: 0;
  white-space: nowrap;
}

.note {
  color: #909399;
  font-size: 14px;
  padding: 12px;
  background: #fdf6ec;
  border-radius: 4px;
  margin-top: 20px;
}

.tts-panel {
  display: flex;
  gap: 12px;
  align-items: flex-end;
  margin-top: 16px;
}

.tts-input {
  flex: 1;
}

.tts-send-btn {
  min-width: 96px;
  height: 36px;
}

.room-container {
  display: flex;
}
.stream-container {
  padding: 0 0 0 20px;
}

.chat-container {
  padding: 0 20px;
  flex: 1;
}

.chat-section {
  flex: 1;
  border-top: 1px solid #e4e7ed;
  display: flex;
  flex-direction: column;
  height: calc(100vh - 500px);
  overflow: hidden;
}

.video-room {
  display: grid;
  grid-template-columns: minmax(0, 260px) minmax(0, 1fr);
  align-items: start;
  gap: 16px;
  padding: 0 20px 20px;
}

.video-room .stream-container,
.video-room .chat-container {
  min-width: 0;
  padding: 0;
}

.video-room .chat-container {
  padding: 0 14px;
  border: 1px solid #e1e8f2;
  border-radius: 16px;
  background: white;
  box-shadow: 0 2px 12px #2337580a;
}

.video-room :deep(.el-collapse) { border: 0; }
.video-room :deep(.el-collapse-item__header) { color: #18243a; font-weight: 650; }
.video-room :deep(.el-collapse-item__wrap) { border-bottom: 0; }
.video-room :deep(.el-collapse-item__content) { padding-bottom: 0; }

.video-room .chat-section {
  height: clamp(260px, calc(100dvh - 220px), 560px);
  border-top: 0;
}

@media (max-width: 600px) {
  .video-chat-active .room-info { padding-inline: 12px; }
  .video-room { grid-template-columns: minmax(0, 1fr); gap: 12px; padding-inline: 12px; }
  .video-room .chat-section { height: 220px; }
}

/* 移动端适配 */
@media screen and (max-width: 768px) {
  .container {
    padding: 0;
  }

  .voice-chat-section {
    border-radius: 8px;
  }

  .room-info {
    padding: 15px;
  }

  .user-info-container {
    gap: 15px;
  }

  .user-info {
    /* flex-direction: column; */
    gap: 15px;
  }

  .info-card {
    width: 100%;
    padding: 12px;
  }

  .info-content {
    padding: 10px;
  }

  .info-item {
    gap: 6px;
  }

  .note {
    font-size: 12px;
    padding: 10px;
    margin-top: 15px;
  }

  .tts-panel {
    flex-direction: column;
    align-items: stretch;
  }

  .tts-send-btn {
    width: 100%;
  }

  .chat-section {
    height: calc(100vh - 460px);
  }
}
</style>
