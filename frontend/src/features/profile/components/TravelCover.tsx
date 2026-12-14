import {useId, useState} from 'react'
import bayArtwork from './travel-art-bay.webp'
import seoulArtwork from './travel-art-seoul.webp'
import japanArtwork from './travel-art-japan.webp'
const referenceArtwork: Record<string,string> = {bay:bayArtwork,seoul:seoulArtwork,japan:japanArtwork}
const palette:Record<string,string[]>={bay:['#9edcd7','#d5ede3','#387d74','#1f5e60','#5db4b5'],seoul:['#f0c6a4','#fae6c5','#b86c42','#7b4e57','#d9a25f'],japan:['#e5bfc8','#f9e9da','#b1809b','#6c7299','#e7b2b5'],river:['#c3e5d8','#fff1be','#739f70','#497e68','#7ecac2'],forest:['#a6cfce','#e3e9d5','#659c83','#306b62','#9ac7b1'],coast:['#94c9ed','#fce3c4','#72b5b2','#347ca2','#56a9d2'],generic:['#c3dbea','#e8efef','#86a9b0','#527b91','#a2c4d4']}
function sceneFor(destination:string) {
 const value=destination.normalize('NFD').replace(/\p{Diacritic}/gu,'').toLowerCase().replace(/đ/g,'d')
 if (/ha long|quang ninh|halong/.test(value))return 'bay'
 if (/seoul|서울|首尔|ソウル/.test(value))return 'seoul'
 if (/kyoto|tokyo|japan|nhat ban|日本|京都/.test(value))return 'japan'
 if (/can tho|cai rang|mekong/.test(value))return 'river'
 if (/da lat|lam dong|dalat/.test(value))return 'forest'
 if (/da nang|nha trang|phu quoc|khanh hoa/.test(value))return 'coast'
 return 'generic'
}
export default function TravelCover({destination='',className=''}:{destination?:string;className?:string}){
 const scene=sceneFor(destination)
 const id=useId(),[sky,horizon,land,deep,water]=palette[scene]??palette.generic
 const image=referenceArtwork[scene]
 const [failedImage,setFailedImage]=useState<string|null>(null)
 if(image&&image!==failedImage)return <img src={image} alt="" aria-hidden="true" className={className+' object-cover'} loading="lazy" decoding="async" onError={()=>setFailedImage(image)}/>
 const hills=scene==='bay'||scene==='forest'||scene==='japan'||scene==='generic'
 return <svg aria-hidden="true" viewBox="0 0 420 200" preserveAspectRatio="xMidYMid slice" className={className}>
 <defs><linearGradient id={id+'s'} x2="0" y2="1"><stop stopColor={sky}/><stop offset="1" stopColor={horizon}/></linearGradient><linearGradient id={id+'w'} x2="0" y2="1"><stop stopColor={water}/><stop offset="1" stopColor={deep}/></linearGradient></defs>
 <rect width="420" height="200" fill={'url(#'+id+'s)'}/><circle cx="310" cy="47" r="25" fill="#fff2d1" opacity=".92"/>
 <path d="M18 36q22-16 44 0 18-8 39 4H18M264 66q23-15 43 0 18-7 32 2H264" fill="white" opacity=".5"/>
 {hills&&<><path d="M0 132 66 65 112 112 169 48 224 103 287 38 360 101 420 58V200H0" fill={land} opacity=".42"/><path d="M0 148 61 94 95 125 153 80 223 136 296 84 346 133 420 97V200H0" fill={land}/></>}
 {['bay','river','coast'].includes(scene)&&<><rect y="119" width="420" height="81" fill={'url(#'+id+'w)'}/><path d="M0 146h78m21 18h69m65-25h88m-24 42h93m-327 9h40" stroke="#fff" strokeWidth="2" opacity=".33" strokeLinecap="round"/></>}
 {scene==='bay'&&<><path d="M5 135 19 90Q30 47 49 63L72 130ZM65 129 90 69Q111 28 134 65L154 128ZM248 128 263 61Q284 16 309 69L326 128ZM329 129 349 80Q374 47 395 80L420 129" fill={deep}/><path d="M33 130 48 69 59 132M272 129 289 58 306 130" stroke={land} strokeWidth="10" opacity=".7"/><path d="M170 164h107l-16 13h-72Z" fill="#fff6e6"/><path d="M202 161V117l-30 39Z" fill="#f0b75f"/><path d="M206 120v41" stroke="#655b53" strokeWidth="2"/></>}
 {scene==='seoul'&&<><path d="M0 138Q100 101 220 130T420 116V200H0Z" fill="#c9a482"/><g fill={deep}><path d="M115 100 151 73h118l36 27Z"/><path d="M137 73 170 53h80l33 20Z"/></g><rect x="139" y="101" width="142" height="52" fill="#e8d5a8"/><path d="M155 110v43m27-43v43m28-43v43m28-43v43m27-43v43" stroke="#925b48" strokeWidth="8"/><path d="M115 154h190" stroke="#8e665b" strokeWidth="9"/>{[0,1,2,3,4].map(i=><g key={i} transform={'translate('+(25+i*92)+' '+(114+(i%2)*18)+')'}><path d="M0 0v66" stroke="#8a6557" strokeWidth="5"/><circle r="23" fill={i%2?'#dc9950':'#b86c42'}/><circle cx="12" cy="-8" r="14" fill="#f2b264"/></g>)}</>}
 {scene==='japan'&&<><path d="M104 125 228 23 338 126Z" fill="#778da4"/><path d="M180 62 228 23 275 66l-25-9-18 13-18-15-14 10Z" fill="#fff9f4"/><path d="M0 154Q140 120 420 139V200H0" fill={land}/><g transform="translate(295 73)" fill="#a84e50"><rect x="15" y="28" width="9" height="84"/><rect x="70" y="28" width="9" height="84"/><path d="M0 18Q47 28 94 18V29H0ZM8 44h78v8H8Z"/><path d="M4 16Q47 24 90 16" stroke="#673d45" strokeWidth="5" fill="none"/></g><path d="M0 32q80 1 143 49" stroke="#7b5963" strokeWidth="6" fill="none"/>{[0,1,2,3,4,5].map(i=><circle key={i} cx={12+i*22} cy={34+i*6} r="17" fill={i%2?'#f6c4d0':'#e7a6bc'}/>)}</>}
 {scene==='river'&&<><path d="M0 120Q69 80 126 119T260 116 420 91V130H0" fill={land}/><path d="M82 148h258l-36 30H119Z" fill="#855b3f"/><path d="M122 133q87-65 175 0Z" fill="#e6b95e"/><path d="M136 130v19m148-19v19" stroke="#765840" strokeWidth="4"/>{Array.from({length:8},(_,i)=><circle key={i} cx={147+i*18} cy="145" r="10" fill={i%2?'#ebaa51':'#8cae62'}/>)}</>}
 {scene==='forest'&&<><path d="M0 153Q140 120 420 143V200H0" fill={deep}/>{Array.from({length:8},(_,i)=><g key={i} transform={'translate('+(i*57)+' '+(81+(i%3)*15)+')'}><path d="M0 0-20 39h10l-20 33h21l-21 31h60L9 72h21L10 39h10Z" fill={i%2?deep:land}/><path d="M0 65v46" stroke="#805c45" strokeWidth="3"/></g>)}<path d="M170 200Q201 160 247 150L260 200" fill="#d7d4ac"/></>}
 {scene==='coast'&&<><path d="M0 140Q112 114 185 149T420 151V200H0" fill="#f1d5a4"/><path d="M0 139Q112 113 185 148T420 150" fill="none" stroke="#fff7dc" strokeWidth="8"/><path d="M336 185Q306 123 339 71" stroke="#8c704d" strokeWidth="10" fill="none"/><path d="M339 71Q286 34 259 76Q302 52 339 71M339 71Q369 17 412 49Q373 45 339 71M339 71Q293 70 280 111Q310 84 339 71M339 71Q393 57 420 99Q375 76 339 71" fill={deep}/></>}
 {scene==='generic'&&<path d="M0 172Q90 130 178 170T420 151V200H0" fill={deep}/>}
 </svg>
}