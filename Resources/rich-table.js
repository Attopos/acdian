import { EditorState, EditorSelection, StateField, StateEffect } from '@codemirror/state';
import { Decoration, EditorView, ViewPlugin, WidgetType } from '@codemirror/view';
import { ensureSyntaxTree, syntaxTree } from '@codemirror/language';
import { uiMessages } from './ui-language.js';

const syntaxClass='cm-table-syntax cm-format-delimiter';
const cache=new WeakMap(),pipeCache=new WeakMap();
const clamp=(value,min,max)=>Math.max(min,Math.min(value,max));
class EmptyCellAnchor extends WidgetType {
  eq(){return true;}
  toDOM(){const s=document.createElement('span');s.className='cm-table-anchor';s.textContent='\u200b';return s;}
}
const emptyCellAnchor=new EmptyCellAnchor();

function parseRow(state,node,header=false) {
  const line=state.doc.lineAt(node.from),text=state.doc.sliceString(node.from,node.to);
  return parseRowText(text,node.from,line,header);
}
function parseRowText(text,from,line,header=false) {
  const pipes=[],escaped=[];
  for(let index=0;index<text.length;index++)if(text[index]==='|') {
    let slashes=0;for(let at=index-1;at>=0&&text[at]==='\\';at--)slashes++;
    if(slashes%2)escaped.push(from+index-1);else pipes.push(index);
  }
  const first=text.search(/\S/),last=text.search(/\s*$/);
  const leading=pipes[0]===first?pipes[0]:null;
  const trailing=pipes.at(-1)===last-1?pipes.at(-1):null;
  const start=leading===null?0:leading+1,end=trailing===null?text.length:trailing;
  const boundaries=pipes.filter(pos=>pos>=start&&pos<end),cells=[];
  let rawStart=start,markStart=leading===null?0:leading;
  for(const rawEnd of [...boundaries,end]) {
    const raw=text.slice(rawStart,rawEnd),left=/^\s*/.exec(raw)[0].length,right=/\s*$/.exec(raw)[0].length;
    const empty=!raw.trim();
    const contentFrom=from+rawStart+(empty?Math.min(1,raw.length):left);
    const contentTo=empty?contentFrom:from+rawEnd-right;
    cells.push({index:cells.length,markFrom:from+markStart,rawFrom:from+rawStart,rawTo:from+rawEnd,contentFrom,contentTo});
    markStart=rawEnd;rawStart=rawEnd+1;
  }
  return {from,to:from+text.length,text,line,header,cells,pipes:pipes.map(pos=>from+pos),escaped,trailing:trailing!==null,
    prefix:line.text.slice(0,from-line.from)};
}
function modelFor(state,node) {
  const rows=[];let separator=null;
  for(let child=node.firstChild;child;child=child.nextSibling) {
    if(child.name==='TableHeader'||child.name==='TableRow')rows.push(parseRow(state,child,child.name==='TableHeader'));
    else if(child.name==='TableDelimiter'&&child.to-child.from>1)separator={from:child.from,to:child.to,line:state.doc.lineAt(child.from)};
  }
  if(!rows.length||!separator)return null;
  const columns=Math.max(...rows.map(row=>row.cells.length));
  const alignment=parseRowText(state.doc.sliceString(separator.from,separator.to),separator.from,separator.line).cells.map(cell=>{
    const value=state.doc.sliceString(cell.rawFrom,cell.rawTo).trim();
    return value.startsWith(':')?(value.endsWith(':')?'center':'left'):(value.endsWith(':')?'right':'left');
  });
  return {from:node.from,to:node.to,rows,separator,columns,alignment,widths:widthsFor(state.doc.sliceString(separator.from,separator.to),columns)};
}
function widthsFor(text,columns) {
  const equal=Array(columns).fill(1/columns);
  if(/\s/.test(text.trim()))return equal;
  const dashes=text.trim().replace(/^\||\|$/g,'').split('|').map(cell=>(cell.match(/-/g)||[]).length);
  if(dashes.length!==columns||dashes.some(count=>!count))return equal;
  const total=dashes.reduce((sum,count)=>sum+count,0);
  return dashes.map(count=>count/total);
}
function separatorText(state,table,widths) {
  const raw=state.doc.sliceString(table.separator.from,table.separator.to).trim().replace(/^\||\|$/g,'').split('|');
  return '|'+widths.map((width,index)=>{
    const cell=(raw[index]||'').trim();
    return (cell.startsWith(':')?':':'')+'-'.repeat(Math.max(3,Math.round(width*100)))+(cell.length>1&&cell.endsWith(':')?':':'');
  }).join('|')+'|';
}
function rowStyle(widths) {
  if(widths.length<=1)return `--table-columns:${widths.length};background-image:none`;
  let at=0;const edges=widths.slice(0,-1).map(width=>at+=width);
  return `--table-columns:${widths.length};background-image:${edges.map(()=>'linear-gradient(var(--table-line),var(--table-line))').join(',')};`+
    `background-size:1px 100%;background-repeat:no-repeat;background-position:${edges.map(edge=>`calc(${(edge*100).toFixed(3)}% + ${(edge-1).toFixed(3)}px) 0`).join(',')}`;
}
function docHasPipe(doc) {
  const cached=pipeCache.get(doc);
  if(cached!==undefined)return cached;
  const iter=doc.iter();
  while(!iter.next().done)if(iter.value.includes('|')){pipeCache.set(doc,true);return true;}
  pipeCache.set(doc,false);
  return false;
}
function tableNodes(tree) {
  if(tree.name==='Table')return [tree];
  const nodes=[];tree.iterate({enter(node){if(node.name==='Table'){nodes.push(node.node);return false;}}});return nodes;
}
function models(state) {
  if(!docHasPipe(state.doc))return [];
  const tree=ensureSyntaxTree(state,state.doc.length,30)||syntaxTree(state),previous=cache.get(state);
  if(previous?.tree===tree)return previous.models;
  const result=tableNodes(tree).map(node=>modelFor(state,node)).filter(Boolean);
  cache.set(state,{tree,models:result});return result;
}
function tableAt(state,pos) {
  if(!docHasPipe(state.doc))return null;
  const clamped=clamp(pos,0,state.doc.length),line=state.doc.lineAt(clamped);
  const tree=ensureSyntaxTree(state,Math.min(state.doc.length,line.to+256),30)||syntaxTree(state);
  for(const side of [1,-1])for(let node=tree.resolveInner(clamped,side);node;node=node.parent)if(node.name==='Table')return modelFor(state,node.node);
  return null;
}
function locate(state,pos,preferredColumn=0,direction=1) {
  const table=tableAt(state,pos);if(!table)return null;
  const line=state.doc.lineAt(clamp(pos,0,state.doc.length));
  let row=table.rows.find(candidate=>candidate.line.number===line.number);
  if(!row&&line.number===table.separator.line.number)row=direction<0?table.rows[0]:(table.rows[1]||table.rows[0]);
  if(!row)return null;
  if(line.number===table.separator.line.number)return {table,row,cell:row.cells[Math.min(preferredColumn,row.cells.length-1)]};
  let cell=row.cells[0],distance=Infinity;
  for(const candidate of row.cells) {
    const next=Math.abs(pos-clamp(pos,candidate.contentFrom,candidate.contentTo));
    if(next<distance){distance=next;cell=candidate;}
  }
  return {table,row,cell};
}

