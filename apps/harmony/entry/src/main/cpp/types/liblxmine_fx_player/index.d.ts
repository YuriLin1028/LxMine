export interface NativeFxStatus {
  state: string; // 'idle' | 'loading' | 'playing' | 'paused' | 'completed' | 'error'
  positionMs: number;
  durationMs: number;
  sampleRate: number;
  channels: number;
  error: string;
  interrupted: boolean;
}

export const openUrl: (url: string, startMs: number, autoPlay: boolean) => boolean;
export const openFd: (fd: number, offset: number, size: number, startMs: number, autoPlay: boolean) => boolean;
export const pause: () => void;
export const resume: () => void;
export const seek: (positionMs: number) => void;
export const stop: () => void;
export const setVolume: (volume: number) => void;
export const setFx: (
  eqActive: boolean,
  b0: number,
  b1: number,
  b2: number,
  b3: number,
  b4: number,
  bassBoost: number,
  spatial: boolean,
  reverbMode: number
) => void;
export const getStatus: () => NativeFxStatus;
