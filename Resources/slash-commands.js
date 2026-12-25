import { StateEffect, StateField, Prec, Facet } from '@codemirror/state';
import { EditorView, keymap, showTooltip } from '@codemirror/view';
import { isolateHistory } from '@codemirror/commands';
import { blockSpec } from './format-toolbar.js';
import { ensureSyntaxTree, syntaxTree } from '@codemirror/language';
import { editorLanguage, uiMessages } from './ui-language.js';

const commands = [
  {id:'text',label:'Text',description:'文本',icon:'T',insert:'',aliases:'text paragraph plain 文本 正文 段落'},
  ...[1,2,3,4].map((level,index)=>({id:'h'+level,label:'Heading '+level,description:['一级标题','二级标题','三级标题','四级标题'][index],icon:'H'+level,insert:'#'.repeat(level)+' ',aliases:`heading ${level} h${level} 标题${level} ${['一级标题','二级标题','三级标题','四级标题'][index]}`})),
  {id:'quote',label:'Quote',description:'引用',icon:'❝',insert:'> ',aliases:'quote blockquote 引用'},
  {id:'todo',label:'Todo',description:'待办事项',icon:'☑',insert:'- [ ] ',aliases:'todo task checkbox 待办 任务 清单'},
  {id:'bullet',label:'Bulleted List',description:'无序列表',icon:'• ≡',insert:'- ',aliases:'bulleted bullet unordered list 无序列表 项目符号'},
  {id:'number',label:'Numbered List',description:'有序列表',icon:'1 ≡',insert:'1. ',aliases:'numbered number ordered list 有序列表 编号'},
  {id:'code',label:'Code Block',description:'代码块',icon:'{ }',insert:'```\n\n```',caret:4,aliases:'code block fenced 代码块'},
  {id:'callout',label:'Callout',description:'提示块',icon:'▣',insert:'> [!idea|💡] ',aliases:'callout note info 提示块 提示 高亮块'},
  {id:'toggle',label:'Toggle',description:'折叠块',icon:'▸',insert:'> [!toggle] \n> ',caret:12,special:true,aliases:'toggle fold collapse details 折叠 折叠块 折叠列表 展开'},
  {id:'columns',label:'Columns',description:'分栏布局',icon:'▥',insert:'> [!columns]\n> \n> ---\n> ',caret:15,special:true,aliases:'columns column grid layout side by side 分栏 双栏 多栏 并排 左右'},
  {id:'table',label:'Table',description:'表格',icon:'▦',table:true,aliases:'table grid sheet 表格 表 网格'},
  {id:'divider',label:'Divider',description:'分割线',icon:'—',divider:true,aliases:'divider separator rule line hr 分割线 分隔线 横线 水平线'},
  {id:'image',label:'Image',description:'图片',icon:'▨',action:'image',aliases:'image picture photo img 图片 图像 照片 插图'},
  {id:'template',label:'Template',description:'套用模板',icon:'❖',action:'template',aliases:'template tpl preset 模板 套用模板 模版'}
];
export const newCallout='> [!idea|💡] ';
export const blockCommands = commands.filter(command=>!command.action&&!command.table&&!command.divider&&!command.special);
const slashActions = Facet.define({combine:values=>Object.assign({},...values)});
const selectCommand = StateEffect.define();
const closeMenu = StateEffect.define();
const composing = StateEffect.define();
const spanishAliases={text:'texto párrafo parrafo',h1:'título 1 titulo 1 encabezado 1',h2:'título 2 titulo 2 encabezado 2',h3:'título 3 titulo 3 encabezado 3',h4:'título 4 titulo 4 encabezado 4',quote:'cita',todo:'tareas pendiente casilla',bullet:'lista con viñetas vinetas',number:'lista numerada',code:'bloque de código codigo',callout:'aviso nota consejo',columns:'columnas paralelo diseño',table:'tabla cuadrícula',toggle:'plegable desplegable',divider:'separador línea',image:'imagen foto',template:'plantilla modelo'};

