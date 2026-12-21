import { Link, useInRouterContext } from 'react-router-dom'
import type { Post } from '../types'

export default function PostTopicLinks({post}: {post: Post}) {
  const routed = useInRouterContext()
  const topics = post.topics?.length ? post.topics : post.topic ? [post.topic] : []
  if (!topics.length) return null
  return <div className="flex min-w-0 flex-wrap gap-x-2 gap-y-1">{topics.map(topic => {
    const path = '/discover?' + new URLSearchParams({tab: 'topics', topic: topic.trim().toLowerCase()})
    const className = 'inline-block break-words text-sm font-medium text-primary hover:underline'
    return routed ? <Link key={topic} className={className} to={path} onClick={event => event.stopPropagation()}># {topic}</Link> : <a key={topic} className={className} href={path} onClick={event => event.stopPropagation()}># {topic}</a>
  })}</div>
}