export function tableDecorations(state,tree) {
  if(!docHasPipe(state.doc))return [];
  const result=[];
  const hide=(from,to)=>{if(from<to)result.push(Decoration.mark({class:syntaxClass}).range(from,to));};
  const preview=state.field(tableWidthField,false);
  for(const node of tableNodes(tree)) {
    const table=modelFor(state,node);if(!table)continue;
    const widths=preview?.from===table.from&&preview.widths.length===table.columns?preview.widths:table.widths,style=rowStyle(widths),wide=(table.columns>=4?' cm-table-bleed':'')+(table.columns>=6?' cm-table-wide':'');
    for(const [index,row] of table.rows.entries()) {
      result.push(Decoration.line({class:'cm-table-row'+(row.header?' cm-table-header':'')+(index===0?' cm-table-first':'')+(index===table.rows.length-1?' cm-table-last':'')+wide,
        attributes:{style}}).range(row.line.from));
      for(const cell of row.cells) {
        if(cell.markFrom<cell.rawTo)result.push(Decoration.mark({class:'cm-table-cell',inclusive:true,attributes:{
          'data-table-cell':String(cell.index),
          style:`text-align:${table.alignment[cell.index]||'left'};width:${Math.floor((widths[cell.index]||0)*1e5)/1e3}%`
        }}).range(cell.markFrom,cell.rawTo));
        if(cell.contentFrom===cell.contentTo&&cell.rawFrom<cell.contentFrom){hide(cell.rawFrom,cell.contentFrom-1);result.push(Decoration.mark({class:'cm-table-anchor'}).range(cell.contentFrom-1,cell.contentFrom));}
        else if(cell.contentFrom===cell.contentTo&&cell.rawFrom===cell.contentFrom){result.push(Decoration.widget({widget:emptyCellAnchor,side:-1}).range(cell.contentFrom));}
        else hide(cell.rawFrom,cell.contentFrom);
        hide(cell.contentTo,cell.rawTo);
        for(const range of state.selection.ranges) {
          const from=Math.max(range.from,cell.contentFrom),to=Math.min(range.to,cell.contentTo);
          if(!range.empty&&from<to)result.push(Decoration.mark({class:'cm-selected-text'}).range(from,to));
        }
      }
      for(const pipe of row.pipes)hide(pipe,pipe+1);
      for(const slash of row.escaped)hide(slash,slash+1);
      if(row.from<row.cells[0].markFrom)hide(row.from,row.cells[0].markFrom);
      const trailingStart=row.pipes.at(-1);
      if(row.trailing)hide(trailingStart+1,row.to);
    }
    result.push(Decoration.line({class:'cm-table-row cm-table-separator',attributes:{style:`--table-columns:${table.columns}`}}).range(table.separator.line.from));
    hide(table.separator.line.from,table.separator.line.to);
  }
  return result;
}

export const tableSelectionFilter=EditorState.transactionFilter.of(transaction=>{
  if(transaction.docChanged||!transaction.selection||transaction.newSelection.ranges.length!==1||!transaction.newSelection.main.empty)return transaction;
  const state=transaction.state,pos=transaction.newSelection.main.head;
  const prevHead=transaction.startState.selection.main.head;
  const direction=pos<prevHead?-1:1;
  const old=locate(transaction.startState,prevHead);
  const context=locate(state,pos,old?.cell.index||0,direction);
  if(!context)return transaction;
  const line=state.doc.lineAt(clamp(pos,0,state.doc.length));
  if(line.number===context.table.separator.line.number&&direction>0&&!context.table.rows[1]) {
    const exitPos=context.table.separator.line.number<state.doc.lines?state.doc.line(context.table.separator.line.number+1).from:context.table.rows[0].cells.at(-1).contentTo;
    return exitPos===pos?transaction:[transaction,{selection:EditorSelection.cursor(exitPos),sequential:true}];
  }
  const target=clamp(pos,context.cell.contentFrom,context.cell.contentTo);
  return target===pos?transaction:[transaction,{selection:EditorSelection.cursor(target),sequential:true}];
});

