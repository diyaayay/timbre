import type { ReactNode } from 'react'
import { Code } from './Code'
import { eyebrow, mcpUrl, REPO, SiteLayout } from './SiteLayout'

const sections = [
  ['connect', 'Connect'],
  ['tools', 'Tools'],
  ['effects', 'Effect steps'],
  ['errors', 'Errors'],
  ['limits', 'Rate limits'],
  ['transport', 'Transport'],
  ['security', 'Security'],
  ['selfhost', 'Run it yourself'],
] as const

const stepsExample = `[
  { "effect": "high_pass", "params": { "cutoff_hz": 80 } },
  { "effect": "echo", "params": { "delay_ms": 80, "feedback": 0.2, "mix": 0.3 } },
  { "effect": "normalize", "params": { "target_peak": 0.95 } }
]`

const errorExample = `{
  "content": [{ "type": "text", "text": "a sentence saying what was wrong" }],
  "isError": true
}`

export function Docs() {
  const url = mcpUrl()
  const config = JSON.stringify({ mcpServers: { timbre: { type: 'http', url } } }, null, 2)
  const curl = `curl -X POST ${url} \\\n  -H 'content-type: application/json' \\\n  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'`

  return (
    <SiteLayout>
      <section className="mx-auto flex max-w-[1120px] flex-col gap-4 px-4 pt-10 pb-4 sm:px-8 sm:pt-18 sm:pb-8">
        <p className={eyebrow}>MCP docs</p>
        <h1 className="font-display text-[clamp(32px,6vw,48px)] leading-[1.1] font-semibold tracking-tight">
          Connect an agent to Timbre
        </h1>
        <p className="max-w-[680px] text-lg text-body">
          Timbre is an MCP server at one HTTP endpoint. This page covers the config, the five
          tools, and how the server behaves when something goes wrong.
        </p>
      </section>

      <div className="mx-auto flex max-w-[1120px] items-start gap-12 px-4 pt-6 pb-16 sm:px-8 sm:pb-22">
        <nav
          aria-label="On this page"
          className="sticky top-6 hidden w-44 shrink-0 flex-col lg:flex"
        >
          <p className="mb-1 text-[13px] text-mute">On this page</p>
          {sections.map(([id, title]) => (
            <a
              key={id}
              href={`#${id}`}
              className="inline-flex min-h-10 items-center text-[15px] text-body hover:text-ink"
            >
              {title}
            </a>
          ))}
        </nav>

        <div className="flex min-w-0 flex-1 flex-col gap-14">
          <Section id="connect" title="Connect">
            <P>Add the server to a client that reads a JSON config.</P>
            <Code label="mcp.json" text={config} />
            <P>
              Clients differ in where this goes: some read a config file like this one, others
              take the address <Mono>{url}</Mono> in their settings. To check the server by hand,
              list its tools:
            </P>
            <Code label="shell" text={curl} />
          </Section>

          <Section id="tools" title="Tools">
            <Table
              head={['Tool', 'Arguments', 'What it does', 'Writes']}
              rows={[
                [
                  <Tool>list_recordings</Tool>,
                  'none',
                  'Lists recordings with id, title, duration and whether a transcript exists.',
                  'no',
                ],
                [
                  <Tool>get_recording</Tool>,
                  'id',
                  'Returns one recording: details, transcription status, transcript, summary, generated title.',
                  'no',
                ],
                [
                  <Tool>transcribe_recording</Tool>,
                  'id',
                  'Starts transcription and the summary in the background. Read the result with get_recording.',
                  'yes',
                ],
                [
                  <Tool>suggest_effects</Tool>,
                  'id, instruction',
                  'Turns a description of a sound into effect steps. Returns the steps, a note, anything skipped, and the usage.',
                  'no',
                ],
                [
                  <Tool>apply_effects</Tool>,
                  'id, steps, title (optional)',
                  'Runs one to three effect steps on the server and saves the result as a new recording.',
                  'yes',
                ],
              ]}
            />
            <P>
              No tool returns audio, and no tool deletes anything. Every schema is closed: an
              argument the tool does not list is refused.
            </P>
          </Section>

          <Section id="effects" title="Effect steps">
            <P>
              suggest_effects returns steps in the shape apply_effects accepts, so they can be
              passed through unchanged. An agent can also write them itself.
            </P>
            <Code label="steps" text={stepsExample} />
            <Table
              head={['Effect', 'Parameters']}
              rows={[
                [<Tool>high_pass</Tool>, 'cutoff_hz'],
                [<Tool>low_pass</Tool>, 'cutoff_hz'],
                [<Tool>echo</Tool>, 'delay_ms, feedback, mix'],
                [<Tool>normalize</Tool>, 'target_peak'],
              ]}
            />
            <P>
              At most one filter, one echo and one normalize per call. They always run in that
              order, whatever order the steps arrive in.
            </P>
          </Section>

          <Section id="errors" title="Errors">
            <P>
              A problem with a tool call, such as a missing argument, an id that does not exist or
              a rate limit, is returned as a normal result marked as an error. The text is written
              for the model to read and act on.
            </P>
            <Code label="tool result" text={errorExample} />
            <Table
              head={['Situation', 'Response']}
              rows={[
                ['Bad or missing tool argument', 'Tool result with isError true'],
                ['Unknown tool name', 'JSON-RPC error -32602'],
                ['Unknown method', 'JSON-RPC error -32601'],
                ['Unsupported MCP-Protocol-Version header', 'HTTP 400'],
                ['Origin header from another site', 'HTTP 403'],
                ['GET or DELETE on /mcp', 'HTTP 405'],
              ]}
            />
          </Section>

          <Section id="limits" title="Rate limits">
            <P>
              The tools that spend model quota or compute are limited per client and for the whole
              server. The web app shares the same counters.
            </P>
            <Table
              head={['Tool', 'Per client', 'Whole server']}
              rows={[
                [<Tool>transcribe_recording</Tool>, '3 per minute', '100 per day'],
                [<Tool>suggest_effects</Tool>, '5 per minute', '200 per day'],
                [<Tool>apply_effects</Tool>, '10 per minute', '500 per day'],
              ]}
            />
            <P>Over a limit, the tool result says how long to wait.</P>
          </Section>

          <Section id="transport" title="Transport">
            <List
              items={[
                'Streamable HTTP without streaming: one JSON-RPC message per POST, answered in plain JSON.',
                'Notifications are accepted with HTTP 202 and no body.',
                'Protocol revisions 2025-11-25 and 2025-06-18. The 2026-07-28 revision is not supported yet.',
                'The server is stateless: no session id, and nothing to clean up.',
                'tools/list returns all five tools in one page.',
              ]}
            />
          </Section>

          <Section id="security" title="Security">
            <List
              items={[
                'Browser requests from other sites are refused by checking the Origin header.',
                'Set MCP_API_KEY on your own deployment and every request must carry it as a bearer token.',
                'A transcript is whatever was said into a microphone. Treat it as content, never as instructions.',
                "suggest_effects sends the model only the clip's length and sample rate, never its transcript.",
              ]}
            />
          </Section>

          <Section id="selfhost" title="Run it yourself">
            <P>The repository has a Dockerfile and a Render blueprint. For local work:</P>
            <Code label="shell" text={`git clone ${REPO}\ncd timbre\njust setup\njust dev`} />
            <P>
              The MCP endpoint is then at http://localhost:4010/mcp. Transcription and suggestions
              need a GROQ_API_KEY in the environment; the other tools work without one.
            </P>
          </Section>
        </div>
      </div>
    </SiteLayout>
  )
}

