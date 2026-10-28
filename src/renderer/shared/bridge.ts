export function hasDesktopBridge(): boolean {
  return typeof window.assistant?.getVersion === 'function';
}