function selectedContext(view) {
  if(view.composing||view.state.selection.ranges.length!==1)return null;
  const range=view.state.selection.main,context=locate(view.state,range.head);
  return context?{...context,range}:null;
}
function select(view,pos) {view.dispatch({selection:EditorSelection.cursor(pos),scrollIntoView:true,userEvent:'select.table'});return true;}
function neighboring(context,direction) {
  const {table,row,cell}=context,index=table.rows.indexOf(row),next=cell.index+direction;
  if(next>=0&&next<row.cells.length)return row.cells[next];
  const adjacent=table.rows[index+direction];
  return adjacent?(direction>0?adjacent.cells[0]:adjacent.cells.at(-1)):null;
}
function appendRow(view,context) {
  if(view.state.readOnly)return false;
  const {table,row,cell}=context;
  const after=row.header?table.separator.line.to:row.line.to;
  const text='| '+Array(table.columns).fill('').join(' | ')+' |',insert='\n'+row.prefix+text;
  const parsed=parseRowText(text,after+1+row.prefix.length,{from:after+1,text:row.prefix+text});
  const target=parsed.cells[Math.min(cell.index,parsed.cells.length-1)].contentFrom;
  view.dispatch({changes:{from:after,insert},selection:EditorSelection.cursor(target),scrollIntoView:true,userEvent:'input.table-row'});
  return true;
}
function tab(view,direction) {
  const context=selectedContext(view);if(!context)return false;
  if(direction>0&&context.cell.index===context.row.cells.length-1&&context.row.cells.length<context.table.columns&&!view.state.readOnly) {
    const {row,table,cell}=context,count=table.columns-row.cells.length;
    const insert=(row.trailing?'':' |')+'  |'.repeat(count);
    const parsed=parseRowText(row.text+insert,row.from,row.line,row.header);
    view.dispatch({changes:{from:row.to,insert},selection:EditorSelection.cursor(parsed.cells[cell.index+1].contentFrom),scrollIntoView:true,userEvent:'input.table-cells'});return true;
  }
  const next=neighboring(context,direction);
  if(next)return select(view,next.contentFrom);
  if(direction>0)return view.state.readOnly?true:appendRow(view,{...context,cell:{index:0}});
  return true;
}
function arrow(view,direction) {
  const context=selectedContext(view);if(!context||!context.range.empty)return false;
  const {range,cell,row,table}=context;
  if(direction<0?range.head>cell.contentFrom:range.head<cell.contentTo)return false;
  const next=neighboring(context,direction);
  if(next)return select(view,direction>0?next.contentFrom:next.contentTo);
  const line=direction>0?view.state.doc.lineAt(table.to):row.line;
  if(direction>0&&line.number<view.state.doc.lines)return select(view,view.state.doc.line(line.number+1).from);
  if(direction>0&&line.number===view.state.doc.lines&&!view.state.readOnly){
    const end=view.state.doc.length;
    view.dispatch({changes:{from:end,insert:'\n'},selection:EditorSelection.cursor(end+1),scrollIntoView:true,userEvent:'input'});
    return true;
  }
  if(direction<0&&line.number>1)return select(view,view.state.doc.line(line.number-1).to);
  return true;
}
function eraseSelection(view,context) {
  const {range,table}=context;
  if(range.empty||range.from<table.from||range.to>table.to)return false;
  const start=locate(view.state,range.from),end=locate(view.state,range.to);
  if(!start||!end||start.table.from!==table.from||end.table.from!==table.from)return false;
  if(start.row.from===end.row.from&&start.cell.rawFrom===end.cell.rawFrom&&range.from>=start.cell.contentFrom&&range.to<=start.cell.contentTo)return false;
  const changes=[];
  for(const row of table.rows)for(const cell of row.cells) {
    const from=Math.max(range.from,cell.contentFrom),to=Math.min(range.to,cell.contentTo);
    if(from<to)changes.push({from,to});
  }
  if(!changes.length)return select(view,start.cell.contentFrom);
  view.dispatch({changes,selection:EditorSelection.cursor(changes[0].from),scrollIntoView:true,userEvent:'delete.table-content'});return true;
}
function isRowBlank(state,row) {
  return row.cells.every(cell=>!state.doc.sliceString(cell.contentFrom,cell.contentTo).replace(/[\s\u200B-\u200D\uFEFF\u00A0]/g,''));
}
function protectDelete(view,forward) {
  if(view.composing||view.state.readOnly||view.state.selection.ranges.length!==1)return false;
  const range=view.state.selection.main;
  const context=locate(view.state,range.head);
  if(!context) {
    if(!range.empty)return false;
    const line=view.state.doc.lineAt(range.head);
    if(!forward&&range.head===line.from&&line.number>1) {
      const prevTable=tableAt(view.state,line.from-1);
      if(prevTable) {
        const target=prevTable.rows.at(-1).cells.at(-1).contentTo;
        if(!line.text.trim()) {
          view.dispatch({changes:{from:line.from-1,to:line.to,insert:''},selection:EditorSelection.cursor(target),scrollIntoView:true,userEvent:'delete.backward'});
          return true;
        }
        return select(view,target);
      }
    }
    if(forward&&range.head===line.to&&line.number<view.state.doc.lines) {
      const nextTable=tableAt(view.state,line.to+1);
      if(nextTable)return select(view,nextTable.rows[0].cells[0].contentFrom);
    }
    return false;
  }
  const full={...context,range};
  if(!range.empty)return eraseSelection(view,full);
  if(isRowBlank(view.state,context.row)) {
    if(!context.row.header) {
      const rowIndex=context.table.rows.indexOf(context.row);
      if(rowIndex>0)return deleteRow(view,context.table,rowIndex);
    } else if(context.table.rows.length===1) {
      return deleteRow(view,context.table,0);
    } else if(context.table.rows.every(r=>isRowBlank(view.state,r))) {
      const change={...tableLines(view.state,context.table),insert:''};
      view.dispatch({changes:change,selection:EditorSelection.cursor(change.from),scrollIntoView:true,userEvent:'delete.table-row'});
      view.focus();return true;
    }
  }
  const boundary=forward?context.cell.contentTo:context.cell.contentFrom;
  if(forward?range.head<boundary:range.head>boundary)return false;
  const next=neighboring(full,forward?1:-1);
  return next?select(view,forward?next.contentFrom:next.contentTo):true;
}
function insertPipe(view) {
  const context=selectedContext(view);if(!context||view.state.readOnly)return false;
  const {range,cell}=context;
  if(range.from<cell.contentFrom||range.to>cell.contentTo)return false;
  view.dispatch({changes:{from:range.from,to:range.to,insert:'\\|'},selection:EditorSelection.cursor(range.from+2),userEvent:'input.type'});return true;
}

export const tableKeymap=[
  {key:'Tab',run:view=>tab(view,1)},{key:'Shift-Tab',run:view=>tab(view,-1)},
  {key:'Enter',run(view){const context=selectedContext(view);return context?appendRow(view,context):false;}},
  {key:'Backspace',run:view=>protectDelete(view,false)},{key:'Delete',run:view=>protectDelete(view,true)},
  {key:'ArrowLeft',run:view=>arrow(view,-1)},{key:'ArrowRight',run:view=>arrow(view,1)},
  {key:'Home',run(view){const context=selectedContext(view);return context?select(view,context.cell.contentFrom):false;}},
  {key:'End',run(view){const context=selectedContext(view);return context?select(view,context.cell.contentTo):false;}},
  {key:'|',run:insertPipe}
];

const previewWidths=StateEffect.define();
export const tableWidthField=StateField.define({
  create:()=>null,
  update(value,tr){for(const effect of tr.effects)if(effect.is(previewWidths))return effect.value;return tr.docChanged?null:value;}
});

function resizeTarget(view,event) {
  const cell=event.target?.closest?.('.cm-table-cell');if(!cell)return null;
  const rect=cell.getBoundingClientRect();let index=Number(cell.dataset.tableCell);
  if(event.clientX<=rect.left+5&&index>0)index--;else if(event.clientX<rect.right-5)return null;
  const context=locate(view.state,view.posAtDOM(cell));
  if(!context||index>=context.table.columns-1)return null;
  return {table:context.table,index,line:cell.closest('.cm-line')};
}
const resizeCursor=on=>document.body.classList.toggle('cm-table-col-resize',on);
let resizing=false,hoverFrame=0,pendingHover=null;

