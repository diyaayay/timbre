import { useCallback, useEffect, useRef, useState } from 'react'
import { wasmReady } from '../lib/wasm'
import workletUrl from './recorder-worklet.js?url'

// Everything downstream (the WASM effects, the session mixer) assumes this.
// The browser resamples the microphone to it for us.
export const SAMPLE_RATE = 48_000

export type Clip = { samples: Float32Array; sampleRate: number }
type RecorderStatus = 'idle' | 'starting' | 'recording'

// If the mic opens but no audio arrives within this long, give up rather
// than sit on "Starting…" forever.
const FIRST_BATCH_TIMEOUT_MS = 5_000

// The API accepts uploads to 100 MB; 16-bit mono at 48 kHz is ~5.8 MB a
// minute, so stop well before a take could be rejected after the fact.
const MAX_SECONDS = 15 * 60

// getUserMedia rejects with a DOMException whose `name` is the useful part;
// its message is written for developers. Say what the person can do about it.
function describeMediaError(e: unknown): string {
  const name = e instanceof DOMException ? e.name : ''
  switch (name) {
    case 'NotAllowedError':
    case 'PermissionDeniedError':
      return 'Microphone access was blocked. Allow it for this site in the browser and try again.'
    case 'NotFoundError':
    case 'DevicesNotFoundError':
      return 'No microphone was found. Plug one in or check the system input settings.'
    case 'NotReadableError':
    case 'TrackStartError':
      return 'The microphone is in use by another application or could not be started.'
    case 'OverconstrainedError':
      return 'The microphone does not support the requested settings.'
    case 'SecurityError':
      return 'Microphone access needs a secure page: use https or localhost.'
    default:
      return e instanceof Error ? e.message : String(e)
  }
}

type Graph = {
  stream: MediaStream
  context: AudioContext
  node: AudioWorkletNode
}

/**
 * Microphone capture to raw Float32 PCM.
 *
 * `start` opens the mic, builds `mic -> AudioWorklet` and collects the
 * worklet's batches. `stop` drains the worklet, tears the graph down, and
 * returns the whole clip. `level` is the RMS of the latest batch, computed
 * in Rust, for a meter.
 */
export type RecorderOptions = {
  /**
   * Streaming mode: each batch is handed to this callback as it arrives and
   * is not kept, so memory stays flat however long the session runs.
   * `stop` then returns an empty clip.
   */
  onBatch?: (samples: Float32Array) => void
}

export function useRecorder({ onBatch }: RecorderOptions = {}) {
  const [status, setStatus] = useState<RecorderStatus>('idle')
  const [level, setLevel] = useState(0)
  const [seconds, setSeconds] = useState(0)
  const [error, setError] = useState<string | null>(null)
  // Set when the take must end for a reason the user did not choose. The
  // component reacts by calling `stop`, so the captured audio is kept.
  const [interruption, setInterruption] = useState<string | null>(null)

  const graph = useRef<Graph | null>(null)
  const chunks = useRef<Float32Array[]>([])
  const frames = useRef(0)
  const firstBatchTimer = useRef<number | null>(null)

  const teardown = useCallback(() => {
    if (firstBatchTimer.current !== null) {
      window.clearTimeout(firstBatchTimer.current)
      firstBatchTimer.current = null
    }
    const g = graph.current
    if (!g) return
    g.node.port.onmessage = null
    g.node.disconnect()
    g.stream.getTracks().forEach((t) => t.stop())
    void g.context.close()
    graph.current = null
  }, [])

  // If the component unmounts mid-recording, release the microphone.
  useEffect(() => teardown, [teardown])

  const start = useCallback(async () => {
    setError(null)
    setInterruption(null)
    setStatus('starting')
    let stream: MediaStream | null = null
    let context: AudioContext | null = null
    try {
      // On plain http from another machine the API is simply absent.
      if (!navigator.mediaDevices?.getUserMedia) {
        throw new DOMException('insecure context', 'SecurityError')
      }
      const kit = await wasmReady
      stream = await navigator.mediaDevices.getUserMedia({
        audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true },
      })
      context = new AudioContext({ sampleRate: SAMPLE_RATE })
      await context.audioWorklet.addModule(workletUrl)
      const node = new AudioWorkletNode(context, 'recorder', { numberOfOutputs: 0 })
      const sampleRate = context.sampleRate

      chunks.current = []
      frames.current = 0
      setSeconds(0)
      node.port.onmessage = (event: MessageEvent<Float32Array | string>) => {
        if (typeof event.data === 'string') return // 'flushed', handled in stop
        // The mic pipeline takes a few hundred ms to deliver its first
        // batch. Only now is audio really being captured, so only now does
        // the UI say "recording"; the timer counts captured samples.
        if (frames.current === 0) {
          if (firstBatchTimer.current !== null) window.clearTimeout(firstBatchTimer.current)
          firstBatchTimer.current = null
          setStatus('recording')
        }
        if (onBatch) onBatch(event.data)
        else chunks.current.push(event.data)
        frames.current += event.data.length
        setLevel(kit.rms_level(event.data))
        setSeconds(frames.current / sampleRate)
        if (frames.current >= MAX_SECONDS * sampleRate) {
          setInterruption(`Stopped at the ${MAX_SECONDS / 60} minute limit; the take was kept.`)
        }
      }

      // A USB mic being unplugged, or the OS revoking access, ends the track.
      // The worklet would just go quiet and the timer would freeze.
      stream.getAudioTracks()[0]?.addEventListener('ended', () => {
        if (graph.current)
          setInterruption('The microphone was disconnected; the take so far was kept.')
      })

      context.createMediaStreamSource(stream).connect(node)
      graph.current = { stream, context, node }
      // Some browsers create the context suspended even inside a click handler.
      await context.resume()

      firstBatchTimer.current = window.setTimeout(() => {
        if (frames.current > 0) return
        teardown()
        setStatus('idle')
        setError('No audio is arriving from the microphone. Check the input device and try again.')
      }, FIRST_BATCH_TIMEOUT_MS)
    } catch (e) {
      // Release whatever was acquired before the failure so the mic
      // indicator does not stay on.
      stream?.getTracks().forEach((t) => t.stop())
      void context?.close()
      graph.current = null
      setStatus('idle')
      setError(describeMediaError(e))
    }
  }, [teardown, onBatch])

  const stop = useCallback(async (): Promise<Clip | null> => {
    const g = graph.current
    if (!g) return null

    // Ask the worklet for its partial last batch and wait for it to arrive.
    await new Promise<void>((resolve) => {
      const previous = g.node.port.onmessage
      g.node.port.onmessage = (event: MessageEvent<Float32Array | string>) => {
        if (event.data === 'flushed') resolve()
        else previous?.call(g.node.port, event)
      }
      g.node.port.postMessage('flush')
    })

    const sampleRate = g.context.sampleRate
    teardown()
    setStatus('idle')
    setLevel(0)

    const kept = chunks.current.reduce((n, c) => n + c.length, 0)
    const samples = new Float32Array(kept)
    let offset = 0
    for (const chunk of chunks.current) {
      samples.set(chunk, offset)
      offset += chunk.length
    }
    chunks.current = []
    return { samples, sampleRate }
  }, [teardown])

  return { status, level, seconds, error, interruption, start, stop }
}
