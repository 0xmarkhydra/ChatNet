import type { PostExtras } from '../utils/postExtras'
import PostExperienceBlock from './PostExperienceBlock'
import PostTripBlock from './PostTripBlock'

/** Trip and experience blocks of a post, shared by the Feed card and the post detail. */
export default function PostTravelBlocks({ extras, author }: { extras: PostExtras; author: string }) {
  return <>
    <PostTripBlock trip={extras.trip} author={author} className={extras.caption ? '' : 'mt-2'} />
    <PostExperienceBlock extras={extras} className={extras.caption || extras.trip ? '' : 'mt-2'} />
  </>
}
