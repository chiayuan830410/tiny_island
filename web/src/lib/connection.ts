import type { ConnStatus, ViewState } from '../types';
import { fetchState, isViewState } from './api';

export interface ConnectionHandlers {
  onState: (v: ViewState) => void;
  onStatus: (s: ConnStatus) => void;
}

const WS_RETRY_MS = 3000;
const POLL_MS = 1000;

/**
 * WebSocket first; on any failure fall back to polling /api/state once a second
 * while retrying the socket in the background. Polling stops the moment a
 * socket comes back up.
 */
export class Connection {
  private ws: WebSocket | null = null;
  private pollTimer: ReturnType<typeof setInterval> | null = null;
  private retryTimer: ReturnType<typeof setTimeout> | null = null;
  private stopped = false;

  constructor(private readonly h: ConnectionHandlers) {}

  start(): void {
    this.stopped = false;
    this.h.onStatus('connecting');
    this.openSocket();
  }

  stop(): void {
    this.stopped = true;
    this.stopPolling();
    if (this.retryTimer !== null) clearTimeout(this.retryTimer);
    this.retryTimer = null;
    const ws = this.ws;
    this.ws = null;
    ws?.close();
  }

  private wsUrl(): string {
    const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
    return `${proto}//${location.host}/ws`;
  }

  private openSocket(): void {
    if (this.stopped) return;
    let ws: WebSocket;
    try {
      ws = new WebSocket(this.wsUrl());
    } catch {
      this.degrade();
      return;
    }
    this.ws = ws;

    ws.onopen = () => {
      if (this.stopped) {
        ws.close();
        return;
      }
      this.stopPolling();
      this.h.onStatus('ws');
      // One immediate snapshot: the socket only speaks at the end of a sim-day,
      // which can be many seconds away at slow playback speeds.
      void this.pollOnce();
    };

    ws.onmessage = (ev: MessageEvent<string>) => {
      try {
        const v: unknown = JSON.parse(ev.data);
        if (isViewState(v)) this.h.onState(v);
      } catch {
        /* a malformed frame is not worth tearing the socket down for */
      }
    };

    ws.onerror = () => ws.close();

    ws.onclose = () => {
      if (this.ws === ws) this.ws = null;
      if (this.stopped) return;
      this.degrade();
    };
  }

  /** Drop to polling and schedule a socket retry. */
  private degrade(): void {
    this.startPolling();
    if (this.retryTimer === null) {
      this.retryTimer = setTimeout(() => {
        this.retryTimer = null;
        this.openSocket();
      }, WS_RETRY_MS);
    }
  }

  private startPolling(): void {
    if (this.pollTimer !== null) return;
    this.h.onStatus('poll');
    void this.pollOnce();
    this.pollTimer = setInterval(() => void this.pollOnce(), POLL_MS);
  }

  private stopPolling(): void {
    if (this.pollTimer !== null) clearInterval(this.pollTimer);
    this.pollTimer = null;
  }

  private async pollOnce(): Promise<void> {
    if (this.stopped) return;
    try {
      const v = await fetchState();
      if (v) this.h.onState(v);
    } catch {
      if (!this.stopped && this.ws === null) this.h.onStatus('down');
    }
  }
}
