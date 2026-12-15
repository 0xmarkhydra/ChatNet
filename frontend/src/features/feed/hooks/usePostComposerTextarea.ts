import { useLayoutEffect, type RefObject } from 'react'

function resizeComposerTextarea(textarea: HTMLTextAreaElement) {
  textarea.style.height = 'auto'
  textarea.style.height = `${textarea.scrollHeight}px`
}

export function usePostComposerTextarea(postComposerRef: RefObject<HTMLTextAreaElement | null>, enabled: boolean, postText: string, postBackground: string) {
  useLayoutEffect(() => {
    if (!enabled) return
    const textarea = postComposerRef.current
    if (textarea) resizeComposerTextarea(textarea)
  }, [enabled, postText, postBackground, postComposerRef])

  useLayoutEffect(() => {
    if (!enabled) return
    const textarea = postComposerRef.current
    if (!textarea) return
    let frame: number | null = null
    let width = textarea.clientWidth
    const scheduleResize = () => {
      if (frame !== null) return
      frame = window.requestAnimationFrame(() => {
        frame = null
        const nextWidth = textarea.clientWidth
        // Keyboard/viewport height changes don't affect text wrapping.
        if (nextWidth === width) return
        width = nextWidth
        resizeComposerTextarea(textarea)
      })
    }
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(scheduleResize)
    observer?.observe(textarea)
    window.addEventListener('resize', scheduleResize)
    return () => {
      observer?.disconnect()
      window.removeEventListener('resize', scheduleResize)
      if (frame !== null) window.cancelAnimationFrame(frame)
    }
  }, [enabled, postComposerRef])

}
