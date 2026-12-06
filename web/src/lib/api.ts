// Thin client for the Phoenix JSON API. Same origin in dev through the Vite
// proxy and in prod because Phoenix serves the built app.

export type TranscriptionStatus = 'pending' | 'done' | 'failed' | null

export type Recording = {
  id: number
  title: string
  mime_type: string
  sample_rate: number
  duration_ms: number
  byte_size: number
  inserted_at: string
  transcript: string | null
  summary: string | null
  ai_title: string | null
  transcription_status: TranscriptionStatus
  transcription_error: string | null
}

type Envelope<T> = { data: T }
// Changeset errors are `{field: [messages]}`; Phoenix's own error pages
// (404, 413, 500) are `{detail: "message"}`.
type ErrorBody = { errors?: Record<string, string[] | string> }

export const audioUrl = (id: number) => `/api/recordings/${id}/audio`

export async function listRecordings(): Promise<Recording[]> {
  const res = await fetch('/api/recordings')
  await assertOk(res)
  return ((await res.json()) as Envelope<Recording[]>).data
}

export async function uploadRecording(wav: Uint8Array, title: string): Promise<Recording> {
  const body = new FormData()
  body.append('title', title)
  // TS 5.9 types Uint8Array over ArrayBufferLike, which Blob's signature rejects.
  body.append('file', new Blob([wav as BlobPart], { type: 'audio/wav' }), 'recording.wav')

  const res = await fetch('/api/recordings', { method: 'POST', body })
  await assertOk(res)
  return ((await res.json()) as Envelope<Recording>).data
}

export async function getRecording(id: number): Promise<Recording> {
  const res = await fetch(`/api/recordings/${id}`)
  await assertOk(res)
  return ((await res.json()) as Envelope<Recording>).data
}

// Starts the job; the server answers 202 with the recording marked pending.
export async function transcribeRecording(id: number): Promise<Recording> {
  const res = await fetch(`/api/recordings/${id}/transcribe`, { method: 'POST' })
  await assertOk(res)
  return ((await res.json()) as Envelope<Recording>).data
}

export type EffectStep =
  | { effect: 'high_pass' | 'low_pass'; params: { cutoff_hz: number } }
  | { effect: 'echo'; params: { delay_ms: number; feedback: number; mix: number } }
  | { effect: 'normalize'; params: { target_peak: number } }

// `steps` are in the order the effects run. `skipped` lists anything the
// model asked for that the server refused, with the reason.
// `id` names the logged run so it can be rated; null if it was not logged.
// `usage` is what the run cost: model turns, tokens and wall-clock time.
export type EffectPlan = {
  id: number | null
  steps: EffectStep[]
  skipped: { effect: string; reason: string }[]
  note: string | null
  usage: { turns: number; prompt_tokens: number; completion_tokens: number; duration_ms: number }
}

export type Rating = 'up' | 'down'

export async function suggestEffects(id: number, instruction: string): Promise<EffectPlan> {
  const res = await fetch(`/api/recordings/${id}/effects/suggest`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ instruction }),
  })
  await assertOk(res)
  return ((await res.json()) as Envelope<EffectPlan>).data
}

export async function rateSuggestion(id: number, rating: Rating): Promise<void> {
  const res = await fetch(`/api/suggestions/${id}/rating`, {
    method: 'PUT',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ rating }),
  })
  await assertOk(res)
}

export async function deleteRecording(id: number): Promise<void> {
  await assertOk(await fetch(`/api/recordings/${id}`, { method: 'DELETE' }))
}

// Turn a non-2xx response into an Error carrying the API's field messages,
// e.g. "data: not a RIFF/WAVE file", so the UI can show something useful.
async function assertOk(res: Response): Promise<void> {
  if (res.ok) return
  let detail = `${res.status} ${res.statusText}`
  try {
    const body = (await res.json()) as ErrorBody
    if (body.errors) {
      detail = Object.entries(body.errors)
        .map(([field, msgs]) => `${field}: ${Array.isArray(msgs) ? msgs.join(', ') : msgs}`)
        .join('; ')
    }
  } catch {
    // body was not JSON; keep the status line
  }
  throw new Error(detail)
}

export type Session = { slug: string; status: 'open' | 'mixed'; recording_id: number | null }

export async function createSession(): Promise<Session> {
  const res = await fetch('/api/sessions', { method: 'POST' })
  await assertOk(res)
  return ((await res.json()) as Envelope<Session>).data
}