export const tableColumnResize=EditorView.domEventHandlers({
  mousemove(event,view) {
    if(resizing)return false;
    if(!event.target?.closest?.('.cm-table-cell')){
      if(hoverFrame){cancelAnimationFrame(hoverFrame);hoverFrame=0;pendingHover=null;}
      if(document.body.classList.contains('cm-table-col-resize'))resizeCursor(false);
      return false;
    }
    const update=e=>resizeCursor(view.state.facet(EditorView.editable)&&!view.state.readOnly&&!!resizeTarget(view,e));
    if(!hoverFrame){
      update(event);
      hoverFrame=requestAnimationFrame(()=>{
        hoverFrame=0;
        const next=pendingHover;pendingHover=null;
        if(next&&!resizing)update(next);
      });
    } else pendingHover=event;
    return false;
  },
  mouseleave() {
    if(hoverFrame){cancelAnimationFrame(hoverFrame);hoverFrame=0;pendingHover=null;}
    if(!resizing)resizeCursor(false);
    return false;
  },
  mousedown(event,view) {
    if(event.button!==0||!view.state.facet(EditorView.editable)||view.state.readOnly)return false;
    const target=resizeTarget(view,event);if(!target)return false;
    event.preventDefault();resizing=true;resizeCursor(true);
    const {table,index}=target,start=event.clientX,width=target.line.getBoundingClientRect().width||1;
    const base=table.widths,pair=base[index]+base[index+1],least=Math.min(.06,pair/2);
    let widths=base,dragFrame=0;
    const move=moveEvent=>{
      const left=Math.round(clamp(base[index]+(moveEvent.clientX-start)/width,least,pair-least)*100)/100;
      widths=base.map((value,at)=>at===index?left:at===index+1?pair-left:value);
      if(!dragFrame)dragFrame=requestAnimationFrame(()=>{dragFrame=0;if(resizing)view.dispatch({effects:previewWidths.of({from:table.from,widths})});});
    };
    const finish=commit=>{
      window.removeEventListener('mousemove',move);window.removeEventListener('mouseup',up);
      window.removeEventListener('blur',cancel);window.removeEventListener('pointercancel',cancel);
      if(dragFrame){cancelAnimationFrame(dragFrame);dragFrame=0;}
      if(!resizing)return;
      resizing=false;resizeCursor(false);
      const current=tableAt(view.state,table.from);
      if(!commit||!current||widths===base||current.columns!==widths.length){view.dispatch({effects:previewWidths.of(null)});return;}
      const insert=separatorText(view.state,current,widths);
      view.dispatch({changes:{from:current.separator.from,to:current.separator.to,insert},effects:previewWidths.of(null),userEvent:'input.table-width'});
    };
    const up=()=>finish(true),cancel=()=>finish(false);
    window.addEventListener('mousemove',move);window.addEventListener('mouseup',up);
    window.addEventListener('blur',cancel);window.addEventListener('pointercancel',cancel);
    return true;
  }
});

function appendColumn(view,table) {
  if(view.state.readOnly)return false;
  const {state}=view,changes=[];
  for(const row of table.rows)changes.push({from:row.to,insert:row.trailing?'  |':' |  |'});
  const separator=state.doc.sliceString(table.separator.from,table.separator.to),compact=!/\s/.test(separator.trim());
  const counts=separator.trim().replace(/^\||\|$/g,'').split('|').map(cell=>(cell.match(/-/g)||[]).length);
  const dashes=compact?'-'.repeat(Math.max(3,Math.round(counts.reduce((sum,count)=>sum+count,0)/counts.length))):' --- ';
  changes.push({from:table.separator.to,insert:(separator.trimEnd().endsWith('|')?'':'|')+dashes+'|'});
  const header=table.rows[0],cell=header.to+(header.trailing?1:3);
  view.dispatch({changes,selection:EditorSelection.cursor(cell),scrollIntoView:true,userEvent:'input.table-column'});
  view.focus();return true;
}

function alignColumn(view,table,index,align) {
  if(view.state.readOnly||index<0||index>=table.columns)return false;
  const {state}=view,sepRaw=state.doc.sliceString(table.separator.from,table.separator.to),compact=!/\s/.test(sepRaw.trim());
  const parsed=parseRowText(sepRaw,table.separator.from,table.separator.line);
  const cells=Array.from({length:table.columns},(_,at)=>{
    const raw=parsed.cells[at]?state.doc.sliceString(parsed.cells[at].rawFrom,parsed.cells[at].rawTo).trim():'---';
    const dashes='-'.repeat(Math.max(3,(raw.match(/-/g)||[]).length));
    const current=at===index?align:(raw.startsWith(':')?(raw.endsWith(':')?'center':'left'):(raw.endsWith(':')?'right':'left'));
    const core=current==='center'?`:${dashes}:`:current==='right'?`${dashes}:`:dashes;
    return compact?core:` ${core} `;
  });
  view.dispatch({changes:{from:table.separator.from,to:table.separator.to,insert:'|'+cells.join('|')+'|'},userEvent:'input.table-align'});
  view.focus();return true;
}

function insertRowAt(view,table,index,below) {
  if(view.state.readOnly||index<0||index>=table.rows.length)return false;
  if(below)return appendRow(view,{table,row:table.rows[index],cell:{index:0}});
  const row=table.rows[index],blank='| '+Array(table.columns).fill('').join(' | ')+' |';
  if(index===0) {
    const sepText=view.state.doc.sliceString(table.separator.line.from,table.separator.line.to);
    const insert=row.prefix+blank+'\n'+sepText+'\n'+row.line.text;
    const parsed=parseRowText(blank,row.line.from+row.prefix.length,{from:row.line.from,text:row.prefix+blank},true);
    view.dispatch({changes:{from:row.line.from,to:table.separator.line.to,insert},selection:EditorSelection.cursor(parsed.cells[0].contentFrom),scrollIntoView:true,userEvent:'input.table-row'});
    view.focus();return true;
  }
  const insert=row.prefix+blank+'\n';
  const parsed=parseRowText(blank,row.line.from+row.prefix.length,{from:row.line.from,text:row.prefix+blank});
  view.dispatch({changes:{from:row.line.from,insert},selection:EditorSelection.cursor(parsed.cells[0].contentFrom),scrollIntoView:true,userEvent:'input.table-row'});
  view.focus();return true;
}

function insertColumnAt(view,table,index,right) {
  if(view.state.readOnly||index<0||index>=table.columns)return false;
  const {state}=view,at=right?index+1:index,changes=[];
  const sepRaw=state.doc.sliceString(table.separator.from,table.separator.to),compact=!/\s/.test(sepRaw.trim());
  const separator=parseRowText(sepRaw,table.separator.from,table.separator.line);
  const dashCounts=separator.cells.map(c=>(state.doc.sliceString(c.rawFrom,c.rawTo).match(/-/g)||[]).length).filter(Boolean);
  const avgDashes=dashCounts.length?Math.max(3,Math.round(dashCounts.reduce((a,b)=>a+b,0)/dashCounts.length)):3;
  const newSepCell=compact?'-'.repeat(avgDashes):' --- ';
  for(const row of table.rows) {
    const cells=Array.from({length:table.columns},(_,i)=>row.cells[i]?state.doc.sliceString(row.cells[i].rawFrom,row.cells[i].rawTo):'  ');
    cells.splice(at,0,'  ');
    changes.push({from:row.from,to:row.to,insert:'|'+cells.join('|')+'|'});
  }
  const sepCells=Array.from({length:table.columns},(_,i)=>separator.cells[i]?state.doc.sliceString(separator.cells[i].rawFrom,separator.cells[i].rawTo):newSepCell);
  sepCells.splice(at,0,newSepCell);
  changes.push({from:separator.from,to:separator.to,insert:'|'+sepCells.join('|')+'|'});
  view.dispatch({changes,scrollIntoView:true,userEvent:'input.table-column'});
  const now=tableAt(view.state,table.from);
  const cell=now?.rows[0]?.cells[at];if(cell)view.dispatch({selection:EditorSelection.cursor(cell.contentFrom)});
  view.focus();return true;
}