function context(state) {
  const selection = state.selection.main;
  if(state.readOnly || state.selection.ranges.length !== 1 || !selection.empty) return null;
  const line = state.doc.lineAt(selection.head);
  const before = line.text.slice(0,selection.head-line.from);
  let match = /^( {0,3})(?:(?:#{1,6}|>|[-+*]|\d+[.)]) (?:\[[ xX]\] )?)?\/([^/\n]*)$/.exec(before);
  let inline=false;
  if(!match){const mid=/\S[ \u3000]\/([^\s/]*)$/.exec(before);if(mid){match=[mid[0],'',mid[1]];inline=true;}}
  if(!match || /^\s/.test(match[2])) return null;
  const tree = ensureSyntaxTree(state,Math.min(state.doc.length,line.to+256),30) || syntaxTree(state);
  for(let node=tree.resolveInner(selection.head,-1);node;node=node.parent) {
    if(['FencedCode','CodeBlock','InlineCode','HTMLBlock','Link','Image','LinkDestination'].includes(node.name)) return null;
  }
  const query = match[2].trim().toLowerCase();
  const words = query.split(/\s+/).filter(Boolean);
  const labels=uiMessages(state).commands;
  const options = commands.map(command=>({...command,label:labels[command.id][0],description:labels[command.id][1]}))
    .filter(command=>words.every(word=>(command.label+' '+command.description+' '+command.aliases+' '+spanishAliases[command.id]).toLowerCase().includes(word)));
  if(words.length){
    const leads=command=>(command.label+' '+command.description+' '+command.aliases+' '+spanishAliases[command.id]).toLowerCase().split(/\s+/).some(term=>term.startsWith(words[0]));
    options.sort((a,b)=>Number(leads(b))-Number(leads(a)));
  }
  if(inline&&!options.length) return null;
  return {from:line.from,to:selection.head,slash:inline?selection.head-match[2].length-1:line.from+before.indexOf('/'),indent:match[1],query,options,inline};
}

const menuState = StateField.define({
  create:()=>({open:false,composing:false,selected:0}),
  update(value,tr) {
    let isComposing = value.composing;
    let compositionEnded = false;
    for(const effect of tr.effects) {
      if(effect.is(composing)) { isComposing=effect.value;compositionEnded=!effect.value; }
      if(effect.is(closeMenu)) return {open:false,composing:isComposing,selected:0};
    }
    const typed = tr.docChanged && !tr.isUserEvent('undo') && !tr.isUserEvent('redo');
    if(isComposing || tr.state.readOnly || (!value.open && !typed && !compositionEnded)) return {open:false,composing:isComposing,selected:0};
    const next = context(tr.state);
    if(!next) return {open:false,composing:isComposing,selected:0};
    let selected = value.open && value.query===next.query ? value.selected : 0;
    for(const effect of tr.effects) if(effect.is(selectCommand)) selected=effect.value;
    selected=Math.max(0,Math.min(selected,next.options.length-1));
    return {...next,open:true,composing:isComposing,selected};
  },
  provide:field=>[
    showTooltip.from(field,value=>value.open ? {
      pos:value.slash,above:false,strictSide:false,arrow:false,create:createTooltip
    } : null),
    EditorView.contentAttributes.from(field,value=>({
      'aria-haspopup':'listbox','aria-expanded':String(value.open),
      ...(value.open ? {'aria-controls':'acdian-slash-menu',
        ...(value.options[value.selected] ? {'aria-activedescendant':'acdian-slash-'+value.options[value.selected].id} : {})} : {})
    }))
  ]
});

export function tableSource(rows,columns) {
  const row='|'+Array(columns).fill('  ').join('|')+'|';
  return [row,'|'+Array(columns).fill(' --- ').join('|')+'|',...Array(Math.max(0,rows-1)).fill(row)].join('\n');
}
function insertTable(view,menu,rows,columns) {
  const {state}=view,line=state.doc.lineAt(menu.to);
  const suffix=line.text.slice(menu.to-line.from).trim();
  const above=line.number>1&&state.doc.line(line.number-1).text.trim()?'\n':'';
  const below=line.number<state.doc.lines&&state.doc.line(line.number+1).text.trim()?'\n':'';
  const insert=above+tableSource(rows,columns)+(suffix?'\n\n'+suffix:'')+below;
  view.dispatch({
    changes:{from:line.from,to:line.to,insert},selection:{anchor:line.from+above.length+2},
    effects:closeMenu.of(null),annotations:isolateHistory.of('full'),
    userEvent:'input.slash-command',scrollIntoView:true
  });
  view.focus();return true;
}

function insertDivider(view,menu) {
  const {state}=view,line=state.doc.lineAt(menu.to);
  const suffix=line.text.slice(menu.to-line.from).trim();
  const above=line.number>1&&state.doc.line(line.number-1).text.trim()?'\n':'';
  const insert=above+'--- \n'+suffix;
  view.dispatch({
    changes:{from:line.from,to:line.to,insert},selection:{anchor:line.from+above.length+5},
    effects:closeMenu.of(null),annotations:isolateHistory.of('full'),
    userEvent:'input.slash-command',scrollIntoView:true
  });
  view.focus();return true;
}

function applyInline(view,menu,command,size) {
  const {state}=view,space=/[ \u3000]/.test(state.doc.sliceString(menu.slash-1,menu.slash))?1:0;
  const cutFrom=menu.slash-space,cutTo=menu.to,line=state.doc.lineAt(cutTo);
  if(!command.table&&!command.divider&&!command.action&&!command.special) {
    const cutTr=state.update({changes:{from:cutFrom,to:cutTo},selection:{anchor:cutFrom}});
    const spec=blockSpec(cutTr.state,command.id);
    if(spec) {
      const changes=cutTr.changes.compose(cutTr.state.changes(spec.changes));
      view.dispatch({changes,selection:spec.selection,effects:closeMenu.of(null),annotations:isolateHistory.of('full'),userEvent:'input.slash-command',scrollIntoView:true});
    } else {
      view.dispatch({changes:cutTr.changes,selection:cutTr.selection,effects:closeMenu.of(null),annotations:isolateHistory.of('full'),userEvent:'delete.slash-command',scrollIntoView:true});
    }
    view.focus();return true;
  }
  const trailing=line.text.slice(cutTo-line.from);
  let tailInsert,anchorOffset;
  if(command.table) {
    const below=line.number<state.doc.lines&&state.doc.line(line.number+1).text.trim()?'\n':'';
    tailInsert='\n\n'+tableSource(size?.rows||3,size?.columns||3)+below;
    anchorOffset=4;
  } else if(command.divider) {
    tailInsert='\n\n--- \n';
    anchorOffset=7;
  } else if(command.action) {
    tailInsert='\n\n';
    anchorOffset=2;
  } else {
    tailInsert='\n\n'+command.insert;
    anchorOffset=2+(command.caret??command.insert.length);
  }
  const changes=trailing?[{from:cutFrom,to:cutTo},{from:line.to,insert:tailInsert}]:[{from:cutFrom,to:cutTo,insert:tailInsert}];
  view.dispatch({changes,selection:{anchor:cutFrom+trailing.length+anchorOffset},effects:closeMenu.of(null),annotations:isolateHistory.of('full'),userEvent:'input.slash-command',scrollIntoView:true});
  view.focus();
  if(command.action)view.state.facet(slashActions)[command.action]?.(view);
  return true;
}

function applyCommand(view,id,size) {
  const menu=view.state.field(menuState),command=menu.options?.find(option=>option.id===id);
  if(!menu.open || !command || view.state.readOnly) return false;
  if(menu.inline) return applyInline(view,menu,command,size);
  if(command.table) return insertTable(view,menu,size?.rows||3,size?.columns||3);
  if(command.divider) return insertDivider(view,menu);
  if(command.action) {
    view.dispatch({changes:{from:menu.from,to:menu.to,insert:menu.indent},selection:{anchor:menu.from+menu.indent.length},effects:closeMenu.of(null),userEvent:'delete.slash-command'});
    view.focus();view.state.facet(slashActions)[command.action]?.(view);return true;
  }
  const suffix=view.state.doc.lineAt(menu.to).text.slice(menu.to-view.state.doc.lineAt(menu.to).from);
  let insert=command.insert;
  let to=menu.to;
  if(command.id==='code' && suffix) { insert='```\n'+suffix+'\n```';to+=suffix.length; }
  else if(command.id==='callout' && suffix) { insert+=suffix;to+=suffix.length; }
  insert=menu.indent+insert;
  const anchor=menu.from+menu.indent.length+(command.caret ?? command.insert.length);
  view.dispatch({
    changes:{from:menu.from,to,insert},selection:{anchor},
    effects:closeMenu.of(null),annotations:isolateHistory.of('full'),
    userEvent:'input.slash-command',scrollIntoView:true
  });
  view.focus();return true;
}

function createTooltip(view) {
  const dom=document.createElement('div');dom.className='cm-slash-menu';dom.id='acdian-slash-menu';
  dom.setAttribute('role','listbox');
  const title=document.createElement('div');title.className='cm-slash-title';
  const list=document.createElement('div');list.className='cm-slash-options';
  dom.append(title,list);
  const GRID=8,picker=document.createElement('div');picker.className='cm-table-picker';picker.hidden=true;
  const pickerLabel=document.createElement('div');pickerLabel.className='cm-table-picker-label';
  const grid=document.createElement('div');grid.className='cm-table-picker-grid';
  picker.append(grid,pickerLabel);
  let size={rows:3,columns:3};
  const paint=()=>{
    for(const cell of grid.children)cell.classList.toggle('cm-table-picker-on',Number(cell.dataset.row)<=size.rows&&Number(cell.dataset.column)<=size.columns);
    pickerLabel.textContent=`${size.rows} × ${size.columns}`;
  };
  for(let row=1;row<=GRID;row++)for(let column=1;column<=GRID;column++) {
    const cell=document.createElement('div');cell.className='cm-table-picker-cell';cell.dataset.row=String(row);cell.dataset.column=String(column);
    cell.addEventListener('mouseenter',()=>{size={rows:row,columns:column};paint();});
    cell.addEventListener('click',()=>applyCommand(view,'table',{rows:row,columns:column}));
    grid.append(cell);
  }
  picker.addEventListener('mousedown',event=>event.preventDefault());
  view.dom.append(picker);
  const placePicker=()=>{
    const menu=view.state.field(menuState),option=list.querySelector('[data-command="table"]');
    const show=menu.open&&menu.options[menu.selected]?.table&&option;
    if(!show){picker.hidden=true;return;}
    if(picker.hidden){size={rows:3,columns:3};paint();}
    picker.hidden=false;
    const host=view.dom.getBoundingClientRect(),box=dom.getBoundingClientRect(),row=option.getBoundingClientRect();
    const width=picker.offsetWidth,left=box.right+6+width<=innerWidth?box.right+6:box.left-6-width;
    picker.style.left=(left-host.left)+'px';picker.style.top=(Math.max(8,Math.min(row.top,innerHeight-picker.offsetHeight-8))-host.top)+'px';
  };
  let signature='',selected=-1;
  const render=()=>{
    const menu=view.state.field(menuState);
    if(!menu.open)return;
    const strings=uiMessages(view.state);
    title.textContent=strings.menuTitle;dom.setAttribute('aria-label',strings.menuTitle);
    const nextSignature=view.state.facet(editorLanguage)+'|'+menu.query+'|'+menu.options.map(option=>option.id).join(',');
    if(signature!==nextSignature){
      signature=nextSignature;list.replaceChildren();
      if(!menu.options.length){const empty=document.createElement('div');empty.className='cm-slash-empty';empty.textContent=strings.menuEmpty;list.append(empty);}
      for(const [index,command] of menu.options.entries()){
        const option=document.createElement('button');option.type='button';option.tabIndex=-1;option.className='cm-slash-option';option.dataset.command=command.id;
        option.setAttribute('role','option');option.id='acdian-slash-'+command.id;
        const icon=document.createElement('span');icon.className='cm-slash-icon';icon.textContent=command.icon;icon.setAttribute('aria-hidden','true');
        const label=document.createElement('span');label.className='cm-slash-label';label.textContent=command.label;
        option.append(icon,label);
        option.addEventListener('mousedown',event=>event.preventDefault());
        option.addEventListener('click',()=>applyCommand(view,command.id));
        option.addEventListener('mousemove',()=>{if(view.state.field(menuState).selected!==index)view.dispatch({effects:selectCommand.of(index)});});
        list.append(option);
      }
      selected=-1;
    }
    for(const [index,option] of [...list.querySelectorAll('[role="option"]')].entries()) option.setAttribute('aria-selected',String(index===menu.selected));
    const active=list.querySelector('[aria-selected="true"]');
    if(active)dom.setAttribute('aria-activedescendant',active.id);else dom.removeAttribute('aria-activedescendant');
    if(selected!==menu.selected && active){
      if(active.offsetTop<list.scrollTop)list.scrollTop=active.offsetTop;
      else if(active.offsetTop+active.offsetHeight>list.scrollTop+list.clientHeight)list.scrollTop=active.offsetTop+active.offsetHeight-list.clientHeight;
    }
    selected=menu.selected;
    requestAnimationFrame(placePicker);setTimeout(placePicker,60);
  };
  render();return {dom,update:render,destroy(){picker.remove();}};
}

function moveSelection(view,delta) {
  const menu=view.state.field(menuState);
  if(!menu.open || !menu.options.length || view.composing) return false;
  view.dispatch({effects:selectCommand.of((menu.selected+delta+menu.options.length)%menu.options.length)});return true;
}
function accept(view) {
  const menu=view.state.field(menuState);
  if(view.composing || !menu.open || !menu.options.length) return false;
  return applyCommand(view,menu.options[menu.selected].id);
}

export function slashCommands(actions={}) {return [
  slashActions.of(actions),menuState,
  Prec.highest(keymap.of([
    {key:'ArrowDown',run:view=>moveSelection(view,1)},
    {key:'ArrowUp',run:view=>moveSelection(view,-1)},
    {key:'Enter',run:accept},{key:'Tab',run:accept},
    {key:'Escape',run(view){if(!view.state.field(menuState).open)return false;view.dispatch({effects:closeMenu.of(null)});return true;}}
  ])),
  EditorView.domEventHandlers({
    blur(_event,view){
      const current=view.state.field(menuState),effects=[];
      if(current.open)effects.push(closeMenu.of(null));
      if(current.composing)effects.push(composing.of(false));
      if(effects.length)view.dispatch({effects});
    },
    compositionstart(_event,view){view.dispatch({effects:composing.of(true)});},
    compositionend(_event,view){view.dispatch({effects:composing.of(false)});}
  })
];}
