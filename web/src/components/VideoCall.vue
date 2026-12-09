<template>
  <section class="video-call" aria-labelledby="video-call-title" @keydown.esc="infoOpen = false">
    <header class="call-header">
      <div>
        <p class="eyebrow">LOCAL CAMERA</p>
        <h2 id="video-call-title">Video Call</h2>
      </div>
      <button
        type="button"
        class="info-button"
        aria-controls="video-call-info"
        :aria-expanded="infoOpen"
        @click="infoOpen = !infoOpen"
      >
        <InfoFilled aria-hidden="true" />
        Info
      </button>

      <dl v-show="infoOpen" id="video-call-info" class="call-info">
        <div v-for="{ name, description, value } in infoRows" :key="name" class="info-row">
          <dt>{{ name }}</dt>
          <dd class="info-description">{{ description }}</dd>
          <dd class="info-value">{{ value }}</dd>
        </div>
      </dl>
    </header>

    <div class="preview-frame">
      <div ref="preview" class="camera-preview" aria-hidden="true"></div>
      <div v-if="!cameraOn" class="camera-off" role="status">
        <span class="camera-off-icon"><VideoCamera aria-hidden="true" /></span>
        <span>Your camera is off.</span>
      </div>
      <span class="preview-name" aria-hidden="true">You</span>
    </div>

    <div class="agent-row">
      <p class="agent-state" role="status">
        <span class="status-dot" :class="statusLabel.toLowerCase()" aria-hidden="true"></span>
        Agent • {{ statusLabel }}
      </p>
      <p class="agent-hint">Show something and ask me.</p>
    </div>

    <div class="call-controls" role="group" aria-label="Call devices">
      <button type="button" :class="{ 'device-on': micOn }" @click="runControl(toggleMic)">
        <component :is="micOn ? Microphone : Mute" aria-hidden="true" />
        <span>Mic {{ micOn ? 'On' : 'Off' }}</span>
      </button>
      <button
        type="button"
        :class="{ 'device-on': cameraOn }"
        :disabled="cameraBusy"
        @click="runControl(toggleCamera)"
      >
        <VideoCamera aria-hidden="true" />
        <span>Camera {{ cameraOn ? 'On' : 'Off' }}</span>
      </button>
      <button
        type="button"
        :disabled="cameraCount < 2 || !cameraOn || cameraBusy"
        :aria-describedby="cameraCount === 1 ? 'camera-switch-reason' : undefined"
        @click="runControl(switchCamera)"
      >
        <Switch aria-hidden="true" />
        <span>Switch Camera</span>
      </button>
    </div>
    <p v-if="cameraCount === 1" id="camera-switch-reason" class="switch-reason">
      Switch Camera is unavailable: this device has only one camera.
    </p>
  </section>
</template>

<script setup lang="ts">
import { InfoFilled, Microphone, Mute, Switch, VideoCamera } from '@element-plus/icons-vue';
import { ElMessage } from 'element-plus';
import { computed, onMounted, ref } from 'vue';
import type { Room, RoomIds } from '../hooks/useRoom';
import { AgentStatus } from '../types/enum';

const props = defineProps<{
  ids: RoomIds;
  room: Room;
}>();
const emit = defineEmits<{ close: [] }>();
const preview = ref<HTMLElement | null>(null);
const infoOpen = ref(false);
const {
  agentStatus, agentUserId, cameraBusy, cameraCount, cameraOn, isLogin, micOn,
  attachVideoPreview, switchCamera, toggleCamera, toggleMic,
} = props.room;

const statusLabel = computed(() => agentStatus.value === AgentStatus.IDLE ? 'Idle' : AgentStatus[agentStatus.value]);
const infoRows = computed(() => [
  { name: 'room_id', description: 'The room for this call.', value: props.ids.roomId },
  { name: 'user_id', description: 'Your ID in the room.', value: props.ids.userId },
  { name: 'user_stream_id', description: 'Your audio and video stream.', value: props.ids.userStreamId },
  { name: 'agent_user_id', description: "The Agent's ID in the room.", value: agentUserId.value || '—' },
]);

async function runControl(action: () => void | Promise<void>) {
  try {
    await action();
  } catch (error) {
    if (isLogin.value) ElMessage.error(error instanceof Error ? error.message : 'Could not change the device setting.');
  }
}

onMounted(() => {
  if (!preview.value) return;
  try {
    attachVideoPreview(preview.value);
  } catch (error) {
    ElMessage.error({
      message: error instanceof Error ? error.message : 'Could not show the camera preview.',
      showClose: true,
    });
    emit('close');
  }
});
</script>

