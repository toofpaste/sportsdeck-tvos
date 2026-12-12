// Render with node scripts/stadium.mjs | inkscape --pipe --export-filename=apps/tvos/App/Night.png
let seed=42
const rand=()=>((seed=(seed*1664525+1013904223)>>>0)/4294967296)
const output=console.log
output('<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="650" viewBox="0 0 1920 650"><defs><linearGradient id="sky" x2="0" y2="1"><stop stop-color="#041124"/><stop offset=".55" stop-color="#285881"/><stop offset=".82" stop-color="#d88368"/><stop offset="1" stop-color="#0f202b"/></linearGradient><radialGradient id="glow"><stop stop-color="white"/><stop offset=".13" stop-color="#b9f8ff" stop-opacity=".83"/><stop offset=".44" stop-color="#50b1ff" stop-opacity=".4"/><stop offset="1" stop-color="#389aff" stop-opacity="0"/></radialGradient><linearGradient id="fade"><stop stop-color="#060f1d"/><stop offset=".35" stop-color="#060f1d" stop-opacity=".85"/><stop offset=".72" stop-color="#060f1d" stop-opacity="0"/></linearGradient><linearGradient id="end" x2="0" y2="1"><stop offset=".7" stop-color="#060f1d" stop-opacity="0"/><stop offset="1" stop-color="#060f1d"/></linearGradient></defs><rect width="1920" height="650" fill="url(#sky)"/>')
const path=(d,fill,stroke='none',w=1,o=1)=>output('<path d="'+d+'" fill="'+fill+'" stroke="'+stroke+'" stroke-width="'+w+'" opacity="'+o+'"/>')
const dot=(x,y,r,color,op=1)=>output('<circle cx="'+x+'" cy="'+y+'" r="'+r+'" fill="'+color+'" opacity="'+op+'"/>')
for(let i=0;i<200;i++)dot(720+rand()*1200,rand()*290,rand()*.97,'#c0ffff',rand())
for(let i=0;i<900;i++){
 const x=rand()*1950
 const y=305+Math.sin(x/248)*34+rand()*30
 path('M'+x+' '+y+'l0 120h20v-120z','#243858','none',1,.48)
}
for(let i=0;i<100;i++){
 const x=600+rand()*1370,y=276+rand()*85,w=12+rand()*27
 path('M'+x+' '+y+'h'+w+'v100h-'+w+'z','#10253d')
 for(let n=0;n<10;n++)dot(x+4+Math.floor(rand()*3)*4,y+4+Math.floor(rand()*12)*6,1,'#ffbe80',rand())
}
const top=x=>380-0.00042*(x-1310)**2
path('M0 0 Q1310 754 1920 224 L1920 650H0Z','#0a2036')
for(let j=0;j<=3;j++){
 const y=x=>top(x)+j*(52+0.00010*(x-1310)**2)
 let d='M0 0'
 for(let x=0;x<=1930;x+=10)d+='L'+x+' '+y(x)
 path(d+'V650H0Z','#081629',j%2?'#5eb7dc':'#366691',4)
 path(d,'none','#c6fbff',1)
 for(let i=0;i<4200;i++){
  const x=520+rand()*1400
  dot(x,y(x)+8+rand()*(36+0.00008*(x-1310)**2),rand()*1.8,['#67a1d7','#f1faf5','#e07856','#42b7ce'][Math.floor(rand()*4)],rand()*.77)
 }
}
for(const [x,y,f] of [[950,136,.97],[1650,112,1.08],[1320,260,.48],[1885,13,1.29]]){
 output('<g transform="translate('+x+' '+y+') scale('+f+') rotate('+(x>1400?-9:8)+')">')
 path('M-6 24L-21 275H-8L0 45L8 275H21L6 24Z','#173553')
 path('M-94 -28H94V30H-94Z','#254e72','#a7d3f7',3)
 for(let i=0;i<13;i++)for(let j=0;j<4;j++){
  dot(-84+14*i,-18+12*j,4.4,'white')
  dot(-84+14*i,-18+12*j,16,'url(#glow)',.6)
 }
 output('<ellipse rx="285" ry="230" fill="url(#glow)" opacity=".58"/><ellipse rx="505" ry="4" fill="url(#glow)" opacity=".35"/>')
 path('M-90 0L-400 520L300 520L90 0Z','#bdedff','none',1,.055)
 output('</g>')
}
path('M0 606L1270 521L1920 500V650H0Z','#11665e','#66fed0',4)
for(let i=0;i<20;i++)path('M'+(330+i*100)+' 520L'+(-410+i*172)+' 650','none','#c6ffde',2,.5)
path('M0 0H1920V650H0Z','url(#fade)')
path('M0 0H1920V650H0Z','url(#end)')
output('</svg>')
