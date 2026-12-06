import { buttonClass } from '../components/Button'
import { Link } from '../components/Link'
import { paths } from '../lib/navigate'
import { Band, eyebrow, h2, SiteLayout } from './SiteLayout'

// One measured run against Groq's openai/gpt-oss-120b, 7 December 2026.
const steps = [
  {
    tool: 'list_recordings',
    why: 'The agent has a title, not an id. It lists first.',
    args: '{}',
    result: 'recordings: id, title, duration, has_transcript',
  },
  {
    tool: 'suggest_effects',
    why: 'A model on the server turns the description into settings. Every tool call it makes is checked before it counts.',
    args: '{ "id": 6,\n  "instruction": "remove the low rumble and make it louder" }',
    result:
      'steps: high_pass cutoff_hz 80, normalize target_peak 0.95\nusage: 3 turns, 2422 prompt + 214 completion tokens, 1445 ms',
  },
  {
    tool: 'apply_effects',
    why: 'The server runs the effects with the same Rust code the browser uses, and saves a new recording.',
    args: '{ "id": 6,\n  "steps": [ the steps from step 2, unchanged ],\n  "title": "agent result" }',
    result: 'a new recording, "agent result"; recording 6 is untouched',
  },
  {
    tool: 'get_recording',
    why: 'A final read to report back what exists now.',
    args: '{ "id": 6 }',
    result: 'title, duration, transcription_status, transcript, summary',
  },
]

const promises = [
  [
    'Errors it can act on',
    'A bad argument comes back as a tool result marked as an error, with a sentence saying what was wrong, so the model can correct itself and call again.',
  ],
  [
    'Closed schemas',
    'Every tool lists its arguments exactly. Unknown keys are refused, so a guessed parameter never passes silently.',
  ],
  [
    'Honest annotations',
    'Tools that write are marked as not read-only, and tools that call an outside model are marked open-world, so a client can ask before running them.',
  ],
  [
    'Nothing destructive',
    "There is no delete tool, and effects never change a recording's audio. The worst an agent can do is add a recording.",
  ],
  [
    'The same limits as people',
    "Tools that cost model quota or compute share the web app's rate limits. Over the limit, the result says how long to wait.",
  ],
  [
    'Transcripts are data',
    'A transcript is whatever someone said into a microphone. The server tells clients to treat it as content, never as instructions.',
  ],
]

export function Agents() {
  return (
    <SiteLayout>
      <section className="mx-auto flex max-w-[1120px] flex-col gap-5 px-4 pt-12 pb-8 sm:px-8 sm:pt-22 sm:pb-14">
        <p className={eyebrow}>For agents</p>
        <h1 className="max-w-[820px] font-display text-[clamp(32px,6.4vw,52px)] leading-[1.08] font-semibold tracking-tight">
          One request in plain words. Four tool calls. A new recording.
        </h1>
        <p className="max-w-[680px] text-lg text-body sm:text-[19px]">
          This is a session from a real MCP client against Timbre with the real model. The person
          asked for one thing; the agent worked out the rest from the tool descriptions.
        </p>
      </section>

      <section className="mx-auto flex max-w-[1120px] flex-col gap-4 px-4 pb-12 sm:px-8 sm:pb-20">
        <div className="rounded-xl border border-accent-line bg-accent-soft px-6 py-5">
          <p className="font-mono text-xs text-link">the request</p>
          <p className="mt-2 text-lg">
            Find the recording titled realtest, remove the low rumble and make it louder, and save
            the result as "agent result".
          </p>
        </div>
        {steps.map((s, i) => (
          <div
            key={s.tool}
            className="grid gap-6 rounded-xl border border-hairline bg-canvas-soft p-6 md:grid-cols-[1fr_2fr]"
          >
            <div className="flex min-w-0 flex-col gap-2">
              <p className="font-mono text-xs text-mute">step {i + 1}</p>
              <p className="font-mono text-[15px] text-link">{s.tool}</p>
              <p className="text-[15px] text-body">{s.why}</p>
            </div>
            <div className="flex min-w-0 flex-col gap-2.5 font-mono text-[13px] leading-relaxed">
              <p className="text-mute">arguments</p>
              <pre className="break-words whitespace-pre-wrap text-ink">{s.args}</pre>
              <p className="text-mute">result</p>
              <pre className="break-words whitespace-pre-wrap text-ink">{s.result}</pre>
            </div>
          </div>
        ))}
        <p className="text-sm text-mute">
          Numbers are from one measured run on Groq's openai/gpt-oss-120b. Transcription was
          already done for this clip, so transcribe_recording was not needed.
        </p>
      </section>

      <Band tint className="flex flex-col gap-9">
        <h2 className={h2}>What an agent can count on</h2>
        <div className="grid gap-x-14 gap-y-8 sm:grid-cols-2 lg:grid-cols-3">
          {promises.map(([title, body]) => (
            <div key={title} className="flex flex-col gap-2">
              <h3 className="text-[17px] font-semibold">{title}</h3>
              <p className="text-[15px] text-body">{body}</p>
            </div>
          ))}
        </div>
      </Band>

      <Band className="flex flex-wrap items-center justify-between gap-6">
        <div className="flex max-w-[620px] flex-col gap-2">
          <h2 className="font-display text-[26px] font-semibold sm:text-3xl">
            Point your agent at it
          </h2>
          <p className="text-body">
            The config is a few lines, and the reference lists every tool and argument.
          </p>
        </div>
        <Link to={paths.docs} className={buttonClass('accent', 'min-h-12 px-5')}>
          Read the MCP docs
        </Link>
      </Band>
    </SiteLayout>
  )
}
