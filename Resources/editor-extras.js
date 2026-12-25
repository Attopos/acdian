import { EditorState, EditorSelection, StateField, StateEffect, Prec } from '@codemirror/state';
import { EditorView, keymap } from '@codemirror/view';
import { isolateHistory } from '@codemirror/commands';
import { syntaxTree } from '@codemirror/language';
import { search, searchKeymap, openSearchPanel, closeSearchPanel, SearchQuery, setSearchQuery, getSearchQuery, findNext, findPrevious, replaceNext, replaceAll } from '@codemirror/search';
import { autocompletion, completionKeymap, startCompletion, acceptCompletion, completionStatus, selectedCompletion } from '@codemirror/autocomplete';
import { editorLanguage } from './ui-language.js';
import { moveCurrentBlock, duplicateCurrentBlock } from './block-drag.js';

let nextRequest=1;const waiting=new Map();
globalThis.acdianReply=({id,result})=>{const entry=waiting.get(id);if(entry){waiting.delete(id);clearTimeout(entry.timer);entry.resolve(result);}};
export function ask(post,message,timeout=8000) {
  return new Promise(resolve=>{
    const id=nextRequest++;
    const timer=setTimeout(()=>{if(waiting.delete(id))resolve(null);},timeout);
    waiting.set(id,{resolve,timer});
    post({...message,request:id});
  });
}