<style scoped>
.video-call {
  display: grid;
  gap: 11px;
  padding: 12px;
  border: 1px solid #e1e8f2;
  border-radius: 16px;
  background: white;
  box-shadow: 0 2px 12px #2337580a;
  color: #18243a;
  font-family: system-ui, sans-serif;
}

.call-header {
  position: relative;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.eyebrow {
  margin: 0 0 3px;
  color: #526681;
  font-size: 9px;
  font-weight: 750;
  letter-spacing: .14em;
}

.call-header h2 {
  margin: 0;
  font-size: 18px;
  line-height: 1.2;
  letter-spacing: -.03em;
}

button {
  border: 1px solid transparent;
  cursor: pointer;
}

button:focus-visible {
  outline: 2px solid #4956ba;
  outline-offset: 2px;
}

.info-button {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 7px 8px;
  border-radius: 8px;
  background: #f2f5fa;
  color: #355074;
  font-size: 12px;
  font-weight: 650;
}

.info-button svg { width: 13px; height: 13px; }
.info-button:hover, .info-button[aria-expanded="true"] { background: #e7edfb; }

.call-info {
  position: absolute;
  z-index: 2;
  top: calc(100% + 8px);
  left: 0;
  box-sizing: border-box;
  width: min(288px, calc(100vw - 56px));
  margin: 0;
  padding: 4px 12px;
  border: 1px solid #dce5f3;
  border-radius: 12px;
  background: white;
  box-shadow: 0 8px 24px #14274129;
}

.info-row { padding: 8px 0; }
.info-row + .info-row { border-top: 1px solid #eef2f8; }
.info-row dt { color: #22334c; font-size: 12px; font-weight: 700; }
.info-row dd { margin: 2px 0 0; }
.info-description { color: #526681; font-size: 11px; }
.info-value { color: #18243a; font: 12px/1.45 ui-monospace, monospace; overflow-wrap: anywhere; user-select: text; }

.preview-frame {
  position: relative;
  width: 100%;
  aspect-ratio: 9 / 16;
  overflow: hidden;
  border-radius: 11px;
  background: radial-gradient(ellipse at 25% 15%, #344766, #161f32 72%);
}

.camera-preview, .camera-off { position: absolute; inset: 0; }

.camera-off {
  display: grid;
  place-content: center;
  justify-items: center;
  gap: 10px;
  background: radial-gradient(ellipse at 25% 15%, #344766, #161f32 72%);
  color: #eef3fb;
  font-size: 13px;
}

.camera-off-icon {
  display: grid;
  place-items: center;
  width: 40px;
  height: 40px;
  border: 1px solid #ffffff40;
  border-radius: 12px;
  background: #ffffff12;
}

.camera-off-icon svg { width: 20px; height: 20px; }

.preview-name {
  position: absolute;
  bottom: 9px;
  left: 9px;
  padding: 4px 8px;
  border-radius: 6px;
  background: #101c30c9;
  color: white;
  font-size: 11px;
  font-weight: 650;
}

.agent-row { min-width: 0; }
.agent-state {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  margin: 0;
  padding: 4px 8px;
  border-radius: 100px;
  background: #edf2ff;
  color: #304882;
  font-size: 11px;
  font-weight: 700;
}

.status-dot { width: 7px; height: 7px; border-radius: 50%; background: #6b7990; }
.status-dot.listening { background: #a46908; }
.status-dot.thinking { background: #5366cb; }
.status-dot.speaking { background: #127e58; }
.agent-hint { margin: 5px 0 0; color: #52647c; font-size: 11px; line-height: 1.4; }

.call-controls { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 5px; }
.call-controls button {
  display: grid;
  justify-items: center;
  align-content: center;
  gap: 4px;
  min-height: 47px;
  padding: 5px 2px;
  border-color: #e5ebf3;
  border-radius: 8px;
  background: #f6f8fc;
  color: #425776;
  font-size: 10px;
  font-weight: 700;
  line-height: 1.2;
}

.call-controls button svg { width: 17px; height: 17px; }
.call-controls button.device-on { border-color: #dce6fb; background: #edf2ff; color: #304882; }
.call-controls button:not(:disabled):hover { border-color: #9baedb; }
.call-controls button:disabled { color: #66768d; background: #f4f6f9; cursor: default; }

.switch-reason { margin: -3px 0 0; color: #52647c; font-size: 11px; line-height: 1.4; }

@media (max-width: 600px) {
  .video-call { max-width: 328px; margin-inline: auto; }
  .preview-frame { width: min(100%, 212px, max(170px, 29dvh)); margin-inline: auto; }
}
</style>
