export function hasDesktopBridge(): boolean {
  return window.assistant?.runtime === 'electron';
}
