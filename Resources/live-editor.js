import { EditorState, EditorSelection, StateField, StateEffect, Compartment, Facet, Transaction, Prec, findClusterBreak } from '@codemirror/state';
import { EditorView, ViewPlugin, Decoration, WidgetType, keymap, placeholder, drawSelection, BlockType } from '@codemirror/view';
import { history, historyKeymap, defaultKeymap, indentWithTab, undo, redo } from '@codemirror/commands';
import { markdown, markdownKeymap } from '@codemirror/lang-markdown';
import { syntaxTree, ensureSyntaxTree, syntaxHighlighting, defaultHighlightStyle } from '@codemirror/language';
import { completionStatus } from '@codemirror/autocomplete';
import { GFM, InlineContext } from '@lezer/markdown';
import './cjk-emphasis.js';
import { slashCommands } from './slash-commands.js';
import { formatToolbar } from './format-toolbar.js';
import { touchInput, installTouchCommands, composing, compositionDone, compositionEndWatcher } from './touch-input.js';
import { markdownInput } from './markdown-input.js';
import { editorLanguage, normalizeLanguage, messagesForLanguage, uiText } from './ui-language.js';
import { comments, commentsField, loadComments, reloadComments, commentsTest } from './comments.js';
import { tableDecorations, tableKeymap, tableSelectionFilter, tableWidthField, tableColumnResize, tableAddControls, tablePaste, tableTest } from './rich-table.js';
import { blocksOf, moveBlock, moveCurrentBlock, duplicateBlock, duplicateCurrentBlock } from './block-drag.js';
import { editorExtras, findInPage, findText, ask, invalidatePageCache } from './editor-extras.js';
import { configureRichText, closeFloatingOverlays, codeLanguages, codeHighlight, codeHead, codeFolded, codePrefs, codePrefEffect, inlineHTML, scanInlineHTML, safeBlockStyle, MermaidWidget, folding, startFolded, taskToggleEffects, frameImage, parseEmbed, imageWidthless, InlineImageWidget, calloutHeader, TocWidget, keepWords, wordRanges, applyCjkSpacing, applyCjkSpacingDOM } from './rich-text.js';

