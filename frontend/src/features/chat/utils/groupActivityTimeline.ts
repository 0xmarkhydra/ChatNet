type TimelineTime = { createdAt: string }

export function projectGroupActivityTimeline<Event extends TimelineTime, Activity extends { id: number }>(
  messages: readonly TimelineTime[], events: readonly Event[], activities: readonly Activity[],
) {
  const before = new Map<number, Event[]>()
  const tail: Event[] = []
  const activitiesById = new Map<number, Activity>()
  for (const activity of activities) {
    if (!Number.isNaN(activity.id) && !activitiesById.has(activity.id)) {
      activitiesById.set(activity.id, activity)
    }
  }

  const last = messages.length - 1
  // Marker placement historically compares the original strings, not parsed dates.
  const monotonic = messages.every((message, index) => typeof message.createdAt === 'string'
    && (index === 0 || messages[index - 1].createdAt <= message.createdAt))
    && events.every(event => typeof event.createdAt === 'string')
  if (!monotonic) {
    // An out-of-order message can make an event match multiple original intervals.
    messages.forEach((message, index) => {
      const matches = events.filter(event => event.createdAt <= message.createdAt
        && (index === 0 || event.createdAt > messages[index - 1].createdAt))
      if (matches.length) before.set(index, matches)
    })
    return { before, tail: events.filter(event => last < 0 || event.createdAt > messages[last].createdAt), activitiesById }
  }

  // Lower bound selects the first of any equal timestamps; iterating events keeps their input order.
  for (const event of events) {
    let low = 0
    let high = messages.length
    while (low < high) {
      const mid = Math.floor((low + high) / 2)
      if (messages[mid].createdAt < event.createdAt) low = mid + 1
      else high = mid
    }
    if (low > last) tail.push(event)
    else {
      const bucket = before.get(low)
      if (bucket) bucket.push(event)
      else before.set(low, [event])
    }
  }
  return { before, tail, activitiesById }
}