function tableLines(state,table) {
  const first=state.doc.lineAt(table.from);let last=state.doc.lineAt(table.to);
  if(last.number<state.doc.lines&&!state.doc.line(last.number+1).text.trim()&&first.number>1&&!state.doc.line(first.number-1).text.trim())last=state.doc.line(last.number+1);
  return last.number<state.doc.lines?{from:first.from,to:last.to+1}:{from:first.number>1?first.from-1:first.from,to:last.to};
}
function deleteRow(view,table,index) {
  if(view.state.readOnly)return false;
  const {state}=view,row=table.rows[index];if(!row)return false;
  let change,anchor;
  if(table.rows.length===1){change={...tableLines(state,table),insert:''};anchor=change.from;}
  else if(row.header) {
    const next=table.rows[1],separator=state.doc.sliceString(table.separator.line.from,table.separator.line.to);
    change={from:row.line.from,to:next.line.to,insert:next.line.text+'\n'+separator};anchor=row.line.from+(next.cells[0].contentFrom-next.line.from);
  } else {
    const line=row.line;
    change=line.number<state.doc.lines?{from:line.from,to:line.to+1,insert:''}:{from:line.from-1,to:line.to,insert:''};
    const neighbour=table.rows[index+1]||table.rows[index-1];
    anchor=neighbour.cells[0].contentFrom;anchor=anchor>line.from?anchor-(line.to+1-line.from):anchor;
  }
  view.dispatch({changes:change,selection:EditorSelection.cursor(Math.min(anchor,state.doc.length-(change.to-change.from)+change.insert.length)),scrollIntoView:true,userEvent:'delete.table-row'});
  view.focus();return true;
}
function deleteColumn(view,table,index) {
  if(view.state.readOnly)return false;
  const {state}=view;
  if(table.columns<=1){const change={...tableLines(state,table),insert:''};view.dispatch({changes:change,selection:EditorSelection.cursor(change.from),userEvent:'delete.table-column'});view.focus();return true;}
  const separator=parseRowText(state.doc.sliceString(table.separator.from,table.separator.to),table.separator.from,table.separator.line);
  const changes=[];
  for(const row of [...table.rows,separator]) {
    const cell=row.cells[index];if(!cell)continue;
    if(row.cells.length===2&&row.pipes.length===1){
      const keep=row.cells[index===0?1:0];
      changes.push({from:row.from,to:row.to,insert:'|'+state.doc.sliceString(keep.rawFrom,keep.rawTo)+'|'});
    } else if(index<row.cells.length-1)changes.push({from:cell.rawFrom,to:cell.rawTo+1});
    else changes.push({from:Math.max(row.from,cell.rawFrom-1),to:cell.rawTo});
  }
  const set=state.changes(changes),header=table.rows[0];
  const target=(index===0?header.cells[1]:header.cells[index-1])||header.cells[0];
  const anchor=header.cells.length===2&&header.pipes.length===1?set.mapPos(header.from,-1)+1+(target.contentFrom-target.rawFrom):set.mapPos(target.contentFrom,index===0?1:-1);
  view.dispatch({changes:set,selection:EditorSelection.cursor(anchor),scrollIntoView:true,userEvent:'delete.table-column'});
  view.focus();return true;
}

function moveRow(view,table,from,to) {
  if(view.state.readOnly||from<1||from>=table.rows.length)return false;
  to=clamp(to,1,table.rows.length);
  if(to===from||to===from+1)return false;
  const lines=table.rows.slice(1).map(row=>row.line.text),moved=lines.splice(from-1,1)[0];
  const at=to>from?to-2:to-1;lines.splice(at,0,moved);
  const start=table.rows[1].line.from,end=table.rows.at(-1).line.to,insert=lines.join('\n');
  const anchor=start+lines.slice(0,at).reduce((sum,line)=>sum+line.length+1,0);
  const parsed=parseRowText(moved,anchor,{from:anchor,text:moved});
  view.dispatch({changes:{from:start,to:end,insert},selection:EditorSelection.cursor(parsed.cells[0]?.contentFrom??anchor),scrollIntoView:true,userEvent:'move.table-row'});
  view.focus();return true;
}
function moveColumn(view,table,from,to) {
  if(view.state.readOnly)return false;
  to=clamp(to,0,table.columns);
  if(to===from||to===from+1)return false;
  const {state}=view,changes=[];
  const separator=parseRowText(state.doc.sliceString(table.separator.from,table.separator.to),table.separator.from,table.separator.line);
  for(const row of [...table.rows,separator]) {
    const cells=Array.from({length:table.columns},(_,index)=>row.cells[index]?state.doc.sliceString(row.cells[index].rawFrom,row.cells[index].rawTo):'  ');
    const moved=cells.splice(from,1)[0];cells.splice(to>from?to-1:to,0,moved);
    changes.push({from:row.from,to:row.to,insert:'|'+cells.join('|')+'|'});
  }
  const set=state.changes(changes),target=to>from?to-1:to;
  view.dispatch({changes:set,scrollIntoView:true,userEvent:'move.table-column'});
  const now=tableAt(view.state,table.from);
  const cell=now?.rows[0]?.cells[target];if(cell)view.dispatch({selection:EditorSelection.cursor(cell.contentFrom)});
  view.focus();return true;
}