const metadata = { currentPath: '', documentID: '', tabID: '', title: '', pageTitle: '', editable: true, resetToken: null, language:'en' };
const post = message => window.webkit?.messageHandlers?.acdian?.postMessage({...message,documentID:metadata.documentID});
let rawSource = '', lastSource = '', lineBreak = '\n', applyingExternal = false, revision = 0, pendingDiskRefresh = null;
const commentsPluginFacet = Facet.define({combine: v => v[0] ?? null});
const insertions = new Set();
let rawSnapshots = new Map();
const editability = new Compartment();
const localization = new Compartment();
const titleBlock=document.createElement('h1');
titleBlock.className='cm-page-title';titleBlock.spellcheck=false;
const dateStamp=document.createElement('div');
dateStamp.className='cm-date-stamp';dateStamp.hidden=true;dateStamp.setAttribute('aria-hidden','true');
const STAMP_MONTHS=['JAN','FEB','MAR','APR','MAY','JUN','JUL','AUG','SEP','OCT','NOV','DEC'];
function parseStampDate(text){
  const fm=/^---\r?\n([\s\S]{0,600}?)\r?\n---/.exec(String(text||''));
  if(!fm)return null;
  const m=/^\s*date\s*:\s*["']?(\d{4})[-./](1[0-2]|0?[1-9])(?:[-./](3[01]|[12]\d|0?[1-9]))?["']?\s*$/im.exec(fm[1]);
  if(!m)return null;
  const y=+m[1],mo=+m[2],d=m[3]?+m[3]:null;
  if(y<1990||y>2099||mo<1||mo>12||(d&&(d<1||d>31)))return null;
  return{y,m:mo,d};
}
let lastStampKey='';
function syncHeaderHeight(){
  const h=(dateStamp.hidden?0:dateStamp.offsetHeight)+(titleBlock.hidden?0:titleBlock.offsetHeight);
  document.documentElement.style.setProperty('--page-title-height',h+'px');
}
function paintDateStamp(text){
  const src=text===undefined?rawSource:text;
  const folderLabel=String(metadata.currentPath||'').split('/').slice(0,-1).filter(s=>s&&!s.startsWith('.')).join(' / ');
  const parsed=metadata.pageTitle?parseStampDate(src):null;
  const mon=parsed?(STAMP_MONTHS[parsed.m-1]||''):'';
  const dateStr=parsed?(parsed.d!=null?(mon+' '+String(parsed.d).padStart(2,'0')+', '+parsed.y):(mon+' '+parsed.y)):'';
  if(!metadata.pageTitle||(!folderLabel&&!dateStr)){
    titleBlock.classList.remove('has-stamp');
    if(lastStampKey!==''||!dateStamp.hidden){lastStampKey='';dateStamp.hidden=true;dateStamp.replaceChildren();syncHeaderHeight();}
    return;
  }
  const key=folderLabel+'\n'+dateStr;
  titleBlock.classList.remove('has-stamp');
  if(key===lastStampKey&&!dateStamp.hidden)return;
  lastStampKey=key;
  const nodes=[];
  if(folderLabel){const top=document.createElement('span');top.className='cm-date-stamp-top';top.textContent=folderLabel;nodes.push(top);}
  if(dateStr){const main=document.createElement('span');main.className='cm-date-stamp-main';main.textContent=dateStr;nodes.push(main);}
  dateStamp.replaceChildren(...nodes);
  dateStamp.hidden=false;
  syncHeaderHeight();
}
const typedTitle=()=>titleBlock.textContent.replace(/\s+/g,' ').trim();
function titleParts(title){
  return {tags:[],rest:String(title||'')};
}
function paintTitle(){
  titleBlock.textContent=metadata.pageTitle;
}
function showTitle(force){
  if(force||document.activeElement!==titleBlock)paintTitle();
  titleBlock.hidden=!metadata.pageTitle;
  titleBlock.contentEditable=metadata.editable?'plaintext-only':'false';
  paintDateStamp(rawSource);
  syncHeaderHeight();
}
function intoText(){view.focus();view.dispatch({selection:{anchor:firstVisiblePos(view.state.doc)},scrollIntoView:true});}
function intoTitle(view){
  const range=view.state.selection.main,topPos=firstVisiblePos(view.state.doc);
  if(!metadata.pageTitle||!range.empty)return false;
  const anchorPos=syntaxAfter(view.state,visiblePrefixEnd(view.state,topPos)??topPos);
  const headRect=view.coordsAtPos(range.head),topRect=view.coordsAtPos(Math.min(anchorPos,view.state.doc.length));
  if(!headRect||!topRect||headRect.top>=topRect.bottom-2)return false;
  titleBlock.focus();
  const caret=getSelection();caret.selectAllChildren(titleBlock);caret.collapseToEnd();
  return true;
}
titleBlock.addEventListener('keydown',event=>{
  if(event.isComposing||event.keyCode===229)return;
  if(event.key==='Enter'){event.preventDefault();intoText();}
  else if(event.key==='Escape'){event.preventDefault();titleBlock.textContent=metadata.pageTitle;post({type:'titleTyped',title:metadata.pageTitle,currentPath:metadata.currentPath});intoText();}
  else if(event.key==='ArrowDown'&&!event.shiftKey){
    const caret=getSelection();
    if(caret.rangeCount&&caret.isCollapsed){
      const tail=document.createRange();tail.selectNodeContents(titleBlock);tail.setStart(caret.anchorNode,caret.anchorOffset);
      if(!tail.toString().length){event.preventDefault();intoText();}
    }
  }
});
titleBlock.addEventListener('input',event=>{if(!event.isComposing)post({type:'titleTyped',title:typedTitle(),currentPath:metadata.currentPath});});
titleBlock.addEventListener('compositionend',()=>post({type:'titleTyped',title:typedTitle(),currentPath:metadata.currentPath}));
titleBlock.addEventListener('paste',event=>{
  const text=event.clipboardData?.getData('text/plain');
  if(typeof text!=='string'||!/[\r\n]/.test(text))return;
  event.preventDefault();
  document.execCommand('insertText',false,text.replace(/\s*[\r\n]+\s*/g,' '));
});
titleBlock.addEventListener('blur',()=>{if(!typedTitle()||typedTitle()===metadata.pageTitle)paintTitle();post({type:'titleEnded',currentPath:metadata.currentPath});});
const localeExtensions=()=>{
  const strings=messagesForLanguage(metadata.language);
  return [editorLanguage.of(metadata.language),placeholder(strings.placeholder),EditorView.contentAttributes.of({lang:metadata.language,'aria-label':strings.editorLabel,spellcheck:'true'})];
};
const isImageTarget = target => /\.(?:png|jpe?g|gif|webp|svg|avif|bmp|heic|tiff?)(?:#|$)/i.test(target);
const isMediaOrPDFTarget = target => isImageTarget(target) || /\.(?:pdf|mp4|mov|m4v|webm|mkv|avi|mp3|m4a|wav)(?:#|$)/i.test(target);
const escapeHTML = text => String(text).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const decode = text => { try { return decodeURIComponent(text); } catch { return text; } };
const canonical = text => text.replace(/\r\n|\r/g, '\n');
const vaultFilesEffect = StateEffect.define();
const embedCache = new Map();
let vaultIndex = { loaded: false, key: '', foldedPaths: new Set(), basenames: new Map() };
function updateVaultFiles(files) {
  if (!Array.isArray(files)) return false;
  const key = files.join('\n');
  if (vaultIndex.loaded && vaultIndex.key === key) return false;
  const foldedPaths = new Set(), basenames = new Map();
  for (const raw of files) {
    const norm = String(raw || '').normalize('NFC').toLowerCase();
    if (!norm) continue;
    foldedPaths.add(norm);
    const base = norm.split('/').pop();
    basenames.set(base, (basenames.get(base) || 0) + 1);
  }
  vaultIndex = { loaded: true, key, foldedPaths, basenames };
  invalidatePageCache();
  embedCache.clear();
  return true;
}
function normalizeVaultPath(value, baseParts) {
  const parts = value.startsWith('/') ? [] : [...baseParts];
  for (const part of value.split('/')) {
    if (!part || part === '.') continue;
    if (part === '..') { if (!parts.length) return null; parts.pop(); }
    else parts.push(part);
  }
  return parts.join('/');
}
function isBrokenInternalLink(rawTarget) {
  if (!vaultIndex.loaded) return false;
  let target = String(rawTarget || '').trim();
  if (target.startsWith('<') && target.endsWith('>')) target = target.slice(1, -1);
  target = target.split('|')[0];
  const hasHash = target.includes('#');
  target = target.split('#')[0];
  if (!hasHash && target.includes('^')) target = target.split('^')[0];
  target = decode(target.trim()).trim();
  if (!target) return false;
  if (target.startsWith('//') || /^[a-z][a-z0-9+.-]*:/i.test(target)) return false;
  const curName = (metadata.currentPath || '').split('/').pop() || '';
  const curDir = !metadata.currentPath || curName.startsWith('.') ? [] : metadata.currentPath.split('/').slice(0, -1);
  const isRooted = target.startsWith('/'), usesTraversal = target.split('/').includes('..');
  const rel = normalizeVaultPath(target, isRooted ? [] : curDir);
  if (!rel) return true;
  const paths = [rel];
  if (!isRooted && !usesTraversal) {
    const rooted = normalizeVaultPath(target, []);
    if (rooted && !paths.includes(rooted)) paths.push(rooted);
  }
  for (const p of paths) {
    for (const candidate of [p, p + '.md', p + '.markdown']) {
      if (vaultIndex.foldedPaths.has(candidate.normalize('NFC').toLowerCase())) return false;
    }
  }
  if (!target.includes('/')) {
    for (const name of [target, target + '.md', target + '.markdown']) {
      const count = vaultIndex.basenames.get(name.normalize('NFC').toLowerCase()) || 0;
      if (count === 1) return false;
      if (count > 1) return true;
    }
  }
  return true;
}
function isValidInlineTag(raw) {
  const clean = raw.replace(/^\/+|\/+$/g, '');
  if (!clean || clean.length > 80 || /^\d+$/.test(clean)) return '';
  if (/^(?:[0-9a-f]{3}|[0-9a-f]{4}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(clean)) {
    if (/\d/.test(clean) || new Set(clean.toLowerCase()).size === 1) return '';
  }
  return /\p{L}/u.test(clean) ? clean : '';
}

function rawOffset(source, pos) {
  let index = 0, count = 0;
  while (index < source.length && count < pos) {
    if (source[index] === '\r' && source[index + 1] === '\n') index++;
    index++; count++;
  }
  return index;
}
function applyRawChanges(transaction) {
  if(!rawSource.includes('\r')&&lineBreak==='\n'){
    let result='',end=0;
    transaction.changes.iterChanges((from,to,_newFrom,_newTo,inserted)=>{result+=rawSource.slice(end,from)+inserted.toString();end=to;});
    rawSource=result+rawSource.slice(end);return;
  }
  const canSnapshot=rawSource.length<=250_000&&transaction.newDoc.length<=250_000;
  const docKey=canSnapshot&&(transaction.isUserEvent('undo')||transaction.isUserEvent('redo'))?transaction.newDoc.toString():null;
  if(docKey!==null&&rawSnapshots.has(docKey)){rawSource=rawSnapshots.get(docKey);return;}
  const source=rawSource;let result='',end=0,rawPos=0,canonPos=0;
  const advanceTo=target=>{
    while(rawPos<source.length&&canonPos<target){
      if(source[rawPos]==='\r'&&source[rawPos+1]==='\n')rawPos++;
      rawPos++;canonPos++;
    }
    return rawPos;
  };
  transaction.changes.iterChanges((from,to,_newFrom,_newTo,inserted)=>{
    const start=advanceTo(from),stop=advanceTo(to);
    result+=source.slice(end,start)+inserted.toString().replace(/\n/g,lineBreak);end=stop;
  });
  rawSource=result+source.slice(end);
  if(canSnapshot){
    rawSnapshots.set(transaction.newDoc.toString(),rawSource);
    if(rawSnapshots.size>40)rawSnapshots.delete(rawSnapshots.keys().next().value);
  } else if(rawSnapshots.size)rawSnapshots.clear();
}
function resourceURL(target) {
  if (/^https?:\/\//i.test(target)) return target;
  if (/^data:image\/(?:png|jpe?g|gif|webp|avif);/i.test(target)) return target;
  if (/^[a-z][a-z\d+.-]*:/i.test(target)) return '';
  const [path, ...anchor] = target.split('#');
  const url = `acdian-resource://vault/${encodeURIComponent(decode(path))}?from=${encodeURIComponent(metadata.currentPath)}`;
  if (/\.svg$/i.test(path) && !anchor.length) return themedSVG(url);
  return `${url}${anchor.length ? '#' + anchor.join('#') : ''}`;
}
const themedSVG=url=>{const theme=currentAppearance();return `${url.replace(/&appearance=\w+/,'')}&appearance=${theme}#acdian-${theme}`;};
function themeSVGImages(root=document) {
  const images=root.tagName==='IMG'?[root]:root.querySelectorAll?.('img[src^="acdian-resource://vault/"]')??[];
  for(const image of images){
    const src=image.getAttribute('src')||'',[base,fragment]=src.split('#');
    if(!src.startsWith('acdian-resource://vault/')||!/\.svg\?/i.test(base)||(fragment&&!/^acdian-(?:light|dark)$/.test(fragment)))continue;
    const next=themedSVG(base);
    if(next!==src)image.setAttribute('src',next);
  }
}
function navigate(target) {
  if (target.startsWith('#')) { window.acdianScrollTo(target); return; }
  if (/^(?:https?:|mailto:)/i.test(target)) post({type:'external',target,from:metadata.currentPath});
  else if (!/^[a-z][a-z\d+.-]*:/i.test(target)) post({type:'navigate',target,from:metadata.currentPath});
}

const sourceEms=new Map();
let measureContext,measureFamily='';
function refreshMeasureFamily() {
  const family=getComputedStyle(document.documentElement).getPropertyValue('--editorial-font').trim()||'-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif';
  if(family!==measureFamily){measureFamily=family;sourceEms.clear();}
  return measureFamily;
}
function textEms(text) {
  const size=parseFloat(document.documentElement.style.getPropertyValue('--editor-font-size'))||16;
  const family=measureFamily||refreshMeasureFamily(),key=size+'|'+family+'|'+text;
  if(sourceEms.has(key))return sourceEms.get(key);
  measureContext??=document.createElement('canvas').getContext('2d');
  const expanded=text.replace(/ {0,3}\t/g,'    ');
  if(measureContext)measureContext.font=size+'px '+family;
  const ems=measureContext?measureContext.measureText(expanded).width/size:expanded.length*.25;
  if(sourceEms.size>2000)sourceEms.clear();
  sourceEms.set(key,ems);return ems;
}
function orderedEms(state,tree,pos,cache) {
  let list=null;
  for(let node=tree.resolveInner(pos,1);node;node=node.parent)if(node.name==='OrderedList'){list=node;break;}
  if(!list)return null;
  if(cache?.has(list.from))return cache.get(list.from);
  let widest=1.25;
  for(let item=list.firstChild;item;item=item.nextSibling){
    if(item.name!=='ListItem')continue;
    const line=state.doc.lineAt(item.from),number=/^\s*(\d+)[.)]/.exec(line.text);
    if(number)widest=Math.max(widest,textEms(number[1]+'.')+.35);
  }
  cache?.set(list.from,widest);
  return widest;
}
function listMarkerEms(text,state,tree,pos,cache) {
  const task=/^[-+*]\s+\[[ xX]\]/.exec(text),ordered=/^(\d+)[.)]\s/.exec(text);
  return task?1.55:ordered?(state&&orderedEms(state,tree,pos,cache))||Math.max(1.25,textEms(ordered[1]+'.')+.35):1.25;
}
function listNesting(state,tree,pos,cache) {
  let ems=0;
  for(let node=tree.resolveInner(pos,1);node;node=node.parent){
    if(node.name!=='ListItem'||node.from>=pos)continue;
    const line=state.doc.lineAt(node.from);if(line.from===state.doc.lineAt(pos).from)continue;
    ems+=listMarkerEms(line.text.slice(node.from-line.from),state,tree,node.from,cache);
  }
  return ems;
}
function listLineStyle(hang,marker) {
  return `--cm-list-hang:${hang.toFixed(3)}em`+(marker?`;--cm-list-marker:${marker.toFixed(3)}em`:'');
}

class BulletWidget extends WidgetType {
  constructor(label,level=1) { super(); this.label = label; this.level = level; }
  eq(other) { return this.label === other.label && this.level === other.level; }
  toDOM() { const span = document.createElement('span'); const dot = this.label==='•'; span.className = dot ? 'cm-list-bullet cm-list-dot cm-list-dot-'+this.level : 'cm-list-bullet cm-list-number'; span.textContent = dot ? '\u200b' : this.label; span.setAttribute('aria-hidden','true'); return span; }
}
class TaskWidget extends WidgetType {
  constructor(checked, language) { super(); Object.assign(this,{checked,language}); }
  eq(other) { return this.checked === other.checked && this.language===other.language; }
  toDOM(view) {
    const span = document.createElement('span'); span.className = 'cm-task-widget';
    let lastPos = null;
    const checkbox = document.createElement('input'); checkbox.type = 'checkbox'; checkbox.checked = this.checked; checkbox.disabled = !metadata.editable; checkbox.setAttribute('aria-label',uiText(view.state,'completeTask'));
    checkbox.addEventListener('mousedown', event => event.stopPropagation());
    checkbox.addEventListener('change', () => {
      if (!metadata.editable) return;
      if (span.isConnected) lastPos = view.posAtDOM(span);
      if (lastPos === null) return;
      const line = view.state.doc.lineAt(Math.min(lastPos,view.state.doc.length));
      const match = /^(?: {0,3}(?:>[ \t]*)+)?\s*[-+*]\s+\[([ xX])\]/.exec(line.text);
      if (match) { const pos = line.from + match[0].lastIndexOf('[') + 1; view.dispatch({changes:{from:pos,to:pos+1,insert:checkbox.checked?'x':' '},effects:taskToggleEffects(view.state,line,checkbox.checked),userEvent:'input'}); }
    });
    span.append(checkbox); return span;
  }
  ignoreEvent() { return true; }
}

const yamlLine=/^(?:[A-Za-z0-9_\u4e00-\u9fff.-]+[ \t]*:.*|[ \t]+[-A-Za-z0-9_\u4e00-\u9fff"'\[{].*|[ \t]*#.*)$/;
const yamlKey=/^[A-Za-z0-9_\u4e00-\u9fff.-]+[ \t]*:(?:[ \t]|$)/;
function frontMatterInfo(doc){
  if(!doc||doc.lines<3)return null;
  if(!/^\uFEFF?---[ \t]*$/.test(doc.line(1).text))return null;
  let last=0;
  for(let n=2;n<=Math.min(doc.lines,120);n++){
    if(/^(?:---|\.\.\.)[ \t]*$/.test(doc.line(n).text)){last=n;break;}
  }
  if(last<3)return null;
  const bodyLines=[];
  for(let n=2;n<last;n++)bodyLines.push(doc.line(n).text);
  if(!bodyLines.length||!bodyLines.some(l=>yamlKey.test(l))||!bodyLines.every(l=>yamlLine.test(l)))return null;
  const onlyDate=last<doc.lines&&bodyLines.every(l=>!l.trim()||/^\s*date\s*:/i.test(l));
  let startLine=onlyDate?last+1:2;
  if(onlyDate&&startLine<doc.lines&&!doc.line(startLine).text.trim())startLine++;
  const bodyPos=startLine<=doc.lines?doc.line(startLine).from:doc.length;
  return {last,onlyDate,end:doc.line(last).to,bodyPos};
}
function firstVisiblePos(doc){
  const fm=frontMatterInfo(doc);
  return fm?fm.bodyPos:0;
}
const frontMatterExt={defineNodes:[{name:'FrontMatter',block:true}],parseBlock:[{name:'FrontMatter',before:'HorizontalRule',parse(cx,line){
  if(cx.lineStart!==0||!/^\uFEFF?---[ \t]*$/.test(line.text))return false;
  const tail=cx.input.read(0,Math.min(cx.input.length,20000));
  const m=/^\uFEFF?---[ \t]*\n([\s\S]*?)\n(?:---|\.\.\.)[ \t]*(?:\n|$)/.exec(tail);
  if(!m)return false;
  const lines=m[1].split('\n');
  if(!lines.length||!lines.some(l=>yamlKey.test(l))||!lines.every(l=>yamlLine.test(l)))return false;
  const targetEnd=m[0].endsWith('\n')?m[0].length-1:m[0].length;
  while(cx.lineStart+line.text.length<targetEnd&&cx.nextLine()){}
  const end=cx.lineStart+line.text.length;
  cx.nextLine();cx.addElement(cx.elt('FrontMatter',0,end));return true;
}}]};
const cjkEmphasis={parseInline:[{name:'Emphasis',parse(cx,next,start){
  if(next!==95&&next!==42)return -1;
  let end=start+1;
  while(cx.char(end)===next)end++;
  if(next===95&&end-start>=3)return end;
  const before=[...cx.slice(Math.max(cx.offset,start-2),start)].pop()||'',after=[...cx.slice(end,end+2)][0]||'';
  const {open,close}=globalThis.acdianEmphasis.flags(before,after,String.fromCharCode(next));
  return cx.addDelimiter(next===95?InlineContext.emphasisUnderscore:InlineContext.emphasisAsterisk,start,end,open,close);
}}]};
let markdownEngine=null;
const markdownHTML=text=>(markdownEngine??=new marked.Marked({gfm:true,tokenizer:globalThis.acdianEmphasis.markedTokenizer(marked)})).parse(text);

function fragment(source,state,kind='') {
  const html=kind==='html';
  const holder = document.createElement('div'); holder.className = 'markdown-body cm-rendered-content';
  let prepared = source.replace(/!\[\[([^\]\n]+)\]\]/g, (_,value) => {
    const {target,width,caption} = parseEmbed(value),alias = caption;
    if (/\.pdf(?:#|$)/i.test(target)) return `<a data-live-target="${escapeHTML(target)}">PDF · ${escapeHTML(alias || target.split('/').pop())} ↗</a>`;
    if (isImageTarget(target)) return `<img data-live-resource="${escapeHTML(target)}" alt="${escapeHTML(caption)}"${width?` width="${width}"`:''}>`;
    return `<a data-live-target="${escapeHTML(target)}">${escapeHTML(alias||target)}</a>`;
  }).replace(/\[\[([^\]\n]+)\]\]/g, (_,value) => {
    const [target,alias] = value.split('|'); return `<a data-live-target="${escapeHTML(target)}">${escapeHTML(alias||target)}</a>`;
  });
  if(html) prepared = prepared
    .replace(/(?<!\\)\$\$([\s\S]+?)\$\$|(?<![\\$\d])\$(?![\s$])([^$\n]+?)(?<![\s\\])\$(?![$\d])/g,(_,display,inline)=>`<span data-tex="${escapeHTML(display??inline)}"${display===undefined?'':' data-display="1"'}></span>`)
    .replace(/(<\/summary>)[ \t]*\n?/gi,'$1\n\n').replace(/\n?[ \t]*(<\/details>)/gi,'\n\n$1');
  holder.innerHTML = DOMPurify.sanitize(markdownHTML(prepared), {USE_PROFILES:{html:true},FORBID_TAGS:['script','style','iframe','object','embed','form','input'],FORBID_ATTR:html?['srcset']:['style','srcset'],ALLOW_DATA_ATTR:true});
  if(html) {
    holder.querySelectorAll('[style]').forEach(element => { const style=safeBlockStyle(element.getAttribute('style')); if(style)element.setAttribute('style',style); else element.removeAttribute('style'); });
    holder.querySelectorAll('[data-tex]').forEach(element => { try { katex.render(element.dataset.tex,element,{displayMode:!!element.dataset.display,throwOnError:false,trust:false}); } catch { element.textContent=element.dataset.tex; } });
  }
  holder.querySelectorAll('img').forEach(image => {
    const target = image.dataset.liveResource || image.getAttribute('src') || '';
    if(/\.pdf(?:#|$)/i.test(target)){const link=document.createElement('a');link.dataset.liveTarget=target;link.textContent='PDF · '+(image.alt||target.split('/').pop())+' ↗';image.replaceWith(link);return;}
    const url = resourceURL(target); image.removeAttribute('src');
    const sized=/^(.*?)\|?(\d+)(?:x\d+)?$/.exec(image.alt);
    if(sized&&!image.getAttribute('width')){image.alt=sized[1];image.width=Math.min(3000,Number(sized[2]));}
    if(!image.dataset.liveResource)image.dataset.liveResource=target;
    if (url) {
      image.src = url; image.loading = 'lazy';
      if (kind==='image') frameImage(image,state);
    }
    else image.replaceWith(document.createTextNode(image.alt));
  });
  holder.querySelectorAll('a').forEach(link => { const target = link.dataset.liveTarget || link.getAttribute('href'); link.href='#'; link.title=uiText(state,'openLinkShort'); link.addEventListener('click',event=>{event.preventDefault(); navigate(target||'');}); });
  const quote = holder.querySelector('blockquote');
  if (quote && /^>\s*\[!/.test(source)) {
    quote.className='callout';
    const first = quote.querySelector('p');
    if(first) first.innerHTML = first.innerHTML.replace(/^\[!([^\]]+)\][+-]?(?:[ \t]*([^\n]*))?/,(_,kind,title)=>`<strong class="callout-title">✦ ${title||escapeHTML(kind)}</strong>`);
  }
  applyCjkSpacingDOM(holder);
  return holder;
}
function spacedBlock(holder) { const wrap=document.createElement('div'); wrap.className='cm-live-block-wrap'; wrap.append(holder); return wrap; }
class BlockWidget extends WidgetType {
  constructor(source,from,kind,language,selected=false) { super(); Object.assign(this,{source,from,kind,language,selected}); }
  eq(other) { return this.source===other.source && this.kind===other.kind && this.language===other.language && this.selected===other.selected; }
  toDOM(view) {
    const holder=document.createElement('div'); holder.className='cm-live-block cm-block-'+this.kind+(this.selected?' cm-block-selected':'');
    if(this.kind==='math') {
      for(const tex of this.source.trim().replace(/^\$\$\s*|\s*\$\$$/g,'').split(/\s*\$\$\s*\$\$\s*/)) {
        const math=document.createElement('div'); try { katex.render(tex,math,{displayMode:true,throwOnError:false,trust:false}); } catch {math.textContent=tex;} holder.append(math);
      }
    }
    else holder.append(fragment(this.source,view.state,this.kind));
    holder.dataset.source=this.source;
    if(this.kind!=='image') {
      holder.title=uiText(view.state,'doubleClickEdit');
      holder.addEventListener('dblclick',event=>{ if(!metadata.editable)return; event.preventDefault(); view.dispatch({selection:{anchor:view.posAtDOM(holder)+1}}); view.focus(); });
    }
    holder.addEventListener('mousedown',event=>{
      if(event.metaKey||event.ctrlKey||!metadata.editable||event.target.closest?.('a,details')) return;
      const from=view.posAtDOM(holder);
      event.preventDefault(); view.dispatch({selection:{anchor:from,head:Math.min(from+(holder.dataset.source||this.source).length,view.state.doc.length)}}); view.focus();
    }); return spacedBlock(holder);
  }
  updateDOM(dom) {
    const holder=dom.querySelector?.('.cm-live-block');
    if(!holder||!holder.classList.contains('cm-block-'+this.kind))return false;
    const old=holder.dataset.source??'';
    if(old!==this.source&&(this.kind!=='image'||imageWidthless(old)!==imageWidthless(this.source)))return false;
    holder.classList.toggle('cm-block-selected',this.selected);
    if(old!==this.source) {
      const image=holder.querySelector('img'),width=/\|(\d+)(?:x\d+)?(?=\||\]\]|\]\()/.exec(this.source)?.[1];
      if(image){image.style.width='';if(width)image.width=Number(width);else image.removeAttribute('width');}
      holder.dataset.source=this.source;
    }
    return true;
  }
  ignoreEvent() { return true; }
}

function formatEmbedLabel(navTarget) {
  const hashIdx=navTarget.indexOf('#');
  if(hashIdx>=0) {
    const page=navTarget.slice(0,hashIdx).split('/').pop().replace(/\.(?:md|markdown)$/i,'');
    const frag=navTarget.slice(hashIdx+1);
    return page?`${page} › ${frag}`:frag;
  }
  const caretIdx=navTarget.indexOf('^');
  if(caretIdx>0) {
    const page=navTarget.slice(0,caretIdx).split('/').pop().replace(/\.(?:md|markdown)$/i,'');
    return `${page} › ${navTarget.slice(caretIdx)}`;
  }
  return navTarget.split('/').pop().replace(/\.(?:md|markdown)$/i,'')||navTarget;
}
class NoteEmbedWidget extends WidgetType {
  constructor(rawInner,source,language,selected=false) {
    super();
    const parts=rawInner.split('|');
    this.rawInner=rawInner;this.source=source;this.language=language;this.selected=selected;
    this.navTarget=parts[0].trim();
    this.alias=parts.slice(1).join('|').trim();
  }
  eq(other) { return other instanceof NoteEmbedWidget&&this.source===other.source&&this.language===other.language&&this.selected===other.selected; }
  toDOM(view) {
    const holder=document.createElement('div');
    holder.className='cm-live-block cm-note-embed'+(this.selected?' cm-block-selected':'');
    holder.dataset.source=this.source;
    holder.dataset.target=this.navTarget;
    holder.dataset.alias=this.alias;
    holder.dataset.path=metadata.currentPath;
    holder.dataset.language=this.language;
    holder.title=uiText(view.state,'doubleClickEdit');
    const head=document.createElement('div');head.className='cm-note-embed-head';
    const titleEl=document.createElement('span');titleEl.className='cm-note-embed-title';
    titleEl.textContent=this.alias||formatEmbedLabel(this.navTarget);
    const openBtn=document.createElement('button');openBtn.type='button';openBtn.className='cm-note-embed-open';
    openBtn.textContent='↗';openBtn.title=uiText(view.state,'openPage');openBtn.setAttribute('aria-label',uiText(view.state,'openPage'));
    openBtn.addEventListener('mousedown',e=>e.stopPropagation());
    openBtn.addEventListener('click',e=>{e.preventDefault();e.stopPropagation();navigate(this.navTarget);});
    head.append(titleEl,openBtn);
    const body=document.createElement('div');body.className='cm-note-embed-body';
    holder.append(head,body);
    const cacheKey=metadata.currentPath+'|'+this.navTarget;
    const renderPayload=res=>{
      body.replaceChildren();
      if(!res||res.found===false) {
        holder.classList.add('cm-note-embed-broken');
        const btn=document.createElement('button');btn.type='button';btn.className='cm-note-embed-missing';
        btn.textContent=uiText(view.state,'noteMissing');
        btn.addEventListener('mousedown',e=>e.stopPropagation());
        btn.addEventListener('click',e=>{e.preventDefault();e.stopPropagation();navigate(this.navTarget);});
        body.append(btn);
        return;
      }
      holder.classList.remove('cm-note-embed-broken');
      if(!this.alias&&res.title)titleEl.textContent=res.fragment?`${res.title} › ${res.fragment}`:res.title;
      const md=String(res.markdown||'').trim();
      if(!md) {
        const empty=document.createElement('div');empty.className='cm-note-embed-empty';
        empty.textContent='—';
        body.append(empty);
      } else {
        body.append(fragment(md,view.state,'html'));
      }
    };
    if(embedCache.has(cacheKey))renderPayload(embedCache.get(cacheKey));
    else ask(post,{type:'readEmbed',target:this.navTarget,from:metadata.currentPath},3000).then(res=>{
      if(!res)return;
      if(embedCache.size>120)embedCache.delete(embedCache.keys().next().value);
      embedCache.set(cacheKey,res);
      if(holder.isConnected){renderPayload(res);view.requestMeasure();}
    });
    holder.addEventListener('dblclick',e=>{
      if(!metadata.editable||e.target.closest?.('a,button'))return;
      e.preventDefault();
      const pos=view.posAtDOM(holder);
      view.dispatch({selection:{anchor:Math.min(pos+3,view.state.doc.length)}});view.focus();
    });
    holder.addEventListener('mousedown',e=>{
      if(e.metaKey||e.ctrlKey||!metadata.editable||e.target.closest?.('a,button,details'))return;
      const from=view.posAtDOM(holder);
      e.preventDefault();view.dispatch({selection:{anchor:from,head:Math.min(from+(holder.dataset.source||this.source).length,view.state.doc.length)}});view.focus();
    });
    return spacedBlock(holder);
  }
  updateDOM(dom) {
    const holder=dom.querySelector?.('.cm-note-embed');
    if(!holder||holder.dataset.target!==this.navTarget||holder.dataset.alias!==this.alias||holder.dataset.path!==metadata.currentPath||holder.dataset.language!==this.language)return false;
    holder.classList.toggle('cm-block-selected',this.selected);
    holder.dataset.source=this.source;
    return true;
  }
  ignoreEvent() { return true; }
}

const columnsHeader=/^ {0,3}>\s*\[!columns?(?:\|([^\]]*))?\][ \t]*(.*)$/i;
function parseColumnsBlock(doc,startLine,endLine) {
  const firstMatch=columnsHeader.exec(doc.line(startLine).text);
  const cols=[{lines:[],offsetLine:Math.min(endLine-startLine,1)}];
  if(firstMatch&&firstMatch[2].trim()){cols[0].lines.push(firstMatch[2]);cols[0].offsetLine=0;}
  for(let row=startLine+1;row<=endLine;row++) {
    const content=doc.line(row).text.replace(/^ {0,3}>[ \t]?/,'');
    if(/^---[ \t]*$/.test(content)) {
      cols.push({lines:[],offsetLine:Math.min(endLine-startLine,row+1-startLine)});
    } else {
      const cur=cols[cols.length-1];
      if(!cur.lines.length)cur.offsetLine=row-startLine;
      cur.lines.push(content);
    }
  }
  if(cols.length<2)cols.push({lines:[],offsetLine:endLine-startLine});
  return cols.map(c=>({markdown:c.lines.join('\n').trim(),offsetLine:c.offsetLine}));
}
class ColumnsWidget extends WidgetType {
  constructor(source,columns,language,selected=false) {
    super();Object.assign(this,{source,columns,language,selected});
  }
  eq(other) { return other instanceof ColumnsWidget&&this.source===other.source&&this.language===other.language&&this.selected===other.selected; }
  toDOM(view) {
    const holder=document.createElement('div');
    holder.className='cm-live-block cm-block-columns'+(this.selected?' cm-block-selected':'');
    holder.dataset.source=this.source;
    const grid=document.createElement('div');grid.className='cm-columns-grid';
    grid.style.setProperty('--col-count',String(Math.max(2,Math.min(4,this.columns.length))));
    for(const [idx,col] of this.columns.entries()) {
      const cell=document.createElement('div');cell.className='cm-column-cell';cell.dataset.columnIndex=String(idx);
      if(col.markdown)cell.append(fragment(col.markdown,view.state,'html'));
      else {
        const ph=document.createElement('div');ph.className='cm-column-placeholder';
        ph.textContent=uiText(view.state,'placeholder');
        cell.append(ph);
      }
      cell.addEventListener('mousedown',e=>{
        if(!metadata.editable||e.target.closest?.('a,button,details,summary,input'))return;
        e.preventDefault();e.stopPropagation();
        const pos=view.posAtDOM(holder),baseLine=view.state.doc.lineAt(pos).number;
        const targetLine=view.state.doc.line(Math.min(view.state.doc.lines,baseLine+col.offsetLine));
        view.dispatch({selection:EditorSelection.cursor(targetLine.to),scrollIntoView:true});
        view.focus();
      });
      grid.append(cell);
    }
    holder.append(grid);
    return spacedBlock(holder);
  }
  ignoreEvent() { return true; }
}

const interactiveFrameURL='acdian-resource://interactive/frame.html';
const currentAppearance=()=>document.documentElement.classList.contains('light')?'light':'dark';
function interactiveInfo(state,node) {
  const info=node.node.getChild('CodeInfo');
  if(!info)return null;
  const words=state.doc.sliceString(info.from,info.to).trim().split(/\s+/);
  if(words[0]!=='acdian-interactive')return null;
  const height=/^height=(\d+)$/.exec(words.find(word=>/^height=/.test(word))||'');
  return {height:height?Math.max(60,Math.min(1600,Number(height[1]))):0};
}
const interactiveHeights=new Map(),frameCode=new WeakMap(),interactiveObservers=new WeakMap(),mountedInteractive=new Set(),interactiveVisibility=new WeakMap();
const MAX_MOUNTED_INTERACTIVE=6;
function trimMountedInteractive() {
  if(mountedInteractive.size<=MAX_MOUNTED_INTERACTIVE)return;
  for(const frame of mountedInteractive) {
    if(mountedInteractive.size<=MAX_MOUNTED_INTERACTIVE)break;
    if(interactiveVisibility.get(frame))continue;
    mountedInteractive.delete(frame);
    delete frame.dataset.mounted;
    frame.src='about:blank';
  }
}
function interactiveObserverFor(view) {
  if(typeof IntersectionObserver!=='function')return null;
  const root=view.scrollDOM;
  if(interactiveObservers.has(root))return interactiveObservers.get(root);
  const observer=new IntersectionObserver(entries=>{
    for(const entry of entries) {
      const frame=entry.target.querySelector?.('iframe.cm-interactive-frame');
      if(!frame)continue;
      interactiveVisibility.set(frame,entry.isIntersecting);
      if(entry.isIntersecting) {
        if(!frame.dataset.mounted) {
          frame.dataset.mounted='1';
          mountedInteractive.delete(frame);
          mountedInteractive.add(frame);
          frame.src=interactiveFrameURL;
          trimMountedInteractive();
        } else {
          mountedInteractive.delete(frame);
          mountedInteractive.add(frame);
          frame.contentWindow?.postMessage({type:'acdian-interactive:pause',paused:false},'*');
        }
      } else if(frame.dataset.mounted) {
        frame.contentWindow?.postMessage({type:'acdian-interactive:pause',paused:true},'*');
      }
    }
  },{root,rootMargin:'240px 0px'});
  interactiveObservers.set(root,observer);
  return observer;
}
class InteractiveWidget extends WidgetType {
  constructor(code,height,language,selected=false) { super(); Object.assign(this,{code,height,language,selected}); }
  eq(other) { return this.code===other.code&&this.height===other.height&&this.language===other.language&&this.selected===other.selected; }
  get estimatedHeight() { return (this.height||interactiveHeights.get(this.code)||280)+36+16; }
  toDOM(view) {
    const holder=document.createElement('div');holder.className='cm-live-block cm-block-interactive'+(this.selected?' cm-block-selected':'');
    const bar=document.createElement('div');bar.className='cm-interactive-bar';
    const label=document.createElement('span');label.className='cm-interactive-label';label.textContent='✦ '+uiText(view.state,'interactive');
    const button=(text,action,cls)=>{const element=document.createElement('button');element.type='button';if(cls)element.className=cls;element.textContent=text;element.addEventListener('mousedown',event=>event.preventDefault());element.addEventListener('click',event=>{event.preventDefault();action();});return element;};
    const frame=document.createElement('iframe');frame.className='cm-interactive-frame';
    frame.setAttribute('sandbox','allow-scripts');frame.setAttribute('referrerpolicy','no-referrer');frame.title=uiText(view.state,'interactive');
    if(this.height){frame.dataset.fixedHeight='true';frame.style.height=this.height+'px';}
    else frame.style.height=(interactiveHeights.get(this.code)||280)+'px';
    frameCode.set(frame,this.code);
    frame.addEventListener('load',()=>{
      if(!frame.dataset.mounted||frame.src==='about:blank')return;
      frame.contentWindow?.postMessage({type:'acdian-interactive:run',source:this.code,theme:currentAppearance(),language:metadata.language},'*');
      if(interactiveVisibility.get(frame)===false)frame.contentWindow?.postMessage({type:'acdian-interactive:pause',paused:true},'*');
    });
    const rerun=button(uiText(view.state,'rerun'),()=>{frame.dataset.mounted='1';mountedInteractive.delete(frame);mountedInteractive.add(frame);frame.src='about:blank';requestAnimationFrame(()=>{frame.src=interactiveFrameURL;trimMountedInteractive();});});
    bar.append(label,rerun);
    if(metadata.editable) {
      const del=button(uiText(view.state,'deleteImage'),()=>{
        const pos=view.posAtDOM(holder);
        const block=findAtomicBlock(view.state,pos,pos);
        if(!block)return;
        const nextEnd=block.to<view.state.doc.length&&view.state.doc.sliceString(block.to,block.to+1)==='\n'?block.to+1:block.to;
        view.dispatch({changes:{from:block.from,to:nextEnd},selection:EditorSelection.cursor(Math.min(block.from,view.state.doc.length-(nextEnd-block.from))),userEvent:'delete'});
        view.focus();
      },'cm-interactive-delete');
      bar.append(del);
    }
    holder.append(bar,frame);
    const wrapped=spacedBlock(holder);
    const observer=interactiveObserverFor(view);
    if(observer) {
      wrapped._interactiveObserver=observer;
      observer.observe(wrapped);
    } else {
      frame.dataset.mounted='1';
      mountedInteractive.add(frame);
      frame.src=interactiveFrameURL;
    }
    return wrapped;
  }
  destroy(dom) {
    dom._interactiveObserver?.unobserve(dom);
    const frame=dom.querySelector?.('iframe.cm-interactive-frame');
    if(frame) {
      mountedInteractive.delete(frame);
      interactiveVisibility.delete(frame);
      delete frame.dataset.mounted;
      frame.src='about:blank';
    }
  }
  ignoreEvent() { return true; }
}
const interactiveFrames=()=>document.querySelectorAll('iframe.cm-interactive-frame');
window.addEventListener('message',event=>{
  if(event.data?.type!=='acdian-interactive:size')return;
  for(const frame of interactiveFrames()) {
    if(frame.contentWindow!==event.source||frame.dataset.fixedHeight)continue;
    const height=Math.max(60,Math.min(1600,Math.ceil(Number(event.data.height)||0)));
    if(frameCode.has(frame)){if(interactiveHeights.size>200)interactiveHeights.delete(interactiveHeights.keys().next().value);interactiveHeights.set(frameCode.get(frame),height);}
    if(Math.abs(height-frame.offsetHeight)>1){frame.style.height=height+'px';window.acdianEditor?.requestMeasure();}
  }
});
let lastAppearance=currentAppearance();
new MutationObserver(()=>{if(!document?.documentElement)return;const theme=currentAppearance();if(theme===lastAppearance)return;lastAppearance=theme;themeSVGImages();for(const frame of interactiveFrames())frame.contentWindow?.postMessage({type:'acdian-interactive:theme',theme},'*');}).observe(document.documentElement,{attributes:true,attributeFilter:['class']});

function htmlBlockEnd(doc,n) {
  const text=doc.line(n).text;
  if(/^\s*<img\b[^<>]*>\s*$/i.test(text))return n;
  const name=/^\s*<(details|table|div|center|figure|aside|section|dl)\b/i.exec(text)?.[1];
  if(!name)return 0;
  const tag=new RegExp('<(/?)'+name+'\\b[^<>]*>','gi');
  let depth=0;
  const limit=Math.min(doc.lines,n+400);
  for(let end=n;end<=limit;end++) {
    for(const match of doc.line(end).text.matchAll(tag))depth+=match[1]?-1:1;
    if(depth<=0)return end;
  }
  return 0;
}
const calloutGroups={toggle:['toggle'],idea:['idea'],info:['info','todo','abstract','summary','tldr'],tip:['tip','hint','important','success','check','done'],warning:['warning','caution','attention'],danger:['danger','error','bug','failure','fail','missing'],question:['question','help','faq'],quote:['quote','cite','example']};
const calloutGroup=kind=>Object.keys(calloutGroups).find(group=>calloutGroups[group].includes(kind.toLowerCase()))||'note';
function mathBlockEnd(doc,n) {
  const marks=text=>[...text.matchAll(/(?<!\\)\$\$/g)].map(match=>match.index);
  const first=doc.line(n).text,at=marks(first);
  for(let i=1;i+1<at.length;i+=2)if(first.slice(at[i]+2,at[i+1]).trim())return 0;
  if(at.length%2===0)return first.slice(at[at.length-1]+2).trim()||!first.slice(at[0]+2,at[1]).trim()?0:n;
  for(let end=n+1;end<=doc.lines;end++) {
    const text=doc.line(end).text,close=marks(text);
    if(!text.trim())return 0;
    if(close.length)return close.length===1&&!text.slice(close[0]+2).trim()?end:0;
  }
  return 0;
}
class FootnoteWidget extends WidgetType {
  constructor(label) { super(); this.label=label; }
  eq(other) { return this.label===other.label; }
  toDOM(view) {
    const mark=document.createElement('sup'); mark.className='cm-footnote-mark'; mark.textContent=this.label;
    mark.addEventListener('mousedown',event=>{
      event.preventDefault();
      const key='[^'+this.label+']:';
      for(let n=1;n<=view.state.doc.lines;n++){const line=view.state.doc.line(n);if(line.text.startsWith(key)){view.dispatch({selection:{anchor:line.to},scrollIntoView:true});view.focus();return;}}
    });
    return mark;
  }
  ignoreEvent() { return true; }
}
class InlineMathWidget extends WidgetType {
  constructor(tex,length) { super(); this.tex=tex; this.length=length; }
  eq(other) { return other.tex===this.tex&&other.length===this.length; }
  toDOM(view) {
    const span=document.createElement('span'); span.className='cm-inline-math';
    try { katex.render(this.tex,span,{throwOnError:false,trust:false}); } catch { span.textContent='$'+this.tex+'$'; }
    span.addEventListener('mousedown',event=>{
      if(event.detail>=2)return;
      event.preventDefault();
      if(!metadata.editable)return;
      const from=view.posAtDOM(span),target=Math.min(from+this.length,view.state.doc.length);
      view.dispatch({selection:EditorSelection.cursor(target)});
      view.focus();
    });
    span.addEventListener('dblclick',event=>{
      if(!metadata.editable)return;
      event.preventDefault();
      const from=view.posAtDOM(span),to=Math.min(from+this.length,view.state.doc.length);
      const target=Math.min(from+1,Math.max(from,to-1));
      view.dispatch({selection:EditorSelection.cursor(target)});
      view.focus();
    });
    return span;
  }
  ignoreEvent() { return true; }
}
class DividerWidget extends WidgetType {
  constructor(language) { super(); this.language=language; }
  eq(other) { return this.language===other.language; }
  toDOM(view) {
    const holder=document.createElement('span');holder.className='cm-live-divider';holder.setAttribute('role','separator');holder.setAttribute('aria-label',uiText(view.state,'divider'));
    holder.append(document.createElement('hr'));
    holder.addEventListener('mousedown',event=>{
      if(!metadata.editable)return;
      event.preventDefault();
      const line=view.state.doc.lineAt(Math.min(view.posAtDOM(holder),view.state.doc.length));
      view.dispatch({selection:EditorSelection.cursor(line.to)});view.focus();
    });
    return holder;
  }
  ignoreEvent() { return true; }
}

function blankDocument(doc) { for(const iter=doc.iter();!iter.next().done;)if(iter.value.trim())return false; return true; }

const WINDOW_LINES=300, WINDOW_SLACK=100, CARET_LINES=60;
const setWindow=StateEffect.define();
const windowField=StateField.define({
  create:state=>({from:0,to:state.doc.line(Math.min(state.doc.lines,2*WINDOW_LINES)).to}),
  update(value,tr) {
    for(const effect of tr.effects)if(effect.is(setWindow))return effect.value;
    return tr.docChanged?{from:tr.changes.mapPos(value.from,-1),to:tr.changes.mapPos(value.to,1)}:value;
  }
});
function decorationRanges(state) {
  const doc=state.doc,tree=syntaxTree(state),ranges=[];
  const around=pos=>{const n=doc.lineAt(pos).number;return [doc.line(Math.max(1,n-CARET_LINES)).from,doc.line(Math.min(doc.lines,n+CARET_LINES)).to];};
  const window=state.field(windowField,false);
  ranges.push(window?[Math.min(window.from,doc.length),Math.min(window.to,doc.length)]:[0,doc.length]);
  for(const range of state.selection.ranges){ranges.push(around(range.head));if(range.anchor!==range.head)ranges.push(around(range.anchor));}
  const topLevel=(pos,side)=>{let node=tree.resolve(pos,side);while(node.parent&&node.parent.parent)node=node.parent;return node.parent?node:null;};
  for(const range of ranges){const first=topLevel(range[0],1),last=topLevel(range[1],-1);if(first)range[0]=Math.min(range[0],doc.lineAt(first.from).from);if(last)range[1]=Math.max(range[1],doc.lineAt(last.to).to);}
  ranges.sort((a,b)=>a[0]-b[0]);
  const merged=[];
  for(const range of ranges){const top=merged.at(-1);if(top&&range[0]<=top[1]+1)top[1]=Math.max(top[1],range[1]);else merged.push([...range]);}
  return merged;
}
const windowTracker=ViewPlugin.fromClass(class {
  constructor(view){this.view=view;this.queued=false;this.schedule();}
  update(update){if(update.viewportChanged||update.docChanged)this.schedule();}
  schedule() {
    if(this.queued)return;this.queued=true;
    queueMicrotask(()=>{
      this.queued=false;const view=this.view,doc=view.state.doc,current=view.state.field(windowField,false);
      if(!current||!view.dom.isConnected)return;
      const first=doc.lineAt(Math.min(view.viewport.from,doc.length)).number,last=doc.lineAt(Math.min(view.viewport.to,doc.length)).number;
      if(current.from<=doc.line(Math.max(1,first-WINDOW_SLACK)).from&&current.to>=doc.line(Math.min(doc.lines,last+WINDOW_SLACK)).to)return;
      view.dispatch({effects:setWindow.of({from:doc.line(Math.max(1,first-WINDOW_LINES)).from,to:doc.line(Math.min(doc.lines,last+WINDOW_LINES)).to})});
    });
  }
});
const inRanges=(ranges,from,to=from)=>ranges.some(([a,b])=>from<=b&&to>=a);

const inputBlankField=StateField.define({
  create:state=>blankDocument(state.doc)?state.doc.lineAt(state.selection.main.head).from:null,
  update(value,tr) {
    const range=tr.state.selection.main,line=tr.state.doc.lineAt(range.head);
    if(!range.empty||line.text.trim())return null;
    if(tr.docChanged||blankDocument(tr.state.doc))return line.from;
    const mapped=value===null?null:tr.changes.mapPos(value,1);
    return mapped===line.from?mapped:null;
  }
});
function editableBlank(state,line) {
  const selection=state.selection.main;
  return state.field(inputBlankField)===line.from||line.number===state.doc.lines&&selection.empty&&selection.head>=line.from;
}
const voidLine=line=>line.text===''||line.text==='\r';
function blankRun(doc,line) {
  let first=line.number,last=line.number;
  while(first>1&&voidLine(doc.line(first-1)))first--;
  while(last<doc.lines&&voidLine(doc.line(last+1)))last++;
  return {first,last,hidden:first===1?1:last};
}
function keptBlank(state,line) {
  if(!voidLine(line))return false;
  return line.number!==blankRun(state.doc,line).hidden;
}
function needsSeparatorAbove(state,number,typed='') {
  if(number<=1)return false;
  const above=state.doc.line(number-1);
  if(above.text.trim()&&/^ {0,3}[-=]/.test(typed)&&!/^\s*(?:#|>|\||```|~~~)/.test(above.text)&&!literalCodeLine(state,above))return true;
  if(above.text.trim())return /^\s*(?:[-+*]\s|\d+[.)]\s|>|\|)/.test(above.text)&&!literalCodeLine(state,above);
  let n=number-1;while(n>=1&&!state.doc.line(n).text.trim())n--;
  return n>=1&&!literalCodeLine(state,state.doc.line(n));
}
function typedIntoBlank(tr) {
  if(!tr.docChanged||tr.startState.selection.ranges.length!==1)return null;
  let found=null,count=0,typed='';
  tr.changes.iterChanges((fromA,toA,_fromB,_toB,inserted)=>{count++;if(fromA===toA&&inserted.length&&inserted.line(1).text.trim()){found=fromA;typed=inserted.line(1).text;}});
  if(count!==1||found===null)return null;
  const line=tr.startState.doc.lineAt(found);
  if(line.text.trim()||literalCodeLine(tr.startState,line)||!needsSeparatorAbove(tr.startState,line.number,typed))return null;
  if(/^\s*\|/.test(tr.newDoc.lineAt(tr.changes.mapPos(line.from,1)).text)&&/^\s*\|/.test(tr.startState.doc.line(line.number-1).text))return null;
  return tr.changes.mapPos(line.from,-1);
}
function separatorChanges(doc,pos) {
  const line=doc.lineAt(pos),newline=line.text.includes('\r')?'\r\n':'\n',changes=[{from:pos,insert:newline}];
  if(line.number<doc.lines&&doc.line(line.number+1).text.trim())changes.push({from:line.to-(line.text.endsWith('\r')?1:0),insert:newline});
  return changes;
}
const OLD_BLOCK_PREFIX=/^( {0,3})(#{1,6}[ \t]+|>[ \t]+|[-*+][ \t]+\[[ xX]\][ \t]+|[-*+][ \t]+|\d+[.)][ \t]+)/;
const NEW_BLOCK_PREFIX=/^(#{1,6} |> |[-*+] \[[ xX]\] |\[\] |[-*+] |\d+[.)] )$/;
const blockPrefixReplaceFilter=EditorState.transactionFilter.of(tr=>{
  if(!tr.docChanged||!tr.isUserEvent('input.type')||tr.isUserEvent('input.type.compose'))return tr;
  if(tr.newSelection.ranges.length!==1||!tr.newSelection.main.empty)return tr;
  const head=tr.newSelection.main.head,line=tr.newDoc.lineAt(head);
  const before=line.text.slice(0,head-line.from);
  if(!before.endsWith(' ')||inCode(tr.startState,Math.min(line.from,tr.startState.doc.length)))return tr;
  const oldMatch=OLD_BLOCK_PREFIX.exec(before);
  if(!oldMatch)return tr;
  const rest=before.slice(oldMatch[0].length);
  if(!NEW_BLOCK_PREFIX.test(rest))return tr;
  if(oldMatch[2].startsWith('>')&&/^(?:> |[-*+] |\d+[.)] |\[\] )/.test(rest))return tr;
  const normalized=rest==='[] '?'- [ ] ':rest;
  const indent=(normalized.startsWith('#')||normalized.startsWith('>'))?'':oldMatch[1];
  const insert=indent+normalized;
  return [tr,{changes:{from:line.from,to:head,insert},selection:{anchor:line.from+insert.length},sequential:true}];
});
const blankTypingFilter=EditorState.transactionFilter.of(tr=>{
  if(!tr.isUserEvent('input')||tr.isUserEvent('input.type.compose'))return tr;
  const pos=typedIntoBlank(tr);
  return pos===null?tr:[tr,{changes:separatorChanges(tr.newDoc,pos),sequential:true}];
});
const blankTypingComposition=ViewPlugin.fromClass(class {
  constructor(view){this.view=view;this.pending=null;this.timer=null;this.targetDoc=null;}
  schedule() {
    clearTimeout(this.timer);
    this.targetDoc=this.view.state.doc;
    this.timer=setTimeout(()=>this.flush(),0);
  }
  update(update) {
    for(const tr of update.transactions) {
      if(this.pending!==null)this.pending=tr.changes.mapPos(this.pending,-1);
      if(this.pending===null&&tr.isUserEvent('input.type.compose'))this.pending=typedIntoBlank(tr);
    }
    if(this.pending!==null&&!update.view.composing)this.schedule();
  }
  flush() {
    clearTimeout(this.timer);this.timer=null;
    const view=this.view,pos=this.pending,targetDoc=this.targetDoc;
    if(pos===null||view.composing)return;
    this.pending=null;this.targetDoc=null;
    if(targetDoc&&view.state.doc!==targetDoc)return;
    if(pos>view.state.doc.length)return;
    const line=view.state.doc.lineAt(pos);
    if(line.from!==pos||!line.text.trim()||!needsSeparatorAbove(view.state,line.number,line.text))return;
    view.dispatch({changes:separatorChanges(view.state.doc,pos),userEvent:'input.type'});
  }
  destroy() {
    clearTimeout(this.timer);this.timer=null;this.pending=null;this.targetDoc=null;
  }
},{eventHandlers:{
  compositionstart(){clearTimeout(this.timer);this.timer=null;this.pending=null;this.targetDoc=null;},
  compositionend(){if(this.pending!==null)this.schedule();}
}});
function literalCodeLine(state,line) {
  const tree=ensureSyntaxTree(state,line.to,40)||syntaxTree(state);
  for(let node=tree.resolveInner(line.from+Math.min(line.length,1),1);node;node=node.parent) {
    if(node.name==='FencedCode'||node.name==='CodeBlock')return true;
  }
  return false;
}
function hiddenSourceLine(state,line) {
  let hidden=false;
  state.field(liveField).between(line.from,line.from,(_from,_to,decoration)=>{
    if(/(?:^| )(?:cm-code-fence|cm-table-separator|cm-callout-empty)(?: |$)/.test(decoration.spec.class||''))hidden=true;
  });
  return hidden;
}
const leftBlankFilter=EditorState.transactionFilter.of(tr=>{
  if(tr.docChanged||!tr.selection)return tr;
  const start=tr.startState;
  if(start.readOnly||!metadata.editable)return tr;
  const from=start.field(inputBlankField);if(from===null)return tr;
  const line=start.doc.lineAt(from),head=tr.newSelection.main.head;
  if(line.from!==from||!voidLine(line)||(head>=line.from&&head<=line.to)||line.number<=1)return tr;
  const run=blankRun(start.doc,line);
  if(run.hidden!==line.number||blankDocument(start.doc))return tr;
  const above=run.first>1?start.doc.line(run.first-1):null,below=line.number<start.doc.lines?start.doc.line(line.number+1):null;
  if(above&&literalCodeLine(start,above)||below&&literalCodeLine(start,below))return tr;
  return [tr,{changes:{from:line.from,insert:line.text.includes('\r')||above.text.endsWith('\r')?'\r\n':'\n'},sequential:true}];
});
const emptiedLineFilter=EditorState.transactionFilter.of(tr=>{
  if(!tr.docChanged||!tr.isUserEvent('delete')||tr.startState.selection.ranges.length!==1||tr.newSelection.ranges.length!==1||!tr.newSelection.main.empty)return tr;
  const doc=tr.newDoc,line=doc.lineAt(tr.newSelection.main.head),old=tr.startState.doc.lineAt(tr.startState.selection.main.head);
  if(!voidLine(line)||voidLine(old)||old.number!==line.number||line.number<3||inCode(tr.startState,old.from))return tr;
  const above=doc.line(line.number-1);
  if(!voidLine(above)||blankRun(doc,above).first<=1)return tr;
  return [tr,{changes:{from:above.from,to:line.from},sequential:true}];
});
const blankSelectionFilter=EditorState.transactionFilter.of(tr=>{
  if(tr.docChanged||!tr.selection||tr.newSelection.ranges.length!==1||!tr.newSelection.main.empty)return tr;
  const state=tr.state,range=tr.newSelection.main,line=state.doc.lineAt(range.head);
  if(!hiddenSourceLine(state,line)&&(!voidLine(line)||editableBlank(state,line)||keptBlank(state,line)||literalCodeLine(state,line)))return tr;
  const direction=range.head<tr.startState.selection.main.head?-1:1;
  for(const step of [direction,-direction])for(let n=line.number+step;n>=1&&n<=state.doc.lines;n+=step) {
    const next=state.doc.line(n);
    if(!hiddenSourceLine(state,next)&&(!voidLine(next)||literalCodeLine(state,next)||editableBlank(state,next)||keptBlank(state,next)))return [tr,{selection:EditorSelection.cursor(step>0?(visiblePrefixEnd(state,next.from)??next.from):next.to),sequential:true}];
  }
  return tr;
});

const containerNodes=new Set(['Document','BulletList','OrderedList','ListItem','Blockquote']);
const blockWidgets=new WeakMap();
function reusableBlocks(value,tr) {
  const previous=value&&blockWidgets.get(value),reuse=new Map();
  if(!previous)return reuse;
  reuse.built=true;
  for(const block of previous) {
    if(tr&&tr.docChanged){if(tr.changes.touchesRange(block.from,block.to))continue;reuse.set(tr.changes.mapPos(block.from,1)+':'+tr.changes.mapPos(block.to,-1),block.widget);}
    else reuse.set(block.from+':'+block.to,block.widget);
  }
  return reuse;
}
function showsSource(state,reuse,from,to) {
  if(!metadata.editable)return false;
  const ranges=state.selection.ranges;
  if(ranges.some(range=>range.empty&&range.head>from&&range.head<to))return true;
  return !!reuse.built&&!reuse.has(from+':'+to)&&ranges.some(range=>!range.empty&&range.from<to&&range.to>from);
}
function decorations(state,reuse=new Map(),blocks=[]) {
  const list=[], covered=[],quoteLines=new Set(),calloutLines=new Set(),codeRanges=[],inlineCodeRanges=[],tableRanges=[],frontRanges=[],orderedCache=new Map();
  const commentState=state.field(commentsField,false),commentRanges=commentState?commentState.threads.filter(t=>!t.whole&&!t.detached&&!t.solved&&t.to>t.from).map(t=>[t.from,t.to]).sort((a,b)=>a[0]-b[0]):[];
  const ranges=decorationRanges(state),minRangeFrom=ranges[0][0],maxRangeTo=ranges.at(-1)[1];
  const parseLimit=state.doc.lines>400?Math.min(state.doc.length,maxRangeTo):state.doc.length;
  const tree=ensureSyntaxTree(state,parseLimit,40)||syntaxTree(state);
  const interactive=[],seenCode=new Set(),seenFront=new Set();
  for(const [rangeFrom,rangeTo] of ranges)tree.iterate({from:rangeFrom,to:rangeTo,enter(node){
    if(node.name==='FrontMatter'){if(!seenFront.has(node.from)){seenFront.add(node.from);frontRanges.push([node.from,node.to]);}return false;}
    if(node.name==='FencedCode'||node.name==='CodeBlock'){
      if(!seenCode.has(node.from)){seenCode.add(node.from);codeRanges.push([node.from,node.to]);if(node.name==='FencedCode')interactive.push(node.node);}
      return false;
    }
    return containerNodes.has(node.name);
  }});
  codeRanges.sort((a,b)=>a[0]-b[0]);
  if(tree.length<maxRangeTo) {
    let fence=null,fenceStart=-1;
    for(let n=1;n<=state.doc.lines;n++) {
      const line=state.doc.line(n);
      if(!fence&&line.from>maxRangeTo)break;
      const step=nextFenceState(fence,line.text);
      if(!fence&&step.fence){fence=step.fence;fenceStart=line.from;}
      else if(fence&&!step.fence){if(line.to>tree.length)codeRanges.push([fenceStart,line.to]);fence=null;fenceStart=-1;}
    }
    if(fence&&fenceStart>=0)codeRanges.push([fenceStart,state.doc.length]);
    codeRanges.sort((a,b)=>a[0]-b[0]);
  }
  for(const [from,to] of ranges)tree.iterate({from,to,enter(node){if(node.name==='FencedCode'||node.name==='CodeBlock')return false;if(node.name==='InlineCode')inlineCodeRanges.push([node.from,node.to]);}});
  const addBlock=(from,to,kind)=>{
    if(from===to) return false;
    if(kind!=='image'&&showsSource(state,reuse,from,to)) return false;
    const selected=state.selection.ranges.some(range=>!range.empty&&range.from<to&&range.to>from),language=state.facet(editorLanguage),old=reuse.get(from+':'+to);
    const widget=old instanceof BlockWidget&&old.kind===kind&&old.selected===selected&&old.language===language?old:new BlockWidget(state.doc.sliceString(from,to),from,kind,language,selected);
    list.push(Decoration.replace({widget,block:true}).range(from,to)); covered.push([from,to]); blocks.push({from,to,widget}); return true;
  };
  for(const node of interactive) {
    if(!inRanges(ranges,node.from,node.to))continue;
    const firstLine=state.doc.lineAt(node.from);
    if(/^\s*(?:`{3,}|~{3,})\s*mermaid\s*$/i.test(firstLine.text)) {
      const lastLine=state.doc.lineAt(node.to),closing=node.lastChild;
      if(closing?.name!=='CodeMark'||state.doc.lineAt(closing.from).number!==lastLine.number||lastLine.number<=firstLine.number)continue;
      const from=firstLine.from,to=lastLine.to;
      if(showsSource(state,reuse,from,to))continue;
      const language=state.facet(editorLanguage),old=reuse.get(from+':'+to);
      const widget=old instanceof MermaidWidget&&old.language===language?old:new MermaidWidget(firstLine.number+1<lastLine.number?state.doc.sliceString(state.doc.line(firstLine.number+1).from,state.doc.line(lastLine.number-1).to):'',language);
      list.push(Decoration.replace({widget,block:true}).range(from,to));covered.push([from,to]);blocks.push({from,to,widget});
      continue;
    }
    const info=interactiveInfo(state,node);if(!info)continue;
    const first=state.doc.lineAt(node.from);
    let last=state.doc.lineAt(node.to),close=node.lastChild;
    if(!(close?.name==='CodeMark'&&state.doc.lineAt(close.from).number===last.number&&last.number>first.number)) {
      const openMatch=/^\s*(`{3,}|~{3,})/.exec(first.text);
      if(!openMatch)continue;
      const fenceChar=openMatch[1][0],fenceLen=openMatch[1].length;
      const closeRe=new RegExp('^\\s*'+fenceChar+'{'+fenceLen+',}\\s*$');
      let foundLine=0;
      for(let ln=first.number+1;ln<=state.doc.lines;ln++){
        if(closeRe.test(state.doc.line(ln).text)){foundLine=ln;break;}
      }
      if(!foundLine)continue;
      last=state.doc.line(foundLine);
    }
    const from=first.from,to=last.to;
    const selected=state.selection.ranges.some(range=>!range.empty&&range.from<to&&range.to>from);
    const language=state.facet(editorLanguage),old=reuse.get(from+':'+to);
    const widget=old instanceof InteractiveWidget&&old.height===info.height&&old.language===language&&old.selected===selected?old:
      new InteractiveWidget(first.number+1<last.number?state.doc.sliceString(state.doc.line(first.number+1).from,state.doc.line(last.number-1).to):'',info.height,language,selected);
    list.push(Decoration.replace({widget,block:true}).range(from,to));covered.push([from,to]);blocks.push({from,to,widget});
  }
  let code=0,lastScanned=0;
  for(const [rangeFrom,rangeTo] of ranges) {
    let startLine=state.doc.lineAt(rangeFrom).number;
    const endLine=state.doc.lineAt(rangeTo).number;
    const minBack=Math.max(lastScanned+1,startLine-100);
    while(startLine>minBack&&state.doc.line(startLine-1).text.trim())startLine--;
    startLine=Math.max(lastScanned+1,startLine);
    for(let n=startLine;n<=endLine;n++) {
      const line=state.doc.line(n);
      while(code<codeRanges.length&&codeRanges[code][1]<=line.from)code++;
      if(code<codeRanges.length&&line.from>=codeRanges[code][0])continue;
      if(line.to<rangeFrom&&!/^\s*(?:>|\$\$|<)/.test(line.text))continue;
      if(!/^\s*[$!><[]/.test(line.text))continue;
      if(columnsHeader.test(line.text)) {
        let end=n; while(end<state.doc.lines && /^ {0,3}>/.test(state.doc.line(end+1).text)) end++;
        if(!inRanges(ranges,line.from,state.doc.line(end).to)){n=end;continue;}
        const from=line.from,to=state.doc.line(end).to;
        if(!showsSource(state,reuse,from,to)) {
          const selected=state.selection.ranges.some(range=>!range.empty&&range.from<to&&range.to>from),language=state.facet(editorLanguage),old=reuse.get(from+':'+to);
          const source=state.doc.sliceString(from,to);
          const widget=old instanceof ColumnsWidget&&old.source===source&&old.selected===selected&&old.language===language?old:new ColumnsWidget(source,parseColumnsBlock(state.doc,n,end),language,selected);
          list.push(Decoration.replace({widget,block:true}).range(from,to));covered.push([from,to]);blocks.push({from,to,widget});
        } else {
          for(let row=n;row<=end;row++) {
            calloutLines.add(row);
            const rowLine=state.doc.line(row),isSep=row>n&&/^ {0,3}>[ \t]*---[ \t]*$/.test(rowLine.text);
            list.push(Decoration.line({class:'cm-callout-line cm-callout-columns'+(row===n?' cm-callout-first':'')+(row===end?' cm-callout-last':'')+(isSep?' cm-columns-sep':'')}).range(rowLine.from));
          }
        }
        n=end;
      } else if(calloutHeader.test(line.text)) {
        let end=n; while(end<state.doc.lines && /^[ \t]*>/.test(state.doc.line(end+1).text)) end++;
        if(!inRanges(ranges,line.from,state.doc.line(end).to)){n=end;continue;}
        const match=calloutHeader.exec(line.text),body=line.text.slice(match[0].length),group=calloutGroup(match[1]);
        const hidden=!body&&end>n&&!/[+-]$/.test(match[0].trimEnd()),top=hidden?n+1:n;
        const titled=!!body&&end>n&&match[2]===undefined;
        if(hidden)list.push(Decoration.line({class:'cm-callout-empty'}).range(line.from));
        for(let row=n;row<=end;row++)calloutLines.add(row);
        for(let row=top;row<=end;row++)list.push(Decoration.line({class:'cm-callout-line cm-callout-'+group+(row===top?' cm-callout-first'+(titled?' cm-callout-titled':''):'')+(row===end?' cm-callout-last':'')}).range(state.doc.line(row).from));
        n=end;
      } else if(/^\s*\[toc\]\s*$/i.test(line.text)) {
        if(showsSource(state,reuse,line.from,line.to))continue;
        const entries=headingStarts(state).map(pos=>{const text=state.doc.lineAt(pos).text,level=/^ {0,3}(#+)/.exec(text)[1].length;return {level,text:text.replace(/^ {0,3}#+[ \t]+/,'').replace(/<[^>]+>|\*\*|__|~~|==|[*`]/g,'').trim()};});
        const old=reuse.get(line.from+':'+line.to),next=new TocWidget(entries),widget=old instanceof TocWidget&&old.eq(next)?old:next;
        list.push(Decoration.replace({widget,block:true}).range(line.from,line.to));covered.push([line.from,line.to]);blocks.push({from:line.from,to:line.to,widget});
      } else if(/^\s*\$\$/.test(line.text)) {
        const end=mathBlockEnd(state.doc,n);
        if(end) {const to=state.doc.line(end).to;if(inRanges(ranges,line.from,to))addBlock(line.from,to,'math');n=end;}
      } else if(/^\s*</.test(line.text)) {
        const end=htmlBlockEnd(state.doc,n);
        if(end) {const to=state.doc.line(end).to;if(inRanges(ranges,line.from,to))addBlock(line.from,to,'html');n=end;}
      } else if(/^\s*(?:!\[\[[^\]]+\]\]|!\[[^\]]*\]\([^)]+\))\s*$/.test(line.text)) {
        const wikiEmbed=/^\s*!\[\[([^\]]+)\]\]\s*$/.exec(line.text);
        if(wikiEmbed&&!isMediaOrPDFTarget(parseEmbed(wikiEmbed[1]).target)) {
          if(!showsSource(state,reuse,line.from,line.to)) {
            const selected=state.selection.ranges.some(range=>!range.empty&&range.from<line.to&&range.to>line.from),language=state.facet(editorLanguage),old=reuse.get(line.from+':'+line.to);
            const source=line.text;
            const widget=old instanceof NoteEmbedWidget&&old.source===source&&old.selected===selected&&old.language===language?old:new NoteEmbedWidget(wikiEmbed[1],source,language,selected);
            list.push(Decoration.replace({widget,block:true}).range(line.from,line.to));covered.push([line.from,line.to]);blocks.push({from:line.from,to:line.to,widget});
          }
        } else addBlock(line.from,line.to,'image');
      }
      if(n>lastScanned)lastScanned=n;
    }
    if(endLine>lastScanned)lastScanned=endLine;
  }
  const coalesceCovered=()=>{
    if(covered.length<2)return;
    covered.sort((a,b)=>a[0]-b[0]||b[1]-a[1]);
    let write=0;
    for(let i=1;i<covered.length;i++){
      if(covered[i][0]<=covered[write][1])covered[write][1]=Math.max(covered[write][1],covered[i][1]);
      else covered[++write]=covered[i];
    }
    covered.length=write+1;
  };
  coalesceCovered();
  const within=(from,to)=>{let lo=0,hi=covered.length-1;while(lo<=hi){const mid=(lo+hi)>>1;if(covered[mid][0]>from)hi=mid-1;else{if(to<=covered[mid][1])return true;lo=mid+1;}}return false;};
  for(const [rangeFrom,rangeTo] of ranges)tree.iterate({from:rangeFrom,to:rangeTo,enter(node){
    if(within(node.from,node.to)) return false;
    const name=node.name;
    if(name==='Blockquote') {
      const first=state.doc.lineAt(node.from).number,last=state.doc.lineAt(node.to).number;
      if(/^ {0,3}>[ \t]/.test(state.doc.line(first).text))for(let n=first;n<=last;n++)quoteLines.add(n);
      else list.push(Decoration.mark({class:'cm-plain-syntax'}).range(state.doc.line(first).from,state.doc.line(first).to));
    }
    if(name==='HorizontalRule'||name==='ThematicBreak') {
      const line=state.doc.lineAt(node.from);
      const selected=state.selection.ranges.some(range=>range.from<=line.to&&range.to>=line.from);
      list.push(Decoration.line({class:'cm-divider-line'+(selected?' cm-divider-selected':'')}).range(line.from));
      list.push(Decoration.mark({class:'cm-divider-syntax'}).range(line.from,line.to));
      list.push(Decoration.widget({widget:new DividerWidget(state.facet(editorLanguage)),side:-1}).range(line.from));
      covered.push([line.from,line.to]);coalesceCovered();return false;
    }
    if(name==='Table') {list.push(...tableDecorations(state,node.node));tableRanges.push([node.from,node.to]);}
    if(name==='URL'&&!['Link','Image'].includes(node.node.parent?.name)) {
      const text=state.doc.sliceString(node.from,node.to);
      const target=/^www\./i.test(text)?'https://'+text:/^[^\s@:/]+@[^\s@]+\.[^\s@]+$/.test(text)?'mailto:'+text:text;
      list.push(Decoration.mark({class:'cm-live-link',attributes:{'data-live-target':target,title:uiText(state,'openLink')}}).range(node.from,node.to));
    }
    if(/^ATXHeading[1-6]$/.test(name)) {
      const level=name.slice(-1),line=state.doc.lineAt(node.from);
      if(/^ {0,3}#{1,6}[ \t]/.test(line.text)) {
        const empty=/^ {0,3}#{1,6}[ \t]+$/.test(line.text);
        list.push(Decoration.line({class:'cm-heading cm-heading-'+level+(empty?' cm-heading-empty':''),attributes:empty?{'data-hint':'H'+level}:{}}).range(line.from));
      } else list.push(Decoration.mark({class:'cm-plain-syntax'}).range(line.from,line.to));
    }
    if(/^SetextHeading[12]$/.test(name)) {
      const first=state.doc.lineAt(node.from),last=state.doc.lineAt(node.to),level=name.slice(-1);
      list.push(Decoration.line({class:'cm-heading cm-heading-'+level}).range(first.from));
      if(last.number!==first.number)list.push(Decoration.line({class:'cm-code-fence'}).range(last.from));
    }
    if(['StrongEmphasis','Emphasis','Strikethrough','InlineCode'].includes(name)) {
      list.push(Decoration.mark({class:({StrongEmphasis:'cm-live-strong',Emphasis:'cm-live-em',Strikethrough:'cm-live-strike',InlineCode:'cm-live-code'})[name]}).range(node.from,node.to));
    }
    if(name==='FrontMatter') {
      const first=state.doc.lineAt(node.from).number,last=state.doc.lineAt(node.to).number;
      const bodyRows=[];
      for(let n=first+1;n<last;n++)bodyRows.push(state.doc.line(n));
      const onlyDate=last<state.doc.lines&&bodyRows.length>0&&bodyRows.every(r=>!r.text.trim()||/^\s*date\s*:/i.test(r.text));
      if(onlyDate){
        for(let n=first;n<=last;n++)list.push(Decoration.line({class:'cm-code-fence'}).range(state.doc.line(n).from));
        if(last+1<state.doc.lines&&!state.doc.line(last+1).text.trim())list.push(Decoration.line({class:'cm-code-fence'}).range(state.doc.line(last+1).from));
        return false;
      }
      list.push(Decoration.line({class:'cm-code-fence'}).range(state.doc.line(first).from));
      if(last>first)list.push(Decoration.line({class:'cm-code-fence'}).range(state.doc.line(last).from));
      for(let n=first+1;n<last;n++) {
        const row=state.doc.line(n),keyMatch=/^([A-Za-z0-9_\u4e00-\u9fff.-]+[ \t]*:)/.exec(row.text);
        list.push(Decoration.line({class:'cm-frontmatter-line'+(n===first+1?' cm-frontmatter-first':'')+(n===last-1?' cm-frontmatter-last':'')}).range(row.from));
        if(keyMatch)list.push(Decoration.mark({class:'cm-frontmatter-key'}).range(row.from,row.from+keyMatch[1].length));
      }
      if(last<state.doc.lines){const after=state.doc.line(last+1);if(after.text.trim()&&!/^ {0,3}#/.test(after.text))list.push(Decoration.line({class:'cm-after-frontmatter'}).range(after.from));}
      return false;
    }
    if(name==='FencedCode') {
      const first=state.doc.lineAt(node.from).number,last=state.doc.lineAt(node.to).number;
      const closed=node.node.lastChild?.name==='CodeMark'&&state.doc.lineAt(node.node.lastChild.from).number===last&&last>first;
      const fence=state.doc.line(first),pref=state.field(codePrefs).get(fence.from)||{},wrap=!!pref.wrap,folded=!!pref.folded,bodyLast=closed?last-1:last;
      for(let n=first;n<=last;n++)list.push(Decoration.line({class:n===first||closed&&n===last?'cm-code-fence':'cm-code-line'+(wrap?' cm-code-wrap':'')+(n===first+1?' cm-code-first':'')+(n===bodyLast?' cm-code-last':'')}).range(state.doc.line(n).from));
      list.push(codeHead(/^\s*(?:`{3,}|~{3,})\s*([^\s`]*)/.exec(fence.text)?.[1]||'',fence.from,wrap,folded).range(fence.to));
      if(folded&&first+1<=bodyLast)list.push(codeFolded().range(state.doc.line(first+1).from,state.doc.line(bodyLast).to));
      return false;
    }
  }});
  let icIdx=0,cmIdx=0,tbIdx=0;
  const overlapsFrom=(arr,startIdx,from,to)=>{for(let i=startIdx;i<arr.length&&arr[i][0]<to;i++)if(arr[i][1]>from)return true;return false;};
  const containsAt=(arr,startIdx,pos)=>{for(let i=startIdx;i<arr.length&&arr[i][0]<=pos;i++)if(pos<arr[i][1])return true;return false;};
  for(const [rangeFrom,rangeTo] of ranges)for(let n=state.doc.lineAt(rangeFrom).number,end=state.doc.lineAt(rangeTo).number;n<=end;n++) {
    const line=state.doc.line(n); if(within(line.from,line.to))continue;
    while(icIdx<inlineCodeRanges.length&&inlineCodeRanges[icIdx][1]<=line.from)icIdx++;
    while(cmIdx<commentRanges.length&&commentRanges[cmIdx][1]<=line.from)cmIdx++;
    while(tbIdx<tableRanges.length&&tableRanges[tbIdx][1]<=line.from)tbIdx++;
    const insideCode=tree.resolveInner(line.from+Math.min(line.length,1),1); let code=false;
    for(let node=insideCode;node;node=node.parent)if(node.name==='FencedCode'||node.name==='CodeBlock')code=true;
    if(code)continue;
    const inFront=frontRanges.some(([a,b])=>line.from>=a&&line.from<=b);
    if(inFront&&(/^---[ \t]*$|^\.\.\.[ \t]*$/.test(line.text)))continue;
    const inCallout=calloutLines.has(n);
    if(quoteLines.has(n)&&!inCallout)list.push(Decoration.line({class:'cm-quote-line'}).range(line.from));
    const qPrefix=!inFront&&(quoteLines.has(n)||inCallout)&&!calloutHeader.test(line.text)?/^[ \t]*(?:>[ \t]+)+/.exec(line.text):null;
    const qOffset=qPrefix?qPrefix[0].length:0,bodyText=qPrefix?line.text.slice(qOffset):line.text;
    const task=!inFront?/^(\s*)[-+*]\s+\[([ xX])\]\s*/.exec(bodyText):null;
    const bullet=!inFront&&!task?/^(\s*)(?:([-+*])\s+|(\d+)[.)]\s+)/.exec(bodyText):null;
    if(task||bullet) {
      const marker=task?1.55:bullet[3]?(qPrefix?Math.max(1.25,textEms(bullet[3]+'.')+.35):orderedEms(state,tree,line.from+bullet[1].length,orderedCache)||Math.max(1.25,textEms(bullet[3]+'.')+.35)):1.25;
      const indent=(task||bullet)[1],nested=!qPrefix&&indent?listNesting(state,tree,line.from+indent.length,orderedCache):0,width=nested||textEms(indent);
      if(indent&&(nested||qPrefix))list.push(Decoration.mark({class:'cm-list-indent',attributes:{style:`width:${width.toFixed(3)}em`}}).range(line.from+qOffset,line.from+qOffset+indent.length));
      list.push(Decoration.line({class:qPrefix?'cm-quote-list-line':'cm-list-line',attributes:{style:listLineStyle(width+marker,marker)}}).range(line.from));
    }
    if(task)list.push(Decoration.replace({widget:new TaskWidget(task[2].toLowerCase()==='x',state.facet(editorLanguage))}).range(line.from+qOffset+task[1].length,line.from+qOffset+task[0].length));
    else if(bullet){
      let depth=0;for(let node=tree.resolveInner(line.from+qOffset+bullet[1].length,1);node;node=node.parent)if(node.name==='ListItem')depth++;
      list.push(Decoration.replace({widget:new BulletWidget(bullet[3]?bullet[3]+'.':'•',(Math.max(1,depth)-1)%3+1)}).range(line.from+qOffset+bullet[1].length,line.from+qOffset+bullet[0].length));
    }
    const inCodeSpan=(from,to)=>overlapsFrom(inlineCodeRanges,icIdx,from,to);
    const inCodeAtPos=pos=>containsAt(inlineCodeRanges,icIdx,pos);
    const links=/(!?)\[\[([^\]\n]+)\]\]|\[([^\]\n]+)\]\(([^)\n]+)\)/g; let match;
    const linkSpans=[],cjkSkipSpans=[];
    while((match=links.exec(line.text))) {
      const fullFrom=line.from+match.index,fullTo=fullFrom+match[0].length;
      if(inCodeAtPos(fullFrom))continue;
      linkSpans.push([fullFrom,fullTo]);
      if(match[1]){cjkSkipSpans.push([fullFrom,fullTo]);continue;}
      const parts=(match[2]||'').split('|'),target=match[4]||parts[0];
      const raw=match[0],offset=match[2]!==undefined?(parts.length>1?raw.indexOf('|')+1:2):1;
      const length=match[2]!==undefined?(parts.length>1?parts[1].length:parts[0].length):match[3].length;
      if(offset>0)cjkSkipSpans.push([fullFrom,fullFrom+offset]);
      if(fullFrom+offset+length<fullTo)cjkSkipSpans.push([fullFrom+offset+length,fullTo]);
      const broken=isBrokenInternalLink(target);
      if(length)list.push(Decoration.mark({class:'cm-live-link'+(broken?' cm-broken-link':''),attributes:{'data-live-target':target,title:uiText(state,broken?'createPage':'openLink')}}).range(fullFrom+offset,fullFrom+offset+length));
    }
    if(inFront)continue;
    const lineHighlights=[],highlights=/==([^=\n]+)==/g;
    while((match=highlights.exec(line.text))) {const from=line.from+match.index,to=from+match[0].length;if(inCodeAtPos(from))continue;lineHighlights.push([from,to]);list.push(Decoration.mark({class:'cm-live-highlight'}).range(from,to));}
    const mathRanges=[];
    const inlineMath=/(?<![\\$])\$(?![\s$])((?:\\.|[^$\\\n])+?)(?<![\s\\])\$(?![$\d])/g;
    while((match=inlineMath.exec(line.text))) {
      const from=line.from+match.index,to=from+match[0].length;
      if(inCodeSpan(from,to))continue;
      mathRanges.push([from,to]);
      if(metadata.editable&&state.selection.ranges.some(range=>range.from>from&&range.to<to))continue;
      list.push(Decoration.replace({widget:new InlineMathWidget(match[1],to-from)}).range(from,to));
    }
    const textMath=/(?<![\\$])\$\$(?![$\s])((?:\\.|[^$\\\n])+?)\$\$(?!\$)/g;
    while((match=textMath.exec(line.text))) {
      const from=line.from+match.index,to=from+match[0].length;
      if(inCodeSpan(from,to))continue;
      mathRanges.push([from,to]);
      if(metadata.editable&&state.selection.ranges.some(range=>range.from>from&&range.to<to))continue;
      list.push(Decoration.replace({widget:new InlineMathWidget(match[1].trim(),to-from)}).range(from,to));
    }
    const skipWord=(from,to)=>inCodeSpan(from,to)||overlapsFrom(commentRanges,cmIdx,from,to)||mathRanges.some(([a,b])=>from<b&&to>a)||lineHighlights.some(([a,b])=>from<b&&to>a)||linkSpans.some(([a,b])=>from<b&&to>a);
    inlineHTML(line.text,line.from,()=>false,inCodeSpan,list);
    for(const embed of line.text.matchAll(/!\[\[([^\]\n]+)\]\]|!\[([^\]\n]*)\]\(([^)\s]+)\)/g)) {
      const from=line.from+embed.index,to=from+embed[0].length,parsed=embed[1]?parseEmbed(embed[1]):{target:embed[3],width:/\|(\d+)$/.exec(embed[2])?.[1]},url=isImageTarget(parsed.target)&&resourceURL(parsed.target);
      if(!url||inCodeSpan(from,to))continue;
      cjkSkipSpans.push([from,to]);
      list.push(Decoration.replace({widget:new InlineImageWidget(url,parsed.target,parsed.width?Number(parsed.width):null)}).range(from,to));
    }
    if(!(tbIdx<tableRanges.length&&line.from>=tableRanges[tbIdx][0]&&line.from<tableRanges[tbIdx][1]))keepWords(line.text,line.from,skipWord,list);
    if(line.text.includes('[^')) {
      const note=/^\[\^[^\]\s]+\]:\s/.exec(line.text);
      if(note)list.push(Decoration.line({class:'cm-footnote-note'}).range(line.from));
      for(const mark of line.text.matchAll(/\[\^([^\]\s]+)\]/g)) {
        const from=line.from+mark.index,to=from+mark[0].length;
        if(inCodeSpan(from,to)||(note&&mark.index===0))continue;
        cjkSkipSpans.push([from,to]);
        list.push(Decoration.replace({widget:new FootnoteWidget(mark[1])}).range(from,to));
      }
    }
    const cjkUrlSpans=[];
    for(const urlMatch of line.text.matchAll(/(?:https?:\/\/|mailto:)[A-Za-z0-9\-._~:/?#@!$&'*+,;=%]+/g))cjkUrlSpans.push([line.from+urlMatch.index,line.from+urlMatch.index+urlMatch[0].length]);
    for(const tagMatch of line.text.matchAll(/<\/?[A-Za-z][^>\n]*>/g))cjkSkipSpans.push([line.from+tagMatch.index,line.from+tagMatch.index+tagMatch[0].length]);
    applyCjkSpacing(line.text,line.from,(from,to)=>inCodeSpan(from,to)||mathRanges.some(([a,b])=>from<b&&to>a)||cjkSkipSpans.some(([a,b])=>from<b&&to>a),list,(from,to)=>cjkUrlSpans.some(([a,b])=>from<b&&to>a));
    if(voidLine(line)) {
      const prev=n>1?state.doc.line(n-1).text:'',next=n<state.doc.lines?state.doc.line(n+1).text:'';
      const afterFront=frontRanges.some(([,b])=>state.doc.lineAt(b).number===n-1);
      const afterDivider=n>1&&!afterFront&&/^ {0,3}(?:[-*_][ \t]*){3,}$/.test(prev)&&!literalCodeLine(state,state.doc.line(n-1));
      const afterTable=/^\s*\|/.test(prev)&&!literalCodeLine(state,state.doc.line(n-1));
      const headingToBox=/^ {0,3}#{1,6}[ \t]/.test(prev)&&/^\s*(?:\||>|```|~~~)/.test(next);
      const gap=next.trim()&&(afterFront||afterDivider||/^\s*(?:\||```|~~~|>)/.test(prev)||/^\s*(?:[-+*]|\d+[.)])\s/.test(prev)&&!/^\s/.test(next));
      const shown=editableBlank(state,line)?' cm-input-blank-line':keptBlank(state,line)?' cm-kept-blank-line':'';
      const after=shown&&/^\s*(?:[-+*]\s|\d+[.)]\s|>|\|)/.test(prev)&&!literalCodeLine(state,state.doc.line(n-1));
      list.push(Decoration.line({class:'cm-blank-line'+(afterTable&&next.trim()?' cm-table-gap':gap?' cm-block-gap':headingToBox?' cm-heading-box-gap':'')+shown+(after?' cm-gap-above':'')}).range(line.from));
    }
  }
  for(const range of state.selection.ranges) {
    if(range.empty)continue;
    let from=range.from;
    for(const [a,b] of tableRanges) {
      if(b<=from||a>=range.to)continue;
      if(a>from)list.push(Decoration.mark({class:'cm-selected-text'}).range(from,a));
      from=Math.max(from,b);
    }
    if(from<range.to)list.push(Decoration.mark({class:'cm-selected-text'}).range(from,range.to));
  }
  const set=Decoration.set(list,true);blockWidgets.set(set,blocks);return set;
}
const liveField=StateField.define({create:state=>decorations(state),update(value,tr){if(composing(tr))return value.map(tr.changes);return tr.docChanged||tr.selection||tr.effects.some(effect=>effect.is(codePrefEffect)||effect.is(vaultFilesEffect)||effect.is(compositionDone))||tr.startState.field(commentsField,false)!==tr.state.field(commentsField,false)||tr.startState.field(windowField)!==tr.state.field(windowField)||tr.startState.field(inputBlankField)!==tr.state.field(inputBlankField)||tr.startState.facet(editorLanguage)!==tr.state.facet(editorLanguage)||tr.startState.field(tableWidthField)!==tr.state.field(tableWidthField)||syntaxTree(tr.startState)!==syntaxTree(tr.state)?decorations(tr.state,reusableBlocks(value,tr)):value;},provide:field=>[EditorView.decorations.from(field),EditorView.atomicRanges.of(view=>view.state.field(field).update({filter:(_from,_to,value)=>value.spec.block===true}))]});
const dividerCaret=EditorView.editorAttributes.compute(['selection',liveField],state=>{
  if(!state.selection.ranges.every(range=>range.empty))return {};
  const line=state.doc.lineAt(state.selection.main.head);let divider=false;
  state.field(liveField).between(line.from,line.from,(_from,_to,decoration)=>{if(/(?:^| )cm-divider-line(?: |$)/.test(decoration.spec.class||''))divider=true;});
  return divider?{class:'cm-caret-hidden'}:{};
});

const boldCoverage=new WeakMap();
function boldDelimiters(state,windows=decorationRanges(state)) {
  const parseLimit=state.doc.lines>400?Math.min(state.doc.length,windows.at(-1)[1]):state.doc.length;
  const ranges=[],tree=ensureSyntaxTree(state,parseLimit,40)||syntaxTree(state),code=[],inline=[];
  const add=(from,to,extra={})=>{if(to>from){const line=state.doc.lineAt(from);ranges.push(Decoration.mark({class:'cm-format-delimiter'+(extra.bold?' cm-live-bold-delimiter':'')+(from>line.from&&to<line.to?' cm-hidden-syntax':''),...extra}).range(from,to));
    if(extra.kind==='prefix'&&to===line.to)ranges.push(Decoration.mark({class:'cm-caret-anchor'}).range(to-1,to));}};
  for(const [windowFrom,windowTo] of windows)tree.iterate({from:windowFrom,to:windowTo,enter(node){
    if(node.name==='FrontMatter') {
      const first=state.doc.lineAt(node.from),last=state.doc.lineAt(node.to);
      add(first.from,first.to,{kind:'fence'});
      if(last.from>first.from)add(last.from,last.to,{kind:'fence'});
      return false;
    }
    if(node.name==='FencedCode'||node.name==='CodeBlock') {
      code.push([node.from,node.to]);
      if(node.name==='FencedCode') {
        const first=state.doc.lineAt(node.from);add(first.from,first.to,{kind:'fence'});
        const last=node.node.lastChild;
        if(last?.name==='CodeMark'&&last.from>first.to){const line=state.doc.lineAt(last.from);add(line.from,line.to,{kind:'fence'});}
      }
      return false;
    }
    if(/^ATXHeading[1-6]$/.test(node.name)) {
      const line=state.doc.lineAt(node.from),prefix=/^ {0,3}#{1,6}[ \t]+/.exec(line.text);
      if(prefix){
        add(line.from,line.from+prefix[0].length,{kind:'prefix'});
        const last=node.node.lastChild;
        if(last?.name==='HeaderMark'&&last.from>line.from+prefix[0].length)add(last.from,last.to);
      }
    }
    if(/^SetextHeading[12]$/.test(node.name)){const line=state.doc.lineAt(node.to);add(line.from,line.to,{kind:'fence'});}
    if(!['StrongEmphasis','Emphasis','Strikethrough','InlineCode'].includes(node.name))return;
    const first=node.node.firstChild,last=node.node.lastChild;
    if(node.name==='InlineCode')inline.push([node.from,node.to]);
    if(!first||!last||first===last)return;
    const spec={bold:node.name==='StrongEmphasis',boldFrom:node.from,boldTo:node.to,bodyFrom:first.to,bodyTo:last.from};
    add(first.from,first.to,spec);add(last.from,last.to,spec);
  }});
  let codeIdx=0,inlineIdx=0;
  for(const [windowFrom,windowTo] of windows)for(let n=state.doc.lineAt(windowFrom).number,end=state.doc.lineAt(windowTo).number;n<=end;n++) {
    const line=state.doc.line(n);
    while(codeIdx<code.length&&code[codeIdx][1]<=line.from)codeIdx++;
    if(codeIdx<code.length&&line.from>=code[codeIdx][0])continue;
    while(inlineIdx<inline.length&&inline[inlineIdx][1]<=line.from)inlineIdx++;
    const inInline=(a,b)=>{for(let i=inlineIdx;i<inline.length&&inline[i][0]<b;i++)if(inline[i][1]>a)return true;return false;};
    const callout=calloutHeader.exec(line.text),quote=/^[ \t]*(?:>[ \t]+)+/.exec(line.text);
    const prefix=callout||quote;if(prefix)add(line.from,line.from+prefix[0].length,{kind:'prefix'});
    const links=/(!?)\[\[([^\]\n]+)\]\]|\[([^\]\n]+)\]\(([^)\n]+)\)/g;let match;
    while((match=links.exec(line.text))) {
      if(match[1]||inInline(line.from+match.index,line.from+match.index+1))continue;
      const raw=match[0],parts=(match[2]||'').split('|'),offset=match[2]!==undefined?(parts.length>1?raw.indexOf('|')+1:2):1;
      const length=match[2]!==undefined?(parts.length>1?parts[1].length:parts[0].length):match[3].length,from=line.from+match.index;
      add(from,from+offset,{kind:'link'});add(from+offset+length,from+raw.length,{kind:'link'});
    }
    const highlights=/==([^=\n]+)==/g;
    while((match=highlights.exec(line.text))) {
      const from=line.from+match.index,to=from+match[0].length;
      if(inInline(from,from+1))continue;
      const spec={boldFrom:from,boldTo:to,bodyFrom:from+2,bodyTo:to-2};add(from,from+2,spec);add(to-2,to,spec);
    }
    scanInlineHTML(line.text,line.from,inInline,null,(_name,start,closeFrom,closeTo)=>{
      const spec={boldFrom:start.from,boldTo:closeTo,bodyFrom:start.to,bodyTo:closeFrom};
      add(start.from,start.to,spec);add(closeFrom,closeTo,spec);
    });
  }
  const set=Decoration.set(ranges,true);boldCoverage.set(set,windows);return set;
}
function guardHiddenFrontMatter(view) {
  const {state}=view,range=state.selection.main;
  if(state.readOnly||!range.empty||state.selection.ranges.length!==1)return false;
  const fm=frontMatterInfo(state.doc);
  if(!fm||!fm.onlyDate||range.head>fm.bodyPos)return false;
  return true;
}
function removeBlockPrefix(view) {
  const {state}=view,range=state.selection.main;
  if(state.readOnly||!range.empty||state.selection.ranges.length!==1||inCode(state,range.head))return false;
  const line=state.doc.lineAt(range.head),prefix=calloutHeader.exec(line.text)||/^(?: {0,3}#{1,6}[ \t]+| {0,3}(?:>[ \t]+)+(?:\[![\w-]+(?:\|[^\]\n]*)?\][+-]?[ \t]*)?)/.exec(line.text);
  if(!prefix)return false;
  const prefixEnd=line.from+prefix[0].length;
  if(range.head>syntaxAfter(state,prefixEnd))return false;
  let delFrom=line.from;
  if(line.number>1&&/^[ \t]*>/.test(line.text)&&!calloutHeader.test(line.text)) {
    const prev=state.doc.line(line.number-1);
    let calloutEmpty=false;
    state.field(liveField).between(prev.from,prev.from,(_a,_b,d)=>{if(/(?:^| )cm-callout-empty(?: |$)/.test(d.spec.class||''))calloutEmpty=true;});
    const hasMoreQuote=line.number<state.doc.lines&&/^[ \t]*>/.test(state.doc.line(line.number+1).text);
    if(calloutEmpty&&!hasMoreQuote)delFrom=prev.from;
  }
  const anchor=delFrom+Math.max(0,range.head-prefixEnd);
  view.dispatch({changes:{from:delFrom,to:prefixEnd},selection:{anchor},userEvent:'delete.backward'});return true;
}
function visiblePrefixEnd(state,pos) {
  if(inCode(state,pos))return null;
  const line=state.doc.lineAt(pos),prefix=calloutHeader.exec(line.text)||/^(?: {0,3}#{1,6}[ \t]+| {0,3}(?:>[ \t]+)+(?:\[![\w-]+(?:\|[^\]\n]*)?\][+-]?[ \t]*|\s*[-+*]\s+\[[ xX]\]\s*|\s*(?:[-+*]|\d+[.)])\s+)?|\s*[-+*]\s+\[[ xX]\]\s*|\s*(?:[-+*]|\d+[.)])\s+)/.exec(line.text);
  return prefix?line.from+prefix[0].length:null;
}
const hiddenMark=decoration=>!/cm-caret-anchor/.test(decoration.spec.class||'');
function syntaxBefore(state,pos) {
  const marks=state.field(boldDelimiterField);let start=pos,moved=true;
  while(moved){moved=false;marks.between(Math.max(0,start-1),start,(from,to,decoration)=>{if(to===start&&from<start&&hiddenMark(decoration)){start=from;moved=true;return false;}});}
  return start;
}
function syntaxAfter(state,pos) {
  const marks=state.field(boldDelimiterField);let end=pos,moved=true;
  while(moved){moved=false;marks.between(end,Math.min(state.doc.length,end+1),(from,to,decoration)=>{if(from===end&&to>end&&hiddenMark(decoration)){end=to;moved=true;return false;}});}
  return end;
}
function dividerLine(state,line) {
  let divider=false;
  state.field(liveField).between(line.from,line.from,(_from,_to,decoration)=>{if(/(?:^| )cm-divider-line(?: |$)/.test(decoration.spec.class||''))divider=true;});
  return divider;
}
function findAtomicBlock(state,from,to) {
  let found=null;
  state.field(liveField).between(from,to,(bFrom,bTo,decoration)=>{
    if(decoration.spec.block===true&&decoration.spec.widget&&!inCode(state,bFrom))found={from:bFrom,to:bTo,widget:decoration.spec.widget};
  });
  return found;
}
function verticalStep(view,forward,extend) {
  const {state}=view;
  if(state.selection.ranges.length!==1)return false;
  const range=state.selection.main;
  if(!extend&&!range.empty)return false;
  const next=view.moveVertically(range,forward),from=state.doc.lineAt(range.head).number,to=state.doc.lineAt(next.head).number,dir=forward?1:-1;
  for(let n=from+dir;forward?n<to:n>to;n+=dir) {
    const line=state.doc.line(n),block=view.lineBlockAt(line.from);
    if(block.type!==BlockType.Text||block.from!==line.from||block.height<1)continue;
    const box=view.contentDOM.getBoundingClientRect(),start=view.coordsAtPos(range.head,range.assoc||1);
    const goal=range.goalColumn??(start?start.left-box.left:0),reach=Math.min(block.height/2,view.defaultLineHeight);
    const y=view.documentTop+(forward?block.top+reach:block.bottom-reach),pos=view.posAtCoords({x:box.left+goal,y},false);
    view.dispatch({selection:EditorSelection.create([extend?EditorSelection.range(range.anchor,pos,goal):EditorSelection.cursor(pos,0,undefined,goal)]),scrollIntoView:true,userEvent:'select'});
    return true;
  }
  return false;
}
function stepCaret(view,forward,extend) {
  const {state}=view;
  if(state.selection.ranges.length!==1)return false;
  const range=state.selection.main;
  if(!extend&&!range.empty)return false;
  let pos=range.head;
  for(let step=0;step<8;step++) {
    let next=view.moveByChar(EditorSelection.cursor(pos),forward).head;
    if(next===pos)break;
    if(forward){const end=syntaxAfter(state,pos);if(end>pos&&next<end)next=end;}
    else{const start=syntaxBefore(state,pos);if(start<pos&&next>start)next=start;}
    pos=next;
    const from=Math.min(range.head,pos),to=Math.max(range.head,pos);
    if(syntaxAfter(state,from)<to)break;
  }
  const line=state.doc.lineAt(pos);
  if(dividerLine(state,line)&&state.doc.lineAt(range.head).number===line.number)pos=forward?Math.min(state.doc.length,line.to+1):Math.max(0,line.from-1);
  if(pos===range.head)return false;
  view.dispatch({selection:EditorSelection.create([extend?EditorSelection.range(range.anchor,pos):EditorSelection.cursor(pos)]),scrollIntoView:true,userEvent:'select'});
  return true;
}
const formatSelectionFilter=EditorState.transactionFilter.of(tr=>{
  if(tr.docChanged||!tr.selection||tr.newSelection.ranges.length!==1||!tr.newSelection.main.empty)return tr;
  const pos=tr.newSelection.main.head,end=visiblePrefixEnd(tr.state,pos);
  return end!==null&&pos<end?[tr,{selection:EditorSelection.cursor(end),sequential:true}]:tr;
});
const boundaryCaretFilter=EditorState.transactionFilter.of(tr=>{
  if((!tr.docChanged&&!tr.selection)||tr.isUserEvent('input.type.compose')||tr.newSelection.ranges.length!==1||!tr.newSelection.main.empty)return tr;
  const state=tr.state,range=tr.newSelection.main;let pos=range.head;
  const line=state.doc.lineAt(pos);
  if(inCode(state,pos))return tr;
  if(!tr.isUserEvent('input')){
    const start=syntaxBefore(state,pos),end=syntaxAfter(state,pos);
    if(pos===line.to&&start<pos&&start>line.from)pos=start;
    else if(pos===line.from&&end>pos&&end<line.to)pos=end;
  }
  let tableBefore=false,tableAfter=false;
  state.field(liveField).between(Math.max(0,pos-1),Math.min(state.doc.length,pos+1),(from,to,decoration)=>{if(/cm-table-syntax/.test(decoration.spec.class||'')){if(to===pos&&from<pos)tableBefore=true;if(from===pos&&to>pos)tableAfter=true;}});
  const before=syntaxBefore(state,pos)<pos||tableBefore,after=syntaxAfter(state,pos)>pos||tableAfter;
  const assoc=visiblePrefixEnd(state,pos)===pos&&pos<line.to?1:before&&!after&&pos<line.to?1:after&&!before&&pos>line.from?-1:range.assoc;
  return pos!==range.head||assoc!==range.assoc?[tr,{selection:EditorSelection.create([EditorSelection.cursor(pos,assoc,undefined,range.goalColumn)]),sequential:true}]:tr;
});
const listClickFilter=EditorState.transactionFilter.of(tr=>{
  if(!tr.isUserEvent('select.pointer')||tr.docChanged||tr.newSelection.ranges.length!==1||!tr.newSelection.main.empty)return tr;
  const pos=tr.newSelection.main.head;if(inCode(tr.state,pos))return tr;
  const line=tr.state.doc.lineAt(pos),marker=/^(?: {0,3}(?:>[ \t]+)+)?(?:\s*[-+*]\s+\[[ xX]\]\s*|\s*(?:[-+*]|\d+[.)])\s+)/.exec(line.text);
  return marker&&pos<line.from+marker[0].length?[tr,{selection:EditorSelection.cursor(line.from+marker[0].length,1),sequential:true}]:tr;
});
function beforeBlockPrefix(view) {
  const range=view.state.selection.main;
  if(!range.empty)return false;
  const end=visiblePrefixEnd(view.state,range.head);
  if(end===null||range.head>end)return false;
  const line=view.state.doc.lineAt(range.head);
  if(line.number>1)view.dispatch({selection:EditorSelection.cursor(view.state.doc.line(line.number-1).to),scrollIntoView:true,userEvent:'select'});
  return true;
}
function selectAtomicBlock(view,forward) {
  const {state}=view,range=state.selection.main;
  if(state.readOnly||state.selection.ranges.length!==1||!range.empty)return false;
  const line=state.doc.lineAt(range.head);
  if(forward){
    if(range.head!==line.to||line.number>=state.doc.lines)return false;
    const next=state.doc.line(line.number+1),block=findAtomicBlock(state,next.from,next.from);
    if(!block||block.from!==next.from)return false;
    view.dispatch({selection:EditorSelection.single(block.from,block.to),scrollIntoView:true,userEvent:'select'});
    return true;
  }
  if(range.head!==line.from||line.number<=1)return false;
  const prev=state.doc.line(line.number-1),block=findAtomicBlock(state,prev.to,prev.to);
  if(!block||block.to!==prev.to)return false;
  view.dispatch({selection:EditorSelection.single(block.from,block.to),scrollIntoView:true,userEvent:'select'});
  return true;
}
function editSelectedBlock(view) {
  const {state}=view,range=state.selection.main;
  if(state.readOnly||state.selection.ranges.length!==1||range.empty)return false;
  const block=findAtomicBlock(state,range.from,range.to);
  if(!block||block.from!==range.from||block.to!==range.to)return false;
  if((block.widget instanceof BlockWidget&&block.widget.kind==='image')||block.widget instanceof InteractiveWidget)return false;
  view.dispatch({selection:EditorSelection.cursor(Math.min(block.from+1,block.to)),scrollIntoView:true,userEvent:'select'});
  return true;
}
function selectBodyAll(view) {
  const {state}=view,fm=frontMatterInfo(state.doc);
  if(!fm||!fm.onlyDate||fm.bodyPos<=0||fm.bodyPos>=state.doc.length)return false;
  const main=state.selection.main;
  if(main.from===fm.bodyPos&&main.to===state.doc.length)return false;
  view.dispatch({selection:EditorSelection.single(fm.bodyPos,state.doc.length),userEvent:'select'});
  return true;
}
function deleteDivider(view,forward) {
  const {state}=view,range=state.selection.main;
  if(state.readOnly||!range.empty)return false;
  const line=state.doc.lineAt(range.head);
  let divider=false;const tree=ensureSyntaxTree(state,Math.min(state.doc.length,line.to+256),30)||syntaxTree(state);
  tree.iterate({from:line.from,to:line.to,enter(node){if(node.name==='HorizontalRule'||node.name==='ThematicBreak')divider=true;}});
  if(divider){view.dispatch({changes:{from:line.from,to:line.to},selection:{anchor:line.from},userEvent:forward?'delete.forward':'delete.backward'});return true;}
  if(!forward&&range.head===line.from&&line.number>1){
    const prev=state.doc.line(line.number-1);
    if(dividerLine(state,prev)){view.dispatch({changes:{from:prev.from,to:line.from},selection:{anchor:prev.from},userEvent:'delete.backward'});return true;}
  }
  return false;
}
function deleteAroundBold(view,forward) {
  const {state}=view,range=state.selection.main;
  if(state.readOnly||state.selection.ranges.length!==1||!range.empty)return false;
  const delimiters=state.field(boldDelimiterField);let cursor=range.head,crossed=false;
  for(;;) {
    let adjacent=null;
    delimiters.between(Math.max(0,cursor-1),Math.min(state.doc.length,cursor+1),(from,to,mark)=>{
      if(mark.spec.kind==='prefix')return;
      if(forward?from<=cursor&&to>cursor:from<cursor&&to>=cursor)adjacent={from,to};
    });
    if(!adjacent)break;
    cursor=forward?adjacent.to:adjacent.from;crossed=true;
  }
  const line=state.doc.lineAt(cursor);
  let target=findClusterBreak(line.text,cursor-line.from,forward,forward)+line.from;
  if(target===cursor) {
    if(forward?line.number<state.doc.lines:line.number>1)target+=forward?1:-1;
    else return crossed;
  }
  let from=Math.min(cursor,target),to=Math.max(cursor,target),emptyPair=null;
  delimiters.between(Math.max(0,from-2),Math.min(state.doc.length,to+2),(_from,_to,mark)=>{
    if(mark.spec.bodyFrom===from&&mark.spec.bodyTo===to)emptyPair=mark.spec;
  });
  if(emptyPair){from=emptyPair.boldFrom;to=emptyPair.boldTo;}
  if(!crossed&&!emptyPair)return false;
  if(!forward){const pEnd=visiblePrefixEnd(state,range.head);if(pEnd!==null&&from<pEnd)return false;}
  if(inTable(state,range.head)){
    const slice=state.sliceDoc(from,to);
    if(slice.includes('|')||slice.includes('\n'))return false;
    let hitsTable=false;
    state.field(liveField).between(from,to,(bFrom,bTo,d)=>{if(bFrom<to&&bTo>from&&/cm-table-syntax/.test(d.spec.class||''))hitsTable=true;});
    if(hitsTable)return false;
  }
  const changes=state.changes({from,to});
  view.dispatch({changes,selection:EditorSelection.cursor(changes.mapPos(range.head,-1)),scrollIntoView:true,userEvent:forward?'delete.forward':'delete.backward'});
  return true;
}
const boldDelimiterField=StateField.define({
  create:boldDelimiters,
  update(value,tr){
    if(composing(tr))return value.map(tr.changes);
    if(tr.docChanged||tr.effects.some(e=>e.is(compositionDone))||syntaxTree(tr.startState)!==syntaxTree(tr.state)||tr.startState.field(windowField)!==tr.state.field(windowField))return boldDelimiters(tr.state);
    const covered=boldCoverage.get(value)||[];
    return tr.selection&&tr.state.selection.ranges.some(range=>!covered.some(([a,b])=>range.from>=a&&range.to<=b))?boldDelimiters(tr.state):value;
  },
  provide:field=>[
    EditorView.decorations.from(field),
    EditorView.atomicRanges.of(view=>view.state.field(field)),
    keymap.of([{key:'Backspace',run:view=>deleteDivider(view,false)||guardHiddenFrontMatter(view)||codeBlockEdge(view,false)||selectAtomicBlock(view,false)||simpleListBackspace(view)||removeBlockPrefix(view)||deleteAroundBold(view,false)||joinAcrossSeparator(view,false)},{key:'Delete',run:view=>codeBlockEdge(view,true)||deleteDivider(view,true)||selectAtomicBlock(view,true)||deleteAroundBold(view,true)||joinAcrossSeparator(view,true)}])
  ]
});

function simpleListEnter(view) {
  const range=view.state.selection.main;if(!range.empty)return false;
  if(inCode(view.state,range.head))return false;
  const line=view.state.doc.lineAt(range.head);
  if(/^\s*(?:>[ \t]*)+$/.test(line.text)&&range.head===line.to)return leaveEmptyBlock(view,line);
  const match=/^((?: {0,3}(?:>[ \t]+)+)?\s*)([-+*]|\d+[.)])\s+(?:\[([ xX])\]\s*)?/.exec(line.text);
  if(!match||range.head<line.from+match[0].length)return false;
  if(!line.text.slice(match[0].length).trim()){
    if(/^\s*>/.test(match[1])){const keep=/^ {0,3}(?:>[ \t]+)+/.exec(match[1])[0];view.dispatch({changes:{from:line.from,to:line.to,insert:keep},selection:{anchor:line.from+keep.length},scrollIntoView:true,userEvent:'input'});return true;}
    return leaveEmptyBlock(view,line);
  }
  let marker=match[2];if(/^\d/.test(marker))marker=String(parseInt(marker,10)+1)+marker.slice(-1);
  const insert='\n'+match[1]+marker+' '+(match[3]!==undefined?'[ ] ':'');
  view.dispatch(view.state.replaceSelection(insert),{scrollIntoView:true,userEvent:'input'});return true;
}
function leaveEmptyBlock(view,line) {
  const doc=view.state.doc,next=line.number<doc.lines?doc.line(line.number+1):null;
  view.dispatch({changes:{from:line.from,to:line.to,insert:next&&next.text.trim()?'\n':''},selection:{anchor:line.from},scrollIntoView:true,userEvent:'input'});
  return true;
}
function separatorEnter(view) {
  const {state}=view,range=state.selection.main;
  if(!range.empty||state.selection.ranges.length!==1||inCode(state,range.head))return false;
  const line=state.doc.lineAt(range.head);
  if(line.text.trim()||line.number+1>=state.doc.lines)return false;
  const next=state.doc.line(line.number+1);
  if(next.text.trim()||!state.doc.line(line.number+2).text.trim()||literalCodeLine(state,state.doc.line(line.number+2)))return false;
  view.dispatch({changes:[{from:line.from,insert:state.doc.sliceString(next.from,next.to+1)},{from:next.from,to:next.to+1}],selection:{anchor:line.from+next.length+1},scrollIntoView:true,userEvent:'input'});
  return true;
}
function plainTextLine(state,line) {
  return !voidLine(line)&&!literalCodeLine(state,line)&&!hiddenSourceLine(state,line)&&!dividerLine(state,line)&&!/^\s*(?:\||\$\$|<|!\[|```|~~~)/.test(line.text);
}
function joinAcrossSeparator(view,forward) {
  const {state}=view,range=state.selection.main;
  if(state.readOnly||state.selection.ranges.length!==1||!range.empty)return false;
  const line=state.doc.lineAt(range.head);
  if(!plainTextLine(state,line)||range.head!==(forward?line.to:line.from))return false;
  const dir=forward?1:-1;let n=line.number+dir;
  while(n>=1&&n<=state.doc.lines&&voidLine(state.doc.line(n))&&!keptBlank(state,state.doc.line(n))&&!editableBlank(state,state.doc.line(n)))n+=dir;
  if(n<1||n>state.doc.lines||Math.abs(n-line.number)<2)return false;
  const other=state.doc.line(n);
  if(!plainTextLine(state,other))return false;
  if(forward){const end=visiblePrefixEnd(state,other.from)??other.from;view.dispatch({changes:{from:line.to,to:end},selection:{anchor:line.to},scrollIntoView:true,userEvent:'delete.forward'});}
  else view.dispatch({changes:{from:other.to,to:line.from},selection:{anchor:other.to},scrollIntoView:true,userEvent:'delete.backward'});
  return true;
}
function codeBlockEdge(view,forward) {
  const {state}=view,range=state.selection.main;
  if(state.readOnly||state.selection.ranges.length!==1||!range.empty)return false;
  const tree=ensureSyntaxTree(state,Math.min(state.doc.length,range.head+16384),35)||syntaxTree(state);
  const fencedAt=(pos,side)=>{for(let node=tree.resolveInner(pos,side);node;node=node.parent)if(node.name==='FencedCode')return node;return null;};
  const line=state.doc.lineAt(range.head);
  let block=fencedAt(range.head,forward?-1:1);
  if(!block){
    if(!forward&&range.head===line.from&&line.number>1){
      const prev=state.doc.line(line.number-1),adj=hiddenSourceLine(state,prev)?fencedAt(prev.from,1):null;
      if(!adj)return false;
      const first=state.doc.lineAt(adj.from),last=state.doc.lineAt(adj.to),close=adj.lastChild;
      if(close?.name!=='CodeMark'||state.doc.lineAt(close.from).number!==last.number||last.number!==prev.number||last.number<=first.number)return false;
      if(last.number===first.number+1){
        view.dispatch({changes:{from:first.from,to:line.from},selection:{anchor:first.from},scrollIntoView:true,userEvent:'delete.backward'});
        return true;
      }
      view.dispatch({selection:EditorSelection.cursor(state.doc.line(last.number-1).to),scrollIntoView:true,userEvent:'select'});
      return true;
    }
    if(forward&&range.head===line.to&&line.number<state.doc.lines){
      const next=state.doc.line(line.number+1),adj=hiddenSourceLine(state,next)?fencedAt(next.from,1):null;
      if(!adj)return false;
      const first=state.doc.lineAt(adj.from),last=state.doc.lineAt(adj.to),close=adj.lastChild;
      if(first.number!==next.number||close?.name!=='CodeMark'||state.doc.lineAt(close.from).number!==last.number||last.number<=first.number)return false;
      if(last.number===first.number+1){
        const hasBelow=last.number<state.doc.lines;
        view.dispatch({changes:{from:hasBelow?next.from:line.to,to:hasBelow?last.to+1:last.to},selection:{anchor:line.to},scrollIntoView:true,userEvent:'delete.forward'});
        return true;
      }
      view.dispatch({selection:EditorSelection.cursor(state.doc.line(first.number+1).from),scrollIntoView:true,userEvent:'select'});
      return true;
    }
    return false;
  }
  const first=state.doc.lineAt(block.from),last=state.doc.lineAt(block.to),close=block.lastChild;
  if(close?.name!=='CodeMark'||state.doc.lineAt(close.from).number!==last.number||last.number<=first.number)return false;
  const edge=forward?line.number===last.number-1&&range.head===line.to:line.number===first.number+1&&range.head===line.from;
  if(!edge)return false;
  if(state.doc.sliceString(state.doc.line(first.number+1).from,state.doc.line(last.number-1).to).trim())return true;
  const from=first.number>1&&voidLine(state.doc.line(first.number-1))?first.from-1:first.from;
  view.dispatch({changes:{from,to:last.to},selection:{anchor:from},scrollIntoView:true,userEvent:forward?'delete.forward':'delete.backward'});
  return true;
}
function enterAbove(view) {
  if(completionStatus(view.state)==='active')return false;
  const {state}=view,range=state.selection.main;
  if(state.readOnly||state.selection.ranges.length!==1||!range.empty||view.composing)return false;
  const line=state.doc.lineAt(range.head);
  if(!plainTextLine(state,line)||inCode(state,range.head)||calloutHeader.test(line.text))return false;
  const start=visiblePrefixEnd(state,line.from)??line.from;
  if((range.head!==start&&range.head!==syntaxAfter(state,start))||!line.text.slice(start-line.from).trim())return false;
  const item=/^(\s*)([-+*]|\d+[.)])\s+(\[[ xX]\]\s*)?/.exec(line.text),quote=/^ {0,3}(?:>[ \t]+)+/.exec(line.text);
  let k=0;while(line.number-k>1&&voidLine(state.doc.line(line.number-k-1)))k++;
  const insert=item?item[1]+item[2]+' '+(item[3]!==undefined?'[ ] ':'')+'\n':quote?quote[0]+'\n':'\n'.repeat(k?1:2);
  if(!item&&!quote&&k&&start===line.from) {
    if(range.head===line.from)return false;
    view.dispatch({changes:{from:line.from,insert:'\n'},selection:{anchor:range.head+1},scrollIntoView:true,userEvent:'input'});
    return true;
  }
  view.dispatch({changes:{from:line.from,insert},selection:{anchor:range.head+insert.length},scrollIntoView:true,userEvent:'input'});
  return true;
}
function formatSpans(state,pos) {
  const spans=[];
  const line=state.doc.lineAt(pos);
  state.field(boldDelimiterField).between(line.from,line.to,(from,to,decoration)=>{const spec=decoration.spec;if(spec.bodyFrom!==undefined&&spec.boldFrom<=pos&&spec.boldTo>=pos&&!spans.some(span=>span.boldFrom===spec.boldFrom))spans.push(spec);});
  return spans.sort((a,b)=>a.boldFrom-b.boldFrom||b.boldTo-a.boldTo);
}
function splitFormatting(view) {
  if(completionStatus(view.state)==='active')return false;
  const {state}=view,range=state.selection.main;
  if(state.readOnly||state.selection.ranges.length!==1||!range.empty||view.composing||inCode(state,range.head)||inTable(state,range.head))return false;
  const line=state.doc.lineAt(range.head);
  if(/^\s*(?:[-+*]|\d+[.)])\s/.test(line.text)||/^ {0,3}>/.test(line.text))return false;
  const spans=formatSpans(state,range.head).filter(span=>span.boldFrom>=line.from&&span.boldTo<=line.to);
  if(!spans.length)return false;
  const visible=(from,to)=>/[^*_~`=\s]/.test(state.sliceDoc(from,to));
  let pos=range.head;
  for(const span of [...spans].reverse()) {
    if(pos<span.boldFrom||pos>span.boldTo)continue;
    if(!visible(span.bodyFrom,pos))pos=span.boldFrom;
    else if(!visible(pos,span.bodyTo))pos=span.boldTo;
  }
  const open=spans.filter(span=>pos>span.boldFrom&&pos<span.boldTo);
  const close=[...open].reverse().map(span=>state.sliceDoc(span.bodyTo,span.boldTo)).join(''),reopen=open.map(span=>state.sliceDoc(span.boldFrom,span.bodyFrom)).join('');
  const insert=close+'\n'+reopen,anchor=pos<range.head&&!open.length?range.head+1:pos+insert.length;
  view.dispatch({changes:{from:pos,insert},selection:{anchor},scrollIntoView:true,userEvent:'input'});
  return true;
}
function simpleListBackspace(view) {
  const {state}=view,range=state.selection.main;if(state.readOnly||!range.empty||state.selection.ranges.length!==1)return false;
  if(inCode(state,range.head))return false;
  const line=state.doc.lineAt(range.head),match=/^((?: {0,3}(?:>[ \t]+)+)?\s*)(?:[-+*]|\d+[.)])\s+(?:\[[ xX]\]\s*)?/.exec(line.text);
  if(!match)return false;
  const prefixEnd=line.from+match[0].length;
  if(range.head>syntaxAfter(state,prefixEnd))return false;
  const anchor=line.from+match[1].length+Math.max(0,range.head-prefixEnd);
  view.dispatch({changes:{from:line.from,to:prefixEnd,insert:match[1]},selection:{anchor},userEvent:'delete.backward'});return true;
}
function inCode(state,pos){for(let node=syntaxTree(state).resolveInner(pos,-1);node;node=node.parent)if(node.name==='FencedCode'||node.name==='CodeBlock')return true;return false;}
function inTable(state,pos){for(let node=syntaxTree(state).resolveInner(pos,-1);node;node=node.parent)if(node.name==='Table')return true;return false;}
function extensions() {
  const commentsExt=comments({post,path:()=>metadata.currentPath,documentID:()=>metadata.documentID}),commentsPlugin=commentsExt.find(ext=>ext instanceof ViewPlugin);
  return [
  boundaryCaretFilter,EditorView.scrollMargins.of(view=>{const height=view.scrollDOM.clientHeight;return {top:Math.min(56,height*.08),bottom:Math.min(96,height*.12)};}),history(),drawSelection({drawRangeCursor:false}),EditorView.lineWrapping,markdown({extensions:[GFM,cjkEmphasis,frontMatterExt],codeLanguages}),codeHighlight,syntaxHighlighting(defaultHighlightStyle),folding,windowField,windowTracker,boldDelimiterField,inputBlankField,tableWidthField,codePrefs,commentsExt,...(commentsPlugin?[commentsPluginFacet.of(commentsPlugin)]:[]),liveField,dividerCaret,tableSelectionFilter,tableColumnResize,tableAddControls,formatSelectionFilter,listClickFilter,leftBlankFilter,emptiedLineFilter,blankSelectionFilter,blockPrefixReplaceFilter,blankTypingFilter,blankTypingComposition,
  slashCommands({image:()=>post({type:'pickImage',currentPath:metadata.currentPath}),template:()=>post({type:'openCommands',query:'template:',currentPath:metadata.currentPath})}),tablePaste,editorExtras(post,()=>metadata.currentPath),formatToolbar(),touchInput(post),compositionEndWatcher,Prec.highest(keymap.of([{key:'Enter',run:view=>editSelectedBlock(view)||enterAbove(view)||splitFormatting(view)},{key:'Mod-a',run:selectBodyAll}])),markdownInput(),
  localization.of(localeExtensions()),
  editability.of([EditorView.editable.of(metadata.editable),EditorState.readOnly.of(!metadata.editable)]),
  keymap.of([...tableKeymap,{key:'ArrowLeft',run:view=>beforeBlockPrefix(view)||stepCaret(view,false,false),shift:view=>stepCaret(view,false,true)},{key:'ArrowRight',run:view=>stepCaret(view,true,false),shift:view=>stepCaret(view,true,true)},{key:'ArrowUp',run:view=>intoTitle(view)||verticalStep(view,false,false),shift:view=>verticalStep(view,false,true)},{key:'ArrowDown',run:view=>verticalStep(view,true,false),shift:view=>verticalStep(view,true,true)},{key:'Enter',run:view=>simpleListEnter(view)||separatorEnter(view)},{key:'Backspace',run:simpleListBackspace},...markdownKeymap,...defaultKeymap.filter(binding=>binding.key!=='Mod-['&&binding.key!=='Mod-]'),...historyKeymap,indentWithTab]),
  EditorView.updateListener.of(update=>{
    if(update.docChanged||update.viewportChanged||update.geometryChanged||update.transactions.some(tr=>tr.effects.some(e=>e.is(codePrefEffect))))scheduleCodeWidths();
    if(!applyingExternal&&(update.selectionSet||update.docChanged))scheduleCodeCaretVisible();
    if(applyingExternal)return;
    if(update.docChanged){let nearTop=false;for(const tr of update.transactions)if(tr.docChanged){applyRawChanges(tr);revision++;tr.changes.iterChangedRanges(from=>{if(from<650)nearTop=true;});}lastSource=rawSource;if(nearTop)paintDateStamp(rawSource);const selection=update.state.selection.main;post({type:'change',text:rawSource,currentPath:metadata.currentPath,revision,selectionAnchor:selection.anchor,selectionHead:selection.head});}
    if(pendingDiskRefresh&&!update.view.composing&&update.transactions.some(tr=>tr.effects.some(e=>e.is(compositionDone)))){
      const pending=pendingDiskRefresh;pendingDiskRefresh=null;
      queueMicrotask(()=>{
        if(view.composing||pending.path!==metadata.currentPath||pending.documentID!==metadata.documentID)return;
        if(pending.base===rawSource)refreshFromDisk(pending.text);
        else post({type:'refreshMergeNeeded',currentPath:metadata.currentPath,documentID:metadata.documentID});
      });
    }
  }),
  EditorView.domEventHandlers({paste(event){const data=event.clipboardData;if(!metadata.editable||!data||!(data.files?.length||[...data.types].includes('Files')))return false;event.preventDefault();post({type:'paste',currentPath:metadata.currentPath});return true;}}),
  EditorView.domEventHandlers({click(event,view){
    const link=event.target.closest?.('[data-live-target]');
    if(link&&(view.state.selection.main.empty||event.metaKey||event.ctrlKey||!metadata.editable)){event.preventDefault();navigate(link.dataset.liveTarget);return true;}
    return false;
  }})
];}
let codeWidthFrame=0,codeCaretFrame=0,lastContentWidth=0;
const view=new EditorView({state:EditorState.create({doc:'',extensions:extensions()}),parent:document.getElementById('editor')});
function animatePageTurn(){
  for(const el of [dateStamp,titleBlock,view.contentDOM]){
    if(!el||el.hidden)continue;
    el.classList.remove('cm-page-enter');
    void el.offsetWidth;
    el.classList.add('cm-page-enter');
  }
}
function syncCodeWidths(){
  const children=view.contentDOM.children,groups=[];
  let current=null;
  for(let i=0;i<children.length;i++){
    const el=children[i];
    if(el.classList?.contains('cm-code-line')&&!el.classList.contains('cm-code-wrap')){
      if(!current){current=[];groups.push(current);}
      current.push(el);
    }else{
      if(el.classList?.contains('cm-code-overflow')){el.classList.remove('cm-code-overflow');el.style.removeProperty('--code-w');}
      current=null;
    }
  }
  if(!groups.length)return;
  const savedLefts=groups.map(group=>{
    let saved=0;
    for(const el of group)if(el.scrollLeft>saved)saved=el.scrollLeft;
    return saved;
  });
  for(const group of groups)for(const el of group){el.classList.remove('cm-code-overflow');el.style.removeProperty('--code-w');}
  const metrics=groups.map(group=>{
    let maxW=0,clientW=0;
    for(const el of group){
      if(!clientW)clientW=el.clientWidth;
      if(el.scrollWidth>maxW)maxW=el.scrollWidth;
    }
    return {maxW,clientW};
  });
  for(let g=0;g<groups.length;g++){
    const group=groups[g],saved=savedLefts[g],{maxW,clientW}=metrics[g],overflow=maxW>clientW+1;
    if(overflow){
      const target=(maxW+16)+'px';
      for(const el of group){el.style.setProperty('--code-w',target);el.classList.add('cm-code-overflow');}
      if(saved>0){
        const limit=Math.max(0,maxW+16-clientW),left=Math.min(saved,limit);
        for(const el of group){if(el.scrollLeft!==left){el.scrollLeft=left;el.cmSyncLeft=el.scrollLeft;}}
      }
    }else if(saved>0){
      for(const el of group){if(el.scrollLeft!==0){el.scrollLeft=0;el.cmSyncLeft=el.scrollLeft;}}
    }
  }
}
function scheduleCodeWidths(){
  if(codeWidthFrame)return;
  codeWidthFrame=requestAnimationFrame(()=>{codeWidthFrame=0;syncCodeWidths();});
}
function scheduleCodeCaretVisible(){
  if(codeCaretFrame)return;
  codeCaretFrame=requestAnimationFrame(()=>{codeCaretFrame=0;keepCodeCaretVisible();});
}
function keepCodeCaretVisible(){
  if(!view.hasFocus)return;
  const head=view.state.selection.main.head;
  const dom=view.domAtPos(head).node;
  const line=(dom.nodeType===1?dom:dom.parentElement)?.closest?.('.cm-code-line');
  if(!line||line.classList.contains('cm-code-wrap'))return;
  if(!line.classList.contains('cm-code-overflow')&&line.scrollWidth>line.clientWidth+1)syncCodeWidths();
  if(!line.classList.contains('cm-code-overflow'))return;
  const coords=view.coordsAtPos(head);
  if(!coords)return;
  const rect=line.getBoundingClientRect();
  if(rect.width<=68)return;
  const leftEdge=rect.left+52,rightEdge=rect.right-20;
  let delta=0;
  if(coords.left<leftEdge)delta=coords.left-leftEdge;
  else if(coords.right>rightEdge)delta=coords.right-rightEdge;
  if(!delta)return;
  const max=Math.max(0,line.scrollWidth-line.clientWidth),next=Math.max(0,Math.min(max,line.scrollLeft+delta));
  for(const el of codeGroupOf(line)){if(el.scrollLeft!==next){el.scrollLeft=next;el.cmSyncLeft=el.scrollLeft;}}
}
function codeGroupOf(line){
  const group=[line];
  for(let el=line.previousElementSibling;el?.classList.contains('cm-code-line');el=el.previousElementSibling)group.push(el);
  for(let el=line.nextElementSibling;el?.classList.contains('cm-code-line');el=el.nextElementSibling)group.push(el);
  return group;
}
function tableGroupOf(row){
  const group=[row];
  for(let el=row.previousElementSibling;el?.classList.contains('cm-table-row');el=el.previousElementSibling)group.push(el);
  for(let el=row.nextElementSibling;el?.classList.contains('cm-table-row');el=el.nextElementSibling)group.push(el);
  return group;
}
view.contentDOM.addEventListener('wheel',event=>{
  const wideRow=event.target?.closest?.('.cm-table-row.cm-table-bleed,.cm-table-row.cm-table-wide');
  if(wideRow&&wideRow.scrollWidth>wideRow.clientWidth+1){
    const scale=event.deltaMode===1?16:1,dx=(event.deltaX||(event.shiftKey?event.deltaY:0))*scale;
    if(dx&&(event.shiftKey||Math.abs(dx)>=Math.abs(event.deltaY*scale))){
      event.preventDefault();
      const max=Math.max(0,wideRow.scrollWidth-wideRow.clientWidth),next=Math.max(0,Math.min(max,wideRow.scrollLeft+dx));
      for(const el of tableGroupOf(wideRow)){if(el.scrollLeft!==next){el.scrollLeft=next;el.cmSyncLeft=el.scrollLeft;}}
      return;
    }
  }
  const line=event.target?.closest?.('.cm-code-line');
  if(!line||line.classList.contains('cm-code-wrap'))return;
  if(!line.classList.contains('cm-code-overflow')&&line.scrollWidth>line.clientWidth+1)syncCodeWidths();
  if(!line.classList.contains('cm-code-overflow'))return;
  const scale=event.deltaMode===1?16:1;
  const dx=(event.deltaX||(event.shiftKey?event.deltaY:0))*scale;
  if(!dx||(!event.shiftKey&&Math.abs(dx)<Math.abs(event.deltaY*scale)*0.55))return;
  event.preventDefault();
  const max=Math.max(0,line.scrollWidth-line.clientWidth),next=Math.max(0,Math.min(max,line.scrollLeft+dx));
  for(const el of codeGroupOf(line)){if(el.scrollLeft!==next){el.scrollLeft=next;el.cmSyncLeft=el.scrollLeft;}}
},{passive:false});
view.contentDOM.addEventListener('scroll',event=>{
  const target=event.target;
  if(target?.classList?.contains('cm-table-bleed')||target?.classList?.contains('cm-table-wide')){
    if(target.cmSyncLeft!==undefined&&Math.abs(target.scrollLeft-target.cmSyncLeft)<1){target.cmSyncLeft=undefined;return;}
    target.cmSyncLeft=undefined;
    const max=Math.max(0,target.scrollWidth-target.clientWidth),left=Math.max(0,Math.min(max,target.scrollLeft));
    for(const el of tableGroupOf(target)){if(el!==target&&el.scrollLeft!==left){el.scrollLeft=left;el.cmSyncLeft=el.scrollLeft;}}
    return;
  }
  const line=target;if(!line.classList?.contains('cm-code-line'))return;
  if(line.cmSyncLeft!==undefined&&Math.abs(line.scrollLeft-line.cmSyncLeft)<1){line.cmSyncLeft=undefined;return;}
  line.cmSyncLeft=undefined;
  const max=Math.max(0,line.scrollWidth-line.clientWidth),left=Math.max(0,Math.min(max,line.scrollLeft));
  if(line.scrollLeft!==left){line.scrollLeft=left;line.cmSyncLeft=line.scrollLeft;}
  for(const el of codeGroupOf(line)){if(el!==line&&el.scrollLeft!==left){el.scrollLeft=left;el.cmSyncLeft=el.scrollLeft;}}
},true);
new ResizeObserver(()=>{const w=view.contentDOM.clientWidth;if(w!==lastContentWidth){lastContentWidth=w;scheduleCodeWidths();}schedulePageScroll();}).observe(view.contentDOM);
let pageScrollRAF=0,lastPageScrollTop=-1,lastPageScrollHeight=-1;
function emitPageScroll(){
  pageScrollRAF=0;
  const top=Math.round(view.scrollDOM.scrollTop*2)/2,height=Math.round(view.scrollDOM.scrollHeight);
  if(top===lastPageScrollTop&&height===lastPageScrollHeight)return;
  lastPageScrollTop=top;lastPageScrollHeight=height;
  post({type:'pageScroll',top,height});
}
function schedulePageScroll(){if(!pageScrollRAF)pageScrollRAF=requestAnimationFrame(emitPageScroll);}
view.scrollDOM.addEventListener('scroll',schedulePageScroll,{passive:true});
document.fonts?.ready?.then(scheduleCodeWidths);
view.scrollDOM.insertBefore(dateStamp,view.contentDOM);
view.scrollDOM.insertBefore(titleBlock,view.contentDOM);
configureRichText({post,uiText,currentPath:()=>metadata.currentPath,headings:headingStarts});
const headerObserver=new ResizeObserver(syncHeaderHeight);
headerObserver.observe(dateStamp);
headerObserver.observe(titleBlock);
window.acdianEditor=view;
window.acdianFind=replace=>findInPage(view,!!replace);
window.acdianFindText=text=>findText(view,String(text||''));
document.addEventListener('contextmenu',event=>event.preventDefault());
view.contentDOM.addEventListener('mousedown',()=>document.documentElement.classList.add('cm-mouse-selecting'));
window.addEventListener('mouseup',()=>document.documentElement.classList.remove('cm-mouse-selecting'),true);
installTouchCommands(view);
const sessions=new Map(),recentPages=new Map(),sessionLimit=12,recentLimit=8,sessionTextLimit=40_000_000;
let pendingPlace=null;
function scrollPlace(){if(pendingPlace)return pendingPlace;const target=view.scrollSnapshot().value;return{pos:target.range.head,offset:target.yMargin};}
function scrollTo(place){
  pendingPlace=null;
  if(!place||!Number.isFinite(place.pos)||!Number.isFinite(place.offset))return [];
  pendingPlace={pos:place.pos,offset:place.offset};view.requestMeasure({read(){pendingPlace=null;}});
  const snapshot=view.scrollSnapshot();
  return snapshot.type.of(new snapshot.value.constructor(EditorSelection.cursor(Math.max(0,Math.min(place.pos,view.state.doc.length))),'start','start',place.offset,0,true));
}
const editorSettings=()=>JSON.stringify([metadata.editable,metadata.language]);
const isDraftPath=path=>!path||path.split('/').pop().startsWith('.');
function stashSession(tabID,path){
  if(!tabID)return;
  const entry={state:view.state,path,rawSource,lineBreak,rawSnapshots:new Map(),scroll:scrollPlace(),settings:editorSettings()};
  sessions.delete(tabID);
  sessions.set(tabID,entry);
  let total=0;for(const session of sessions.values())total+=session.rawSource.length;
  for(const [id,session] of sessions){if(sessions.size<=sessionLimit&&total<=sessionTextLimit)break;if(id===tabID)continue;sessions.delete(id);total-=session.rawSource.length;}
  if(!isDraftPath(path)&&rawSource.length<4_000_000) {
    recentPages.delete(path);
    recentPages.set(path,entry);
    while(recentPages.size>recentLimit)recentPages.delete(recentPages.keys().next().value);
  }
}
function installDocument(text,remembered,savedComments) {
  const tabSession=sessions.get(metadata.tabID);
  sessions.delete(metadata.tabID);
  const pathSession=metadata.tabID&&!isDraftPath(metadata.currentPath)?recentPages.get(metadata.currentPath):null;
  if(pathSession)recentPages.delete(metadata.currentPath);
  const session=(tabSession&&tabSession.path===metadata.currentPath&&tabSession.rawSource===text)?tabSession:(pathSession&&pathSession.path===metadata.currentPath&&pathSession.rawSource===text)?pathSession:null;
  applyingExternal=true;
  if(session) {
    ({rawSource,lineBreak,rawSnapshots}=session);
    view.setState(session.state);
    const fm=frontMatterInfo(view.state.doc),sel=view.state.selection.main;
    const fixSel=fm&&fm.onlyDate&&sel.empty&&sel.head<fm.bodyPos?EditorSelection.cursor(fm.bodyPos):undefined;
    const reconfigure=session.settings===editorSettings()&&session.state.facet(EditorView.editable)===metadata.editable?[]:[editability.reconfigure([EditorView.editable.of(metadata.editable),EditorState.readOnly.of(!metadata.editable)]),localization.reconfigure(localeExtensions())];
    const commentEffects=typeof savedComments==='string'?[reloadComments(view.state,savedComments)]:[];
    view.dispatch({selection:fixSel,effects:[...reconfigure,...commentEffects,scrollTo(session.scroll)].flat(),annotations:Transaction.addToHistory.of(false)});
  } else {
    rawSource=text;lineBreak=rawSource.includes('\r\n')?'\r\n':rawSource.includes('\r')?'\r':'\n';rawSnapshots=new Map([[canonical(rawSource),rawSource]]);
    const nextDoc=canonical(rawSource);
    const tempState=EditorState.create({doc:nextDoc,extensions:extensions()});
    const minPos=firstVisiblePos(tempState.doc);
    view.setState(tempState);
    const folded=startFolded(view.state);if(folded.length)view.dispatch({effects:folded});
    if(typeof savedComments==='string'&&savedComments)view.dispatch({effects:loadComments(view.state,savedComments)});
    const place=tabSession&&tabSession.path===metadata.currentPath?{anchor:tabSession.state.selection.main.anchor,head:tabSession.state.selection.main.head,scroll:tabSession.scroll}:remembered;
    const length=view.state.doc.length,clamp=value=>Number.isFinite(value)?Math.max(0,Math.min(value,length)):minPos;
    const fm=frontMatterInfo(view.state.doc);
    let nextSel=EditorSelection.cursor(minPos);
    if(place){
      const a=clamp(place.anchor),h=clamp(place.head);
      nextSel=fm&&fm.onlyDate&&a===h&&a<minPos?EditorSelection.cursor(minPos):EditorSelection.single(a,h);
    }
    view.dispatch({selection:nextSel,effects:scrollTo(place?.scroll)});
  }
  applyingExternal=false;
  lastSource=rawSource;revision=0;
  paintDateStamp(rawSource);
  reportedHeading=null;requestAnimationFrame(followHeading);
  scheduleCodeWidths();
  setTimeout(scheduleCodeWidths,60);
}
function refreshFromDisk(text,base) {
  if(view.composing){pendingDiskRefresh={text,base:base??rawSource,path:metadata.currentPath,documentID:metadata.documentID};return;}
  pendingDiskRefresh=null;
  const next=canonical(text),current=view.state.doc.toString();
  applyingExternal=true;
  if(next!==current)view.dispatch({changes:lineChanges(current,next),annotations:Transaction.addToHistory.of(false)});
  applyingExternal=false;
  rawSource=text;lineBreak=rawSource.includes('\r\n')?'\r\n':rawSource.includes('\r')?'\r':'\n';rawSnapshots=new Map([[canonical(rawSource),rawSource]]);lastSource=rawSource;
  paintDateStamp(rawSource);
  scheduleCodeWidths();
}
function lineChanges(a,b) {
  const A=a.split('\n'),B=b.split('\n');
  let top=0;while(top<A.length&&top<B.length&&A[top]===B[top])top++;
  let bottom=0;while(bottom<A.length-top&&bottom<B.length-top&&A[A.length-1-bottom]===B[B.length-1-bottom])bottom++;
  const n=A.length-top-bottom,m=B.length-top-bottom,offsets=[0];
  for(const line of A)offsets.push(offsets[offsets.length-1]+line.length+1);
  const span=(i0,i1,j0,j1)=>{
    const from=offsets[i0],to=i1>i0?offsets[i1]-1:from,insert=B.slice(j0,j1).join('\n');
    if(i1===i0)return i0<A.length?{from,insert:insert+'\n'}:{from:from-1,insert:'\n'+insert};
    if(j1===j0)return i1<A.length?{from,to:offsets[i1]}:{from:Math.max(0,from-1),to};
    return {from,to,insert};
  };
  if(!n||!m||n*m>4e6)return [span(top,top+n,top,top+m)];
  const L=new Uint32Array((n+1)*(m+1)),w=m+1;
  for(let i=n-1;i>=0;i--)for(let j=m-1;j>=0;j--)L[i*w+j]=A[top+i]===B[top+j]?L[(i+1)*w+j+1]+1:Math.max(L[(i+1)*w+j],L[i*w+j+1]);
  const changes=[];let i=0,j=0,si=0,sj=0;
  const flush=()=>{if(i>si||j>sj)changes.push(span(top+si,top+i,top+sj,top+j));};
  while(i<n||j<m){
    if(i<n&&j<m&&A[top+i]===B[top+j]){flush();i++;j++;si=i;sj=j;}
    else if(j>=m||i<n&&L[(i+1)*w+j]>=L[i*w+j+1])i++;
    else j++;
  }
  flush();
  return changes;
}
window.acdianSetDocument=payload=>{
  const previousPath=metadata.currentPath,previousToken=metadata.resetToken,previousDocument=metadata.documentID,previousTab=metadata.tabID;
  const renamed=typeof payload.documentID==='string'&&payload.documentID&&payload.documentID===previousDocument&&typeof payload.currentPath==='string'&&payload.currentPath!==previousPath;
  const switchingDoc=(typeof payload.documentID==='string'&&payload.documentID!==previousDocument)||(!renamed&&typeof payload.currentPath==='string'&&payload.currentPath!==previousPath);
  if(renamed){
    metadata.currentPath=payload.currentPath;
    const cp=view.state.facet(commentsPluginFacet);
    if(cp){const plugin=view.plugin(cp);plugin?.setPath?.(payload.currentPath);plugin?.save?.();}
  } else if(switchingDoc){
    closeFloatingOverlays();
    const cp=view.state.facet(commentsPluginFacet);
    if(cp){const plugin=view.plugin(cp);plugin?.commitActiveEdit?.();plugin?.save?.();}
    pendingDiskRefresh=null;
  }
  if(typeof payload.currentPath==='string')metadata.currentPath=payload.currentPath;
  if(typeof payload.documentID==='string')metadata.documentID=payload.documentID;
  if(typeof payload.tabID==='string')metadata.tabID=payload.tabID;
  if(typeof payload.title==='string'){metadata.title=payload.title;document.title=payload.title||'ACdian';}
  if(typeof payload.pageTitle==='string')metadata.pageTitle=payload.pageTitle;
  if(typeof payload.draft==='boolean')document.documentElement.classList.toggle('draft-page',payload.draft);
  if(payload.appearance==='light'||payload.appearance==='dark'){document.documentElement.classList.toggle('light',payload.appearance==='light');document.querySelector('meta[name="color-scheme"]')?.setAttribute('content',payload.appearance);}
  if(typeof payload.editable==='boolean')metadata.editable=payload.editable;
  if(typeof payload.language==='string')metadata.language=normalizeLanguage(payload.language);
  const hasText=typeof payload.text==='string';
  const noteSample=(metadata.pageTitle||'')+'\n'+(hasText?payload.text:rawSource).slice(0,2000);
  document.documentElement.lang=/[\u4e00-\u9fff]/.test(noteSample)?'zh-Hans':metadata.language;
  document.getElementById('editor').setAttribute('aria-label',messagesForLanguage(metadata.language).editorLabel);
  if('resetToken'in payload)metadata.resetToken=payload.resetToken;
  if(Number.isFinite(payload.fontSize))document.documentElement.style.setProperty('--editor-font-size',Math.max(12,Math.min(28,payload.fontSize))+'px');
  refreshMeasureFamily();
  if(typeof payload.widePage==='boolean')document.documentElement.classList.toggle('wide-page',payload.widePage);
  const filesUpdated=updateVaultFiles(payload.files);
  const switched=previousDocument!==metadata.documentID;
  showTitle(switched);
  if(switched&&document.activeElement===titleBlock)titleBlock.blur();
  if(switched&&previousDocument)stashSession(previousTab,previousPath);
  if(Array.isArray(payload.openTabs))for(const id of [...sessions.keys()])if(!payload.openTabs.includes(id))sessions.delete(id);
  if(hasText&&payload.refresh&&!switched&&previousPath===metadata.currentPath){if(payload.refresh.base===rawSource)refreshFromDisk(payload.text,payload.refresh.base);else if(view.composing)pendingDiskRefresh={text:payload.text,base:payload.refresh.base,path:metadata.currentPath,documentID:metadata.documentID};else post({type:'refreshMergeNeeded',currentPath:metadata.currentPath,documentID:metadata.documentID});if(filesUpdated)view.dispatch({effects:vaultFilesEffect.of(null)});}
  else if(hasText&&(switched||payload.text!==rawSource||(!metadata.documentID&&previousPath!==metadata.currentPath)||previousToken!==metadata.resetToken)){pendingDiskRefresh=null;const commentsData=typeof payload.commentsReload==='string'?payload.commentsReload:payload.comments;installDocument(payload.text,switched?payload.view:null,commentsData);if(switched&&previousDocument)animatePageTurn();}
  else view.dispatch({effects:[editability.reconfigure([EditorView.editable.of(metadata.editable),EditorState.readOnly.of(!metadata.editable)]),localization.reconfigure(localeExtensions()),...(filesUpdated?[vaultFilesEffect.of(null)]:[])]});
  paintDateStamp(hasText?payload.text:rawSource);
  if(!switched&&typeof payload.commentsReload==='string')view.dispatch({effects:reloadComments(view.state,payload.commentsReload),annotations:Transaction.addToHistory.of(false)});
  scheduleCodeWidths();
  lastPageScrollTop=-1;lastPageScrollHeight=-1;
  schedulePageScroll();
};
window.acdianGetDocument=()=>{const place=scrollPlace();return{text:rawSource,currentPath:metadata.currentPath,documentID:metadata.documentID,revision,selectionAnchor:view.state.selection.main.anchor,selectionHead:view.state.selection.main.head,scrollPosition:place.pos,scrollOffset:place.offset};};
window.acdianInsertText=(text,insertionID,block)=>{if(insertionID&&insertions.has(insertionID))return true;if(!metadata.editable)return false;const insert=canonical(String(text));
  if(block){
    const {from,to}=view.state.selection.main,doc=view.state.doc,before=from>0&&doc.sliceString(from-1,from)!=='\n'?'\n':'',after=doc.sliceString(to,to+1)==='\n'?'':'\n';
    view.dispatch({changes:{from,to,insert:before+insert+after},selection:{anchor:from+before.length+insert.length+1},scrollIntoView:true});
  } else view.dispatch(view.state.replaceSelection(insert));if(insertionID){insertions.add(insertionID);if(insertions.size>500)insertions.delete(insertions.values().next().value);}view.focus();return true;};
window.acdianDropCaret=(x,y)=>{if(!metadata.editable)return false;const pos=view.posAtCoords({x,y},false);if(pos==null)return false;if(view.state.selection.main.head!==pos||!view.state.selection.main.empty)view.dispatch({selection:{anchor:pos}});if(!view.hasFocus)view.focus();return true;};
window.acdianRefreshTitle=()=>showTitle(true);
window.acdianUndo=()=>undo(view);
window.acdianRedo=()=>redo(view);
function nextFenceState(fence,text){
  const m=/^ {0,3}(`{3,}|~{3,})(.*)$/.exec(text);
  if(!m)return{fence,isFence:false};
  const ch=m[1][0],len=m[1].length,rest=m[2];
  if(!fence){
    if(ch==='`'&&rest.includes('`'))return{fence:null,isFence:false};
    return{fence:{ch,len},isFence:true};
  }
  if(fence.ch===ch&&len>=fence.len&&!/\S/.test(rest))return{fence:null,isFence:true};
  return{fence,isFence:false};
}
window.acdianScrollTo=raw=>{
  const anchor=decode(String(raw||'').replace(/^#/,''));let pos=anchor?0:firstVisiblePos(view.state.doc),found=!anchor;
  const idxMatch=/^heading-index:(\d+)$/.exec(anchor);
  if(idxMatch){
    const targetPos=headingStarts(view.state)[Number(idxMatch[1])];
    if(targetPos!==undefined){pos=targetPos;found=true;}
  }
  const plain=text=>text.replace(/!?\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/g,(m,a,b)=>b||a).replace(/!?\[([^\]]*)\]\([^)]*\)/g,'$1').replace(/[*_`~=]+/g,'').trim().toLowerCase();
  const slug=text=>plain(text).replace(/[^\p{L}\p{N}\s_-]/gu,'').replace(/\s/g,'-');
  const wanted=plain(anchor),seen=new Map();
  for(let n=1,fence=null;n<=view.state.doc.lines&&!found;n++){
    const line=view.state.doc.line(n),step=nextFenceState(fence,line.text);fence=step.fence;
    if(step.isFence||fence)continue;
    const heading=/^ {0,3}#{1,6}[ \t]+(.+?)(?:[ \t]+#+)?$/.exec(line.text);
    if(heading){const base=slug(heading[1]),count=seen.get(base)||0;seen.set(base,count+1);const id=count?base+'-'+count:base;if(plain(heading[1])===wanted||id===anchor.toLowerCase()||id===slug(anchor)){pos=line.from;found=true;}}
    else if(line.text.endsWith(' ^'+anchor.replace(/^\^/,''))){pos=line.from;found=true;}
  }
  if(!found)return false;
  view.dispatch({selection:EditorSelection.cursor(pos)});
  if(!anchor){view.scrollDOM.scrollTop=0;headingFollowPausedUntil=performance.now()+400;reportHeading(-1);return true;}
  const scroller=view.scrollDOM,offset=view.documentTop-scroller.getBoundingClientRect().top+scroller.scrollTop,block=view.lineBlockAt(pos);
  const lineDOM=view.domAtPos(pos).node,element=lineDOM.nodeType===1?lineDOM:lineDOM.parentElement,headingLine=element?.closest?.('.cm-line'),airAbove=headingLine?parseFloat(getComputedStyle(headingLine).paddingTop)||0:0;
  scroller.scrollTop=Math.max(0,offset+block.top+airAbove-Math.min(72,scroller.clientHeight*.12));
  const jumpDoc=view.state.doc;
  requestAnimationFrame(()=>{if(view.state.doc!==jumpDoc)return;const target=view.domAtPos(pos).node,el=(target.nodeType===1?target:target.parentElement)?.closest?.('.cm-line');if(!el)return;el.classList.remove('cm-jump-flash');void el.offsetWidth;el.classList.add('cm-jump-flash');setTimeout(()=>el.classList.remove('cm-jump-flash'),1500);});
  headingFollowPausedUntil=performance.now()+400;reportHeading(headingStarts(view.state).indexOf(pos));
  return true;
};
let headingCache=null,reportedHeading=null,headingFrame=0,headingFollowPausedUntil=0;
function headingStarts(state){
  if(headingCache?.doc===state.doc)return headingCache.list;
  const list=[];let fence=null;
  for(let n=1;n<=state.doc.lines;n++){
    const line=state.doc.line(n),step=nextFenceState(fence,line.text);fence=step.fence;
    if(!step.isFence&&!fence&&/^ {0,3}#{1,6}[ \t]+/.test(line.text))list.push(line.from);
  }
  headingCache={doc:state.doc,list};return list;
}
function reportHeading(index){if(index!==reportedHeading){reportedHeading=index;post({type:'heading',index,currentPath:metadata.currentPath});}}
function followHeading(){
  headingFrame=0;
  if(performance.now()<headingFollowPausedUntil)return;
  const scroller=view.scrollDOM,top=scroller.scrollTop-(view.documentTop-scroller.getBoundingClientRect().top+scroller.scrollTop)+Math.min(120,scroller.clientHeight*.25);
  const list=headingStarts(view.state);let lo=0,hi=list.length-1,index=-1;
  while(lo<=hi){
    const mid=(lo+hi)>>1;
    if(view.lineBlockAt(list[mid]).top<=top){index=mid;lo=mid+1;}
    else hi=mid-1;
  }
  reportHeading(index);
}
view.scrollDOM.addEventListener('scroll',()=>{if(!headingFrame)headingFrame=requestAnimationFrame(followHeading);},{passive:true});
window.acdianLiveEditorTest={wordRanges,simpleListEnter,simpleListBackspace,canonical,rawOffset,isBrokenInternalLink,treeString:()=>syntaxTree(view.state).toString(),keptTabs:()=>[...sessions.keys()],comments:commentsTest,table:tableTest,blocks:{blocksOf,moveBlock,moveCurrentBlock,duplicateBlock,duplicateCurrentBlock}};
post({type:'ready'});