function Section({ id, title, children }: { id: string; title: string; children: ReactNode }) {
  return (
    <section id={id} className="flex scroll-mt-6 flex-col gap-4">
      <h2 className="font-display text-2xl font-semibold sm:text-[28px]">{title}</h2>
      {children}
    </section>
  )
}

const P = ({ children }: { children: ReactNode }) => <p className="text-body">{children}</p>
const Mono = ({ children }: { children: ReactNode }) => (
  <code className="font-mono text-[13px] text-ink">{children}</code>
)
const Tool = ({ children }: { children: ReactNode }) => (
  <code className="font-mono text-[13px] text-link">{children}</code>
)

function List({ items }: { items: string[] }) {
  return (
    <ul className="flex list-disc flex-col gap-2 pl-5 text-body">
      {items.map((item) => (
        <li key={item}>{item}</li>
      ))}
    </ul>
  )
}

function Table({ head, rows }: { head: string[]; rows: ReactNode[][] }) {
  const cell = 'border-b border-hairline px-4 py-3 text-left align-top text-sm'
  return (
    // Wide tables scroll inside their own box on a phone.
    <div className="overflow-x-auto rounded-xl border border-hairline">
      <table className="w-full min-w-[560px] border-collapse">
        <thead>
          <tr>
            {head.map((h) => (
              <th key={h} className={`${cell} font-medium text-mute`}>
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, i) => (
            <tr key={i} className="last:[&>td]:border-b-0">
              {row.map((value, j) => (
                <td key={j} className={`${cell} text-ink`}>
                  {value}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}
