export {};

declare global {
  interface Window {
    assistant?: { runtime: 'electron' };
  }
}
