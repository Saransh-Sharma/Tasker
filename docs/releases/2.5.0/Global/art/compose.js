 figure.replaceChildren()
 figure.style.setProperty('--angle',row.angle+'deg')
 window.eva=window.botijo(figure,{shape:'flower',name:'Eva',color:['peach','tangerine'],eyes:'pill',finish:row.finish||'gloss',state:row.mood,badge:row.badge||'',size:'100%',badgeCorner:'top-right',interactive:false,animate:true})
 window.eva.lookAt(speech)
 await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)))
 window.eva.play(row.gesture)
 await new Promise(resolve=>setTimeout(resolve,row.frame))
 const svg=window.eva.element
 const frame=svg.cloneNode(true)
 window.eva.destroy()
 window.eva=null
 figure.replaceChildren(frame)
