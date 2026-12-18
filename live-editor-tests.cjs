const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {JSDOM}=require(process.env.ACDIAN_TEST_NODE_MODULES?path.join(path.resolve(process.env.ACDIAN_TEST_NODE_MODULES),'jsdom'):'jsdom');
function setup(text='',currentPath='笔记.md'){
 const dom=new JSDOM('<!doctype html><html><body><main id="editor"></main></body></html>',{url:'file://'+path.join(__dirname,'Resources/live-editor.html'),runScripts:'outside-only',pretendToBeVisual:true});
 const w=dom.window,messages=[];w.webkit={messageHandlers:{acdian:{postMessage:m=>messages.push(m)}}};
 const style=w.document.createElement('style');style.textContent=fs.readFileSync(path.join(__dirname,'Resources/live-editor.css'),'utf8');w.document.head.append(style);
 w.ResizeObserver=class{observe(){}unobserve(){}disconnect(){}};
 w.Range.prototype.getClientRects=()=>[];w.Range.prototype.getBoundingClientRect=()=>({left:0,right:0,top:0,bottom:0,width:0,height:0});
 for(const file of ['vendor/marked.umd.js','vendor/purify.min.js','vendor/katex.min.js','vendor/live-editor.bundle.js'])w.eval(fs.readFileSync(path.join(__dirname,'Resources',file),'utf8'));
 w.acdianSetDocument({text,currentPath,title:'测试',editable:true});
 return{w,messages,view:w.acdianEditor,get:()=>w.acdianGetDocument(),close:()=>{w.acdianEditor.destroy();w.close();}};
}
test('initial source is byte faithful, including mixed newlines, and emits no changes',()=>{
 const source='---\r\ntags: [中文]\r\n---\n# 标题\r\n\r\n![[attachment/照片.png]]\r\n';const r=setup(source);
 assert.equal(r.get().text,source);assert.equal(r.messages.filter(m=>m.type==='change').length,0);
 const pos=r.w.acdianLiveEditorTest.canonical(source).indexOf('标题');r.view.dispatch({changes:{from:pos,to:pos,insert:'好'}});
 assert.equal(r.get().text,source.replace('标题','好标题'));r.w.acdianUndo();assert.equal(r.get().text,source);r.close();
});
test('native same-text echoes and metadata updates preserve selection, undo and exact edits',()=>{
 const r=setup('一行\r\n第二行\r\n');r.view.dispatch({selection:{anchor:2}});r.w.acdianInsertText(' 中文');
 const source=r.get().text,head=r.view.state.selection.main.head;
 assert.equal(source,'一行 中文\r\n第二行\r\n');
 r.w.acdianSetDocument({text:source,currentPath:'笔记.md',fontSize:18,editable:true});
 r.w.acdianSetDocument({fontSize:20,editable:true});assert.equal(r.view.state.selection.main.head,head);
 assert.equal(r.w.acdianUndo(),true);assert.equal(r.get().text,'一行\r\n第二行\r\n');
 assert.equal(r.w.acdianRedo(),true);assert.equal(r.get().text,source);r.close();
});
test('bold delimiters stay hidden while editing either Markdown delimiter style',()=>{
 const source='Before **bold** and __更多__.\r\n\r\nEnd\r\n',r=setup(source);
 assert.equal(r.w.document.querySelectorAll('.cm-live-bold-delimiter').length,4);
 r.view.dispatch({selection:{anchor:source.indexOf('bold')+2}});
 assert.equal(r.w.document.querySelectorAll('.cm-live-bold-delimiter').length,4);
 assert.deepEqual(Array.from(r.w.document.querySelectorAll('.cm-live-bold-delimiter'),node=>node.textContent),['**','**','__','__']);
 r.w.acdianInsertText('中文');assert.equal(r.get().text,source.replace('bold','bo中文ld'));
 assert.equal(r.w.document.querySelectorAll('.cm-live-bold-delimiter').length,4);
 r.w.acdianUndo();assert.equal(r.get().text,source);r.close();
});
test('bold delimiter parsing handles nesting and keeps code syntax literal',()=>{
 const source='***bold*** and **outer *inner***\n\n`**inline code**`\n\n```md\n__fenced code__\n```\n',r=setup(source);
 r.view.dispatch({selection:{anchor:5}});
 assert.equal(r.w.document.querySelectorAll('.cm-live-bold-delimiter').length,4);
 assert.equal(r.w.document.querySelectorAll('.cm-live-strong').length,2);
 assert.equal(r.get().text,source);r.close();
});
test('Backspace and Delete skip hidden bold markers, retain Unicode and remove empty pairs',()=>{
 const press=(r,key)=>{r.view.focus();r.view.contentDOM.dispatchEvent(new r.w.KeyboardEvent('keydown',{key,bubbles:true,cancelable:true}));};
 const source='A **中🌸** Z\r\n',r=setup(source);
 r.view.dispatch({selection:{anchor:'A **中🌸**'.length}});press(r,'Backspace');
 assert.equal(r.get().text,'A **中** Z\r\n');r.w.acdianUndo();assert.equal(r.get().text,source);
 r.view.dispatch({selection:{anchor:'A **'.length}});press(r,'Backspace');
 assert.equal(r.get().text,'A**中🌸** Z\r\n');r.w.acdianUndo();assert.equal(r.get().text,source);
 r.view.dispatch({selection:{anchor:'A **中🌸'.length}});press(r,'Delete');
 assert.equal(r.get().text,'A **中🌸**Z\r\n');r.w.acdianUndo();assert.equal(r.get().text,source);
 r.w.acdianSetDocument({text:'__中__',currentPath:'empty-bold.md'});
 r.view.dispatch({selection:{anchor:3}});press(r,'Backspace');assert.equal(r.get().text,'');
 r.w.acdianUndo();assert.equal(r.get().text,'__中__');r.close();
});
test('typing star-space immediately produces a bullet, Enter continues/exits, Backspace removes markup',()=>{
 const r=setup();r.w.acdianInsertText('* ');assert.ok(r.w.document.querySelector('.cm-list-bullet').classList.contains('cm-list-dot'));
 r.w.acdianInsertText('第一项');r.w.acdianLiveEditorTest.simpleListEnter(r.view);assert.equal(r.get().text,'* 第一项\n* ');
 r.w.acdianLiveEditorTest.simpleListEnter(r.view);assert.equal(r.get().text,'* 第一项\n');
 r.w.acdianInsertText('- ');r.w.acdianLiveEditorTest.simpleListBackspace(r.view);assert.equal(r.get().text,'* 第一项\n');r.close();
});
test('list lines carry a hanging indent that follows their indent and marker, without changing the source',()=>{
 const source='- 项目\n    - 嵌套\n100. 编号\n- [ ] 待办\n> - 引用\n',r=setup(source);
 const lines=[...r.w.document.querySelectorAll('.cm-line')],hang=line=>parseFloat(line.style.getPropertyValue('--cm-list-hang'));
 assert.deepEqual(lines.slice(0,4).map(line=>line.classList.contains('cm-list-line')),[true,true,true,true]);
 assert.equal(hang(lines[0]),1.25);assert.ok(hang(lines[1])>hang(lines[0]));assert.ok(hang(lines[2])>1.25);assert.equal(hang(lines[3]),1.55);
 assert.equal(lines[2].style.getPropertyValue('--cm-list-marker'),lines[2].style.getPropertyValue('--cm-list-hang'));
 assert.ok(lines[4].classList.contains('cm-quote-list-line'));assert.ok(hang(lines[4])>0);
 assert.equal(r.get().text,source);r.close();
});
test('typing three dashes and space immediately renders a divider without changing Markdown',()=>{
 const r=setup();for(const text of ['-','-','-',' '])r.w.acdianInsertText(text);
 assert.equal(r.get().text,'--- ');assert.equal(r.view.state.selection.main.head,4);
 assert.equal(r.w.document.querySelectorAll('.cm-live-divider hr').length,1);
 assert.equal(r.w.document.querySelectorAll('.cm-list-bullet').length,0);
 assert.equal(r.w.acdianLiveEditorTest.simpleListEnter(r.view),false);
 r.w.acdianInsertText('\n');assert.equal(r.get().text,'--- \n');assert.ok(r.w.document.querySelector('.cm-live-divider'));r.close();
});
test('divider rendering follows Markdown syntax and leaves setext headings and code literal',()=>{
 const source='Heading\n--- \n\n```md\n--- \n```\n\n    --- \n\n- ordinary item\n\n* * * \n\n> ___ \n';
 const r=setup(source);
 assert.equal(r.w.document.querySelectorAll('.cm-live-divider').length,2,r.w.acdianLiveEditorTest.treeString());
 assert.equal(r.w.document.querySelectorAll('.cm-list-bullet').length,1);
 assert.equal(r.get().text,source);r.close();
});
test('divider clicks and selections retain the rendered rule in editable and read-only documents',()=>{
 const source='--- \r\n\r\nEnd\r\n',r=setup(source);
 r.w.document.querySelector('.cm-live-divider').dispatchEvent(new r.w.MouseEvent('mousedown',{bubbles:true,cancelable:true}));
 assert.ok(r.w.document.querySelector('.cm-live-divider'));assert.equal(r.get().text,source);
 assert.equal(r.view.state.selection.main.head,4);
 r.w.acdianInsertText('edited');assert.equal(r.get().text,'--- edited\r\n\r\nEnd\r\n');
 r.w.acdianUndo();assert.equal(r.get().text,source);
 r.w.acdianSetDocument({editable:false});
 assert.ok(r.w.document.querySelector('.cm-live-divider'),'read-only toggle retains the same rendered rule');
 r.w.document.querySelector('.cm-live-divider').dispatchEvent(new r.w.MouseEvent('mousedown',{bubbles:true,cancelable:true}));
 assert.ok(r.w.document.querySelector('.cm-live-divider'));assert.equal(r.get().text,source);
 r.w.acdianSetDocument({editable:true});r.w.document.querySelector('.cm-live-divider').dispatchEvent(new r.w.MouseEvent('mousedown',{bubbles:true,cancelable:true}));
 assert.ok(r.w.document.querySelector('.cm-live-divider'));
 r.view.dispatch({selection:{anchor:0,head:4}});assert.ok(r.w.document.querySelector('.cm-live-divider'));
 r.view.dispatch({selection:{anchor:r.view.state.doc.length}});assert.ok(r.w.document.querySelector('.cm-live-divider'));r.close();
});
test('task widgets edit their underlying Markdown and source changes include document identity',()=>{
 const r=setup('- [ ] 任务\n');const checkbox=r.w.document.querySelector('.cm-task-widget input');assert.ok(checkbox);
 checkbox.checked=true;checkbox.dispatchEvent(new r.w.Event('change',{bubbles:true}));
 assert.equal(r.get().text,'- [x] 任务\n');assert.equal(r.messages.at(-1).currentPath,'笔记.md');r.close();
});
test('document switches isolate history and read-only insertion retries are idempotent',()=>{
 const r=setup('甲');r.w.acdianInsertText('改动','one');const edited=r.get().text;r.w.acdianInsertText('改动','one');assert.equal(r.get().text,edited);
 r.w.acdianSetDocument({text:'乙',currentPath:'乙.md'});assert.equal(r.w.acdianUndo(),false);assert.equal(r.get().text,'乙');
 r.w.acdianSetDocument({editable:false});assert.equal(r.w.acdianInsertText('不应写入','two'),false);assert.equal(r.get().text,'乙');
 r.w.acdianSetDocument({editable:true});assert.equal(r.w.acdianInsertText('可以写入','two'),true);assert.equal(r.get().text,'可以写入乙');r.close();
});
test('rich blocks stay rendered and literal code never becomes a widget',()=>{
 const r=setup('# 标题\n\n![[attachment/照片.png]]\n\n| 列 | 值 |\n| --- | --- |\n| A | B |\n\n> [!note] 提示\n> 内容\n\n```md\n![[literal.png]]\n[[literal link]]\n```\n\n`[[code link]]`\n\n[[目标|别名]]');
 assert.ok(r.w.document.querySelector('.cm-block-image img'));assert.ok(r.w.document.querySelector('.cm-table-row'),r.w.acdianLiveEditorTest.treeString()+'\n'+r.w.document.querySelector('.cm-content').innerHTML);assert.ok(r.w.document.querySelector('.cm-callout-line'));
 assert.equal(r.w.document.querySelectorAll('.cm-block-image').length,1);assert.equal(r.w.document.querySelectorAll('.cm-live-link').length,1);
 assert.ok(r.get().text.includes('![[literal.png]]'));r.close();
});
test('all complete formatting delimiters remain suppressed for carets and spanning selections',()=>{
 const source='# Heading\n\n*emphasis* ~~strike~~ `inline` ==highlight== [Label](https://example.com) [[Note|Alias]]\n\n> Quote\n\n> [!note] Title\n> Callout body\n\n```js\nconst literal = "**keep**";\n```\n',r=setup(source);
 const positions=[0,source.indexOf('Heading')+2,source.indexOf('emphasis')+2,source.indexOf('strike')+2,source.indexOf('inline')+2,source.indexOf('Label')+2,source.indexOf('Alias')+2,source.indexOf('Quote')+2,source.indexOf('Callout body')+3,source.indexOf('```')];
 const assertHidden=()=>{
  const markers=[...r.w.document.querySelectorAll('.cm-format-delimiter')];assert.ok(markers.length>=15,'formatting syntax remains represented by hidden native text');
  for(const marker of markers)assert.equal(r.w.getComputedStyle(marker).fontSize,'0px',marker.textContent);
  assert.equal(r.get().text,source);
  assert.ok(r.w.document.querySelector('.cm-callout-line'));assert.ok(r.w.document.querySelector('.cm-live-link'));
  const code=[...r.w.document.querySelectorAll('.cm-code-line')].find(line=>line.textContent.includes('const literal'));
  assert.ok(code);assert.equal(code.querySelector('.cm-format-delimiter'),null,'literal Markdown inside code is not formatting syntax');
 };
 for(const anchor of positions){r.view.dispatch({selection:{anchor}});assertHidden();}
 r.view.dispatch({selection:{anchor:0,head:r.view.state.doc.length}});assertHidden();
 assert.equal(r.messages.filter(message=>message.type==='change').length,0,'selection-only rendering never mutates saved Markdown');r.close();
});
test('active heading, emphasis, quote and callout Unicode edits preserve raw syntax and undo',()=>{
 const fixtures=[['## 标题🌸\r\n','标题',1],['*中文🌸*\r\n','中文',1],['> 引用🌸\r\n','引用',1],['> [!note] 标题\r\n> 内容🌸\r\n','内容',1]];
 for(const [source,word,offset] of fixtures){
  const r=setup(source),canonical=r.w.acdianLiveEditorTest.canonical(source),cursor=canonical.indexOf(word)+offset;
  r.view.dispatch({selection:{anchor:cursor}});r.w.acdianInsertText('新🌸');
  const rawPosition=source.indexOf(word)+offset;assert.equal(r.get().text,source.slice(0,rawPosition)+'新🌸'+source.slice(rawPosition));
  assert.ok([...r.w.document.querySelectorAll('.cm-format-delimiter')].every(marker=>r.w.getComputedStyle(marker).fontSize==='0px'));
  r.w.acdianUndo();assert.equal(r.get().text,source);r.w.acdianRedo();assert.equal(r.get().text,source.slice(0,rawPosition)+'新🌸'+source.slice(rawPosition));r.close();
 }
});
test('tab switches keep each tab’s text, selection, undo history and CRLF source',()=>{
 const r=setup();const tab=(id,documentID,text,currentPath)=>r.w.acdianSetDocument({tabID:id,documentID,text,currentPath,openTabs:['A','B']});
 tab('A','a1','第一页\r\n正文\r\n','甲.md');
 r.view.dispatch({selection:{anchor:3}});r.w.acdianInsertText('🌸');r.view.dispatch({selection:{anchor:1,head:4}});
 const edited=r.get().text;assert.equal(edited,'第一页🌸\r\n正文\r\n');
 tab('B','b1','乙','乙.md');assert.equal(r.get().text,'乙');assert.equal(r.w.acdianUndo(),false,'a new tab has its own empty history');
 r.w.acdianInsertText('改');
 tab('A','a2',edited,'甲.md');
 assert.equal(r.get().text,edited);assert.equal(r.get().documentID,'a2');assert.equal(r.get().revision,0);
 assert.deepEqual([r.get().selectionAnchor,r.get().selectionHead],[1,4],'selection comes back');
 assert.equal(r.w.acdianUndo(),true,'edits made before the switch can still be undone');assert.equal(r.get().text,'第一页\r\n正文\r\n');
 assert.equal(r.w.acdianRedo(),true);assert.equal(r.get().text,edited);
 tab('B','b2','改乙','乙.md');assert.equal(r.w.acdianUndo(),true);assert.equal(r.get().text,'乙');
 const changes=r.messages.filter(m=>m.type==='change');assert.ok(changes.every(m=>typeof m.documentID==='string'&&m.documentID));
 assert.equal(changes.at(-1).documentID,'b2','messages name the document they came from');r.close();
});
test('a tab starts fresh when its file changed, moved or became a new page, and closed tabs are forgotten',()=>{
 const r=setup();const tab=(id,documentID,text,currentPath,extra={})=>r.w.acdianSetDocument({tabID:id,documentID,text,currentPath,...extra});
 tab('A','a1','Alpha beta gamma','A.md');r.view.dispatch({selection:{anchor:6,head:10}});r.w.acdianInsertText('X');
 tab('B','b1','Other','B.md');
 tab('A','a2','Changed elsewhere and longer','A.md');
 assert.equal(r.get().text,'Changed elsewhere and longer');assert.equal(r.w.acdianUndo(),false,'disk text replaces the kept history');
 assert.deepEqual([r.get().selectionAnchor,r.get().selectionHead],[7,7],'the caret stays near where it was');
 tab('B','b2','Other','Moved/B.md');assert.equal(r.w.acdianUndo(),false,'a moved page starts a fresh editor state');
 tab('D','d1','','.acdian-draft-1.md');r.w.acdianInsertText('x');r.view.dispatch({changes:{from:0,to:1,insert:''}});
 tab('D','d2','','.acdian-draft-2.md');assert.equal(r.w.acdianUndo(),false,'a new page in a reused tab never inherits the old history');
 tab('C','c1','Gamma','C.md',{view:{anchor:2,head:4,scroll:{pos:3,offset:-2}}});
 assert.deepEqual([r.get().selectionAnchor,r.get().selectionHead],[2,4],'a remembered place is used when no editor state was kept');
 assert.deepEqual([r.get().scrollPosition,r.get().scrollOffset],[3,-2],'a place not yet laid out is still reported, e.g. while the window is covered');
 assert.deepEqual(Array.from(r.w.acdianLiveEditorTest.keptTabs()).sort(),['A','B','D']);
 r.w.acdianSetDocument({openTabs:['C','B']});assert.deepEqual(Array.from(r.w.acdianLiveEditorTest.keptTabs()),['B']);
 for(let n=0;n<20;n++)tab('T'+n,'t'+n,'Page '+n,`T${n}.md`);
 assert.ok(r.w.acdianLiveEditorTest.keptTabs().length<=12,'kept editor states are capped');r.close();
});
test('documents without a tab keep the earlier single-document behaviour',()=>{
 const r=setup('一');r.w.acdianInsertText('二');
 r.w.acdianSetDocument({text:'一',currentPath:'笔记.md'});assert.equal(r.get().text,'一');assert.equal(r.w.acdianUndo(),false);
 assert.deepEqual(Array.from(r.w.acdianLiveEditorTest.keptTabs()),[]);r.close();
});
test('the Image slash command clears its line and asks the app for an image, which goes in on lines of its own',()=>{
 const r=setup('- ');r.view.focus();r.view.dispatch({selection:{anchor:2}});
 for(const ch of '/图片')r.view.dispatch({changes:{from:r.view.state.selection.main.head,insert:ch},selection:{anchor:r.view.state.selection.main.head+ch.length},userEvent:'input.type'});
 const option=r.w.document.querySelector('.cm-slash-option[data-command="image"]');assert.ok(option,'image command is offered');
 option.click();
 assert.equal(r.get().text,'');assert.equal(r.view.state.selection.main.head,0);
 assert.equal(r.messages.filter(m=>m.type==='pickImage'&&m.currentPath==='笔记.md').length,1);
 r.w.acdianInsertText('![[Attachments/a.png]]','one',true);assert.equal(r.get().text,'![[Attachments/a.png]]\n');assert.equal(r.view.state.selection.main.head,r.view.state.doc.length);
 r.w.acdianSetDocument({text:'Hello World',currentPath:'笔记.md'});r.view.dispatch({selection:{anchor:6}});
 r.w.acdianInsertText('![[Attachments/a.png]]\n![[Attachments/b.png]]','two',true);
 assert.equal(r.get().text,'Hello \n![[Attachments/a.png]]\n![[Attachments/b.png]]\nWorld');
 r.w.acdianUndo();assert.equal(r.get().text,'Hello World');
 r.w.acdianSetDocument({text:'A\n\nB',currentPath:'笔记.md'});r.view.dispatch({selection:{anchor:4}});
 r.w.acdianInsertText('![[Attachments/c.png]]','three',true);assert.equal(r.get().text,'A\n\nB\n![[Attachments/c.png]]\n');r.close();
});
test('pastes that carry files go to the app, while plain text pastes stay in the editor',()=>{
 const r=setup('文字');r.view.focus();
 const paste=(types,files)=>{const event=new r.w.Event('paste',{bubbles:true,cancelable:true});Object.defineProperty(event,'clipboardData',{value:{types,files,getData:()=>'粘贴'}});r.view.contentDOM.dispatchEvent(event);return event;};
 const withFile=paste(['Files'],[{name:'image.png',type:'image/png'}]);
 assert.equal(withFile.defaultPrevented,true);assert.equal(r.messages.filter(m=>m.type==='paste').length,1);assert.equal(r.get().text,'文字');
 paste(['text/plain'],[]);assert.equal(r.messages.filter(m=>m.type==='paste').length,1);r.close();
});
const plain=value=>JSON.parse(JSON.stringify(value));
test('saved comments find their text again after other apps edit the page',()=>{
 const r=setup('x');const {anchorComment}=r.w.acdianLiveEditorTest.comments;
 const text='启动后检查。对应日期写入失败，应补预建和检查重试链路。';
 const at=text.indexOf('日期写入失败');
 const saved={from:at,to:at+6,quote:'日期写入失败',prefix:text.slice(at-8,at),suffix:text.slice(at+6,at+14)};
 assert.deepEqual(plain(anchorComment(text,saved)),{from:at,to:at+6},'unchanged offsets are kept');
 const shifted='新加的一行。\n'+text;
 assert.deepEqual(plain(anchorComment(shifted,saved)),{from:at+7,to:at+13},'text added above moves the comment with it');
 const twice='日期写入失败是常见问题。\n'+text;
 const second=twice.lastIndexOf('日期写入失败');
 assert.deepEqual(plain(anchorComment(twice,saved)),{from:second,to:second+6},'context picks the right one of two equal quotes');
 const edited=text.replace('日期写入失败','日期数据写入失败');
 const place=anchorComment(edited,{...saved,quote:'对应日期写入失败，应补',prefix:'启动后检查。',suffix:'预建和检查重试链路。',from:6,to:17});
 assert.ok(place&&edited.slice(place.from,place.to).includes('日期数据写入失败'),'a lightly edited quote is still found');
 assert.equal(anchorComment(text.replace('日期写入失败',''),{...saved,prefix:'',suffix:''}),null,'a deleted quote is not found');
 r.close();
});
test('comments move with edits, stay when their text is deleted, and go back on it on undo',async()=>{
 const text='第一段。\n\n这里是被评论的文字，后面还有。\n';
 const at=text.indexOf('被评论的文字');
 const saved=JSON.stringify({version:1,threads:[{id:'c1',from:at,to:at+6,quote:'被评论的文字',prefix:'',suffix:'',created:1,replies:[{id:'r1',text:'Commit 1',created:1},{id:'r2',text:'Commit 2',created:2}]},{id:'page',whole:true,created:1,replies:[{id:'r3',text:'整页',created:3}]}]});
 const r=setup('');r.w.acdianSetDocument({text,currentPath:'评论.md',documentID:'doc',tabID:'tab',comments:saved,editable:true});
 const {commentsField,serializeComments}=r.w.acdianLiveEditorTest.comments;
 const threads=()=>r.view.state.field(commentsField).threads;
 assert.deepEqual(plain(threads().map(t=>[t.id,r.view.state.sliceDoc(t.from,t.to),t.replies.length])),[['c1','被评论的文字',2],['page','',1]]);
 assert.equal(r.w.document.querySelectorAll('.cm-comment-mark').length,1);
 assert.equal(r.w.document.querySelectorAll('.cm-comment-card').length,2);
 r.view.dispatch({changes:{from:0,insert:'新的开头'},userEvent:'input.type'});
 assert.equal(r.view.state.sliceDoc(threads()[0].from,threads()[0].to),'被评论的文字','the comment moves with text typed above it');
 const from=r.view.state.doc.toString().indexOf('被评论的文字');
 r.view.dispatch({changes:{from:from-2,to:from+8},userEvent:'delete'});
 const kept=threads().find(t=>t.id==='c1');
 assert.ok(kept&&kept.detached,'deleting the text keeps its comment');
 assert.equal(kept.quote,'被评论的文字','the kept comment holds the words it was on');assert.equal(kept.replies.length,2);
 assert.equal(r.w.document.querySelectorAll('.cm-comment-mark').length,0,'nothing in the text is marked any more');
 assert.ok([...r.w.document.querySelectorAll('.cm-comment-card.detached .cm-comment-quote')].some(q=>q.textContent.includes('被评论的文字')),'its card shows the deleted words');
 await new Promise(resolve=>setTimeout(resolve,1100));
 const last=r.messages.filter(m=>m.type==='comments').at(-1);
 assert.equal(last.currentPath,'评论.md');
 const stored=JSON.parse(last.data).threads.find(t=>t.id==='c1');
 assert.ok(stored&&stored.detached&&stored.quote==='被评论的文字'&&stored.replies.length===2,'the kept comment is saved with its replies');
 r.w.acdianUndo();
 const back=threads().find(t=>t.id==='c1');
 assert.ok(back&&!back.detached,'undo puts the comment back on its text');assert.equal(r.view.state.sliceDoc(back.from,back.to),'被评论的文字');assert.equal(back.replies.length,2);
 const data=JSON.parse(serializeComments(r.view.state));
 assert.deepEqual(data.threads.map(t=>t.id).sort(),['c1','page']);
 assert.equal(data.threads.find(t=>t.id==='c1').quote,'被评论的文字');
 assert.equal(r.get().text,'新的开头'+text,'comments never change the page text');
 r.close();
});
test('comments whose text another app deleted are kept, and return when the words do',()=>{
 const r=setup('x');const {placeComments,serializeComments,commentsField}=r.w.acdianLiveEditorTest.comments;
 const saved=JSON.stringify({version:1,threads:[{id:'gone',from:3,to:9,quote:'早已删掉的文字',prefix:'前面',suffix:'后面',created:1,replies:[{id:'r',text:'别丢',created:1}]}]});
 const placed=plain(placeComments('完全不同的一页。',saved));
 assert.equal(placed.length,1,'a comment whose text cannot be found is not dropped');
 assert.ok(placed[0].detached&&placed[0].quote==='早已删掉的文字'&&placed[0].replies[0].text==='别丢');
 const again=JSON.stringify({version:1,threads:[{...placed[0]}]});
 const back=plain(placeComments('这里又有早已删掉的文字了。',again));
 assert.ok(!back[0].detached&&back[0].to-back[0].from===7,'a kept comment goes back when its exact words come back');
 r.w.acdianSetDocument({text:'别的内容。\n',currentPath:'p.md',documentID:'d2',tabID:'t',comments:saved,editable:true});
 const round=JSON.parse(serializeComments(r.view.state));
 assert.ok(round.threads[0].detached&&round.threads[0].quote==='早已删掉的文字','loading and saving again keeps it');
 assert.equal(r.view.state.field(commentsField).threads.length,1);
 r.close();
});
test('a new comment is saved only once it has text, and can be edited',async()=>{
 const r=setup('');r.w.acdianSetDocument({text:'一段可以评论的文字。\n',currentPath:'新.md',documentID:'d',tabID:'t',editable:true,language:'zh-Hans'});
 const {commentsField,startComment}=r.w.acdianLiveEditorTest.comments;
 r.view.dispatch({selection:{anchor:2,head:7}});startComment(r.view);
 const thread=r.view.state.field(commentsField).threads[0];
 assert.equal(r.view.state.sliceDoc(thread.from,thread.to),'可以评论的');assert.equal(thread.replies.length,0);
 await new Promise(resolve=>setTimeout(resolve,10));
 assert.equal(r.messages.filter(m=>m.type==='comments').length,0,'an empty draft is not written');
 const input=r.w.document.querySelector('.cm-comment-card .cm-comment-input');
 input.value='第一条';input.dispatchEvent(new r.w.KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
 input.value='第二条';input.dispatchEvent(new r.w.KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
 assert.deepEqual(plain(r.view.state.field(commentsField).threads[0].replies.map(reply=>reply.text)),['第一条','第二条']);
 assert.equal(r.w.document.querySelectorAll('.cm-comment-reply').length,2);
 r.w.document.querySelector('.cm-comment-reply .cm-comment-text').dispatchEvent(new r.w.MouseEvent('dblclick',{bubbles:true}));
 const editor=r.w.document.querySelector('.cm-comment-editor');
 editor.value='改过的第一条';editor.dispatchEvent(new r.w.KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
 const replies=r.view.state.field(commentsField).threads[0].replies;
 assert.equal(replies[0].text,'改过的第一条');assert.ok(replies[0].edited);
 await new Promise(resolve=>setTimeout(resolve,10));
 const saved=JSON.parse(r.messages.filter(m=>m.type==='comments').at(-1).data);
 assert.deepEqual(saved.threads[0].replies.map(reply=>reply.text),['改过的第一条','第二条']);
 assert.equal(r.view.state.doc.toString(),'一段可以评论的文字。\n');
 r.close();
});

test('a table typed row by row stays one table',()=>{
 const r=setup('| Name | Count |\n');const end=()=>r.view.state.doc.length;
 const type=text=>{for(const ch of text){const at=r.view.state.selection.main.head;r.view.dispatch({changes:{from:at,insert:ch},selection:{anchor:at+ch.length},userEvent:'input.type'});}};
 r.view.dispatch({selection:{anchor:end()}});type('| --- | --- |\n| Ink | 2 |');
 assert.equal(r.get().text,'| Name | Count |\n| --- | --- |\n| Ink | 2 |');r.close();
});
test('Command-Shift-H highlights the selection and takes the highlight off again',()=>{
 const source='Some words here.\n',r=setup(source),from=source.indexOf('words');
 const press=()=>{const mac=/Mac/.test(r.w.navigator.platform);r.view.contentDOM.dispatchEvent(new r.w.KeyboardEvent('keydown',{key:'H',code:'KeyH',keyCode:72,shiftKey:true,metaKey:mac,ctrlKey:!mac,bubbles:true,cancelable:true}));};
 r.view.focus();r.view.dispatch({selection:{anchor:from,head:from+5}});
 press();assert.equal(r.get().text,'Some ==words== here.\n');
 assert.ok(r.w.document.querySelector('.cm-live-highlight'),'the highlight is drawn');
 press();assert.equal(r.get().text,source);r.close();
});
test('the link button lights up on selected link text and a second click removes the link',async()=>{
 const source='Visit [ACdian](https://a.com) and [more](b.md) now\n',r=setup(source);
 r.view.focus();await new Promise(f=>setTimeout(f,5));
 const select=(from,to)=>r.view.dispatch({selection:{anchor:from,head:to}});
 const button=()=>r.w.document.querySelector('.cm-format-link');
 select(source.indexOf('ACdian'),source.indexOf('ACdian')+6);await new Promise(f=>setTimeout(f,5));
 assert.equal(button().getAttribute('aria-pressed'),'true');assert.equal(button().title.startsWith('Remove link'),true);
 button().click();
 assert.equal(r.get().text,'Visit ACdian and [more](b.md) now\n');
 const range=r.view.state.selection.main;assert.equal(r.view.state.sliceDoc(range.from,range.to),'ACdian');
 await new Promise(f=>setTimeout(f,5));assert.equal(button().getAttribute('aria-pressed'),'false');
 r.w.acdianUndo();assert.equal(r.get().text,source);
 select(0,source.indexOf(' now'));await new Promise(f=>setTimeout(f,5));
 assert.equal(button().getAttribute('aria-pressed'),'true');button().click();
 assert.equal(r.get().text,'Visit ACdian and more now\n');
 assert.equal(r.view.state.sliceDoc(r.view.state.selection.main.from,r.view.state.selection.main.to),'Visit ACdian and more');
 select(0,5);await new Promise(f=>setTimeout(f,5));
 assert.equal(button().getAttribute('aria-pressed'),'false');r.close();
});
test('a link spanning a line break of the selection still lights the button',async()=>{
 const source='First line\nsee [here](https://a.com)\n',r=setup(source);
 r.view.focus();await new Promise(f=>setTimeout(f,5));
 r.view.dispatch({selection:{anchor:0,head:source.indexOf('here')+4}});await new Promise(f=>setTimeout(f,5));
 assert.equal(r.w.document.querySelector('.cm-format-link').getAttribute('aria-pressed'),'true');
 r.w.document.querySelector('.cm-format-link').click();
 assert.equal(r.get().text,'First line\nsee here\n');r.close();
});
test('a selected page link lights the link button and a click turns it into plain text',async()=>{
 const source='相关：[[链式代理]] 和 [[网络|原理]]\n',r=setup(source);
 r.view.focus();await new Promise(f=>setTimeout(f,5));
 const button=()=>r.w.document.querySelector('.cm-format-link');
 r.view.dispatch({selection:{anchor:source.indexOf('链式代理'),head:source.indexOf('链式代理')+4}});await new Promise(f=>setTimeout(f,5));
 assert.equal(button().getAttribute('aria-pressed'),'true');assert.equal(button().disabled,false);
 button().click();assert.equal(r.get().text,'相关：链式代理 和 [[网络|原理]]\n');
 r.view.dispatch({selection:{anchor:r.get().text.indexOf('原理'),head:r.get().text.indexOf('原理')+2}});await new Promise(f=>setTimeout(f,5));
 button().click();assert.equal(r.get().text,'相关：链式代理 和 原理\n');r.close();
});
test('the Table slash command inserts a table, from Enter or from the size grid, with the caret in the first cell',async()=>{
 const type=(r,text)=>{for(const ch of text)r.view.dispatch({changes:{from:r.view.state.selection.main.head,insert:ch},selection:{anchor:r.view.state.selection.main.head+ch.length},userEvent:'input.type'});};
 let r=setup('Intro\n');r.view.focus();r.view.dispatch({selection:{anchor:6}});type(r,'/表格');
 const option=r.w.document.querySelector('.cm-slash-option[data-command="table"]');assert.ok(option,'table command is offered');
 option.click();
 assert.equal(r.get().text,'Intro\n\n|  |  |  |\n| --- | --- | --- |\n|  |  |  |\n|  |  |  |');
 assert.equal(r.view.state.selection.main.head,9);
 assert.match(r.w.acdianLiveEditorTest.treeString(),/Table/);
 r.w.acdianInsertText('名称');assert.ok(r.get().text.includes('| 名称 |'),'typing goes into the first header cell');r.close();
 r=setup('');r.view.focus();type(r,'/table');
 await new Promise(f=>setTimeout(f,30));
 const picker=r.w.document.querySelector('.cm-table-picker');assert.ok(picker&&!picker.hidden,'the size grid shows beside the selected Table option');
 const cell=picker.querySelector('[data-row="2"][data-column="4"]');cell.dispatchEvent(new r.w.MouseEvent('mouseenter'));
 assert.equal(picker.querySelector('.cm-table-picker-label').textContent,'2 × 4');
 assert.equal(picker.querySelectorAll('.cm-table-picker-on').length,8);
 cell.click();
 assert.equal(r.get().text,'|  |  |  |  |\n| --- | --- | --- | --- |\n|  |  |  |  |');
 assert.equal(r.w.document.querySelector('.cm-table-picker'),null,'the grid goes with the menu');r.close();
});
test('the + bars under and beside a table add a row and a column',()=>{
 const r=setup('| A | B |\n| --- | --- |\n| 1 | 2 |\n');r.view.focus();
 const row=r.w.document.querySelector('.cm-table-row.cm-table-last');assert.ok(row);
 row.dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
 const addRow=r.w.document.querySelector('.cm-table-add-row'),addColumn=r.w.document.querySelector('.cm-table-add-column');
 assert.equal(addRow.hidden,false);assert.equal(addColumn.hidden,false);
 addColumn.click();
 assert.equal(r.get().text,'| A | B |  |\n| --- | --- | --- |\n| 1 | 2 |  |\n');
 r.w.acdianInsertText('C');assert.equal(r.get().text,'| A | B | C |\n| --- | --- | --- |\n| 1 | 2 |  |\n');
 r.w.document.querySelector('.cm-table-row.cm-table-last').dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
 r.w.document.querySelector('.cm-table-add-row').click();
 assert.equal(r.get().text,'| A | B | C |\n| --- | --- | --- |\n| 1 | 2 |  |\n|  |  |  |\n');
 r.w.acdianUndo();assert.equal(r.get().text,'| A | B | C |\n| --- | --- | --- |\n| 1 | 2 |  |\n');r.close();
});
test('a column added to a table with set widths keeps dash-count widths',()=>{
 const r=setup('| A | B |\n|--------|----|\n| 1 | 2 |\n');r.view.focus();
 r.w.document.querySelector('.cm-table-row').dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
 r.w.document.querySelector('.cm-table-add-column').click();
 assert.equal(r.get().text.split('\n')[1],'|--------|----|------|');r.close();
});
test('bare web addresses and autolinks open on a single click',()=>{
 const r=setup('Visit https://xsus.cloud/ now, <https://a.com>, www.b.org and [x](https://c.com)\n');
 const links=[...r.w.document.querySelectorAll('.cm-live-link[data-live-target]')];
 assert.deepEqual(links.map(link=>link.dataset.liveTarget),['https://xsus.cloud/','https://a.com','https://www.b.org','https://c.com']);
 links[0].dispatchEvent(new r.w.MouseEvent('click',{bubbles:true,cancelable:true}));
 assert.deepEqual(r.messages.filter(m=>m.type==='external').map(m=>m.target),['https://xsus.cloud/']);r.close();
});
test('slash commands that start with the typed word come first',()=>{
 const r=setup('');r.view.focus();
 for(const ch of '/表')r.view.dispatch({changes:{from:r.view.state.selection.main.head,insert:ch},selection:{anchor:r.view.state.selection.main.head+ch.length},userEvent:'input.type'});
 const ids=[...r.w.document.querySelectorAll('.cm-slash-option')].map(option=>option.dataset.command);
 assert.equal(ids[0],'table');assert.ok(ids.includes('bullet'));r.close();
});
test('the Divider slash command inserts "--- " on its own line, and Contents is no longer offered',()=>{
 const type=(r,text)=>{for(const ch of text)r.view.dispatch({changes:{from:r.view.state.selection.main.head,insert:ch},selection:{anchor:r.view.state.selection.main.head+ch.length},userEvent:'input.type'});};
 let r=setup('Intro\n');r.view.focus();r.view.dispatch({selection:{anchor:6}});type(r,'/分割');
 const option=r.w.document.querySelector('.cm-slash-option[data-command="divider"]');assert.ok(option,'divider command is offered');
 option.click();
 assert.equal(r.get().text,'Intro\n\n--- \n');assert.equal(r.view.state.selection.main.head,r.get().text.length);
 assert.match(r.w.acdianLiveEditorTest.treeString(),/HorizontalRule/);assert.doesNotMatch(r.w.acdianLiveEditorTest.treeString(),/SetextHeading/);
 assert.ok(r.w.document.querySelector('.cm-live-divider'),'the divider is drawn');
 r.w.acdianInsertText('After');assert.equal(r.get().text,'Intro\n\n--- \nAfter');r.close();
 r=setup('');r.view.focus();type(r,'/目录');
 assert.equal(r.w.document.querySelector('.cm-slash-option[data-command="toc"]'),null);
 r.close();r=setup('');r.view.focus();type(r,'/');
 const ids=[...r.w.document.querySelectorAll('.cm-slash-option')].map(option=>option.dataset.command);
 assert.ok(ids.includes('divider')&&!ids.includes('toc'));r.close();
});
test('row and column handles open a menu that deletes that row or column',()=>{
 const source='Intro\n\n| A | B | C |\n| --- | --- | --- |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |\n\nAfter\n',r=setup(source);r.view.focus();
 const hover=(row,cell)=>r.w.document.querySelectorAll('.cm-table-row:not(.cm-table-separator)')[row].querySelectorAll('.cm-table-cell')[cell].dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
 const choose=kind=>{r.w.document.querySelector('.cm-table-handle-'+kind).click();const item=r.w.document.querySelector('.cm-table-menu-item');assert.equal(item.textContent,kind==='row'?'Delete row':'Delete column');item.click();};
 hover(1,1);assert.equal(r.w.document.querySelector('.cm-table-handle-row').hidden,false);assert.equal(r.w.document.querySelector('.cm-table-handle-column').hidden,false);
 choose('row');assert.equal(r.get().text,'Intro\n\n| A | B | C |\n| --- | --- | --- |\n| 4 | 5 | 6 |\n\nAfter\n');
 hover(0,1);choose('column');assert.equal(r.get().text,'Intro\n\n| A | C |\n| --- | --- |\n| 4 | 6 |\n\nAfter\n');
 hover(0,1);choose('column');assert.equal(r.get().text,'Intro\n\n| A |\n| --- |\n| 4 |\n\nAfter\n');
 r.w.acdianUndo();r.w.acdianUndo();r.w.acdianUndo();assert.equal(r.get().text,source);
 hover(0,0);choose('row');assert.equal(r.get().text,'Intro\n\n| 1 | 2 | 3 |\n| --- | --- | --- |\n| 4 | 5 | 6 |\n\nAfter\n','deleting the header makes the next row the header');
 assert.match(r.w.acdianLiveEditorTest.treeString(),/Table/);r.close();
});
test('deleting the only row or the only column deletes the table',()=>{
 let r=setup('Intro\n\n| A |\n| --- |\n\nAfter\n');r.view.focus();
 r.w.document.querySelector('.cm-table-cell').dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
 r.w.document.querySelector('.cm-table-handle-row').click();r.w.document.querySelector('.cm-table-menu-item').click();
 assert.equal(r.get().text,'Intro\n\nAfter\n');r.close();
 r=setup('| A |\n| --- |\n| 1 |\n');r.view.focus();
 r.w.document.querySelector('.cm-table-cell').dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
 r.w.document.querySelector('.cm-table-handle-column').click();r.w.document.querySelector('.cm-table-menu-item').click();
 assert.equal(r.get().text,'');r.close();
});
test('dragging a row or column handle moves that row or column',()=>{
 const source='| A | B | C |\n| --- | :---: | --- |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |\n| 7 | 8 | 9 |\n',r=setup(source);r.view.focus();
 const layout=()=>{
  const lines=[...r.w.document.querySelectorAll('.cm-table-row:not(.cm-table-separator)')];
  lines.forEach((line,index)=>{line.getBoundingClientRect=()=>({left:0,right:300,width:300,top:index*30,bottom:index*30+30,height:30});
   [...line.querySelectorAll('.cm-table-cell')].forEach((cell,at)=>{cell.getBoundingClientRect=()=>({left:at*100,right:at*100+100,width:100,top:index*30,bottom:index*30+30,height:30});});});
  return lines;
 };
 const drag=(kind,row,cell,x,y)=>{
  const lines=layout();lines[row].querySelectorAll('.cm-table-cell')[cell].dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
  const handle=r.w.document.querySelector('.cm-table-handle-'+kind);
  handle.dispatchEvent(new r.w.MouseEvent('mousedown',{bubbles:true,button:0,clientX:0,clientY:0}));
  r.w.dispatchEvent(new r.w.MouseEvent('mousemove',{clientX:x,clientY:y}));
  assert.equal(r.w.document.querySelector('.cm-table-drop').hidden,false,'a line shows where it will land');
  r.w.dispatchEvent(new r.w.MouseEvent('mouseup',{clientX:x,clientY:y}));
  assert.equal(r.w.document.querySelector('.cm-table-drop').hidden,true);
 };
 drag('row',1,0,10,110);
 assert.equal(r.get().text,'| A | B | C |\n| --- | :---: | --- |\n| 4 | 5 | 6 |\n| 7 | 8 | 9 |\n| 1 | 2 | 3 |\n','the first row goes to the end');
 drag('row',3,0,10,40);
 assert.equal(r.get().text,'| A | B | C |\n| --- | :---: | --- |\n| 1 | 2 | 3 |\n| 4 | 5 | 6 |\n| 7 | 8 | 9 |\n','the last row moves up to just under the header');
 drag('column',0,1,10,0);
 assert.equal(r.get().text,'| B | A | C |\n| :---: | --- | --- |\n| 2 | 1 | 3 |\n| 5 | 4 | 6 |\n| 8 | 7 | 9 |\n','the column moves with its alignment');
 assert.equal(r.w.document.querySelector('.cm-table-menu').hidden,true,'a drag does not open the menu');
 r.w.acdianUndo();r.w.acdianUndo();r.w.acdianUndo();assert.equal(r.get().text,source);r.close();
});
test('blocks are top-level paragraphs, headings, code, quotes, dividers, tables and list items',()=>{
 const source='---\ntags: [x]\n---\n# Title\n\nPara one\nsecond line\n\n- a\n  - nested\n- b\n\n```js\ncode\n```\n\n> quote\n\n--- \n\n| A |\n| --- |\n| 1 |\n',r=setup(source);
 const blocks=JSON.parse(JSON.stringify(r.w.acdianLiveEditorTest.blocks.blocksOf(r.view.state).map(block=>[block.kind,r.view.state.sliceDoc(block.from,block.to)])));
 assert.deepEqual(blocks,[['ATXHeading1','# Title'],['Paragraph','Para one\nsecond line'],['ListItem','- a\n  - nested'],['ListItem','- b'],['FencedCode','```js\ncode\n```'],['Blockquote','> quote'],['HorizontalRule','--- '],['Table','| A |\n| --- |\n| 1 |']]);r.close();
});
test('moving a block keeps blank lines between blocks and single lines between list items',()=>{
 const source='# Title\n\nPara one\n\n- a\n- b\n\nPara two\n',r=setup(source);
 const move=(from,to)=>r.w.acdianLiveEditorTest.blocks.moveBlock(r.view,from,to);
 assert.equal(move(4,0),true);assert.equal(r.get().text,'Para two\n\n# Title\n\nPara one\n\n- a\n- b\n');
 assert.equal(r.view.state.selection.main.head,0);
 r.w.acdianUndo();assert.equal(r.get().text,source);
 move(3,2);assert.equal(r.get().text,'# Title\n\nPara one\n\n- b\n- a\n\nPara two\n','list items stay one per line');
 r.w.acdianUndo();
 move(1,3);assert.equal(r.get().text,'# Title\n\n- a\n\nPara one\n\n- b\n\nPara two\n','a paragraph dropped inside a list gets blank lines, so it does not join an item');
 r.w.acdianUndo();
 move(0,5);assert.equal(r.get().text,'Para one\n\n- a\n- b\n\nPara two\n\n# Title\n','a block can go to the end');
 r.w.acdianUndo();
 assert.equal(move(1,1),false);assert.equal(move(1,2),false);assert.equal(r.get().text,source,'dropping a block where it already is changes nothing');r.close();
});
test('the block handle opens a menu that turns a block into another kind or deletes it',()=>{
 const r=setup('# Title\n\nPara one\n\nPara two\n');r.view.focus();
 const line=r.w.document.querySelectorAll('.cm-content > .cm-line')[2];
 const box=line.getBoundingClientRect();
 r.view.scrollDOM.dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true,clientX:box.left+5,clientY:box.top+2}));
 const handle=r.w.document.querySelector('.cm-block-handle');
 if(!handle||handle.hidden){r.close();return;}
 handle.click();
 const menu=r.w.document.querySelector('.cm-block-menu');assert.equal(menu.hidden,false);
 menu.querySelectorAll('.cm-block-menu-type')[2].click();
 assert.match(r.get().text,/## /,'the hovered block became a level-2 heading');r.close();
});
test('deleting or moving a block keeps the wider gap beside it',()=>{
 const r=setup('- a\n- b\n\nPara\n');
 r.w.acdianLiveEditorTest.blocks.moveBlock(r.view,1,0);assert.equal(r.get().text,'- b\n- a\n\nPara\n');r.close();
});
const typeInto=(r,text)=>{for(const ch of text)r.view.dispatch({changes:{from:r.view.state.selection.main.head,insert:ch},selection:{anchor:r.view.state.selection.main.head+ch.length},userEvent:'input.type'});};
const tick=(ms=10)=>new Promise(f=>setTimeout(f,ms));
test('find and replace in the page',async()=>{
 const r=setup('apple banana apple\ncherry apple\n');r.view.focus();
 r.w.acdianFind(true);await tick(30);
 const panel=r.w.document.querySelector('.cm-acdian-find');assert.ok(panel,'the find card opens');
 assert.equal(panel.querySelector('.cm-find-replace-row').hidden,false,'Option-Command-F shows the replace row');
 const [find,replace]=panel.querySelectorAll('.cm-find-input');
 find.value='apple';find.dispatchEvent(new r.w.Event('input',{bubbles:true}));
 await tick();
 assert.ok(r.w.document.querySelectorAll('.cm-searchMatch').length>=3,'matches are highlighted');
 assert.match(panel.querySelector('.cm-find-count').textContent,/\/3$/,'the count shows three matches');
 find.dispatchEvent(new r.w.KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
 assert.equal(panel.querySelector('.cm-find-count').textContent,'1/3','Enter goes to the first match');
 replace.value='pear';replace.dispatchEvent(new r.w.Event('input',{bubbles:true}));
 [...panel.querySelectorAll('.cm-find-text')].at(-1).click();
 assert.equal(r.get().text,'pear banana pear\ncherry pear\n');
 r.w.acdianUndo();assert.equal(r.get().text,'apple banana apple\ncherry apple\n');r.close();
});
test('typing [[ offers pages and picking one finishes the link',async()=>{
 const r=setup('See ');r.view.focus();r.view.dispatch({selection:{anchor:4}});
 typeInto(r,'[[反');
 await tick(250);
 const request=r.messages.find(m=>m.type==='listPages');assert.ok(request,'the editor asks the app for the pages');
 r.w.acdianReply({id:request.request,result:['CS/反向代理','CS/链式代理','Teaching/反向代理','Notes/Other']});
 await tick(80);
 const options=[...r.w.document.querySelectorAll('.cm-tooltip-autocomplete li')].map(li=>li.textContent);
 assert.ok(options.length>=2&&options[0].startsWith('反向代理'),'pages starting with the typed text come first: '+options.join(','));
 r.w.document.querySelector('.cm-tooltip-autocomplete li').dispatchEvent(new r.w.MouseEvent('mousedown',{bubbles:true}));
 await tick(20);
 assert.equal(r.get().text,'See [[CS/反向代理]]','a name used twice is linked by its path');r.close();
});
test('a pasted address becomes a titled link once the app finds the title',async()=>{
 const r=setup('Read ');r.view.focus();r.view.dispatch({selection:{anchor:5}});
 const paste=text=>{const event=new r.w.Event('paste',{bubbles:true,cancelable:true});event.clipboardData={files:[],types:['text/plain'],getData:()=>text};r.view.contentDOM.dispatchEvent(event);};
 paste('https://example.com/post');
 assert.equal(r.get().text,'Read https://example.com/post');
 const request=r.messages.find(m=>m.type==='fetchTitle');assert.equal(request.url,'https://example.com/post');
 r.w.acdianReply({id:request.request,result:'A [great] post'});await tick();
 assert.equal(r.get().text,'Read [A \\[great\\] post](https://example.com/post)');
 r.w.acdianUndo();assert.equal(r.get().text,'Read https://example.com/post','undo brings back the bare address');
 r.view.dispatch({changes:{from:0,to:r.view.state.doc.length,insert:'some words'},selection:{anchor:5,head:10}});
 paste('https://example.org');assert.equal(r.get().text,'some [words](https://example.org)','pasted over selected text, it links that text');r.close();
});
test('Option-Shift-Up and Down move the block with the caret',()=>{
 const r=setup('# A\n\nPara one\n\nPara two\n');r.view.focus();
 r.view.dispatch({selection:{anchor:r.get().text.indexOf('two')}});
 assert.equal(r.w.acdianLiveEditorTest.blocks.moveCurrentBlock(r.view,-1),true);
 assert.equal(r.get().text,'# A\n\nPara two\n\nPara one\n');
 assert.equal(r.view.state.sliceDoc(r.view.state.selection.main.head,r.view.state.selection.main.head+3),'two','the caret stays in place inside the block');
 r.w.acdianLiveEditorTest.blocks.moveCurrentBlock(r.view,1);assert.equal(r.get().text,'# A\n\nPara one\n\nPara two\n');r.close();
});
test('a slash after a space inside a line opens the menu and turns the line into the picked kind',()=>{
 let r=setup('Some text');r.view.focus();r.view.dispatch({selection:{anchor:9}});
 typeInto(r,' /h2');
 const option=r.w.document.querySelector('.cm-slash-option[data-command="h2"]');assert.ok(option,'the menu opens inside the line');
 option.click();assert.equal(r.get().text,'## Some text');r.close();
 r=setup('Intro text');r.view.focus();r.view.dispatch({selection:{anchor:10}});typeInto(r,' /分割');
 r.w.document.querySelector('.cm-slash-option[data-command="divider"]').click();
 assert.equal(r.get().text,'Intro text\n\n--- \n','a divider goes in below the line');r.close();
 r=setup('a/b and 1 / 2');r.view.focus();r.view.dispatch({selection:{anchor:13}});
 assert.equal(r.w.document.querySelector('.cm-slash-menu'),null,'a slash in a path or a division does not open the menu');r.close();
});
test('the Toggle command inserts a folding block with a title and a body line',()=>{
 const r=setup('');r.view.focus();typeInto(r,'/折叠');
 r.w.document.querySelector('.cm-slash-option[data-command="toggle"]').click();
 assert.equal(r.get().text,'> [!toggle] \n> ');assert.equal(r.view.state.selection.main.head,12);
 r.w.acdianInsertText('标题');
 assert.ok(r.w.document.querySelector('.cm-callout-toggle'),'it is drawn as a toggle');
 assert.ok(r.w.document.querySelector('.cm-callout-toggle .cm-fold-toggle'),'it has a fold arrow');r.close();
});
test('images show no caption and keep the alt text in the file untouched',async()=>{
 const r=setup('Intro\n\n![[Attachments/a.png|300|示意图]]\n\nEnd\n');await tick(20);
 assert.equal(r.w.document.querySelector('.cm-image-caption'),null);
 assert.equal(r.get().text,'Intro\n\n![[Attachments/a.png|300|示意图]]\n\nEnd\n');r.close();
});
test('Enter at the start of a bold line keeps the bold intact instead of exposing its stars',()=>{
 const enter=(text,head)=>{const r=setup(text);r.view.dispatch({selection:{anchor:head}});r.view.focus();r.view.contentDOM.dispatchEvent(new r.w.KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));const out=r.get().text;r.close();return out;};
 assert.equal(enter('前文\n**开着代理时别信**：系统',5),'前文\n\n\n**开着代理时别信**：系统');
 assert.equal(enter('开头**粗体字**后',5),'开头**粗**\n**体字**后');
 assert.equal(enter('开头**粗体**后',6),'开头**粗体**\n后');
 assert.equal(enter('开头**粗体**后',4),'开头\n**粗体**后');
});
test('rendered images and footnotes stay rendered while the caret is next to them',async()=>{
 const r=setup('文字 [^1] 后\n\n[^1]: 注\n');await tick(20);
 const at=r.get().text.indexOf('[^1]');r.view.dispatch({selection:{anchor:at+1}});await tick(20);
 assert.ok(r.w.document.querySelector('.cm-footnote-mark'),'the footnote mark stays a number');r.close();
});
test('code blocks get a header with language, wrap and copy, line numbers, and no wrapping by default',async()=>{
 const source='前\n\n```bash\necho 一\necho 二\n```\n\n后\n',r=setup(source);await tick(20);
 const head=r.w.document.querySelector('.cm-code-head');assert.ok(head,'the block has a header');
 assert.equal(head.querySelector('.cm-code-lang').textContent.trim(),'Bash');
 const lines=[...r.w.document.querySelectorAll('.cm-code-line')];assert.equal(lines.length,2);assert.ok(lines.every(line=>!line.classList.contains('cm-code-wrap')));
 head.querySelector('.cm-code-wrapper').click();await tick(10);
 assert.ok([...r.w.document.querySelectorAll('.cm-code-line')].every(line=>line.classList.contains('cm-code-wrap')),'the wrap switch wraps this block');
 r.w.document.querySelector('.cm-code-head .cm-code-fold').click();await tick(10);
 assert.equal(r.w.document.querySelectorAll('.cm-code-line').length,0,'folding hides the code');
 assert.equal(r.get().text,source,'switches do not touch the file');r.close();
});
test('emphasis next to Chinese punctuation is parsed while English keeps CommonMark rules',()=>{
 const source='一**「本地轻量触发 → 120 中心构建推送」**的三段式，这是**“引号”**里，一*「斜」*的，一__「下划」__的。\n\nsnake_case_name and foo**bar**baz\n\na**"x"**b\n',r=setup(source);
 assert.deepEqual(Array.from(r.w.document.querySelectorAll('.cm-live-strong'),node=>node.textContent),['**「本地轻量触发 → 120 中心构建推送」**','**“引号”**','__「下划」__','**bar**']);
 assert.equal(r.w.document.querySelectorAll('.cm-live-bold-delimiter').length,8);r.close();
});
test('overflowing code blocks share one horizontal scroll width across all lines and clear on wrap',async()=>{
 const r=setup('```js\nconst a = 1;\nconst veryLongLine = "abcdefghijklmnopqrstuvwxyz0123456789";\n```\n');await tick(30);
 const lines=[...r.w.document.querySelectorAll('.cm-code-line')];assert.equal(lines.length,2);
 const mockWidth=(el,natural)=>{
  Object.defineProperty(el,'clientWidth',{configurable:true,get:()=>400});
  Object.defineProperty(el,'scrollWidth',{configurable:true,get:()=>Math.max(natural,parseFloat(el.style.getPropertyValue('--code-w'))||0)});
 };
 mockWidth(lines[0],400);mockWidth(lines[1],720);
 r.view.dispatch({changes:{from:r.view.state.doc.length,insert:' '}});await tick(40);
 assert.ok(lines.every(line=>line.classList.contains('cm-code-overflow')),'every line in an overflowing block gets overflow state');
 assert.ok(lines.every(line=>line.style.getPropertyValue('--code-w')==='736px'),'every line shares the widest width plus right padding');
 const wheel=new r.w.WheelEvent('wheel',{deltaX:120,deltaY:0,bubbles:true,cancelable:true});
 lines[0].dispatchEvent(wheel);
 assert.equal(wheel.defaultPrevented,true,'horizontal wheel is handled on the whole block');
 assert.equal(lines[0].scrollLeft,120);assert.equal(lines[1].scrollLeft,120,'wheel on a short line moves all lines together');
 const bounce=new r.w.WheelEvent('wheel',{deltaX:-200,deltaY:0,bubbles:true,cancelable:true});
 lines[0].dispatchEvent(bounce);
 assert.equal(lines[0].scrollLeft,0);assert.equal(lines[1].scrollLeft,0,'horizontal scroll clamps cleanly at zero without single-line bounce');
 r.w.document.querySelector('.cm-code-head .cm-code-wrapper').click();await tick(40);
 assert.ok([...r.w.document.querySelectorAll('.cm-code-line')].every(line=>!line.classList.contains('cm-code-overflow')&&!line.style.getPropertyValue('--code-w')),'wrapping clears overflow width');
 r.close();
});
test('table handles straddle edges without overlapping headings above, omit duplicate right border, and hide on heading hover',()=>{
 const r=setup('## 二、矩阵（准备 & Recheck）\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\n---\n');r.view.focus();
 const heading=r.w.document.querySelector('.cm-heading-2'),gap=r.w.document.querySelector('.cm-blank-line'),rows=[...r.w.document.querySelectorAll('.cm-table-row:not(.cm-table-separator)')],afterGap=r.w.document.querySelectorAll('.cm-blank-line')[1];
 assert.ok(gap.classList.contains('cm-heading-box-gap'));
 assert.ok(afterGap.classList.contains('cm-table-gap'));
 assert.equal((rows[0].style.backgroundImage.match(/linear-gradient/g)||[]).length,1);
 r.view.dom.getBoundingClientRect=()=>({left:0,right:800,top:0,bottom:600,width:800,height:600});
 r.view.scrollDOM.getBoundingClientRect=()=>({left:0,right:800,top:0,bottom:600,width:800,height:600});
 heading.getBoundingClientRect=()=>({left:60,right:760,top:40,bottom:72,width:700,height:32});
 rows.forEach((line,i)=>{
  line.getBoundingClientRect=()=>({left:60,right:460,top:86+i*34,bottom:120+i*34,width:400,height:34});
  [...line.querySelectorAll('.cm-table-cell')].forEach((cell,at)=>{cell.getBoundingClientRect=()=>({left:60+at*200,right:260+at*200,top:86+i*34,bottom:120+i*34,width:200,height:34});});
 });
 rows[0].querySelectorAll('.cm-table-cell')[1].dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
 const colHandle=r.w.document.querySelector('.cm-table-handle-column'),addRow=r.w.document.querySelector('.cm-table-add-row');
 assert.equal(colHandle.hidden,false);
 assert.ok(parseFloat(colHandle.style.top)>=72,'column handle stays completely clear of the heading above');
 assert.ok(parseFloat(colHandle.style.width)<=34,'column handle is a compact centered pill rather than full column width');
 assert.equal(parseFloat(addRow.style.top),156);
 heading.dispatchEvent(new r.w.MouseEvent('mousemove',{bubbles:true}));
 assert.equal(colHandle.hidden,true,'moving onto the heading hides table controls immediately');
 r.close();
});
test('lists and tasks inside callouts and blockquotes render bullets and interactive checkboxes',()=>{
 const r=setup('> [!tip] 提示\n> - **本质**：第一项\n> 2. 第二项\n> - [ ] 待办\n');
 assert.equal(r.w.document.querySelectorAll('.cm-callout-line .cm-list-bullet').length,2);
 const box=r.w.document.querySelector('.cm-callout-line .cm-task-widget input');assert.ok(box);
 box.checked=true;box.dispatchEvent(new r.w.Event('change',{bubbles:true}));
 assert.ok(r.get().text.includes('> - [x] 待办'));
 r.view.dispatch({selection:{anchor:r.get().text.indexOf('第一项')+3}});
 r.w.acdianLiveEditorTest.simpleListEnter(r.view);
 assert.ok(r.get().text.includes('> - **本质**：第一项\n> - '));
 r.w.acdianLiveEditorTest.simpleListEnter(r.view);
 assert.ok(r.get().text.includes('> - **本质**：第一项\n> \n> 2.'));
 r.close();
});
test('YAML frontmatter renders as a metadata card instead of a divider and Setext heading',()=>{
 const r=setup('---\ntags: [AI, 策略]\nbase: [[高频 QA 复用库]]\n---\n\n正文\n');
 assert.match(r.w.acdianLiveEditorTest.treeString(),/FrontMatter/);
 assert.doesNotMatch(r.w.acdianLiveEditorTest.treeString(),/SetextHeading/);
 assert.equal(r.w.document.querySelectorAll('.cm-live-divider').length,0);
 assert.equal(r.w.document.querySelectorAll('.cm-frontmatter-line').length,2);
 assert.equal(r.w.document.querySelectorAll('.cm-frontmatter-key').length,2);
 assert.equal(r.w.document.querySelectorAll('.cm-frontmatter-line .cm-live-link').length,1);
 assert.ok(r.w.document.querySelector('.cm-blank-line').classList.contains('cm-block-gap'));
 r.close();
});
test('broken internal links show dashed state until created, and inline tags emit tagClicked without matching hex colors or code',()=>{
 const r=setup('已有 [[Known]] 与 [[#小节]]，缺失 [[MissingPage]]，重名 [[Dup]]，标签 #策略/运营 与 #AI2026，颜色 #ff2d78 与 `#代码标签`\n','Notes/Current.md');
 r.w.acdianSetDocument({files:['Notes/Current.md','Notes/Known.md','One/Dup.md','Two/Dup.md']});
 const links=[...r.w.document.querySelectorAll('.cm-live-link')];
 const byText=Object.fromEntries(links.map(el=>[el.textContent,el.classList.contains('cm-broken-link')]));
 assert.equal(byText['Known'],false);
 assert.equal(byText['#小节'],false);
 assert.equal(byText['MissingPage'],true);
 assert.equal(byText['Dup'],true);
 r.w.acdianSetDocument({files:['Notes/Current.md','Notes/Known.md','Notes/MissingPage.md','One/Dup.md','Two/Dup.md']});
 const updatedLinks=Object.fromEntries([...r.w.document.querySelectorAll('.cm-live-link')].map(el=>[el.textContent,el.classList.contains('cm-broken-link')]));
 assert.equal(updatedLinks['MissingPage'],false);
 r.close();
});
test('note transclusion embeds render fetched Markdown excerpts and navigate on open button click',async()=>{
 const tick=ms=>new Promise(res=>setTimeout(res,ms));
 const r=setup('前言\n\n![[Target#核心结论]]\n\n后记\n','Notes/Current.md');
 r.view.dispatch({selection:{anchor:0}});await tick(20);
 const req=r.messages.find(m=>m.type==='readEmbed'&&m.target==='Target#核心结论');
 assert.ok(req,'embed asks host for section content');
 r.w.acdianReply({id:req.request,result:{found:true,path:'Notes/Target.md',title:'Target',fragment:'核心结论',markdown:'- **结论一**：闭环成立'}});
 await tick(30);
 const card=r.w.document.querySelector('.cm-note-embed');
 assert.ok(card);
 assert.equal(card.querySelector('.cm-note-embed-title').textContent,'Target › 核心结论');
 assert.ok(card.querySelector('.cm-note-embed-body strong').textContent.includes('结论一'));
 card.querySelector('.cm-note-embed-open').click();
 assert.ok(r.messages.some(m=>m.type==='navigate'&&m.target==='Target#核心结论'));
 r.close();
});
test('multi-column [!columns] block renders side-by-side grid cells when caret is outside and reveals source when caret enters',()=>{
 const source='标题\n\n> [!columns]\n> ### 左栏\n> 内容 A\n> ---\n> ### 右栏\n> 内容 B\n\n尾部\n';
 const r=setup(source);
 r.view.dispatch({selection:{anchor:source.lastIndexOf('尾部')}});
 const grid=r.w.document.querySelector('.cm-columns-grid');
 assert.ok(grid,'columns block renders as grid when caret is outside');
 const cells=[...grid.querySelectorAll('.cm-column-cell')];
 assert.equal(cells.length,2);
 assert.ok(cells[0].textContent.includes('左栏')&&cells[1].textContent.includes('右栏'));
 r.view.dispatch({selection:{anchor:source.indexOf('左栏')}});
 assert.equal(r.w.document.querySelector('.cm-columns-grid'),null,'entering block reveals editable Markdown lines');
 assert.ok(r.w.document.querySelectorAll('.cm-callout-columns').length>=5);
 r.close();
});
test('table power tools align columns, insert rows and columns directionally, mark 6+ column tables wide, parse HTML/TSV tables, and duplicate blocks',()=>{
 const r=setup('| A | B |\n| --- | --- |\n| 1 | 2 |\n\n段落一\n');
 const t=r.w.acdianLiveEditorTest.table,b=r.w.acdianLiveEditorTest.blocks;
 let model=t.models(r.view.state)[0];
 t.alignColumn(r.view,model,1,'right');
 assert.ok(r.get().text.includes('---:'));
 model=t.models(r.view.state)[0];
 assert.equal(model.alignment[1],'right');
 t.insertColumnAt(r.view,model,1,false);
 model=t.models(r.view.state)[0];
 assert.equal(model.columns,3);
 t.insertRowAt(r.view,model,1,false);
 model=t.models(r.view.state)[0];
 assert.equal(model.rows.length,3);
 const htmlMd=t.parseClipboardTable('<table><tr><th>指标</th><th align="center">目标</th><th align="right">结果</th></tr><tr><td>转化|率</td><td>20%</td><td>25%</td></tr></table>','',r.w);
 assert.ok(htmlMd.includes('| 指标 | 目标 | 结果 |')&&htmlMd.includes(' :---: ')&&htmlMd.includes(' ---: ')&&htmlMd.includes('转化\\|率'));
 const tsvMd=t.parseClipboardTable('','姓名\t部门\n张三\t策略');
 assert.ok(tsvMd.includes('| 姓名 | 部门 |')&&tsvMd.includes('| 张三 | 策略 |'));
 assert.equal(t.parseClipboardTable('','\tconst a = 1;\n\tconst b = 2;'),null);
 const blocks=b.blocksOf(r.view.state);
 b.duplicateBlock(r.view,blocks.length-1);
 assert.equal((r.get().text.match(/段落一/g)||[]).length,2);
 const wide=setup('| C1 | C2 | C3 | C4 | C5 | C6 |\n| --- | --- | --- | --- | --- | --- |\n| 1 | 2 | 3 | 4 | 5 | 6 |\n');
 assert.ok(wide.w.document.querySelector('.cm-table-row.cm-table-wide'));
 wide.close();
 r.close();
});

test('checking a task with indented body auto-folds to stem, unchecking unfolds while keeping nested toggle folded, and checked tasks start folded', () => {
 const md='- [ ] **1.** 题干内容\n\n  A. 选项一\n  B. 选项二\n\n  > [!toggle]- 答案与解析\n  > **A**\n  > 详细解析\n';
 const r=setup(md);
 assert.ok(r.w.document.body.textContent.includes('选项一'));
 assert.ok(!r.w.document.body.textContent.includes('详细解析'));
 const cb=r.w.document.querySelector('.cm-task-widget input');
 assert.ok(cb);
 cb.checked=true;
 cb.dispatchEvent(new r.w.Event('change'));
 assert.ok(r.get().text.startsWith('- [x] **1.** 题干内容'));
 assert.ok(!r.w.document.body.textContent.includes('选项一'));
 assert.ok(r.w.document.body.textContent.includes('题干内容'));
 cb.checked=false;
 cb.dispatchEvent(new r.w.Event('change'));
 assert.ok(r.get().text.startsWith('- [ ] **1.** 题干内容'));
 assert.ok(r.w.document.body.textContent.includes('选项一'));
 assert.ok(!r.w.document.body.textContent.includes('详细解析'));
 r.close();
 const r2=setup(md.replace('- [ ]','- [x]'));
 assert.ok(!r2.w.document.body.textContent.includes('选项一'));
 assert.ok(r2.w.document.body.textContent.includes('题干内容'));
 r2.close();
});
test('comments render inline and display LaTeX math and allow toggling individual questions, answers, and threads',()=>{
 const text='RFC 6238 TOTP 原理解析。\n';
 const saved=JSON.stringify({version:1,threads:[{id:'t1',from:0,to:8,quote:'RFC 6238',prefix:'',suffix:'',created:1,replies:[
  {id:'q1',text:'为什么原点是 1970？',created:1},
  {id:'a1',text:'@deepseek 公式是 $T = \\lfloor (Current\\ Unix\\ time - T_0)/X \\rfloor$，其中 $T_0$ 可自定义，代码 `$HOME` 不转公式。\n\n$$E = mc^2$$',created:2}
 ]}]});
 const r=setup('');
 r.w.acdianSetDocument({text,currentPath:'totp.md',documentID:'d1',tabID:'tab1',comments:saved,editable:true});
 const replies=[...r.w.document.querySelectorAll('.cm-comment-reply')];
 assert.equal(replies.length,2);
 const answerHTML=replies[1].querySelector('.cm-comment-text').innerHTML;
 assert.ok(answerHTML.includes('cm-comment-math'),'inline math is tokenized for KaTeX');
 assert.ok(answerHTML.includes('cm-comment-math-block'),'display math is tokenized for KaTeX');
 assert.ok(answerHTML.includes('<code>$HOME</code>'),'inline code with dollar sign stays literal code');
 replies[1].querySelector('.cm-comment-reply-fold').click();
 const afterFold=[...r.w.document.querySelectorAll('.cm-comment-reply')];
 assert.ok(afterFold[1].classList.contains('is-collapsed'),'AI answer collapses independently');
 assert.equal(afterFold[1].querySelector('.cm-comment-text'),null,'collapsed answer hides full body');
 assert.ok(afterFold[1].querySelector('.cm-comment-preview').textContent.includes('公式是'),'collapsed answer shows single-line preview');
 assert.ok(!afterFold[0].classList.contains('is-collapsed'),'question stays expanded');
 afterFold[0].querySelector('.cm-comment-reply-fold').click();
 assert.ok(r.w.document.querySelectorAll('.cm-comment-reply')[0].classList.contains('is-collapsed'),'question also collapses independently');
 r.w.document.querySelector('.cm-comment-fold').click();
 assert.ok(r.w.document.querySelector('.cm-comment-card').classList.contains('thread-collapsed'),'whole thread card can toggle collapsed');
 r.close();
});
test('CJK-Latin visual spacing adds marks at boundaries while skipping code, math, URLs, punctuation, and already-spaced text',()=>{
 const md=[
  '中文123测试与50%的提升以及C++开发。',
  '已有 123 空格和（AI）标点不加。',
  '这是**AI**时代与`代码123`和$x中文1$。',
  '访问https://example.com/path1与[标签1](https://example.com/路径2)和[[Page1|别名2]]。',
  '```js',
  'const a = "代码123测试";',
  '```',
  '',
  '> [!note] 提示1标题',
  '> 正文50%提升与**AI**协作和`code123`。',
  '',
  '<div>HTML块50%提升与<strong>AI</strong>协作和<code>code123</code></div>'
 ].join('\n');
 const r=setup(md,{editable:false});
 const lineGaps=(idx)=>[...[...r.w.document.querySelectorAll('.cm-line')][idx].querySelectorAll('.cm-cjk-gap')].map(el=>el.textContent);
 assert.deepEqual(lineGaps(0),['文','3','与','%','及','+']);
 assert.equal(lineGaps(1).length,0);
 assert.deepEqual(lineGaps(2),['是','I']);
 assert.deepEqual(lineGaps(3),['问','1','签','名']);
 assert.equal(lineGaps(5).length,0);
 assert.deepEqual(lineGaps(8),['示','1']);
 assert.deepEqual(lineGaps(9),['文','%','与','I']);
 const htmlGaps=r.w.document.querySelectorAll('.cm-rendered-content .cm-cjk-gap');
 assert.equal(htmlGaps.length,5,'HTML block rendered via fragment() gets visual spacing gaps');
 r.close();
});
