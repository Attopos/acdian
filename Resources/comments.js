import { StateField, StateEffect, Transaction, Prec } from '@codemirror/state';
import { EditorView, Decoration, ViewPlugin, keymap } from '@codemirror/view';
import { invertedEffects } from '@codemirror/commands';
import { editorLanguage, messagesForLanguage } from './ui-language.js';
import { ask } from './editor-extras.js';

const CONTEXT=32;
const newID=()=>globalThis.crypto?.randomUUID?.()??(Date.now().toString(36)+Math.random().toString(36).slice(2,10));
const floating=thread=>thread.whole||thread.detached;
const mapThread=(thread,mapping)=>floating(thread)?thread:{...thread,from:mapping.mapPos(thread.from,1),to:mapping.mapPos(thread.to,-1)};

const addThread=StateEffect.define({map:mapThread});
const updateThread=StateEffect.define();
const removeThread=StateEffect.define();
const restoreThread=StateEffect.define({map:mapThread});
const loadThreads=StateEffect.define();
const reloadThreads=StateEffect.define();
const setActive=StateEffect.define();
const outside=Transaction.addToHistory.of(false);

const initial={threads:[],active:null,discarded:new Set()};
function detach(thread,doc) {
  const from=Math.min(thread.from,doc.length),to=Math.min(Math.max(thread.to,from),doc.length);
  const quote=thread.quote&&to<=from?thread.quote:doc.sliceString(from,to);
  return {...thread,detached:true,quote,prefix:thread.prefix??doc.sliceString(Math.max(0,from-CONTEXT),from),suffix:thread.suffix??doc.sliceString(to,Math.min(doc.length,to+CONTEXT))};
}
function attach(thread,from,to) {
  const {detached,quote,prefix,suffix,...rest}=thread;
  return {...rest,from,to};
}
export const commentsField=StateField.define({
  create:()=>initial,
  update(value,tr) {
    let {threads,active,discarded}=value;
    if(tr.docChanged&&threads.some(thread=>!floating(thread))) {
      let changed=false;const next=[];
      for(const thread of threads) {
        if(floating(thread)){next.push(thread);continue;}
        const from=tr.changes.mapPos(thread.from,1),to=tr.changes.mapPos(thread.to,-1);
        if(from===thread.from&&to===thread.to){next.push(thread);continue;}
        changed=true;
        if(to>from)next.push({...thread,from,to});
        else {
          const lost=detach(thread,tr.startState.doc);
          if(lost.quote&&!tr.isUserEvent('delete')){
            const lo=Math.max(0,Math.min(from,to)-1200),hi=Math.min(tr.newDoc.length,Math.max(from,to)+1200);
            const local=anchorComment(tr.newDoc.sliceString(lo,hi),{...lost,from:Math.max(0,from-lo)});
            let found=local&&{from:lo+local.from,to:lo+local.to};
            if(!found&&!tr.isUserEvent('input')&&(lo>0||hi<tr.newDoc.length))found=anchorComment(tr.newDoc.toString(),{...lost,from});
            if(found&&found.to>found.from){next.push(attach(lost,found.from,found.to));continue;}
          }
          next.push(lost);
        }
      }
      if(changed)threads=next;
    }
    for(const effect of tr.effects) {
      if(effect.is(loadThreads)){threads=effect.value;active=null;discarded=new Set();}
      else if(effect.is(reloadThreads)){
        const drafts=threads.filter(thread=>!thread.replies.length&&!effect.value.some(t=>t.id===thread.id));
        threads=[...effect.value,...drafts];
        if(active&&!threads.some(thread=>thread.id===active))active=null;
        discarded=new Set();
      }
      else if(effect.is(addThread))threads=[...threads.filter(thread=>thread.id!==effect.value.id),effect.value];
      else if(effect.is(updateThread))threads=threads.map(thread=>thread.id===effect.value.id?{...thread,...effect.value}:thread);
      else if(effect.is(removeThread)){threads=threads.filter(thread=>thread.id!==effect.value);discarded=new Set(discarded).add(effect.value);}
      else if(effect.is(restoreThread)) {
        const kept=effect.value;
        if(discarded.has(kept.id)||kept.to<=kept.from)continue;
        threads=threads.some(thread=>thread.id===kept.id)?threads.map(thread=>thread.id===kept.id?attach(thread,kept.from,kept.to):thread):[...threads,attach(kept,kept.from,kept.to)];
      }
      else if(effect.is(setActive))active=effect.value;
    }
    if(active&&!threads.some(thread=>thread.id===active))active=null;
    if(threads===value.threads&&active===value.active&&discarded===value.discarded)return value;
    return {threads,active,discarded};
  },
  provide:field=>Prec.highest(EditorView.decorations.from(field,value=>{
    const ranges=[];
    for(const thread of value.threads) {
      if(floating(thread)||thread.solved||thread.to<=thread.from)continue;
      ranges.push(Decoration.mark({class:'cm-comment-mark'+(thread.id===value.active?' cm-comment-active':''),attributes:{'data-comment':thread.id}}).range(thread.from,thread.to));
    }
    return Decoration.set(ranges,true);
  }))
});

const undoPlaces=invertedEffects.of(tr=>{
  if(!tr.docChanged)return [];
  const restored=[];
  for(const thread of tr.startState.field(commentsField).threads) {
    if(floating(thread))continue;
    let touched=false;
    tr.changes.iterChangedRanges((from,to)=>{if(from<thread.to&&to>thread.from)touched=true;});
    if(touched)restored.push(restoreThread.of(thread));
  }
  return restored;
});

