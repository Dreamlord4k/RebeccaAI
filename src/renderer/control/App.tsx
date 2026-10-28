import { hasDesktopBridge } from '../shared/bridge';
import { useEffect, useState } from 'react';

export default function App() {
  const [version, setVersion] = useState<string | null>(null);
  useEffect(() => {
    void window.assistant?.getVersion().then(setVersion).catch(() => setVersion(null));
  }, []);
  return (
    <main className="shell">
      <header className="topbar">
        <span className="mark" aria-hidden="true" />
        <strong>RebeccAI</strong>
        <span className="topbar-note">Центр управления</span>
      </header>
      <div className="content">
        <h1>Пока тихо.</h1>
        <p>Каркас помощника запущен. Настройки и функции появятся на следующих этапах.</p>
        <div className="status" role="status">
          <span className="status-dot" />
          {hasDesktopBridge()
            ? `Окно подключено${version ? ` · v${version}` : ''}`
            : 'Связь с приложением недоступна'}
        </div>
      </div>
      <footer>Локальное приложение · macOS</footer>
    </main>
  );
}
