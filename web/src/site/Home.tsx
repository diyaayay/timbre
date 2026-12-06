import { buttonClass } from '../components/Button'
import { Link } from '../components/Link'
import { paths } from '../lib/navigate'
import { Code } from './Code'
import { AUTHOR, Band, eyebrow, h2, mcpUrl, REPO, SiteLayout } from './SiteLayout'

const features = [
  [
    'Record and save',
    'Capture the microphone with a level meter and timer, hear the take, give it a title. Duplicate titles get a number.',
  ],
  [
    'Transcribe',
    'One action sends the audio to Whisper on Groq, then to a chat model for a title and a short summary, in a background job.',
  ],
  [
    'Describe the sound',
    'Type "cut the hiss and add a light echo". A model picks the effects through tool calls; each call is checked before it counts.',
  ],
  [
    'Effects',
    'High-pass or low-pass filter, echo and peak normalisation. Compare the original with the result, then save it as a new recording.',
  ],
  [
    'Shared sessions',
    'Send a link. Everyone who joins streams their microphone to the server, which lines the streams up and mixes them into one recording.',
  ],
  [
    'Cost and feedback',
    'Every suggestion shows its model turns, tokens and time, and can be rated helpful or not.',
  ],
]

const tools = [
  ['1 · find', 'list_recordings', 'Ids, titles, durations and whether a transcript exists.'],
  ['2 · read', 'get_recording', 'Details, transcript, summary and generated title.'],
  ['3 · transcribe', 'transcribe_recording', 'Starts the transcript and summary job.'],
  ['4 · decide', 'suggest_effects', 'Turns a described sound into effect settings.'],
  ['5 · apply', 'apply_effects', 'Runs the effects on the server and saves a new recording.'],
]

const trust = [
  [
    'Checked tool calls',
    'Unknown tools are refused, out-of-range values are pulled to the slider limits, and the number of model turns is capped.',
  ],
  [
    'Evals against the real model',
    'Fourteen cases, each a request and the effects that must come back, including requests that must produce no effect at all.',
  ],
  [
    'The same Rust, built twice',
    'The effects run as WebAssembly in the browser and as a native command on the server, from one crate and one set of tests.',
  ],
  [
    'Limits on what costs',
    'Transcription, suggestions and effect runs are rate limited per client and for the whole server, for the web app and for agents alike.',
  ],
  [
    'Only clip facts reach the model',
    "Effect suggestions send the clip's length and sample rate, never its transcript, so speech in a recording cannot steer the tool calls.",
  ],
  [
    'Originals stay as they were',
    'Effects never modify a recording. The result is always saved as a new one.',
  ],
]

// Measured, not targets. The eval and usage figures are from runs against
// Groq's openai/gpt-oss-120b in December 2026; the README has the detail.
const measured = [
  {
    figure: '14 of 14',
    label: 'eval cases passed on the latest run against the real model. The first run passed 12.',
    path: 'api/lib/timbre/assistant/eval.ex',
  },
  {
    figure: '3 turns, 1.6 s',
    label: 'for a typical suggestion, at about 2,700 tokens. Every run is logged with its cost.',
    path: 'api/lib/timbre/assistant.ex',
  },
  {
    figure: '263 + 41',
    label: 'Elixir and Rust tests, run on every push with the formatter and linters.',
    path: '.github/workflows/ci.yml',
  },
  {
    figure: '1 crate, 2 builds',
    label: 'The effects compile to WebAssembly for the browser and to a native command for the server.',
    path: 'web/crates/timbre_kit',
  },
]