export function serializeComments(state) {
  const doc=state.doc,threads=[];
  for(const thread of state.field(commentsField).threads) {
    if(!thread.replies.length)continue;
    const replies=thread.replies.map(r=>{const item={id:r.id,text:r.text,created:r.created};if(r.edited)item.edited=r.edited;if(r.collapsed)item.collapsed=true;return item;});
    const item={id:thread.id,created:thread.created,replies};
    if(thread.solved)item.solved=true;
    if(thread.collapsed)item.collapsed=true;
    if(thread.whole)item.whole=true;
    else if(thread.detached)Object.assign(item,{detached:true,from:thread.from,to:thread.from,quote:thread.quote||'',prefix:thread.prefix||'',suffix:thread.suffix||''});
    else Object.assign(item,{from:thread.from,to:thread.to,quote:doc.sliceString(thread.from,thread.to),prefix:doc.sliceString(Math.max(0,thread.from-CONTEXT),thread.from),suffix:doc.sliceString(thread.to,Math.min(doc.length,thread.to+CONTEXT))});
    threads.push(item);
  }
  return threads.length?JSON.stringify({version:1,threads}):null;
}
const commonStart=(a,b)=>{let n=0;while(n<a.length&&n<b.length&&a[n]===b[n])n++;return n;};
const commonEnd=(a,b)=>{let n=0;while(n<a.length&&n<b.length&&a[a.length-1-n]===b[b.length-1-n])n++;return n;};
function occurrences(text,part,limit=2000) {
  const found=[];if(!part)return found;
  for(let at=text.indexOf(part);at>=0&&found.length<limit;at=text.indexOf(part,at+1))found.push(at);
  return found;
}
function similarity(a,b) {
  if(a===b)return 1;
  if(a.length<2||b.length<2)return 0;
  const pairs=new Map();
  for(let i=0;i<a.length-1;i++){const pair=a.slice(i,i+2);pairs.set(pair,(pairs.get(pair)||0)+1);}
  let shared=0;
  for(let i=0;i<b.length-1;i++){const pair=b.slice(i,i+2),count=pairs.get(pair);if(count){shared++;pairs.set(pair,count-1);}}
  return 2*shared/(a.length+b.length-2);
}
export function anchorComment(text,saved) {
  const quote=typeof saved.quote==='string'?saved.quote:'';
  if(!quote)return null;
  const from=Number.isFinite(saved.from)?saved.from:0;
  if(text.slice(from,from+quote.length)===quote)return {from,to:from+quote.length};
  const prefix=saved.prefix||'',suffix=saved.suffix||'';
  const place=at=>commonEnd(text.slice(Math.max(0,at-prefix.length),at),prefix)+commonStart(text.slice(at+quote.length,at+quote.length+suffix.length),suffix)-Math.abs(at-from)/(text.length+1);
  const exact=occurrences(text,quote);
  if(exact.length){let best=exact[0],score=place(best);for(const at of exact.slice(1)){const s=place(at);if(s>score){best=at;score=s;}}return {from:best,to:best+quote.length};}
  if(quote.length<4)return null;
  const candidates=[],reach=quote.length*3+64;
  const ends=(start,part,within)=>occurrences(text.slice(start,start+within),part,50).map(at=>start+at);
  if(prefix.length>=6&&suffix.length>=6)for(const at of occurrences(text,prefix,200)){if(candidates.length>=400)break;const start=at+prefix.length;for(const end of ends(start,suffix,reach)){candidates.push([start,end]);if(candidates.length>=400)break;}}
  const edge=Math.max(2,Math.min(12,Math.floor(quote.length/3)));
  const head=quote.slice(0,edge),tail=quote.slice(-edge);
  for(const start of occurrences(text,head,200)){if(candidates.length>=400)break;for(const end of ends(start+head.length,tail,reach)){candidates.push([start,end+tail.length]);if(candidates.length>=400)break;}}
  let best=null,score=.45;
  for(const [start,end] of candidates) {
    if(end<=start)continue;
    const s=similarity(quote,text.slice(start,end))-Math.abs(start-from)/(text.length+1)/10;
    if(s>score){best={from:start,to:end};score=s;}
  }
  return best;
}
export function placeComments(text,json) {
  let data;
  try{data=typeof json==='string'&&json?JSON.parse(json):null;}catch{data=null;}
  if(!data||!Array.isArray(data.threads))return [];
  const threads=[];
  for(const saved of data.threads) {
    if(!saved||typeof saved.id!=='string'||!Array.isArray(saved.replies))continue;
    const replies=saved.replies.filter(reply=>reply&&typeof reply.text==='string'&&reply.text.trim()).map(reply=>({id:typeof reply.id==='string'?reply.id:newID(),text:reply.text,created:Number(reply.created)||Date.now(),...(Number(reply.edited)?{edited:Number(reply.edited)}:{}),...(reply.collapsed?{collapsed:true}:{})}));
    if(!replies.length)continue;
    const base={id:saved.id,created:Number(saved.created)||replies[0].created,replies,solved:!!saved.solved,...(saved.collapsed?{collapsed:true}:{})};
    if(saved.whole){threads.push({...base,whole:true,from:0,to:0});continue;}
    const quote=typeof saved.quote==='string'?saved.quote:'';
    const place=saved.detached?(quote.length>=4&&text.includes(quote)?anchorComment(text,saved):null):anchorComment(text,saved);
    if(place&&place.to>place.from)threads.push({...base,whole:false,...place});
    else {
      const at=Math.max(0,Math.min(Number.isFinite(saved.from)?saved.from:0,text.length));
      threads.push({...base,whole:false,detached:true,from:at,to:at,quote,prefix:typeof saved.prefix==='string'?saved.prefix:'',suffix:typeof saved.suffix==='string'?saved.suffix:''});
    }
  }
  return threads;
}
export const loadComments=(state,json)=>loadThreads.of(placeComments(state.doc.toString(),json));
export const reloadComments=(state,json)=>reloadThreads.of(placeComments(state.doc.toString(),json));

let focusRequest=null;
export function startComment(view) {
  const range=view.state.selection.main;
  let from=range.from,to=range.to;
  const text=view.state.sliceDoc(from,to);
  from+=text.length-text.trimStart().length;to-=text.length-text.trimEnd().length;
  const whole=to<=from;
  const existing=whole&&view.state.field(commentsField).threads.find(thread=>thread.whole&&!thread.solved);
  const id=existing?existing.id:newID();
  focusRequest=id;
  const effects=existing?[setActive.of(id)]:[addThread.of({id,from:whole?0:from,to:whole?0:to,whole,created:Date.now(),replies:[],solved:false}),setActive.of(id)];
  view.dispatch({effects,annotations:outside});
  return id;
}

const svg=paths=>`<svg viewBox="0 0 20 20" aria-hidden="true">${paths.map(d=>`<path d="${d}"/>`).join('')}</svg>`;
export const commentIcon=svg(['M4 5.5A1.5 1.5 0 0 1 5.5 4h9A1.5 1.5 0 0 1 16 5.5v6a1.5 1.5 0 0 1-1.5 1.5H9l-3.5 3v-3h0A1.5 1.5 0 0 1 4 11.5z','M7.5 7.5h5','M7.5 10h3']);
const deepseekIcon='<svg class="cm-deepseek-logo" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" fill-rule="evenodd" d="M23.748 4.482c-.254-.124-.364.113-.512.234-.051.039-.094.09-.137.136-.372.397-.806.657-1.373.626-.829-.046-1.537.214-2.163.848-.133-.782-.575-1.248-1.247-1.548-.352-.156-.708-.311-.955-.65-.172-.241-.219-.51-.305-.774-.055-.16-.11-.323-.293-.35-.2-.031-.278.136-.356.276-.313.572-.434 1.202-.422 1.84.027 1.436.633 2.58 1.838 3.393.137.093.172.187.129.323-.082.28-.18.552-.266.833-.055.179-.137.217-.329.14a5.526 5.526 0 01-1.736-1.18c-.857-.828-1.631-1.742-2.597-2.458a11.365 11.365 0 00-.689-.471c-.985-.957.13-1.743.388-1.836.27-.098.093-.432-.779-.428-.872.004-1.67.295-2.687.684a3.055 3.055 0 01-.465.137 9.597 9.597 0 00-2.883-.102c-1.885.21-3.39 1.102-4.497 2.623C.082 8.606-.231 10.684.152 12.85c.403 2.284 1.569 4.175 3.36 5.653 1.858 1.533 3.997 2.284 6.438 2.14 1.482-.085 3.133-.284 4.994-1.86.47.234.962.327 1.78.397.63.059 1.236-.03 1.705-.128.735-.156.684-.837.419-.961-2.155-1.004-1.682-.595-2.113-.926 1.096-1.296 2.746-2.642 3.392-7.003.05-.347.007-.565 0-.845-.004-.17.035-.237.23-.256a4.173 4.173 0 001.545-.475c1.396-.763 1.96-2.015 2.093-3.517.02-.23-.004-.467-.247-.588zM11.581 18c-2.089-1.642-3.102-2.183-3.52-2.16-.392.024-.321.471-.235.763.09.288.207.486.371.739.114.167.192.416-.113.603-.673.416-1.842-.14-1.897-.167-1.361-.802-2.5-1.86-3.301-3.307-.774-1.393-1.224-2.887-1.298-4.482-.02-.386.093-.522.477-.592a4.696 4.696 0 011.529-.039c2.132.312 3.946 1.265 5.468 2.774.868.86 1.525 1.887 2.202 2.891.72 1.066 1.494 2.082 2.48 2.914.348.292.625.514.891.677-.802.09-2.14.11-3.054-.614zm1-6.44a.306.306 0 01.415-.287.302.302 0 01.2.288.306.306 0 01-.31.307.303.303 0 01-.304-.308zm3.11 1.596c-.2.081-.399.151-.59.16a1.245 1.245 0 01-.798-.254c-.274-.23-.47-.358-.552-.758a1.73 1.73 0 01.016-.588c.07-.327-.008-.537-.239-.727-.187-.156-.426-.199-.688-.199a.559.559 0 01-.254-.078c-.11-.054-.2-.19-.114-.358.028-.054.16-.186.192-.21.356-.202.767-.136 1.146.016.352.144.618.408 1.001.782.391.451.462.576.685.914.176.265.336.537.445.848.067.195-.019.354-.25.452z"/></svg>';
const icons={
  ai:deepseekIcon,
  resolve:svg(['M4.5 10.5l3.5 3.5 7.5-8']),
  reopen:svg(['M5 9a5 5 0 1 1 1.5 4.5','M5 5v4h4']),
  remove:svg(['M5 6h10','M8 6V4.5h4V6','M6.5 6l.7 9.5h5.6l.7-9.5']),
  edit:svg(['M12.5 4.5l3 3L8 15H5v-3z']),
  collapse:svg(['M5 6l4 4-4 4','M11 6l4 4-4 4']),
  chevron:svg(['M7 5.5l4.5 4.5L7 14.5']),
  prompt:svg(['M4 6.5h12','M4 13.5h12','M8 4.5v4','M12 11.5v4'])
};
const GAP=16,CARD=340,COLUMN=384,HEADER=52;
const COLUMN_GAP=40,TEXT_MIN=460,PAGE=900;
const collapsedKey='acdian.commentsCollapsed';
const storedCollapsed=()=>{try{return localStorage.getItem(collapsedKey)==='1';}catch{return false;}};

