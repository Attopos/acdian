import { EditorState, StateEffect } from '@codemirror/state';
import { EditorView } from '@codemirror/view';
import { undo, redo } from '@codemirror/commands';
import { syntaxTree } from '@codemirror/language';
import { toggleFormat, setBlock } from './format-toolbar.js';
import { startComment } from './comments.js';

export const isTouch=()=>globalThis.acdianTouch===true;

export function dashPrefixFix(line) {
  const match=/^[ \t]*([-–—]+)/.exec(line);
  if(!match||!/[–—]/.test(match[1]))return null;
  const from=match[0].length-match[1].length;
  return {from,to:match[0].length,insert:match[1].replace(/—/g,'--').replace(/–/g,'-')};
}
const straightQuotes=text=>text.replace(/[“”]/g,'"').replace(/[‘’]/g,"'");
function inCode(state,pos) {
  for(let node=syntaxTree(state).resolveInner(pos,-1);node;node=node.parent)if(['InlineCode','FencedCode','CodeBlock'].includes(node.name))return true;
  return false;
}
const smartPunctuation=EditorState.transactionFilter.of(tr=>{
  if(!tr.docChanged||!tr.isUserEvent('input.type')||tr.isUserEvent('input.type.compose'))return tr;
  const fixes=[];
  tr.changes.iterChanges((fromA,toA,fromB,toB,inserted)=>{
    const line=tr.newDoc.lineAt(fromB),fix=dashPrefixFix(line.text);
    if(fix&&!fixes.some(item=>item.from===line.from+fix.from))fixes.push({from:line.from+fix.from,to:line.from+fix.to,insert:fix.insert});
    const text=inserted.toString();
    if(/[“”‘’]/.test(text)&&inCode(tr.startState,fromA))fixes.push({from:fromB,to:toB,insert:straightQuotes(text)});
  });
  return fixes.length?[tr,{changes:fixes,sequential:true}]:tr;
});
export const compositionDone=StateEffect.define();
export const composing=tr=>tr.isUserEvent('input.type.compose');
export const compositionEndWatcher=EditorView.domEventHandlers({
  compositionend(_event,view){
    setTimeout(()=>{if(!view.composing)view.dispatch({effects:compositionDone.of(null)});},0);
    return false;
  }
});

export function compositionFix(text,head,typed,chosen) {
  if(!typed||typed===chosen)return null;
  const from=head-typed.length;
  return from>=0&&text.slice(from,head)===typed?{from,to:head,insert:chosen}:null;
}
function composedWord() {
  let typed='';
  return EditorView.domEventHandlers({
    compositionstart(){typed='';return false;},
    compositionupdate(event){if(/[A-Za-z]/.test(event.data||''))typed=event.data;return false;},
    compositionend(event,view){
      const chosen=event.data||'',was=typed;typed='';
      if(!chosen||!was||was===chosen)return false;
      const targetDoc=view.state.doc;
      setTimeout(()=>{
        if(view.state.doc!==targetDoc)return;
        const head=view.state.selection.main.head,fix=compositionFix(view.state.sliceDoc(Math.max(0,head-was.length),head),Math.min(head,was.length),was,chosen);
        if(fix)view.dispatch({changes:{from:head-was.length,to:head,insert:chosen},selection:{anchor:head-was.length+chosen.length},userEvent:'input.type'});
      },0);
      return false;
    }
  });
}

export function touchInput(post) {
  if(!isTouch())return [];
  return [
    smartPunctuation,composedWord(),
    EditorView.domEventHandlers({beforeinput(event,view){
      if(event.inputType==='historyUndo'){event.preventDefault();undo(view);return true;}
      if(event.inputType==='historyRedo'){event.preventDefault();redo(view);return true;}
      return false;
    }}),
    EditorView.scrollMargins.of(()=>({top:24,bottom:56})),
    EditorView.updateListener.of(update=>{if(update.focusChanged)post({type:'focus',focused:update.view.hasFocus});})
  ];
}
const actions={
  bold:toggleFormat('bold'),italic:toggleFormat('italic'),strike:toggleFormat('strike'),code:toggleFormat('code'),
  h1:setBlock('h1',true),bullet:setBlock('bullet',true),todo:setBlock('todo',true),quote:setBlock('quote',true),comment:startComment,undo,redo
};
export function installTouchCommands(view) {
  if(!isTouch())return;
  globalThis.acdianFormat=name=>{const run=actions[name];if(run){run(view);view.focus();}};
  const COLUMN=380,TEXT=840;
  const shift=()=>{const room=(innerWidth-TEXT)/2;document.documentElement.style.setProperty('--center-shift',(innerWidth>=1000&&room<COLUMN+16?Math.min(COLUMN+16-room,room):0)+'px');dispatchEvent(new Event('acdian-relayout'));};
  shift();
  let hold=null,origin=null;
  const cancel=()=>{if(hold){clearTimeout(hold);hold=null;}};
  view.dom.addEventListener('touchstart',event=>{
    const image=event.target.closest?.('img[data-live-resource]');cancel();
    if(!image||event.touches.length!==1)return;
    origin=[event.touches[0].clientX,event.touches[0].clientY];
    hold=setTimeout(()=>{hold=null;globalThis.webkit?.messageHandlers?.acdian?.postMessage({type:'imageMenu',target:image.dataset.liveResource});},500);
  },{passive:true});
  view.dom.addEventListener('touchmove',event=>{if(hold&&Math.hypot(event.touches[0].clientX-origin[0],event.touches[0].clientY-origin[1])>10)cancel();},{passive:true});
  view.dom.addEventListener('touchend',cancel,{passive:true});
  addEventListener('resize',()=>{shift();if(view.hasFocus)view.dispatch({scrollIntoView:true});});
}
