import { useState, type ComponentProps } from 'react'

/** A renewed signed URL describes the same immutable image. Keep the decoded
 * image mounted; retry with the latest authorized URL only if loading fails. */
export default function StableAttachmentImage({ src, ...props }: ComponentProps<'img'> & { src: string }) {
  const [source, setSource] = useState(src)
  const [failed, setFailed] = useState(false)
  if (failed && source !== src) {
    setSource(src)
    setFailed(false)
  }
  return <img {...props} src={source} onError={event => {
    if (source !== src) setSource(src)
    else setFailed(true)
    props.onError?.(event)
  }} />
}
