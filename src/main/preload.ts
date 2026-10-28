import { contextBridge } from 'electron';

contextBridge.exposeInMainWorld('assistant', Object.freeze({ runtime: 'electron' }));
