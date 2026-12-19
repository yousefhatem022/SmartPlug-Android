import { useCallback, useEffect, useMemo, useState } from 'react';
import type { FormEvent, ReactNode } from 'react';
import {
  Activity, AlertTriangle, Bolt, CheckCircle2, Clock3, History, LogOut,
  Power, RefreshCw, Shield, Thermometer, Wifi, Zap,
} from 'lucide-react';
import {
  Area, AreaChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from 'recharts';

const API = import.meta.env.VITE_API_URL || 'http://localhost:8000';

type Telemetry = {
  timestamp: string;
  voltageV: number | null;
  currentA: number | null;
  apparentPowerVA: number | null;
  apparentEnergyVAh: number | null;
  temperatureC: number | null;
  relayOn: boolean | null;
  loadConnected: boolean | null;
  faultCode: number | null;
};
type Device = {
  deviceId: string;
  online: boolean;
  relayOn: boolean;
  faultCode: number;
  lastSeen: string | null;
  lastTelemetry: Record<string, number | boolean | null> | null;
};
type DeviceEvent = {
  id: number;
  type: string;
  severity: string;
  message: string;
  timestamp: string;
};
type DeviceCommand = {
  commandId: string;
  command: string;
  payload: Record<string, unknown>;
  state: string;
  accepted: boolean | null;
  responseMessage: string | null;
  createdAt: string;
  acknowledgedAt: string | null;
};
type CommandResponse = { commandId: string; state: string; message?: string };

function App() {
  const [token, setToken] = useState(() => localStorage.getItem('sp_token') || '');
  const [username, setUsername] = useState('admin');
  const [password, setPassword] = useState('');
  const [device, setDevice] = useState<Device | null>(null);
  const [history, setHistory] = useState<Telemetry[]>([]);
  const [events, setEvents] = useState<DeviceEvent[]>([]);
  const [commands, setCommands] = useState<DeviceCommand[]>([]);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');
  const [busy, setBusy] = useState(false);
  const [limit, setLimit] = useState(8);
  const [tempLimit, setTempLimit] = useState(60);
  const [limitEnabled, setLimitEnabled] = useState(true);

  const request = useCallback(async (path: string, options: RequestInit = {}) => {
    const response = await fetch(API + path, {
      ...options,
      headers: {
        'Content-Type': 'application/json',
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        ...(options.headers || {}),
      },
    });
    if (!response.ok) {
      let message = `HTTP ${response.status}`;
      try { message = (await response.json()).detail || message; } catch { /* keep HTTP message */ }
      if (response.status === 401) {
        localStorage.removeItem('sp_token');
        setToken('');
      }
      throw new Error(message);
    }
    return response.json();
  }, [token]);

  const refresh = useCallback(async () => {
    if (!token) return;
    try {
      const [d, h, e, c] = await Promise.all([
        request('/api/device'),
        request('/api/telemetry?limit=120'),
        request('/api/events?limit=12'),
        request('/api/commands?limit=10'),
      ]);
      setDevice(d);
      setHistory(h);
      setEvents(e);
      setCommands(c);
      setError('');
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
  }, [request, token]);

  useEffect(() => {
    if (!token) return;
    void refresh();
    const timer = window.setInterval(() => void refresh(), 3000);
    return () => window.clearInterval(timer);
  }, [refresh, token]);

  async function login(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    try {
      const response = await fetch(API + '/api/auth/login', {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ username, password }),
      });
      if (!response.ok) throw new Error((await response.json()).detail || 'Login failed');
      const data = await response.json();
      localStorage.setItem('sp_token', data.accessToken);
      setToken(data.accessToken);
      setPassword('');
      setError('');
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally { setBusy(false); }
  }

  async function sendCommand(path: string, body?: unknown, label = 'Command') {
    setBusy(true);
    setNotice('');
    try {
      const result = await request(path, {
        method: 'POST', body: JSON.stringify(body ?? {}),
      }) as CommandResponse;
      setNotice(`${label} queued. Waiting for ESP32 acknowledgement; this is not yet confirmation that the relay changed.`);
      await refresh();
      return result;
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally { setBusy(false); }
  }

  function signOut() {
    localStorage.removeItem('sp_token');
    setToken(''); setDevice(null); setHistory([]); setEvents([]); setCommands([]);
  }

  const latest = device?.lastTelemetry || {};
  const chart = useMemo(() => history.map((item) => ({
    ...item,
    time: new Date(item.timestamp).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' }),
  })), [history]);
  const pendingCommands = commands.filter((item) => item.state === 'queued' || item.state === 'published').length;

  if (!token) return (
    <main className="login">
      <form className="login-card" onSubmit={login}>
        <div className="brand-mark"><Bolt /></div>
        <p className="eyebrow">POWER MANAGEMENT PLATFORM</p>
        <h1>SmartPlug <span>IoT</span></h1>
        <p className="muted">Sign in to monitor and control your device.</p>
        <label>Username<input autoComplete="username" value={username} onChange={(e) => setUsername(e.target.value)} /></label>
        <label>Password<input type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} /></label>
        <button className="primary full" disabled={busy}>{busy ? 'Signing in…' : 'Sign in'}</button>
        {error && <p className="error">{error}</p>}
      </form>
    </main>
  );

  return (
    <main className="shell">
      <aside className="sidebar">
        <div className="brand"><div className="brand-mark"><Bolt /></div><div><b>SmartPlug</b><small>CONTROL CENTER</small></div></div>
        <div className="nav-active"><Activity size={18} /> Overview</div>
        <div className="side-bottom">
          <span className="muted">CONNECTED DEVICE</span>
          <b>{device?.deviceId || 'smartplug-01'}</b>
          <span className="side-device-state"><i className={device?.online ? 'dot-online' : 'dot-offline'} />{device?.online ? 'Online' : 'Offline'}</span>
          <button className="ghost signout" onClick={signOut}><LogOut size={15} /> Sign out</button>
        </div>
      </aside>

      <section className="content">
        <header>
          <div><p className="eyebrow">OVERVIEW / DEVICE</p><h1>Power monitoring</h1><p className="muted">Live electrical measurements and safety controls.</p></div>
          <div className={`status ${device?.online ? 'online' : 'offline'}`}>
            <i />{device?.online ? 'Device online' : 'Device offline'}
            <button className="icon-btn" onClick={() => void refresh()} title="Refresh"><RefreshCw size={16} /></button>
          </div>
        </header>

        {error && <div className="notice error-notice"><AlertTriangle size={17} />{error}</div>}
        {notice && <div className="notice info-notice"><Clock3 size={17} />{notice}</div>}

        <div className="metrics">
          <Metric icon={<Zap />} label="Voltage" value={fmt(latest.voltageV, 1)} unit="V" />
          <Metric icon={<Activity />} label="Current" value={fmt(latest.currentA, 2)} unit="A" />
          <Metric icon={<Bolt />} label="Apparent power" value={fmt(latest.apparentPowerVA, 0)} unit="VA" />
          <Metric icon={<Thermometer />} label="Temperature" value={fmt(latest.temperatureC, 1)} unit="°C" />
        </div>

        <div className="main-grid">
          <article className="panel chart-panel">
            <div className="panel-head"><div><h2>Power history</h2><p className="muted">Apparent power · recent samples</p></div><span className="tag">LIVE</span></div>
            <div className="chart">
              {chart.length ? <ResponsiveContainer width="100%" height="100%"><AreaChart data={chart}>
                <defs><linearGradient id="powerFill" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stopColor="#4f8cff" stopOpacity={0.32} /><stop offset="100%" stopColor="#4f8cff" stopOpacity={0} /></linearGradient></defs>
                <CartesianGrid strokeDasharray="3 3" stroke="#243149" vertical={false} />
                <XAxis dataKey="time" tick={{ fill: '#8190a8', fontSize: 11 }} axisLine={false} tickLine={false} minTickGap={28} />
                <YAxis tick={{ fill: '#8190a8', fontSize: 11 }} axisLine={false} tickLine={false} width={48} />
                <Tooltip contentStyle={{ background: '#111c2f', border: '1px solid #293a56', borderRadius: 10 }} />
                <Area type="monotone" dataKey="apparentPowerVA" name="Apparent power (VA)" stroke="#69a0ff" fill="url(#powerFill)" strokeWidth={2} connectNulls />
              </AreaChart></ResponsiveContainer> : <div className="empty-chart"><Activity size={24} /><span>Waiting for telemetry samples…</span></div>}
            </div>
          </article>

          <article className="panel relay-panel">
            <div className="panel-head"><div><h2>Smart relay</h2><p className="muted">Remote load switching</p></div><Power /></div>
            <div className={`power-orb ${device?.relayOn ? 'is-on' : ''}`}><Power size={34} /></div>
            <h2 className="relay-state">{device?.relayOn ? 'ON' : 'OFF'}</h2>
            <p className="muted">{device?.relayOn ? 'Load is enabled' : 'Load is disconnected'}</p>
            <button disabled={busy || !device?.online || !!device?.faultCode} className={device?.relayOn ? 'danger full' : 'primary full'} onClick={() => void sendCommand('/api/commands/relay', { on: !device?.relayOn }, 'Relay command')}>
              {device?.relayOn ? 'Turn off' : 'Turn on'}
            </button>
            {!!device?.faultCode && <p className="error">Protection fault {device.faultCode}: relay locked</p>}
            {!device?.online && <p className="hint">Relay control is disabled while the device is offline.</p>}
          </article>
        </div>

        <div className="lower-grid">
          <article className="panel">
            <div className="panel-head"><div><h2>Protection settings</h2><p className="muted">Limits are enforced locally by ESP32.</p></div><Shield /></div>
            <label className="setting"><span>Current limit <b>{limit.toFixed(1)} A</b></span><input type="range" min="0.2" max="10" step="0.1" value={limit} onChange={(e) => setLimit(Number(e.target.value))} /></label>
            <label className="setting"><span>Temperature limit <b>{tempLimit} °C</b></span><input type="range" min="25" max="90" step="1" value={tempLimit} onChange={(e) => setTempLimit(Number(e.target.value))} /></label>
            <label className="check"><input type="checkbox" checked={limitEnabled} onChange={(e) => setLimitEnabled(e.target.checked)} /> Enable current limit</label>
            <button className="secondary full" disabled={busy || !device?.online} onClick={() => void sendCommand('/api/commands/limits', { currentLimitA: limit, temperatureLimitC: tempLimit, currentLimitEnabled: limitEnabled }, 'Protection settings')}>Save protection limits</button>
          </article>

          <article className="panel">
            <div className="panel-head"><div><h2>Safety & energy</h2><p className="muted">Device-reported status</p></div><Shield /></div>
            <div className="safety-row"><span>Protection status</span><b className={device?.faultCode ? 'bad' : 'good'}>{device?.faultCode ? `FAULT ${device.faultCode}` : 'SAFE'}</b></div>
            <div className="safety-row"><span>Load detected</span><b>{latest.loadConnected === true ? 'YES' : latest.loadConnected === false ? 'NO' : '—'}</b></div>
            <div className="safety-row"><span>Apparent energy</span><b>{fmt(latest.apparentEnergyVAh, 2)} VAh</b></div>
            <button className="secondary full" disabled={busy || !device?.online || !device?.faultCode} onClick={() => void sendCommand('/api/commands/reset-fault', undefined, 'Fault reset')}>Request safe fault reset</button>
            <button className="danger-outline full" disabled={busy || !device?.online} onClick={() => void sendCommand('/api/commands/emergency-stop', undefined, 'Emergency stop')}>Emergency stop</button>
            <p className="hint">Energy is shown as VAh (apparent energy), not billed kWh.</p>
          </article>
        </div>

        <div className="activity-grid">
          <article className="panel activity-panel">
            <div className="panel-head"><div><h2>Recent events</h2><p className="muted">Device and protection activity</p></div><History /></div>
            {events.length ? <div className="activity-list">{events.map((event) => <div className="activity-item" key={event.id}>
              <span className={`event-marker ${event.severity.toLowerCase()}`}><Activity size={14} /></span>
              <div className="activity-copy"><b>{event.message}</b><small>{event.type} · {dateTime(event.timestamp)}</small></div>
              <span className={`severity ${event.severity.toLowerCase()}`}>{event.severity}</span>
            </div>)}</div> : <Empty label="No device events recorded yet." />}
          </article>

          <article className="panel activity-panel">
            <div className="panel-head"><div><h2>Command history</h2><p className="muted">Cloud requests and ESP32 acknowledgements</p></div><Wifi /></div>
            <div className="command-summary"><span>{commands.length} recent</span><span>{pendingCommands} awaiting acknowledgement</span></div>
            {commands.length ? <div className="activity-list">{commands.map((item) => <div className="activity-item command-item" key={item.commandId}>
              <span className={`command-marker ${item.state}`}>
                {item.state === 'acknowledged' ? <CheckCircle2 size={14} /> : item.state === 'rejected' || item.state === 'failed' || item.state === 'publish_failed' ? <AlertTriangle size={14} /> : <Clock3 size={14} />}
              </span>
              <div className="activity-copy"><b>{commandLabel(item.command)}</b><small>{dateTime(item.createdAt)}{item.responseMessage ? ` · ${item.responseMessage}` : ''}</small></div>
              <span className={`severity ${item.state}`}>{item.state}</span>
            </div>)}</div> : <Empty label="No commands have been sent yet." />}
          </article>
        </div>

        <footer>SmartPlug IoT · Private device platform <span>Measurements are indicative until sensor calibration is completed.</span></footer>
      </section>
    </main>
  );
}

function fmt(value: unknown, digits: number) {
  return typeof value === 'number' && Number.isFinite(value) ? value.toFixed(digits) : '—';
}
function dateTime(value: string) {
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? value : date.toLocaleString();
}
function commandLabel(command: string) {
  const labels: Record<string, string> = {
    set_relay: 'Relay control', set_limits: 'Update protection limits',
    reset_fault: 'Reset protection fault', emergency_stop: 'Emergency stop',
  };
  return labels[command] || command;
}
function Metric({ icon, label, value, unit }: { icon: ReactNode; label: string; value: string; unit: string }) {
  return <article className="metric"><div className="metric-icon">{icon}</div><span>{label}</span><strong>{value}<small> {unit}</small></strong></article>;
}
function Empty({ label }: { label: string }) {
  return <div className="empty-state"><History size={20} /><span>{label}</span></div>;
}

export default App;