export const tableAddControls=ViewPlugin.fromClass(class {
  constructor(view) {
    this.view=view;this.table=null;this.hideTimer=null;
    const bar=(className,label,run)=>{
      const element=document.createElement('button');element.type='button';element.tabIndex=-1;element.className='cm-table-add '+className;element.textContent='+';element.hidden=true;
      element.setAttribute('aria-label',label);
      element.addEventListener('mousedown',event=>event.preventDefault());
      element.addEventListener('click',()=>{const table=this.current();if(table)run(table);this.hide();});
      element.addEventListener('mouseenter',()=>clearTimeout(this.hideTimer));
      element.addEventListener('mouseleave',()=>this.later());
      view.dom.append(element);return element;
    };
    this.row=bar('cm-table-add-row','',table=>appendRow(view,{table,row:table.rows.at(-1),cell:{index:0}})&&view.focus());
    this.column=bar('cm-table-add-column','',table=>appendColumn(view,table));
    this.rowIndex=0;this.columnIndex=0;
    const handle=(className,kind)=>{
      const element=document.createElement('button');element.type='button';element.tabIndex=-1;element.className='cm-table-handle '+className;element.hidden=true;
      element.addEventListener('mousedown',event=>{event.preventDefault();if(event.button===0)this.startDrag(kind,event);});
      element.addEventListener('click',()=>{if(this.dragged){this.dragged=false;return;}this.openMenu(kind,element);});
      element.addEventListener('mouseenter',()=>clearTimeout(this.hideTimer));
      element.addEventListener('mouseleave',()=>{if(!this.dragging)this.later();});
      view.dom.append(element);return element;
    };
    this.indicator=document.createElement('div');this.indicator.className='cm-table-drop';this.indicator.hidden=true;view.dom.append(this.indicator);
    this.rowHandle=handle('cm-table-handle-row','row');
    this.columnHandle=handle('cm-table-handle-column','column');
    this.menu=document.createElement('div');this.menu.className='cm-table-menu';this.menu.setAttribute('role','menu');this.menu.hidden=true;
    this.menu.addEventListener('mousedown',event=>event.preventDefault());
    this.menu.addEventListener('mouseenter',()=>clearTimeout(this.hideTimer));
    this.menu.addEventListener('mouseleave',()=>this.later());
    view.dom.append(this.menu);
    this.outside=event=>{if(!this.menu.hidden&&!this.menu.contains(event.target)&&!event.target.closest?.('.cm-table-handle'))this.hide();};
    view.dom.ownerDocument.addEventListener('mousedown',this.outside,true);
    this.moveFrame=0;this.pendingMove=null;
    this.move=event=>{
      const onRow=event.target?.closest?.('.cm-table-row');
      if(!onRow){
        if(this.table===null&&!this.hideTimer)return;
        if(this.moveFrame){cancelAnimationFrame(this.moveFrame);this.moveFrame=0;this.pendingMove=null;}
        this.track(event);
        return;
      }
      if(!this.moveFrame){
        this.track(event);
        this.moveFrame=requestAnimationFrame(()=>{
          this.moveFrame=0;
          const next=this.pendingMove;this.pendingMove=null;
          if(next)this.track(next);
        });
      } else this.pendingMove=event;
    };
    this.leave=()=>this.later();
    this.scroll=()=>this.hide();
    view.contentDOM.addEventListener('mousemove',this.move);
    view.contentDOM.addEventListener('mouseleave',this.leave);
    view.scrollDOM.addEventListener('scroll',this.scroll,{passive:true});
  }
  current() {return this.table===null?null:tableAt(this.view.state,this.table);}
  rowLines() {
    const line=[...this.view.contentDOM.querySelectorAll('.cm-table-row.cm-table-first')].find(element=>{try{return locate(this.view.state,this.view.posAtDOM(element))?.table.from===this.table;}catch{return false;}});
    const lines=[];for(let element=line;element&&element.classList.contains('cm-table-row');element=element.nextElementSibling){if(!element.classList.contains('cm-table-separator'))lines.push(element);if(element.classList.contains('cm-table-last'))break;}
    return lines;
  }
  startDrag(kind,down) {
    const table=this.current();if(!table)return;
    const from=kind==='row'?this.rowIndex:this.columnIndex;
    if(kind==='row'&&from<1)return;
    const host=this.view.dom.getBoundingClientRect(),lines=this.rowLines();if(!lines.length)return;
    const headerCells=[...lines[0].querySelectorAll('.cm-table-cell')],box=lines[0].getBoundingClientRect(),bottom=lines.at(-1).getBoundingClientRect();
    let target=null;
    const move=event=>{
      if(!this.dragging&&Math.hypot(event.clientX-down.clientX,event.clientY-down.clientY)<4)return;
      this.dragging=true;this.menu.hidden=true;
      if(kind==='row') {
        const index=lines.findIndex((line,at)=>at>0&&event.clientY<line.getBoundingClientRect().top+line.getBoundingClientRect().height/2);
        target=index<0?lines.length:index;
        const edge=target<lines.length?lines[target].getBoundingClientRect().top:bottom.bottom;
        Object.assign(this.indicator.style,{left:(box.left-host.left)+'px',top:(edge-host.top-1)+'px',width:box.width+'px',height:'2px'});
      } else {
        const index=headerCells.findIndex(cell=>event.clientX<cell.getBoundingClientRect().left+cell.getBoundingClientRect().width/2);
        target=index<0?headerCells.length:index;
        const edge=target<headerCells.length?headerCells[target].getBoundingClientRect().left:box.right;
        Object.assign(this.indicator.style,{left:(edge-host.left-1)+'px',top:(box.top-host.top)+'px',width:'2px',height:(bottom.bottom-box.top)+'px'});
      }
      this.indicator.hidden=false;
    };
    const finish=commit=>{
      window.removeEventListener('mousemove',move,true);window.removeEventListener('mouseup',up,true);
      window.removeEventListener('blur',cancel);window.removeEventListener('pointercancel',cancel);
      this.indicator.hidden=true;
      if(!this.dragging)return;
      this.dragging=false;this.dragged=true;setTimeout(()=>{this.dragged=false;},0);
      const now=this.current();this.hide();
      if(commit&&now&&target!==null)(kind==='row'?moveRow:moveColumn)(this.view,now,from,target);
    };
    const up=()=>finish(true),cancel=()=>finish(false);
    window.addEventListener('mousemove',move,true);window.addEventListener('mouseup',up,true);
    window.addEventListener('blur',cancel);window.addEventListener('pointercancel',cancel);
  }
  openMenu(kind,anchor) {
    const strings=uiMessages(this.view.state).tableUI,doc=this.view.dom.ownerDocument;
    const index=kind==='row'?this.rowIndex:this.columnIndex,parts=[];
    const actionButton=(label,run)=>{
      const btn=doc.createElement('button');btn.type='button';btn.tabIndex=-1;btn.className='cm-table-menu-action';btn.setAttribute('role','menuitem');
      btn.textContent=label;
      btn.addEventListener('click',()=>{const table=this.current();this.hide();if(table)run(table);});
      return btn;
    };
    if(kind==='column') {
      const currentTable=this.current(),currentAlign=currentTable?.alignment[index]||'left';
      const bar=doc.createElement('div');bar.className='cm-table-align-bar';
      const icons={
        left:'<svg viewBox="0 0 16 14" aria-hidden="true"><path d="M2 3h12M2 7h8M2 11h10"/></svg>',
        center:'<svg viewBox="0 0 16 14" aria-hidden="true"><path d="M2 3h12M4 7h8M3 11h10"/></svg>',
        right:'<svg viewBox="0 0 16 14" aria-hidden="true"><path d="M2 3h12M6 7h8M4 11h10"/></svg>'
      };
      for(const [mode,title] of [['left',strings.alignLeft],['center',strings.alignCenter],['right',strings.alignRight]]) {
        const btn=doc.createElement('button');btn.type='button';btn.tabIndex=-1;btn.className='cm-table-align-btn';
        btn.title=title;btn.setAttribute('aria-label',title);btn.setAttribute('aria-pressed',String(currentAlign===mode));
        btn.dataset.align=mode;btn.innerHTML=icons[mode];
        btn.addEventListener('click',()=>{const table=this.current();this.hide();if(table)alignColumn(this.view,table,index,mode);});
        bar.append(btn);
      }
      parts.push(bar);
      parts.push(actionButton(strings.insertLeft,table=>insertColumnAt(this.view,table,index,false)));
      parts.push(actionButton(strings.insertRight,table=>insertColumnAt(this.view,table,index,true)));
    } else {
      parts.push(actionButton(strings.insertAbove,table=>insertRowAt(this.view,table,index,false)));
      parts.push(actionButton(strings.insertBelow,table=>insertRowAt(this.view,table,index,true)));
    }
    const sep=doc.createElement('div');sep.className='cm-table-menu-sep';parts.push(sep);
    const item=doc.createElement('button');
    item.type='button';item.tabIndex=-1;item.className='cm-table-menu-item';item.setAttribute('role','menuitem');
    item.textContent=kind==='row'?strings.deleteRow:strings.deleteColumn;
    item.addEventListener('click',()=>{const table=this.current();this.hide();if(table)(kind==='row'?deleteRow:deleteColumn)(this.view,table,index);});
    parts.push(item);
    this.menu.replaceChildren(...parts);this.menu.hidden=false;this.menuOpen=true;
    const host=this.view.dom.getBoundingClientRect(),box=anchor.getBoundingClientRect();
    Object.assign(this.menu.style,{left:(box.left-host.left)+'px',top:(box.bottom-host.top+4)+'px'});
  }
  track(event) {
    const view=this.view,line=event.target?.closest?.('.cm-table-row');
    if(!line||!view.state.facet(EditorView.editable)||view.state.readOnly){
      if(!this.menuOpen&&!this.dragging&&event.target?.closest?.('.cm-line:not(.cm-blank-line):not(.cm-table-row),.cm-page-title'))this.hide();
      else this.later();
      return;
    }
    let context=null;try{context=locate(view.state,view.posAtDOM(line));}catch{}
    if(!context){this.later();return;}
    clearTimeout(this.hideTimer);
    let first=line,last=line;
    while(first.previousElementSibling?.classList.contains('cm-table-row')&&!first.classList.contains('cm-table-first'))first=first.previousElementSibling;
    while(last.nextElementSibling?.classList.contains('cm-table-row')&&!last.classList.contains('cm-table-last'))last=last.nextElementSibling;
    const host=view.dom.getBoundingClientRect(),scroller=view.scrollDOM.getBoundingClientRect(),clipped=scroller.height>0,top=first.getBoundingClientRect(),bottom=last.getBoundingClientRect();
    if(this.menuOpen||this.dragging)return;
    this.table=context.table.from;
    const strings=uiMessages(view.state).tableUI;
    this.row.title=strings.addRow;this.row.setAttribute('aria-label',strings.addRow);
    this.column.title=strings.addColumn;this.column.setAttribute('aria-label',strings.addColumn);
    this.rowIndex=context.table.rows.indexOf(context.row);
    const rowBox=line.getBoundingClientRect(),cellElement=event.target.closest('.cm-table-cell');
    if(cellElement)this.columnIndex=Number(cellElement.dataset.tableCell)||0;
    const headerCell=first.querySelector(`.cm-table-cell[data-table-cell="${this.columnIndex}"]`),columnBox=(headerCell||cellElement||first).getBoundingClientRect();
    const rowH=rowBox.height>0?Math.min(24,Math.max(14,Math.round(rowBox.height-8))):18;
    const colW=columnBox.width>0?Math.min(34,Math.max(18,Math.round(columnBox.width*.4))):28;
    Object.assign(this.rowHandle.style,{left:(top.left-host.left-12)+'px',top:(rowBox.top+(rowBox.height-rowH)/2-host.top)+'px',height:rowH+'px'});
    Object.assign(this.columnHandle.style,{left:(columnBox.left+(columnBox.width-colW)/2-host.left)+'px',top:(top.top-host.top-5)+'px',width:colW+'px'});
    this.rowHandle.title=this.rowHandle.ariaLabel=strings.row;this.columnHandle.title=this.columnHandle.ariaLabel=strings.column;
    this.rowHandle.hidden=clipped&&(rowBox.bottom<scroller.top+4||rowBox.top>scroller.bottom-4);
    this.columnHandle.hidden=clipped&&(top.top<scroller.top+5||top.top>scroller.bottom-4);
    Object.assign(this.row.style,{left:(top.left-host.left)+'px',top:(bottom.bottom-host.top+2)+'px',width:top.width+'px'});
    Object.assign(this.column.style,{left:(top.right-host.left+2)+'px',top:(top.top-host.top)+'px',height:(bottom.bottom-top.top)+'px'});
    this.row.hidden=clipped&&(bottom.bottom>scroller.bottom-4||bottom.bottom<scroller.top);
    this.column.hidden=clipped&&(bottom.bottom<scroller.top+4||top.top>scroller.bottom-4);
  }
  later() {clearTimeout(this.hideTimer);this.hideTimer=setTimeout(()=>this.hide(),250);}
  hide() {if(this.dragging)return;clearTimeout(this.hideTimer);if(this.moveFrame){cancelAnimationFrame(this.moveFrame);this.moveFrame=0;this.pendingMove=null;}this.row.hidden=this.column.hidden=this.rowHandle.hidden=this.columnHandle.hidden=this.menu.hidden=true;this.menuOpen=false;this.table=null;}
  update(update) {if(update.docChanged&&this.table!==null)this.hide();}
  destroy() {
    clearTimeout(this.hideTimer);if(this.moveFrame){cancelAnimationFrame(this.moveFrame);this.moveFrame=0;this.pendingMove=null;}this.row.remove();this.column.remove();this.rowHandle.remove();this.columnHandle.remove();this.menu.remove();this.indicator.remove();
    this.view.dom.ownerDocument.removeEventListener('mousedown',this.outside,true);
    this.view.contentDOM.removeEventListener('mousemove',this.move);
    this.view.contentDOM.removeEventListener('mouseleave',this.leave);
    this.view.scrollDOM.removeEventListener('scroll',this.scroll);
  }
});
const escapePipes=text=>text.replace(/(\\*)\|/g,(_,bs)=>bs+(bs.length%2?'|':'\\|'));
const cleanTableCell=value=>escapePipes(String(value??'').replace(/\r?\n+/g,' ').replace(/\s+/g,' ').trim());
function buildMarkdownTable(matrix,alignments=[]) {
  if(!matrix.length)return null;
  const cols=Math.max(...matrix.map(r=>r.length));
  if(cols<2&&matrix.length<2)return null;
  const norm=matrix.map(row=>Array.from({length:cols},(_,i)=>cleanTableCell(row[i]??'')));
  const sep=Array.from({length:cols},(_,i)=>{
    const a=alignments[i]||'left';
    return a==='center'?' :---: ':a==='right'?' ---: ':' --- ';
  });
  const lines=[
    '| '+norm[0].join(' | ')+' |',
    '|'+sep.join('|')+'|',
    ...norm.slice(1).map(r=>'| '+r.join(' | ')+' |')
  ];
  if(norm.length===1)lines.push('| '+Array(cols).fill('').join(' | ')+' |');
  return lines.join('\n');
}
export function parseClipboardTable(html,plain,win=globalThis) {
  if(typeof html==='string'&&/<table[\s>]/i.test(html)&&win?.DOMParser) {
    try {
      const parsed=new win.DOMParser().parseFromString(html,'text/html');
      const tableEl=parsed.querySelector('table');
      if(tableEl) {
        const trs=[...tableEl.querySelectorAll('tr')].filter(tr=>tr.closest('table')===tableEl);
        const matrix=[],alignments=[];
        for(const tr of trs) {
          const cells=[...tr.children].filter(el=>el.tagName==='TD'||el.tagName==='TH');
          if(!cells.length)continue;
          const row=[];
          for(const cell of cells) {
            const align=(cell.getAttribute('align')||cell.style?.textAlign||'').toLowerCase();
            if((align==='center'||align==='right')&&!alignments[row.length])alignments[row.length]=align;
            row.push(cell.textContent||'');
            const span=Math.min(20,Math.max(1,Number(cell.getAttribute('colspan'))||1));
            for(let k=1;k<span;k++)row.push('');
          }
          matrix.push(row);
        }
        if(matrix.length&&(Math.max(...matrix.map(r=>r.length))>=2||matrix.length>=2)) {
          const md=buildMarkdownTable(matrix,alignments);
          if(md)return md;
        }
      }
    } catch {}
  }
  if(typeof plain==='string'&&plain.includes('\t')) {
    const rawLines=plain.replace(/\r\n|\r/g,'\n').replace(/\n+$/,'').split('\n');
    if(rawLines.length>=2&&!rawLines.every(l=>/^\t+[^\t]*$/.test(l))) {
      const rows=rawLines.map(l=>l.split('\t'));
      if(rows.every(r=>r.length>=2))return buildMarkdownTable(rows);
    }
  }
  return null;
}

