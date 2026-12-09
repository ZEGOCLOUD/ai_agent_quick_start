import { computed, onBeforeUnmount, ref } from "vue";
import type { ZegoEvent, ZegoPublisherState } from "zego-express-engine-webrtc/sdk/code/zh/ZegoExpressEntity.web";
import type ZegoLocalStream from "zego-express-engine-webrtc/sdk/code/zh/ZegoLocalStream.web";
import { GetZegoToken, Start, StartDigitalHuman, StartLiveDigitalHuman, StartVideo, Stop } from "../api/agent";
import config from "../config";
import { ExpressManager, ZegoScenario } from "../solution/ExpressManager";
import { AgentStatus } from "../types/enum";
import { createError } from "../utils/error-handler";
import { logger } from "../utils/logger";
import { useChat } from "./useChat";

export type AgentCallType = "normal" | "digitalHuman" | "liveDigitalHuman" | "video";

export type RoomIds = {
  roomId: string;
  userId: string;
  userName: string;
  userStreamId: string;
};

type Playback = {
  id: string;
  view?: ReturnType<ExpressManager["createRemoteStreamView"]>;
};

type Session = {
  type: AgentCallType;
  ids: RoomIds;
  manager: ExpressManager;
  lifetime: AbortController;
  availableStreams: Set<string>;
  openCameras: Set<string>;
  localStream?: ZegoLocalStream;
  joinRequested: boolean;
  joined: boolean;
  publishing: boolean;
  agentInstanceId?: string;
  agentStreamId?: string;
  playback?: Playback;
  unsubscribe?: () => void;
};

function startAgent(type: AgentCallType, { roomId, userId, userStreamId }: RoomIds) {
  if (type === "liveDigitalHuman") return StartLiveDigitalHuman({ roomId });
  const start = { normal: Start, digitalHuman: StartDigitalHuman, video: StartVideo }[type];
  return start(roomId, userId, userStreamId);
}

async function stopAgent(instanceId: string) {
  try {
    await Stop(instanceId);
  } catch (error) {
    logger.error("ROOM", "Could not stop Agent", { instanceId, error });
  }
}

function stopTracks(stream: ZegoLocalStream) {
  stream.getTracks().forEach((track) => track.stop());
}

