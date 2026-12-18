import type { TravelTrip } from '../api/travelPassport'
import type { ProfileRequest } from '../api/profile'
import { stagePath, tripRoot, writeTravelResource, type TripStage } from '../api/travelResources'

export type TripSetup = { trip: TravelTrip; stages: TripStage[]; invitees: string[]; confirmed: boolean }

export function readTripSetup(key: string): TripSetup | null {
  const raw = localStorage.getItem(key)
  if (!raw) return null
  const value = JSON.parse(raw) as TripSetup
  if (!value || typeof value.trip?.id !== 'string' || typeof value.trip.title !== 'string' ||
      typeof value.trip.destination !== 'string' || typeof value.trip.startDate !== 'string' ||
      typeof value.trip.endDate !== 'string' || typeof value.confirmed !== 'boolean' ||
      !Array.isArray(value.stages) || !Array.isArray(value.invitees) ||
      !value.stages.every(s=>typeof s.id==='string' && typeof s.day==='string' && typeof s.note==='string' && (s.placeId===null || typeof s.placeId==='string')) ||
      !value.invitees.every(name=>typeof name==='string')) throw Error('Invalid trip setup')
  return value
}

export function persistTripSetup(key: string, value: TripSetup | null) {
  if (value) localStorage.setItem(key, JSON.stringify(value))
  else localStorage.removeItem(key)
}

// Each step is an idempotent PUT using its original identifier. Do not
// resubmit the trip or steps already acknowledged by the server.
export async function finishTripSetup(request: ProfileRequest, initial: TripSetup, signal: AbortSignal, progress: (next: TripSetup)=>void) {
  if (!initial.confirmed) throw Error('Trip not confirmed')
  let next = initial
  for (const stage of initial.stages) {
    signal.throwIfAborted()
    await writeTravelResource(request,stagePath(initial.trip.id)+'/'+encodeURIComponent(stage.id),{
      id:stage.id,day:stage.day,note:stage.note.trim(),placeId:stage.placeId,postId:stage.postId,photos:[],version:0,
    },signal)
    signal.throwIfAborted()
    next={...next,stages:next.stages.filter(s=>s.id!==stage.id)}
    progress(next)
  }
  for (const username of initial.invitees) {
    signal.throwIfAborted()
    await writeTravelResource(request,tripRoot(initial.trip.id)+'/members/'+encodeURIComponent(username),{},signal)
    signal.throwIfAborted()
    next={...next,invitees:next.invitees.filter(name=>name!==username)}
    progress(next)
  }
}
