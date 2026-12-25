import { EditorSelection } from '@codemirror/state';
import { ViewPlugin, EditorView } from '@codemirror/view';
import { ensureSyntaxTree, syntaxTree } from '@codemirror/language';
import { uiMessages } from './ui-language.js';
import { blockCommands } from './slash-commands.js';
import { setBlock, currentBlock } from './format-toolbar.js';

const TOP=new Set(['Paragraph','FencedCode','CodeBlock','Blockquote','HorizontalRule','Table','HTMLBlock','SetextHeading1','SetextHeading2','CommentBlock','ProcessingInstructionBlock','LinkReference']);
const TEXTUAL=new Set(['Paragraph','Blockquote','ListItem','ATXHeading1','ATXHeading2','ATXHeading3','ATXHeading4','ATXHeading5','ATXHeading6']);
const yamlLine=/^(?:[A-Za-z0-9_\u4e00-\u9fff.-]+[ \t]*:.*|[ \t]+[-A-Za-z0-9_\u4e00-\u9fff"'\[{].*|[ \t]*#.*)$/;
const yamlKey=/^[A-Za-z0-9_\u4e00-\u9fff.-]+[ \t]*:(?:[ \t]|$)/;
function frontMatterLength(doc) {
  const m=/^\uFEFF?---[ \t]*\r?\n([\s\S]*?)\r?\n(?:---|\.\.\.)[ \t]*(?:\r?\n|$)/.exec(doc.sliceString(0,Math.min(doc.length,20000)));
  if(!m)return 0;
  const lines=m[1].split(/\r?\n/);
  if(!lines.length||!lines.some(l=>yamlKey.test(l))||!lines.every(l=>yamlLine.test(l)))return 0;
  return m[0].length;
}
const syntaxPrefix=/^ {0,3}(?:#{1,6}[ \t]+|(?:>[ \t]?)+(?:\[![\w-]+(?:\|[^\]\n]*)?\][+-]?[ \t]*)?|[-+*][ \t]+(?:\[[ xX]\][ \t]+)?|\d+[.)][ \t]+)?/;
const cache=new WeakMap();

export function blocksOf(state) {
  const known=cache.get(state);if(known)return known;
  const tree=ensureSyntaxTree(state,state.doc.length,50)||syntaxTree(state),doc=state.doc,list=[];
  const skip=frontMatterLength(doc);
  const push=(kind,from,to)=>{
    if(from<skip||to<=from)return;
    const first=doc.lineAt(from),last=doc.lineAt(doc.sliceString(to-1,to)==='\n'?to-1:to);
    const previous=list.at(-1);
    if(previous&&first.from<=previous.to)return;
    list.push({kind,from:first.from,to:last.to});
  };
  for(let node=tree.topNode.firstChild;node;node=node.nextSibling) {
    if(node.name==='BulletList'||node.name==='OrderedList'){for(let item=node.firstChild;item;item=item.nextSibling)if(item.name==='ListItem')push('ListItem',item.from,item.to);}
    else if(TOP.has(node.name)||/^ATXHeading[1-6]$/.test(node.name))push(node.name,node.from,node.to);
  }
  cache.set(state,list);return list;
}
function blockIndexAt(blocks,pos) {
  let lo=0,hi=blocks.length-1,found=-1;
  while(lo<=hi){const mid=(lo+hi)>>1;if(blocks[mid].from<=pos){found=mid;lo=mid+1;}else hi=mid-1;}
  return found>=0&&pos<=blocks[found].to?found:-1;
}
const listPair=(a,b)=>a?.kind==='ListItem'&&b?.kind==='ListItem';
const gap=(state,a,b)=>state.doc.sliceString(a.to,b.from);
const blank=text=>/\n[ \t]*\n/.test(text);
function removal(state,blocks,index) {
  const block=blocks[index],next=blocks[index+1],previous=blocks[index-1];
  if(previous&&(!next||(blank(gap(state,block,next))&&!blank(gap(state,previous,block)))))return {from:previous.to,to:block.to};
  return next?{from:block.from,to:next.from}:{from:block.from,to:block.to};
}

export function moveBlock(view,index,to,keepCaret=false) {
  const {state}=view,blocks=blocksOf(state),block=blocks[index];
  if(!block||state.readOnly||to===index||to===index+1||to<0||to>blocks.length)return false;
  const text=state.doc.sliceString(block.from,block.to),remove=removal(state,blocks,index);
  let at,insert,offset;
  if(to<blocks.length) {
    const target=blocks[to],before=blocks[to-1];
    const lead=before&&before!==block&&!listPair(before,block)&&!blank(gap(state,before,target))?'\n':'';
    at=target.from;insert=lead+text+(listPair(block,target)?'\n':'\n\n');offset=lead.length;
  } else {
    const last=blocks.at(-1),separator=listPair(last,block)?'\n':'\n\n';
    at=last.to;insert=separator+text;offset=separator.length;
  }
  const changes=state.changes([remove,{from:at,insert}]);
  const head=state.selection.main.head,inside=keepCaret&&head>=block.from&&head<=block.to?head-block.from:0;
  const anchor=changes.mapPos(at,-1)+offset+inside;
  view.dispatch({changes,selection:EditorSelection.cursor(anchor),scrollIntoView:true,userEvent:'move.block'});
  view.focus();return true;
}
export function moveCurrentBlock(view,direction) {
  const {state}=view;if(state.readOnly||state.selection.ranges.length!==1)return false;
  const blocks=blocksOf(state),index=blockIndexAt(blocks,state.selection.main.head);
  if(index<0)return false;
  const to=direction<0?index-1:index+2;
  if(to<0||to>blocks.length)return true;
  return moveBlock(view,index,to,true);
}
function deleteBlock(view,index) {
  const {state}=view,blocks=blocksOf(state),block=blocks[index];if(!block||state.readOnly)return false;
  const range=removal(state,blocks,index);
  view.dispatch({changes:range,selection:EditorSelection.cursor(range.from),scrollIntoView:true,userEvent:'delete.block'});
  view.focus();return true;
}
function addBelow(view,index) {
  const {state}=view,block=blocksOf(state)[index];if(!block||state.readOnly)return false;
  view.dispatch({changes:{from:block.to,insert:'\n\n'},selection:EditorSelection.cursor(block.to+2),scrollIntoView:true,userEvent:'input.block'});
  view.focus();return true;
}
export function duplicateBlock(view,index) {
  const {state}=view,blocks=blocksOf(state),block=blocks[index];if(!block||state.readOnly)return false;
  const text=state.doc.sliceString(block.from,block.to),sep=block.kind==='ListItem'?'\n':'\n\n';
  view.dispatch({changes:{from:block.to,insert:sep+text},selection:EditorSelection.cursor(block.to+sep.length),scrollIntoView:true,userEvent:'input.duplicate-block'});
  view.focus();return true;
}
export function duplicateCurrentBlock(view) {
  const {state}=view;if(state.readOnly||state.selection.ranges.length!==1)return false;
  const blocks=blocksOf(state),index=blockIndexAt(blocks,state.selection.main.head);
  if(index<0)return false;
  return duplicateBlock(view,index);
}
