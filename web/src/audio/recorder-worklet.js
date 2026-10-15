// Runs on the audio rendering thread. Receives 128-frame blocks from the
// microphone, batches them into larger buffers, and posts each buffer to the
// main thread. Batching matters: posting 375 tiny messages a second would
// cost more in scheduling than the audio itself.
//
// Plain JavaScript on purpose: AudioWorklet modules are loaded by URL at
// runtime, outside the bundler's module graph, so there is no TypeScript here.

const BATCH_FRAMES = 4096 // ~85 ms at 48 kHz

class RecorderProcessor extends AudioWorkletProcessor {
  constructor() {
    super()
    this.buffer = new Float32Array(BATCH_FRAMES)
    this.offset = 0
    // On stop the main thread asks for whatever is still buffered.
    this.port.onmessage = (event) => {
      if (event.data === 'flush') {
        this.post(this.buffer.subarray(0, this.offset))
        this.port.postMessage('flushed')
        this.offset = 0
      }
    }
  }

  // Copy the filled region out, then transfer the copy's memory to the main
  // thread instead of letting postMessage clone it a second time. At ~16 KB
  // per batch the copy is negligible; the batch buffer itself is reused.
  post(samples) {
    const copy = samples.slice()
    this.port.postMessage(copy, [copy.buffer])
  }

  process(inputs) {
    const channel = inputs[0]?.[0]
    if (!channel) return true // input not connected yet; keep the node alive

    let read = 0
    while (read < channel.length) {
      const n = Math.min(channel.length - read, this.buffer.length - this.offset)
      this.buffer.set(channel.subarray(read, read + n), this.offset)
      this.offset += n
      read += n
      if (this.offset === this.buffer.length) {
        this.post(this.buffer)
        this.offset = 0
      }
    }
    return true
  }
}

registerProcessor('recorder', RecorderProcessor)