const tablePasteHandler=EditorView.domEventHandlers({
  paste(event,view) {
    const data=event.clipboardData;
    if(!data||!view.state.facet(EditorView.editable)||view.state.readOnly)return false;
    if(data.files?.length||[...(data.types||[])].includes('Files'))return false;
    const range=view.state.selection.main;
    if(view.state.selection.ranges.length!==1)return false;
    const html=data.getData('text/html')||'',plain=data.getData('text/plain')||'';
    let inInlineCode=false;
    for(let node=syntaxTree(view.state).resolveInner(range.from,-1);node;node=node.parent) {
      if(['FencedCode','CodeBlock'].includes(node.name))return false;
      if(node.name==='InlineCode')inInlineCode=true;
      if(node.name==='Table') {
        const start=locate(view.state,range.from),end=range.empty?start:locate(view.state,range.to);
        if(!start||!end||start.table.from!==end.table.from)return false;
        const multiCell=start.row.from!==end.row.from||start.cell.rawFrom!==end.cell.rawFrom;
        if(!plain||(!multiCell&&!/[\r\n|]/.test(plain)))return false;
        if(!multiCell&&(range.from<start.cell.contentFrom||range.to>start.cell.contentTo))return false;
        event.preventDefault();
        const insert=escapePipes(plain.replace(/\r\n|\r|\n/g,'<br>'));
        if(multiCell) {
          const changes=[];
          let inserted=false;
          for(const row of start.table.rows)for(const cell of row.cells) {
            const cFrom=Math.max(range.from,cell.contentFrom),cTo=Math.min(range.to,cell.contentTo);
            if(!inserted&&row.from===start.row.from&&cell.rawFrom===start.cell.rawFrom) {
              const insFrom=clamp(range.from,cell.contentFrom,cell.contentTo);
              const insTo=clamp(range.to,insFrom,cell.contentTo);
              changes.push({from:insFrom,to:insTo,insert});
              inserted=true;
            } else if(cFrom<cTo) {
              changes.push({from:cFrom,to:cTo});
            }
          }
          if(!inserted)changes.unshift({from:start.cell.contentFrom,to:start.cell.contentFrom,insert});
          view.dispatch({changes,selection:EditorSelection.cursor(changes[0].from+insert.length),scrollIntoView:true,userEvent:'input.paste'});
          return true;
        }
        view.dispatch({changes:{from:range.from,to:range.to,insert},selection:EditorSelection.cursor(range.from+insert.length),scrollIntoView:true,userEvent:'input.paste'});
        return true;
      }
    }
    if(inInlineCode)return false;
    if(!html.includes('<table')&&!html.includes('<TABLE')&&!plain.includes('\t'))return false;
    const md=parseClipboardTable(html,plain,view.dom.ownerDocument.defaultView||globalThis);
    if(!md)return false;
    event.preventDefault();
    const doc=view.state.doc,startLine=doc.lineAt(range.from),endLine=doc.lineAt(range.to);
    const before=range.from>startLine.from||startLine.number>1&&doc.line(startLine.number-1).text.trim()?'\n\n':'';
    const after=range.to<endLine.to||endLine.number<doc.lines&&doc.line(endLine.number+1).text.trim()?'\n\n':(endLine.number===doc.lines&&range.to===doc.length?'\n':'');
    const insert=before+md+after;
    view.dispatch({changes:{from:range.from,to:range.to,insert},selection:EditorSelection.cursor(range.from+before.length+2),scrollIntoView:true,userEvent:'input.paste'});
    return true;
  }
});

