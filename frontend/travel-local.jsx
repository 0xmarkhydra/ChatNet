import {createRoot} from 'react-dom/client'
import {BrowserRouter} from 'react-router-dom'
import './src/styles/tailwind.css'
import './src/styles/styles.css'
import './src/styles/soco-theme.css'
import TravelPassportPage from './src/features/profile/components/TravelPassportPage'
import {UiLocaleContext} from './src/shared/i18n/locale'
let notes=[
['Một sớm Đà Lạt','Đồi Đa Phú · Đà Lạt','Sáu giờ sáng, cả thành phố còn ngủ trong sương. Mình ngồi trên đồi, ôm ly cà phê nóng và chờ nắng lên.','2026-11-18'],
['Đêm phố cổ','Hội An','Đèn lồng soi bóng xuống sông.','2026-11-12'],
['Mùa thu Hà Nội','Hồ Gươm','Lá vàng rơi trên lối nhỏ.','2026-10-06'],
['Hoàng hôn ở Tokyo','Tokyo','Tàu vừa qua cầu khi mặt trời lặn.','2026-04-03'],
['Ngày lạnh','Sa Pa','Sương phủ kín thung lũng.','2026-02-14']
].map(([title,place,body,day],i)=>({id:String(i+1),day,note:'# '+title+'\n📍 '+place+'\n\n'+body,updatedAt:new Date().toISOString(),shared:false}))
async function request(path,init){
 if(path.includes('/journal')){
 if(init?.method==='PUT'){const v=JSON.parse(init.body);notes=[{...v,updatedAt:new Date().toISOString()},...notes.filter(n=>n.id!==v.id)]}
 if(init?.method==='DELETE')notes=notes.filter(n=>n.id!==path.split('?')[0].split('/').pop())
 return Response.json({notes,nextCursor:null})}
 return Response.json({isOwner:true,visibility:'private',catalogVersion:'demo',geographyStatus:'ready',provincesVisited:6,provincesTotal:34,countriesCount:4,tripsCount:0,trips:[],badges:[],countries:[],provinces:[],nextCursor:null,collections:[],items:[]})
}
const noop=()=>{}
createRoot(document.getElementById('root')).render(<BrowserRouter><UiLocaleContext.Provider value={{locale:'vi'}}><div className="flex h-dvh w-full"><TravelPassportPage request={request} username="travel_demo" sessionKey="local-demo" posts={[]} busy={false} error="" more={false} onRetry={noop} onMore={noop} onOpen={noop} onCheckIn={()=>alert('Bản xem thử Nhật ký dùng dữ liệu mẫu')}/></div></UiLocaleContext.Provider></BrowserRouter>)
