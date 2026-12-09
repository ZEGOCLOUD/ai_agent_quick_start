import { get, post } from '../utils/http';
import { createError } from '../utils/error-handler';
import type { Response, SendAgentInstanceTTSResponse } from '../types/http';
import config from '../config';

const ActionCmd = {
  GetZegoToken: "/api/zego-token", // 获取ZEGO Token
  Start: "/api/start", // 开始
  StartVideo: "/api/start-video",
  StartDigitalHuman: "/api/start-digital-human",
  StartLiveDigitalHuman: "/api/start-live-digital-human",
  SendAgentInstanceTTS: "/api/send-agent-instance-tts",
  Stop: "/api/stop", // 停止
}

export interface StartLiveDigitalHumanParams {
  roomId?: string;
  cdnUrl?: string;
  agentId?: string;
  tts?: Record<string, unknown>;
  callbackConfig?: Record<string, unknown>;
  advancedConfig?: Record<string, unknown>;
}

export interface SendAgentInstanceTTSParams {
  agentInstanceId: string;
  text: string;
  addHistory?: boolean;
  interruptMode?: number;
  priority?: "Low" | "Medium" | "High";
  samePriorityOption?: "ClearAndInterrupt" | "Enqueue";
  enqueueUserSpeech?: boolean;
}

/**
 * 进房
 */
export function Start(roomId: string, userID: string, userStreamId: string): Promise<Response> {
  return post(ActionCmd.Start, {
    "room_id": roomId,
    "user_id": userID,
    "user_stream_id": userStreamId,
  });
}

/** 启动以用户摄像头为视觉输入的 Agent。 */
export async function StartVideo(roomId: string, userID: string, userStreamId: string): Promise<Response> {
  const result = await post<Response>(ActionCmd.StartVideo, {
    room_id: roomId,
    user_id: userID,
    user_stream_id: userStreamId,
  });

  // HTTP 层会拒绝非零业务码，这里也拒绝缺失 code 的响应。
  if (result.code !== 0) {
    throw createError.business(result.message || "Invalid video call response.", { code: result.code });
  }
  return result;
}

/**
 * 数字人视频通话
 */
export function StartDigitalHuman(roomId: string, userID: string, userStreamId: string): Promise<Response> {
  return post(ActionCmd.StartDigitalHuman, {
    "room_id": roomId,
    "user_id": userID,
    "user_stream_id": userStreamId,
    "digital_human_id": config.digitalHuman.id,
    "config_id": config.digitalHuman.configId
  });
}

/**
 * 播报数字人
 */
export function StartLiveDigitalHuman(params: StartLiveDigitalHumanParams): Promise<Response> {
  const data: Record<string, unknown> = {
    "digital_human_id": config.digitalHuman.id,
    "config_id": config.digitalHuman.configId,
  };

  if (params.roomId) {
    data.room_id = params.roomId;
  }
  if (params.cdnUrl) {
    data.cdn_url = params.cdnUrl;
  }
  if (params.agentId) {
    data.agent_id = params.agentId;
  }
  if (params.tts) {
    data.tts = params.tts;
  }
  if (params.callbackConfig) {
    data.callback_config = params.callbackConfig;
  }
  if (params.advancedConfig) {
    data.advanced_config = params.advancedConfig;
  }

  return post(ActionCmd.StartLiveDigitalHuman, data);
}

/**
 * 播报数字人主动播报文本
 */
export async function SendAgentInstanceTTS(
  params: SendAgentInstanceTTSParams
): Promise<SendAgentInstanceTTSResponse> {
  const data: Record<string, unknown> = {
    agent_instance_id: params.agentInstanceId,
    text: params.text,
  };

  if (params.addHistory !== undefined) {
    data.add_history = params.addHistory;
  }
  if (params.interruptMode !== undefined) {
    data.interrupt_mode = params.interruptMode;
  }
  if (params.priority) {
    data.priority = params.priority;
  }
  if (params.samePriorityOption) {
    data.same_priority_option = params.samePriorityOption;
  }
  if (params.enqueueUserSpeech !== undefined) {
    data.enqueue_user_speech = params.enqueueUserSpeech;
  }

  const result = await post<SendAgentInstanceTTSResponse>(ActionCmd.SendAgentInstanceTTS, data);

  if (result.code !== 0) {
    throw new Error(result.message || "自定义调用 TTS 失败");
  }

  return result;
}

/**
 * 退房
 */
export function Stop(agentInstanceId: string): Promise<Response> {
  return post(ActionCmd.Stop, {
    "agent_instance_id": agentInstanceId,
  });
}

/**
 * 获取ZEGO Token
 * @param params 获取ZEGO Token参数
 */
export function GetZegoToken(params: { userId: string; }): Promise<{ token: string }> {
  return get(ActionCmd.GetZegoToken, params);
}
