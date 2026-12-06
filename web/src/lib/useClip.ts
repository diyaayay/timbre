import { useEffect, useState } from 'react'
import { audioUrl } from './api'
import { wasmReady } from './wasm'

export type Clip = { samples: Float32Array; sampleRate: number }

/**
 * Fetch a saved recording and decode it in Rust, once per recording. The
 * player draws its waveform from the samples and the effects run on them.
 */
export function useClip(id: number): { clip: Clip | null; error: string | null } {
  const [clip, setClip] = useState<Clip | null>(null)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false
    setClip(null)
    setError(null)
    ;(async () => {
      try {
        const [kit, res] = await Promise.all([wasmReady, fetch(audioUrl(id))])
        if (!res.ok) throw new Error(`${res.status} ${res.statusText}`)
        const decoded = kit.decode_wav(new Uint8Array(await res.arrayBuffer()))
        let fresh: Clip
        try {
          fresh = { samples: decoded.samples(), sampleRate: decoded.sample_rate }
        } finally {
          decoded.free() // wasm-bindgen objects hold WASM memory until freed
        }
        if (!cancelled) setClip(fresh)
      } catch (e) {
        if (!cancelled) setError(e instanceof Error ? e.message : String(e))
      }
    })()
    return () => {
      cancelled = true
    }
  }, [id])

  return { clip, error }
}
