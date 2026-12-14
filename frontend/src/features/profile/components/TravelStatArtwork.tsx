export default function TravelStatArtwork({kind,className}:{kind:number;className?:string}) {
  return <svg aria-hidden="true" viewBox="0 0 120 92" className={className}>
    {kind===0&&<>
      <path d="M10 61Q7 48 21 43Q22 26 42 26Q57 26 64 42Q78 35 88 51L110 60Z" fill="#d9f0f3"/>
      <circle cx="87" cy="23" r="12" fill="#f8e8ae"/>
      <path d="M4 90L35 50L53 70L78 31L120 76V92Z" fill="#83c8ab"/>
      <path d="M35 50L20 72L35 66L51 72ZM78 31L63 54L78 47L95 57Z" fill="#d6f3e3"/>
      <path d="M12 92L50 73L72 86L103 55L120 72V92Z" fill="#b0d78d"/>
      <path d="M90 84L100 63L109 84Z M73 87L81 69L89 87Z" fill="#398e73"/>
    </>}
    {kind===1&&<>
      <path d="M5 55Q0 38 19 37Q24 19 42 19Q58 20 65 34Q89 29 98 48L120 56V92H5Z" fill="#def2fb"/>
      <circle cx="65" cy="42" r="22" fill="#acd9ef" stroke="#fff" strokeWidth="2"/>
      <path d="M43 42H87M47 28Q65 40 83 28M47 56Q65 44 83 56M65 20V64M65 20Q39 42 65 64M65 20Q91 42 65 64" fill="none" stroke="#fff" strokeWidth="1.5"/>
      <path d="M101 21L105 21L108 55L119 90H87L98 55Z" fill="#75b3d7"/>
      <path d="M103 11V21M97 52H109M93 67H113M91 78H115M99 38L110 78M107 38L96 78M98 89L103 79L108 89" stroke="#3585ba" strokeWidth="1.5" fill="none"/>
    </>}
    {kind===2&&<>
      <path d="M5 76Q2 64 16 63Q19 51 30 52Q40 52 45 64Q60 54 71 72L110 92H5Z" fill="#fff1d4"/>
      <path d="M21 36L110 13L82 77L59 56L43 70L43 48Z" fill="#f5c96b"/>
      <path d="M21 36L110 13L43 48Z" fill="#ffe7a5"/>
      <path d="M43 48L110 13L59 56L43 70Z" fill="#e7a74b"/>
      <path d="M59 56L110 13L82 77Z" fill="#ffe2a0"/>
      <path d="M36 73Q15 84 1 80" stroke="#edb45a" strokeDasharray="4 4" strokeWidth="2" fill="none"/>
    </>}
    {kind===3&&<>
      <path d="M10 90Q4 71 20 62Q20 43 40 45Q52 28 73 40Q96 35 110 57L120 92Z" fill="#eee5fc"/>
      <g transform="translate(18 19) rotate(-12 38 27)"><rect width="71" height="54" rx="5" fill="#fff" stroke="#a9c9e8" strokeWidth="1.5"/><rect x="5" y="5" width="61" height="38" rx="2" fill="#a8d9f3"/><circle cx="52" cy="15" r="6" fill="#ffe4a4"/><path d="M5 43L28 19L44 35L66 22V43Z" fill="#76b59d"/></g>
      <g transform="translate(49 34) rotate(9 34 26)"><rect width="65" height="53" rx="5" fill="#fff" stroke="#bfd4ed" strokeWidth="1.5"/><rect x="5" y="5" width="55" height="36" rx="2" fill="#b9e3fb"/><circle cx="43" cy="14" r="7" fill="#ffe8b4"/><path d="M5 41L20 21L35 35L47 24L60 41Z" fill="#81bda1"/><path d="M5 41L28 34L60 41Z" fill="#5eaac7"/></g>
    </>}
  </svg>
}