const phrases={
  en:{},
  es:{'Find':'Buscar','Replace':'Reemplazar','next':'siguiente','previous':'anterior','all':'todos','match case':'mayúsculas','regexp':'expresión regular','by word':'palabra completa','replace':'reemplazar','replace all':'reemplazar todo','close':'cerrar','current match':'coincidencia actual','on line':'en la línea','replaced $ matches':'$ reemplazos','replaced match on line $':'reemplazado en la línea $'},
  'zh-Hans':{'Find':'查找','Replace':'替换为','next':'下一个','previous':'上一个','all':'全部','match case':'区分大小写','regexp':'正则','by word':'全词匹配','replace':'替换','replace all':'全部替换','close':'关闭','current match':'当前匹配','on line':'第几行','replaced $ matches':'已替换 $ 处','replaced match on line $':'已替换第 $ 行的匹配'}
};
const languageKey=state=>{const language=state.facet(editorLanguage)||'en';return language.startsWith('zh')?'zh-Hans':language.startsWith('es')?'es':'en';};
const words={
  en:{find:'Find in page',replace:'Replace with',previous:'Previous (⇧↩)',next:'Next (↩)',caseSensitive:'Match case',regexp:'Regular expression',showReplace:'Replace',close:'Close (Esc)',replaceOne:'Replace',replaceEvery:'Replace all',none:'No results'},
  es:{find:'Buscar en la página',replace:'Reemplazar por',previous:'Anterior (⇧↩)',next:'Siguiente (↩)',caseSensitive:'Mayúsculas',regexp:'Expresión regular',showReplace:'Reemplazar',close:'Cerrar (Esc)',replaceOne:'Reemplazar',replaceEvery:'Reemplazar todo',none:'Sin resultados'},
  'zh-Hans':{find:'在页面中查找',replace:'替换为',previous:'上一个（⇧↩）',next:'下一个（↩）',caseSensitive:'区分大小写',regexp:'正则表达式',showReplace:'替换',close:'关闭（Esc）',replaceOne:'替换',replaceEvery:'全部替换',none:'无结果'}
};
const panels=new WeakMap();
class FindPanel {
  constructor(view) {
    this.view=view;const doc=view.dom.ownerDocument,t=words[languageKey(view.state)];
    const make=(tag,className,props={})=>Object.assign(doc.createElement(tag),{className,...props});
    this.dom=make('div','cm-acdian-find');this.dom.setAttribute('role','search');
    const row=make('div','cm-find-row'),replaceRow=make('div','cm-find-row cm-find-replace-row');
    this.search=make('input','cm-find-input',{type:'text',placeholder:t.find,spellcheck:false});this.search.setAttribute('main-field','true');
    this.count=make('span','cm-find-count');
    const button=(text,title,run,className='')=>{const element=make('button','cm-find-button '+className,{type:'button',textContent:text,title});element.setAttribute('aria-label',title);element.addEventListener('mousedown',event=>event.preventDefault());element.addEventListener('click',run);return element;};
    this.caseButton=button('Aa',t.caseSensitive,()=>{this.caseButton.classList.toggle('cm-find-on');this.commit();});
    this.regexButton=button('.*',t.regexp,()=>{this.regexButton.classList.toggle('cm-find-on');this.commit();});
    this.replaceToggle=button('⇄',t.showReplace,()=>this.showReplace(!this.replaceShown));
    row.append(this.search,this.count,button('↑',t.previous,()=>{findPrevious(view);}),button('↓',t.next,()=>{findNext(view);}),this.caseButton,this.regexButton,this.replaceToggle,button('✕',t.close,()=>closeSearchPanel(view),'cm-find-close'));
    this.replace=make('input','cm-find-input',{type:'text',placeholder:t.replace,spellcheck:false});
    replaceRow.append(this.replace,button(t.replaceOne,t.replaceOne,()=>{this.commit();replaceNext(view);},'cm-find-text'),button(t.replaceEvery,t.replaceEvery,()=>{this.commit();replaceAll(view);},'cm-find-text'));
    this.dom.append(row,replaceRow);this.replaceRow=replaceRow;this.showReplace(false);
    for(const field of [this.search,this.replace]) {
      field.addEventListener('input',()=>this.commit());
      field.addEventListener('keydown',event=>{
        if(event.isComposing||event.keyCode===229)return;
        if(event.key==='Escape'){event.preventDefault();closeSearchPanel(view);view.focus();}
        else if(event.key==='Enter'&&field===this.search){event.preventDefault();(event.shiftKey?findPrevious:findNext)(view);}
        else if(event.key==='Enter'&&field===this.replace){event.preventDefault();this.commit();(event.metaKey?replaceAll:replaceNext)(view);}
      });
    }
    const query=getSearchQuery(view.state);
    this.search.value=query.search;this.replace.value=query.replace;
    this.caseButton.classList.toggle('cm-find-on',query.caseSensitive);this.regexButton.classList.toggle('cm-find-on',query.regexp);
    this.cache=null;
    panels.set(view,this);
  }
  get top() {return true;}
  mount() {this.search.focus();this.search.select();this.refresh();}
  showReplace(on) {this.replaceShown=on;this.replaceRow.hidden=!on;this.replaceToggle.classList.toggle('cm-find-on',on);}
  commit() {
    const query=new SearchQuery({search:this.search.value,replace:this.replace.value,caseSensitive:this.caseButton.classList.contains('cm-find-on'),regexp:this.regexButton.classList.contains('cm-find-on')});
    if(!query.eq(getSearchQuery(this.view.state)))this.view.dispatch({effects:setSearchQuery.of(query)});
  }
  update(update) {
    for(const tr of update.transactions)for(const effect of tr.effects)if(effect.is(setSearchQuery)&&effect.value.search!==this.search.value)this.search.value=effect.value.search;
    if(update.docChanged||update.selectionSet||update.transactions.some(tr=>tr.effects.some(effect=>effect.is(setSearchQuery))))this.refresh();
  }
  refresh() {
    const state=this.view.state,query=getSearchQuery(state),t=words[languageKey(state)];
    if(!query.search||!query.valid){this.cache=null;this.count.textContent='';this.dom.classList.remove('cm-find-empty');return;}
    let matches=this.cache&&this.cache.doc===state.doc&&this.cache.search===query.search&&this.cache.caseSensitive===query.caseSensitive&&this.cache.regexp===query.regexp?this.cache.matches:null;
    if(!matches){
      matches=[];const cursor=query.getCursor(state);
      for(let next=cursor.next();!next.done&&matches.length<999;next=cursor.next())matches.push([next.value.from,next.value.to]);
      this.cache={doc:state.doc,search:query.search,caseSensitive:query.caseSensitive,regexp:query.regexp,matches};
    }
    const total=matches.length,main=state.selection.main;let current=0;
    for(let i=0;i<total;i++)if(matches[i][0]===main.from&&matches[i][1]===main.to){current=i+1;break;}
    this.count.textContent=total?`${current||'–'}/${total}${total>=999?'+':''}`:t.none;
    this.dom.classList.toggle('cm-find-empty',!total);
  }
}
export function findText(view,text) {
  openSearchPanel(view);
  view.dispatch({effects:setSearchQuery.of(new SearchQuery({search:text}))});
  const panel=panels.get(view);if(panel){panel.search.value=text;panel.commit();}
  view.dispatch({selection:{anchor:0}});findNext(view);
  return true;
}
export function findInPage(view,replace) {
  openSearchPanel(view);
  const panel=panels.get(view);
  if(panel){panel.showReplace(!!replace||panel.replaceShown);requestAnimationFrame(()=>{const field=replace?panel.replace:panel.search;field.focus();field.select();});}
  return true;
}

