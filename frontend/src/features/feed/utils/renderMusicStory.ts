/** Render a still image and a user-selected audio segment into an existing Story video format. */
export async function renderMusicStory(photo: File, music: File, start: number, duration: number, signal: AbortSignal): Promise<File> {
  if (!window.MediaRecorder || !HTMLCanvasElement.prototype.captureStream) throw new Error('Trình duyệt chưa hỗ trợ tạo Story nhạc.')
  const mime = ['video/webm;codecs=vp9,opus', 'video/webm;codecs=vp8,opus', 'video/webm'].find(type => MediaRecorder.isTypeSupported(type))
  if (!mime) throw new Error('Trình duyệt không hỗ trợ xuất video WebM.')
  const context = new AudioContext()
  const photoUrl = URL.createObjectURL(photo)
  let stream: MediaStream | undefined
  let source: AudioBufferSourceNode | undefined
  let recorder: MediaRecorder | undefined
  try {
    const image = new Image()
    image.src = photoUrl
    const [, buffer] = await Promise.all([image.decode(), music.arrayBuffer().then(bytes => context.decodeAudioData(bytes))])
    signal.throwIfAborted()
    const length = Math.min(duration, buffer.duration - start)
    if (!Number.isFinite(length) || length < 1 || start < 0) throw new Error('Đoạn nhạc không hợp lệ.')
    const canvas = document.createElement('canvas')
    canvas.width = 720
    canvas.height = 1280
    const drawing = canvas.getContext('2d')
    if (!drawing) throw new Error('Không thể tạo video.')
    drawing.fillStyle = '#000'
    drawing.fillRect(0, 0, canvas.width, canvas.height)
    const scale = Math.min(canvas.width / image.naturalWidth, canvas.height / image.naturalHeight)
    const width = image.naturalWidth * scale
    const height = image.naturalHeight * scale
    drawing.drawImage(image, (canvas.width - width) / 2, (canvas.height - height) / 2, width, height)
    const destination = context.createMediaStreamDestination()
    source = context.createBufferSource()
    source.buffer = buffer
    source.connect(destination)
    stream = canvas.captureStream(25)
    for (const track of destination.stream.getAudioTracks()) stream.addTrack(track)
    recorder = new MediaRecorder(stream, { mimeType: mime, videoBitsPerSecond: 2_000_000 })
    const chunks: Blob[] = []
    const activeRecorder = recorder
    const activeSource = source
    await context.resume()
    signal.throwIfAborted()
    const result = await new Promise<Blob>((resolve, reject) => {
      const abort = () => {
        if (activeRecorder.state !== 'inactive') activeRecorder.stop()
        reject(new DOMException('Đã hủy', 'AbortError'))
      }
      const cleanup = () => signal.removeEventListener('abort', abort)
      signal.addEventListener('abort', abort, { once: true })
      activeRecorder.ondataavailable = event => { if (event.data.size) chunks.push(event.data) }
      activeRecorder.onerror = () => { cleanup(); reject(new Error('Không thể xuất Story nhạc.')) }
      activeRecorder.onstop = () => { cleanup(); resolve(new Blob(chunks, { type: 'video/webm' })) }
      activeSource.onended = () => { if (activeRecorder.state !== 'inactive') activeRecorder.stop() }
      activeRecorder.start(250)
      activeSource.start(0, start, length)
    })
    signal.throwIfAborted()
    if (!result.size) throw new Error('Video xuất ra bị rỗng.')
    return new File([result], 'music-story.webm', { type: 'video/webm' })
  } finally {
    if (recorder && recorder.state !== 'inactive') recorder.stop()
    try { source?.stop() } catch { /* source may already have ended */ }
    stream?.getTracks().forEach(track => track.stop())
    URL.revokeObjectURL(photoUrl)
    await context.close().catch(() => {})
  }
}