const tableInputHandler=EditorView.inputHandler.of((view,from,to,text)=>{
  if(view.composing||!view.state.facet(EditorView.editable)||view.state.readOnly)return false;
  const start=locate(view.state,from);if(!start)return false;
  const end=from===to?start:locate(view.state,to);
  if(!end||start.table.from!==end.table.from)return false;
  const multiCell=from!==to&&(start.row.from!==end.row.from||start.cell.rawFrom!==end.cell.rawFrom);
  if(multiCell) {
    const insert=escapePipes(text);
    const changes=[];
    let inserted=false;
    for(const row of start.table.rows)for(const cell of row.cells) {
      const cFrom=Math.max(from,cell.contentFrom),cTo=Math.min(to,cell.contentTo);
      if(!inserted&&row.from===start.row.from&&cell.rawFrom===start.cell.rawFrom) {
        const insFrom=clamp(from,cell.contentFrom,cell.contentTo);
        const insTo=clamp(to,insFrom,cell.contentTo);
        changes.push({from:insFrom,to:insTo,insert});
        inserted=true;
      } else if(cFrom<cTo) {
        changes.push({from:cFrom,to:cTo});
      }
    }
    if(!inserted)changes.unshift({from:start.cell.contentFrom,to:start.cell.contentFrom,insert});
    view.dispatch({changes,selection:EditorSelection.cursor(changes[0].from+insert.length),scrollIntoView:true,userEvent:'input.type'});
    return true;
  }
  if(text.includes('|')&&from>=start.cell.contentFrom&&to<=start.cell.contentTo) {
    const insert=escapePipes(text);
    if(insert===text)return false;
    view.dispatch({changes:{from,to,insert},selection:EditorSelection.cursor(from+insert.length),scrollIntoView:true,userEvent:'input.type'});
    return true;
  }
  return false;
});

export const tablePaste=[tablePasteHandler,tableInputHandler];

export const tableTest={appendColumn,deleteRow,deleteColumn,moveRow,moveColumn,alignColumn,insertRowAt,insertColumnAt,parseClipboardTable,models};
