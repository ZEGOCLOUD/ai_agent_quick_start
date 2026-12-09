<!-- 聊天内容组件 -->
<template>
  <div class="chat" :class="{ 'chat-video': videoMode }">
    <div ref="messageContainer" :class="['chat-message']" @scroll="handleScroll">
      <div v-if="videoMode && !messages.length" class="empty-video-chat">
        <span class="empty-icon"><ChatLineRound aria-hidden="true" /></span>
        <p>Waiting for captions</p>
        <span>Your conversation will appear here.</span>
      </div>
      <template v-for="(message, index) in messages" :key="index">
        <!-- Bot messages on the left -->
        <div v-if="message.sender === 'bot'">
          <div class="message bot-message">
            <div class="message-content"><strong v-if="videoMode">Agent: </strong>{{ message.content }}</div>
          </div>
        </div>

        <!-- User messages on the right -->
        <div v-else class="message user-message">
          <div class="message-content"><strong v-if="videoMode">You: </strong>{{ message.content }}</div>
        </div>
      </template>
    </div>
  </div>
</template>

<script setup lang="ts">
import { ref, onMounted, onUpdated } from 'vue';
import { ChatLineRound } from '@element-plus/icons-vue';
import type { Message } from '../hooks/useChat';

const props = withDefaults(
  defineProps<{
    messages: Message[];
    videoMode?: boolean;
  }>(),
  {
    messages: () => [],
  }
)
const messageContainer = ref<HTMLElement | null>(null);
let followLatest = true;

const scrollToBottom = () => {
  if ((!props.videoMode || followLatest) && messageContainer.value) {
    messageContainer.value.scrollTop = messageContainer.value.scrollHeight;
  }
};

const handleScroll = () => {
  const container = messageContainer.value;
  if (props.videoMode && container) followLatest = container.scrollHeight - container.scrollTop - container.clientHeight < 2;
};

onMounted(scrollToBottom);
onUpdated(scrollToBottom);
</script>

<style scoped>
.chat {
  border-radius: 14px;
  padding: 0 16px;
  overflow: hidden;
  scrollbar-width: thin;
  scrollbar-color: rgba(255, 255, 255, 0.3) transparent;
  scroll-behavior: smooth;
  font-size: 14px;
  font-weight: 400;
  line-height: 22px;
  display: flex;
  flex-direction: column;
  width: 100%;
  height: 100%;
  box-sizing: border-box;
}

.chat-message {
  flex: 1;
  overflow-x: hidden;
  overflow-y: auto;
  display: flex;
  flex-direction: column;
  gap: 12px;
  padding: 16px 4px;
}

/* Webkit 浏览器滚动条样式 */
.chat-message::-webkit-scrollbar {
  width: 6px;
}

.chat-message::-webkit-scrollbar-track {
  background: transparent;
}

.chat-message::-webkit-scrollbar-thumb {
  background-color: rgba(255, 255, 255, 0.3);
  border-radius: 3px;
}

.message {
  border-radius: 12px;
  width: fit-content;
  max-width: 85%;
  padding: 10px 14px;
  color: #ffffff;
  font-family: "PingFang SC", sans-serif;
  font-size: 14px; 
  font-style: normal;
  font-weight: 400;
  line-height: 20px;
}

.message-content{
  text-align: left;
  word-break: break-word;
}

.bot-message {
  align-self: flex-start;
  margin-right: auto;
  background-color: #424656;
}
.user-message {
  align-self: flex-end;
  margin-left: auto;
  background: #3478fc;
}
.chat-video { padding: 0; color: #18243a; font-family: system-ui, sans-serif; }
.chat-video .chat-message { padding: 14px 2px; gap: 8px; overscroll-behavior: contain; }
.chat-video .message { box-sizing: border-box; padding: 8px 11px; font: 13px/1.5 system-ui, sans-serif; }
.chat-video .bot-message { color: #253956; background: #edf2fa; border-bottom-left-radius: 3px; }
.chat-video .user-message { background: #4258a9; border-bottom-right-radius: 3px; }
.empty-video-chat { display: grid; justify-items: center; margin: auto; text-align: center; color: #52647c; font-size: 12px; }
.empty-video-chat p { margin: 10px 0 0; color: #263955; font-size: 14px; font-weight: 700; }
.empty-icon { display: grid; place-items: center; width: 36px; height: 36px; border-radius: 11px; background: #edf2ff; color: #405aa1; }
.empty-icon svg { width: 20px; height: 20px; }
</style>
