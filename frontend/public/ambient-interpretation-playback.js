// Continuous PCM16/24 kHz playout: one output clock across packet boundaries.
class AmbientInterpretationPlayback extends AudioWorkletProcessor {
  constructor() {
    super();
    this.ring = new Int16Array(24000 * 15);
    this.read = 0;
    this.write = 0;
    this.count = 0;
    this.phase = 0;
    this.running = false;
    this.wait = 0;
    this.sequence = 0;
    this.active = false;
    this.gain = 0;
    this.last = 0;
    this.tail = 0;
    this.fade = Math.max(1, Math.round(sampleRate * 0.005));
    this.port.onmessage = ({ data }) => {
      if (data.type === 'reset') {
        this.read = this.write = this.count = this.phase = this.wait = 0;
        this.running = this.active = false;
        this.sequence = data.sequence;
        this.gain = this.last = this.tail = 0;
        return;
      }
      if (data.type !== 'audio') return;
      const pcm = new DataView(data.pcm);
      const size = pcm.byteLength / 2;
      if (size > this.ring.length - this.count) {
        this.port.postMessage({ type: 'overflow' });
        return;
      }
      for (let i = 0; i < size; i++) {
        this.ring[this.write] = pcm.getInt16(i * 2, true);
        this.write = (this.write + 1) % this.ring.length;
      }
      this.count += size;
      this.sequence = data.sequence;
      this.active = true;
    };
  }
  process(_inputs, outputs) {
    const channel = outputs[0]?.[0];
    if (!channel) return true;
    const step = 24000 / sampleRate;
    for (let i = 0; i < channel.length; i++) {
      // Start with 180 ms of audio, or play a short utterance after 180 ms.
      if (!this.running && this.count && !this.tail) {
        this.wait++;
        if (this.count >= 4320 || this.wait >= sampleRate * 0.18) {
          this.running = true;
          this.wait = 0;
          this.gain = 0;
        }
      }
      if (this.running && this.count) {
        const a = this.ring[this.read];
        const b = this.count > 1 ? this.ring[(this.read + 1) % this.ring.length] : a;
        this.gain = Math.min(1, this.gain + 1 / this.fade);
        this.last = (a + (b - a) * this.phase) / 32768 * 0.85 * this.gain;
        channel[i] = this.last;
        this.phase += step;
        const consumed = Math.min(this.count, Math.floor(this.phase));
        this.phase -= consumed;
        this.read = (this.read + consumed) % this.ring.length;
        this.count -= consumed;
        if (!this.count) {
          this.running = false;
          this.phase = 0;
          this.wait = 0;
          this.tail = this.fade;
        }
      } else {
        // Fade to silence on underrun instead of making an abrupt cut.
        channel[i] = this.last * (this.tail / this.fade);
        this.tail = Math.max(0, this.tail - 1);
      }
    }
    if (this.active && !this.count && !this.tail) {
      this.active = false;
      this.port.postMessage({ type: 'idle', sequence: this.sequence });
    }
    return true;
  }
}
registerProcessor('ambient-interpretation-playback', AmbientInterpretationPlayback);