function timeLabel(ms,language,strings) {
  const seconds=(Date.now()-ms)/1000;
  if(seconds<60)return strings.justNow;
  try {
    const relative=new Intl.RelativeTimeFormat(language,{numeric:'auto'});
    if(seconds<3600)return relative.format(-Math.floor(seconds/60),'minute');
    if(seconds<86400)return relative.format(-Math.floor(seconds/3600),'hour');
    const date=new Date(ms),now=new Date();
    return date.toLocaleDateString(language,{month:'short',day:'numeric',...(date.getFullYear()===now.getFullYear()?{}:{year:'numeric'})});
  } catch { return new Date(ms).toLocaleDateString(); }
}
function autosize(input) {input.style.height='auto';input.style.height=Math.min(200,input.scrollHeight+2)+'px';}
const AI_MENTION=/^@([A-Za-z][A-Za-z0-9._-]{0,24})(?:[\s:：,，-]+|\n|$)/;
function splitAuthor(raw) {
  const m=AI_MENTION.exec(raw);
  if(!m)return {author:null,body:raw};
  return {author:'@'+m[1],body:raw.slice(m[0].length)};
}
function escapeHTML(s) {
  return s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
}
function renderMathHTML(tex,display) {
  const clean=tex.trim();
  if(!clean)return '';
  const tag=display?'div':'span';
  const cls=display?'cm-comment-math-block':'cm-comment-math';
  if(globalThis.katex?.renderToString) {
    try {
      return `<${tag} class="${cls}">${globalThis.katex.renderToString(clean,{displayMode:display,throwOnError:false,trust:false})}</${tag}>`;
    } catch {}
  }
  return `<${tag} class="${cls}" data-tex="${escapeHTML(clean)}">${escapeHTML(display?'$$'+clean+'$$':'$'+clean+'$')}</${tag}>`;
}
function stickerURL(filename,pagePath) {
  return 'acdian-resource://vault/'+encodeURIComponent('Attachments/stickers/'+filename)+'?from='+encodeURIComponent(pagePath||'');
}
function makeStickerBadge(kind,author,pagePath,extraClass) {
  const wrap=document.createElement('span');
  wrap.className='cm-comment-sticker '+(kind==='ai'?'is-ai':'is-user')+(extraClass?' '+extraClass:'');
  const img=document.createElement('img');
  img.decoding='async';
  img.alt=author||'AC';
  const stem=kind==='ai'?(author?author.replace(/^@/,'').toLowerCase():'deepseek'):'avatar';
  const fallbacks=[stem+'.png',stem+'.webp',stem+'.jpg',stem+'.jpeg'];
  let idx=0;
  img.src=stickerURL(fallbacks[0],pagePath);
  img.addEventListener('error',()=>{
    idx++;
    if(idx<fallbacks.length){img.src=stickerURL(fallbacks[idx],pagePath);return;}
    img.remove();
    wrap.classList.add('is-fallback');
    if(kind==='ai')wrap.innerHTML=deepseekIcon;
    else wrap.textContent='AC';
  });
  wrap.append(img);
  return wrap;
}
function previewSummary(raw) {
  return raw
    .replace(/```[\s\S]*?```/g,' [code] ')
    .replace(/\$\$([\s\S]+?)\$\$/g,'$1')
    .replace(/\[([^\]]+)\]\([^)]+\)/g,'$1')
    .replace(/[#*_`~>$]/g,'')
    .replace(/\s+/g,' ')
    .trim();
}
function renderInlineMarkdown(text) {
  const codes=[],maths=[];
  let src=text.replace(/`([^`\n]+)`/g,(_,c)=>{codes.push(c);return '\u0000C'+String(codes.length-1)+'\u0000';});
  src=src.replace(/\\\((.+?)\\\)/g,(_,m)=>{maths.push(renderMathHTML(m,false));return '\u0000M'+String(maths.length-1)+'\u0000';});
  src=src.replace(/\$(?!\s)((?:\\.|[^$\\\n])+?)(?<!\s)\$(?![0-9])/g,(_,m)=>{maths.push(renderMathHTML(m,false));return '\u0000M'+String(maths.length-1)+'\u0000';});
  src=src.replace(/\$(\S)\$(?![0-9])/g,(_,m)=>{maths.push(renderMathHTML(m,false));return '\u0000M'+String(maths.length-1)+'\u0000';});
  let out=escapeHTML(src);
  out=out.replace(/\[([^\]\n]+)\]\((https?:\/\/[^\s)]+)\)/g,'<a class="cm-comment-link" href="$2">$1</a>');
  out=out.replace(/\*\*([^\n*]+(?:\*(?!\*)[^\n*]*)*)\*\*/g,'<strong>$1</strong>');
  out=out.replace(/~~([^\n~]+)~~/g,'<del>$1</del>');
  out=out.replace(/(^|[^*])\*([^\s*\n](?:[^\n*]*[^\s*\n])?)\*(?!\*)/g,'$1<em>$2</em>');
  out=out.replace(/\u0000C(\d+)\u0000/g,(_,i)=>'<code>'+escapeHTML(codes[Number(i)])+'</code>');
  return out.replace(/\u0000M(\d+)\u0000/g,(_,i)=>maths[Number(i)]);
}
function renderCommentMarkdown(raw) {
  const parts=raw.split(/(```[^\n]*\n[\s\S]*?```|\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\])/g);
  const html=[];
  let olCount=0;
  for(const part of parts) {
    if(!part)continue;
    if(part.startsWith('```')&&part.endsWith('```')) {
      const nl=part.indexOf('\n');
      const code=nl>=0?part.slice(nl+1,-3).replace(/\n$/,''):part.slice(3,-3);
      html.push('<pre><code>'+escapeHTML(code)+'</code></pre>');
      continue;
    }
    if((part.startsWith('$$')&&part.endsWith('$$')&&part.length>4)||(part.startsWith('\\[')&&part.endsWith('\\]')&&part.length>4)) {
      html.push(renderMathHTML(part.slice(2,-2),true));
      continue;
    }
    const lines=part.split('\n');
    let list=null,para=[];
    const flushPara=()=>{if(para.length){html.push('<p>'+para.map(renderInlineMarkdown).join('<br>')+'</p>');para=[];}};
    const flushList=()=>{
      if(list){
        const attr=list.tag==='ol'&&list.start>1?` start="${list.start}"`:'';
        html.push('<'+list.tag+' class="cm-comment-list"'+attr+'>'+list.items.map(s=>'<li>'+renderInlineMarkdown(s)+'</li>').join('')+'</'+list.tag+'>');
        list=null;
      }
    };
    for(const line of lines) {
      if(!line.trim()){flushPara();flushList();continue;}
      const hd=/^\s*#{1,6}\s+(.+)$/.exec(line);
      if(hd){flushPara();flushList();olCount=0;html.push('<p class="cm-comment-h">'+renderInlineMarkdown(hd[1])+'</p>');continue;}
      const ul=/^\s*[-*•]\s+(.+)$/.exec(line);
      if(ul){flushPara();if(!list||list.tag!=='ul'){flushList();list={tag:'ul',items:[]};}list.items.push(ul[1]);continue;}
      const ol=/^\s*(\d+)\.\s+(.+)$/.exec(line);
      if(ol){
        flushPara();
        if(!list||list.tag!=='ol'){
          flushList();
          const start=olCount>0?olCount+1:Math.max(1,Number(ol[1]));
          list={tag:'ol',start,items:[]};
          olCount=start-1;
        }
        list.items.push(ol[2]);
        olCount++;
        continue;
      }
      const bq=/^\s*>\s?(.*)$/.exec(line);
      if(bq){flushPara();flushList();html.push('<blockquote class="cm-comment-bq">'+renderInlineMarkdown(bq[1])+'</blockquote>');continue;}
      flushList();
      if(/^\s*(?:---+|\*\*\*+)\s*$/.test(line)){flushPara();olCount=0;continue;}
      para.push(line);
    }
    flushPara();flushList();
  }
  return html.join('');
}

const stashedDrafts=new Map();

function commentsPanel(config) {return ViewPlugin.fromClass(class {
  constructor(view) {
    this.view=view;this.cards=new Map();this.badges=new Map();this.editing=null;this.documentID=config.documentID?.()||'';this.path=config.path();
    const draftKey=this.documentID||this.path;
    this.drafts=draftKey&&stashedDrafts.has(draftKey)?new Map(stashedDrafts.get(draftKey)):new Map();
    this.pendingAI=new Set();this.aiThreads=new Set();this.showSolved=false;this.mode=null;this.lastJumpID=null;this.lastJumpScroll=null;
    this.dom=document.createElement('div');this.dom.className='cm-comments';
    this.footer=document.createElement('button');this.footer.type='button';this.footer.className='cm-comments-solved';
    this.footer.addEventListener('click',()=>{this.showSolved=!this.showSolved;this.render(true);});
    this.panel=document.createElement('div');this.panel.className='cm-comments-panel';
    this.header=document.createElement('div');this.header.className='cm-comments-header';
    this.heading=document.createElement('button');this.heading.type='button';this.heading.className='cm-comments-heading';
    this.heading.addEventListener('click',()=>this.jumpToComment());
    this.headerActions=document.createElement('div');this.headerActions.className='cm-comments-header-actions';
    this.promptBtn=document.createElement('button');this.promptBtn.type='button';this.promptBtn.className='cm-comment-tool cm-comments-prompt-btn';this.promptBtn.innerHTML=icons.prompt;this.promptBtn.title='AI Prompt';
    this.promptBtn.addEventListener('click',()=>this.togglePromptPanel());
    this.collapse=document.createElement('button');this.collapse.type='button';this.collapse.className='cm-comment-tool cm-comments-collapse';this.collapse.innerHTML=icons.collapse;
    this.collapse.addEventListener('click',()=>this.setCollapsed(true));
    this.headerActions.append(this.promptBtn,this.collapse);
    this.header.append(this.heading,this.headerActions);
    this.promptBox=document.createElement('div');this.promptBox.className='cm-ai-prompt-box';this.promptBox.hidden=true;
    this.buildPromptBox();
    this.opener=document.createElement('button');this.opener.type='button';this.opener.className='cm-comments-opener';this.opener.hidden=true;
    this.opener.addEventListener('click',()=>this.setCollapsed(false));
    this.collapsed=storedCollapsed();
    globalThis.acdianToggleComments=()=>this.setCollapsed(!this.collapsed);
    globalThis.acdianStartComment=()=>{if(this.collapsed)this.setCollapsed(false);startComment(this.view);};
    globalThis.acdianAskAI=()=>this.openAIComment();
    this.dom.append(this.panel,this.footer,this.header,this.promptBox,this.opener);
    this.dom.addEventListener('mousedown',event=>event.stopPropagation());
    view.scrollDOM.append(this.dom);
    this.resize=new ResizeObserver(()=>this.schedule());this.resize.observe(view.scrollDOM);
    this.relayout=()=>this.schedule();window.addEventListener('acdian-relayout',this.relayout);
    this.saved=serializeComments(view.state);this.saveTimer=null;this.pendingPath=null;
    this.render(true);
  }
  setPath(nextPath) {
    if(!nextPath)return;
    this.path=nextPath;
    if(this.pendingPath!==null||this.saveTimer)this.pendingPath=nextPath;
  }
  commitActiveEdit() {
    if(!this.editing)return;
    const editor=this.dom.querySelector('.cm-comment-editor');
    const {thread,reply}=this.editing;
    this.editing=null;
    if(editor&&this.thread(thread))this.editReply(thread,reply,editor.value);
  }
  update(update) {
    if(!this.documentID)this.documentID=config.documentID?.()||'';
    const before=update.startState.field(commentsField),after=update.state.field(commentsField);
    const language=update.startState.facet(editorLanguage)!==update.state.facet(editorLanguage);
    if(before!==after||language)this.render(language);
    const loaded=update.transactions.some(tr=>tr.effects.some(effect=>effect.is(loadThreads)||effect.is(reloadThreads)));
    const path=config.path();
    if(loaded){this.saved=serializeComments(update.state);this.path=path;}
    else if(before.threads!==after.threads) {
      const moved=before.threads.length===after.threads.length&&!update.transactions.some(tr=>tr.effects.some(effect=>effect.is(addThread)||effect.is(updateThread)||effect.is(removeThread)||effect.is(restoreThread)));
      this.queueSave(moved?1000:0);
    }
    else if(path!==this.path){this.path=path;if(this.saveTimer)this.pendingPath=path;}
    if(update.geometryChanged||update.docChanged||update.viewportChanged||before!==after)this.schedule();
  }
  queueSave(delay) {
    clearTimeout(this.saveTimer);
    this.pendingPath=config.path();
    this.saveTimer=setTimeout(()=>this.save(),delay);
  }
  save() {
    clearTimeout(this.saveTimer);this.saveTimer=null;
    const path=this.pendingPath??config.path();this.pendingPath=null;
    if(!path)return;
    const data=serializeComments(this.view.state);
    if(path===this.path&&data===this.saved)return;
    this.path=path;this.saved=data;
    config.post({type:'comments',currentPath:path,data});
  }
  destroy() {
    this.commitActiveEdit();
    const key=this.documentID||this.path;
    if(key){
      if(this.drafts.size){
        stashedDrafts.delete(key);
        stashedDrafts.set(key,new Map(this.drafts));
        if(stashedDrafts.size>50)stashedDrafts.delete(stashedDrafts.keys().next().value);
      } else stashedDrafts.delete(key);
    }
    if(this.saveTimer)this.save();
    this.resize.disconnect();window.removeEventListener('acdian-relayout',this.relayout);this.dom.remove();
    this.view.scrollDOM.classList.remove('cm-comments-wide','cm-comments-narrow');
    for(const name of ['--comment-left','--column'])document.documentElement.style.removeProperty(name);
    if(this.layoutKey)config.post({type:'textLeft',left:null});
  }
  setCollapsed(collapsed) {
    this.collapsed=collapsed;
    try{localStorage.setItem(collapsedKey,collapsed?'1':'0');}catch{}
    if(globalThis.acdianTouch){
      config.post({type:'commentsCollapsed',collapsed});
      const state=this.view.state.field(commentsField);
      if(!collapsed&&state.active==null&&state.threads.length)this.dispatch(setActive.of(state.threads[0].id));
    }
    this.schedule();
  }
  strings(){return messagesForLanguage(this.view.state.facet(editorLanguage)).comments;}
  dispatch(...effects){this.view.dispatch({effects,annotations:outside});}
  thread(id){return this.view.state.field(commentsField).threads.find(thread=>thread.id===id);}
  render(force=false) {
    const {threads,active}=this.view.state.field(commentsField),strings=this.strings(),language=this.view.state.facet(editorLanguage);
    const solved=threads.filter(thread=>thread.solved).length;
    const shown=threads.filter(thread=>!thread.solved||this.showSolved);
    for(const [id,card] of this.cards)if(!shown.some(thread=>thread.id===id)){card.dom.remove();this.cards.delete(id);this.badges.get(id)?.remove();this.badges.delete(id);}
    for(const thread of shown) {
      let card=this.cards.get(thread.id);
      if(!card){card=this.makeCard(thread.id);this.cards.set(thread.id,card);this.dom.insertBefore(card.dom,this.footer);}
      if(force||card.thread!==thread)this.fill(card,thread,strings,language);
      card.dom.classList.toggle('active',thread.id===active);
      let badge=this.badges.get(thread.id);
      if(!badge){badge=document.createElement('button');badge.type='button';badge.className='cm-comment-badge';badge.addEventListener('click',()=>this.dispatch(setActive.of(this.view.state.field(commentsField).active===thread.id?null:thread.id)));this.badges.set(thread.id,badge);this.dom.append(badge);}
      badge.innerHTML=commentIcon;badge.append(String(thread.replies.length||''));badge.title=strings.show;badge.classList.toggle('active',thread.id===active);
    }
    const open=threads.filter(thread=>!thread.solved&&thread.replies.length).length;
    this.heading.textContent=strings.title.replace('%d',open);
    this.heading.title=language.startsWith('zh')?'跳转到最近评论（再次点击切换下一条）':'Jump to nearest comment (click again for next)';
    this.collapse.title=strings.collapse;this.collapse.setAttribute('aria-label',strings.collapse);
    this.opener.innerHTML=commentIcon;this.opener.append(String(open||''));this.opener.title=strings.expand;this.opener.setAttribute('aria-label',strings.expand);
    this.footer.hidden=!solved;
    this.footer.textContent=(this.showSolved?strings.hideSolved:strings.showSolved).replace('%d',solved);
    if(focusRequest&&this.cards.has(focusRequest)) {
      const card=this.cards.get(focusRequest);focusRequest=null;
      requestAnimationFrame(()=>{card.input.focus({preventScroll:true});});
    }
    this.schedule();
  }
  buildPromptBox() {
    const title=document.createElement('div');title.className='cm-ai-prompt-title';title.innerHTML=deepseekIcon+'<span>AI Prompt</span>';
    const input=document.createElement('textarea');input.className='cm-comment-input cm-ai-prompt-input';input.rows=3;input.spellcheck=false;
    const bar=document.createElement('div');bar.className='cm-ai-prompt-bar';
    const reset=document.createElement('button');reset.type='button';reset.className='cm-ai-prompt-reset';reset.textContent='Reset';
    const save=document.createElement('button');save.type='button';save.className='cm-ai-prompt-save';save.textContent='Save';
    reset.addEventListener('click',async()=>{
      input.value=this.defaultAIPrompt||'';
      await ask(config.post,{type:'setAIPrompt',prompt:''},5000);
      this.promptBox.hidden=true;
    });
    save.addEventListener('click',async()=>{
      await ask(config.post,{type:'setAIPrompt',prompt:input.value},5000);
      this.promptBox.hidden=true;
    });
    input.addEventListener('keydown',event=>{
      if(event.isComposing||event.keyCode===229)return;
      if(event.key==='Escape'){event.preventDefault();this.promptBox.hidden=true;}
      else if(event.key==='Enter'&&(event.metaKey||event.ctrlKey)){event.preventDefault();save.click();}
    });
    bar.append(reset,save);
    this.promptInput=input;this.promptResetBtn=reset;this.promptSaveBtn=save;
    this.promptBox.append(title,input,bar);
  }
  async togglePromptPanel(anchorEl=null) {
    if(!this.promptBox.hidden){this.promptBox.hidden=true;return;}
    const zh=this.view.state.facet(editorLanguage).startsWith('zh');
    this.promptResetBtn.textContent=zh?'恢复默认':'Reset';
    this.promptSaveBtn.textContent=zh?'保存':'Save';
    const res=await ask(config.post,{type:'getAIPrompt'},5000);
    if(res&&typeof res.prompt==='string'){
      this.defaultAIPrompt=res.defaultPrompt||res.prompt;
      this.promptInput.value=res.prompt;
    }
    this.promptAnchor=anchorEl;
    this.promptBox.hidden=false;
    this.positionPromptBox();
    requestAnimationFrame(()=>this.promptInput.focus({preventScroll:true}));
  }
  positionPromptBox() {
    if(this.promptBox.hidden)return;
    const width=Math.min(CARD,window.innerWidth-24);
    this.promptBox.style.width=width+'px';
    if(this.promptAnchor&&this.promptAnchor.isConnected) {
      const r=this.promptAnchor.getBoundingClientRect();
      this.promptBox.style.top=Math.min(window.innerHeight-180,Math.max(12,Math.round(r.bottom+6)))+'px';
      this.promptBox.style.right=Math.max(12,Math.round(window.innerWidth-r.right))+'px';
    } else {
      const r=this.header.getBoundingClientRect();
      this.promptBox.style.top=Math.round((r.bottom||HEADER)+6)+'px';
      this.promptBox.style.right=Math.max(12,Math.round(window.innerWidth-(r.right||window.innerWidth-16)+12))+'px';
    }
  }
  toggleThreadFold(id) {
    const thread=this.thread(id);if(!thread||!thread.replies.length)return;
    this.dispatch(updateThread.of({id,collapsed:!thread.collapsed}));
  }
  toggleReplyFold(threadID,replyID) {
    const thread=this.thread(threadID);if(!thread)return;
    const replies=thread.replies.map(r=>r.id===replyID?{...r,collapsed:!r.collapsed}:r);
    this.dispatch(updateThread.of({id:threadID,replies}));
  }
  makeCard(id) {
    const dom=document.createElement('div');dom.className='cm-comment-card';dom.dataset.id=id;
    const head=document.createElement('div');head.className='cm-comment-head';
    const fold=this.tool(()=>this.toggleThreadFold(id));fold.classList.add('cm-comment-fold');fold.innerHTML=icons.chevron;
    const quote=document.createElement('div');quote.className='cm-comment-quote';
    quote.addEventListener('click',event=>{
      const thread=this.thread(id);
      if(thread&&thread.replies.length&&(this.view.state.field(commentsField).active===id||thread.collapsed)){
        event.stopPropagation();
        this.toggleThreadFold(id);
      }
    });
    const countBadge=document.createElement('span');countBadge.className='cm-comment-fold-count';countBadge.hidden=true;
    const ai=this.tool(()=>this.askAI(id));ai.classList.add('cm-comment-ai');
    const resolve=this.tool(()=>{const thread=this.thread(id);if(!thread)return;if(!thread.replies.length){this.dispatch(removeThread.of(id));return;}this.dispatch(updateThread.of({id,solved:!thread.solved}),setActive.of(null));});
    const remove=this.tool(()=>this.dispatch(removeThread.of(id)));
    head.append(fold,quote,countBadge,ai,resolve,remove);
    if(globalThis.acdianTouch){const hide=this.tool(()=>this.setCollapsed(true));hide.classList.add('cm-comments-collapse');hide.innerHTML=icons.collapse;hide.title=this.strings().collapse;hide.setAttribute('aria-label',this.strings().collapse);head.append(hide);}
    const replies=document.createElement('div');replies.className='cm-comment-replies';
    const composer=document.createElement('div');composer.className='cm-comment-composer';
    const aiHeader=document.createElement('div');aiHeader.className='cm-comment-ai-head';aiHeader.hidden=true;
    const aiLabel=document.createElement('span');aiLabel.className='cm-comment-ai-label';aiLabel.append(makeStickerBadge('ai','@deepseek',config.path(),'is-mini'));
    const aiPromptBtn=document.createElement('button');aiPromptBtn.type='button';aiPromptBtn.className='cm-comment-prompt-pill';aiPromptBtn.innerHTML=icons.prompt+'<span>Prompt</span>';
    aiPromptBtn.addEventListener('click',event=>{event.stopPropagation();this.togglePromptPanel(aiPromptBtn);});
    aiHeader.append(aiLabel,aiPromptBtn);
    const input=document.createElement('textarea');input.className='cm-comment-input';input.rows=1;input.spellcheck=false;
    composer.append(aiHeader,input);
    dom.append(head,replies,composer);
    dom.addEventListener('mousedown',event=>{
      if(event.target.closest('button'))return;
      if(this.view.state.field(commentsField).active!==id)this.dispatch(setActive.of(id));
    });
    input.addEventListener('input',()=>{this.drafts.set(id,input.value);autosize(input);this.schedule();});
    input.addEventListener('keydown',event=>{
      if(event.isComposing||event.keyCode===229)return;
      if((event.metaKey||event.ctrlKey)&&!event.shiftKey&&!event.altKey&&event.key.toLowerCase()==='e'){event.preventDefault();event.stopPropagation();if(input.value.trim())this.submit(id,input,true);else this.openAIComment(id);return;}
      if(event.key==='Enter'&&!event.shiftKey&&!event.altKey){event.preventDefault();this.submit(id,input,this.aiThreads.has(id));}
      else if(event.key==='Escape'){event.preventDefault();input.value='';this.drafts.delete(id);this.aiThreads.delete(id);this.leave(id);}
    });
    input.addEventListener('blur',()=>setTimeout(()=>{
      const thread=this.thread(id);
      if(thread&&!thread.replies.length&&!this.pendingAI.has(id)&&!input.value.trim()&&document.activeElement!==input){this.aiThreads.delete(id);this.dispatch(removeThread.of(id));}
    },200));
    return {dom,fold,quote,countBadge,ai,aiHeader,resolve,remove,replies,input,thread:null};
  }
  openAIComment(targetID=null) {
    if(this.collapsed)this.setCollapsed(false);
    const state=this.view.state.field(commentsField);
    let id=targetID||state.active;
    if(!id)id=startComment(this.view);
    this.aiThreads.add(id);
    const card=this.cards.get(id),thread=this.thread(id);
    if(card&&thread) {
      this.fill(card,thread,this.strings(),this.view.state.facet(editorLanguage));
      this.schedule();
      requestAnimationFrame(()=>card.input.focus({preventScroll:true}));
    } else {
      focusRequest=id;
    }
  }
  async askAI(id) {
    const card=this.cards.get(id),thread=this.thread(id);
    if(!card||!thread||this.pendingAI.has(id))return;
    this.pendingAI.add(id);
    card.ai.classList.add('loading');
    this.fill(card,thread,this.strings(),this.view.state.facet(editorLanguage));
    this.schedule();
    const quote=thread.whole?'':thread.detached?(thread.quote||''):this.view.state.sliceDoc(thread.from,thread.to);
    const history=thread.replies.map(r=>r.text).join('\n\n---\n\n');
    const result=await ask(config.post,{type:'askAIComment',quote,history,context:this.view.state.doc.toString().slice(0,12000)},65000);
    this.pendingAI.delete(id);
    card.ai.classList.remove('loading');
    const latest=this.thread(id);
    if(!latest)return;
    if(result&&typeof result.answer==='string'&&result.answer.trim()) {
      this.dispatch(updateThread.of({id,replies:[...latest.replies,{id:newID(),text:result.answer.trim(),created:Date.now(),collapsed:false}]}));
    } else if(result&&typeof result.error==='string'&&result.error.trim()) {
      this.dispatch(updateThread.of({id,replies:[...latest.replies,{id:newID(),text:'@ai '+result.error.trim(),created:Date.now(),collapsed:false}]}));
    } else {
      this.fill(card,latest,this.strings(),this.view.state.facet(editorLanguage));
      this.schedule();
    }
  }
  tool(run) {
    const button=document.createElement('button');button.type='button';button.className='cm-comment-tool';
    button.addEventListener('click',event=>{event.stopPropagation();run();});
    return button;
  }
  submit(id,input,callAI=false) {
    const text=input.value.replace(/\s+$/,'');
    if(!text.trim())return;
    const thread=this.thread(id);if(!thread)return;
    input.value='';this.drafts.delete(id);autosize(input);
    const reply=updateThread.of({id,replies:[...thread.replies,{id:newID(),text,created:Date.now(),collapsed:false}]});
    if(callAI) {
      this.dispatch(reply);
      requestAnimationFrame(()=>this.askAI(id));
      return;
    }
    if(thread.replies.length||globalThis.acdianTouch){this.dispatch(reply);return;}
    this.dispatch(reply,setActive.of(null));this.view.focus();
  }
  leave(id) {
    const thread=this.thread(id);
    if(thread&&!thread.replies.length){this.dispatch(removeThread.of(id));}
    else this.dispatch(setActive.of(null));
    this.view.focus();
  }
  fill(card,thread,strings,language) {
    card.thread=thread;
    const threadCollapsed=!!thread.collapsed&&thread.replies.length>0&&!this.pendingAI.has(thread.id);
    card.dom.classList.toggle('solved',!!thread.solved);
    card.dom.classList.toggle('draft',!thread.replies.length);
    card.dom.classList.toggle('detached',!!thread.detached);
    card.dom.classList.toggle('thread-collapsed',threadCollapsed);
    card.fold.hidden=!thread.replies.length;
    card.countBadge.hidden=!threadCollapsed;
    card.countBadge.textContent=String(thread.replies.length);
    card.quote.textContent=thread.whole?strings.page:thread.detached?strings.detached.replace('%s',(thread.quote||'').replace(/\s+/g,' ')):this.view.state.sliceDoc(thread.from,thread.to).replace(/\s+/g,' ');
    card.quote.title=card.quote.textContent;
    const aiPending=this.aiThreads.has(thread.id);
    card.dom.classList.toggle('is-ai-mode',aiPending);
    card.aiHeader.hidden=!aiPending;
    card.ai.innerHTML=icons.ai;card.ai.title='@deepseek (⌘E)';card.ai.setAttribute('aria-label','@deepseek (⌘E)');card.ai.hidden=!thread.replies.length&&!this.pendingAI.has(thread.id);
    card.resolve.innerHTML=thread.solved?icons.reopen:icons.resolve;
    card.resolve.title=thread.solved?strings.reopen:strings.resolve;card.resolve.setAttribute('aria-label',card.resolve.title);
    card.resolve.hidden=!thread.replies.length;
    card.remove.innerHTML=icons.remove;card.remove.title=strings.deleteThread;card.remove.setAttribute('aria-label',strings.deleteThread);
    card.input.placeholder=aiPending?(language.startsWith('zh')?'向 @deepseek 提问，回车发送…':'Ask @deepseek, press Enter…'):(thread.replies.length?strings.reply:strings.placeholder);
    card.input.parentElement.dataset.time=strings.justNow;
    card.input.setAttribute('aria-label',card.input.placeholder);
    if(document.activeElement!==card.input)card.input.value=this.drafts.get(thread.id)||'';
    const activeEditor=card.dom.querySelector('.cm-comment-editor');
    if(this.editing?.thread===thread.id&&activeEditor&&(document.activeElement===activeEditor||activeEditor.contains(document.activeElement))) {
      autosize(card.input);
      return;
    }
    const items=[];
    for(const reply of thread.replies) {
      const parsed=splitAuthor(reply.text);
      const body=parsed.body.trim()?parsed.body:reply.text;
      const isEditing=this.editing?.thread===thread.id&&this.editing.reply===reply.id;
      const isCollapsed=!!reply.collapsed&&!isEditing;
      const item=document.createElement('div');item.className='cm-comment-reply'+(parsed.author?' is-ai':'')+(isCollapsed?' is-collapsed':'');
      const avatarBtn=document.createElement('button');avatarBtn.type='button';avatarBtn.className='cm-comment-avatar-btn';
      avatarBtn.title=isCollapsed?(language.startsWith('zh')?'展开':'Expand'):(language.startsWith('zh')?'折叠':'Collapse');
      avatarBtn.append(makeStickerBadge(parsed.author?'ai':'user',parsed.author,config.path(),isCollapsed?'is-mini':''));
      avatarBtn.addEventListener('click',event=>{event.stopPropagation();this.toggleReplyFold(thread.id,reply.id);});
      const content=document.createElement('div');content.className='cm-comment-reply-body';
      if(isCollapsed) {
        const preview=document.createElement('div');preview.className='cm-comment-preview';
        preview.textContent=previewSummary(body);
        content.append(preview);
        item.addEventListener('click',event=>{
          if(event.target.closest('button'))return;
          this.toggleReplyFold(thread.id,reply.id);
        });
      } else if(isEditing) {
        const input=document.createElement('textarea');input.className='cm-comment-input cm-comment-editor';input.rows=1;input.spellcheck=false;input.value=reply.text;
        input.setAttribute('aria-label',strings.edit);
        const done=save=>{
          if(this.editing?.reply!==reply.id)return;
          this.editing=null;
          if(save)this.editReply(thread.id,reply.id,input.value);
          else this.fill(card,this.thread(thread.id)||thread,this.strings(),this.view.state.facet(editorLanguage));
        };
        input.addEventListener('keydown',event=>{
          if(event.isComposing||event.keyCode===229)return;
          if(event.key==='Enter'&&!event.shiftKey&&!event.altKey){event.preventDefault();done(true);}
          else if(event.key==='Escape'){event.preventDefault();done(false);}
        });
        input.addEventListener('input',()=>{autosize(input);this.schedule();});
        input.addEventListener('blur',()=>done(true));
        content.append(input);
        requestAnimationFrame(()=>{autosize(input);input.focus({preventScroll:true});input.setSelectionRange(input.value.length,input.value.length);this.schedule();});
      } else {
        const text=document.createElement('div');text.className='cm-comment-text';
        text.innerHTML=renderCommentMarkdown(body);
        text.addEventListener('click',event=>{
          const link=event.target.closest('a.cm-comment-link');
          if(!link)return;
          event.preventDefault();event.stopPropagation();
          config.post({type:'external',target:link.getAttribute('href'),currentPath:config.path()});
        });
        text.addEventListener('dblclick',()=>{this.editing={thread:thread.id,reply:reply.id};this.fill(card,this.thread(thread.id),this.strings(),this.view.state.facet(editorLanguage));});
        content.append(text);
      }
      const tools=document.createElement('span');tools.className='cm-comment-reply-tools';
      const foldBtn=this.tool(()=>this.toggleReplyFold(thread.id,reply.id));
      foldBtn.classList.add('cm-comment-reply-fold');foldBtn.innerHTML=icons.chevron;
      const edit=this.tool(()=>{this.editing={thread:thread.id,reply:reply.id};this.fill(card,this.thread(thread.id),this.strings(),this.view.state.facet(editorLanguage));});
      edit.innerHTML=icons.edit;edit.title=strings.edit;edit.setAttribute('aria-label',strings.edit);
      const remove=this.tool(()=>this.removeReply(thread.id,reply.id));
      remove.innerHTML=icons.remove;remove.title=strings.deleteReply;remove.setAttribute('aria-label',strings.deleteReply);
      tools.append(edit,remove,foldBtn);
      item.append(avatarBtn,content,tools);
      items.push(item);
    }
    if(this.pendingAI.has(thread.id)) {
      const wait=document.createElement('div');wait.className='cm-comment-reply is-ai cm-comment-thinking';
      wait.innerHTML=deepseekIcon+'<span class="cm-ai-dots"><i></i><i></i><i></i></span>';
      items.push(wait);
    }
    card.replies.replaceChildren(...items);
    autosize(card.input);
  }
  editReply(threadID,replyID,value) {
    const thread=this.thread(threadID);if(!thread)return;
    const text=value.replace(/\s+$/,'');
    if(!text.trim()){this.removeReply(threadID,replyID);return;}
    const old=thread.replies.find(reply=>reply.id===replyID);
    if(!old||old.text===text){const card=this.cards.get(threadID);if(card)this.fill(card,thread,this.strings(),this.view.state.facet(editorLanguage));return;}
    this.dispatch(updateThread.of({id:threadID,replies:thread.replies.map(reply=>reply.id===replyID?{...reply,text,edited:Date.now()}:reply)}));
  }
  removeReply(threadID,replyID) {
    const thread=this.thread(threadID);if(!thread)return;
    if(this.editing?.reply===replyID)this.editing=null;
    const replies=thread.replies.filter(reply=>reply.id!==replyID);
    this.dispatch(replies.length?updateThread.of({id:threadID,replies}):removeThread.of(threadID));
  }
  jumpToComment() {
    const view=this.view,scroller=view.scrollDOM;
    const box=scroller.getBoundingClientRect(),scrollTop=scroller.scrollTop;
    const content=view.contentDOM.getBoundingClientRect();
    const title=scroller.querySelector('.cm-page-title:not([hidden])');
    const pageTop=(title?title.getBoundingClientRect().top:content.top)-box.top+scrollTop+(title?parseFloat(getComputedStyle(title).paddingTop)||0:0);
    const items=[];
    for(const [id,card] of this.cards) {
      const thread=card.thread;if(!thread)continue;
      let top;
      if(floating(thread))top=pageTop;
      else {
        const pos=Math.min(thread.from,view.state.doc.length),coords=view.coordsAtPos(pos,1);
        top=coords?coords.top-box.top+scrollTop:view.documentTop-box.top+scrollTop+view.lineBlockAt(pos).top;
      }
      items.push({id,top,whole:floating(thread)});
    }
    if(!items.length)return;
    items.sort((a,b)=>(b.whole-a.whole)||(a.top-b.top));
    const offset=Math.min(160,scroller.clientHeight*0.22);
    const anchorY=scrollTop+offset;
    const active=view.state.field(commentsField).active;
    let pick=0;
    const lastIdx=this.lastJumpID?items.findIndex(item=>item.id===this.lastJumpID):-1;
    if(lastIdx>=0&&this.lastJumpScroll!==null&&Math.abs(scrollTop-this.lastJumpScroll)<140) {
      pick=(lastIdx+1)%items.length;
    } else {
      let best=Infinity;
      for(let i=0;i<items.length;i++) {
        const d=Math.abs(items[i].top-anchorY);
        if(d<best){best=d;pick=i;}
      }
      if(items.length>1&&items[pick].id===active&&best<40)pick=(pick+1)%items.length;
    }
    const target=items[pick];
    this.dispatch(setActive.of(target.id));
    const maxScroll=Math.max(0,scroller.scrollHeight-scroller.clientHeight);
    const dest=Math.min(maxScroll,Math.max(0,Math.round(target.top-offset)));
    this.lastJumpID=target.id;
    this.lastJumpScroll=dest;
    scroller.scrollTo({top:dest,behavior:'smooth'});
  }
  schedule() {
    if(!this.cards.size&&!this.layoutKey&&!this.mode&&!this.view.state.field(commentsField).threads.some(t=>t.solved))return;
    this.view.requestMeasure({key:this,read:view=>this.measure(view),write:measured=>this.place(measured)});
  }
  measure(view) {
    const scroller=view.scrollDOM,box=scroller.getBoundingClientRect(),scrollTop=scroller.scrollTop,scrollLeft=scroller.scrollLeft;
    const content=view.contentDOM.getBoundingClientRect(),style=getComputedStyle(view.contentDOM);
    const title=scroller.querySelector('.cm-page-title:not([hidden])');
    const pageTop=(title?title.getBoundingClientRect().top:content.top)-box.top+scrollTop+(title?parseFloat(getComputedStyle(title).paddingTop)||0:0);
    const items=[];
    for(const [id,card] of this.cards) {
      const thread=card.thread;if(!thread)continue;
      let top;
      if(floating(thread))top=pageTop;
      else {
        const pos=Math.min(thread.from,view.state.doc.length),coords=view.coordsAtPos(pos,1);
        top=coords?coords.top-box.top+scrollTop:view.documentTop-box.top+scrollTop+view.lineBlockAt(pos).top;
      }
      items.push({id,top,height:card.dom.offsetHeight,whole:floating(thread)});
    }
    const textRight=content.right-box.left+scrollLeft-(parseFloat(style.paddingRight)||0);
    const side=parseFloat(style.paddingLeft)||0,edge=parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--left-edge'))||side;
    const room=scroller.clientWidth-COLUMN-COLUMN_GAP-edge,text=Math.min(PAGE-2*side,room);
    const fit=items.length>0&&!this.collapsed&&!globalThis.acdianTouch&&room>=TEXT_MIN;
    const key=fit?Math.floor(edge+(room-text)/2-side)+'|'+Math.floor(text+2*side):'';
    return {items,key,wide:fit||(!this.layoutKey&&scroller.clientWidth+scrollLeft-textRight>=COLUMN+16),clientRight:scroller.clientWidth+scrollLeft,column:scroller.clientWidth-COLUMN+scrollLeft,fixedTop:box.top,fixedRight:window.innerWidth-box.left-scroller.clientWidth,bottom:Math.max(scroller.scrollHeight,scroller.clientHeight),right:content.right-box.left+scrollLeft,textRight:content.right-box.left+scrollLeft-(parseFloat(style.paddingRight)||0),line:parseFloat(getComputedStyle(view.contentDOM).lineHeight)||27,footer:this.footer.offsetHeight};
  }
  place(m) {
    const classes=this.view.scrollDOM.classList,any=m.items.length>0;
    const mode=any?(m.wide&&!this.collapsed?'wide':'narrow'):null;
    if(m.key!==(this.layoutKey||'')){
      this.layoutKey=m.key;const root=document.documentElement.style,[left,column]=m.key.split('|');
      if(m.key){root.setProperty('--comment-left',left+'px');root.setProperty('--column',column+'px');}
      else for(const name of ['--comment-left','--column'])root.removeProperty(name);
      config.post({type:'textLeft',left:m.key?+left+(parseFloat(getComputedStyle(this.view.contentDOM).paddingLeft)||0):null});
      this.mode=mode;requestAnimationFrame(()=>this.schedule());return;
    }
    classes.toggle('cm-comments-wide',mode==='wide');classes.toggle('cm-comments-narrow',mode==='narrow');
    for(const element of [this.panel,this.header]){element.style.top=m.fixedTop+'px';element.style.right=m.fixedRight+'px';element.style.width=COLUMN+'px';}
    this.positionPromptBox();
    const topInset=parseFloat(getComputedStyle(document.documentElement).getPropertyValue('--top-right-inset'))||0;
    this.opener.style.top=(m.fixedTop+12)+'px';this.opener.style.right=(m.fixedRight+16+topInset)+'px';
    this.opener.hidden=!(any&&this.collapsed&&(m.wide||globalThis.acdianTouch));
    classes.toggle('cm-comments-collapsed',any&&this.collapsed&&!!globalThis.acdianTouch);
    if(mode!==this.mode){this.mode=mode;requestAnimationFrame(()=>this.schedule());return;}
    const active=this.view.state.field(commentsField).active;
    const items=m.items.sort((a,b)=>(b.whole-a.whole)||(a.top-b.top));
    let bottom=0;
    if(mode==='wide') {
      const left=Math.round(m.column+(COLUMN-CARD)/2),tops=items.map(item=>Math.max(item.top,HEADER+12));
      const pinned=items.findIndex(item=>item.id===active);
      const start=pinned<0?0:pinned;
      for(let i=start+1;i<items.length;i++)tops[i]=Math.max(items[i].top,tops[i-1]+items[i-1].height+GAP);

      for(let i=start-1;i>=0;i--)tops[i]=Math.min(items[i].top,tops[i+1]-items[i].height-GAP);
      if(tops.length&&tops[0]<HEADER+12){tops[0]=HEADER+12;for(let i=1;i<items.length;i++)tops[i]=Math.max(tops[i],tops[i-1]+items[i-1].height+GAP);}
      items.forEach((item,i)=>{
        const card=this.cards.get(item.id).dom;
        card.style.left=left+'px';card.style.top=Math.round(tops[i])+'px';card.style.width=CARD+'px';
        bottom=Math.max(bottom,tops[i]+item.height);
      });
      this.footer.style.left=left+'px';this.footer.style.top=Math.round(bottom+GAP)+'px';
    } else if(mode==='narrow') {
      const width=Math.min(CARD,Math.max(200,m.right-16));
      let previous=null,shift=0;
      for(const item of items) {
        const badge=this.badges.get(item.id);
        shift=previous!==null&&Math.abs(previous-item.top)<4?shift+34:0;previous=item.top;
        if(badge){badge.style.left=Math.round(Math.min(m.textRight+8+shift,m.clientRight-40-shift))+'px';badge.style.top=Math.round(item.top+2)+'px';}
        const card=this.cards.get(item.id).dom;
        if(item.id===active){card.style.left=Math.round(Math.max(8,m.right-width-12))+'px';card.style.top=Math.round(item.top+m.line+4)+'px';card.style.width=width+'px';}
      }
    }
  }
}, {
  eventObservers:{
    click(event,view) {
      if(!view.state.selection.main.empty||!view.contentDOM.contains(event.target))return false;
      const pos=view.posAtCoords({x:event.clientX,y:event.clientY});
      const {threads,active:current}=view.state.field(commentsField);
      let id=null,size=Infinity;
      if(pos!=null)for(const thread of threads)if(!floating(thread)&&!thread.solved&&thread.from<=pos&&pos<=thread.to&&thread.to-thread.from<size){id=thread.id;size=thread.to-thread.from;}
      if(id!==current&&(id||current))view.dispatch({effects:setActive.of(id),annotations:outside});
      return false;
    }
  }
});}

export function comments(config) {
  return [commentsField,undoPlaces,commentsPanel(config),Prec.high(keymap.of([{key:'Mod-Shift-m',run:startComment}]))];
}
export const commentsTest={anchorComment,placeComments,serializeComments,similarity,startComment,commentsField,setActive,updateThread,removeThread,renderCommentMarkdown};