let pageCache={at:0,list:null};
export function invalidatePageCache(){pageCache={at:0,list:null};}
async function pageNames(post) {
  if(pageCache.list&&Date.now()-pageCache.at<20000)return pageCache.list;
  const list=await ask(post,{type:'listPages'},4000);
  if(Array.isArray(list))pageCache={at:Date.now(),list};
  return pageCache.list||[];
}
function wikiCompletions(post,getPath) {
  return async context=>{
    const before=context.matchBefore(/!?\[\[[^\]\[|\n]*$/);
    if(!before)return null;
    const tree=syntaxTree(context.state).resolveInner(context.pos,-1);
    for(let node=tree;node;node=node.parent)if(['FencedCode','CodeBlock','InlineCode'].includes(node.name))return null;
    const prefixLen=before.text.startsWith('!')?3:2;
    const rawInner=before.text.slice(prefixLen);
    const after=context.state.sliceDoc(context.pos,context.pos+2)===']]';
    if(rawInner.includes('#')) {
      const hashIdx=rawInner.indexOf('#');
      const target=rawInner.slice(0,hashIdx).trim();
      const hQuery=rawInner.slice(hashIdx+1).toLowerCase();
      const headings=await ask(post,{type:'listHeadings',target,from:getPath?getPath():''},3000);
      if(context.aborted||!Array.isArray(headings))return null;
      const scored=[];
      for(const item of headings) {
        const title=String(item?.title||'').trim();
        if(!title)continue;
        const lower=title.toLowerCase();
        const score=!hQuery?2:lower.startsWith(hQuery)?3:lower.includes(hQuery)?2:0;
        if(score)scored.push({title,level:item?.level||1,score});
      }
      scored.sort((a,b)=>b.score-a.score||a.level-b.level);
      const fromPos=before.from+prefixLen+hashIdx+1;
      const options=scored.slice(0,50).map(({title,level})=>({
        label:title,detail:'H'+level,wiki:true,
        apply:(view,_completion,from,to)=>{
          view.dispatch({changes:{from,to:after?to+2:to,insert:title+']]'},selection:{anchor:from+title.length+2},userEvent:'input.complete'});
        }
      }));
      return {from:fromPos,options,filter:false};
    }
    const query=rawInner.toLowerCase(),names=await pageNames(post);
    if(context.aborted)return null;
    const base=name=>name.split('/').pop(),counts=new Map();
    for(const name of names)counts.set(base(name),(counts.get(base(name))||0)+1);
    const scored=[];
    for(const name of names) {
      const short=base(name),lower=short.toLowerCase(),path=name.toLowerCase();
      const score=!query?2:lower.startsWith(query)?3:lower.includes(query)?2:path.includes(query)?1:0;
      if(score)scored.push({name,short,score});
    }
    scored.sort((a,b)=>b.score-a.score||a.short.length-b.short.length||a.short.localeCompare(b.short));
    const options=scored.slice(0,50).map(({name,short})=>({
      label:short,detail:name.includes('/')?name.slice(0,name.length-short.length-1):'',wiki:true,
      apply:(view,completion,from,to)=>{
        const target=counts.get(short)>1?name:short;
        view.dispatch({changes:{from,to:after?to+2:to,insert:target+']]'},selection:{anchor:from+target.length+2},userEvent:'input.complete'});
      }
    }));
    return {from:before.from+prefixLen,options,filter:false};
  };
}

const trackPaste=StateEffect.define();
const pastedLinks=StateField.define({
  create:()=>[],
  update(value,tr){
    let next=tr.docChanged?value.map(item=>({...item,from:tr.changes.mapPos(item.from,1)})):value;
    for(const effect of tr.effects)if(effect.is(trackPaste))next=effect.value.remove?next.filter(item=>item.id!==effect.value.id):[...next,effect.value];
    return next;
  }
});
const urlOnly=/^https?:\/\/[^\s<>"]+$/i;
const escapeTitle=title=>title.replace(/[\[\]|\\]/g,match=>'\\'+match);
const encodeURL=url=>url.replace(/\(/g,'%28').replace(/\)/g,'%29');
function inCodeAt(state,pos) {
  for(let node=syntaxTree(state).resolveInner(pos,-1);node;node=node.parent)if(['FencedCode','CodeBlock','InlineCode','HTMLBlock','Link','Image','LinkDestination','URL','Autolink'].includes(node.name))return true;
  return false;
}
function pasteLink(post) {
  return EditorView.domEventHandlers({paste(event,view){
    const data=event.clipboardData;if(!data||!view.state.facet(EditorView.editable)||view.state.readOnly)return false;
    if(data.files?.length||[...data.types].includes('Files'))return false;
    const text=(data.getData('text/plain')||'').trim(),range=view.state.selection.main;
    if(!urlOnly.test(text)||view.state.selection.ranges.length!==1||inCodeAt(view.state,range.from))return false;
    event.preventDefault();
    const safeURL=encodeURL(text);
    const selected=view.state.sliceDoc(range.from,range.to);
    if(!range.empty&&!selected.includes('\n')&&!urlOnly.test(selected.trim())) {
      const insert=`[${escapeTitle(selected)}](${safeURL})`;
      view.dispatch({changes:{from:range.from,to:range.to,insert},selection:{anchor:range.from+insert.length},userEvent:'input.paste'});
      return true;
    }
    const id=nextRequest++;
    view.dispatch({changes:{from:range.from,to:range.to,insert:text},selection:{anchor:range.from+text.length},effects:trackPaste.of({id,from:range.from,url:text}),userEvent:'input.paste'});
    ask(post,{type:'fetchTitle',url:text}).then(title=>{
      const item=view.state.field(pastedLinks).find(entry=>entry.id===id);
      if(!item)return;
      const remove=trackPaste.of({id,remove:true});
      if(view.composing||view.state.readOnly||typeof title!=='string'||!title.trim()||view.state.sliceDoc(item.from,item.from+text.length)!==text){view.dispatch({effects:remove});return;}
      const insert=`[${escapeTitle(title.trim())}](${safeURL})`,head=view.state.selection.main.head;
      const caretAfter=head===item.from+text.length;
      view.dispatch({changes:{from:item.from,to:item.from+text.length,insert},effects:remove,annotations:isolateHistory.of('full'),userEvent:'input.paste-title',
        ...(caretAfter?{selection:{anchor:item.from+insert.length}}:{})});
    });
    return true;
  }});
}

function wordCompletions(post) {
  return async context => {
    const before=context.matchBefore(/[A-Za-z][A-Za-z'-]{2,}$/);
    if(!before)return null;
    if(before.from>0&&/[A-Za-z0-9_/#@$`\[]/.test(context.state.sliceDoc(before.from-1,before.from)))return null;
    const lineBefore=context.state.sliceDoc(context.state.doc.lineAt(before.from).from,before.from);
    if(lineBefore.lastIndexOf('[[')>lineBefore.lastIndexOf(']]'))return null;
    if(/[A-Za-z]/.test(context.state.sliceDoc(context.pos,context.pos+1)))return null;
    if(inCodeAt(context.state,context.pos))return null;
    const prefix=before.text,lower=prefix.toLowerCase();
    const docWords=[];
    const seen=new Set([lower]);
    const re=/\b[A-Za-z][A-Za-z'-]{3,}\b/g;
    const docText=context.state.sliceDoc(Math.max(0,context.pos-24000),Math.min(context.state.doc.length,context.pos+24000));
    for(let m;(m=re.exec(docText))&&docWords.length<6;) {
      const w=m[0],wl=w.toLowerCase();
      if(wl.startsWith(lower)&&!seen.has(wl)){seen.add(wl);docWords.push(w);}
    }
    const sys=await ask(post,{type:'completeWord',word:prefix},1200);
    if(context.aborted)return null;
    const merged=[...docWords];
    if(Array.isArray(sys)) {
      for(const item of sys) {
        const w=String(item||'').trim(),wl=w.toLowerCase();
        if(!w||!wl.startsWith(lower)||seen.has(wl))continue;
        seen.add(wl);
        merged.push(w);
        if(merged.length>=8)break;
      }
    }
    if(!merged.length)return null;
    const cap=/^[A-Z][a-z]/.test(prefix);
    const options=merged.slice(0,8).map(w=>({label:cap&&w[0]===w[0].toLowerCase()?w[0].toUpperCase()+w.slice(1):w}));
    return {from:before.from,options,filter:false};
  };
}

export function editorExtras(post,getPath) {return [
  search({top:true,createPanel:view=>new FindPanel(view)}),
  EditorState.phrases.compute([editorLanguage],state=>phrases[languageKey(state)]),
  autocompletion({override:[wikiCompletions(post,getPath),wordCompletions(post)],icons:false,activateOnTyping:true,closeOnBlur:true}),
  pastedLinks,Prec.high(pasteLink(post)),
  Prec.high(keymap.of([
    {key:'Alt-Shift-ArrowUp',run:view=>moveCurrentBlock(view,-1)},
    {key:'Alt-Shift-ArrowDown',run:view=>moveCurrentBlock(view,1)},
    {key:'Mod-d',run:view=>duplicateCurrentBlock(view)},
    {key:'ArrowRight',run:view=>completionStatus(view.state)==='active'&&selectedCompletion(view.state)?.wiki?acceptCompletion(view):false},
    ...completionKeymap
  ])),
  keymap.of(searchKeymap)
];}
export { startCompletion };
