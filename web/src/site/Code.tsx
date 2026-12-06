import { useState } from 'react'
import { Icon } from '../components/Icon'

/** A labelled block of code with a copy button. */
export function Code({ label, text }: { label: string; text: string }) {
  const [copied, setCopied] = useState(false)
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(text)
      setCopied(true)
      setTimeout(() => setCopied(false), 1500)
    } catch {
      // Clipboard access refused; the text can still be selected by hand.
    }
  }
  return (
    <div className="overflow-hidden rounded-xl border border-hairline bg-canvas-soft">
      <div className="flex items-center justify-between border-b border-hairline pr-1 pl-4">
        <span className="font-mono text-xs text-mute">{label}</span>
        <button
          onClick={copy}
          className="inline-flex min-h-11 items-center gap-1.5 px-3 text-xs text-body hover:text-ink"
        >
          <Icon name={copied ? 'check' : 'copy'} size={14} />
          {copied ? 'Copied' : 'Copy'}
        </button>
      </div>
      <pre className="overflow-x-auto p-4 font-mono text-[13px] leading-7 text-ink">{text}</pre>
    </div>
  )
}
