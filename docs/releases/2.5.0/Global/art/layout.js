async ({row,code,copy,url,pad,pose})=>{
 const native=/^(ar|bn|gu|he|hi|ja|kn|ko|ml|mr|or|pa|ta|te|th|ur|zh)\b/.test(code)
 const rtl=/^(he|ar|ur)\b/.test(code)
 const title=document.querySelector('h1'), speech=document.querySelector('p'), figure=document.querySelector('figure')
 const w=innerWidth,h=innerHeight
 document.documentElement.lang=code
 document.body.className=[row.time,pad?'tablet':'',native?'native':''].join(' ')
 document.querySelector('aside').classList.toggle('rtl',rtl)
 title.dir=speech.dir=rtl?'rtl':'ltr'
 const parts=copy.slice(0,2)
 const lines=pad?[parts.join(/^(zh|ja|th)\b/.test(code)?'':' ')]:parts
 title.replaceChildren(...lines.map(s=>Object.assign(document.createElement('span'),{textContent:s})))
 speech.textContent=copy[2]
 title.style.fontSize=speech.style.fontSize=''
 const shot=document.querySelector('img')
 if(shot.src!==url)shot.src=url
 await Promise.all([shot.decode(),document.fonts.ready])
 const box=el=>el.getBoundingClientRect()
 const fit=(el,test,min)=>{
   let n=Math.floor(parseFloat(getComputedStyle(el).fontSize))
   while(!test() && n>min)el.style.fontSize=--n+'px'
   if(!test())throw Error([code,el.textContent,n,'does not fit'].join(' '))
   return n
 }
 const headline=fit(title,()=>[...title.children].every(ch=>box(ch).x>w*.041 && box(ch).right<w*.959 && box(ch).top>h*.011 && box(ch).bottom<h*(pad?.093:.139)),pad?54:49)
 const bubble=fit(speech,()=>box(speech).left>w*.036 && box(speech).right<w*.964 && speech.scrollWidth<=speech.clientWidth+1 && box(speech).height<(pad?.102:.085)*h,pad?38:33)
 const a=box(document.querySelector('article'))
 if(shot.naturalWidth!==w || shot.naturalHeight!==h || h-a.bottom<25 || a.top-box(speech).bottom<20)throw Error('Bad image or crop '+code)
 figure.style.setProperty('--angle',row.angle+'deg')
 if(pose)figure.innerHTML=pose
 else {
   /*POSE*/
 }
 return {pose:!pose?figure.innerHTML:null,headline,bubble}
}
