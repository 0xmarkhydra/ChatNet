import { describe, expect, it, vi } from 'vitest'
import { saveAlbum,readAlbum,removeAlbumItem,readCollections, readCollectionItems, readStages, writeTravelResource, ownCollectionPath, readNotes, readSharedStages, publishRecap } from './travelResources'

describe('travel resources', () => {
  const signal = new AbortController().signal
  it('reads collections and encodes the cursor', async () => {
    const collections = [{ id: 'one', title: 'Hanoi', shared: false }]
    const request = vi.fn(async () => Response.json({ collections, nextCursor: 'next' }))
    expect(await readCollections(request, 'a b', signal, 'x+y')).toEqual({ items: collections, nextCursor: 'next' })
    expect(request).toHaveBeenCalledWith('/api/feed/travel/passports/a%20b/collections?after=x%2By', { cache: 'no-store', signal })
  })
  it('rejects malformed items and access errors', async () => {
    await expect(readCollectionItems(async () => Response.json({ items: [{ id: 'x' }], nextCursor: null }), 'user', 'id', signal)).rejects.toThrow()
    await expect(readStages(async () => new Response(null, { status: 403 }), 'trip', signal)).rejects.toThrow()
  })
  it('uses stable resource URLs for retryable writes and deletes', async () => {
    const request = vi.fn(async () => new Response(null, { status: 204 }))
    const path = ownCollectionPath('one')
    const value = { id: 'one', title: 'My trip', shared: false }
    await writeTravelResource(request, path, value, signal)
    await writeTravelResource(request, path, null, signal)
    expect(request).toHaveBeenNthCalledWith(1, path, { cache: 'no-store', method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(value), signal })
    expect(request).toHaveBeenNthCalledWith(2, path, { cache: 'no-store', method: 'DELETE', signal })
  })
})
describe('journal and recap contracts', () => {
  const signal = new AbortController().signal
  it('preserves per-note visibility and rejects inaccessible shared trips', async () => {
    const note = {id:'n',day:'2026-12-15',note:'My note',shared:false}
    const request = vi.fn(async () => Response.json({notes:[note],nextCursor:null}))
    expect((await readNotes(request,'me',signal)).items).toEqual([note])
    await expect(readSharedStages(async () => new Response(null,{status:403}),'owner','trip',signal)).rejects.toThrow()
  })
  it('retries the exact recap request with the same idempotency key', async () => {
    const body = {travelTripId:'trip',content:'Recap',visibility:'private',attachments:[]}
    const request = vi.fn(async () => Response.json({id:42}))
    expect(await publishRecap(request,body,'stable-key',signal)).toBe(42)
    expect(await publishRecap(request,body,'stable-key',signal)).toBe(42)
    expect(request.mock.calls[0]).toEqual(request.mock.calls[1])
    await writeTravelResource(request,'/api/feed/travel/me/trips/trip/stages/stage',{version:2},signal)
    expect(request).toHaveBeenLastCalledWith('/api/feed/travel/me/trips/trip/stages/stage',expect.objectContaining({body:'{"version":2}'}))
  })
})
describe('private travel album',()=>{
  const signal = new AbortController().signal
  const path = '/api/feed/travel/me/memories'
  it('uploads photos and videos without posting and reuses verified upload refs on retry',async()=>{
    const files=[new File(['photo'],'a.jpg',{type:'image/jpeg'}),new File(['video'],'b.mp4',{type:'video/mp4'})]
    const cache=new WeakMap()
    const put=vi.fn(async()=>new Response(null,{status:200}))
    vi.stubGlobal('fetch',put)
    let failed=false
    const request=vi.fn(async(url:string,init?:RequestInit)=>{
      if(url==='/api/media/presign'){
        const {name,contentType}=JSON.parse(String(init?.body))
        return Response.json({storageRef:name,kind:contentType.split('/')[0],uploadUrl:'https://media.test/'+name})
      }
      if(url!==path)throw Error('Unexpected destination')
      if(!failed){failed=true;return new Response(null,{status:503})}
      return new Response(null,{status:204})
    })
    try{
      await expect(saveAlbum(request,files,' Hanoi ',cache,signal)).rejects.toThrow()
      await saveAlbum(request,files,'Hanoi',cache,signal)
      expect(put).toHaveBeenCalledTimes(2)
      const writes=request.mock.calls.filter(([url])=>url===path)
      expect(writes).toHaveLength(2)
      expect(writes[0][1]?.body).toBe(writes[1][1]?.body)
      expect(JSON.parse(String(writes[0][1]?.body))).toMatchObject({place:'Hanoi',attachments:[{kind:'image'},{kind:'video'}]})
    }finally{vi.unstubAllGlobals()}
  })
  it('rejects invalid batches before upload and scopes reads and deletes to me',async()=>{
    const request=vi.fn(async()=>Response.json({items:[],nextCursor:null}))
    await expect(saveAlbum(request,Array(13).fill(new File(['a'],'a.png',{type:'image/png'})),'Hanoi',new WeakMap(),signal)).rejects.toThrow()
    expect(request).not.toHaveBeenCalled()
    await readAlbum(request,signal,'date/id')
    expect(request).toHaveBeenCalledWith(path+'?after=date%2Fid', expect.objectContaining({cache:'no-store'}))
    await removeAlbumItem(request,'id',signal)
    expect(request).toHaveBeenCalledWith(path+'/id', expect.objectContaining({method:'DELETE'}))
  })
})
