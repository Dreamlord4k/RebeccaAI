import { contextBridge, ipcRenderer } from 'electron';
import { IPC_CHANNELS } from '../shared/ipc';
import type { AssistantApi } from '../shared/contracts';

const assistant: AssistantApi = {
  getVersion: () => ipcRenderer.invoke(IPC_CHANNELS.version),
  openControl: () => ipcRenderer.invoke(IPC_CHANNELS.openControl),
  drag: (action) => ipcRenderer.invoke(IPC_CHANNELS.drag, action),
};

contextBridge.exposeInMainWorld('assistant', Object.freeze(assistant));