export function useRoom(onDisconnect: (message: string) => void) {
  const legacyManager = ExpressManager.getInstance();
  const agentStatus = ref(AgentStatus.IDLE);
  const agentUserId = ref("");
  const agentInstanceId = ref("");
  const currentCallType = ref<AgentCallType>();
  const connecting = ref(false);
  const closing = ref(false);
  const isLogin = computed(() => currentCallType.value !== undefined && !connecting.value);
  const micOn = ref(true);
  const cameraOn = ref(true);
  const cameraBusy = ref(false);
  const cameraIds = ref<string[]>([]);
  const cameraCount = computed(() => cameraIds.value.length);
  const { messages, clearMessages, setupEventListeners } = useChat();
  let active: Session | undefined;

  async function close(waitForAgent = true) {
    const session = active;
    if (!session) return;
    active = undefined;
    closing.value = true;
    session.lifetime.abort();
    const { manager, ids, playback, localStream } = session;
    const stop = session.agentInstanceId ? stopAgent(session.agentInstanceId) : undefined;
    if (session.type !== "video" && waitForAgent) await stop;

    const release = async (action: () => void | Promise<void>) => {
      try {
        await action();
      } catch (error) {
        logger.warn("ROOM", "Could not release an RTC resource", { roomId: ids.roomId, error });
      }
    };
    if (session.unsubscribe) await release(session.unsubscribe);
    if (playback) await release(() => manager.stopPlayingStream(playback.id));
    if (session.publishing) await release(() => manager.stopPublishingStream(ids.userStreamId));
    if (localStream) {
      await release(async () => {
        try {
          await manager.destroyLocalStream(localStream);
        } catch (error) {
          stopTracks(localStream);
          throw error;
        }
      });
    }
    if (session.joinRequested) await release(() => manager.logoutRoom());
    if (session.type === "video") await release(() => manager.destroyed());

    currentCallType.value = undefined;
    connecting.value = false;
    agentInstanceId.value = "";
    agentUserId.value = "";
    clearMessages();
    closing.value = false;
  }

  async function playRemote(session: Session, id: string) {
    if (active !== session || session.playback?.id === id) return;
    const { manager } = session;
    if (session.playback) manager.stopPlayingStream(session.playback.id);
    const playback: Playback = { id };
    session.playback = playback;
    try {
      const stream = await manager.startPlayingStream(id, session.type === "video" ? { video: false } : undefined);
      if (active !== session || session.playback !== playback) return;
      const view = manager.createRemoteStreamView(stream);
      playback.view = view;
      view?.playAudio();
      if (session.type !== "video" && session.openCameras.has(id)) {
        view?.playVideo("remoteSteamView");
      }
    } catch (error) {
      if (active !== session || session.playback !== playback) return;
      // Keep ownership so closing this call can still stop a partially started player.
      logger.error("ROOM", "Could not play Agent stream", { id, error });
    }
  }

  function playVideoAgent(session: Session) {
    const id = session.agentStreamId;
    if (id && session.availableStreams.has(id)) void playRemote(session, id);
  }

  function listen(session: Session) {
    const { manager, ids, type } = session;
    const engine = manager.getExpress();
    if (!engine) throw new Error("Express SDK is not initialized.");
    const isActive = () => active === session;
    const subscriptions: Array<() => void> = [];
    session.unsubscribe = () => subscriptions.forEach((unsubscribe) => unsubscribe());
    function on<K extends keyof ZegoEvent>(event: K, callback: ZegoEvent[K]) {
      engine!.on(event, callback);
      subscriptions.push(() => engine!.off(event, callback));
    }
    function disconnect(message: string) {
      if (!isActive()) return;
      void close(false).then(() => onDisconnect(message));
    }
    if (type === "video") {
      on("roomStateUpdate", (roomId, state) => {
        if (roomId === ids.roomId && session.joined && state === "DISCONNECTED") disconnect("Connection lost.");
      });
    }
    on("roomStateChanged", (roomId, state) => {
      if (roomId === ids.roomId && state === "KICKOUT") disconnect("您已在其他设备登录");
    });
    on("roomStreamUpdate", (roomId, updateType, streams) => {
      if (!isActive() || roomId !== ids.roomId) return;
      // The existing modes play the first announced stream as before.
      if (type !== "video") {
        if (updateType === "ADD" && streams[0]) void playRemote(session, streams[0].streamID);
        return;
      }
      for (const { streamID } of streams) {
        if (updateType === "ADD") {
          session.availableStreams.add(streamID);
        } else {
          session.availableStreams.delete(streamID);
          session.openCameras.delete(streamID);
          if (session.playback?.id === streamID) {
            session.playback = undefined;
            manager.stopPlayingStream(streamID);
          }
        }
      }
      playVideoAgent(session);
    });
    if (type !== "video") {
      on("remoteCameraStatusUpdate", (id, state) => {
        if (!isActive()) return;
        if (state === "OPEN") {
          session.openCameras.add(id);
          if (session.playback?.id === id) session.playback.view?.playVideo("remoteSteamView");
        } else {
          session.openCameras.delete(id);
        }
      });
    }
    subscriptions.push(setupEventListeners(engine, isActive, (status) => { agentStatus.value = status; }));
  }

  async function capture(session: Session) {
    const video = session.type === "video";
    let stream: ZegoLocalStream;
    try {
      stream = await (video ? session.manager.createLocalStream(true) : session.manager.createAudioStream());
    } catch (error) {
      if (!video) throw error;
      logger.warn("ROOM", "Could not capture camera and microphone", { error });
      throw new Error("Unable to access the camera and microphone. Check your permissions and devices.");
    }
    if (active !== session) {
      stopTracks(stream);
      return;
    }

    session.localStream = stream;
    if (video) {
      if (!stream.getAudioTracks().length || !stream.getVideoTracks().length) {
        throw new Error("Video calls require a working camera and microphone.");
      }
      void session.manager.getExpress()?.getCameras().then((cameras) => {
        if (active === session) {
          cameraIds.value = [...new Set(cameras.map(({ deviceID }) => deviceID).filter(Boolean))];
        }
      }).catch((error) => logger.warn("ROOM", "Could not list cameras", { error }));
    }
    return stream;
  }

  function publish(session: Session, stream: ZegoLocalStream) {
    const { manager, ids, lifetime } = session;
    const startPublishing = () => {
      session.publishing = manager.startPublishingStream(ids.userStreamId, stream);
      return session.publishing;
    };
    if (session.type !== "video") return Promise.resolve(startPublishing());
    const engine = manager.getExpress();
    if (!engine) throw new Error("Express SDK is not initialized.");
    return new Promise<void>((resolve, reject) => {
      const signal = lifetime.signal;
      function finish(error?: unknown) {
        clearTimeout(timeout);
        signal.removeEventListener("abort", onAbort);
        engine!.off("publisherStateUpdate", onPublisherState);
        if (error) reject(error);
        else resolve();
      }
      function onAbort() {
        finish(new Error("Call cancelled."));
      }
      function onPublisherState({ streamID, state, errorCode }: ZegoPublisherState) {
        if (streamID !== ids.userStreamId) return;
        if (state === "PUBLISHING") finish();
        else if (state === "NO_PUBLISH" && errorCode) {
          finish(new Error(`Could not publish the local stream (${errorCode}).`));
        }
      }
      const timeout = setTimeout(() => finish(new Error("Publishing the local stream timed out.")), 15000);
      signal.addEventListener("abort", onAbort, { once: true });
      engine.on("publisherStateUpdate", onPublisherState);
      try {
        if (!startPublishing()) finish(new Error("Could not publish the local stream."));
      } catch (error) {
        finish(error);
      }
    });
  }

  async function start(type: AgentCallType, ids: RoomIds) {
    if (active || closing.value) return;
    const video = type === "video";
    if (video && !navigator.mediaDevices?.getUserMedia) {
      throw new Error("Video calls require camera and microphone access over HTTPS or localhost.");
    }

    const manager = video ? ExpressManager.createSession() : legacyManager;
    const session: Session = {
      type, ids, manager, lifetime: new AbortController(),
      availableStreams: new Set(), openCameras: new Set(),
      joinRequested: false, joined: false, publishing: false,
    };
    active = session;
    currentCallType.value = type;
    connecting.value = true;
    agentStatus.value = AgentStatus.IDLE;
    micOn.value = true;
    cameraOn.value = true;
    cameraBusy.value = false;
    cameraIds.value = [];

    try {
      if (!manager.getExpress()) {
        await manager.initSDK(config.zego.appId, config.zego.server, video ? ZegoScenario.StandardVideoCall : undefined);
      }
      if (active !== session) return;
      listen(session);

      // Video requests both permissions together when the user starts the call.
      let stream = video ? await capture(session) : undefined;
      if (active !== session) return;
      const { token } = await GetZegoToken({ userId: ids.userId });
      if (active !== session) return;
      if (!token) throw createError.api("获取 token 失败", { canRetry: true });

      session.joinRequested = true;
      const login = await manager.loginRoom(ids.roomId, token, {
        userID: ids.userId,
        userName: ids.userName,
      });
      if (active !== session) return;
      if (!login) throw new Error("Could not join the call room.");
      session.joined = true;

      if (!video && type !== "liveDigitalHuman") stream = await capture(session);
      if (active !== session) return;
      if (stream) await publish(session, stream);
      if (active !== session) return;
      // Let an in-flight start finish so a late Agent can be stopped by its own ID.
      const result = await startAgent(type, session.ids).catch((error: unknown) => {
        if (video) throw error;
        logger.error("ROOM", "AI Agent 服务启动失败", { type, error });
        throw createError.business("并发已满，语音互动启动失败", { canRetry: true });
      });
      if (active !== session) {
        if (result.agent_instance_id) void stopAgent(result.agent_instance_id);
        return;
      }
      session.agentInstanceId = result.agent_instance_id;
      session.agentStreamId = result.agent_stream_id;
      agentInstanceId.value = result.agent_instance_id || "";
      agentUserId.value = result.agent_user_id || "";
      if (video) playVideoAgent(session);
      connecting.value = false;
    } catch (error) {
      if (active !== session) return;
      await close();
      throw error;
    }
  }

  function attachVideoPreview(view: HTMLElement) {
    if (active?.type === "video") {
      active.localStream?.playVideo(view, { objectFit: "contain", enableAutoplayDialog: false });
    }
  }

  function toggleMic() {
    const session = active;
    if (!session?.localStream) return;
    if (!session.manager.getExpress()?.mutePublishStreamAudio(session.localStream, micOn.value)) {
      throw new Error("Could not change the microphone setting.");
    }
    micOn.value = !micOn.value;
  }

  async function changeCamera(action: (session: Session, stream: ZegoLocalStream) => Promise<void>) {
    const session = active;
    if (session?.type !== "video" || !session.localStream || cameraBusy.value) return;
    const stream = session.localStream;
    cameraBusy.value = true;
    try {
      await action(session, stream);
    } finally {
      if (active === session) cameraBusy.value = false;
      else stopTracks(stream);
    }
  }

  function toggleCamera() {
    return changeCamera(async (session, stream) => {
      const enable = !cameraOn.value;
      if (!await session.manager.getExpress()?.enableVideoCaptureDevice(stream, enable)) {
        throw new Error("Could not change the camera setting.");
      }
      if (active === session) cameraOn.value = enable;
    });
  }

  function switchCamera() {
    return changeCamera(async (session, stream) => {
      const devices = cameraIds.value;
      if (!cameraOn.value || devices.length < 2) return;
      const currentId = stream.videoDeviceId || stream.getVideoTracks()[0]?.getSettings().deviceId || "";
      const nextId = devices[(devices.indexOf(currentId) + 1) % devices.length];
      const result = await session.manager.getExpress()?.useVideoDevice(stream, nextId);
      if (!result || result.errorCode !== 0) throw new Error("Could not switch cameras.");
    });
  }

  onBeforeUnmount(() => { void close(); });
  return {
    agentInstanceId, agentStatus, agentUserId, cameraBusy, cameraCount, cameraOn,
    closing, connecting, currentCallType, isLogin, messages, micOn, attachVideoPreview, close, start,
    switchCamera, toggleCamera, toggleMic,
  };
}

export type Room = ReturnType<typeof useRoom>;
