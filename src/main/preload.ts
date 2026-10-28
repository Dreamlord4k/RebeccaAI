import { contextBridge, ipcRenderer } from 'electron';
import { IPC_CHANNELS } from '../shared/ipc';
import type { AssistantApi } from '../shared/contracts';

const assistant: AssistantApi = {
  getVersion: () => ipcRenderer.invoke(IPC_CHANNELS.version),
  openControl: () => ipcRenderer.invoke(IPC_CHANNELS.openControl),
};

contextBridge.exposeInMainWorld('assistant', Object.freeze(assistant));