export function Home() {
  const config = JSON.stringify({ mcpServers: { timbre: { type: 'http', url: mcpUrl() } } }, null, 2)
  return (
    <SiteLayout>
      <section className="mx-auto flex max-w-[1120px] flex-wrap items-center gap-10 px-4 pt-12 pb-10 sm:gap-14 sm:px-8 sm:pt-24 sm:pb-18">
        <div className="flex min-w-0 flex-1 basis-[440px] flex-col gap-6">
          <p className={eyebrow}>An ordinary app, made usable by agents</p>
          <h1 className="font-display text-[clamp(36px,7vw,60px)] leading-[1.05] font-semibold tracking-tight">
            A voice recorder your agent can use.
          </h1>
          <p className="max-w-[520px] text-lg text-body sm:text-[19px]">
            Timbre is a small recorder built to show one thing end to end: how to put a model
            inside a product, and how to open that product to agents over the Model Context
            Protocol.
          </p>
          <div className="flex flex-wrap gap-3">
            <Link to={paths.app} className={buttonClass('accent', 'min-h-12 px-5')}>
              Open the app
            </Link>
            <Link to={paths.docs} className={buttonClass('ghost', 'min-h-12 px-5')}>
              Connect over MCP
            </Link>
          </div>
        </div>

        <div className="min-w-0 flex-1 basis-[440px] overflow-hidden rounded-xl border border-hairline bg-canvas-soft">
          <p className="border-b border-hairline px-4 py-3 font-mono text-xs text-mute">
            agent session · timbre over MCP
          </p>
          <div className="flex flex-col gap-3.5 p-5 font-mono text-[13px] leading-relaxed">
            <p className="text-ink">Remove the low rumble and make it louder.</p>
            <Call tool="list_recordings" result="finds the recording by its title" />
            <Call
              tool="suggest_effects"
              result="high_pass 80 Hz · normalize peak 0.95"
              args='"remove the low rumble and make it louder"'
            />
            <Call
              tool="apply_effects"
              result="saved as a new recording; the original is untouched"
            />
            <p className="text-ink">Done. The cleaned copy is saved next to the original.</p>
          </div>
        </div>
      </section>

      <Band tint className="flex flex-col gap-10">
        <div className="flex flex-wrap items-end justify-between gap-5">
          <div className="flex max-w-[640px] flex-col gap-3">
            <h2 className={h2}>How an agent uses it</h2>
            <p className="text-body">
              Five tools cover the whole job, from finding a recording to saving a processed copy.
              No tool returns audio, and none alters the audio of a recording that exists.
            </p>
          </div>
          <Link to={paths.agents} className="inline-flex min-h-11 items-center font-medium text-link">
            See a full session
          </Link>
        </div>
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
          {tools.map(([step, name, body]) => (
            <div
              key={name}
              className="flex min-w-0 flex-col gap-2 rounded-xl border border-hairline bg-canvas-soft p-5"
            >
              <p className="font-mono text-xs text-mute">{step}</p>
              <p className="font-mono text-sm break-words text-link">{name}</p>
              <p className="text-sm text-body">{body}</p>
            </div>
          ))}
        </div>
      </Band>

      <Band className="flex flex-wrap items-start gap-10 sm:gap-14">
        <div className="flex min-w-0 flex-1 basis-[380px] flex-col gap-4">
          <h2 className={h2}>Connect in one step</h2>
          <p className="text-body">
            Timbre speaks MCP over HTTP at <code className="font-mono text-sm text-ink">/mcp</code>.
            Add it to any client that reads a JSON config; there is nothing to install.
          </p>
          <ul className="flex list-disc flex-col gap-2 pl-5 text-body">
            <li>One JSON-RPC message per POST, answered in plain JSON.</li>
            <li>Protocol revisions 2025-11-25 and 2025-06-18.</li>
            <li>A failed call comes back with a sentence the model can act on.</li>
          </ul>
          <Link to={paths.docs} className="inline-flex min-h-11 items-center font-medium text-link">
            Read the MCP docs
          </Link>
        </div>
        <div className="min-w-0 flex-1 basis-[440px]">
          <Code label="mcp.json" text={config} />
        </div>
      </Band>

      <Band tint className="flex flex-col gap-10">
        <div className="flex max-w-[640px] flex-col gap-3">
          <h2 className={h2}>Built to be trusted with a model</h2>
          <p className="text-body">What a model returns is treated like any other untrusted input.</p>
        </div>
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {measured.map((m) => (
            <a
              key={m.figure}
              href={`${REPO}/tree/main/${m.path}`}
              className="flex flex-col gap-2 rounded-xl border border-hairline bg-canvas-soft p-5 transition hover:border-hairline-strong"
            >
              <span className="font-display text-2xl font-semibold text-ink">{m.figure}</span>
              <span className="text-sm text-body">{m.label}</span>
              <span className="mt-auto pt-1 font-mono text-xs break-all text-link">{m.path}</span>
            </a>
          ))}
        </div>
        <div className="grid gap-x-14 gap-y-8 sm:grid-cols-2 lg:grid-cols-3">
          {trust.map(([title, body]) => (
            <div key={title} className="flex flex-col gap-2">
              <h3 className="text-[17px] font-semibold">{title}</h3>
              <p className="text-[15px] text-body">{body}</p>
            </div>
          ))}
        </div>
      </Band>
      <Band id="product" className="flex flex-col gap-10">
        <div className="flex max-w-[640px] flex-col gap-3">
          <h2 className={h2}>What it does</h2>
          <p className="text-body">
            One audio format end to end: mono 48 kHz 16-bit WAV. The browser captures it, Rust
            encodes it, Phoenix stores it in SQLite.
          </p>
        </div>
        <div className="grid gap-5 sm:grid-cols-2 lg:grid-cols-3">
          {features.map(([title, body]) => (
            <div key={title} className="flex flex-col gap-2.5 rounded-xl border border-hairline p-6">
              <h3 className="text-lg font-semibold">{title}</h3>
              <p className="text-[15px] text-body">{body}</p>
            </div>
          ))}
        </div>
      </Band>

      <Band tint className="flex flex-wrap items-start justify-between gap-8">
        <div className="flex max-w-[640px] flex-col gap-3">
          <h2 className={h2}>About this project</h2>
          <p className="text-body">
            Timbre is a personal project by {AUTHOR.name}. A voice recorder is not a new idea, and
            that is the point: the domain is small enough to build completely, so the work goes
            into what is hard about shipping a model in a product. That means checking what the
            model returns, measuring it with evals, tracking what it costs, limiting what it can
            spend, and giving agents tools that fail in ways they can recover from.
          </p>
        </div>
        <div className="flex flex-wrap gap-3">
          <a href={REPO} className={buttonClass('primary', 'min-h-12 px-5')}>
            Read the code
          </a>
          <a href={AUTHOR.github} className={buttonClass('ghost', 'min-h-12 px-5')}>
            {AUTHOR.name} on GitHub
          </a>
        </div>
      </Band>
    </SiteLayout>
  )
}

function Call({ tool, args, result }: { tool: string; args?: string; result: string }) {
  return (
    <div className="flex flex-col gap-1.5">
      <p className="text-link">
        {tool} {args && <span className="text-body">{args}</span>}
      </p>
      <p className="text-mute">{result}</p>
    </div>
  )
}
