import { lazy,Suspense } from 'react'
import {useOutletContext} from 'react-router-dom'
import AppPageErrorBoundary from '/src/app/layouts/AppPageErrorBoundary.tsx'
import type {AppPageContext} from '/src/app/router/routePageContext.ts'
const TravelPassportPage=lazy(()=>import('virtual:travel-passport-page'))
export default function TravelPassportRoute(){
 const {frameClassName,beforeFeed,afterFeed}=useOutletContext<AppPageContext>()
 return <section className={`phone-frame modern-frame ${frameClassName}`.trim()} data-route-page="profile"><AppPageErrorBoundary>{beforeFeed}{afterFeed}<Suspense fallback={<div className="m-4 h-72 rounded-ui-lg bg-muted motion-safe:animate-pulse" role="status" aria-label="Đang tải"/>}><TravelPassportPage embedded/></Suspense></AppPageErrorBoundary></section>
}
